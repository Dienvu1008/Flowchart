import 'dart:math' as math;

import '../model/document.dart';
import '../model/edge.dart';
import '../model/geometry.dart';
import '../model/node.dart';
import '../model/port.dart';
import '../types/registry.dart';

/// The document-space point of [port] on [node].
Point portPoint(FlowNode node, FlowPort port) {
  final c = node.bounds.center;
  return Point(c.x + port.anchor.ax * node.size.width / 2, c.y + port.anchor.ay * node.size.height / 2);
}

/// The side a port faces: its exact side, else the side its anchor leans to.
Side sideOfAnchor(PortAnchor a) {
  final s = a.side;
  if (s != null) return s;
  if (a.ax.abs() >= a.ay.abs()) return a.ax >= 0 ? Side.right : Side.left;
  return a.ay >= 0 ? Side.bottom : Side.top;
}

Point _dir(Side s) => switch (s) {
      Side.top => const Point(0, -1),
      Side.right => const Point(1, 0),
      Side.bottom => const Point(0, 1),
      Side.left => const Point(-1, 0),
    };

Side _opposite(Side s) => switch (s) {
      Side.top => Side.bottom,
      Side.bottom => Side.top,
      Side.left => Side.right,
      Side.right => Side.left,
    };

bool _horizontal(Side s) => s == Side.left || s == Side.right;

/// Where an edge touches its two nodes.
class EdgeEnds {
  const EdgeEnds(this.source, this.sourceSide, this.target, this.targetSide);
  final Point source;
  final Side sourceSide;
  final Point target;
  final Side targetSide;
}

/// Resolves where [edge] attaches. A named port decides its end; otherwise the
/// sides facing each other are chosen from the relative position of the nodes.
EdgeEnds resolveEnds(FlowNode s, FlowNode t, FlowEdge edge, NodeTypeRegistry reg) {
  final sp = edge.sourcePortId == null ? null : reg.portOf(s, edge.sourcePortId!);
  final tp = edge.targetPortId == null ? null : reg.portOf(t, edge.targetPortId!);
  Side sSide;
  Side tSide;
  if (s.id == t.id) {
    sSide = Side.right;
    tSide = Side.top;
  } else {
    final dx = t.bounds.center.x - s.bounds.center.x;
    final dy = t.bounds.center.y - s.bounds.center.y;
    final rx = dx.abs() / (s.size.width / 2 + t.size.width / 2);
    final ry = dy.abs() / (s.size.height / 2 + t.size.height / 2);
    if (rx > ry) {
      sSide = dx >= 0 ? Side.right : Side.left;
    } else {
      sSide = dy >= 0 ? Side.bottom : Side.top;
    }
    tSide = _opposite(sSide);
  }
  if (sp != null) sSide = sideOfAnchor(sp.anchor);
  if (tp != null) tSide = sideOfAnchor(tp.anchor);
  Point at(FlowNode n, FlowPort? p, Side side) => p != null ? portPoint(n, p) : portPoint(n, FlowPort(id: '', direction: PortDirection.both, anchor: PortAnchor.side(side)));
  return EdgeEnds(at(s, sp, sSide), sSide, at(t, tp, tSide), tSide);
}

enum PathKind {
  /// Straight segments between [RoutedPath.points].
  polyline,

  /// Chained cubic Beziers: points are `p0, c1, c2, p1, c3, c4, p2, ...`.
  cubic,
}

/// The geometry of one edge in document coordinates.
class RoutedPath {
  const RoutedPath(this.kind, this.points);
  final PathKind kind;
  final List<Point> points;

  Point get start => points.first;
  Point get end => points.last;

  /// The path as a polyline (curves are sampled), so length, hit tests and
  /// label positions can be computed the same way for every kind.
  List<Point> flatten({int stepsPerCurve = 16}) {
    if (kind == PathKind.polyline || points.length < 4) return points;
    final out = <Point>[points.first];
    for (var i = 0; i + 3 < points.length; i += 3) {
      final p0 = points[i], p1 = points[i + 1], p2 = points[i + 2], p3 = points[i + 3];
      for (var s = 1; s <= stepsPerCurve; s++) {
        final t = s / stepsPerCurve, u = 1 - t;
        out.add(Point(
          u * u * u * p0.x + 3 * u * u * t * p1.x + 3 * u * t * t * p2.x + t * t * t * p3.x,
          u * u * u * p0.y + 3 * u * u * t * p1.y + 3 * u * t * t * p2.y + t * t * t * p3.y,
        ));
      }
    }
    return out;
  }

