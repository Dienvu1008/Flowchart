import 'dart:ui';

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Offset c0(FlowchartController c, String id) {
  final p = c.document.nodes[id]!.bounds.center;
  return Offset(p.x, p.y);
}

void main() {
  group('ViewTransform', () {
    test('screen and document coordinates round trip', () {
      const v = ViewTransform(scale: 2.5, offset: Offset(30, -10));
      const p = Offset(12.5, 99);
      expect(v.toDocument(v.toScreen(p)).dx, closeTo(p.dx, 1e-9));
      expect(v.toDocument(v.toScreen(p)).dy, closeTo(p.dy, 1e-9));
    });

    test('zooming at a point keeps the document point under it', () {
      const v = ViewTransform(scale: 1, offset: Offset(10, 20));
      const focal = Offset(300, 200);
      final before = v.toDocument(focal);
      final z = v.zoomedAt(focal, 3);
      expect(z.scale, 3);
      expect((z.toDocument(focal) - before).distance, lessThan(1e-9));
    });

    test('zoom is clamped', () {
      expect(const ViewTransform().zoomedAt(Offset.zero, 1000).scale, ViewTransform.maxScale);
      expect(const ViewTransform().zoomedAt(Offset.zero, 0.0001).scale, ViewTransform.minScale);
    });

    test('fit centers the content and keeps it inside the viewport', () {
      const doc = Rect.fromLTWH(1000, 1000, 400, 200);
      const vp = Size(800, 600);
      final v = ViewTransform.fit(doc, vp, padding: 50);
      final s = v.toScreenRect(doc);
      expect(s.center.dx, closeTo(400, 1e-9));
      expect(s.center.dy, closeTo(300, 1e-9));
      expect(s.left, greaterThanOrEqualTo(50 - 1e-9));
      expect(s.right, lessThanOrEqualTo(750 + 1e-9));
    });

    test('fit never zooms in past the limit for tiny content', () {
      expect(ViewTransform.fit(const Rect.fromLTWH(0, 0, 10, 10), const Size(800, 600)).scale, 1.5);
    });
  });

  group('shapes and colors', () {
    final reg = ShapeRegistry.builtIn();
    const r = Rect.fromLTWH(0, 0, 200, 100);

    test('every built-in shape has an outline that contains the center and not a far point', () {
      for (final id in fe.builtInShapes) {
        expect(reg.knows(id), isTrue, reason: id);
        final path = reg.of(id).outline(r);
        expect(path.contains(r.center), isTrue, reason: id);
        expect(path.contains(const Offset(-50, -50)), isFalse, reason: id);
        final text = reg.of(id).textRect(r);
        expect(r.inflate(0.001).overlaps(text), isTrue, reason: id);
        expect(text.width, greaterThan(0), reason: id);
      }
    });

    test('shapes differ where they should: the diamond leaves the corners empty, the rectangle does not', () {
      expect(reg.of('rectangle').outline(r).contains(const Offset(3, 3)), isTrue);
      expect(reg.of('diamond').outline(r).contains(const Offset(3, 3)), isFalse);
      expect(reg.of('oval').outline(r).contains(const Offset(3, 3)), isFalse);
    });

    test('unknown shapes fall back to a rectangle and custom shapes can be added', () {
      expect(reg.knows('star'), isFalse);
      expect(reg.of('star').outline(r).contains(const Offset(3, 3)), isTrue);
      final custom = reg.withShape('star', ShapeDefinition((r) => Path()..addOval(r)));
      expect(custom.knows('star'), isTrue);
      expect(custom.of('star').outline(r).contains(const Offset(3, 3)), isFalse);
      expect(reg.knows('star'), isFalse);
    });

    test('colors parse and format', () {
      expect(parseColor('#FF0000'), const Color(0xFFFF0000));
      expect(parseColor('#00FF0080'), const Color(0x8000FF00));
      expect(parseColor('red'), isNull);
      expect(parseColor(null), isNull);
      expect(colorToHex(const Color(0xFF123456)), '#123456');
      expect(colorToHex(const Color(0x80123456)), '#12345680');
      expect(parseColor(colorToHex(const Color(0xCC336699))), const Color(0xCC336699));
    });
  });

  group('controller', () {
    test('selection: single, additive, toggle, all, and pruning after deletes and undo', () {
      final c = newController();
      c.selectNodes(['s']);
      c.selectNodes(['p'], additive: true);
      expect(c.selectedNodeIds, {'s', 'p'});
      c.toggleNode('s');
      expect(c.selectedNodeIds, {'p'});
      c.selectAll();
      expect(c.selectedNodeIds, {'s', 'p', 'd'});
      expect(c.selectedEdgeIds, {'e1', 'e2'});
      c.deleteSelection();
      expect(c.document.nodes, isEmpty);
      expect(c.hasSelection, isFalse);
      c.undo();
      expect(c.document.nodes.length, 3);
      expect(c.document.edges.length, 2);
    });

    test('deleting a node deletes its edges and one undo brings everything back', () {
      final c = newController();
      c.selectNodes(['p']);
      c.deleteSelection();
      expect(c.document.edges, isEmpty);
      c.undo();
      expect(c.document.edges.keys.toSet(), {'e1', 'e2'});
      expect(c.canUndo, isFalse);
    });

    test('selection is view state: it never changes the document', () {
      final c = newController();
      final before = fe.encodeFlowchart(c.document);
      c.selectNodes(['s']);
      c.view = const ViewTransform(scale: 3, offset: Offset(5, 5));
      c.setTool(CanvasTool.pan);
      c.setHover(const HitNode('p'));
      expect(fe.encodeFlowchart(c.document), before);
      expect(c.canUndo, isFalse);
    });

    test('addNode centers on the visible area, snaps, selects and is undoable', () {
      final c = newController()
        ..viewportSize = const Size(800, 600)
        ..view = const ViewTransform(scale: 2, offset: Offset(-200, -100));
      c.setSnapToGrid(true);
      final id = c.addNode('decision')!;
      final n = c.document.nodes[id]!;
      // The visible center in document units is (300, 200); the node is centered there, snapped to the 20 unit grid.
      expect(n.bounds.center.x, closeTo(300, 20));
      expect(n.bounds.center.y, closeTo(200, 20));
      expect(n.position.x % 20, 0);
      expect(n.size, const fe.Size(140, 90));
      expect(c.selectedNodeIds, {id});
      c.undo();
      expect(c.document.nodes.containsKey(id), isFalse);
    });

    test('move gesture: one undo step, absolute from the start, snapping lands on the grid', () {
      final c = newController()..setSnapToGrid(true);
      c.selectNodes(['s']);
      c.beginMove();
      c.moveTo(const Offset(7, 0));
      expect(c.document.nodes['s']!.position.x, 100);
      c.moveTo(const Offset(17, 33));
      expect(c.document.nodes['s']!.position, const fe.Point(120, 140));
      c.moveTo(const Offset(45, 5));
      c.endMove();
      expect(c.document.nodes['s']!.position, const fe.Point(140, 100));
      c.undo();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
    });

    test('cancelGesture rolls a move back without history', () {
      final c = newController();
      c.selectNodes(['s']);
      c.beginMove();
      c.moveTo(const Offset(50, 50));
      c.cancelGesture();
      expect(c.document.nodes['s']!.position, const fe.Point(100, 100));
      expect(c.canUndo, isFalse);
      expect(c.isMoving, isFalse);
    });

    test('moving a selected group moves its members once, even if they are selected too', () {
      final c = newController();
      c.selectNodes(['s', 'p']);
      c.groupSelection();
      final gid = c.document.groups.keys.single;
      c.selectGroups([gid]);
      c.selectNodes(['s', 'p'], additive: true);
      c.beginMove();
      c.moveTo(const Offset(10, 20));
      c.endMove();
      expect(c.document.nodes['s']!.position, const fe.Point(110, 120));
      expect(c.document.nodes['p']!.position, const fe.Point(410, 120));
      expect(c.document.groups[gid]!.bounds.left, closeTo(100 - 24 + 10, 1e-9));
    });

    test('resize keeps the opposite corner and enforces a minimum size', () {
      final c = newController();
      c.selectNodes(['p']);
      c.beginResize('p', HandleKind.topLeft);
      c.resizeTo(const Offset(380, 80));
      final n = c.document.nodes['p']!;
      expect(n.position, const fe.Point(380, 80));
      expect(n.size, const fe.Size(160, 90));
      c.resizeTo(const Offset(900, 900));
      final m = c.document.nodes['p']!;
      expect(m.size.width, FlowchartController.minNodeSize);
      expect(m.bounds.right, 540);
      c.endResize();
      c.undo();
      expect(c.document.nodes['p']!.bounds.rect, const Rect.fromLTWH(400, 100, 140, 70));
    });

    test('connection draft: valid targets only, one undo step', () {
      final c = newController();
      c.beginConnection('s', 'right', const Offset(220, 130));
      c.updateConnection(const Offset(10, 10), const HitNone());
      expect(c.draft!.canConnect, isFalse);
      c.updateConnection(const Offset(160, 130), const HitNode('s')); // itself
      expect(c.draft!.canConnect, isFalse);
      c.updateConnection(const Offset(400, 135), const HitPort('d', 'top'));
      expect(c.draft!.canConnect, isTrue);
      expect(c.commitConnection(), isTrue);
      final e = c.document.edges.values.firstWhere((e) => e.targetId == 'd' && e.sourceId == 's');
      expect((e.sourcePortId, e.targetPortId), ('right', 'top'));
      expect(c.selectedEdgeIds, {e.id});
      c.undo();
      expect(c.document.edges.length, 2);
    });

    test('a draft dropped on nothing makes no edge', () {
      final c = newController();
      c.beginConnection('s', null, Offset.zero);
      c.updateConnection(const Offset(900, 900), const HitNone());
      expect(c.commitConnection(), isFalse);
      expect(c.document.edges.length, 2);
      expect(c.draft, isNull);
    });

    test('a port that cannot receive is not a target', () {
      final c = newController();
      c.beginConnection('p', 'bottom', Offset.zero);
      c.updateConnection(Offset.zero, const HitPort('s', 'right')); // the Start's right port only emits
      expect(c.draft!.canConnect, isFalse);
    });

    test('copy and paste make new ids and move further each time', () {
      final c = newController();
      c.selectNodes(['p', 'd']);
      c.copy();
      c.paste();
      expect(c.document.nodes.length, 5);
      final first = c.selectedNodeIds.toList();
      c.paste();
      expect(c.document.nodes.length, 7);
      final second = c.selectedNodeIds.toList();
      expect(first.toSet().intersection(second.toSet()), isEmpty);
      // The edge between the two copied nodes is copied with them.
      expect(c.document.edges.length, 4);
      final a = c.document.nodes[first.first]!, b = c.document.nodes[second.first]!;
      expect((b.position.x - a.position.x), greaterThan(0));
    });

    test('duplicate selects the copies', () {
      final c = newController();
      c.selectNodes(['s']);
      c.duplicateSelection();
      expect(c.document.nodes.length, 4);
      expect(c.selectedNodeIds.length, 1);
      expect(c.selectedNodeIds.single, isNot('s'));
    });

    test('cut removes and paste restores', () {
      final c = newController();
      c.selectNodes(['d']);
      c.cut();
      expect(c.document.nodes.containsKey('d'), isFalse);
      c.paste();
      expect(c.document.nodes.length, 3);
      expect(c.canPaste, isTrue);
    });

    test('group and ungroup', () {
      final c = newController();
      c.selectNodes(['s', 'p']);
      c.groupSelection(title: 'Intake');
      expect(c.document.groups.length, 1);
      expect(c.document.nodes['s']!.groupId, isNotNull);
      c.ungroupSelection();
      expect(c.document.groups, isEmpty);
      expect(c.document.nodes['s']!.groupId, isNull);
      expect(c.document.nodes.length, 3);
    });

    test('nudge moves the selection one undo step', () {
      final c = newController();
      c.selectNodes(['s', 'p']);
      c.nudge(const Offset(0, 5));
      expect(c.document.nodes['s']!.position.y, 105);
      expect(c.document.nodes['p']!.position.y, 105);
      c.undo();
      expect(c.document.nodes['s']!.position.y, 100);
    });

    test('text editing commits one undo step and ignores unchanged text', () {
      final c = newController();
      c.beginEdit('s');
      expect(c.editingNodeId, 's');
      c.commitEdit('Begin');
      expect(c.document.nodes['s']!.text, 'Begin');
      c.undo();
      expect(c.document.nodes['s']!.text, 'Start');
      c.beginEdit('s');
      c.commitEdit('Start');
      expect(c.canUndo, isFalse);
      c.beginEdit('s');
      c.cancelEdit();
      expect(c.editingNodeId, isNull);
    });

    test('selectNextNode walks nodes in reading order and wraps', () {
      final c = newController()..viewportSize = const Size(2000, 2000);
      c.selectNextNode();
      expect(c.selectedNodeIds, {'s'});
      c.selectNextNode();
      expect(c.selectedNodeIds, {'p'});
      c.selectNextNode();
      expect(c.selectedNodeIds, {'d'});
      c.selectNextNode();
      expect(c.selectedNodeIds, {'s'});
      c.selectNextNode(forward: false);
      expect(c.selectedNodeIds, {'d'});
    });

    test('fitToContent shows every node; centerOnNode centers it; both leave the document alone', () {
      final c = newController()..viewportSize = const Size(900, 600);
      final before = fe.encodeFlowchart(c.document);
      c.fitToContent();
      final vis = c.visibleDocumentRect;
      for (final n in c.document.nodes.values) {
        expect(vis.contains(Offset(n.bounds.left, n.bounds.top)) && vis.contains(Offset(n.bounds.right, n.bounds.bottom)), isTrue, reason: n.id);
      }
      c.centerOnNode('d');
      final s = c.view.toScreen(c0(c, 'd'));
      expect(s.dx, closeTo(450, 1e-9));
      expect(s.dy, closeTo(300, 1e-9));
      expect(fe.encodeFlowchart(c.document), before);
    });

    test('route cache returns the same object until something relevant changes', () {
      final c = newController();
      final a = c.routeOf('e1')!;
      expect(identical(c.routeOf('e1'), a), isTrue);
      c.selectNodes(['d']);
      c.nudge(const Offset(0, 10)); // moves d, which e1 does not touch
      expect(identical(c.routeOf('e1'), a), isTrue);
      c.selectNodes(['s']);
      c.nudge(const Offset(0, 10));
      expect(identical(c.routeOf('e1'), a), isFalse);
    });

    test('a rejected operation sets lastError and changes nothing', () {
      final c = newController();
      final ok = c.apply(fe.RemoveNodes(['nope']));
      expect(ok, isFalse);
      expect(c.lastError, isNotNull);
      expect(c.document.nodes.length, 3);
    });

    test('load replaces the document and clears history and selection', () {
      final c = newController();
      c.selectNodes(['s']);
      c.nudge(const Offset(1, 1));
      c.load(fe.FlowchartDocument(id: 'other', createdAt: t0), fit: false);
      expect(c.document.id, 'other');
      expect(c.canUndo, isFalse);
      expect(c.hasSelection, isFalse);
    });
  });

  group('overview rendering', () {
    test('the overview picture is recorded once per document and again after an edit', () {
      final c = newController();
      final cache = OverviewCache();
      final theme = FlowchartThemeData.light();
      final a = cache.pictureFor(c, theme);
      c.view = const ViewTransform(scale: 0.1, offset: Offset(30, 40)); // panning and zooming do not re-record
      expect(identical(cache.pictureFor(c, theme), a), isTrue);
      expect(cache.recordings, 1);
      c.selectNodes(['s']);
      c.nudge(const Offset(5, 0));
      cache.pictureFor(c, theme);
      expect(cache.recordings, 2);
      cache.pictureFor(c, FlowchartThemeData.dark());
      expect(cache.recordings, 3);
      // Regression (measured on the phone): an equal theme built anew each
      // frame must not re-record the picture.
      cache.pictureFor(c, FlowchartThemeData.dark());
      cache.pictureFor(c, FlowchartThemeData.dark().copyWith());
      expect(cache.recordings, 3);
      cache.dispose();
    });
  });

  group('hit testing', () {
    test('node, edge, none, and nodes win over the edges behind them', () {
      final c = newController();
      expect(hitTest(c, const Offset(150, 130)), isA<HitNode>());
      expect((hitTest(c, const Offset(150, 130)) as HitNode).id, 's');
      expect(hitTest(c, const Offset(700, 600)), isA<HitNone>());
      // e1 runs between s (right edge x=220) and p (left edge x=400).
      expect((hitTest(c, const Offset(310, 131)) as HitEdge).id, 'e1');
    });

    test('a diamond is not hit in its empty corner with a mouse, but is with touch', () {
      final c = newController();
      const corner = Offset(404, 304);
      expect(hitTest(c, corner), isA<HitNone>());
      expect(hitTest(c, corner, metrics: const HitMetrics.touch()), isA<HitNode>());
    });

    test('ports of a selected node can be hit; unselected ones cannot', () {
      final c = newController();
      expect(hitTest(c, const Offset(215, 130)), isA<HitNode>().having((h) => h.id, 'id', 's')); // near the right edge, but no port is shown yet
      c.selectNodes(['s']);
      final h = hitTest(c, const Offset(222, 131)) as HitPort;
      expect((h.nodeId, h.portId), ('s', 'right'));
      expect(hitTest(c, const Offset(222, 131), includePorts: false), isNot(isA<HitPort>()));
    });

    test('regression (seen on a phone): a selected node that is small on screen can still be grabbed in the middle', () {
      // At scale 0.36 a 140x70 node is about 50x25 px, smaller than the
      // finger-sized port targets (20 px) around its side midpoints.
      final c = newController()..view = const ViewTransform(scale: 0.36);
      c.selectNodes(['p']);
      const touch = HitMetrics.touch();
      final center = c.document.nodes['p']!.bounds.center;
      expect(hitTest(c, Offset(center.x, center.y), metrics: touch), isA<HitNode>().having((h) => h.id, 'id', 'p'));
      // Just outside the bottom edge, the port is still reachable.
      final below = hitTest(c, Offset(center.x, 100 + 70 + 10), metrics: touch);
      expect(below, isA<HitPort>().having((h) => h.portId, 'port', 'bottom'));
      // Inside, but closer to a corner than to the center: the handle wins.
      expect(hitTest(c, const Offset(404, 103), metrics: touch), isA<HitHandle>());
    });

    test('resize handles of a single selected node win over ports and the node', () {
      final c = newController();
      c.selectNodes(['p']);
      final h = hitTest(c, const Offset(540, 170)) as HitHandle;
      expect((h.nodeId, h.handle), ('p', HandleKind.bottomRight));
      expect((hitTest(c, const Offset(400, 100)) as HitHandle).handle, HandleKind.topLeft);
    });

    test('touch targets are larger than mouse targets', () {
      final c = newController();
      const p = Offset(310, 150); // 15 units below the edge segment
      expect(hitTest(c, p), isA<HitNone>());
      expect(hitTest(c, p, metrics: const HitMetrics.touch()), isA<HitEdge>());
    });

    test('target sizes are in screen pixels: zoomed out, a larger document distance still hits', () {
      final c = newController()..view = const ViewTransform(scale: 0.25);
      // 6 px / 0.25 = 24 document units of slop around the edge.
      expect(hitTest(c, const Offset(310, 131 + 20)), isA<HitEdge>());
      c.view = const ViewTransform(scale: 4);
      expect(hitTest(c, const Offset(313, 132)), isA<HitNone>()); // 3.6 units = 14 px away at 4x
    });

    test('group: the title strip and the frame hit, the inside does not', () {
      final c = newController();
      c.selectNodes(['p', 'd']);
      c.groupSelection();
      final g = c.document.groups.values.single;
      final r = g.bounds;
      expect(hitTest(c, Offset(r.left + r.width / 2, r.top + 5)), isA<HitGroup>());
      expect(hitTest(c, Offset(r.left + 1, r.top + 80)), isA<HitGroup>());
      expect(hitTest(c, Offset(r.left + 8, r.top + 200)), isA<HitNone>());
    });
  });
}
