// F1 spike: is a native Dart layered layout (Sugiyama-style) plus orthogonal
// obstacle-avoiding routing fast and correct enough to build the engine on?
// Throwaway code. Pure Dart, no dependencies. Run: dart run bin/spike.dart
//
// Layout: cycle removal (DFS, ids sorted) -> longest-path layering -> dummy
// nodes for long edges -> barycenter ordering sweeps -> stacked coordinates.
// Routing: A* on a coarse grid with a bend penalty, nodes as obstacles.
import 'dart:math';

class N {
  N(this.id, this.w, this.h);
  final String id;
  final double w, h;
  double x = 0, y = 0;
  Rect get rect => Rect(x, y, w, h);
}

class Rect {
  const Rect(this.x, this.y, this.w, this.h);
  final double x, y, w, h;
  double get r => x + w;
  double get b => y + h;
  bool hits(Rect o) => x < o.r && o.x < r && y < o.b && o.y < b;
}

class E {
  E(this.s, this.t);
  final String s, t;
}

// ---------------------------------------------------------------- layout --

class Layout {
  Layout(this.layerOf, this.order, this.reversed, this.crossingsBefore, this.crossingsAfter);
  final Map<String, int> layerOf;
  final List<List<String>> order;
  final int reversed;
  final int crossingsBefore, crossingsAfter;
}

Layout layer(List<N> nodes, List<E> edges, {int sweeps = 4}) {
  final ids = [for (final n in nodes) n.id]..sort();
  final out = {for (final i in ids) i: <String>[]};
  for (final e in edges) {
    if (e.s != e.t) out[e.s]!.add(e.t);
  }
  for (final l in out.values) {
    l.sort();
  }
  // 1. Cycle removal: DFS in sorted order; an edge to a node on the stack is
  //    a feedback edge and is treated as reversed for layering.
  final state = <String, int>{};
  final feedback = <String>{};
  void dfs(String u) {
    state[u] = 1;
    for (final v in out[u]!) {
      final s = state[v] ?? 0;
      if (s == 1) {
        feedback.add('$u>$v');
      } else if (s == 0) {
        dfs(v);
      }
    }
    state[u] = 2;
  }

  // Iterative guard against deep recursion is not needed at spike scale.
  for (final i in ids) {
    if ((state[i] ?? 0) == 0) dfs(i);
  }
  final dag = <String, List<String>>{for (final i in ids) i: []};
  for (final u in ids) {
    for (final v in out[u]!) {
      if (feedback.contains('$u>$v')) {
        dag[v]!.add(u);
      } else {
        dag[u]!.add(v);
      }
    }
  }
  // 2. Longest-path layering (Kahn).
  final indeg = {for (final i in ids) i: 0};
  for (final l in dag.values) {
    for (final v in l) {
      indeg[v] = indeg[v]! + 1;
    }
  }
  final layerOf = <String, int>{for (final i in ids) i: 0};
  final queue = [for (final i in ids) if (indeg[i] == 0) i];
  while (queue.isNotEmpty) {
    final u = queue.removeAt(0);
    for (final v in dag[u]!) {
      layerOf[v] = max(layerOf[v]!, layerOf[u]! + 1);
      indeg[v] = indeg[v]! - 1;
      if (indeg[v] == 0) queue.add(v);
    }
  }
  // 3. Dummy nodes so every edge spans one layer.
  var dummy = 0;
  final segs = <(String, String)>[];
  for (final u in ids) {
    for (final v in dag[u]!) {
      var prev = u;
      for (var l = layerOf[u]! + 1; l < layerOf[v]!; l++) {
        final d = '#${dummy++}';
        layerOf[d] = l;
        segs.add((prev, d));
        prev = d;
      }
      segs.add((prev, v));
    }
  }
  final depth = layerOf.values.fold(0, max) + 1;
  final layers = List.generate(depth, (_) => <String>[]);
  for (final k in layerOf.keys.toList()..sort()) {
    layers[layerOf[k]!].add(k);
  }
  final up = <String, List<String>>{};
  final down = <String, List<String>>{};
  for (final (a, b) in segs) {
    (down[a] ??= []).add(b);
    (up[b] ??= []).add(a);
  }
  final before = _cross(layers, down);
  // 4. Barycenter sweeps, ties broken by previous position (stable).
  double bary(String id, List<String>? nbrs, Map<String, int> pos) {
    if (nbrs == null || nbrs.isEmpty) return pos[id]!.toDouble();
    return nbrs.map((n) => pos[n]!).reduce((a, b) => a + b) / nbrs.length;
  }

  for (var s = 0; s < sweeps; s++) {
    final downward = s.isEven;
    final range = downward ? List.generate(depth - 1, (i) => i + 1) : List.generate(depth - 1, (i) => depth - 2 - i);
    for (final l in range) {
      final ref = layers[downward ? l - 1 : l + 1];
      final pos = {for (var i = 0; i < ref.length; i++) ref[i]: i};
      final own = {for (var i = 0; i < layers[l].length; i++) layers[l][i]: i};
      final nb = downward ? up : down;
      final keyed = [for (final id in layers[l]) (id, bary(id, nb[id]?.where(pos.containsKey).toList(), pos.isEmpty ? own : {...own, ...pos}))];
      keyed.sort((a, b) {
        final c = a.$2.compareTo(b.$2);
        return c != 0 ? c : own[a.$1]!.compareTo(own[b.$1]!);
      });
      layers[l] = [for (final k in keyed) k.$1];
    }
  }
  return Layout(layerOf, layers, feedback.length, before, _cross(layers, down));
}

