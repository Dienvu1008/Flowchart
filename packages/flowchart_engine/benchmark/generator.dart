import 'dart:math';

import 'package:flowchart_engine/flowchart_engine.dart';

/// A process-shaped diagram: stages in sequence; each stage is a plain step,
/// a decision that splits into two branches and rejoins, or a short chain;
/// every so often a decision loops back to an earlier step. Edges per node
/// are about 1.15, like real flowcharts. [dense] adds random extra edges
/// (about [extra] per node) as a stress case that real diagrams do not reach.
FlowchartDocument generate(int n, int seed, {double extra = 0}) {
  final r = Random(seed);
  final nodes = <FlowNode>[];
  final edges = <FlowEdge>[];
  var y = 0.0;
  FlowNode add(String type, double x, String text) {
    final node = FlowNode(
        id: 'n${nodes.length}',
        type: type,
        position: Point(x, y),
        size: const Size(140, 70),
        text: text,
        laneId: 'l${r.nextInt(4)}',
        tags: r.nextInt(5) == 0 ? ['tag${r.nextInt(10)}'] : const []);
    nodes.add(node);
    return node;
  }

  void link(FlowNode a, FlowNode b, {String? label}) =>
      edges.add(FlowEdge(id: 'e${edges.length}', sourceId: a.id, targetId: b.id, label: label, waypoints: r.nextInt(8) == 0 ? [Point(y, y)] : const []));

  var prev = add('start', 0, 'Start');
  final anchors = <FlowNode>[prev];
  while (nodes.length < n - 1) {
    y += 100;
    final kind = r.nextInt(10);
    if (kind < 5 || nodes.length > n - 5) {
      final s = add('process', 0, 'Step ${nodes.length} with some descriptive text');
      link(prev, s);
      prev = s;
      anchors.add(s);
    } else if (kind < 9) {
      final d = add('decision', 0, 'Check ${nodes.length}?');
      link(prev, d);
      y += 100;
      final a = add('process', -100, 'Yes path ${nodes.length}');
      final b = add('process', 100, 'No path ${nodes.length}');
      link(d, a, label: 'yes');
      link(d, b, label: 'no');
      y += 100;
      final j = add('connector', 0, '');
      link(a, j);
      link(b, j);
      prev = j;
      anchors.add(d);
    } else {
      final d = add('decision', 0, 'Retry ${nodes.length}?');
      link(prev, d);
      link(d, anchors[r.nextInt(anchors.length)], label: 'again');
      prev = d;
    }
  }
  final end = add('end', 0, 'End');
  link(prev, end);
  if (extra > 0) {
    final count = (n * extra).round();
    for (var i = 0; i < count; i++) {
      final a = nodes[r.nextInt(nodes.length)];
      final b = nodes[r.nextInt(nodes.length)];
      link(a, b);
    }
  }
  return FlowchartDocument(
    id: 'bench$n',
    title: 'Benchmark $n',
    createdAt: DateTime.utc(2026),
    nodes: nodes,
    edges: edges,
    lanes: [for (var i = 0; i < 4; i++) FlowLane(id: 'l$i', title: 'Lane $i', order: i, size: 200)],
  );
}
