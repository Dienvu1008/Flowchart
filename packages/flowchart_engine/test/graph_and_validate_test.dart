import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

List<Diagnostic> v(FlowchartDocument d, {DiagramProfile? profile, bool? Function(String)? sub}) =>
    validateFlowchart(d, profile: profile ?? DiagramProfile.process, isSubflowEmpty: sub);

/// Structural and process findings only: these tests stack nodes at the same
/// place on purpose, which the layout hint I003 would report.
List<Diagnostic> vp(FlowchartDocument d) => [for (final x in v(d)) if (!x.ruleId.startsWith('I')) x];

Iterable<String> rules(List<Diagnostic> ds) => ds.map((d) => d.ruleId);

FlowchartDocument docOf(List<FlowNode> n, List<FlowEdge> e, {List<FlowGroup> g = const [], List<FlowLane> l = const []}) =>
    FlowchartDocument(id: 'd', createdAt: t0, nodes: n, edges: e, groups: g, lanes: l);

void main() {
  group('graph', () {
    test('successors, predecessors and reachability follow arrow heads', () {
      final g = FlowGraph(loopDoc());
      expect(g.successors('d'), ['e', 'f']);
      expect(g.predecessors('d'), ['f', 's']);
      expect(g.reachableFrom(['s']), {'s', 'd', 'e', 'f'});
      expect(g.downstream('e'), isEmpty);
      expect(g.upstream('e'), {'s', 'd', 'f'});
    });

    test('a backward edge flows from target to source', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('e', 'a', 'b', dir: EdgeDirection.backward)]);
      final g = FlowGraph(d);
      expect(g.successors('b'), ['a']);
      expect(g.successors('a'), isEmpty);
    });

    test('undirected and two-way edges flow both ways', () {
      for (final dir in [EdgeDirection.both, EdgeDirection.none]) {
        final g = FlowGraph(docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('e', 'a', 'b', dir: dir)]));
        expect(g.successors('a'), ['b']);
        expect(g.successors('b'), ['a']);
      }
    });

    test('cycles are found, including self loops, and acyclic graphs have none', () {
      expect(FlowGraph(loopDoc()).cycles(), [
        ['d', 'f']
      ]);
      final self = docOf([node('a', 'process', 0, 0)], [edge('e', 'a', 'a')]);
      expect(FlowGraph(self).cycles(), [
        ['a']
      ]);
      final chain = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('e', 'a', 'b')]);
      expect(FlowGraph(chain).hasCycle, isFalse);
    });

    test('weak components ignore direction and are ordered by first id', () {
      final d = docOf([for (final i in ['a', 'b', 'c', 'd', 'e']) node(i, 'process', 0, 0)], [edge('1', 'b', 'a'), edge('2', 'd', 'c')]);
      expect(FlowGraph(d).weakComponents(), [
        ['a', 'b'],
        ['c', 'd'],
        ['e']
      ]);
    });

    test('edges with missing ends are ignored, not fatal', () {
      final d = docOf([node('a', 'process', 0, 0)], [edge('e', 'a', 'missing')]);
      expect(FlowGraph(d).successors('a'), isEmpty);
    });

    test('a chain of 100,000 nodes does not overflow the stack', () {
      const n = 100000;
      final d = docOf([for (var i = 0; i < n; i++) node('n$i', 'process', 0, 0)], [for (var i = 0; i + 1 < n; i++) edge('e$i', 'n$i', 'n${i + 1}')]);
      final g = FlowGraph(d);
      expect(g.reachableFrom(['n0']).length, n);
      expect(g.stronglyConnectedComponents().length, n);
      expect(g.weakComponents().length, 1);
    });

    test('parallel edges produce parallel arcs', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('1', 'a', 'b'), edge('2', 'a', 'b')]);
      expect(FlowGraph(d).outArcs('a').length, 2);
      expect(FlowGraph(d).successors('a'), ['b']);
    });
  });

  group('structural validation', () {
    test('a good document has no errors', () {
      expect(v(loopDoc()).where((d) => d.isError), isEmpty);
    });

    test('S002 missing endpoint, with a fix that removes the edge', () {
      final d = docOf([node('a', 'process', 0, 0)], [edge('e', 'a', 'gone')]);
      final s = v(d).where((x) => x.ruleId == 'S002').single;
      expect(s.edgeIds, ['e']);
      expect(s.fix!.op!.apply(d, OpContext(NodeTypeRegistry.builtIn())).document.edges, isEmpty);
    });

    test('S003 missing port', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('e', 'a', 'b', fromPort: 'zz')]);
      expect(rules(v(d)), contains('S003'));
    });

    test('S004 invalid dimensions', () {
      final d = docOf([node('a', 'process', 0, 0, w: 0), node('b', 'process', double.nan, 0), node('c', 'process', 0, 0, h: -5)], []);
      final s = v(d).where((x) => x.ruleId == 'S004').expand((x) => x.nodeIds).toSet();
      expect(s, {'a', 'b', 'c'});
    });

    test('S005 invalid group and lane references and group parent cycles', () {
      final cyc = docOf([
        node('a', 'process', 0, 0, group: 'nope', lane: 'nolane')
      ], [], g: [
        FlowGroup(id: 'g1', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'g2'),
        FlowGroup(id: 'g2', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'g1'),
        FlowGroup(id: 'g3', title: '', bounds: const Rect(0, 0, 1, 1), parentId: 'missing'),
      ]);
      final s5 = v(cyc).where((x) => x.ruleId == 'S005').toList();
      expect(s5.length, greaterThanOrEqualTo(4));
    });

    test('S001 duplicate port ids on a node', () {
      final n = node('a', 'process', 0, 0).copyWith(ports: [
        const FlowPort(id: 'p', direction: PortDirection.both, anchor: PortAnchor.side(Side.top)),
        const FlowPort(id: 'p', direction: PortDirection.both, anchor: PortAnchor.side(Side.left)),
      ]);
      expect(rules(v(docOf([n], []))), contains('S001'));
    });

    test('S006 bad ids, colors and mixed lane orientation', () {
      final n = node('bad id', 'process', 0, 0).copyWith(style: const BoxStyle(fill: 'red'));
      final d = docOf([n], [], l: [
        FlowLane(id: 'l1', title: '', order: 0, size: 100),
        FlowLane(id: 'l2', title: '', order: 1, size: 100, orientation: LaneOrientation.vertical),
      ]);
      expect(v(d).where((x) => x.ruleId == 'S006').length, 3);
    });

    test('S007 limits', () {
      final d = docOf([for (var i = 0; i < 5; i++) node('n$i', 'process', 0, 0)], []);
      final out = validateFlowchart(d, limits: const FlowchartLimits(maxNodes: 3));
      expect(rules(out), contains('S007'));
    });

    test('structural rules cannot be switched off by a profile', () {
      final d = docOf([node('a', 'process', 0, 0)], [edge('e', 'a', 'gone')]);
      final p = const DiagramProfile('x', {'S002': null});
      expect(rules(v(d, profile: p)), contains('S002'));
    });
  });

  group('process diagnostics', () {
    test('a sound process raises no warnings', () {
      final d = docOf([
        node('s', 'start', 0, 0, text: 'S'),
        node('p', 'process', 0, 0, text: 'P'),
        node('e', 'end', 0, 0, text: 'E'),
      ], [
        edge('1', 's', 'p'),
        edge('2', 'p', 'e')
      ]);
      expect(vp(d), isEmpty);
    });

    test('loops, many starts, many ends and parallel branches are not errors or warnings by themselves', () {
      final d = docOf([
        node('s1', 'start', 0, 0),
        node('s2', 'start', 0, 0),
        node('d', 'decision', 0, 0, text: 'ok?'),
        node('p', 'process', 0, 0),
        node('e1', 'end', 0, 0),
        node('e2', 'end', 0, 0),
      ], [
        edge('1', 's1', 'd'),
        edge('2', 's2', 'd'),
        edge('3', 'd', 'e1', label: 'y'),
        edge('4', 'd', 'p', label: 'n'),
        edge('5', 'p', 'd'),
        edge('6', 'd', 'e2', label: 'z'),
      ]);
      expect(vp(d), isEmpty);
    });

    test('P001 and P002 missing start and end, but not for an empty document or annotation-only', () {
      final d = docOf([node('p', 'process', 0, 0), node('q', 'process', 0, 0)], [edge('e', 'p', 'q')]);
      expect(rules(v(d)), containsAll(['P001', 'P002']));
      expect(v(emptyDoc()), isEmpty);
      expect(v(docOf([node('a', 'annotation', 0, 0)], [])), isEmpty);
    });

    test('P003 decision with fewer than two outgoing paths', () {
      final d = docOf([node('s', 'start', 0, 0), node('d', 'decision', 0, 0, text: 'Q?'), node('e', 'end', 0, 0)], [edge('1', 's', 'd'), edge('2', 'd', 'e', label: 'x')]);
      final p = v(d).where((x) => x.ruleId == 'P003').single;
      expect(p.nodeIds, ['d']);
      expect(p.message, contains('Q?'));
    });

    test('P004 unlabeled branches; a condition also explains a branch', () {
      final d = docOf([
        node('s', 'start', 0, 0),
        node('d', 'decision', 0, 0),
        node('a', 'end', 0, 0),
        node('b', 'end', 0, 0),
      ], [
        edge('1', 's', 'd'),
        edge('2', 'd', 'a'),
        edge('3', 'd', 'b').copyWith(condition: 'x > 1'),
      ]);
      final p = v(d).where((x) => x.ruleId == 'P004').single;
      expect(p.edgeIds, ['2']);
    });

    test('P005 unreachable nodes only when a Start exists', () {
      final d = docOf([node('s', 'start', 0, 0), node('a', 'process', 0, 0), node('x', 'process', 0, 0), node('y', 'end', 0, 0)], [edge('1', 's', 'a'), edge('2', 'x', 'y')]);
      expect(v(d).where((x) => x.ruleId == 'P005').single.nodeIds, ['x', 'y']);
      final noStart = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('1', 'a', 'b')]);
      expect(rules(v(noStart)), isNot(contains('P005')));
    });

    test('P006 dead end process node, End is fine', () {
      final d = docOf([node('s', 'start', 0, 0), node('p', 'process', 0, 0, text: 'Stuck'), node('e', 'end', 0, 0)], [edge('1', 's', 'p'), edge('2', 's', 'e')]);
      expect(v(d).where((x) => x.ruleId == 'P006').single.nodeIds, ['p']);
    });

    test('P007 reports each separate part except the largest', () {
      final d = docOf([node('s', 'start', 0, 0), node('a', 'end', 0, 0), node('x', 'process', 0, 0), node('y', 'process', 0, 0), node('z', 'process', 0, 0)], [edge('1', 's', 'a'), edge('2', 'x', 'y')]);
      final p = v(d).where((x) => x.ruleId == 'P007').toList();
      expect(p.length, 2);
      expect(p.map((e) => e.nodeIds).toList(), containsAll([['x', 'y'], ['z']]));
    });

    test('annotations are never counted as loose parts or dead ends', () {
      final d = docOf([node('s', 'start', 0, 0), node('e', 'end', 0, 0), node('n', 'annotation', 0, 0, text: 'note')], [edge('1', 's', 'e')]);
      expect(vp(d), isEmpty);
    });

    test('P008 subprocess without a target or with an empty one', () {
      final noTarget = docOf([node('s', 'subprocess', 0, 0)], []);
      expect(rules(v(noTarget)), contains('P008'));
      final withTarget = docOf([node('s', 'subprocess', 0, 0).copyWith(subflowId: 'other')], []);
      expect(rules(v(withTarget, sub: (id) => false)), isNot(contains('P008')));
      expect(rules(v(withTarget, sub: (id) => true)), contains('P008'));
      expect(rules(v(withTarget, sub: (id) => null)), isNot(contains('P008')));
    });

    test('P009 a loop without a decision is only information in the process profile', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('1', 'a', 'b'), edge('2', 'b', 'a')]);
      expect(v(d).firstWhere((x) => x.ruleId == 'P009').severity, Severity.info);
      expect(v(d, profile: DiagramProfile.strict).firstWhere((x) => x.ruleId == 'P009').severity, Severity.warning);
      expect(rules(v(loopDoc())), isNot(contains('P009')));
    });

    test('P010 an edge that leaves an input port', () {
      final a = node('a', 'process', 0, 0).copyWith(ports: [const FlowPort(id: 'in', direction: PortDirection.input, anchor: PortAnchor.side(Side.top))]);
      final d = docOf([a, node('b', 'process', 0, 0)], [edge('e', 'a', 'b', fromPort: 'in')]);
      expect(rules(v(d)), contains('P010'));
    });

    test('S003 and P010 stay quiet for valid ports used in the right direction', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('e', 'a', 'b', fromPort: 'bottom', toPort: 'top')]);
      expect(rules(v(d)), isNot(contains('S003')));
      expect(rules(v(d)), isNot(contains('P010')));
      // A backward edge reads its ports the other way round and is also fine.
      final back = docOf([node('a', 'end', 0, 0), node('b', 'start', 0, 0)], [edge('e', 'a', 'b', fromPort: 'top', toPort: 'bottom', dir: EdgeDirection.backward)]);
      expect(rules(v(back)), isNot(contains('P010')));
    });

    test('P011 identical parallel edges are a hint; different labels or ports are not duplicates', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('1', 'a', 'b'), edge('2', 'a', 'b')]);
      expect(rules(v(d)), contains('P011'));
      final ok = docOf([node('a', 'process', 0, 0), node('b', 'process', 0, 0)], [edge('1', 'a', 'b', fromPort: 'right'), edge('2', 'a', 'b', fromPort: 'bottom')]);
      expect(rules(v(ok)), isNot(contains('P011')));
    });

    test('profiles change levels; the basic profile is quiet about process rules', () {
      final d = docOf([node('p', 'process', 0, 0), node('q', 'process', 0, 0)], [edge('e', 'p', 'q')]);
      expect(rules(v(d, profile: DiagramProfile.basic)), isNot(contains('P001')));
      expect(rules(v(d, profile: DiagramProfile.process)), contains('P001'));
      final custom = const DiagramProfile('mine', {'P001': Severity.info});
      expect(v(d, profile: custom).firstWhere((x) => x.ruleId == 'P001').severity, Severity.info);
    });

    test('the profile named in the document settings is used by default', () {
      final d = docOf([node('p', 'process', 0, 0)], []).copyWith(settings: const FlowchartSettings(profile: 'process'));
      expect(rules(validateFlowchart(d)), contains('P001'));
      expect(rules(validateFlowchart(docOf([node('p', 'process', 0, 0)], []))), isNot(contains('P001')));
    });

    test('output is deterministic and sorted: errors, warnings, then info', () {
      final d = randomDoc(7, nodes: 40, edges: 60);
      final a = v(d).map((x) => x.id).toList();
      final b = v(d).map((x) => x.id).toList();
      expect(a, b);
      final sev = v(d).map((x) => x.severity.index).toList();
      expect([...sev]..sort(), sev);
    });

    test('I003 overlapping steps are a hint; annotations on top of steps are not', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 100, 30), node('c', 'process', 400, 0), node('n', 'annotation', 10, 10)], []);
      final i3 = v(d).where((x) => x.ruleId == 'I003').toList();
      expect(i3.length, 1);
      expect(i3.single.nodeIds, ['a', 'b']);
      expect(i3.single.severity, Severity.info);
    });

    test('I002 a connector far longer than the distance between its ends', () {
      final d = docOf([node('a', 'process', 0, 0), node('b', 'process', 300, 0)], [edge('e', 'a', 'b'), edge('f', 'b', 'a')]);
      const detour = RoutedPath(PathKind.polyline, [Point(140, 35), Point(140, 900), Point(300, 900), Point(300, 35)]);
      const direct = RoutedPath(PathKind.polyline, [Point(300, 35), Point(140, 35)]);
      final out = validateFlowchart(d, profile: DiagramProfile.process, routes: {'e': detour, 'f': direct});
      expect(out.where((x) => x.ruleId == 'I002').map((x) => x.edgeIds.single), ['e']);
      expect(validateFlowchart(d).where((x) => x.ruleId == 'I002'), isEmpty, reason: 'needs routes');
    });

    test('I001 many crossings are reported once, naming the worst connectors', () {
      // A grid of 6 horizontal and 6 vertical connectors: 36 crossings.
      final nodes = <FlowNode>[];
      final edges = <FlowEdge>[];
      final routes = <String, RoutedPath>{};
      for (var i = 0; i < 6; i++) {
        nodes.addAll([node('l$i', 'process', -200, i * 100.0, w: 20, h: 20), node('r$i', 'process', 800, i * 100.0, w: 20, h: 20)]);
        nodes.addAll([node('t$i', 'process', i * 100.0, -200, w: 20, h: 20), node('b$i', 'process', i * 100.0, 800, w: 20, h: 20)]);
        edges.addAll([edge('h$i', 'l$i', 'r$i'), edge('v$i', 't$i', 'b$i')]);
        routes['h$i'] = RoutedPath(PathKind.polyline, [Point(-180, i * 100.0 + 10), Point(800, i * 100.0 + 10)]);
        routes['v$i'] = RoutedPath(PathKind.polyline, [Point(i * 100.0 + 10, -180), Point(i * 100.0 + 10, 800)]);
      }
      final d = docOf(nodes, edges);
      final i1 = validateFlowchart(d, routes: routes).where((x) => x.ruleId == 'I001').toList();
      expect(i1.length, 1);
      expect(i1.single.params['count'], '36');
      expect(i1.single.edgeIds.length, 10);
      // Parallel lines do not cross.
      final parallel = {for (final e in edges) e.id: RoutedPath(PathKind.polyline, [Point(0, edges.indexOf(e) * 10.0), Point(500, edges.indexOf(e) * 10.0)])};
      expect(validateFlowchart(d, routes: parallel).where((x) => x.ruleId == 'I001'), isEmpty);
    });

    test('every diagnostic has an id, a message and a stable message key', () {
      for (final x in v(randomDoc(3))) {
        expect(x.ruleId, matches(RegExp(r'^[SPI]\d{3}$')));
        expect(x.message, isNotEmpty);
        expect(x.messageKey, 'flowchart.diagnostic.${x.ruleId}');
      }
    });
  });
}
