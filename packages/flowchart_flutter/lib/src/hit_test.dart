import 'dart:math' as math;
import 'dart:ui';

import 'package:flowchart_engine/flowchart_engine.dart' as fe;

import 'controller.dart';
import 'convert.dart';

/// Thickness of a swimlane's title strip, in document units.
const double laneHeaderSize = 40;

/// What lies under a point of the canvas.
sealed class Hit {
  const Hit();

  /// An identity for comparing hits (hover changes).
  String get key;
}

class HitNone extends Hit {
  const HitNone();
  @override
  String get key => '';
}

class HitNode extends Hit {
  const HitNode(this.id);
  final String id;
  @override
  String get key => id;
}

class HitEdge extends Hit {
  const HitEdge(this.id);
  final String id;
  @override
  String get key => id;
}

class HitGroup extends Hit {
  const HitGroup(this.id);
  final String id;
  @override
  String get key => id;
}

class HitPort extends Hit {
  const HitPort(this.nodeId, this.portId);
  final String nodeId;
  final String portId;
  @override
  String get key => '$nodeId/$portId';
}

/// The title strip of a swimlane.
class HitLane extends Hit {
  const HitLane(this.id);
  final String id;
  @override
  String get key => id;
}

/// A bend point of the selected connector.
class HitWaypoint extends Hit {
  const HitWaypoint(this.edgeId, this.index);
  final String edgeId;
  final int index;
  @override
  String get key => '$edgeId~$index';
}

/// An "add bend point" handle of the selected connector; dragging it inserts
/// a waypoint at [insertAt].
class HitWaypointAdd extends Hit {
  const HitWaypointAdd(this.edgeId, this.insertAt, this.at);
  final String edgeId;
  final int insertAt;
  final Offset at;
  @override
  String get key => '$edgeId+$insertAt';
}

/// The move button shown next to the selection.
class HitMoveHandle extends Hit {
  const HitMoveHandle();
  @override
  String get key => 'move';
}

class HitHandle extends Hit {
  const HitHandle(this.nodeId, this.handle);
  final String nodeId;
  final HandleKind handle;
  @override
  String get key => '$nodeId#${handle.name}';
}

/// Size of the corner/edge resize handles and ports, in screen pixels.
class HitMetrics {
  const HitMetrics({this.handleRadius = 6, this.portRadius = 8, this.edgeSlop = 6, this.groupHeader = 26, this.wholeBox = false, this.moveHandleRadius = 13, this.moveHandleGap = 30});

  /// Touch input gets larger targets (about 48 px across).
  const HitMetrics.touch({this.handleRadius = 14, this.portRadius = 20, this.edgeSlop = 16, this.groupHeader = 40, this.wholeBox = true, this.moveHandleRadius = 22, this.moveHandleGap = 46});

  final double handleRadius;
  final double portRadius;
  final double edgeSlop;
  final double groupHeader;

  /// A node counts as hit anywhere in its box, not only inside its outline.
  final bool wholeBox;

  /// Radius of the move button and its distance from the selection, in
  /// screen pixels. The gap keeps the button clear of the top port's target.
  final double moveHandleRadius;
  final double moveHandleGap;
}

/// Positions of the resize handles of [r]: the four corners. The middle of
/// each side belongs to the connection ports, so side handles would collide
/// with them.
Map<HandleKind, Offset> handlePositions(Rect r) => {
      HandleKind.topLeft: r.topLeft,
      HandleKind.topRight: r.topRight,
      HandleKind.bottomRight: r.bottomRight,
      HandleKind.bottomLeft: r.bottomLeft,
    };

/// Document position of the move button shown when a group is selected:
/// centered above the selection, clear of the frame and of any port near it;
/// below the selection when above would be off screen. Nodes do not get the
/// button (dragging a node's body moves it). Null when no group is selected
/// or a gesture or text edit is in progress.
Offset? moveHandlePosition(FlowchartController c, HitMetrics m) {
  if (c.editingNodeId != null || c.isMoving || c.isResizing || c.draft != null) return null;
  if (c.selectedGroupIds.isEmpty) return null;
  final b = c.selectionBounds();
  if (b == null) return null;
  final gap = m.moveHandleGap / c.view.scale;
  var y = b.top - gap;
  if (c.view.toScreen(Offset(b.center.dx, y)).dy < m.moveHandleRadius + 4) y = b.bottom + gap;
  return Offset(b.center.dx, y);
}
/// The bend-point handles of [edgeId] as drawn and hit. An "add" handle that
/// would sit within reach of the connector's middle (where its label is, and
/// where a double tap edits it) is hidden: its place is `Offset(nan, nan)`,
/// so indices still match [FlowchartController.waypointHandles].
({List<Offset> points, List<Offset> adds}) visibleWaypointHandles(FlowchartController c, String edgeId, HitMetrics metrics) {
  final hs = c.waypointHandles(edgeId);
  final p = c.routeOf(edgeId);
  if (p == null || hs.adds.isEmpty) return hs;
  final (mid, _) = p.pointAt(0.5);
  final minGap = 2 * metrics.handleRadius / c.view.scale;
  return (
    points: hs.points,
    adds: [for (final a in hs.adds) (a - mid.offset).distance < minGap ? const Offset(double.nan, double.nan) : a],
  );
}
/// Nodes whose ports are shown and can be grabbed: the selected ones and
/// the hovered one.
Set<String> portNodes(FlowchartController c) {
  final h = c.hover;
  return {
    ...c.selectedNodeIds,
    if (h is HitNode) h.id,
    if (h is HitPort) h.nodeId,
  };
}

