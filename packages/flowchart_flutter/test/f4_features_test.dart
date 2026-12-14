import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The sample with two horizontal lanes: "A" (y 0..300) holds s and p,
/// "B" (y 300..600) holds d.
fe.FlowchartDocument laned() {
  final ctx = fe.OpContext(fe.NodeTypeRegistry.builtIn());
  var d = sampleDoc();
  d = fe.PutLane(fe.FlowLane(id: 'la', title: 'A', order: 0, size: 300)).apply(d, ctx).document;
  d = fe.PutLane(fe.FlowLane(id: 'lb', title: 'B', order: 1, size: 300)).apply(d, ctx).document;
  for (final (n, l) in [('s', 'la'), ('p', 'la'), ('d', 'lb')]) {
    d = fe.PutNode(d.nodes[n]!.copyWith(laneId: l)).apply(d, ctx).document;
  }
  return d;
}

Widget host(FlowchartController c) => MaterialApp(
      home: Scaffold(
        body: Row(children: [
          Expanded(child: FlowchartCanvas(controller: c, fitOnStart: false)),
          SizedBox(width: 300, child: FlowchartPropertiesPanel(controller: c)),
        ]),
      ),
    );

Future<FlowchartController> pumpHost(WidgetTester t, {fe.FlowchartDocument? doc}) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = newController(doc);
  addTearDown(c.dispose);
  await t.pumpWidget(host(c));
  c.view = const ViewTransform(offset: Offset(60, 40));
  await t.pump();
  return c;
}

Offset scr(FlowchartController c, Offset doc) => c.view.toScreen(doc);