  Rect get bounds {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (final p in points) {
      l = math.min(l, p.x);
      t = math.min(t, p.y);
      r = math.max(r, p.x);
      b = math.max(b, p.y);
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  /// Length of the flattened path.
  double get length {
    final f = flatten();
    var sum = 0.0;
    for (var i = 1; i < f.length; i++) {
      sum += f[i - 1].distanceTo(f[i]);
    }
    return sum;
  }

  /// The point at [fraction] (0 to 1) of the path length, and the direction
  /// of travel there in radians.
  (Point, double) pointAt(double fraction) {
    final f = flatten();
    final total = length;
    if (f.length < 2 || total == 0) return (f.first, 0);
    var remaining = fraction.clamp(0.0, 1.0) * total;
    for (var i = 1; i < f.length; i++) {
      final seg = f[i - 1].distanceTo(f[i]);
      if (remaining <= seg || i == f.length - 1) {
        final k = seg == 0 ? 0.0 : (remaining / seg).clamp(0.0, 1.0);
        final a = f[i - 1], b = f[i];
        return (Point(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k), math.atan2(b.y - a.y, b.x - a.x));
      }
      remaining -= seg;
    }
    return (f.last, 0);
  }

  /// Shortest distance from [p] to the path.
  double distanceTo(Point p) {
    final f = flatten();
    var best = double.infinity;
    for (var i = 1; i < f.length; i++) {
      best = math.min(best, _distToSegment(p, f[i - 1], f[i]));
    }
    return best;
  }

  /// Direction of travel at the end, in radians (for arrowheads), and at the
  /// start pointing backward along the path.
  double get endAngle {
    final f = flatten();
    for (var i = f.length - 1; i > 0; i--) {
      if (f[i] != f[i - 1]) return math.atan2(f[i].y - f[i - 1].y, f[i].x - f[i - 1].x);
    }
    return 0;
  }

  double get startAngleBackward {
    final f = flatten();
    for (var i = 0; i + 1 < f.length; i++) {
      if (f[i] != f[i + 1]) return math.atan2(f[i].y - f[i + 1].y, f[i].x - f[i + 1].x);
    }
    return 0;
  }
}

double _distToSegment(Point p, Point a, Point b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  if (len2 == 0) return p.distanceTo(a);
  final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / len2).clamp(0.0, 1.0);
  return p.distanceTo(Point(a.x + dx * t, a.y + dy * t));
}

/// Settings of [BasicRouter].
class RouteOptions {
  const RouteOptions({this.stub = 24, this.parallelGap = 18, this.loopMargin = 36});

  /// How far an elbow leaves a node before it may turn.
  final double stub;

  /// Distance between parallel edges that join the same pair of nodes.
  final double parallelGap;

  /// How far a self loop reaches out of its node.
  final double loopMargin;
}

/// Straight, elbow and curved connectors between ports, with manual
/// waypoints and spacing for parallel edges. It does not look at other
/// nodes: a connector can cross an unrelated node. Obstacle-aware routing is
/// planned for phase F4 on the same interface.
class BasicRouter {
  const BasicRouter([this.options = const RouteOptions()]);
  final RouteOptions options;

  /// Routes one edge. [parallelIndex] and [parallelCount] describe where the
  /// edge sits among the edges joining the same two nodes.
  RoutedPath route(FlowNode s, FlowNode t, FlowEdge edge, NodeTypeRegistry reg, {int parallelIndex = 0, int parallelCount = 1}) {
    final ends = resolveEnds(s, t, edge, reg);
    if (s.id == t.id && edge.waypoints.isEmpty) return _selfLoop(s, ends);
    final mode = edge.route == RouteMode.auto ? RouteMode.elbow : edge.route;
    final shift = parallelCount <= 1 ? 0.0 : (parallelIndex - (parallelCount - 1) / 2) * options.parallelGap;
    switch (mode) {
      case RouteMode.straight:
        return RoutedPath(PathKind.polyline, _straight(ends, edge.waypoints, shift));
      case RouteMode.curved:
        return _curved(ends, edge.waypoints, shift);
      case RouteMode.elbow || RouteMode.orthogonal || RouteMode.auto:
        return RoutedPath(PathKind.polyline, _simplify(_elbow(ends, edge.waypoints, shift, s.bounds, t.bounds)));
    }
  }