/// Finds what is at [docPoint] (document coordinates), in this priority:
/// resize handle, port, node, edge, group. Sizes in [metrics] are screen
/// pixels and are divided by the zoom, so targets keep the same size on
/// screen at any zoom.
Hit hitTest(FlowchartController c, Offset docPoint, {HitMetrics metrics = const HitMetrics(), bool includePorts = true, bool allNodePorts = false, bool moveHandle = true}) {
  final scale = c.view.scale;
  final doc = c.document;

  if (moveHandle) {
    final m = moveHandlePosition(c, metrics);
    if (m != null && (m - docPoint).distance <= metrics.moveHandleRadius / scale) return const HitMoveHandle();
  }

  final selEdge = c.singleSelectedEdge;
  if (selEdge != null && c.editingEdgeId == null) {
    final tol = metrics.handleRadius / scale;
    final hs = visibleWaypointHandles(c, selEdge.id, metrics);
    for (var i = 0; i < hs.points.length; i++) {
      if ((hs.points[i] - docPoint).distance <= tol) return HitWaypoint(selEdge.id, i);
    }
    for (var i = 0; i < hs.adds.length; i++) {
      if (hs.adds[i].dx.isNaN) continue; // hidden: too close to the label spot
      // With no bend points yet, both handles insert the first one.
      if ((hs.adds[i] - docPoint).distance <= tol) return HitWaypointAdd(selEdge.id, hs.points.isEmpty ? 0 : i, hs.adds[i]);
    }
  }

  final single = c.singleSelectedNode;
  if (single != null && c.editingNodeId == null) {
    final r = single.bounds.rect;
    final tol = metrics.handleRadius / scale;
    for (final e in handlePositions(r).entries) {
      final d = (e.value - docPoint).distance;
      if (d <= tol && _beatsBody(r, docPoint, d)) return HitHandle(single.id, e.key);
    }
  }

  if (includePorts) {
    final tol = metrics.portRadius / scale;
    final ids = allNodePorts ? doc.nodes.keys : portNodes(c);
    HitPort? best;
    var bestD = double.infinity;
    for (final id in ids) {
      final n = doc.nodes[id];
      if (n == null) continue;
      if (!n.bounds.rect.inflate(tol).contains(docPoint)) continue;
      for (final p in c.registry.portsOf(n)) {
        final d = (fe.portPoint(n, p).offset - docPoint).distance;
        if (d <= tol && d < bestD && _beatsBody(n.bounds.rect, docPoint, d)) {
          best = HitPort(n.id, p.id);
          bestD = d;
        }
      }
    }
    if (best != null) return best;
  }

  final nodes = doc.nodesSorted;
  for (var i = nodes.length - 1; i >= 0; i--) {
    final n = nodes[i];
    final r = n.bounds.rect;
    if (!r.contains(docPoint)) continue;
    // On touch screens the whole box counts, so the thin corners of diamonds
    // and ovals stay easy to hit; with a mouse the outline decides.
    if (metrics.wholeBox || c.shapes.of(c.registry.shapeOf(n)).outline(r).contains(docPoint)) return HitNode(n.id);
  }

  final tol = metrics.edgeSlop / scale;
  String? bestEdge;
  var bestDist = double.infinity;
  for (final e in doc.edgesSorted) {
    // What is drawn: the obstacle-aware route when it is cached (it was
    // painted), else the simple one. Hit tests never start a route search.
    final p = c.quickRouteOf(e.id);
    if (p == null) continue;
    if (!p.bounds.rect.inflate(tol).contains(docPoint)) continue;
    final d = p.distanceTo(docPoint.point);
    if (d <= tol && d < bestDist) {
      bestEdge = e.id;
      bestDist = d;
    }
  }
  if (bestEdge != null) return HitEdge(bestEdge);

  // Groups: the title strip, or the frame line. Smaller groups win.
  final strip = metrics.groupHeader / scale;
  String? bestGroup;
  var bestArea = double.infinity;
  for (final g in doc.groupsSorted) {
    final r = g.bounds.rect;
    if (!r.inflate(tol).contains(docPoint)) continue;
    final inHeader = Rect.fromLTWH(r.left, r.top, r.width, math.min(strip, r.height)).contains(docPoint);
    final onFrame = !r.deflate(tol).contains(docPoint);
    if ((inHeader || onFrame) && r.width * r.height < bestArea) {
      bestGroup = g.id;
      bestArea = r.width * r.height;
    }
  }
  if (bestGroup != null) return HitGroup(bestGroup);

  // A swimlane's title strip.
  final bands = fe.laneBands(doc);
  if (bands.isNotEmpty) {
    final (from, _) = fe.laneExtent(doc, header: laneHeaderSize);
    for (final b in bands) {
      final along = b.horizontal ? docPoint.dx : docPoint.dy;
      final across = b.horizontal ? docPoint.dy : docPoint.dx;
      if (across >= b.start && across < b.end && along >= from && along <= from + laneHeaderSize) return HitLane(b.lane.id);
    }
  }
  return const HitNone();
}

/// Inside a node's box, a handle or port wins only when it is closer to the
/// pointer than the node's center. When a node is small on screen (zoomed
/// out on a phone), the touch targets of its ports cover the whole node;
/// without this rule a finger in the middle could never move or edit it.
bool _beatsBody(Rect box, Offset p, double distanceToTarget) => !box.contains(p) || distanceToTarget < (box.center - p).distance;

/// The innermost group whose frame contains [docPoint], or null. Used to
/// select a group by tapping an empty spot inside it.
String? groupAt(FlowchartController c, Offset docPoint) {
  String? best;
  var bestArea = double.infinity;
  for (final g in c.document.groupsSorted) {
    final r = g.bounds.rect;
    if (r.contains(docPoint) && r.width * r.height < bestArea) {
      best = g.id;
      bestArea = r.width * r.height;
    }
  }
  return best;
}