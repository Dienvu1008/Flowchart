// Engine benchmark. Run:  dart run benchmark/bench.dart  [--sizes=100,500,1000,5000]
// For realistic numbers compile first: dart compile exe benchmark/bench.dart -o bench.exe
//
// Measures the engine only (no Flutter). Layout and routing are not part of
// the engine yet (phase F4); their rows are reported as not available.
import 'dart:io';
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

double ms(Stopwatch sw) => sw.elapsedMicroseconds / 1000;

/// Median of [runs] timings of [body], in milliseconds.
double time(void Function() body, {int runs = 5}) {
  final t = <double>[];
  body(); // warm-up
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    body();
    t.add(ms(sw));
  }
  t.sort();
  return t[t.length ~/ 2];
}

String f(double v) => v < 10 ? v.toStringAsFixed(2) : v.toStringAsFixed(1);

void main(List<String> args) {
  final sizes = [
    for (final a in args)
      if (a.startsWith('--sizes=')) ...a.substring(8).split(',').map(int.parse)
  ];
  final run = sizes.isEmpty ? [100, 500, 1000, 5000] : sizes;
  stdout.writeln('Dart ${Platform.version.split(' ').first} on ${Platform.operatingSystem}, ${Platform.numberOfProcessors} cores; '
      '${Platform.resolvedExecutable.endsWith('dart.exe') ? 'JIT (dart run)' : 'AOT/exe'}');
  stdout.writeln('Times are medians in milliseconds.\n');
  stdout.writeln('| case | nodes | edges | json KB | build | encode | decode | move 1 node | move 100 nodes | undo | validate | search | SCC+components | reach from start | RSS delta MB |');
  stdout.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|');
  for (final (label, extra) in [('process-shaped', 0.0), ('dense stress', 2.0)]) {
    for (final n in run) {
      final rssBefore = ProcessInfo.currentRss;
      final sbBuild = Stopwatch()..start();
      final doc = generate(n, 42, extra: extra);
      final build = ms(sbBuild);
      final text = encodeFlowchart(doc);
      final enc = time(() => encodeFlowchart(doc));
      final dec = time(() => decodeFlowchart(text));
      final decoded = (decodeFlowchart(text) as Decoded).document;
      final rssAfter = ProcessInfo.currentRss;

      final ctx = OpContext(NodeTypeRegistry.builtIn());
      final cmd = FlowCommands(NodeTypeRegistry.builtIn(), SequentialIdGenerator());
      final one = time(() => cmd.moveNodes(doc, ['n${n ~/ 2}'], const Point(3, 0)).apply(doc, ctx), runs: 15);
      final ids = [for (var i = 0; i < 100; i++) 'n${(i * 7) % n}'];
      final hundred = time(() => cmd.moveNodes(doc, ids, const Point(3, 0)).apply(doc, ctx));
      final outcome = cmd.moveNodes(doc, ids, const Point(3, 0)).apply(doc, ctx);
      final undo = time(() => outcome.inverse.apply(outcome.document, ctx));
      final val = time(() => validateFlowchart(doc, profile: DiagramProfile.process), runs: 3);
      final search = time(() => searchFlowchart(doc, const SearchQuery('step')));
      final scc = time(() {
        final g = FlowGraph(doc);
        g.stronglyConnectedComponents();
        g.weakComponents();
      }, runs: 3);
      final reach = time(() => FlowGraph(doc).reachableFrom(['n0']), runs: 3);

      stdout.writeln('| $label | $n | ${doc.edges.length} | ${(text.length / 1024).toStringAsFixed(0)} | ${f(build)} | ${f(enc)} | ${f(dec)} | ${f(one)} | ${f(hundred)} | ${f(undo)} | '
          '${f(val)} | ${f(search)} | ${f(scc)} | ${f(reach)} | ${((rssAfter - rssBefore) / 1048576).toStringAsFixed(0)} |');
      if (decoded.nodes.length != doc.nodes.length) stdout.writeln('ERROR: decode lost nodes');
    }
  }
  stdout.writeln('\nNot available in the engine yet (phase F4): layout, connector routing.');
  stdout.writeln('RSS delta is a rough indication (GC is not forced) and is not a memory limit.');
}
