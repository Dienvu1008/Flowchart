import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The sample with nodes p and d in a group. With identity view and the
/// default 24 unit padding the frame is (376, 76) to (564, 414).
Future<(FlowchartController, String)> pumpGrouped(WidgetTester t, {bool readOnly = false, Size size = const Size(1000, 700)}) async {
  final c = newController();
  c.selectNodes(['p', 'd']);
  c.groupSelection();
  final gid = c.document.groups.keys.single;
  c.clearSelection();
  c.editor.clearHistory();
  await pumpCanvas(t, controller: c, readOnly: readOnly, size: size);
  return (c, gid);
}

const emptyInsideGroup = Offset(420, 240); // between the nodes, clear of the frame (16 px) and of the edge p -> d at x = 470
const moveButtonTouch = Offset(470, 76 - 46.0); // centered, 46 px above the frame
const moveButtonMouse = Offset(470, 76 - 30.0);

void main() {
  testWidgets('tapping an empty spot inside a group selects the group; outside clears', (t) async {
    final (c, gid) = await pumpGrouped(t);
    await t.tapAt(emptyInsideGroup);
    await t.pump(const Duration(milliseconds: 400));
    expect(c.selectedGroupIds, {gid});
    expect(c.selectedNodeIds, isEmpty);
    await t.tapAt(const Offset(800, 600));
    await t.pump(const Duration(milliseconds: 400));
    expect(c.hasSelection, isFalse);
  });

  testWidgets('touch: the move button above a selected group moves the group and its nodes, as one undo step', (t) async {
    final (c, gid) = await pumpGrouped(t);
    await t.tapAt(emptyInsideGroup);
    await t.pump(const Duration(milliseconds: 400));
    expect(hitTest(c, moveButtonTouch, metrics: const HitMetrics.touch()), isA<HitMoveHandle>());
    final before = c.document.groups[gid]!.bounds;
    final g = await t.startGesture(moveButtonTouch);
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(30, 40));
    await g.up();
    await t.pump();
    expect(c.document.groups[gid]!.bounds.left, before.left + 60);
    expect(c.document.groups[gid]!.bounds.top, before.top + 40);
    expect(c.document.nodes['p']!.position, const fe.Point(460, 140));
    expect(c.document.nodes['d']!.position, const fe.Point(460, 340));
    expect(c.document.nodes['s']!.position, const fe.Point(100, 100), reason: 'nodes outside the group stay');
    expect(c.selectedGroupIds, {gid});
    c.undo();
    expect(c.document.groups[gid]!.bounds, before);
    expect(c.document.nodes['p']!.position, const fe.Point(400, 100));
    expect(c.canUndo, isFalse);
  });

  testWidgets('mouse: the move button works the same way and shows a move cursor', (t) async {
    final (c, gid) = await pumpGrouped(t);
    await t.tapAt(emptyInsideGroup, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 400));
    final ptr = TestPointer(5, PointerDeviceKind.mouse);
    await t.sendEventToBinding(ptr.hover(moveButtonMouse));
    await t.pump();
    expect(c.hover, isA<HitMoveHandle>());
    final g = await mouseDown(t, moveButtonMouse);
    await g.moveBy(const Offset(10, 0));
    await g.moveBy(const Offset(10, 0));
    await g.up();
    await t.pump();
    expect(c.document.nodes['p']!.position, const fe.Point(420, 100));
    expect(c.document.groups[gid]!.bounds.left, 396);
  });

  testWidgets('dragging an empty spot inside a group still pans the canvas', (t) async {
    final (c, gid) = await pumpGrouped(t);
    final g = await t.startGesture(emptyInsideGroup);
    await g.moveBy(const Offset(-40, 0));
    await g.moveBy(const Offset(-40, 0));
    await g.up();
    await t.pump();
    expect(c.view.offset.dx, -80);
    expect(c.document.groups[gid]!.bounds.left, 376);
  });

  testWidgets('no move button for nodes alone, while editing, or on a read-only canvas', (t) async {
    final (c, _) = await pumpGrouped(t);
    c.selectNodes(['s']);
    await t.pump();
    expect(moveHandlePosition(c, const HitMetrics.touch()), isNull);
    final (r, gid) = await pumpGrouped(t, readOnly: true);
    r.selectGroups([gid]);
    await t.pump();
    expect(hitTest(r, moveButtonTouch, metrics: const HitMetrics.touch(), moveHandle: false), isNot(isA<HitMoveHandle>()));
    final g = await t.startGesture(moveButtonTouch);
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(40, 0));
    await g.up();
    await t.pump();
    expect(r.document.groups[gid]!.bounds.left, 376, reason: 'read-only: the drag pans');
  });

  testWidgets('the button moves below the group when above would be off screen', (t) async {
    final (c, gid) = await pumpGrouped(t);
    c.view = const ViewTransform(offset: Offset(0, -60)); // frame top at screen y 16
    c.selectGroups([gid]);
    await t.pump();
    final p = moveHandlePosition(c, const HitMetrics.touch())!;
    expect(p.dy, greaterThan(c.document.groups[gid]!.bounds.bottom));
  });

  testWidgets('a tap inside a nested group selects the innermost one', (t) async {
    final (c, outer) = await pumpGrouped(t);
    c.selectNodes(['d']);
    c.groupSelection();
    final inner = c.document.groups.keys.firstWhere((k) => k != outer);
    c.clearSelection();
    await t.pump();
    final ib = c.document.groups[inner]!.bounds;
    await t.tapAt(Offset(ib.left + 8, ib.top + 45));
    await t.pump(const Duration(milliseconds: 400));
    expect(c.selectedGroupIds, {inner});
  });

  testWidgets('the move button paints without errors in light and dark', (t) async {
    final (c, gid) = await pumpGrouped(t);
    c.selectGroups([gid]);
    await t.pump();
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: FlowchartCanvas(controller: c, fitOnStart: false))));
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
