import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

final ctx = OpContext(NodeTypeRegistry.builtIn());

FlowchartDocument applied(FlowchartDocument d, LayoutResult r) => r.operation(d).apply(d, ctx).document;

Point center(FlowchartDocument d, String id) => d.nodes[id]!.bounds.center;

/// start -> a -> d? -yes-> b -> end ; d? -no-> c -> end
FlowchartDocument branchDoc() => FlowchartDocument(id: 'b', createdAt: t0, nodes: [
      node('s', 'start', 500, 500),
      node('a', 'process', 10, 10),
      node('d', 'decision', 300, 0, h: 90),
      node('b', 'process', 0, 400),
      node('c', 'process', 600, 50),
      node('e', 'end', 50, 900),
    ], edges: [
      edge('1', 's', 'a'),
      edge('2', 'a', 'd'),
      edge('3', 'd', 'b', label: 'yes'),
      edge('4', 'd', 'c', label: 'no'),
      edge('5', 'b', 'e'),
      edge('6', 'c', 'e'),
    ]);

void expectNoOverlap(FlowchartDocument d, {String reason = ''}) {
  final ns = d.nodesSorted.where((n) => n.type != 'annotation').toList();
  for (var i = 0; i < ns.length; i++) {
    for (var j = i + 1; j < ns.length; j++) {
      expect(ns[i].bounds.overlaps(ns[j].bounds), isFalse, reason: '${ns[i].id} overlaps ${ns[j].id} $reason');
    }
  }
}

/// No two nodes overlap (annotations included), no group box covers a node
/// outside the group, and boxes of groups not nested in each other are apart.
void expectClear(FlowchartDocument d, {String reason = ''}) {
  final ns = d.nodesSorted.toList();
  for (var i = 0; i < ns.length; i++) {
    for (var j = i + 1; j < ns.length; j++) {
      expect(ns[i].bounds.overlaps(ns[j].bounds), isFalse, reason: '${ns[i].id} overlaps ${ns[j].id} $reason');
    }
  }
  bool within(String? g, String outer) {
    for (var cur = g, k = 0; cur != null && k < 100; cur = d.groups[cur]?.parentId, k++) {
      if (cur == outer) return true;
    }
    return false;
  }

  final gs = d.groupsSorted.where((g) => d.nodes.values.any((n) => within(n.groupId, g.id))).toList();
  for (final g in gs) {
    for (final n in ns) {
      if (!within(n.groupId, g.id)) expect(g.bounds.overlaps(n.bounds), isFalse, reason: 'group ${g.id} covers ${n.id} $reason');
    }
  }
  for (var i = 0; i < gs.length; i++) {
    for (var j = i + 1; j < gs.length; j++) {
      if (within(gs[i].id, gs[j].id) || within(gs[j].id, gs[i].id)) continue;
      expect(gs[i].bounds.overlaps(gs[j].bounds), isFalse, reason: 'groups ${gs[i].id} and ${gs[j].id} $reason');
    }
  }
}

