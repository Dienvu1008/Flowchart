import 'dart:convert';
import 'dart:io';

import 'package:flowchart_demo/home.dart';
import 'package:flowchart_demo/main.dart';
import 'package:flowchart_demo/sample.dart';
import 'package:flowchart_demo/store.dart';
import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets real file I/O finish. Each step of an `await` chain in the app resumes
/// only on a pump, so real time and pumps alternate a few times.
Future<void> settle(WidgetTester t, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 20));
  }
}
class TestEnv {
  TestEnv(this.dir, this.store);
  final Directory dir;
  final FlowchartStore store;
}

Future<TestEnv> env(WidgetTester t) async {
  final dir = (await t.runAsync(() => Directory.systemTemp.createTemp('fcdemo')))!;
  return TestEnv(dir, FlowchartStore(dir));
}

Future<void> pumpApp(WidgetTester t, TestEnv e, {Size size = const Size(1400, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(FlowchartDemoApp(openStore: () async => e.store));
  await t.pump();
  await t.pump();
}

FlowchartController controllerOf(WidgetTester t) => t.widget<FlowchartCanvas>(find.byType(FlowchartCanvas)).controller;

void main() {
  group('layout', () {
    testWidgets('wide: palette, canvas, toolbar and properties side by side', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      expect(find.byType(FlowchartPalette), findsOneWidget);
      expect(find.byType(FlowchartPropertiesPanel), findsOneWidget);
      expect(find.byType(FlowchartToolbar), findsOneWidget);
      expect(find.byType(FlowchartCanvas), findsOneWidget);
      expect(find.byKey(const ValueKey('sheet-shapes')), findsNothing);
      expect(find.text('Order handling'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('narrow: the canvas takes the screen and shapes and properties open as sheets', (t) async {
      final e = await env(t);
      await pumpApp(t, e, size: const Size(412, 860));
      expect(find.byType(FlowchartPalette), findsNothing);
      expect(find.byType(FlowchartPropertiesPanel), findsNothing);
      expect(find.byKey(const ValueKey('sheet-shapes')), findsOneWidget);
      final canvas = t.getSize(find.byType(FlowchartCanvas));
      expect(canvas.width, 412);
      expect(canvas.height, greaterThan(600));
      await t.tap(find.byKey(const ValueKey('sheet-shapes')));
      await t.pumpAndSettle();
      expect(find.byType(FlowchartPalette), findsOneWidget);
      final before = controllerOf(t).document.nodes.length;
      await t.tap(find.text('Decision'));
      await t.pumpAndSettle();
      expect(controllerOf(t).document.nodes.length, before + 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('narrow: every bottom bar button is at least 48 px', (t) async {
      final e = await env(t);
      await pumpApp(t, e, size: const Size(360, 780));
      for (final k in ['tb-undo', 'tb-redo', 'tb-delete', 'tb-fit', 'tb-pan', 'sheet-shapes', 'sheet-props']) {
        final s = t.getSize(find.byKey(ValueKey(k)));
        expect(s.width, greaterThanOrEqualTo(48), reason: k);
        expect(s.height, greaterThanOrEqualTo(48), reason: k);
      }
    });

    testWidgets('switching between sizes keeps the document', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      final c = controllerOf(t);
      c.selectNodes(['stock']);
      c.nudge(const Offset(20, 0));
      final before = fe.encodeFlowchart(c.document);
      t.view.physicalSize = const Size(412, 860);
      await t.pump();
      await t.pump();
      expect(fe.encodeFlowchart(controllerOf(t).document), before);
    });
  });

  group('save, open, export', () {
    testWidgets('save writes canonical JSON; the title marks unsaved changes', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      final c = controllerOf(t);
      expect(find.textContaining('•'), findsNothing);
      c.selectNodes(['stock']);
      c.nudge(const Offset(20, 0));
      await t.pump();
      expect(find.textContaining('•'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('act-save')));
      await settle(t);
      expect(find.textContaining('•'), findsNothing);
      final f = e.store.fileFor(c.document.id);
      final text = (await t.runAsync(f.readAsString))!;
      final r = fe.decodeFlowchart(text);
      expect(r, isA<fe.Decoded>());
      expect((r as fe.Decoded).document.contentEquals(c.document), isTrue);
      expect(fe.encodeFlowchart(r.document), text);
    });

    testWidgets('open lists saved diagrams and loads one; unreadable files are shown but cannot be opened or changed', (t) async {
      final e = await env(t);
      final saved = sampleDocument(id: 'saved1').copyWith(title: 'Saved earlier');
      const future = '{"format":"flowchart","formatVersion":99,"id":"newer","title":"From the future"}';
      await t.runAsync(() async {
        await e.store.save(saved);
        await File('${e.dir.path}${Platform.pathSeparator}newer.flowchart.json').writeAsString(future);
      });
      await pumpApp(t, e);
      await t.tap(find.byKey(const ValueKey('act-open')));
      await settle(t);
      await t.pumpAndSettle();
      expect(find.text('Saved earlier'), findsOneWidget);
      expect(find.textContaining('newer version'), findsOneWidget);
      final newer = t.widget<ListTile>(find.byKey(const ValueKey('open-newer.flowchart.json')));
      expect(newer.enabled, isFalse);
      await t.tap(find.text('Saved earlier'));
      await settle(t);
      await t.pumpAndSettle();
      expect(controllerOf(t).document.id, 'saved1');
      expect(controllerOf(t).document.title, 'Saved earlier');
      expect(controllerOf(t).canUndo, isFalse);
      // The file from the future is untouched.
      expect(await t.runAsync(File('${e.dir.path}${Platform.pathSeparator}newer.flowchart.json').readAsString), future);
    });

    testWidgets('a damaged file is listed with the reason and not opened', (t) async {
      final e = await env(t);
      await t.runAsync(() => File('${e.dir.path}${Platform.pathSeparator}bad.flowchart.json').writeAsString('{ not json'));
      await pumpApp(t, e);
      await t.tap(find.byKey(const ValueKey('act-open')));
      await settle(t);
      await t.pumpAndSettle();
      expect(t.widget<ListTile>(find.byKey(const ValueKey('open-bad.flowchart.json'))).enabled, isFalse);
      expect(find.textContaining('Not valid JSON'), findsOneWidget);
    });

    testWidgets('New asks before discarding unsaved changes, and Keep editing keeps them', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      final c = controllerOf(t);
      c.selectNodes(['stock']);
      c.nudge(const Offset(20, 0));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('act-new')));
      await t.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await t.tap(find.text('Keep editing'));
      await t.pumpAndSettle();
      expect(controllerOf(t).document.title, 'Order handling');
      await t.tap(find.byKey(const ValueKey('act-new')));
      await t.pumpAndSettle();
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(controllerOf(t).document.title, 'Untitled');
      expect(controllerOf(t).document.nodes, isEmpty);
    });

    testWidgets('export writes a PNG file', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      await t.tap(find.byKey(const ValueKey('act-export')));
      await settle(t);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await t.pump();
      final f = File('${e.dir.path}${Platform.pathSeparator}exports${Platform.pathSeparator}Order handling.png');
      final bytes = (await t.runAsync(() async => await f.exists() ? await f.readAsBytes() : <int>[]))!;
      expect(bytes.length, greaterThan(1000));
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });

  group('clipboard', () {
    String? clip;
    setUp(() => clip = null);

    void mockClipboard(WidgetTester t) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clip = (call.arguments as Map<Object?, Object?>)['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') return <String, Object?>{'text': clip};
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    }

    testWidgets('copy as JSON then paste JSON into a blank diagram restores the same content', (t) async {
      mockClipboard(t);
      final e = await env(t);
      await pumpApp(t, e);
      final original = controllerOf(t).document;
      await t.tap(find.byKey(const ValueKey('act-more')));
      await t.pumpAndSettle();
      await t.tap(find.text('Copy as JSON'));
      await t.pumpAndSettle();
      expect(clip, isNotNull);
      expect(fe.decodeFlowchart(clip!), isA<fe.Decoded>());
      // Blank the editor, then paste.
      controllerOf(t).load(blankDocument('x'));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('act-more')));
      await t.pumpAndSettle();
      await t.tap(find.text('Paste JSON'));
      await t.pumpAndSettle();
      // The blank diagram counts as an unsaved change, so the app asks first.
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(controllerOf(t).document.contentEquals(original), isTrue);
    });

    testWidgets('pasting JSON from a newer version or something that is not a flowchart changes nothing and says why', (t) async {
      mockClipboard(t);
      final e = await env(t);
      await pumpApp(t, e);
      final before = fe.encodeFlowchart(controllerOf(t).document);
      for (final bad in ['{"format":"flowchart","formatVersion":42,"id":"x"}', jsonEncode({'hello': 'world'}), 'plain text']) {
        clip = bad;
        await t.tap(find.byKey(const ValueKey('act-more')));
        await t.pumpAndSettle();
        await t.tap(find.text('Paste JSON'));
        await t.pumpAndSettle();
        expect(fe.encodeFlowchart(controllerOf(t).document), before);
      }
      expect(t.takeException(), isNull);
    });
  });

  group('diagram check', () {
    testWidgets('lists findings and a tap selects and centers the affected node', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      final c = controllerOf(t);
      // Remove the End node: the process then has no End and a dead end.
      c.selectNodes(['done']);
      c.deleteSelection();
      await t.pump();
      await t.tap(find.byKey(const ValueKey('act-check')));
      await t.pumpAndSettle();
      expect(find.text('Diagram check'), findsOneWidget);
      expect(find.textContaining('no outgoing connection'), findsWidgets);
      await t.tap(find.textContaining('no outgoing connection').first);
      await t.pumpAndSettle();
      expect(c.selectedNodeIds, isNotEmpty);
      final n = c.document.nodes[c.selectedNodeIds.first]!;
      final s = c.view.toScreen(Offset(n.bounds.center.x, n.bounds.center.y));
      expect((s - Offset(c.viewportSize.width / 2, c.viewportSize.height / 2)).distance, lessThan(1));
    });

    testWidgets('a clean diagram says so', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      controllerOf(t).load(blankDocument('x'));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('act-check')));
      await t.pumpAndSettle();
      expect(find.text('No problems found.'), findsOneWidget);
    });
  });

  group('theme', () {
    testWidgets('the menu switches between light and dark', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      final before = Theme.of(t.element(find.byType(FlowchartCanvas))).brightness;
      await t.tap(find.byKey(const ValueKey('act-more')));
      await t.pumpAndSettle();
      await t.tap(find.text('Light / dark'));
      await t.pumpAndSettle();
      expect(Theme.of(t.element(find.byType(FlowchartCanvas))).brightness, isNot(before));
    });
  });

  group('F4 features in the demo', () {
    testWidgets('New from template creates a laid-out document with its own id', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      await t.tap(find.byKey(const ValueKey('act-template')));
      await t.pumpAndSettle();
      expect(find.text('Approval Workflow'), findsOneWidget);
      await t.tap(find.text('Approval Workflow'));
      await t.pumpAndSettle();
      final d = controllerOf(t).document;
      expect(d.title, 'Approval Workflow');
      expect(d.lanes.length, 2);
      expect(d.id, isNot('template-approval'));
      expect(fe.validateFlowchart(d).where((x) => x.isError), isEmpty);
    });

    testWidgets('a subprocess step opens its own flowchart; Back returns to the parent with its edits', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      final c = controllerOf(t);
      final sp = c.addNode('subprocess', at: const Offset(800, 100), text: 'Billing')!;
      await t.pump();
      c.requestOpenSubflow(sp);
      await settle(t);
      await t.pumpAndSettle();
      expect(c.document.title, 'Billing');
      expect(find.text('Order handling › Billing •'), findsOneWidget);
      final childId = c.document.id;
      c.addNode('process', text: 'Check invoice');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('act-back')));
      await t.pumpAndSettle();
      expect(c.document.title, 'Order handling');
      expect(c.document.nodes[sp]!.subflowId, childId, reason: 'the step is linked to the new flowchart');
      expect(find.byKey(const ValueKey('act-back')), findsNothing);
      // Opening it again shows the edits made before.
      c.requestOpenSubflow(sp);
      await settle(t);
      await t.pumpAndSettle();
      expect(c.document.nodes.values.any((n) => n.text == 'Check invoice'), isTrue);
    });

    testWidgets('search from the app bar highlights and steps through matches', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      await t.tap(find.byKey(const ValueKey('act-search')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('search-field')), 'order');
      await t.pump();
      final c = controllerOf(t);
      expect(c.searchMatches, isNotEmpty);
      expect(c.selectedNodeIds, isNotEmpty);
      await t.tap(find.byKey(const ValueKey('act-search')));
      await t.pumpAndSettle();
      expect(c.searchText, '');
    });

    testWidgets('wide layout shows the mini-map; narrow does not but offers auto layout in the menu', (t) async {
      final e = await env(t);
      await pumpApp(t, e);
      expect(find.byType(FlowchartMiniMap), findsOneWidget);
      t.view.physicalSize = const Size(412, 860);
      await t.pump();
      await t.pump();
      expect(find.byType(FlowchartMiniMap), findsNothing);
      await t.tap(find.byKey(const ValueKey('act-more')));
      await t.pumpAndSettle();
      await t.tap(find.text('Auto layout'));
      await t.pumpAndSettle();
      expect(controllerOf(t).isPreviewingLayout, isTrue);
      await t.tap(find.byKey(const ValueKey('layout-apply')));
      await t.pumpAndSettle();
      expect(controllerOf(t).isPreviewingLayout, isFalse);
      expect(controllerOf(t).canUndo, isTrue);
    });
  });

  group('sample document', () {
    test('is valid, has no structural errors and uses ports, loops, a group and an annotation', () {
      final d = sampleDocument();
      final errors = fe.validateFlowchart(d).where((x) => x.isError);
      expect(errors, isEmpty);
      expect(d.groups, isNotEmpty);
      // Every node drawn inside the group frame belongs to the group, so moving the group moves them.
      final frame = d.groups['g1']!.bounds;
      for (final n in d.nodes.values) {
        final inside = frame.contains(n.bounds.topLeft) && frame.contains(fe.Point(n.bounds.right, n.bounds.bottom));
        expect(n.groupId == 'g1', inside, reason: n.id);
      }
      expect(d.nodes.values.any((n) => n.type == 'annotation'), isTrue);
      expect(fe.FlowGraph(d).hasCycle, isTrue);
      expect(fe.decodeFlowchart(fe.encodeFlowchart(d)), isA<fe.Decoded>());
      expect(wideLayoutBreakpoint, greaterThan(600));
    });
  });
}
