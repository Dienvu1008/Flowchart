// Frame timing on a real device. Measure in profile mode:
//   flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/perf_test.dart -d <device>
// (flutter test runs a debug build, whose timings are not representative).
//
// The driver synthesizes the pointer events, so these tests prove that the
// editor works on the real engine, screen and text input of the device. They
// are not a substitute for a person using their fingers; see the Android
// checklist in docs/flowchart/verification.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flowchart_demo/main.dart';
import 'package:flowchart_demo/store.dart';
import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<FlowchartController> launch(WidgetTester t, {fe.FlowchartDocument? doc}) async {
  final dir = await Directory.systemTemp.createTemp('fcit');
  await t.pumpWidget(FlowchartDemoApp(openStore: () async => FlowchartStore(dir)));
  await t.pumpAndSettle();
  final c = t.widget<FlowchartCanvas>(find.byType(FlowchartCanvas)).controller;
  if (doc != null) {
    c.load(doc);
    await t.pumpAndSettle();
  }
  return c;
}

Offset screenOf(WidgetTester t, FlowchartController c, String nodeId) {
  final center = c.document.nodes[nodeId]!.bounds.center;
  return t.getTopLeft(find.byType(FlowchartCanvas)) + c.view.toScreen(Offset(center.x, center.y));
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('performance: pan and zoom a 1000-node diagram, frame times on this device', (t) async {
    final nodes = <fe.FlowNode>[];
    final edges = <fe.FlowEdge>[];
    for (var i = 0; i < 1000; i++) {
      nodes.add(fe.FlowNode(id: 'n$i', type: i % 7 == 3 ? 'decision' : 'process', position: fe.Point((i % 25) * 190.0, (i ~/ 25) * 120.0), size: const fe.Size(150, 70), text: 'Step $i'));
      if (i > 0) edges.add(fe.FlowEdge(id: 'e$i', sourceId: 'n${i - 1}', targetId: 'n$i'));
    }
    final doc = fe.FlowchartDocument(id: 'perf', title: 'Perf', createdAt: DateTime.utc(2026), nodes: nodes, edges: edges);
    final c = await launch(t, doc: doc);
    final canvas = t.getRect(find.byType(FlowchartCanvas));

    Future<List<ui.FrameTiming>> measure(Future<void> Function() body) async {
      final timings = <ui.FrameTiming>[];
      void cb(List<ui.FrameTiming> f) => timings.addAll(f);
      binding.addTimingsCallback(cb);
      try {
        await body();
        await t.pumpAndSettle();
      } finally {
        binding.removeTimingsCallback(cb);
      }
      return timings;
    }

    Future<void> pan([Offset? from]) async {
      final g = await t.startGesture(from ?? canvas.center);
      for (var i = 0; i < 90; i++) {
        await g.moveBy(Offset(i.isEven ? 6 : -4, i < 45 ? 3 : -3));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
    }

    // 1. Whole diagram in view (overview), pan then zoom.
    final overview = await measure(() async {
      await pan();
      for (var i = 0; i < 60; i++) {
        c.zoomAt(canvas.center - canvas.topLeft, i < 30 ? 1.03 : 0.97);
        await t.pump(const Duration(milliseconds: 16));
      }
    });
    // 2. Actual size (full detail with text), pan over the middle.
    c.centerOnNode('n512');
    c.resetZoom();
    await t.pumpAndSettle();
    // Start in the gap right of node n512, so the finger pans the canvas.
    final n512 = c.document.nodes['n512']!.bounds;
    final gap = canvas.topLeft + c.view.toScreen(Offset(n512.right + 20, n512.center.y));
    final detail = await measure(() => pan(gap));
    // 3. Actual size, drag a node (each step changes the document).
    final nodeCenter = canvas.topLeft + c.view.toScreen(Offset(n512.center.x, n512.center.y));
    final drag = await measure(() => pan(nodeCenter));
    expect(c.document.nodes['n512']!.position, isNot(fe.Point(n512.left, n512.top)));

    String mode() => const bool.fromEnvironment('dart.vm.product') ? 'release' : (const bool.fromEnvironment('dart.vm.profile') ? 'profile' : 'debug');
    double pct(List<double> v, double q) => v[((v.length - 1) * q).round()];
    String row(String name, List<double> v) => '$name p50 ${pct(v, .5).toStringAsFixed(1)} p90 ${pct(v, .9).toStringAsFixed(1)} p99 ${pct(v, .99).toStringAsFixed(1)} max ${v.last.toStringAsFixed(1)}';
    // ignore: avoid_print
    print('PERF semantics enabled on this device: ${t.binding.semanticsEnabled}');
    for (final (name, timings) in [('overview pan+zoom', overview), ('actual size pan', detail), ('actual size node drag', drag)]) {
      expect(timings.length, greaterThan(20));
      final build = [for (final f in timings) f.buildDuration.inMicroseconds / 1000]..sort();
      final raster = [for (final f in timings) f.rasterDuration.inMicroseconds / 1000]..sort();
      // UI and raster threads work in a pipeline; a frame is late when either
      // takes longer than the 16.7 ms budget of a 60 Hz screen.
      final late = timings.where((f) => f.buildDuration.inMicroseconds > 16700 || f.rasterDuration.inMicroseconds > 16700).length;
      // ignore: avoid_print
      print('PERF [$name] 1000 nodes, ${timings.length} frames (${mode()} build)\n'
          'PERF [$name] ${row('ui ms    ', build)}\nPERF [$name] ${row('raster ms', raster)}\nPERF [$name] late frames (ui or raster > 16.7 ms): $late of ${timings.length}');
    }
    // Breakdown at actual size: time each piece of a frame directly.
    final size = t.getSize(find.byType(FlowchartCanvas));
    final theme = FlowchartThemeData.light();
    double timeIt(void Function() f, {int runs = 30}) {
      f();
      final sw = Stopwatch()..start();
      for (var i = 0; i < runs; i++) {
        f();
      }
      return sw.elapsedMicroseconds / 1000 / runs;
    }

    final textCache = TextCache();
    void scene({bool semantics = false}) {
      final rec = ui.PictureRecorder();
      final painter = FlowchartScenePainter(controller: c, theme: theme, textCache: textCache);
      painter.paint(ui.Canvas(rec), size);
      if (semantics) painter.semanticsBuilder(size);
      rec.endRecording().dispose();
    }

    void overlay() {
      final rec = ui.PictureRecorder();
      FlowchartOverlayPainter(controller: c, theme: theme, touch: true).paint(ui.Canvas(rec), size);
      rec.endRecording().dispose();
    }

    final sceneMs = timeIt(scene);
    final semMs = timeIt(() => FlowchartScenePainter(controller: c, theme: theme, textCache: textCache).semanticsBuilder(size));
    final overlayMs = timeIt(overlay);
    final routesMs = timeIt(() {
      for (final e in c.document.edgesSorted) {
        c.routeOf(e.id)!.bounds;
      }
    });
    // ignore: avoid_print
    print('PERF [breakdown at actual size] scene paint ${sceneMs.toStringAsFixed(2)} ms, semantics ${semMs.toStringAsFixed(2)} ms, '
        'overlay ${overlayMs.toStringAsFixed(2)} ms, route lookups+bounds ${routesMs.toStringAsFixed(2)} ms');    expect(c.document.nodes.length, 1000);
  });
}