void main() {
  test('an empty diagram and a single node', () {
    expect(layeredLayout(emptyDoc()).positions, isEmpty);
    final one = FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('a', 'process', 40, 60)]);
    expect(layeredLayout(one).positions['a'], const Point(40, 60));
  });

  test('top to bottom: ranks follow the flow and branches sit side by side', () {
    final d = applied(branchDoc(), layeredLayout(branchDoc(), options: const LayoutOptions(direction: LayoutDirection.topToBottom)));
    expect(center(d, 's').y, lessThan(center(d, 'a').y));
    expect(center(d, 'a').y, lessThan(center(d, 'd').y));
    expect(center(d, 'b').y, center(d, 'c').y);
    expect(center(d, 'e').y, greaterThan(center(d, 'b').y));
    expect(center(d, 'b').x, isNot(center(d, 'c').x));
    // The decision sits between its two branches.
    final lo = [center(d, 'b').x, center(d, 'c').x].reduce((a, b) => a < b ? a : b);
    final hi = [center(d, 'b').x, center(d, 'c').x].reduce((a, b) => a > b ? a : b);
    expect(center(d, 'd').x, inInclusiveRange(lo, hi));
    expectNoOverlap(d);
  });

  test('a straight chain is aligned on one line', () {
    final chain = FlowchartDocument(id: 'c', createdAt: t0, nodes: [for (var i = 0; i < 5; i++) node('n$i', 'process', i * 37.0, i * 300.0 - i * i * 20)], edges: [for (var i = 0; i < 4; i++) edge('e$i', 'n$i', 'n${i + 1}')]);
    final d = applied(chain, layeredLayout(chain));
    final xs = {for (var i = 0; i < 5; i++) center(d, 'n$i').x};
    expect(xs.length, 1);
  });

  test('all four directions order the ranks accordingly', () {
    for (final dir in LayoutDirection.values) {
      final r = layeredLayout(branchDoc(), options: LayoutOptions(direction: dir));
      final d = applied(branchDoc(), r);
      final s = center(d, 's'), e = center(d, 'e');
      switch (dir) {
        case LayoutDirection.topToBottom:
          expect(s.y, lessThan(e.y));
        case LayoutDirection.bottomToTop:
          expect(s.y, greaterThan(e.y));
        case LayoutDirection.leftToRight:
          expect(s.x, lessThan(e.x));
        case LayoutDirection.rightToLeft:
          expect(s.x, greaterThan(e.x));
      }
      expectNoOverlap(d, reason: dir.name);
      expect(d.settings.direction, dir, reason: 'the direction is saved');
    }
  });

  test('loops are kept and the Start node leads', () {
    final r = layeredLayout(loopDoc());
    expect(r.feedbackEdges, 1);
    final d = applied(loopDoc(), r);
    expect(center(d, 's').y, lessThan(center(d, 'd').y));
    expect(center(d, 'd').y, lessThan(center(d, 'f').y));
    expect(d.edges.length, 4, reason: 'no edge is dropped or reversed in the document');
    expect(d.edges['e4']!.sourceId, 'f');
  });

  test('ordering removes avoidable crossings', () {
    // Discovery order puts p before q under a, b: a->q and b->p cross once
    // until the ordering swaps a rank.
    final doc = FlowchartDocument(id: 'k', createdAt: t0, nodes: [node('a', 'start', 0, 0), node('b', 'start', 200, 0), node('p', 'end', 0, 200), node('q', 'end', 200, 200)], edges: [edge('1', 'a', 'p'), edge('2', 'a', 'q'), edge('3', 'b', 'p')]);
    expect(layeredLayout(doc, options: const LayoutOptions(sweeps: 0)).crossings, 1, reason: 'the case must start with a crossing');
    expect(layeredLayout(doc).crossings, 0);
  });

  test('the same content laid out from different construction orders gives the same positions', () {
    final d = randomDoc(3, nodes: 40, edges: 60, structures: false);
    final shuffled = FlowchartDocument(id: d.id, createdAt: t0, nodes: d.nodesSorted.reversed, edges: d.edgesSorted.reversed);
    final a = layeredLayout(d), b = layeredLayout(shuffled);
    expect(a.positions, b.positions);
    expect(a.crossings, b.crossings);
  });

  test('property: random diagrams in every direction lay out without overlapping nodes', () {
    for (var seed = 0; seed < 15; seed++) {
      final d0 = randomDoc(seed, nodes: 30, edges: 45, structures: false);
      for (final dir in LayoutDirection.values) {
        final d = applied(d0, layeredLayout(d0, options: LayoutOptions(direction: dir)));
        expectNoOverlap(d, reason: 'seed $seed ${dir.name}');
        expect(d.nodes.values.every((n) => n.position.isFinite), isTrue);
      }
    }
  });

  test('annotations keep their place', () {
    final d0 = FlowchartDocument(id: 'n', createdAt: t0, nodes: [...branchDoc().nodesSorted, node('note', 'annotation', 999, 999)], edges: branchDoc().edgesSorted);
    final r = layeredLayout(d0);
    expect(r.positions.containsKey('note'), isFalse);
    expect(applied(d0, r).nodes['note']!.position, const Point(999, 999));
  });

  test('an annotation that the laid-out nodes would cover moves beside its nearest node', () {
    // The note sits where the branch ends up; it must move, and not far.
    final d0 = FlowchartDocument(id: 'n', createdAt: t0, nodes: [...branchDoc().nodesSorted, node('note', 'annotation', 10, 100, w: 200, h: 90)], edges: branchDoc().edgesSorted);
    final d = applied(d0, layeredLayout(d0));
    final note = d.nodes['note']!.bounds;
    for (final n in d.nodesSorted) {
      if (n.id != 'note') expect(note.overlaps(n.bounds), isFalse, reason: 'note over ${n.id}');
    }
    final nearest = d.nodesSorted.where((n) => n.id != 'note').map((n) => n.bounds.center.distanceTo(note.center)).reduce((a, b) => a < b ? a : b);
    expect(nearest, lessThan(400));
  });

  test('a node outside a group is kept out of the group box', () {
    // The order-handling sample: "db" follows "ship" (in the group) and
    // shares a rank with "done" (in the group).
    final doc = FlowchartDocument(id: 'o', createdAt: t0, nodes: [
      node('start', 'start', 280, 0),
      node('stock', 'decision', 260, 120),
      node('pay', 'process', 40, 280, group: 'g1'),
      node('back', 'process', 500, 280),
      node('ship', 'process', 40, 420, group: 'g1'),
      node('db', 'database', 300, 400),
      node('done', 'end', 60, 560, group: 'g1'),
    ], edges: [
      edge('e1', 'start', 'stock'),
      edge('e2', 'stock', 'pay'),
      edge('e3', 'stock', 'back'),
      edge('e4', 'pay', 'ship'),
      edge('e5', 'back', 'stock'),
      edge('e6', 'ship', 'done'),
      edge('e7', 'ship', 'db'),
    ], groups: [
      FlowGroup(id: 'g1', title: 'Fulfilment', bounds: const Rect(10, 240, 250, 400)),
    ]);
    for (final dir in LayoutDirection.values) {
      final d = applied(doc, layeredLayout(doc, options: LayoutOptions(direction: dir)));
      expectClear(d, reason: dir.name);
    }
  });

  test('property: random diagrams with nested groups and annotations leave nothing overlapping', () {
    for (var seed = 0; seed < 25; seed++) {
      final d0 = randomDoc(seed, nodes: 30, edges: 40);
      for (final dir in LayoutDirection.values) {
        final d = applied(d0, layeredLayout(d0, options: LayoutOptions(direction: dir, respectLanes: false)));
        expectClear(d, reason: 'seed $seed ${dir.name}');
      }
    }
  });

  test('groups are fitted around their members, nested groups included', () {
    var d = branchDoc();
    d = applied(d, LayoutResult(positions: const {}, laneSizes: const {}, groupBounds: const {}, clearedWaypoints: const [], feedbackEdges: 0, crossings: 0, direction: d.settings.direction));
    d = PutGroup(FlowGroup(id: 'outer', title: '', bounds: const Rect(0, 0, 10, 10))).apply(d, ctx).document;
    d = PutGroup(FlowGroup(id: 'inner', title: '', bounds: const Rect(0, 0, 10, 10), parentId: 'outer')).apply(d, ctx).document;
    d = PutNode(d.nodes['b']!.copyWith(groupId: 'inner')).apply(d, ctx).document;
    d = PutNode(d.nodes['c']!.copyWith(groupId: 'outer')).apply(d, ctx).document;
    final out = applied(d, layeredLayout(d));
    final inner = out.groups['inner']!.bounds, outer = out.groups['outer']!.bounds;
    final b = out.nodes['b']!.bounds, c = out.nodes['c']!.bounds;
    bool inside(Rect r, Rect o) => r.left >= o.left && r.top >= o.top && r.right <= o.right && r.bottom <= o.bottom;
    expect(inside(b, inner), isTrue);
    expect(inside(inner, outer), isTrue);
    expect(inside(c, outer), isTrue);
  });

  test('swimlanes: every node stays in its lane, lanes grow to fit, the flow runs along the lanes', () {
    var d = branchDoc();
    for (final (i, id) in [(0, 'sales'), (1, 'ops')]) {
      d = PutLane(FlowLane(id: id, title: id, order: i, size: 50)).apply(d, ctx).document;
    }
    for (final (n, lane) in [('s', 'sales'), ('a', 'sales'), ('d', 'sales'), ('b', 'ops'), ('c', 'ops'), ('e', 'ops')]) {
      d = PutNode(d.nodes[n]!.copyWith(laneId: lane)).apply(d, ctx).document;
    }
    final r = layeredLayout(d, options: const LayoutOptions(direction: LayoutDirection.topToBottom));
    expect(r.direction, LayoutDirection.leftToRight, reason: 'horizontal lanes need a left-right flow');
    expect(r.notes, isNotEmpty);
    final out = applied(d, r);
    final bands = {for (final b in laneBands(out)) b.lane.id: b};
    for (final n in out.nodesSorted) {
      final b = bands[n.laneId]!;
      expect(n.bounds.top, greaterThanOrEqualTo(b.start), reason: n.id);
      expect(n.bounds.bottom, lessThanOrEqualTo(b.end), reason: n.id);
      expect(laneAt(out, n.bounds.center), n.laneId);
    }
    expect(out.lanes['sales']!.size, greaterThanOrEqualTo(120));
    expect(center(out, 's').x, lessThan(center(out, 'e').x));
    expectNoOverlap(out);
  });

  test('manual waypoints of moved edges are removed and listed; the whole layout is one undo step', () {
    var d = branchDoc();
    d = PutEdge(d.edges['3']!.copyWith(waypoints: [const Point(1, 2)])).apply(d, ctx).document;
    final r = layeredLayout(d);
    expect(r.clearedWaypoints, ['3']);
    final ed = FlowchartEditor(d);
    expect(ed.apply(r.operation(d)), isTrue);
    expect(ed.document.edges['3']!.waypoints, isEmpty);
    ed.undo();
    expect(ed.document, d);
    expect(ed.canUndo, isFalse);
    final keep = layeredLayout(d, options: const LayoutOptions(clearWaypoints: false));
    expect(keep.clearedWaypoints, isEmpty);
  });

  test('without lanes the diagram stays where it was (same top-left)', () {
    final d0 = branchDoc();
    final d = applied(d0, layeredLayout(d0));
    Rect box(FlowchartDocument x) => Rect.union(x.nodes.values.map((n) => n.bounds))!;
    expect(box(d).left, closeTo(box(d0).left, 1e-6));
    expect(box(d).top, closeTo(box(d0).top, 1e-6));
  });

  test('a long chain of 5000 nodes lays out without stack overflow', () {
    const n = 5000;
    final d = FlowchartDocument(id: 'long', createdAt: t0, nodes: [for (var i = 0; i < n; i++) node('n$i', 'process', 0, 0)], edges: [for (var i = 0; i + 1 < n; i++) edge('e$i', 'n$i', 'n${i + 1}')]);
    final r = layeredLayout(d);
    expect(r.positions.length, n);
  });

  test('lane helpers', () {
    var d = emptyDoc();
    d = PutLane(FlowLane(id: 'b', title: '', order: 1, size: 100)).apply(d, ctx).document;
    d = PutLane(FlowLane(id: 'a', title: '', order: 0, size: 50)).apply(d, ctx).document;
    final bands = laneBands(d);
    expect([for (final b in bands) (b.lane.id, b.start, b.end)], [('a', 0.0, 50.0), ('b', 50.0, 150.0)]);
    expect(laneAt(d, const Point(999, 70)), 'b');
    expect(laneAt(d, const Point(0, 200)), isNull);
    expect(bands.first.rect(-10, 90), const Rect(-10, 0, 100, 50));
  });
}
