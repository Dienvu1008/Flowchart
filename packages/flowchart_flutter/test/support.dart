import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 12, 1);

fe.FlowNode node(String id, String type, double x, double y, {double w = 140, double h = 70, String text = ''}) =>
    fe.FlowNode(id: id, type: type, position: fe.Point(x, y), size: fe.Size(w, h), text: text);

/// start `s` (100,100 120x60) -> process `p` (400,100 140x70) -> decision `d` (400,300 140x90).
fe.FlowchartDocument sampleDoc() => fe.FlowchartDocument(
      id: 'fc1',
      title: 'Sample',
      createdAt: t0,
      nodes: [
        node('s', 'start', 100, 100, w: 120, h: 60, text: 'Start'),
        node('p', 'process', 400, 100, text: 'Work'),
        node('d', 'decision', 400, 300, h: 90, text: 'OK?'),
      ],
      edges: [
        fe.FlowEdge(id: 'e1', sourceId: 's', targetId: 'p'),
        fe.FlowEdge(id: 'e2', sourceId: 'p', targetId: 'd', label: 'then'),
      ],
    );

FlowchartController newController([fe.FlowchartDocument? doc]) =>
    FlowchartController(document: doc ?? sampleDoc(), ids: fe.SequentialIdGenerator(100))..setSnapToGrid(false);

/// Shows a canvas filling a [size] window. The view is the identity, so
/// document coordinates equal screen coordinates.
Future<FlowchartController> pumpCanvas(
  WidgetTester t, {
  fe.FlowchartDocument? doc,
  Size size = const Size(1000, 700),
  bool readOnly = false,
  void Function(FlowchartContextMenuRequest)? onMenu,
  FlowchartController? controller,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = controller ?? newController(doc);
  addTearDown(c.dispose);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(body: FlowchartCanvas(controller: c, fitOnStart: false, readOnly: readOnly, onContextMenu: onMenu)),
  ));
  c.view = const ViewTransform();
  await t.pump();
  return c;
}

Future<TestGesture> mouseDown(WidgetTester t, Offset p, {int buttons = kPrimaryMouseButton}) => t.startGesture(p, kind: PointerDeviceKind.mouse, buttons: buttons);

/// A key chord such as Ctrl+Shift+Z.
Future<void> chord(WidgetTester t, LogicalKeyboardKey key, {bool ctrl = false, bool shift = false}) async {
  if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(key);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pump();
}

/// Selects node [id] with a tap, which also gives the canvas keyboard focus.
Future<void> tapNode(WidgetTester t, FlowchartController c, String id) async {
  await t.tapAt(c.view.toScreen(c.document.nodes[id]!.bounds.center.offset));
  await t.pump(const Duration(milliseconds: 400)); // longer than the double-tap window
}
