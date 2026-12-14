import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Widget host(FlowchartController c, {FlowchartStrings strings = const FlowchartStrings(), double panelWidth = 260}) => MaterialApp(
      home: Scaffold(
        body: Row(children: [
          SizedBox(width: 200, child: FlowchartPalette(controller: c, strings: strings)),
          Expanded(
            child: Column(children: [
              FlowchartToolbar(controller: c, strings: strings),
              Expanded(child: FlowchartCanvas(controller: c, strings: strings, fitOnStart: false)),
            ]),
          ),
          SizedBox(width: panelWidth, child: FlowchartPropertiesPanel(controller: c, strings: strings)),
        ]),
      ),
    );

Future<FlowchartController> pumpHost(WidgetTester t, {Size size = const Size(1400, 800), FlowchartStrings strings = const FlowchartStrings()}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = newController();
  addTearDown(c.dispose);
  await t.pumpWidget(host(c, strings: strings));
  c.view = const ViewTransform();
  await t.pump();
  return c;
}

void main() {
  group('toolbar', () {
    testWidgets('undo and redo follow the history; buttons are at least 48 px', (t) async {
      final c = await pumpHost(t);
      IconButton btn(String key) => t.widget<IconButton>(find.byKey(ValueKey(key)));
      expect(btn('tb-undo').onPressed, isNull);
      expect(btn('tb-redo').onPressed, isNull);
      expect(btn('tb-delete').onPressed, isNull);
      c.selectNodes(['s']);
      c.nudge(const Offset(5, 0));
      await t.pump();
      expect(btn('tb-undo').onPressed, isNotNull);
      expect(btn('tb-delete').onPressed, isNotNull);
      await t.tap(find.byKey(const ValueKey('tb-undo')));
      await t.pump();
      expect(c.document.nodes['s']!.position.x, 100);
      expect(btn('tb-redo').onPressed, isNotNull);
      await t.tap(find.byKey(const ValueKey('tb-redo')));
      await t.pump();
      expect(c.document.nodes['s']!.position.x, 105);
      for (final k in ['tb-undo', 'tb-redo', 'tb-delete', 'tb-fit', 'tb-pan']) {
        final size = t.getSize(find.byKey(ValueKey(k)));
        expect(size.width, greaterThanOrEqualTo(48), reason: k);
        expect(size.height, greaterThanOrEqualTo(48), reason: k);
      }
    });

    testWidgets('zoom, fit, tool, snap and grid buttons act on the controller', (t) async {
      final c = await pumpHost(t);
      await t.tap(find.byKey(const ValueKey('tb-zoom-in')));
      await t.pump();
      expect(c.view.scale, closeTo(1.25, 1e-9));
      await t.tap(find.byKey(const ValueKey('tb-zoom-out')));
      await t.pump();
      expect(c.view.scale, closeTo(1, 1e-9));
      await t.tap(find.byKey(const ValueKey('tb-fit')));
      await t.pump();
      expect(c.view.scale, isNot(1));
      await t.tap(find.byKey(const ValueKey('tb-pan')));
      await t.pump();
      expect(c.tool, CanvasTool.pan);
      await t.tap(find.byKey(const ValueKey('tb-pan')));
      await t.pump();
      expect(c.tool, CanvasTool.select);
      final snap = c.snapToGrid;
      await t.tap(find.byKey(const ValueKey('tb-snap')));
      await t.pump();
      expect(c.snapToGrid, !snap);
      await t.tap(find.byKey(const ValueKey('tb-grid')));
      await t.pump();
      expect(c.showGrid, isFalse);
    });

    testWidgets('duplicate, group and ungroup buttons', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['s', 'p']);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('tb-group')));
      await t.pump();
      expect(c.document.groups.length, 1);
      await t.tap(find.byKey(const ValueKey('tb-ungroup')));
      await t.pump();
      expect(c.document.groups, isEmpty);
      c.selectNodes(['s']);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('tb-duplicate')));
      await t.pump();
      expect(c.document.nodes.length, 4);
    });

    testWidgets('compact mode shows fewer buttons', (t) async {
      final c = newController();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartToolbar(controller: c, compact: true))));
      expect(find.byKey(const ValueKey('tb-undo')), findsOneWidget);
      expect(find.byKey(const ValueKey('tb-group')), findsNothing);
      expect(find.byKey(const ValueKey('tb-snap')), findsNothing);
    });

    testWidgets('the host can add its own buttons', (t) async {
      final c = newController();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartToolbar(controller: c, children: const [Icon(Icons.save, key: ValueKey('mine'))]))));
      expect(find.byKey(const ValueKey('mine')), findsOneWidget);
    });
  });

  group('palette', () {
    testWidgets('lists every node type, and a tap adds that type at the center of the view', (t) async {
      final c = await pumpHost(t);
      for (final name in ['Start', 'End', 'Process', 'Decision', 'Input', 'Output', 'Document', 'Database', 'Subprocess', 'Connector', 'Manual operation', 'Annotation']) {
        expect(find.text(name, skipOffstage: false), findsWidgets, reason: name);
      }
      await t.ensureVisible(find.text('Database'));
      await t.tap(find.text('Database'));
      await t.pump();
      expect(c.document.nodes.length, 4);
      final added = c.document.nodes[c.selectedNodeIds.single]!;
      expect(added.type, 'database');
      expect(added.size, const fe.Size(110, 90));
      expect(c.visibleDocumentRect.contains(added.bounds.center.offset), isTrue);
    });

    testWidgets('dragging a tile onto the canvas drops the node there', (t) async {
      final c = await pumpHost(t);
      final tile = find.text('Decision');
      await t.ensureVisible(tile);
      final from = t.getCenter(tile);
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 600)); // touch platforms start a drag after a short press
      await g.moveTo(const Offset(800, 600));
      await t.pump();
      await g.moveTo(const Offset(820, 620));
      await g.up();
      await t.pump();
      expect(c.document.nodes.length, 4);
      final n = c.document.nodes[c.selectedNodeIds.single]!;
      expect(n.type, 'decision');
      // The drop point is in the canvas, which starts 200 px from the left and below the toolbar.
      final center = n.bounds.center;
      expect(center.x, closeTo(820 - 200, 40));
    });

    testWidgets('tiles are labelled for screen readers and large enough to touch', (t) async {
      final handle = t.ensureSemantics();
      await pumpHost(t);
      expect(find.bySemanticsLabel('Shapes: Decision'), findsOneWidget);
      expect(t.getSize(find.bySemanticsLabel('Shapes: Decision')).height, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('a custom registry type appears', (t) async {
      final reg = fe.NodeTypeRegistry.builtIn().withType(fe.NodeTypeDefinition(id: 'acme.review', role: fe.NodeRole.process, defaultShape: 'hexagon', defaultSize: const fe.Size(120, 80)));
      final c = FlowchartController(document: sampleDoc(), registry: reg);
      addTearDown(c.dispose);
      t.view.physicalSize = const Size(600, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: FlowchartPalette(controller: c))));
      await t.scrollUntilVisible(find.text('acme.review'), 200, scrollable: find.byType(Scrollable));
      expect(find.text('acme.review'), findsOneWidget);
    });
  });

  group('properties panel', () {
    testWidgets('edits a node text on focus loss as one undo step', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['p']);
      await t.pump();
      final field = find.widgetWithText(TextField, 'Work');
      expect(field, findsOneWidget);
      await t.enterText(field, 'Review work');
      expect(c.document.nodes['p']!.text, 'Work', reason: 'not saved on every keystroke');
      await t.tap(find.widgetWithText(TextField, 'Note').first.evaluate().isEmpty ? find.byType(TextField).last : find.byType(TextField).last);
      await t.pump();
      expect(c.document.nodes['p']!.text, 'Review work');
      c.undo();
      await t.pump();
      expect(c.document.nodes['p']!.text, 'Work');
      expect(c.canUndo, isFalse);
    });

    testWidgets('a color swatch fills the node and keeps its text readable', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['p']);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('swatch-#C8E6C9')));
      await t.pump();
      expect(c.document.nodes['p']!.style.fill, '#C8E6C9');
      expect(c.document.nodes['p']!.style.textColor, '#212121');
      await t.tap(find.byKey(const ValueKey('swatch-none')));
      await t.pump();
      expect(c.document.nodes['p']!.style.fill, isNull);
      expect(c.document.nodes['p']!.style.textColor, isNull);
    });

    testWidgets('a swatch applies to every selected node', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['s', 'p', 'd']);
      await t.pump();
      expect(find.text('Several items selected'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('swatch-#FFCDD2')));
      await t.pump();
      expect(c.document.nodes.values.every((n) => n.style.fill == '#FFCDD2'), isTrue);
      c.undo();
      expect(c.document.nodes.values.every((n) => n.style.fill == null), isTrue);
      expect(c.canUndo, isFalse);
    });

    testWidgets('the type dropdown changes the semantic type and keeps the shape rule', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['p']);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('prop-type')));
      await t.pumpAndSettle();
      await t.tap(find.text('Decision').last);
      await t.pumpAndSettle();
      expect(c.document.nodes['p']!.type, 'decision');
      expect(c.registry.shapeOf(c.document.nodes['p']!), 'diamond');
    });

    testWidgets('edge properties: label, connector and arrows', (t) async {
      final c = await pumpHost(t);
      c.selectEdges(['e2']);
      await t.pump();
      expect(find.widgetWithText(TextField, 'then'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'then'), 'afterwards');
      await t.tap(find.byType(TextField).last);
      await t.pump();
      expect(c.document.edges['e2']!.label, 'afterwards');
      await t.tap(find.byKey(const ValueKey('prop-route')));
      await t.pumpAndSettle();
      await t.tap(find.text('curved').last);
      await t.pumpAndSettle();
      expect(c.document.edges['e2']!.route, fe.RouteMode.curved);
      await t.tap(find.byKey(const ValueKey('prop-direction')));
      await t.pumpAndSettle();
      await t.tap(find.text('both').last);
      await t.pumpAndSettle();
      expect(c.document.edges['e2']!.direction, fe.EdgeDirection.both);
    });

    testWidgets('with nothing selected it edits the document title', (t) async {
      final c = await pumpHost(t);
      expect(find.text('Nothing selected'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Sample'), 'Renamed');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(c.document.title, 'Renamed');
    });

    testWidgets('it follows the selection and undo', (t) async {
      final c = await pumpHost(t);
      c.selectNodes(['s']);
      await t.pump();
      expect(find.widgetWithText(TextField, 'Start'), findsOneWidget);
      c.selectNodes(['d']);
      await t.pump();
      expect(find.widgetWithText(TextField, 'OK?'), findsOneWidget);
      c.updateNode('d', (n) => n.copyWith(text: 'Changed'));
      await t.pump();
      expect(find.widgetWithText(TextField, 'Changed'), findsOneWidget);
      c.undo();
      await t.pump();
      expect(find.widgetWithText(TextField, 'OK?'), findsOneWidget);
    });
  });

  group('layout and localization', () {
    for (final size in [const Size(1400, 800), const Size(900, 700), const Size(700, 500)]) {
      testWidgets('palette, canvas and panel render without overflow at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        final c = await pumpHost(t, size: size);
        c.selectNodes(['p']);
        await t.pump();
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('a host can translate every visible string', (t) async {
      const vi = FlowchartStrings(
        undo: 'Hoàn tác',
        redo: 'Làm lại',
        delete: 'Xóa',
        palette: 'Hình',
        properties: 'Thuộc tính',
        nothingSelected: 'Chưa chọn gì',
        nodeTypes: {'process': 'Bước xử lý', 'decision': 'Quyết định'},
      );
      await pumpHost(t, strings: vi);
      expect(find.byTooltip('Hoàn tác'), findsOneWidget);
      expect(find.byTooltip('Xóa'), findsOneWidget);
      expect(find.text('Bước xử lý'), findsWidgets);
      expect(find.text('Thuộc tính'), findsWidgets);
      expect(find.text('Chưa chọn gì'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      // A type without a translation shows its id.
      expect(vi.nodeType('database'), 'database');
    });

    testWidgets('right-to-left surroundings do not break the canvas', (t) async {
      t.view.physicalSize = const Size(1000, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = newController();
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(
        builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
        home: Scaffold(body: FlowchartCanvas(controller: c, fitOnStart: false)),
      ));
      c.view = const ViewTransform();
      await t.pump();
      final g = await t.startGesture(const Offset(150, 130), kind: PointerDeviceKind.mouse, buttons: kPrimaryMouseButton);
      await g.moveBy(const Offset(10, 0));
      await g.moveBy(const Offset(40, 0));
      await g.up();
      await t.pump();
      // Document coordinates do not mirror: the node moves right by 50 either way.
      expect(c.document.nodes['s']!.position.x, 150);
      expect(t.takeException(), isNull);
    });
  });

  group('accessibility', () {
    testWidgets('toolbar buttons are announced by name and can be focused with the keyboard', (t) async {
      final handle = t.ensureSemantics();
      await pumpHost(t);
      for (final (key, name) in [('tb-undo', 'Undo'), ('tb-redo', 'Redo'), ('tb-delete', 'Delete'), ('tb-fit', 'Fit to screen'), ('tb-zoom-in', 'Zoom in'), ('tb-zoom-out', 'Zoom out')]) {
        final d = t.getSemantics(find.byKey(ValueKey(key))).getSemanticsData();
        expect(d.label.contains(name) || d.tooltip == name, isTrue, reason: '$key: label "${d.label}" tooltip "${d.tooltip}"');
        expect(d.flagsCollection.isButton, isTrue, reason: key);
      }
      // Tab reaches the first enabled button.
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);
      handle.dispose();
    });
  });
}