int _cross(List<List<String>> layers, Map<String, List<String>> down) {
  var total = 0;
  for (var l = 0; l + 1 < layers.length; l++) {
    final pos = {for (var i = 0; i < layers[l + 1].length; i++) layers[l + 1][i]: i};
    final es = <(int, int)>[
      for (var i = 0; i < layers[l].length; i++)
        for (final t in down[layers[l][i]] ?? const <String>[]) (i, pos[t]!)
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    // Count inversions with a Fenwick tree: O(E log V).
    final m = layers[l + 1].length + 1;
    final bit = List.filled(m + 1, 0);
    var seen = 0;
    for (final e in es) {
      var q = 0;
      for (var i = e.$2 + 1; i > 0; i -= i & -i) {
        q += bit[i];
      }
      total += seen - q;
      for (var i = e.$2 + 1; i <= m; i += i & -i) {
        bit[i]++;
      }
      seen++;
    }
  }
  return total;
}

void place(List<N> nodes, Layout lay, {double gapX = 60, double gapY = 80}) {
  final byId = {for (final n in nodes) n.id: n};
  var y = 0.0;
  for (final layerIds in lay.order) {
    var x = 0.0, h = 0.0;
    for (final id in layerIds) {
      final n = byId[id];
      if (n == null) {
        x += 20 + gapX / 3; // dummy lane
        continue;
      }
      n.x = x;
      n.y = y;
      x += n.w + gapX;
      h = max(h, n.h);
    }
    y += (h == 0 ? 20 : h) + gapY;
  }
}

// --------------------------------------------------------------- routing --

class Router {
  Router(this.nodes, {this.cell = 20});
  final List<N> nodes;
  final double cell;
  late final Map<int, List<N>> _bucket = _buildBuckets();
  static const _bucketSize = 200.0;

  Map<int, List<N>> _buildBuckets() {
    final m = <int, List<N>>{};
    for (final n in nodes) {
      for (var bx = (n.x / _bucketSize).floor(); bx <= (n.rect.r / _bucketSize).floor(); bx++) {
        for (var by = (n.y / _bucketSize).floor(); by <= (n.rect.b / _bucketSize).floor(); by++) {
          (m[bx * 100003 + by] ??= []).add(n);
        }
      }
    }
    return m;
  }

  bool blocked(int cx, int cy, Set<String> ignore) {
    final r = Rect(cx * cell, cy * cell, cell, cell);
    final bx = (r.x / _bucketSize).floor(), by = (r.y / _bucketSize).floor();
    for (final n in _bucket[bx * 100003 + by] ?? const <N>[]) {
      if (ignore.contains(n.id)) continue;
      // Nodes are inflated by one cell so lines keep a readable gap.
      if (Rect(n.x - cell, n.y - cell, n.w + 2 * cell, n.h + 2 * cell).hits(r)) return true;
    }
    return false;
  }

  /// Returns the polyline in document coordinates or null if none exists in
  /// the search window.
  List<(double, double)>? route(N a, N b) {
    final ignore = {a.id, b.id};
    final sx = ((a.x + a.w / 2) / cell).floor(), sy = ((a.rect.b + cell) / cell).floor();
    final tx = ((b.x + b.w / 2) / cell).floor(), ty = ((b.y - cell) / cell).floor();
    final pad = 6;
    final minX = min(sx, tx) - pad, maxX = max(sx, tx) + pad;
    final minY = min(sy, ty) - pad, maxY = max(sy, ty) + pad;
    final w = maxX - minX + 1;
    int key(int x, int y, int d) => ((y - minY) * w + (x - minX)) * 4 + d;
    final g = <int, double>{};
    final from = <int, int>{};
    final heap = _Heap();
    for (var d = 0; d < 4; d++) {
      g[key(sx, sy, d)] = 0;
      heap.push((abs(sx - tx) + abs(sy - ty)).toDouble(), key(sx, sy, d));
    }
    const dx = [1, 0, -1, 0], dy = [0, 1, 0, -1];
    while (heap.isNotEmpty) {
      final k = heap.pop();
      final d = k % 4, cellIdx = k ~/ 4;
      final x = cellIdx % w + minX, y = cellIdx ~/ w + minY;
      if (x == tx && y == ty) {
        final pts = <(int, int)>[];
        var cur = k;
        while (true) {
          final d2 = cur % 4, ci = cur ~/ 4;
          pts.add((ci % w + minX, ci ~/ w + minY));
          final p = from[cur];
          if (p == null) break;
          cur = p;
          if (d2 < 0) break;
        }
        final path = pts.reversed.toList();
        return _simplify(path);
      }
      final gc = g[k]!;
      for (var nd = 0; nd < 4; nd++) {
        if ((nd - d).abs() == 2) continue;
        final nx = x + dx[nd], ny = y + dy[nd];
        if (nx < minX || nx > maxX || ny < minY || ny > maxY) continue;
        if (blocked(nx, ny, ignore)) continue;
        final ng = gc + 1 + (nd == d ? 0 : 3);
        final nk = key(nx, ny, nd);
        if (ng < (g[nk] ?? double.infinity)) {
          g[nk] = ng;
          from[nk] = k;
          heap.push(ng + (abs(nx - tx) + abs(ny - ty)).toDouble(), nk);
        }
      }
    }
    return null;
  }

  List<(double, double)> _simplify(List<(int, int)> p) {
    final o = <(double, double)>[];
    for (var i = 0; i < p.length; i++) {
      if (i > 0 && i < p.length - 1) {
        final a = p[i - 1], b = p[i], c = p[i + 1];
        if ((a.$1 == b.$1 && b.$1 == c.$1) || (a.$2 == b.$2 && b.$2 == c.$2)) continue;
      }
      o.add((p[i].$1 * cell + cell / 2, p[i].$2 * cell + cell / 2));
    }
    return o;
  }
}

int abs(int v) => v < 0 ? -v : v;

class _Heap {
  final _f = <double>[];
  final _v = <int>[];
  bool get isNotEmpty => _v.isNotEmpty;
  void push(double f, int v) {
    _f.add(f);
    _v.add(v);
    var i = _v.length - 1;
    while (i > 0) {
      final p = (i - 1) ~/ 2;
      if (_f[p] <= _f[i]) break;
      _swap(i, p);
      i = p;
    }
  }

  int pop() {
    final top = _v[0];
    final lf = _f.removeLast(), lv = _v.removeLast();
    if (_v.isNotEmpty) {
      _f[0] = lf;
      _v[0] = lv;
      var i = 0;
      while (true) {
        final l = 2 * i + 1, r = l + 1;
        var m = i;
        if (l < _v.length && _f[l] < _f[m]) m = l;
        if (r < _v.length && _f[r] < _f[m]) m = r;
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

// ----------------------------------------------------------------- bench --

/// Process-like random graph: a spine plus forward branches, joins, a few
/// back edges (loops). Deterministic for a seed.
(List<N>, List<E>) makeGraph(int n, double edgeFactor, int seed) {
  final r = Random(seed);
  final nodes = [for (var i = 0; i < n; i++) N('n${i.toString().padLeft(5, '0')}', 120 + r.nextInt(3) * 20, 60)];
  final edges = <E>[];
  for (var i = 1; i < n; i++) {
    edges.add(E(nodes[max(0, i - 1 - r.nextInt(4))].id, nodes[i].id));
  }
  final extra = (n * (edgeFactor - 1)).round();
  for (var k = 0; k < extra; k++) {
    final a = r.nextInt(n), b = r.nextInt(n);
    if (a != b) edges.add(E(nodes[a].id, nodes[b].id)); // may create cycles
  }
  return (nodes, edges);
}

String fingerprint(List<N> nodes) => nodes.map((n) => '${n.id}:${n.x},${n.y}').join('|').hashCode.toString();

void main() {
  print('nodes  edges | layout ms  layers  fb  cross(before->after) | route ms  routed/failed  overlap');
  for (final (n, f) in [(100, 1.3), (500, 1.3), (1000, 1.3), (1000, 2.0), (5000, 1.3)]) {
    final (nodes, edges) = makeGraph(n, f, 42);
    final sw = Stopwatch()..start();
    final lay = layer(nodes, edges);
    place(nodes, lay);
    final tl = sw.elapsedMilliseconds;
    // Determinism: shuffle input order and require identical coordinates.
    final fp = fingerprint(nodes..sort((a, b) => a.id.compareTo(b.id)));
    final (n2, e2) = makeGraph(n, f, 42);
    final lay2 = layer(n2.reversed.toList(), e2.reversed.toList());
    place(n2, lay2);
    final det = fp == fingerprint(n2..sort((a, b) => a.id.compareTo(b.id)));
    // Overlap check on placed nodes.
    var overlap = 0;
    final byY = <int, List<N>>{};
    for (final x in nodes) {
      (byY[x.y.toInt()] ??= []).add(x);
    }
    for (final row in byY.values) {
      row.sort((a, b) => a.x.compareTo(b.x));
      for (var i = 0; i + 1 < row.length; i++) {
        if (row[i].rect.hits(row[i + 1].rect)) overlap++;
      }
    }
    // Routing a sample (up to 600 edges) so the 5000-node case stays quick.
    final byId = {for (final x in nodes) x.id: x};
    final router = Router(nodes);
    final sample = edges.where((e) => e.s != e.t).take(600).toList();
    sw
      ..reset()
      ..start();
    var ok = 0, fail = 0;
    for (final e in sample) {
      final a = byId[e.s]!, b = byId[e.t]!;
      // Route downward edges only here; backward edges need side ports (F4).
      if (b.y <= a.y) continue;
      router.route(a, b) == null ? fail++ : ok++;
    }
    final tr = sw.elapsedMilliseconds;
    print('${n.toString().padLeft(5)} ${edges.length.toString().padLeft(6)} | '
        '${tl.toString().padLeft(8)}  ${lay.order.length.toString().padLeft(6)}  ${lay.reversed.toString().padLeft(3)}  '
        '${lay.crossingsBefore}->${lay.crossingsAfter} | $tr   $ok/$fail  overlap=$overlap  deterministic=$det');
  }
}
