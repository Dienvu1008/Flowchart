import 'dart:math' as math;
import 'dart:typed_data';

import '../model/document.dart';
import '../model/edge.dart';
import '../model/geometry.dart';
import '../model/node.dart';
import '../model/port.dart';
import '../types/registry.dart';
import 'routing.dart';

/// Node boxes of a document in a bucket grid, for fast "what is near this
/// rectangle" queries. Build one per document version and reuse it for all
/// edges.
class ObstacleIndex {
  ObstacleIndex(FlowchartDocument doc, {this.bucket = 256}) {
    for (final n in doc.nodesSorted) {
      final r = n.bounds;
      if (!r.isFinite || r.width <= 0 || r.height <= 0) continue;
      _all.add((n.id, r));
      final k = _all.length - 1;
      for (var bx = (r.left / bucket).floor(); bx <= (r.right / bucket).floor(); bx++) {
        for (var by = (r.top / bucket).floor(); by <= (r.bottom / bucket).floor(); by++) {
          (_cells[_key(bx, by)] ??= []).add(k);
        }
      }
    }
  }

  final double bucket;
  final List<(String, Rect)> _all = [];
  final Map<int, List<int>> _cells = {};

  static int _key(int x, int y) => (x & 0x1FFFFF) << 21 | (y & 0x1FFFFF);

  int get length => _all.length;

