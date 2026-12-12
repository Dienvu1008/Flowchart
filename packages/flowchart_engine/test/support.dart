import 'dart:math';

import 'package:flowchart_engine/flowchart_engine.dart';

final DateTime t0 = DateTime.utc(2026, 12, 1, 8);

FlowchartDocument emptyDoc({String id = 'fc1'}) => FlowchartDocument(id: id, title: 'T', createdAt: t0);

FlowNode node(String id, String type, double x, double y, {String text = '', double w = 140, double h = 70, String? group, String? lane}) =>
    FlowNode(id: id, type: type, position: Point(x, y), size: Size(w, h), text: text, groupId: group, laneId: lane);

FlowEdge edge(String id, String from, String to, {String? label, String? fromPort, String? toPort, EdgeDirection dir = EdgeDirection.forward}) =>
    FlowEdge(id: id, sourceId: from, targetId: to, label: label, sourcePortId: fromPort, targetPortId: toPort, direction: dir);

/// start -> check? -yes-> done(end), -no-> fix -> check (a loop).
FlowchartDocument loopDoc() => FlowchartDocument(
      id: 'fc1',
      title: 'Loop',
      createdAt: t0,
      nodes: [
        node('s', 'start', 0, 0, text: 'Start'),
        node('d', 'decision', 0, 100, text: 'OK?'),
        node('f', 'process', 200, 100, text: 'Fix'),
        node('e', 'end', 0, 220, text: 'Done'),
      ],
      edges: [
        edge('e1', 's', 'd'),
        edge('e2', 'd', 'e', label: 'yes'),
        edge('e3', 'd', 'f', label: 'no'),
        edge('e4', 'f', 'd'),
      ],
    );

/// A random but valid document built only through operations.
FlowchartDocument randomDoc(int seed, {int nodes = 30, int edges = 45, bool structures = true}) {
  final r = Random(seed);
  final ctx = OpContext(NodeTypeRegistry.builtIn());
  const types = ['start', 'end', 'process', 'decision', 'input', 'output', 'document', 'database', 'subprocess', 'connector', 'manualOperation', 'annotation'];
  var d = FlowchartDocument(id: 'r$seed', title: 'Random $seed', createdAt: t0);
  FlowchartDocument put(FlowOp op) => op.apply(d, ctx).document;
  if (structures) {
    for (var i = 0; i < 3; i++) {
      d = put(PutLane(FlowLane(id: 'l$i', title: 'Lane $i', order: i, size: 160)));
    }
    for (var i = 0; i < 3; i++) {
      d = put(PutGroup(FlowGroup(id: 'g$i', title: 'Group $i', bounds: Rect(i * 100.0, 0, 300, 300), parentId: i == 2 ? 'g0' : null)));
    }
  }
  for (var i = 0; i < nodes; i++) {
    d = put(PutNode(FlowNode(
      id: 'n$i',
      type: types[r.nextInt(types.length)],
      position: Point(r.nextInt(2000) / 4, r.nextInt(2000) / 4),
      size: Size(80 + r.nextInt(100).toDouble(), 40 + r.nextInt(60).toDouble()),
      text: 'Node $i ${r.nextBool() ? 'ünï' : ''}',
      groupId: structures && r.nextInt(4) == 0 ? 'g${r.nextInt(3)}' : null,
      laneId: structures && r.nextInt(3) == 0 ? 'l${r.nextInt(3)}' : null,
    )));
  }
  for (var i = 0; i < edges; i++) {
    final a = 'n${r.nextInt(nodes)}';
    final b = 'n${r.nextInt(nodes)}';
    d = put(PutEdge(FlowEdge(
      id: 'e$i',
      sourceId: a,
      targetId: b,
      label: r.nextInt(3) == 0 ? 'L$i' : null,
      direction: EdgeDirection.values[r.nextInt(4)],
      waypoints: r.nextInt(5) == 0 ? [Point(r.nextInt(400) / 8, r.nextInt(400) / 8)] : const [],
    )));
  }
  return d;
}
