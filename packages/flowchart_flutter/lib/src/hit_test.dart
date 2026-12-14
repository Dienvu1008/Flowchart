import 'dart:math' as math;
import 'dart:ui';

import 'package:flowchart_engine/flowchart_engine.dart' as fe;

import 'controller.dart';
import 'convert.dart';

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

class HitHandle extends Hit {
  const HitHandle(this.nodeId, this.handle);
  final String nodeId;
  final HandleKind handle;
  @override
  String get key => '$nodeId#${handle.name}';
}

/// Size of the corner/edge resize handles and ports, in screen pixels.
class HitMetrics {
  const HitMetrics({this.handleRadius = 6, this.portRadius = 8, this.edgeSlop = 6, this.groupHeader = 26, this.wholeBox = false});

  /// Touch input gets larger targets (about 48 px across).
  const HitMetrics.touch({this.handleRadius = 14, this.portRadius = 20, this.edgeSlop = 16, this.groupHeader = 40, this.wholeBox = true});

  final double handleRadius;
  final double portRadius;
  final double edgeSlop;
  final double groupHeader;

  /// A node counts as hit anywhere in its box, not only inside its outline.
  final bool wholeBox;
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
Hit hitTest(FlowchartController c, Offset docPoint, {HitMetrics metrics = const HitMetrics(), bool includePorts = true, bool allNodePorts = false}) {
  final scale = c.view.scale;
  final doc = c.document;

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
    final p = c.routeOf(e.id);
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
  return const HitNone();
}

/// Inside a node's box, a handle or port wins only when it is closer to the
/// pointer than the node's center. When a node is small on screen (zoomed
/// out on a phone), the touch targets of its ports cover the whole node;
/// without this rule a finger in the middle could never move or edit it.
bool _beatsBody(Rect box, Offset p, double distanceToTarget) => !box.contains(p) || distanceToTarget < (box.center - p).distance;