// Runs on a real device or desktop: flutter test integration_test -d <device>
//
// The driver synthesizes the pointer events, so these tests prove that the
// editor works on the real engine, screen and text input of the device. They
// are not a substitute for a person using their fingers; see the Android
// checklist in docs/flowchart/verification.
import 'dart:io';

import 'package:flowchart_demo/main.dart';
import 'package:flowchart_demo/store.dart';
import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/material.dart';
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
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows the sample diagram and its size on this device', (t) async {
    final c = await launch(t);
    final size = t.view.physicalSize / t.view.devicePixelRatio;
    // ignore: avoid_print
    print('DEVICE logical size ${size.width.toStringAsFixed(0)}x${size.height.toStringAsFixed(0)} dpr ${t.view.devicePixelRatio.toStringAsFixed(2)} '
        'canvas ${t.getSize(find.byType(FlowchartCanvas))} scale ${c.view.scale.toStringAsFixed(3)}');
    expect(c.document.nodes.length, 8);
    expect(find.byType(FlowchartCanvas), findsOneWidget);
  });

  testWidgets('touch: tap selects, drag moves, undo restores', (t) async {
    final c = await launch(t);
    final p = screenOf(t, c, 'pay');
    final before = c.document.nodes['pay']!.position;
    await t.tapAt(p);
    await t.pump(const Duration(milliseconds: 400));
    expect(c.selectedNodeIds, {'pay'});
    final g = await t.startGesture(p);
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(30, 20));
    await g.up();
    await t.pumpAndSettle();
    final after = c.document.nodes['pay']!.position;
    expect(after.x, greaterThan(before.x));
    expect(after.y, greaterThan(before.y));
    await t.tap(find.byKey(const ValueKey('tb-undo')));
    await t.pumpAndSettle();
    expect(c.document.nodes['pay']!.position, before);
  });

  testWidgets('touch: one finger pans, two fingers pinch-zoom, document unchanged', (t) async {
    final c = await launch(t);
    final fp = fe.encodeFlowchart(c.document);
    final origin = t.getCenter(find.byType(FlowchartCanvas));
    // Pan from an empty corner.
    final corner = t.getTopLeft(find.byType(FlowchartCanvas)) + const Offset(12, 12);
    final offsetBefore = c.view.offset;
    final g = await t.startGesture(corner);
    await g.moveBy(const Offset(40, 30));
    await g.moveBy(const Offset(20, 10));
    await g.up();
    await t.pumpAndSettle();
    expect((c.view.offset - offsetBefore).distance, greaterThan(50));
    // Pinch out.
    final scaleBefore = c.view.scale;
    final a = await t.startGesture(origin - const Offset(30, 0), pointer: 1);
    final b = await t.startGesture(origin + const Offset(30, 0), pointer: 2);
    await a.moveTo(origin - const Offset(90, 0));
    await b.moveTo(origin + const Offset(90, 0));
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(c.view.scale, closeTo(scaleBefore * 3, scaleBefore * 0.3));
    expect(fe.encodeFlowchart(c.document), fp);
  });

  testWidgets('touch: double tap edits text with the real keyboard path, and saving is one undo step', (t) async {
    final c = await launch(t);
    final p = screenOf(t, c, 'ship');
    await t.tapAt(p);
    await t.pump(const Duration(milliseconds: 100));
    await t.tapAt(p);
    await t.pumpAndSettle();
    final editor = find.descendant(of: find.byType(NodeTextEditor), matching: find.byType(TextField));
    expect(editor, findsOneWidget);
    await t.enterText(editor, 'Ship within 24h');
    await t.pump();
    // Tap an empty spot of the canvas: that saves.
    await t.tapAt(t.getTopLeft(find.byType(FlowchartCanvas)) + const Offset(10, 10));
    await t.pumpAndSettle();
    expect(c.document.nodes['ship']!.text, 'Ship within 24h');
    c.undo();
    expect(c.document.nodes['ship']!.text, 'Ship order');
  });

  testWidgets('touch: dragging from a port of the selected node makes a connection', (t) async {
    final c = await launch(t);
    // Zoom in on the start node so ports are comfortably large.
    c.centerOnNode('start');
    c.zoomBy(1.6);
    await t.pumpAndSettle();
    final start = c.document.nodes['start']!;
    await t.tapAt(screenOf(t, c, 'start'));
    await t.pump(const Duration(milliseconds: 400));
    final port = start.bounds;
    final portDoc = Offset(port.center.x, port.bottom);
    final canvasTopLeft = t.getTopLeft(find.byType(FlowchartCanvas));
    final from = canvasTopLeft + c.view.toScreen(portDoc);
    final edgesBefore = c.document.edges.length;
    final g = await t.startGesture(from);
    await g.moveBy(const Offset(0, 25));
    final stockCenter = screenOf(t, c, 'stock');
    await g.moveTo(stockCenter);
    await g.up();
    await t.pumpAndSettle();
    expect(c.document.edges.length, edgesBefore + 1);
    final e = c.document.edges.values.firstWhere((e) => !{'e1', 'e2', 'e3', 'e4', 'e5', 'e6', 'e7'}.contains(e.id));
    expect((e.sourceId, e.targetId, e.sourcePortId), ('start', 'stock', 'bottom'));
  });

  testWidgets('touch: tap inside a group, then drag its move button: the group and its steps move', (t) async {
    final c = await launch(t);
    // Zoom so the group is comfortably large, then tap an empty spot inside it.
    c.centerOn(c.document.groups['g1']!.bounds.rect);
    c.zoomBy(1.4);
    await t.pumpAndSettle();
    final canvasTopLeft = t.getTopLeft(find.byType(FlowchartCanvas));
    final frame = c.document.groups['g1']!.bounds;
    final pay = c.document.nodes['pay']!.bounds;
    final ship = c.document.nodes['ship']!.bounds;
    // Between "Take payment" and "Ship order", right of the connector.
    final emptyDoc = Offset(pay.right - 10, (pay.bottom + ship.top) / 2);
    await t.tapAt(canvasTopLeft + c.view.toScreen(emptyDoc));
    await t.pump(const Duration(milliseconds: 400));
    expect(c.selectedGroupIds, {'g1'});
    final button = moveHandlePosition(c, const HitMetrics.touch())!;
    final before = {for (final id in ['pay', 'ship', 'done']) id: c.document.nodes[id]!.position};
    final outside = c.document.nodes['stock']!.position;
    final g = await t.startGesture(canvasTopLeft + c.view.toScreen(button));
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(30, 30));
    await g.up();
    await t.pumpAndSettle();
    final dx = c.document.groups['g1']!.bounds.left - frame.left;
    expect(dx, greaterThan(20));
    for (final id in before.keys) {
      expect(c.document.nodes[id]!.position.x - before[id]!.x, closeTo(dx, 1e-6), reason: id);
    }
    expect(c.document.nodes['stock']!.position, outside);
    c.undo();
    expect(c.document.groups['g1']!.bounds, frame);
  });

  testWidgets('F4: a swimlane template, a step dragged to another lane, auto layout, a label edited on the canvas', (t) async {
    final tpl = fe.TemplateLibrary.builtIn().byId('approval')!;
    final c = await launch(t, doc: tpl.instantiate(documentId: 'it-approval', now: DateTime.utc(2026)));
    expect(c.document.lanes.length, 2);
    // Drag "Revise request" (Requester) down into the Manager lane.
    c.centerOnNode('revise');
    await t.pumpAndSettle();
    final manager = fe.laneBands(c.document).firstWhere((b) => b.lane.title == 'Manager');
    final revise = c.document.nodes['revise']!.bounds;
    final canvasTopLeft = t.getTopLeft(find.byType(FlowchartCanvas));
    final from = canvasTopLeft + c.view.toScreen(Offset(revise.center.x, revise.center.y));
    final to = canvasTopLeft + c.view.toScreen(Offset(revise.center.x, (manager.start + manager.end) / 2));
    final g = await t.startGesture(from);
    await g.moveBy(const Offset(0, 20));
    await g.moveTo(to);
    await g.up();
    await t.pumpAndSettle();
    expect(c.document.nodes['revise']!.laneId, manager.lane.id);
    // Auto layout puts every step back inside its lane band.
    c.previewLayout(fe.LayoutDirection.leftToRight);
    c.applyLayoutPreview();
    await t.pumpAndSettle();
    for (final n in c.document.nodesSorted) {
      expect(fe.laneAt(c.document, n.bounds.center), n.laneId, reason: n.id);
    }
    // Double tap the "Yes" connector to rename it.
    final e = c.document.edges.values.firstWhere((x) => x.label == 'Yes');
    c.centerOn(c.routeOf(e.id)!.bounds.rect);
    await t.pumpAndSettle();
    final (mid, _) = c.routeOf(e.id)!.pointAt(0.5);
    final at = canvasTopLeft + c.view.toScreen(Offset(mid.x, mid.y));
    expect(hitTest(c, Offset(mid.x, mid.y), metrics: const HitMetrics.touch()), isA<HitEdge>(),
        reason: 'mid ${Offset(mid.x, mid.y)} route ${c.routeOf(e.id)!.points} hits ${hitTest(c, Offset(mid.x, mid.y), metrics: const HitMetrics.touch()).runtimeType}');
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 100));
    final afterFirst = 'selected edges ${c.selectedEdgeIds} nodes ${c.selectedNodeIds} lanes ${c.selectedLaneIds} groups ${c.selectedGroupIds}';
    await t.tapAt(at);
    await t.pumpAndSettle();
    expect(c.editingEdgeId, e.id, reason: 'after first tap: $afterFirst; after second: editing ${c.editingEdgeId} selected ${c.selectedEdgeIds}');
    final field = find.descendant(of: find.byType(EdgeLabelEditor), matching: find.byType(TextField));
    expect(field, findsOneWidget);
    await t.enterText(field, 'Approved');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(c.document.edges[e.id]!.label, 'Approved');
  });

  testWidgets('touch: long press on a node opens the context menu', (t) async {
    final c = await launch(t);
    final p = screenOf(t, c, 'stock');
    final g = await t.startGesture(p);
    await t.pump(const Duration(milliseconds: 650));
    await g.up();
    await t.pumpAndSettle();
    expect(c.selectedNodeIds, {'stock'});
    expect(find.text('Duplicate'), findsOneWidget);
    await t.tap(find.text('Duplicate'));
    await t.pumpAndSettle();
    expect(c.document.nodes.length, 9);
  });

  testWidgets('shapes sheet adds a node on a narrow screen', (t) async {
    final c = await launch(t);
    final narrow = t.view.physicalSize.width / t.view.devicePixelRatio < 960;
    if (!narrow) return; // the wide layout has no sheet
    await t.tap(find.byKey(const ValueKey('sheet-shapes')));
    await t.pumpAndSettle();
    await t.tap(find.text('Document'));
    await t.pumpAndSettle();
    expect(c.document.nodes.length, 9);
    expect(c.document.nodes[c.selectedNodeIds.single]!.type, 'document');
  });

  testWidgets('PNG export renders on the device', (t) async {
    final c = await launch(t);
    final bytes = await t.runAsync(() => renderFlowchartPng(c.document, scale: 2));
    expect(bytes, isNotNull);
    expect(bytes!.length, greaterThan(2000));
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });
}
