import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

final ctx = OpContext(NodeTypeRegistry.builtIn());

FlowchartDocument apply(FlowchartDocument d, FlowOp op) => op.apply(d, ctx).document;

void main() {
  group('model', () {
    test('every item keeps its identity when moved, resized or edited', () {
      final n = node('a', 'process', 1, 2, text: 'x');
      final m = n.copyWith(position: const Point(9, 9), size: const Size(10, 10), text: 'y');
      expect(m.id, 'a');
      expect(n.position, const Point(1, 2));
    });

    test('semantic type and visual shape are independent', () {
      final reg = NodeTypeRegistry.builtIn();
      final d = node('a', 'decision', 0, 0);
      expect(reg.shapeOf(d), 'diamond');
      expect(reg.shapeOf(d.copyWith(shape: 'hexagon')), 'hexagon');
      expect(reg.roleOf(d.copyWith(shape: 'hexagon')), NodeRole.decision);
    });

    test('built-in types cover the required list', () {
      final reg = NodeTypeRegistry.builtIn();
      for (final t in ['start', 'end', 'process', 'decision', 'input', 'output', 'document', 'database', 'subprocess', 'connector', 'manualOperation', 'annotation']) {
        expect(reg.isKnownType(t), isTrue, reason: t);
      }
    });

    test('custom types and shapes extend the registry without changing it', () {
      final base = NodeTypeRegistry.builtIn();
      final ext = base.withType(NodeTypeDefinition(id: 'acme.review', role: NodeRole.process, defaultShape: 'star', defaultSize: const Size(100, 100)));
      expect(base.isKnownType('acme.review'), isFalse);
      expect(ext.isKnownType('acme.review'), isTrue);
      expect(ext.isKnownShape('star'), isTrue);
    });

    test('parallel edges and cycles are representable', () {
      final d = FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('a', 'process', 0, 0), node('b', 'process', 0, 0)], edges: [edge('e1', 'a', 'b'), edge('e2', 'a', 'b'), edge('e3', 'b', 'a'), edge('e4', 'a', 'a')]);
      expect(d.edges.length, 4);
    });

    test('equal content gives equal documents regardless of construction order', () {
      final a = FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('a', 'process', 0, 0), node('b', 'process', 5, 5)], edges: [edge('e1', 'a', 'b')]);
      final b = FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('b', 'process', 5, 5), node('a', 'process', 0, 0)], edges: [edge('e1', 'a', 'b')]);
      expect(a, b);
      expect(encodeFlowchart(a), encodeFlowchart(b));
    });

    test('documents are immutable views', () {
      final d = loopDoc();
      expect(() => d.nodes['z'] = node('z', 'process', 0, 0), throwsUnsupportedError);
      expect(() => d.nodes['s']!.tags.add('x'), throwsUnsupportedError);
    });
  });

  group('operations', () {
    test('PutNode adds, and the inverse removes', () {
      final d = emptyDoc();
      final o = PutNode(node('a', 'process', 0, 0)).apply(d, ctx);
      expect(o.document.nodes.keys, ['a']);
      expect(apply(o.document, o.inverse), d);
    });

    test('PutNode replaces and the inverse restores the previous node', () {
      final d = apply(emptyDoc(), PutNode(node('a', 'process', 0, 0, text: 'old')));
      final o = PutNode(node('a', 'process', 0, 0, text: 'new')).apply(d, ctx);
      expect(o.document.nodes['a']!.text, 'new');
      expect(apply(o.document, o.inverse), d);
    });

    test('an operation that changes nothing returns the same document', () {
      final d = loopDoc();
      expect(identical(PutNode(d.nodes['s']!).apply(d, ctx).document, d), isTrue);
      final e = emptyDoc();
      expect(identical(const SetMeta(title: 'T').apply(e, ctx).document, e), isTrue);
      expect(identical(const SetMeta(title: 'U').apply(e, ctx).document, e), isFalse);
    });

    test('invalid ids are rejected', () {
      expect(() => PutNode(node('bad id', 'process', 0, 0)).apply(emptyDoc(), ctx), throwsA(isA<OperationRejected>()));
      expect(() => PutNode(node('', 'process', 0, 0)).apply(emptyDoc(), ctx), throwsA(isA<OperationRejected>()));
    });

    test('edges need existing endpoints and ports', () {
      final d = apply(emptyDoc(), PutNode(node('a', 'process', 0, 0)));
      expect(() => PutEdge(edge('e', 'a', 'zz')).apply(d, ctx), throwsA(isA<OperationRejected>()));
      expect(() => PutEdge(edge('e', 'zz', 'a')).apply(d, ctx), throwsA(isA<OperationRejected>()));
      expect(() => PutEdge(edge('e', 'a', 'a', fromPort: 'nope')).apply(d, ctx), throwsA(isA<OperationRejected>()));
      expect(PutEdge(edge('e', 'a', 'a', fromPort: 'right', toPort: 'left')).apply(d, ctx).document.edges.length, 1);
    });

    test('a node cannot lose a port that an edge uses', () {
      final d = apply(apply(emptyDoc(), PutNode(node('a', 'process', 0, 0))), PutNode(node('b', 'process', 0, 0)));
      final d2 = apply(d, PutEdge(edge('e', 'a', 'b', fromPort: 'right')));
      final noPorts = d2.nodes['a']!.copyWith(ports: <FlowPort>[]);
      expect(() => PutNode(noPorts).apply(d2, ctx), throwsA(isA<OperationRejected>()));
    });

    test('removing a node removes its edges in sorted order and undo restores everything exactly', () {
      final d = loopDoc();
      final o = RemoveNodes(['d']).apply(d, ctx);
      expect(o.document.nodes.containsKey('d'), isFalse);
      expect(o.document.edges.keys, isEmpty); // all four edges touch d
      expect(apply(o.document, o.inverse), d);
    });

    test('removing unknown ids is rejected and changes nothing', () {
      expect(() => RemoveNodes(['zz']).apply(loopDoc(), ctx), throwsA(isA<OperationRejected>()));
      expect(() => RemoveEdges(['zz']).apply(loopDoc(), ctx), throwsA(isA<OperationRejected>()));
    });

    test('a failing batch changes nothing', () {
      final d = loopDoc();
      final op = Batch('x', [PutNode(node('new', 'process', 0, 0)), RemoveNodes(['missing'])]);
      expect(() => op.apply(d, ctx), throwsA(isA<OperationRejected>()));
      expect(d.nodes.containsKey('new'), isFalse);
    });

    test('groups cannot contain themselves or form cycles, and need existing parents', () {
      var d = emptyDoc();
      d = apply(d, PutGroup(FlowGroup(id: 'g1', title: '', bounds: const Rect(0, 0, 1, 1))));
      d = apply(d, PutGroup(FlowGroup(id: 'g2', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'g1')));
      expect(() => PutGroup(FlowGroup(id: 'g1', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'g2')).apply(d, ctx), throwsA(isA<OperationRejected>()));
      expect(() => PutGroup(FlowGroup(id: 'g1', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'g1')).apply(d, ctx), throwsA(isA<OperationRejected>()));
      expect(() => PutGroup(FlowGroup(id: 'g3', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'nope')).apply(d, ctx), throwsA(isA<OperationRejected>()));
    });

    test('a node cannot refer to a group or lane that does not exist', () {
      expect(() => PutNode(node('a', 'process', 0, 0, group: 'nope')).apply(emptyDoc(), ctx), throwsA(isA<OperationRejected>()));
      expect(() => PutNode(node('a', 'process', 0, 0, lane: 'nope')).apply(emptyDoc(), ctx), throwsA(isA<OperationRejected>()));
    });
  });

  group('commands', () {
    final cmd = FlowCommands(NodeTypeRegistry.builtIn(), SequentialIdGenerator());

    test('addNode uses the type defaults', () {
      final r = cmd.addNode(emptyDoc(), 'decision', const Point(10, 20), text: 'Q');
      final d = apply(emptyDoc(), r.op);
      final n = d.nodes[r.id]!;
      expect(n.size, const Size(140, 90));
      expect(n.position, const Point(10, 20));
    });

    test('moveNodes moves only the chosen nodes and keeps ids', () {
      final d = loopDoc();
      final d2 = apply(d, cmd.moveNodes(d, ['s', 'f'], const Point(5, -5)));
      expect(d2.nodes['s']!.position, const Point(5, -5));
      expect(d2.nodes['f']!.position, const Point(205, 95));
      expect(d2.nodes['d']!.position, d.nodes['d']!.position);
      expect(d2.nodes.keys.toSet(), d.nodes.keys.toSet());
    });

    test('resize keeps identity and rejects non-positive sizes', () {
      final d = loopDoc();
      final d2 = apply(d, cmd.resizeNode(d, 'f', size: const Size(300, 120)));
      expect(d2.nodes['f']!.size, const Size(300, 120));
      expect(() => cmd.resizeNode(d, 'f', size: const Size(0, 10)), throwsA(isA<OperationRejected>()));
    });

    test('group, move group, ungroup keep all content', () {
      final d = loopDoc();
      final g = cmd.groupNodes(d, ['d', 'f'], title: 'Check');
      final d1 = apply(d, g.op);
      expect(d1.nodes['d']!.groupId, g.id);
      expect(d1.groups[g.id]!.title, 'Check');
      final d2 = apply(d1, cmd.moveGroup(d1, g.id, const Point(10, 10)));
      expect(d2.nodes['d']!.position, const Point(10, 110));
      expect(d2.groups[g.id]!.bounds.left, d1.groups[g.id]!.bounds.left + 10);
      expect(d2.nodes['s']!.position, d1.nodes['s']!.position);
      final d3 = apply(d2, cmd.ungroup(d2, g.id));
      expect(d3.groups, isEmpty);
      expect(d3.nodes.length, 4);
      expect(d3.nodes['d']!.groupId, isNull);
    });

    test('nested groups: ungrouping the outer moves members up one level', () {
      var d = loopDoc();
      final outer = cmd.groupNodes(d, ['d', 'f', 'e']);
      d = apply(d, outer.op);
      final inner = cmd.groupNodes(d, ['d', 'f']);
      d = apply(d, inner.op);
      expect(d.groups[inner.id]!.parentId, outer.id);
      d = apply(d, cmd.ungroup(d, inner.id));
      expect(d.nodes['d']!.groupId, outer.id);
      d = apply(d, cmd.ungroup(d, outer.id));
      expect(d.nodes['d']!.groupId, isNull);
    });

    test('deleting a group with contents removes nested groups and nodes, and undoes cleanly', () {
      var d = loopDoc();
      final outer = cmd.groupNodes(d, ['d', 'f']);
      d = apply(d, outer.op);
      final inner = cmd.groupNodes(d, ['f']);
      d = apply(d, inner.op);
      final op = cmd.deleteGroupWithContents(d, outer.id);
      final o = op.apply(d, ctx);
      expect(o.document.groups, isEmpty);
      expect(o.document.nodes.keys.toSet(), {'s', 'e'});
      expect(apply(o.document, o.inverse), d);
    });

    test('lanes: add, reorder, move nodes, remove keeps nodes', () {
      var d = loopDoc();
      final a = cmd.addLane(d, 'Sales');
      d = apply(d, a.op);
      final b = cmd.addLane(d, 'Ops');
      d = apply(d, b.op);
      expect(d.lanesSorted.map((l) => l.title), ['Sales', 'Ops']);
      d = apply(d, cmd.moveLane(d, b.id, 0));
      expect(d.lanesSorted.map((l) => l.title), ['Ops', 'Sales']);
      d = apply(d, cmd.setLane(d, ['d', 'f'], a.id));
      expect(d.nodes['f']!.laneId, a.id);
      d = apply(d, RemoveLane(a.id));
      expect(d.nodes['f']!.laneId, isNull);
      expect(d.nodes.length, 4);
    });

    test('connecting across lanes is an ordinary edge', () {
      var d = loopDoc();
      final a = cmd.addLane(d, 'A');
      d = apply(d, a.op);
      final b = cmd.addLane(d, 'B');
      d = apply(d, b.op);
      d = apply(d, cmd.setLane(d, ['s'], a.id));
      d = apply(d, cmd.setLane(d, ['e'], b.id));
      d = apply(d, cmd.connect(d, 's', 'e').op);
      expect(d.edges.length, 5);
    });

    test('duplicate copies nodes and the edges among them with new ids, offset', () {
      final d = loopDoc();
      final r = cmd.duplicate(d, ['d', 'f']);
      final d2 = apply(d, r.op);
      expect(d2.nodes.length, 6);
      expect(d2.edges.length, 4 + 2); // d->f and f->d
      final copy = d2.nodes[r.nodeIds.first]!;
      expect(copy.position, d.nodes['d']!.position + const Point(40, 40));
      expect(r.nodeIds.toSet().intersection(d.nodes.keys.toSet()), isEmpty);
    });

    test('paste into another document drops missing group and lane references but keeps the node', () {
      var src = loopDoc();
      final lane = cmd.addLane(src, 'X');
      src = apply(src, lane.op);
      src = apply(src, cmd.setLane(src, ['s'], lane.id));
      final clip = cmd.copy(src, ['s']);
      final restored = FlowClipboard.fromJson(clip.toJson());
      final d = emptyDoc(id: 'other');
      final r = cmd.paste(d, restored, offset: Point.zero);
      final d2 = apply(d, r.op);
      expect(d2.nodes.length, 1);
      expect(d2.nodes.values.single.laneId, isNull);
      expect(d2.nodes.values.single.text, 'Start');
    });

    test('deleteSelection with a node and an edge of that node lists the edge once', () {
      final d = loopDoc();
      final o = cmd.deleteSelection(d, nodeIds: ['f'], edgeIds: ['e3', 'e1']).apply(d, ctx);
      expect(o.document.nodes.containsKey('f'), isFalse);
      expect(o.document.edges.keys.toSet(), {'e2'});
      expect(apply(o.document, o.inverse), d);
    });
  });

  group('undo and redo', () {
    test('undo and redo walk back and forth', () {
      final ed = FlowchartEditor(emptyDoc());
      ed.apply(PutNode(node('a', 'process', 0, 0)));
      ed.apply(PutNode(node('b', 'process', 0, 0)));
      expect(ed.document.nodes.length, 2);
      expect(ed.undo(), isTrue);
      expect(ed.document.nodes.keys, ['a']);
      expect(ed.redo(), isTrue);
      expect(ed.document.nodes.length, 2);
      expect(ed.redo(), isFalse);
    });

    test('a new edit clears the redo stack', () {
      final ed = FlowchartEditor(emptyDoc());
      ed.apply(PutNode(node('a', 'process', 0, 0)));
      ed.undo();
      ed.apply(PutNode(node('b', 'process', 0, 0)));
      expect(ed.canRedo, isFalse);
    });

    test('a transaction is one undo step', () {
      final ed = FlowchartEditor(loopDoc());
      final cmd = FlowCommands(NodeTypeRegistry.builtIn(), SequentialIdGenerator());
      ed.transaction('Drag', () {
        for (var i = 0; i < 10; i++) {
          ed.apply(cmd.moveNodes(ed.document, ['s'], const Point(1, 0)));
        }
      });
      expect(ed.document.nodes['s']!.position.x, 10);
      ed.undo();
      expect(ed.document.nodes['s']!.position.x, 0);
      expect(ed.canUndo, isFalse);
    });

    test('rollbackTransaction cancels an open transaction without history', () {
      final ed = FlowchartEditor(loopDoc());
      final before = ed.document;
      ed.beginTransaction('Drag');
      ed.apply(PutNode(node('z', 'process', 0, 0)));
      ed.apply(RemoveNodes(['s']));
      expect(ed.document, isNot(before));
      ed.rollbackTransaction();
      expect(ed.document, before);
      expect(ed.inTransaction, isFalse);
      expect(ed.canUndo, isFalse);
      ed.rollbackTransaction(); // no-op when nothing is open
      expect(ed.document, before);
    });
    test('a transaction that throws rolls back', () {
      final ed = FlowchartEditor(loopDoc());
      expect(
          () => ed.transaction('x', () {
                ed.apply(PutNode(node('z', 'process', 0, 0)));
                ed.apply(RemoveNodes(['missing']));
              }),
          throwsA(isA<OperationRejected>()));
      expect(ed.document.nodes.containsKey('z'), isFalse);
      expect(ed.inTransaction, isFalse);
      expect(ed.canUndo, isFalse);
    });

    test('no-op edits do not create history', () {
      final ed = FlowchartEditor(loopDoc());
      expect(ed.apply(PutNode(ed.document.nodes['s']!)), isFalse);
      expect(ed.canUndo, isFalse);
    });

    test('history is bounded', () {
      final ed = FlowchartEditor(emptyDoc(), historyLimit: 3);
      for (var i = 0; i < 10; i++) {
        ed.apply(PutNode(node('n$i', 'process', 0, 0)));
      }
      var steps = 0;
      while (ed.undo()) {
        steps++;
      }
      expect(steps, 3);
    });

    var appliedTotal = 0;
    test('property: any sequence of operations is fully undone by undoing every step, and fully redone', () {
      for (var seed = 0; seed < 25; seed++) {
        final base = randomDoc(seed, nodes: 12, edges: 15);
        final ed = FlowchartEditor(base);
        final cmd = FlowCommands(NodeTypeRegistry.builtIn(), SequentialIdGenerator(1000));
        final rnd = _Rnd(seed);
        for (var i = 0; i < 40; i++) {
          try {
            if (ed.apply(rnd.randomOp(ed.document, cmd))) appliedTotal++;
          } on OperationRejected {
            // rejected operations leave the document unchanged
          }
        }
        final after = ed.document;
        var n = 0;
        while (ed.undo()) {
          n++;
        }
        expect(ed.document, base, reason: 'seed $seed after $n undos');
        while (ed.redo()) {}
        expect(ed.document, after, reason: 'seed $seed redo');
        expect(encodeFlowchart(ed.document), encodeFlowchart(after));
      }
      expect(appliedTotal, greaterThan(500), reason: 'the property test must actually apply operations');
    });
  });
}