void main() {
  group('swimlanes', () {
    testWidgets('lanes paint; tapping a lane title strip selects the lane', (t) async {
      final c = await pumpCanvas(t, doc: laned());
      c.view = const ViewTransform(offset: Offset(200, 20));
      await t.pump();
      expect(t.takeException(), isNull);
      final (from, _) = fe.laneExtent(c.document, header: laneHeaderSize);
      await t.tapAt(scr(c, Offset(from + 10, 450)));
      await t.pump(const Duration(milliseconds: 400));
      expect(c.selectedLaneIds, {'lb'});
      expect(c.singleSelectedLane!.title, 'B');
    });

    testWidgets('dragging a step into another lane band moves it to that lane, in the same undo step', (t) async {
      final c = await pumpCanvas(t, doc: laned());
      final g = await mouseDown(t, const Offset(150, 130)); // s, in lane A
      await g.moveBy(const Offset(0, 20));
      await g.moveBy(const Offset(0, 250)); // centre now at y 400: lane B
      await g.up();
      await t.pump();
      expect(c.document.nodes['s']!.laneId, 'lb');
      c.undo();
      expect(c.document.nodes['s']!.laneId, 'la');
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
    });

    test('a step added inside a lane band joins it; deleting a lane keeps its steps', () {
      final c = newController(laned());
      final id = c.addNode('process', at: const Offset(700, 450))!;
      expect(c.document.nodes[id]!.laneId, 'lb');
      c.selectLanes(['lb']);
      c.deleteSelection();
      expect(c.document.lanes.keys, ['la']);
      expect(c.document.nodes.containsKey('d'), isTrue);
      expect(c.document.nodes['d']!.laneId, isNull);
    });

    testWidgets('properties: add a lane, rename, reorder, resize and delete it', (t) async {
      final c = await pumpHost(t);
      await t.tap(find.byKey(const ValueKey('prop-add-lane')));
      await t.pump();
      expect(c.document.lanes.length, 1);
      final first = c.document.lanes.keys.single;
      expect(c.selectedLaneIds, {first});
      await t.enterText(find.byType(TextField).first, 'Sales');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(c.document.lanes[first]!.title, 'Sales');
      c.clearSelection();
      await t.pump();
      await t.tap(find.byKey(const ValueKey('prop-add-lane')));
      await t.pump();
      final second = c.selectedLaneIds.single;
      await t.tap(find.byKey(const ValueKey('prop-lane-up')));
      await t.pump();
      expect(c.document.lanesSorted.first.id, second);
      // Resize with the slider: drag its thumb to the right end.
      final slider = find.descendant(of: find.byKey(const ValueKey('prop-lane-size')), matching: find.byType(Slider));
      await t.drag(slider, const Offset(400, 0));
      await t.pump();
      expect(c.document.lanes[second]!.size, greaterThan(160));
      await t.tap(find.byKey(const ValueKey('prop-lane-delete')));
      await t.pump();
      expect(c.document.lanes.keys, [first]);
    });

    test('the orientation of new lanes can be chosen while there are none', () {
      final c = newController();
      c.laneOrientationForNew = fe.LaneOrientation.vertical;
      final id = c.addLane('Col')!;
      expect(c.document.lanes[id]!.orientation, fe.LaneOrientation.vertical);
    });
  });

  group('auto layout', () {
    test('preview, try another direction, cancel: the diagram is back as it was, without history', () {
      final c = newController()..viewportSize = const Size(800, 600);
      final before = fe.encodeFlowchart(c.document);
      c.previewLayout(fe.LayoutDirection.leftToRight);
      expect(fe.encodeFlowchart(c.document), isNot(before));
      expect(c.isPreviewingLayout, isTrue);
      c.previewLayout(fe.LayoutDirection.bottomToTop);
      expect(c.document.settings.direction, fe.LayoutDirection.bottomToTop);
      c.cancelLayoutPreview();
      expect(fe.encodeFlowchart(c.document), before);
      expect(c.canUndo, isFalse);
    });

    test('apply after trying two directions is a single undo step', () {
      final c = newController()..viewportSize = const Size(800, 600);
      final before = fe.encodeFlowchart(c.document);
      c.previewLayout(fe.LayoutDirection.leftToRight);
      c.previewLayout(fe.LayoutDirection.topToBottom);
      c.applyLayoutPreview();
      expect(c.isPreviewingLayout, isFalse);
      expect(c.canUndo, isTrue);
      c.undo();
      expect(fe.encodeFlowchart(c.document), before);
      expect(c.canUndo, isFalse);
    });

    testWidgets('the toolbar opens the layout panel; choosing a direction and Apply lays the diagram out', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = newController();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [FlowchartToolbar(controller: c), Expanded(child: FlowchartCanvas(controller: c, fitOnStart: false))]))));
      await t.tap(find.byKey(const ValueKey('tb-layout')));
      await t.pumpAndSettle();
      expect(c.isPreviewingLayout, isTrue);
      await t.tap(find.byKey(const ValueKey('layout-lr')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('layout-apply')));
      await t.pumpAndSettle();
      expect(c.isPreviewingLayout, isFalse);
      expect(c.document.settings.direction, fe.LayoutDirection.leftToRight);
      final s = c.document.nodes['s']!.bounds.center, p = c.document.nodes['p']!.bounds.center;
      expect(s.x, lessThan(p.x));
    });

    testWidgets('closing the layout panel without Apply discards the preview', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = newController();
      final before = fe.encodeFlowchart(c.document);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [FlowchartToolbar(controller: c), Expanded(child: FlowchartCanvas(controller: c, fitOnStart: false))]))));
      await t.tap(find.byKey(const ValueKey('tb-layout')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('layout-cancel')));
      await t.pumpAndSettle();
      expect(fe.encodeFlowchart(c.document), before);
      expect(c.canUndo, isFalse);
    });
  });

  group('bend points and labels on the canvas', () {
    testWidgets('dragging the "+" handle of a selected connector adds a bend point; dragging moves it; double tap removes it', (t) async {
      final c = await pumpCanvas(t);
      c.selectEdges(['e1']);
      await t.pump();
      final add = c.waypointHandles('e1').adds.first;
      final g = await mouseDown(t, add);
      await g.moveBy(const Offset(0, 30));
      await g.moveBy(const Offset(0, 50));
      await g.up();
      await t.pump();
      expect(c.document.edges['e1']!.waypoints, [fe.Point(add.dx, add.dy + 80)]);
      c.undo();
      expect(c.document.edges['e1']!.waypoints, isEmpty);
      c.redo();
      // Move the bend point.
      final wp = c.waypointHandles('e1').points.single;
      final h = await mouseDown(t, wp);
      await h.moveBy(const Offset(20, 0));
      await h.moveBy(const Offset(20, 0));
      await h.up();
      await t.pump();
      expect(c.document.edges['e1']!.waypoints.single, fe.Point(wp.dx + 40, wp.dy));
      // Double tap removes it.
      final now = c.waypointHandles('e1').points.single;
      await t.tapAt(now, kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 50));
      await t.tapAt(now, kind: PointerDeviceKind.mouse);
      await t.pump();
      expect(c.document.edges['e1']!.waypoints, isEmpty);
    });

    test('regression (seen on Windows): on a short connector the "+" handles never cover its middle', () {
      // Two nodes 60 units apart, seen at scale 0.7: the quarter points are
      // only about 10 px from the middle on screen.
      final doc = fe.FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('a', 'process', 0, 0), node('b', 'process', 200, 0)], edges: [fe.FlowEdge(id: 'e', sourceId: 'a', targetId: 'b')]);
      final c = newController(doc)..view = const ViewTransform(scale: 0.7);
      c.selectEdges(['e']);
      final (mid, _) = c.routeOf('e')!.pointAt(0.5);
      expect(hitTest(c, Offset(mid.x, mid.y), metrics: const HitMetrics.touch()), isA<HitEdge>());
      final hidden = visibleWaypointHandles(c, 'e', const HitMetrics.touch()).adds.where((a) => a.dx.isNaN).length;
      expect(hidden, 2);
      // Zoomed in, the handles come back and are hit.
      c.view = const ViewTransform(scale: 3);
      final hs = visibleWaypointHandles(c, 'e', const HitMetrics.touch());
      expect(hs.adds.every((a) => !a.dx.isNaN), isTrue);
      expect(hitTest(c, hs.adds.first, metrics: const HitMetrics.touch()), isA<HitWaypointAdd>());
    });

    testWidgets('a route with bend points passes through them; Reset route removes them', (t) async {
      final c = await pumpHost(t);
      c.updateEdge('e2', (e) => e.copyWith(waypoints: [const fe.Point(600, 250)]));
      expect(c.routeOf('e2')!.distanceTo(const fe.Point(600, 250)), closeTo(0, 1e-9));
      c.selectEdges(['e2']);
      await t.pump();
      expect(find.text('Bend points: 1'), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('prop-reset-route')));
      await t.tap(find.byKey(const ValueKey('prop-reset-route')));
      await t.pump();
      expect(c.document.edges['e2']!.waypoints, isEmpty);
    });

    testWidgets('double tap on a connector edits its label; Enter saves, Escape discards', (t) async {
      final c = await pumpCanvas(t);
      const onEdge = Offset(310, 131);
      await t.tapAt(onEdge);
      await t.pump(const Duration(milliseconds: 50));
      await t.tapAt(onEdge);
      await t.pump();
      await t.pump();
      expect(c.editingEdgeId, 'e1');
      expect(find.byType(EdgeLabelEditor), findsOneWidget);
      await t.enterText(find.descendant(of: find.byType(EdgeLabelEditor), matching: find.byType(TextField)), 'next');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(c.document.edges['e1']!.label, 'next');
      c.beginEdgeEdit('e1');
      await t.pump();
      await t.pump();
      await t.enterText(find.descendant(of: find.byType(EdgeLabelEditor), matching: find.byType(TextField)), 'discard');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(c.document.edges['e1']!.label, 'next');
      // An empty label removes it.
      c.beginEdgeEdit('e1');
      c.commitEdgeEdit('   ');
      expect(c.document.edges['e1']!.label, isNull);
    });
  });

  group('search and trace', () {
    test('search finds, selects the current match and steps through matches', () {
      final c = newController()..viewportSize = const Size(800, 600);
      c.setSearch('o'); // "Work", "OK?" and the label "then"? no: "then" has no o
      expect(c.searchMatches.map((m) => m.id).toSet(), {'p', 'd'});
      final first = c.currentMatch!.id;
      expect(c.selectedNodeIds, {first});
      c.nextMatch();
      expect(c.currentMatch!.id, isNot(first));
      c.nextMatch();
      expect(c.currentMatch!.id, first);
      c.previousMatch();
      expect(c.currentMatch!.id, isNot(first));
      c.setSearch('then');
      expect(c.currentMatch!.target, fe.SearchTarget.edge);
      expect(c.selectedEdgeIds, {'e2'});
      c.setSearch('', types: {'decision'});
      expect(c.searchMatches.map((m) => m.id), ['d']);
      c.clearSearch();
      expect(c.searchMatches, isEmpty);
    });

    test('matches follow edits', () {
      final c = newController();
      c.setSearch('work');
      expect(c.searchMatches.length, 1);
      c.updateNode('s', (n) => n.copyWith(text: 'Work starts'));
      expect(c.searchMatches.length, 2);
    });

    testWidgets('the search bar shows the count and steps with its buttons', (t) async {
      final c = newController()..viewportSize = const Size(800, 600);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartSearchBar(controller: c, onClose: () {}))));
      await t.enterText(find.byKey(const ValueKey('search-field')), 'o');
      await t.pump();
      expect(find.text('1/2'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('search-next')));
      await t.pump();
      expect(find.text('2/2'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('search-field')), 'zzz');
      await t.pump();
      expect(find.text('No matches'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('search-close')));
      await t.pump();
      expect(c.searchText, '');
    });

    test('trace: incoming path, outgoing path, connected part', () {
      final c = newController();
      c.selectUpstream('d');
      expect(c.selectedNodeIds, {'s', 'p', 'd'});
      c.selectDownstream('p');
      expect(c.selectedNodeIds, {'p', 'd'});
      c.addNode('process', at: const Offset(2000, 2000));
      c.selectConnected('s');
      expect(c.selectedNodeIds, {'s', 'p', 'd'});
    });

    testWidgets('the context menu offers the trace actions', (t) async {
      final c = await pumpCanvas(t);
      final g = await mouseDown(t, const Offset(470, 135), buttons: kSecondaryMouseButton);
      await g.up();
      await t.pumpAndSettle();
      await t.tap(find.text('Select incoming path'));
      await t.pumpAndSettle();
      expect(c.selectedNodeIds, {'s', 'p'});
    });
  });

  group('diagnostics panel', () {
    testWidgets('lists findings by severity; a tap selects and shows the item', (t) async {
      final c = newController()..viewportSize = const Size(800, 600);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartDiagnosticsPanel(controller: c, profile: fe.DiagramProfile.process))));
      // The sample has no End and the decision has no outgoing paths.
      expect(find.textContaining('no End'), findsOneWidget);
      expect(find.textContaining('Decision "OK?"'), findsOneWidget);
      await t.tap(find.textContaining('Decision "OK?"'));
      await t.pump();
      expect(c.selectedNodeIds, {'d'});
      // Filter out warnings.
      await t.tap(find.byKey(const ValueKey('diag-filter-warning')));
      await t.pump();
      expect(find.textContaining('no End'), findsNothing);
    });

    test('findings are computed once per document version', () {
      final c = newController();
      final a = c.diagnostics();
      expect(identical(c.diagnostics(), a), isTrue);
      c.updateNode('s', (n) => n.copyWith(text: 'x'));
      expect(identical(c.diagnostics(), a), isFalse);
    });

    testWidgets('a clean diagram says so', (t) async {
      final c = newController(fe.FlowchartDocument(id: 'e', createdAt: t0));
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartDiagnosticsPanel(controller: c))));
      expect(find.byKey(const ValueKey('diag-none')), findsOneWidget);
    });
  });

  group('mini-map', () {
    testWidgets('a tap in the map centres the view there', (t) async {
      final c = newController()..viewportSize = const Size(800, 600);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: FlowchartMiniMap(controller: c)))));
      final box = t.getRect(find.byKey(const ValueKey('minimap')));
      final world = FlowchartMiniMap.worldOf(c);
      final target = FlowchartMiniMap.toDocument(world, box.size, const Offset(150, 90));
      await t.tapAt(box.topLeft + const Offset(150, 90));
      await t.pump();
      final centre = c.view.toDocument(const Offset(400, 300));
      expect((centre - target).distance, lessThan(1));
      expect(c.canUndo, isFalse);
    });
  });

  group('subprocess and node style', () {
    testWidgets('a subprocess offers "Create subprocess" and calls the host; a linked one "Open"', (t) async {
      final calls = <String>[];
      final doc = fe.FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('sp', 'subprocess', 100, 100, text: 'Billing')]);
      final c = await pumpHost(t, doc: doc);
      c.onOpenSubflow = calls.add;
      c.selectNodes(['sp']);
      await t.pump();
      expect(find.text('Create subprocess'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('prop-subflow')));
      expect(calls, ['sp']);
      c.updateNode('sp', (n) => n.copyWith(subflowId: 'fc-billing'));
      await t.pump();
      expect(find.text('Open subprocess'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('bold, italic, text size, icon and tags are edited in the panel', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['p']);
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('prop-bold')));
      await t.tap(find.byKey(const ValueKey('prop-bold')));
      await t.pump();
      expect(c.document.nodes['p']!.style.bold, isTrue);
      await t.tap(find.byKey(const ValueKey('prop-italic')));
      await t.pump();
      expect(c.document.nodes['p']!.style.italic, isTrue);
      await t.ensureVisible(find.byKey(const ValueKey('prop-icon')));
      await t.tap(find.byKey(const ValueKey('prop-icon')));
      await t.pumpAndSettle();
      await t.tap(find.text('mail').last);
      await t.pumpAndSettle();
      expect(c.document.nodes['p']!.style.icon, 'mail');
      final tags = find.ancestor(of: find.text('Tags (comma separated)'), matching: find.byType(TextField));
      await t.ensureVisible(tags);
      await t.enterText(tags, 'billing, urgent ,billing');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      expect(c.document.nodes['p']!.tags, ['billing', 'urgent']);
      expect(t.takeException(), isNull);
    });

    testWidgets('text and line colors of a node and the color of a connector', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['p']);
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('swatch-text-#C62828')));
      await t.tap(find.byKey(const ValueKey('swatch-text-#C62828')));
      await t.pump();
      expect(c.document.nodes['p']!.style.textColor, '#C62828');
      await t.ensureVisible(find.byKey(const ValueKey('swatch-stroke-#1565C0')));
      await t.tap(find.byKey(const ValueKey('swatch-stroke-#1565C0')));
      await t.pump();
      expect(c.document.nodes['p']!.style.stroke, '#1565C0');
      c.selectEdges(['e1']);
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('swatch-edge-stroke-#2E7D32')));
      await t.tap(find.byKey(const ValueKey('swatch-edge-stroke-#2E7D32')));
      await t.pump();
      expect(c.document.edges['e1']!.style.stroke, '#2E7D32');
    });

    testWidgets('the checks profile is chosen with nothing selected', (t) async {
      final c = await pumpHost(t);
      await t.tap(find.byKey(const ValueKey('prop-profile')));
      await t.pumpAndSettle();
      await t.tap(find.text('Strict').last);
      await t.pumpAndSettle();
      expect(c.document.settings.profile, 'strict');
    });
  });
}
