// Per-edge cost of the obstacle router. Run compiled:
//   dart compile exe benchmark/route_probe.dart -o probe.exe && probe.exe
import 'dart:io';

import 'package:flowchart_engine/flowchart_engine.dart';

import 'generator.dart';

void main(List<String> args) {
  final reg = NodeTypeRegistry.builtIn();
  stdout.writeln('| layout case | nodes | edges | layout ms | ranks | feedback edges | crossings |');
  stdout.writeln('|---|---|---|---|---|---|---|');
  for (final (label, extra) in [('process-shaped', 0.0), ('dense stress', 2.0), ('spread grid', -1.0)]) {
    for (final n in [100, 1000, 5000]) {
      final doc = extra < 0 ? spreadGrid(n, 7) : generate(n, 42, extra: extra);
      layeredLayout(doc, registry: reg); // warm-up
      final sw = Stopwatch()..start();
      final r = layeredLayout(doc, registry: reg);
      final ms = sw.elapsedMilliseconds;
      // Count ranks along the flow actually used (lanes can switch it to left-right).
      final horizontal = r.direction == LayoutDirection.leftToRight || r.direction == LayoutDirection.rightToLeft;
      final ranks = {
        for (final e in r.positions.entries) horizontal ? e.value.x + doc.nodes[e.key]!.size.width / 2 : e.value.y + doc.nodes[e.key]!.size.height / 2
      }.length;
      stdout.writeln('| $label | $n | ${doc.edges.length} | $ms | $ranks | ${r.feedbackEdges} | ${r.crossings} |');
    }
  }
  stdout.writeln();
  const router = ObstacleRouter();
  stdout.writeln('| case | nodes | edges | total ms | p50 us | p99 us | max us | blocked | rerouted clear | fallback |');
  stdout.writeln('|---|---|---|---|---|---|---|---|---|---|');
  for (final (label, extra) in [('process-shaped', 0.0), ('dense stress', 2.0), ('spread grid', -1.0)]) {
    for (final n in [100, 1000, 5000]) {
      final doc = extra < 0 ? spreadGrid(n, 7) : generate(n, 42, extra: extra);
      final idx = ObstacleIndex(doc);
      final times = <int>[];
      var blocked = 0, clear = 0;
      final total = Stopwatch()..start();
      for (final e in doc.edgesSorted) {
        final s = doc.nodes[e.sourceId]!, t = doc.nodes[e.targetId]!;
        final sw = Stopwatch()..start();
        final p = router.route(s, t, e, reg, idx);
        times.add(sw.elapsedMicroseconds);
        final simple = const BasicRouter().route(s, t, e, reg);
        if (!identical(p, simple) && p.points.join() != simple.points.join()) {
          blocked++;
          clear++;
        } else if (_crossesOther(doc, idx, e, simple.points)) {
          blocked++;
        }
      }
      total.stop();
      times.sort();
      int pct(double q) => times[((times.length - 1) * q).round()];
      stdout.writeln('| $label | $n | ${doc.edges.length} | ${total.elapsedMilliseconds} | ${pct(.5)} | ${pct(.99)} | ${times.last} | $blocked | $clear | ${blocked - clear} |');
    }
  }
}

/// A grid of nodes with room between them and random edges: the case the
/// router is for.
FlowchartDocument spreadGrid(int n, int seed) {
  var x = seed;
  int next(int m) => (x = (x * 1103515245 + 12345) & 0x7fffffff) % m;
  final cols = 40;
  final nodes = [for (var i = 0; i < n; i++) FlowNode(id: 'n$i', type: 'process', position: Point((i % cols) * 240.0 + next(30), (i ~/ cols) * 160.0 + next(30)), size: const Size(140, 70))];
  final edges = <FlowEdge>[];
  for (var i = 0; i < n; i++) {
    // Mostly local edges (to a nearby node), some longer.
    final j = next(10) < 8 ? (i + 1 + next(cols + 2)) % n : next(n);
    edges.add(FlowEdge(id: 'e$i', sourceId: 'n$i', targetId: 'n$j'));
  }
  return FlowchartDocument(id: 'grid$n', createdAt: DateTime.utc(2026), nodes: nodes, edges: edges);
}

bool _crossesOther(FlowchartDocument d, ObstacleIndex idx, FlowEdge e, List<Point> p) {
  for (var i = 1; i < p.length; i++) {
    final a = p[i - 1], b = p[i];
    final box = Rect.fromLTRB(a.x < b.x ? a.x : b.x, a.y < b.y ? a.y : b.y, a.x > b.x ? a.x : b.x, a.y > b.y ? a.y : b.y);
    for (final (id, r) in idx.query(box)) {
      if (id == e.sourceId || id == e.targetId) continue;
      final inside = a.x == b.x
          ? a.x > r.left && a.x < r.right && (a.y > b.y ? a.y : b.y) > r.top && (a.y < b.y ? a.y : b.y) < r.bottom
          : a.y > r.top && a.y < r.bottom && (a.x > b.x ? a.x : b.x) > r.left && (a.x < b.x ? a.x : b.x) < r.right;
      if (inside) return true;
    }
  }
  return false;
}