class _Rnd {
  _Rnd(int seed) : _r = _R(seed);
  final _R _r;

  FlowOp randomOp(FlowchartDocument d, FlowCommands cmd) {
    final ids = d.nodesSorted.map((n) => n.id).toList();
    final eids = d.edgesSorted.map((e) => e.id).toList();
    switch (_r.next(9)) {
      case 0:
        return cmd.addNode(d, 'process', Point(_r.next(500).toDouble(), _r.next(500).toDouble())).op;
      case 1:
        return cmd.moveNodes(d, [ids[_r.next(ids.length)]], Point(_r.next(50).toDouble(), 3));
      case 2:
        return cmd.deleteSelection(d, nodeIds: [ids[_r.next(ids.length)]]);
      case 3:
        return cmd.connect(d, ids[_r.next(ids.length)], ids[_r.next(ids.length)]).op;
      case 4:
        return eids.isEmpty ? cmd.addNode(d, 'end', Point.zero).op : cmd.deleteSelection(d, edgeIds: [eids[_r.next(eids.length)]]);
      case 5:
        return cmd.groupNodes(d, [ids[_r.next(ids.length)], ids[_r.next(ids.length)]]).op;
      case 6:
        return cmd.duplicate(d, [ids[_r.next(ids.length)], ids[_r.next(ids.length)]]).op;
      case 7:
        return d.groups.isEmpty ? cmd.addLane(d, 'L').op : cmd.ungroup(d, (d.groups.keys.toList()..sort())[_r.next(d.groups.length)]);
      default:
        return cmd.setText(d, ids[_r.next(ids.length)], 'text ${_r.next(100)}');
    }
  }
}

class _R {
  _R(int seed) : _s = seed * 2654435761 + 12345;
  int _s;
  int next(int n) {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return (_s >> 8) % n;
  }
}
