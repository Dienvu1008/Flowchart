import 'dart:ui' as ui;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  group('rendering', () {
    testWidgets('paints the diagram without errors, with and without selection and a draft', (t) async {
      final c = await pumpCanvas(t);
      expect(find.byType(CustomPaint), findsWidgets);
      c.selectNodes(['s']);
      await t.pump();
      c.beginConnection('s', 'right', const Offset(300, 300));
      await t.pump();
      c.cancelGesture();
      c.beginMarquee(const Offset(0, 0));
      c.updateMarquee(const Offset(0, 0), const Offset(200, 200));
      await t.pump();
      expect(t.takeException(), isNull);
    });

    testWidgets('every built-in node type and edge style paints', (t) async {
      final nodes = <fe.FlowNode>[];
      var i = 0;
      for (final type in fe.NodeTypeRegistry.builtIn().types.map((d) => d.id)) {
        nodes.add(node('n$i', type, 20.0 + (i % 4) * 220, 20.0 + (i ~/ 4) * 130, text: type));
        i++;
      }
      final edges = [
        for (final m in fe.RouteMode.values) fe.FlowEdge(id: 'r${m.name}', sourceId: 'n0', targetId: 'n${1 + m.index}', route: m, label: m.name),
        fe.FlowEdge(id: 'dash', sourceId: 'n2', targetId: 'n3', direction: fe.EdgeDirection.both, style: const fe.EdgeStyle(dash: fe.LineDash.dashed, stroke: '#FF0000', width: 3)),
        fe.FlowEdge(id: 'dot', sourceId: 'n4', targetId: 'n5', direction: fe.EdgeDirection.backward, style: const fe.EdgeStyle(dash: fe.LineDash.dotted)),
        fe.FlowEdge(id: 'self', sourceId: 'n6', targetId: 'n6', label: 'again'),
        fe.FlowEdge(id: 'p1', sourceId: 'n7', targetId: 'n8'),
        fe.FlowEdge(id: 'p2', sourceId: 'n7', targetId: 'n8'),
      ];
      await pumpCanvas(t, doc: fe.FlowchartDocument(id: 'all', createdAt: t0, nodes: nodes, edges: edges), size: const Size(1000, 600));
      expect(t.takeException(), isNull);
    });

    testWidgets('semantics: nodes are announced with their type and text, selection is reported, and the canvas is labelled', (t) async {
      final handle = t.ensureSemantics();
      final c = await pumpCanvas(t);
      Map<String, SemanticsData> nodes() {
        final out = <String, SemanticsData>{};
        void walk(SemanticsNode n) {
          final d = n.getSemanticsData();
          if (d.label.isNotEmpty) out[d.label] = d;
          n.visitChildren((child) {
            walk(child);
            return true;
          });
        }

        walk(RendererBinding.instance.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
        return out;
      }

      var labels = nodes();
      expect(labels.keys, containsAll(['Flowchart canvas', 'start: Start', 'process: Work', 'decision: OK?']));
      expect(labels['decision: OK?']!.flagsCollection.isButton, isTrue);
      expect(labels['start: Start']!.flagsCollection.isSelected, isNot(ui.Tristate.isTrue));
      c.selectNodes(['s']);
      await t.pump();
      labels = nodes();
      expect(labels['start: Start']!.flagsCollection.isSelected, ui.Tristate.isTrue);
      handle.dispose();
    });
    testWidgets('a huge diagram only draws what is visible and still renders', (t) async {
      final nodes = [for (var i = 0; i < 3000; i++) node('n$i', 'process', (i % 60) * 200.0, (i ~/ 60) * 120.0, text: 'Step $i')];
      final edges = [for (var i = 0; i < 2999; i++) fe.FlowEdge(id: 'e$i', sourceId: 'n$i', targetId: 'n${i + 1}')];
      final c = await pumpCanvas(t, doc: fe.FlowchartDocument(id: 'big', createdAt: t0, nodes: nodes, edges: edges));
      await t.pump();
      c.fitToContent();
      await t.pump();
      expect(t.takeException(), isNull);
    });
  });

  group('selecting', () {
    testWidgets('tap selects a node; tap on empty canvas clears; tap an edge selects it', (t) async {
      final c = await pumpCanvas(t);
      await t.tapAt(const Offset(160, 130));
      await t.pump(const Duration(milliseconds: 400));
      expect(c.selectedNodeIds, {'s'});
      await t.tapAt(const Offset(310, 131));
      await t.pump(const Duration(milliseconds: 400));
      expect(c.selectedEdgeIds, {'e1'});
      expect(c.selectedNodeIds, isEmpty);
      await t.tapAt(const Offset(800, 600));
      await t.pump(const Duration(milliseconds: 400));
      expect(c.hasSelection, isFalse);
    });

    testWidgets('Shift+click adds to the selection and toggles', (t) async {
      final c = await pumpCanvas(t);
      await t.tapAt(const Offset(160, 130), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 400));
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tapAt(const Offset(470, 135), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 400));
      expect(c.selectedNodeIds, {'s', 'p'});
      await t.tapAt(const Offset(160, 130), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 400));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(c.selectedNodeIds, {'p'});
    });

    testWidgets('mouse drag on empty canvas draws a selection rectangle', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(20, 20));
      await g.moveTo(const Offset(150, 100));
      await t.pump();
      expect(c.marquee, isNotNull);
      await g.moveTo(const Offset(330, 200));
      await g.up();
      await t.pump();
      expect(c.marquee, isNull);
      expect(c.selectedNodeIds, {'s'});
      // The document did not change.
      expect(c.canUndo, isFalse);
    });

    testWidgets('selection rectangle with Shift keeps the earlier selection', (t) async {
      final c = await pumpCanvas(t);
      c.selectNodes(['d']);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      final g = await mouseDown(t, const Offset(20, 20));
      await g.moveTo(const Offset(330, 200));
      await g.up();
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(c.selectedNodeIds, {'s', 'd'});
    });

    testWidgets('touch: long press on empty canvas starts a rectangle selection', (t) async {
      final c = await pumpCanvas(t);
      final g = await t.startGesture(const Offset(20, 20));
      await t.pump(const Duration(milliseconds: 600));
      expect(c.marquee, isNotNull);
      await g.moveTo(const Offset(330, 200));
      await g.up();
      await t.pump();
      expect(c.selectedNodeIds, {'s'});
    });
  });

  group('moving and resizing', () {
    testWidgets('dragging a node moves it by the dragged distance, as one undo step', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(150, 130));
      await g.moveBy(const Offset(10, 0));
      await g.moveBy(const Offset(40, 30));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(150, 130));
      expect(c.selectedNodeIds, {'s'});
      c.undo();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
    });

    testWidgets('dragging with a finger moves a node too', (t) async {
      final c = await pumpCanvas(t);
      final g = await t.startGesture(const Offset(150, 130));
      await g.moveBy(const Offset(30, 20));
      await g.moveBy(const Offset(30, 20));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(160, 140));
    });

    testWidgets('a small wobble while tapping does not move the node', (t) async {
      final c = await pumpCanvas(t);
      final g = await t.startGesture(const Offset(150, 130));
      await g.moveBy(const Offset(3, 2));
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
      expect(c.selectedNodeIds, {'s'});
    });

    testWidgets('snapping puts the node on the grid', (t) async {
      final c = await pumpCanvas(t);
      c.setSnapToGrid(true);
      final g = await mouseDown(t, const Offset(150, 130));
      await g.moveBy(const Offset(10, 0));
      await g.moveBy(const Offset(7, 2));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(120, 100));
    });

    testWidgets('the distance moved in the document does not depend on the zoom', (t) async {
      final c = await pumpCanvas(t);
      c.view = const ViewTransform(scale: 2);
      await t.pump();
      // Node s is drawn at (200,200)-(440,320). Drag 100 screen pixels right.
      final g = await mouseDown(t, const Offset(300, 250));
      await g.moveBy(const Offset(20, 0));
      await g.moveBy(const Offset(80, 0));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(150, 100));
    });

    testWidgets('dragging a selected node moves the whole selection', (t) async {
      final c = await pumpCanvas(t);
      c.selectNodes(['s', 'p']);
      await t.pump();
      final g = await mouseDown(t, const Offset(150, 130));
      await g.moveBy(const Offset(20, 10));
      await g.moveBy(const Offset(10, 10));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(130, 120));
      expect(c.document.nodes['p']!.position, const fe.Point(430, 120));
      expect(c.document.nodes['d']!.position, const fe.Point(400, 300));
    });

    testWidgets('dragging a corner handle resizes the node', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'p');
      final g = await mouseDown(t, const Offset(540, 170));
      await g.moveBy(const Offset(15, 10));
      await g.moveBy(const Offset(25, 20));
      await g.up();
      await t.pump();
      final n = c.document.nodes['p']!;
      expect(n.position, const fe.Point(400, 100));
      expect(n.size, const fe.Size(180, 100));
      c.undo();
      expect(c.document.nodes['p']!.size, const fe.Size(140, 70));
      expect(c.canUndo, isFalse);
    });

    testWidgets('Escape during a drag puts the node back and leaves no history', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(150, 130));
      await g.moveBy(const Offset(60, 40));
      expect(c.document.nodes['s']!.position, const fe.Point(160, 140));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      await g.moveBy(const Offset(20, 0));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
    });

    testWidgets('a second finger during a drag cancels it and starts a pinch', (t) async {
      final c = await pumpCanvas(t);
      final a = await t.startGesture(const Offset(150, 130), pointer: 1);
      await a.moveBy(const Offset(40, 0));
      expect(c.document.nodes['s']!.position.x, 140);
      final b = await t.startGesture(const Offset(600, 500), pointer: 2);
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      await a.up();
      await b.up();
      await t.pump();
      expect(c.canUndo, isFalse);
    });
  });

  group('pan and zoom', () {
    testWidgets('one finger on empty canvas pans and never changes the document', (t) async {
      final c = await pumpCanvas(t);
      final before = fe.encodeFlowchart(c.document);
      final g = await t.startGesture(const Offset(700, 500));
      await g.moveBy(const Offset(-60, -30));
      await g.moveBy(const Offset(-40, -20));
      await g.up();
      await t.pump();
      expect(c.view.offset, const Offset(-100, -50));
      expect(c.view.scale, 1);
      expect(fe.encodeFlowchart(c.document), before);
      expect(c.hasSelection, isFalse);
    });

    testWidgets('pinch zooms around the midpoint', (t) async {
      final c = await pumpCanvas(t);
      final docAtMid = c.view.toDocument(const Offset(450, 300));
      final a = await t.startGesture(const Offset(400, 300), pointer: 1);
      final b = await t.startGesture(const Offset(500, 300), pointer: 2);
      await a.moveTo(const Offset(350, 300));
      await b.moveTo(const Offset(550, 300));
      await a.up();
      await b.up();
      await t.pump();
      expect(c.view.scale, closeTo(2, 1e-9));
      final after = c.view.toDocument(const Offset(450, 300));
      expect((after - docAtMid).distance, lessThan(1e-6));
      expect(c.canUndo, isFalse);
    });

    testWidgets('pinch also pans when both fingers move together', (t) async {
      final c = await pumpCanvas(t);
      final a = await t.startGesture(const Offset(400, 300), pointer: 1);
      final b = await t.startGesture(const Offset(500, 300), pointer: 2);
      await a.moveBy(const Offset(40, 20));
      await b.moveBy(const Offset(40, 20));
      await a.up();
      await b.up();
      await t.pump();
      expect(c.view.scale, closeTo(1, 1e-9));
      expect(c.view.offset.dx, closeTo(40, 1e-6));
      expect(c.view.offset.dy, closeTo(20, 1e-6));
    });

    testWidgets('lifting one finger after a pinch does not jump or drag anything', (t) async {
      final c = await pumpCanvas(t);
      final a = await t.startGesture(const Offset(150, 130), pointer: 1);
      final b = await t.startGesture(const Offset(700, 500), pointer: 2);
      await b.up();
      await a.moveBy(const Offset(80, 0));
      await a.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
    });

    testWidgets('mouse wheel zooms at the cursor', (t) async {
      final c = await pumpCanvas(t);
      const p = Offset(300, 200);
      final docAtCursor = c.view.toDocument(p);
      final ptr = TestPointer(7, PointerDeviceKind.mouse);
      await t.sendEventToBinding(ptr.hover(p));
      await t.sendEventToBinding(ptr.scroll(const Offset(0, -300)));
      await t.pump();
      expect(c.view.scale, greaterThan(2));
      expect((c.view.toDocument(p) - docAtCursor).distance, lessThan(1e-6));
    });

    testWidgets('middle button drag pans; Space + drag pans', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(150, 130), buttons: kMiddleMouseButton);
      await g.moveBy(const Offset(25, 5));
      await g.moveBy(const Offset(25, 5));
      await g.up();
      await t.pump();
      expect(c.view.offset, const Offset(50, 10));
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      await t.sendKeyDownEvent(LogicalKeyboardKey.space);
      final h = await mouseDown(t, const Offset(700, 500));
      await h.moveBy(const Offset(10, 10));
      await h.moveBy(const Offset(10, 10));
      await h.up();
      await t.sendKeyUpEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(c.view.offset, const Offset(70, 30));
    });

    testWidgets('the pan tool makes a drag on a node pan instead of move', (t) async {
      final c = await pumpCanvas(t);
      c.setTool(CanvasTool.pan);
      final g = await t.startGesture(const Offset(150, 130));
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(40, 0));
      await g.up();
      await t.pump();
      expect(c.view.offset.dx, 80);
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
    });

    testWidgets('trackpad pan and zoom gestures change only the view', (t) async {
      final c = await pumpCanvas(t);
      final before = fe.encodeFlowchart(c.document);
      final ptr = TestPointer(9, PointerDeviceKind.trackpad);
      await t.sendEventToBinding(ptr.panZoomStart(const Offset(300, 300)));
      await t.sendEventToBinding(ptr.panZoomUpdate(const Offset(300, 300), pan: const Offset(30, 10), scale: 1.5));
      await t.sendEventToBinding(ptr.panZoomEnd());
      await t.pump();
      expect(c.view.scale, closeTo(1.5, 1e-9));
      expect(fe.encodeFlowchart(c.document), before);
    });

    testWidgets('zoom and pan do not change what is saved', (t) async {
      final c = await pumpCanvas(t);
      final before = fe.encodeFlowchart(c.document);
      c.zoomBy(2);
      c.panBy(const Offset(200, 100));
      c.fitToContent();
      c.selectAll();
      await t.pump();
      expect(fe.encodeFlowchart(c.document), before);
    });
  });

  group('connecting', () {
    testWidgets('dragging from a port of the selected node to another node connects them', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      final g = await mouseDown(t, const Offset(220, 130)); // the Start's right port
      await g.moveBy(const Offset(40, 0));
      await t.pump();
      expect(c.draft, isNotNull);
      await g.moveTo(const Offset(470, 135));
      await t.pump();
      expect(c.draft!.targetNodeId, 'p');
      await g.up();
      await t.pump();
      expect(c.draft, isNull);
      expect(c.document.edges.length, 3); // parallel to the existing s -> p edge
      final e = c.document.edges.values.firstWhere((e) => e.id != 'e1' && e.id != 'e2');
      expect((e.sourceId, e.targetId, e.sourcePortId, e.targetPortId), ('s', 'p', 'right', null));
      expect(c.selectedEdgeIds, {e.id});
    });

    testWidgets('dropping on a specific port records both ports', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      final g = await mouseDown(t, const Offset(220, 130));
      await g.moveBy(const Offset(40, 0));
      await g.moveTo(const Offset(470, 300)); // the Decision's top port
      await t.pump();
      expect(c.draft!.targetPortId, 'top');
      await g.up();
      await t.pump();
      final e = c.document.edges.values.firstWhere((e) => e.targetId == 'd' && e.sourceId == 's');
      expect((e.sourcePortId, e.targetPortId), ('right', 'top'));
    });

    testWidgets('touch: drag from a port connects, with a generous port target', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      // 12 px off the port: too far for a mouse, fine for a finger.
      final g = await t.startGesture(const Offset(232, 130));
      await g.moveBy(const Offset(40, 0));
      await g.moveTo(const Offset(470, 135));
      await g.up();
      await t.pump();
      expect(c.document.edges.length, 3);
    });

    testWidgets('releasing on empty canvas makes nothing and a cancel does too', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      final g = await mouseDown(t, const Offset(220, 130));
      await g.moveBy(const Offset(40, 0));
      await g.moveTo(const Offset(800, 600));
      await g.up();
      await t.pump();
      expect(c.document.edges.length, 2);
      final h = await mouseDown(t, const Offset(220, 130));
      await h.moveBy(const Offset(40, 0));
      await h.moveTo(const Offset(470, 135));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await h.up();
      await t.pump();
      expect(c.document.edges.length, 2);
      expect(c.draft, isNull);
    });

    testWidgets('a connection is one undo step', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      final g = await mouseDown(t, const Offset(220, 130));
      await g.moveBy(const Offset(40, 0));
      await g.moveTo(const Offset(470, 135));
      await g.up();
      await t.pump();
      c.undo();
      expect(c.document.edges.length, 2);
      expect(c.canUndo, isFalse);
    });
  });

  group('editing text', () {
    testWidgets('double tap opens an editor over the node; Ctrl+Enter saves; one undo step', (t) async {
      final c = await pumpCanvas(t);
      await t.tapAt(const Offset(160, 130));
      await t.pump(const Duration(milliseconds: 100));
      await t.tapAt(const Offset(160, 130));
      await t.pump();
      expect(find.byType(TextField), findsOneWidget);
      expect(c.editingNodeId, 's');
      await t.pump();
      await t.enterText(find.byType(TextField), 'Begin here');
      await chord(t, LogicalKeyboardKey.enter, ctrl: true);
      await t.pump();
      expect(find.byType(TextField), findsNothing);
      expect(c.document.nodes['s']!.text, 'Begin here');
      c.undo();
      expect(c.document.nodes['s']!.text, 'Start');
      expect(c.canUndo, isFalse);
    });

    testWidgets('two taps far apart in time are not a double tap', (t) async {
      await pumpCanvas(t);
      await t.tapAt(const Offset(160, 130));
      await t.pump(const Duration(milliseconds: 600));
      await t.tapAt(const Offset(160, 130));
      await t.pump();
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('Escape discards the edit', (t) async {
      final c = await pumpCanvas(t);
      c.beginEdit('p');
      await t.pump();
      await t.pump();
      await t.enterText(find.byType(TextField), 'discard me');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(find.byType(TextField), findsNothing);
      expect(c.document.nodes['p']!.text, 'Work');
      expect(c.canUndo, isFalse);
    });

    testWidgets('clicking elsewhere saves the edit', (t) async {
      final c = await pumpCanvas(t);
      c.beginEdit('p');
      await t.pump();
      await t.pump();
      await t.enterText(find.byType(TextField), 'Saved by click');
      await t.tapAt(const Offset(800, 600));
      await t.pump();
      await t.pump();
      expect(c.document.nodes['p']!.text, 'Saved by click');
    });

    testWidgets('multi-line text is kept', (t) async {
      final c = await pumpCanvas(t);
      c.beginEdit('p');
      await t.pump();
      await t.pump();
      await t.enterText(find.byType(TextField), 'Line one\nLine two');
      await chord(t, LogicalKeyboardKey.enter, ctrl: true);
      expect(c.document.nodes['p']!.text, 'Line one\nLine two');
    });

    testWidgets('canvas shortcuts are not active while typing', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'p');
      c.beginEdit('p');
      await t.pump();
      await t.pump();
      await t.enterText(find.byType(TextField), 'abc');
      await chord(t, LogicalKeyboardKey.keyD, ctrl: true); // would duplicate on the canvas
      await t.sendKeyEvent(LogicalKeyboardKey.delete); // would delete the node on the canvas
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(c.document.nodes.length, 3);
      expect(c.editingNodeId, 'p');
    });

    testWidgets('F2 and Enter start editing the selected node', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'd');
      await t.sendKeyEvent(LogicalKeyboardKey.f2);
      await t.pump();
      expect(c.editingNodeId, 'd');
      c.cancelEdit();
      await t.pump();
      await tapNode(t, c, 'p');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(c.editingNodeId, 'p');
    });
  });

  group('keyboard', () {
    testWidgets('Delete removes the selection and its edges; Ctrl+Z and Ctrl+Shift+Z undo and redo', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'p');
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      expect(c.document.nodes.keys.toSet(), {'s', 'd'});
      expect(c.document.edges, isEmpty);
      await chord(t, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(c.document.nodes.length, 3);
      expect(c.document.edges.length, 2);
      await chord(t, LogicalKeyboardKey.keyZ, ctrl: true, shift: true);
      expect(c.document.nodes.length, 2);
      await chord(t, LogicalKeyboardKey.keyY, ctrl: true);
      expect(c.document.nodes.length, 2);
    });

    testWidgets('Backspace also deletes', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'd');
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(c.document.nodes.containsKey('d'), isFalse);
    });

    testWidgets('Ctrl+A selects all; Escape clears the selection', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      await chord(t, LogicalKeyboardKey.keyA, ctrl: true);
      expect(c.selectedNodeIds.length, 3);
      expect(c.selectedEdgeIds.length, 2);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(c.hasSelection, isFalse);
    });

    testWidgets('Ctrl+C, Ctrl+V, Ctrl+X and Ctrl+D', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'p');
      await chord(t, LogicalKeyboardKey.keyC, ctrl: true);
      await chord(t, LogicalKeyboardKey.keyV, ctrl: true);
      expect(c.document.nodes.length, 4);
      await chord(t, LogicalKeyboardKey.keyD, ctrl: true);
      expect(c.document.nodes.length, 5);
      await chord(t, LogicalKeyboardKey.keyX, ctrl: true);
      expect(c.document.nodes.length, 4);
      await chord(t, LogicalKeyboardKey.keyV, ctrl: true);
      expect(c.document.nodes.length, 5);
    });

    testWidgets('the Command (meta) key works like Ctrl', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 'p');
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyD);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pump();
      expect(c.document.nodes.length, 4);
    });

    testWidgets('arrow keys nudge the selection; with nothing selected they pan', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(c.document.nodes['s']!.position.x, 101);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(c.document.nodes['s']!.position.y, 105);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      final before = c.view.offset;
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
      expect(c.view.offset.dx, greaterThan(before.dx));
    });

    testWidgets('Tab walks through nodes; Shift+Tab goes back', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(c.selectedNodeIds, {'p'});
      await chord(t, LogicalKeyboardKey.tab, shift: true);
      expect(c.selectedNodeIds, {'s'});
    });

    testWidgets('Ctrl+G groups, Ctrl+Shift+G ungroups', (t) async {
      final c = await pumpCanvas(t);
      await tapNode(t, c, 's');
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tapNode(t, c, 'p');
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await chord(t, LogicalKeyboardKey.keyG, ctrl: true);
      expect(c.document.groups.length, 1);
      await chord(t, LogicalKeyboardKey.keyG, ctrl: true, shift: true);
      expect(c.document.groups, isEmpty);
    });

    testWidgets('Ctrl+0 fits to screen, Ctrl+= and Ctrl+- zoom, Ctrl+1 resets', (t) async {
      final c = await pumpCanvas(t);
      await chord(t, LogicalKeyboardKey.equal, ctrl: true);
      expect(c.view.scale, closeTo(1.25, 1e-9));
      await chord(t, LogicalKeyboardKey.minus, ctrl: true);
      expect(c.view.scale, closeTo(1, 1e-9));
      await chord(t, LogicalKeyboardKey.digit0, ctrl: true);
      expect(c.view.scale, isNot(1));
      await chord(t, LogicalKeyboardKey.digit1, ctrl: true);
      expect(c.view.scale, closeTo(1, 1e-9));
    });
  });

  group('context menu and long press', () {
    testWidgets('touch: long press on a node selects it and asks for a context menu', (t) async {
      final requests = <FlowchartContextMenuRequest>[];
      final c = await pumpCanvas(t, onMenu: requests.add);
      final g = await t.startGesture(const Offset(470, 135));
      await t.pump(const Duration(milliseconds: 600));
      await g.up();
      await t.pump();
      expect(requests.length, 1);
      expect((requests.single.hit as HitNode).id, 'p');
      expect(c.selectedNodeIds, {'p'});
      expect(requests.single.documentPoint, const Offset(470, 135));
    });

    testWidgets('a long press that drifts is a drag, not a menu', (t) async {
      final requests = <FlowchartContextMenuRequest>[];
      final c = await pumpCanvas(t, onMenu: requests.add);
      final g = await t.startGesture(const Offset(470, 135));
      await g.moveBy(const Offset(40, 0));
      await t.pump(const Duration(milliseconds: 600));
      await g.up();
      await t.pump();
      expect(requests, isEmpty);
      expect(c.document.nodes['p']!.position.x, 440);
    });

    testWidgets('mouse right click opens the request, and selects an unselected node first', (t) async {
      final requests = <FlowchartContextMenuRequest>[];
      final c = await pumpCanvas(t, onMenu: requests.add);
      final g = await mouseDown(t, const Offset(470, 135), buttons: kSecondaryMouseButton);
      await g.up();
      await t.pump();
      expect(requests.length, 1);
      expect(c.selectedNodeIds, {'p'});
    });

    testWidgets('the built-in menu shows node actions and runs them', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(470, 135), buttons: kSecondaryMouseButton);
      await g.up();
      await t.pumpAndSettle();
      expect(find.text('Duplicate'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await t.tap(find.text('Duplicate'));
      await t.pumpAndSettle();
      expect(c.document.nodes.length, 4);
    });

    testWidgets('the built-in menu on empty canvas offers to add a step there', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(800, 500), buttons: kSecondaryMouseButton);
      await g.up();
      await t.pumpAndSettle();
      await t.tap(find.text('Add step here'));
      await t.pumpAndSettle();
      expect(c.document.nodes.length, 4);
      final added = c.document.nodes[c.selectedNodeIds.single]!;
      expect((added.bounds.center.x - 800).abs(), lessThanOrEqualTo(11));
    });
  });

  group('read only', () {
    testWidgets('can pan, zoom and select but not move, delete, edit or connect', (t) async {
      final c = await pumpCanvas(t, readOnly: true);
      final g = await mouseDown(t, const Offset(150, 130));
      await g.moveBy(const Offset(60, 0));
      await g.moveBy(const Offset(10, 0));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.view.offset.dx, 70);
      await tapNode(t, c, 'p');
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await chord(t, LogicalKeyboardKey.keyD, ctrl: true);
      await t.tapAt(const Offset(470, 135));
      await t.pump(const Duration(milliseconds: 100));
      await t.tapAt(const Offset(470, 135));
      await t.pump();
      expect(c.document.nodes.length, 3);
      expect(find.byType(TextField), findsNothing);
      expect(c.canUndo, isFalse);
    });
  });

  group('hover', () {
    testWidgets('hovering a node shows its ports and the cursor follows what is under it', (t) async {
      final c = await pumpCanvas(t);
      final ptr = TestPointer(3, PointerDeviceKind.mouse);
      await t.sendEventToBinding(ptr.hover(const Offset(470, 135)));
      await t.pump();
      expect(c.hover, isA<HitNode>());
      await t.sendEventToBinding(ptr.hover(const Offset(900, 600)));
      await t.pump();
      expect(c.hover, isA<HitNone>());
    });
  });

  group('responsive', () {
    for (final size in [const Size(360, 640), const Size(1280, 800), const Size(2560, 1440)]) {
      testWidgets('canvas fits and fits-to-screen shows everything at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        final c = await pumpCanvas(t, size: size);
        c.fitToContent();
        await t.pump();
        final vis = c.visibleDocumentRect;
        for (final n in c.document.nodes.values) {
          final b = n.bounds.rect;
          expect(vis.contains(b.topLeft) && vis.contains(b.bottomRight), isTrue, reason: '${n.id} at $size');
        }
        expect(c.viewportSize, size);
      });
    }

    testWidgets('on a high-density screen document and screen positions still agree', (t) async {
      t.view.physicalSize = const Size(2000, 1400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final c = newController();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartCanvas(controller: c, fitOnStart: false))));
      c.view = const ViewTransform();
      await t.pump();
      final g = await mouseDown(t, const Offset(150, 130));
      await g.moveBy(const Offset(10, 0));
      await g.moveBy(const Offset(40, 0));
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.position.x, 150);
    });
  });

  group('export', () {
    testWidgets('PNG export is rendered from the model: size follows content, nodes are painted, outside is transparent', (t) async {
      await t.runAsync(() async {
        final doc = sampleDoc();
        final image = await renderFlowchartImage(doc, scale: 1, padding: 10, transparent: true);
        // Content spans x 100..540 and y 100..390, so 440x290 plus 10 padding on each side.
        expect(image.width, 460);
        expect(image.height, 310);
        final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        int alphaAt(int x, int y) => data.getUint8((y * image.width + x) * 4 + 3);
        expect(alphaAt(2, 2), 0, reason: 'padding is transparent');
        // Inside node p (document 470,135 maps to 470-100+10, 135-100+10).
        expect(alphaAt(380, 45), 255);
        final png = await renderFlowchartPng(doc, scale: 2);
        expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
        image.dispose();
      });
    });

    testWidgets('export of an empty diagram and of a very large one do not fail', (t) async {
      await t.runAsync(() async {
        final empty = await renderFlowchartImage(fe.FlowchartDocument(id: 'e', createdAt: t0), scale: 1);
        expect(empty.width, greaterThan(0));
        final huge = fe.FlowchartDocument(id: 'h', createdAt: t0, nodes: [node('a', 'process', 0, 0), node('b', 'process', 60000, 40000)]);
        final img = await renderFlowchartImage(huge, scale: 2, padding: 0);
        expect(img.width, lessThanOrEqualTo(maxExportPixels));
        expect(img.height, lessThanOrEqualTo(maxExportPixels));
      });
    });

    testWidgets('an explicit dark export theme paints a dark background', (t) async {
      await t.runAsync(() async {
        final image = await renderFlowchartImage(sampleDoc(), scale: 1, padding: 10, theme: FlowchartThemeData.dark());
        final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        expect(data.getUint8(0), lessThan(60)); // top-left pixel red channel: dark
        final light = await renderFlowchartImage(sampleDoc(), scale: 1, padding: 10);
        final ld = (await light.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        expect(ld.getUint8(0), greaterThan(200));
      });
    });
  });
}