  RoutedPath _selfLoop(FlowNode n, EdgeEnds e) {
    final b = n.bounds;
    final m = options.loopMargin;
    final out = _dir(e.sourceSide), inn = _dir(e.targetSide);
    final a = Point(e.source.x + out.x * m, e.source.y + out.y * m);
    final z = Point(e.target.x + inn.x * m, e.target.y + inn.y * m);
    // Corner outside the node, between the two stubs.
    final corner = Point(_horizontal(e.sourceSide) ? a.x : z.x, _horizontal(e.sourceSide) ? z.y : a.y);
    final c = Point(math.max(corner.x, b.left), corner.y);
    return RoutedPath(PathKind.polyline, _simplify([e.source, a, if (corner != a && corner != z) c, z, e.target]));
  }

  List<Point> _straight(EdgeEnds e, List<Point> via, double shift) {
    final pts = [e.source, ...via, e.target];
    if (shift == 0 || via.isNotEmpty) return pts;
    final dx = e.target.x - e.source.x, dy = e.target.y - e.source.y;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len == 0) return pts;
    final nx = -dy / len * shift, ny = dx / len * shift;
    final mid = Point((e.source.x + e.target.x) / 2 + nx, (e.source.y + e.target.y) / 2 + ny);
    return [e.source, mid, e.target];
  }

  RoutedPath _curved(EdgeEnds e, List<Point> via, double shift) {
    final pts = [e.source, ...via, e.target];
    final out = <Point>[pts.first];
    for (var i = 0; i + 1 < pts.length; i++) {
      final a = pts[i], b = pts[i + 1];
      final k = math.max(40.0, a.distanceTo(b) / 3);
      final d0 = i == 0 ? _dir(e.sourceSide) : _unit(pts[i + 1], pts[i - 1]);
      final d1 = i + 2 == pts.length ? _dir(e.targetSide) : _unit(pts[i], pts[i + 2]);
      final off = shift == 0 ? const Point(0, 0) : Point(-(b.y - a.y), b.x - a.x);
      final ol = math.sqrt(off.x * off.x + off.y * off.y);
      final o = ol == 0 ? const Point(0, 0) : Point(off.x / ol * shift, off.y / ol * shift);
      out.add(Point(a.x + d0.x * k + o.x, a.y + d0.y * k + o.y));
      out.add(Point(b.x + d1.x * k + o.x, b.y + d1.y * k + o.y));
      out.add(b);
    }
    return RoutedPath(PathKind.cubic, out);
  }

  Point _unit(Point from, Point to) {
    final dx = to.x - from.x, dy = to.y - from.y;
    final l = math.sqrt(dx * dx + dy * dy);
    return l == 0 ? const Point(1, 0) : Point(dx / l, dy / l);
  }

