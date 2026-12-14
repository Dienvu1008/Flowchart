// Engine benchmark. Run:  dart run benchmark/bench.dart  [--sizes=100,500,1000,5000]
// For realistic numbers compile first: dart compile exe benchmark/bench.dart -o bench.exe
//
// Measures the engine only (no Flutter). Layout and routing are not part of
// the engine yet (phase F4); their rows are reported as not available.
import 'dart:io';

import 'package:flowchart_engine/flowchart_engine.dart';

import 'generator.dart';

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
  final routing = <String>[];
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
      final reg = NodeTypeRegistry.builtIn();
      final idxMs = time(() => ObstacleIndex(doc), runs: 3);
      final routeAllMs = time(() => const ObstacleRouter().routeAll(doc, reg), runs: 3);
      final basicAllMs = time(() => const BasicRouter().routeAll(doc, reg), runs: 3);
      routing.add('| $label | $n | ${doc.edges.length} | ${f(idxMs)} | ${f(basicAllMs)} | ${f(routeAllMs)} | ${(routeAllMs * 1000 / doc.edges.length).toStringAsFixed(0)} |');

      stdout.writeln('| $label | $n | ${doc.edges.length} | ${(text.length / 1024).toStringAsFixed(0)} | ${f(build)} | ${f(enc)} | ${f(dec)} | ${f(one)} | ${f(hundred)} | ${f(undo)} | '
          '${f(val)} | ${f(search)} | ${f(scc)} | ${f(reach)} | ${((rssAfter - rssBefore) / 1048576).toStringAsFixed(0)} |');
      if (decoded.nodes.length != doc.nodes.length) stdout.writeln('ERROR: decode lost nodes');
    }
  }
  stdout.writeln('\nConnector routing (all edges, medians in ms):\n');
  stdout.writeln('| case | nodes | edges | obstacle index | basic routeAll | obstacle routeAll | us per edge |');
  stdout.writeln('|---|---|---|---|---|---|---|');
  routing.forEach(stdout.writeln);
  stdout.writeln('RSS delta is a rough indication (GC is not forced) and is not a memory limit.');
}