  /// Node ids and boxes that overlap [r] (touching counts), sorted by id.
  List<(String, Rect)> query(Rect r) {
    if (!r.isFinite) return const [];
    final seen = <int>{};
    final out = <(String, Rect)>[];
    final x0 = (r.left / bucket).floor(), x1 = (r.right / bucket).floor();
    final y0 = (r.top / bucket).floor(), y1 = (r.bottom / bucket).floor();
    if ((x1 - x0 + 1) * (y1 - y0 + 1) > 4096) {
      for (var k = 0; k < _all.length; k++) {
        final o = _all[k].$2;
        if (o.left <= r.right && r.left <= o.right && o.top <= r.bottom && r.top <= o.bottom) out.add(_all[k]);
      }
      return out;
    }
    for (var bx = x0; bx <= x1; bx++) {
      for (var by = y0; by <= y1; by++) {
        for (final k in _cells[_key(bx, by)] ?? const <int>[]) {
          if (!seen.add(k)) continue;
          final o = _all[k].$2;
          if (o.left <= r.right && r.left <= o.right && o.top <= r.bottom && r.top <= o.bottom) out.add(_all[k]);
        }
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }
}

/// Settings of [ObstacleRouter].
class ObstacleRouteOptions {
  const ObstacleRouteOptions({this.margin = 14, this.bendCost = 40, this.windowPadding = 120, this.maxGrowth = 2, this.maxObstacles = 80, this.maxCells = 20000});

  /// Free space kept around other nodes.
  final double margin;

  /// Extra cost of a turn, in document units of length; higher gives fewer bends.
  final double bendCost;

  /// How far beyond the two ends the first search looks.
  final double windowPadding;

  /// How many times the search window may double before giving up.
  final int maxGrowth;

  /// Per-edge budget: more nodes than this in the search window, or a grid
  /// larger than [maxCells], and the simple path is used. Keeps the worst case
  /// of one edge bounded on large, crowded diagrams.
  final int maxObstacles;
  final int maxCells;
}

/// Orthogonal connectors that go around unrelated nodes.
///
/// Used for edges whose route is `auto` or `orthogonal` and that have no
/// manual waypoints; everything else is drawn by [BasicRouter]. First the
/// simple elbow path is tried; if it crosses no node it is used as is.
/// Otherwise a sparse grid is built from the borders of the nodes near the
/// two ends (kept [ObstacleRouteOptions.margin] away from them) and searched
/// with A*, length plus a cost per bend. When no path exists in the window it
/// is enlarged; if that fails too, the simple path is returned (a connector
/// is never dropped). The result is deterministic.
class ObstacleRouter {
  const ObstacleRouter({this.basic = const BasicRouter(), this.options = const ObstacleRouteOptions()});

  final BasicRouter basic;
  final ObstacleRouteOptions options;

  /// Whether [edge] is routed around obstacles (else by [basic] alone).
  static bool avoids(FlowEdge edge) =>
      (edge.route == RouteMode.auto || edge.route == RouteMode.orthogonal) && edge.waypoints.isEmpty && !edge.isSelfLoop;

  RoutedPath route(FlowNode s, FlowNode t, FlowEdge edge, NodeTypeRegistry reg, ObstacleIndex index, {int parallelIndex = 0, int parallelCount = 1}) {
    final simple = basic.route(s, t, edge, reg, parallelIndex: parallelIndex, parallelCount: parallelCount);
    if (!avoids(edge)) return simple;
    if (!_blocked(simple.points, index, s, t)) return simple;
    final ends = resolveEnds(s, t, edge, reg);
    final shift = parallelCount <= 1 ? 0.0 : (parallelIndex - (parallelCount - 1) / 2) * basic.options.parallelGap;
    final found = _search(s, t, ends, shift, index);
    return found == null ? simple : RoutedPath(PathKind.polyline, found);
  }

  /// Routes every edge of [doc]. Keys are edge ids.
  Map<String, RoutedPath> routeAll(FlowchartDocument doc, NodeTypeRegistry reg, {ObstacleIndex? index}) {
    final idx = index ?? ObstacleIndex(doc);
    final groups = <String, List<String>>{};
    for (final e in doc.edgesSorted) {
      final key = e.sourceId.compareTo(e.targetId) <= 0 ? '${e.sourceId}|${e.targetId}' : '${e.targetId}|${e.sourceId}';
      groups.putIfAbsent(key, () => []).add(e.id);
    }
    final out = <String, RoutedPath>{};
    for (final g in groups.values) {
      for (var i = 0; i < g.length; i++) {
        final e = doc.edges[g[i]]!;
        final s = doc.nodes[e.sourceId], t = doc.nodes[e.targetId];
        if (s == null || t == null) continue;
        out[e.id] = route(s, t, e, reg, idx, parallelIndex: i, parallelCount: g.length);
      }
    }
    return out;
  }

  // ------------------------------------------------------------ blocked?

  /// True when a segment of [pts] passes through the inside of a node other
  /// than the ends, or through the ends themselves away from the stubs.
  bool _blocked(List<Point> pts, ObstacleIndex index, FlowNode s, FlowNode t) {
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final seg = Rect.fromLTRB(math.min(a.x, b.x), math.min(a.y, b.y), math.max(a.x, b.x), math.max(a.y, b.y));
      final isStub = i == 1 || i == pts.length - 1;
      for (final (id, r) in index.query(seg)) {
        if (isStub && (id == s.id || id == t.id)) continue;
        if (_crossesInside(a, b, r)) return true;
      }
    }
    return false;
  }

  /// Whether segment a-b enters the open interior of [r].
  static bool _crossesInside(Point a, Point b, Rect r) {
    if (a.x == b.x) {
      final x = a.x;
      if (!(x > r.left && x < r.right)) return false;
      return math.max(a.y, b.y) > r.top && math.min(a.y, b.y) < r.bottom;
    }
    if (a.y == b.y) {
      final y = a.y;
      if (!(y > r.top && y < r.bottom)) return false;
      return math.max(a.x, b.x) > r.left && math.min(a.x, b.x) < r.right;
    }
    // A diagonal (straight or curved routes are not checked): treat its box.
    final box = Rect.fromLTRB(math.min(a.x, b.x), math.min(a.y, b.y), math.max(a.x, b.x), math.max(a.y, b.y));
    return box.overlaps(r);
  }

  // -------------------------------------------------------------- search

  static Point _dir(Side s) => switch (s) {
        Side.top => const Point(0, -1),
        Side.right => const Point(1, 0),
        Side.bottom => const Point(0, 1),
        Side.left => const Point(-1, 0),
      };

  List<Point>? _search(FlowNode s, FlowNode t, EdgeEnds ends, double shift, ObstacleIndex index) {
    final stub = basic.options.stub;
    final d0 = _dir(ends.sourceSide), d1 = _dir(ends.targetSide);
    // Parallel edges leave and enter at offsets along the side.
    Point along(Side side, Point p) => side == Side.left || side == Side.right ? Point(p.x, p.y + shift) : Point(p.x + shift, p.y);
    final sp = along(ends.sourceSide, ends.source), tp = along(ends.targetSide, ends.target);
    final a = Point(sp.x + d0.x * stub, sp.y + d0.y * stub);
    final b = Point(tp.x + d1.x * stub, tp.y + d1.y * stub);

    var pad = options.windowPadding;
    for (var attempt = 0; attempt <= options.maxGrowth; attempt++) {
      final window = Rect.fromLTRB(math.min(a.x, b.x) - pad, math.min(a.y, b.y) - pad, math.max(a.x, b.x) + pad, math.max(a.y, b.y) + pad);
      final r = _gridPath(window, a, b, d0, d1, s, t, index);
      if (r.path != null) return _simplify([sp, ...r.path!, tp]);
      if (!r.grow) return null;
      pad *= 2;
    }
    return null;
  }

  ({List<Point>? path, bool grow}) _gridPath(Rect window, Point a, Point b, Point d0, Point d1, FlowNode s, FlowNode t, ObstacleIndex index) {
    final m = options.margin;
    final near = index.query(window);
    // Budget: a window crowded with nodes would make the grid large. The
    // simple path is used instead (see [ObstacleRouteOptions.maxObstacles]).
    if (near.length > options.maxObstacles) {
      return (path: null, grow: false);
    }
    final obstacles = <Rect>[for (final (_, r) in near) r.inflate(m)];
    // A stub end inside another node's margin (nodes overlap or touch): no
    // grid path can start there, so give up at once instead of growing.
    for (final o in obstacles) {
      if (_strictlyInside(a, o) || _strictlyInside(b, o)) {
        return (path: null, grow: false);
      }
    }

    final xsSet = <double>{a.x, b.x, window.left, window.right};
    final ysSet = <double>{a.y, b.y, window.top, window.bottom};
    for (final o in obstacles) {
      if (o.left >= window.left && o.left <= window.right) xsSet.add(o.left);
      if (o.right >= window.left && o.right <= window.right) xsSet.add(o.right);
      if (o.top >= window.top && o.top <= window.bottom) ysSet.add(o.top);
      if (o.bottom >= window.top && o.bottom <= window.bottom) ysSet.add(o.bottom);
    }
    final xs = xsSet.toList()..sort();
    final ys = ysSet.toList()..sort();
    // Channels between neighbouring borders give centred paths.
    final xsMid = <double>[for (var i = 0; i + 1 < xs.length; i++) if (xs[i + 1] - xs[i] > 2 * m) (xs[i] + xs[i + 1]) / 2];
    final ysMid = <double>[for (var i = 0; i + 1 < ys.length; i++) if (ys[i + 1] - ys[i] > 2 * m) (ys[i] + ys[i + 1]) / 2];
    final gx = ({...xs, ...xsMid}.toList()..sort());
    final gy = ({...ys, ...ysMid}.toList()..sort());
    final nx = gx.length, ny = gy.length;
    if (nx * ny > options.maxCells) return (path: null, grow: false);

    final blocked = Uint8List(nx * ny);
    final hBlocked = Uint8List(nx * ny); // segment (i,j)-(i+1,j)
    final vBlocked = Uint8List(nx * ny); // segment (i,j)-(i,j+1)
    int lowerBound(List<double> v, double x) {
      var lo = 0, hi = v.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (v[mid] < x) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo;
    }

    for (final o in obstacles) {
      // Grid points strictly inside.
      final i0 = lowerBound(gx, o.left), i1 = lowerBound(gx, o.right);
      final j0 = lowerBound(gy, o.top), j1 = lowerBound(gy, o.bottom);
      for (var i = i0; i < nx && gx[i] <= o.right; i++) {
        for (var j = j0; j < ny && gy[j] <= o.bottom; j++) {
          final insideX = gx[i] > o.left && gx[i] < o.right;
          final insideY = gy[j] > o.top && gy[j] < o.bottom;
          if (insideX && insideY) blocked[i * ny + j] = 1;
          // Horizontal segment to the right, inside the open box.
          if (insideY && i + 1 < nx && gx[i] >= o.left && gx[i + 1] <= o.right && i + 1 <= i1) hBlocked[i * ny + j] = 1;
          // Vertical segment downward.
          if (insideX && j + 1 < ny && gy[j] >= o.top && gy[j + 1] <= o.bottom && j + 1 <= j1) vBlocked[i * ny + j] = 1;
        }
      }
    }

    final si = lowerBound(gx, a.x), sj = lowerBound(gy, a.y);
    final ti = lowerBound(gx, b.x), tj = lowerBound(gy, b.y);
    if (si >= nx || ti >= nx || sj >= ny || tj >= ny) return (path: null, grow: false);
    if (gx[si] != a.x || gy[sj] != a.y || gx[ti] != b.x || gy[tj] != b.y) return (path: null, grow: false);

    // A* over (cell, direction). Directions: 0 right, 1 down, 2 left, 3 up.
    const dxs = [1, 0, -1, 0], dys = [0, 1, 0, -1];
    int dirOf(Point d) => d.x > 0 ? 0 : (d.y > 0 ? 1 : (d.x < 0 ? 2 : 3));
    final startDir = dirOf(d0);
    final endDir = dirOf(Point(-d1.x, -d1.y)); // direction of travel into the target
    final n = nx * ny * 4;
    final g = Float64List(n)..fillRange(0, n, double.infinity);
    final from = Int32List(n)..fillRange(0, n, -1);
    final heap = _MinHeap();
    double h(int i, int j) => (gx[i] - b.x).abs() + (gy[j] - b.y).abs();
    final start = (si * ny + sj) * 4 + startDir;
    g[start] = 0;
    heap.push(h(si, sj), start);
    var goal = -1;
    var best = double.infinity;
    while (heap.isNotEmpty) {
      final (f, k) = heap.pop();
      if (f >= best) break;
      final gk = g[k];
      if (f - h((k ~/ 4) ~/ ny, (k ~/ 4) % ny) > gk + 1e-9) continue; // stale
      final cell = k ~/ 4, dir = k % 4;
      final i = cell ~/ ny, j = cell % ny;
      if (i == ti && j == tj) {
        final total = gk + (dir == endDir ? 0 : options.bendCost * (((dir - endDir).abs() == 2) ? 2 : 1));
        if (total < best) {
          best = total;
          goal = k;
        }
        continue;
      }
      for (var nd = 0; nd < 4; nd++) {
        if ((nd - dir).abs() == 2) continue; // no U-turn in place
        final ni = i + dxs[nd], nj = j + dys[nd];
        if (ni < 0 || nj < 0 || ni >= nx || nj >= ny) continue;
        if (blocked[ni * ny + nj] != 0) continue;
        final segBlocked = switch (nd) {
          0 => hBlocked[i * ny + j] != 0,
          2 => hBlocked[ni * ny + nj] != 0,
          1 => vBlocked[i * ny + j] != 0,
          _ => vBlocked[ni * ny + nj] != 0,
        };
        if (segBlocked) continue;
        final len = (gx[ni] - gx[i]).abs() + (gy[nj] - gy[j]).abs();
        final cost = gk + len + (nd == dir ? 0 : options.bendCost);
        final nk = (ni * ny + nj) * 4 + nd;
        if (cost < g[nk] - 1e-9) {
          g[nk] = cost;
          from[nk] = k;
          heap.push(cost + h(ni, nj), nk);
        }
      }
    }
    if (goal < 0) return (path: null, grow: true);
    final cells = <Point>[];
    for (var k = goal; k >= 0; k = from[k]) {
      final cell = k ~/ 4;
      final p = Point(gx[cell ~/ ny], gy[cell % ny]);
      if (cells.isEmpty || cells.last != p) cells.add(p);
    }
    return (path: cells.reversed.toList(), grow: false);
  }

  static bool _strictlyInside(Point p, Rect r) => p.x > r.left && p.x < r.right && p.y > r.top && p.y < r.bottom;

  /// Drops repeated points and middle points of straight runs.
  static List<Point> _simplify(List<Point> p) {
    final out = <Point>[];
    for (final q in p) {
      if (out.isNotEmpty && out.last == q) continue;
      out.add(q);
      while (out.length >= 3) {
        final a = out[out.length - 3], b = out[out.length - 2], c = out.last;
        bool between(double v, double lo, double hi) => v >= math.min(lo, hi) && v <= math.max(lo, hi);
        final collinear = (a.x == b.x && b.x == c.x && between(b.y, a.y, c.y)) || (a.y == b.y && b.y == c.y && between(b.x, a.x, c.x));
        if (!collinear) break;
        out.removeAt(out.length - 2);
      }
    }
    return out;
  }
}

class _MinHeap {
  final List<double> _f = [];
  final List<int> _v = [];
  bool get isNotEmpty => _v.isNotEmpty;

  void push(double f, int v) {
    _f.add(f);
    _v.add(v);
    var i = _v.length - 1;
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_f[p] < _f[i] || (_f[p] == _f[i] && _v[p] <= _v[i])) break;
      _swap(i, p);
      i = p;
    }
  }

  (double, int) pop() {
    final top = (_f[0], _v[0]);
    final lf = _f.removeLast(), lv = _v.removeLast();
    if (_v.isNotEmpty) {
      _f[0] = lf;
      _v[0] = lv;
      var i = 0;
      while (true) {
        final l = 2 * i + 1, r = l + 1;
        var m = i;
        if (l < _v.length && (_f[l] < _f[m] || (_f[l] == _f[m] && _v[l] < _v[m]))) m = l;
        if (r < _v.length && (_f[r] < _f[m] || (_f[r] == _f[m] && _v[r] < _v[m]))) m = r;
        if (m == i) break;
        _swap(i, m);
        i = m;
      }
    }
    return top;
  }

  void _swap(int a, int b) {
    final tf = _f[a];
    _f[a] = _f[b];
    _f[b] = tf;
    final tv = _v[a];
    _v[a] = _v[b];
    _v[b] = tv;
  }
}