  List<Point> _elbow(EdgeEnds e, List<Point> via, double shift, Rect sb, Rect tb) {
    final d0 = _dir(e.sourceSide), d1 = _dir(e.targetSide);
    final g = options.stub;
    final a = Point(e.source.x + d0.x * g, e.source.y + d0.y * g);
    final b = Point(e.target.x + d1.x * g, e.target.y + d1.y * g);
    final pts = <Point>[e.source, a];
    if (via.isNotEmpty) {
      // Pass through each waypoint with right-angle legs.
      var cur = a;
      var horizontal = _horizontal(e.sourceSide);
      for (final w in [...via, b]) {
        final corner = horizontal ? Point(w.x, cur.y) : Point(cur.x, w.y);
        pts.add(corner);
        pts.add(w);
        cur = w;
        horizontal = !horizontal;
      }
      pts.add(e.target);
      return pts;
    }
    final h0 = _horizontal(e.sourceSide), h1 = _horizontal(e.targetSide);
    if (h0 == h1) {
      final facing = h0 ? (d0.x > 0 ? b.x > a.x : b.x < a.x) : (d0.y > 0 ? b.y > a.y : b.y < a.y);
      final sameWay = d0.x == d1.x && d0.y == d1.y;
      if (sameWay) {
        // U shape: both ends leave the same way.
        if (h0) {
          final x = d0.x > 0 ? math.max(a.x, b.x) : math.min(a.x, b.x);
          pts.addAll([Point(x, a.y + shift), Point(x, b.y + shift), b]);
        } else {
          final y = d0.y > 0 ? math.max(a.y, b.y) : math.min(a.y, b.y);
          pts.addAll([Point(a.x + shift, y), Point(b.x + shift, y), b]);
        }
      } else if (facing) {
        if (h0) {
          final mx = (a.x + b.x) / 2 + shift;
          pts.addAll([Point(mx, a.y), Point(mx, b.y), b]);
        } else {
          final my = (a.y + b.y) / 2 + shift;
          pts.addAll([Point(a.x, my), Point(b.x, my), b]);
        }
      } else {
        // Facing away: go around the nodes on the axis across the stubs.
        if (h0) {
          final top = math.min(sb.top, tb.top) - g + shift;
          final bottom = math.max(sb.bottom, tb.bottom) + g + shift;
          final y = (a.y - top).abs() <= (a.y - bottom).abs() ? top : bottom;
          pts.addAll([Point(a.x, y), Point(b.x, y), b]);
        } else {
          final left = math.min(sb.left, tb.left) - g + shift;
          final right = math.max(sb.right, tb.right) + g + shift;
          final x = (a.x - left).abs() <= (a.x - right).abs() ? left : right;
          pts.addAll([Point(x, a.y), Point(x, b.y), b]);
        }
      }
    } else {
      final corner = h0 ? Point(b.x, a.y) : Point(a.x, b.y);
      final out0 = h0 ? (corner.x - a.x) * d0.x >= 0 : (corner.y - a.y) * d0.y >= 0;
      final in1 = h1 ? (b.x - corner.x) * -d1.x >= 0 : (b.y - corner.y) * -d1.y >= 0;
      if (out0 && in1) {
        pts.addAll([corner, b]);
      } else if (h0) {
        // Horizontal leave, vertical arrive, corner behind: swing out then across.
        final x = d0.x > 0 ? math.max(a.x, b.x) + g : math.min(a.x, b.x) - g;
        final y = d1.y > 0 ? math.max(a.y, b.y) + g : math.min(a.y, b.y) - g;
        pts.addAll([Point(x, a.y), Point(x, y), Point(b.x, y), b]);
      } else {
        final y = d0.y > 0 ? math.max(a.y, b.y) + g : math.min(a.y, b.y) - g;
        final x = d1.x > 0 ? math.max(a.x, b.x) + g : math.min(a.x, b.x) - g;
        pts.addAll([Point(a.x, y), Point(x, y), Point(x, b.y), b]);
      }
    }
    pts.add(e.target);
    return pts;
  }

  /// Drops repeated points and the middle point of three collinear ones.
  List<Point> _simplify(List<Point> p) {
    final out = <Point>[];
    for (final q in p) {
      if (out.isNotEmpty && out.last == q) continue;
      out.add(q);
      while (out.length >= 3) {
        final a = out[out.length - 3], b = out[out.length - 2], c = out.last;
        // Only a point that lies between its neighbours is redundant; a point
        // where the path turns back on itself must stay.
        bool between(double v, double lo, double hi) => v >= math.min(lo, hi) && v <= math.max(lo, hi);
        final collinear = (a.x == b.x && b.x == c.x && between(b.y, a.y, c.y)) || (a.y == b.y && b.y == c.y && between(b.x, a.x, c.x));
        if (!collinear) break;
        out.removeAt(out.length - 2);
      }
    }
    return out;
  }

  /// Routes every edge of [doc] whose ends exist, giving parallel edges
  /// (same two nodes, either direction) distinct spacing. Keys are edge ids.
  Map<String, RoutedPath> routeAll(FlowchartDocument doc, NodeTypeRegistry reg, {Iterable<String>? only}) {
    final groups = <String, List<String>>{};
    for (final e in doc.edgesSorted) {
      final key = e.sourceId.compareTo(e.targetId) <= 0 ? '${e.sourceId}|${e.targetId}' : '${e.targetId}|${e.sourceId}';
      groups.putIfAbsent(key, () => []).add(e.id);
    }
    final wanted = only?.toSet();
    final out = <String, RoutedPath>{};
    for (final g in groups.values) {
      for (var i = 0; i < g.length; i++) {
        if (wanted != null && !wanted.contains(g[i])) continue;
        final e = doc.edges[g[i]]!;
        final s = doc.nodes[e.sourceId], t = doc.nodes[e.targetId];
        if (s == null || t == null) continue;
        out[e.id] = route(s, t, e, reg, parallelIndex: i, parallelCount: g.length);
      }
    }
    return out;
  }
}
