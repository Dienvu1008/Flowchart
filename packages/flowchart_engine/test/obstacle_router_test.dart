import 'dart:math';

import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

final reg = NodeTypeRegistry.builtIn();
const router = ObstacleRouter();

bool axisAligned(List<Point> p) {
  for (var i = 1; i < p.length; i++) {
    if (p[i].x != p[i - 1].x && p[i].y != p[i - 1].y) return false;
  }
  return true;
}

/// Ids of nodes (other than the edge's ends) whose inside a path enters.
List<String> crossed(FlowchartDocument d, FlowEdge e, List<Point> p) {
  final out = <String>[];
  for (final n in d.nodesSorted) {
    if (n.id == e.sourceId || n.id == e.targetId) continue;
    final r = n.bounds;
    for (var i = 1; i < p.length; i++) {
      final a = p[i - 1], b = p[i];
      final hits = a.x == b.x
          ? a.x > r.left && a.x < r.right && max(a.y, b.y) > r.top && min(a.y, b.y) < r.bottom
          : a.y > r.top && a.y < r.bottom && max(a.x, b.x) > r.left && min(a.x, b.x) < r.right;
      if (hits) {
        out.add(n.id);
        break;
      }
    }
  }
  return out;
}

Point unit(Point a, Point b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  return Point(dx == 0 ? 0 : dx.sign, dy == 0 ? 0 : dy.sign);
}

FlowchartDocument blockedDoc() => FlowchartDocument(id: 'x', createdAt: t0, nodes: [
      node('a', 'process', 0, 0),
      node('wall', 'process', 250, -60, w: 80, h: 200),
      node('b', 'process', 500, 0),
    ], edges: [
      edge('e', 'a', 'b')
    ]);

void main() {
  test('an unobstructed edge gets exactly the simple path', () {
    final d = FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('a', 'process', 0, 0), node('b', 'process', 400, 150)], edges: [edge('e', 'a', 'b')]);
    final simple = const BasicRouter().route(d.nodes['a']!, d.nodes['b']!, d.edges['e']!, reg);
    final p = router.route(d.nodes['a']!, d.nodes['b']!, d.edges['e']!, reg, ObstacleIndex(d));
    expect(p.points, simple.points);
  });

  test('a node in the way is walked around, with right angles, starting and ending on the ports', () {
    final d = blockedDoc();
    final e = d.edges['e']!;
    final simple = const BasicRouter().route(d.nodes['a']!, d.nodes['b']!, e, reg).points;
    expect(crossed(d, e, simple), ['wall'], reason: 'the test must start from a blocked path');
    final p = router.route(d.nodes['a']!, d.nodes['b']!, e, reg, ObstacleIndex(d)).points;
    expect(crossed(d, e, p), isEmpty, reason: '$p');
    expect(axisAligned(p), isTrue);
    expect(p.first, const Point(140, 35));
    expect(p.last, const Point(500, 35));
    expect(unit(p[0], p[1]), const Point(1, 0));
    expect(unit(p[p.length - 2], p.last), const Point(1, 0));
    // It keeps a gap from the wall.
    final wall = d.nodes['wall']!.bounds.inflate(13.9);
    for (final q in p) {
      expect(wall.contains(q) && q.x > wall.left && q.x < wall.right && q.y > wall.top && q.y < wall.bottom, isFalse);
    }
  });

  test('only auto and orthogonal edges without waypoints avoid; others keep the simple route', () {
    final d = blockedDoc();
    for (final e in [
      d.edges['e']!.copyWith(route: RouteMode.straight),
      d.edges['e']!.copyWith(route: RouteMode.elbow),
      d.edges['e']!.copyWith(route: RouteMode.curved),
      d.edges['e']!.copyWith(waypoints: [const Point(300, 300)]),
    ]) {
      final simple = const BasicRouter().route(d.nodes['a']!, d.nodes['b']!, e, reg);
      expect(router.route(d.nodes['a']!, d.nodes['b']!, e, reg, ObstacleIndex(d)).points, simple.points, reason: '${e.route} ${e.waypoints}');
    }
    expect(ObstacleRouter.avoids(d.edges['e']!.copyWith(route: RouteMode.orthogonal)), isTrue);
  });

  test('a walled-in target falls back to the simple path rather than dropping the edge', () {
    final d = FlowchartDocument(id: 'x', createdAt: t0, nodes: [
      node('a', 'process', 0, 0),
      node('b', 'process', 600, 0),
      // A closed box around b with no gap.
      node('top', 'process', 520, -80, w: 300, h: 60),
      node('bottom', 'process', 520, 90, w: 300, h: 60),
      node('left', 'process', 520, -80, w: 40, h: 230),
      node('right', 'process', 780, -80, w: 40, h: 230),
    ], edges: [
      edge('e', 'a', 'b')
    ]);
    final p = router.route(d.nodes['a']!, d.nodes['b']!, d.edges['e']!, reg, ObstacleIndex(d));
    expect(p.points.first, const Point(140, 35));
    expect(p.points.last, const Point(600, 35));
  });

  test('parallel edges around an obstacle stay apart', () {
    final d = FlowchartDocument(id: 'x', createdAt: t0, nodes: blockedDoc().nodesSorted, edges: [edge('e1', 'a', 'b'), edge('e2', 'a', 'b')]);
    final all = router.routeAll(d, reg);
    expect(all['e1']!.points.join(), isNot(all['e2']!.points.join()));
    for (final id in ['e1', 'e2']) {
      expect(crossed(d, d.edges[id]!, all[id]!.points), isEmpty);
    }
  });

  test('routing is deterministic and does not depend on insertion order', () {
    final d = randomDoc(11, nodes: 40, edges: 60, structures: false);
    final shuffled = FlowchartDocument(id: d.id, createdAt: t0, nodes: d.nodesSorted.reversed, edges: d.edgesSorted.reversed);
    String sig(Map<String, RoutedPath> m) => (m.keys.toList()..sort()).map((k) => '$k:${m[k]!.points.join(',')}').join(';');
    expect(sig(router.routeAll(d, reg)), sig(router.routeAll(shuffled, reg)));
  });

  test('property: on random diagrams nearly every blocked auto connector is rerouted clear of other nodes', () {
    var blockedBefore = 0, clearAfter = 0, total = 0;
    for (var seed = 0; seed < 30; seed++) {
      final r = Random(seed);
      // A loose grid of nodes with random edges, so many simple paths are blocked but gaps exist.
      final nodes = [for (var i = 0; i < 36; i++) node('n$i', 'process', (i % 6) * 260.0 + r.nextInt(40), (i ~/ 6) * 180.0 + r.nextInt(40))];
      final edges = [for (var k = 0; k < 30; k++) edge('e$k', 'n${r.nextInt(36)}', 'n${r.nextInt(36)}')];
      final d = FlowchartDocument(id: 'p$seed', createdAt: t0, nodes: nodes, edges: edges);
      final idx = ObstacleIndex(d);
      for (final e in d.edgesSorted) {
        if (e.isSelfLoop) continue;
        total++;
        final s = d.nodes[e.sourceId]!, t = d.nodes[e.targetId]!;
        final simple = const BasicRouter().route(s, t, e, reg).points;
        final p = router.route(s, t, e, reg, idx).points;
        expect(axisAligned(p), isTrue, reason: '${e.id} seed $seed');
        expect(p.every((q) => q.isFinite), isTrue);
        if (crossed(d, e, simple).isNotEmpty) {
          blockedBefore++;
          if (crossed(d, e, p).isEmpty) clearAfter++;
        } else {
          expect(p, simple, reason: 'clear paths are kept');
        }
      }
    }
    expect(blockedBefore, greaterThan(100), reason: 'the generator must produce blocked paths ($blockedBefore of $total)');
    expect(clearAfter / blockedBefore, greaterThan(0.95), reason: '$clearAfter of $blockedBefore rerouted clear');
  });

  test('the obstacle index returns what overlaps, sorted', () {
    final d = blockedDoc();
    final idx = ObstacleIndex(d);
    expect(idx.length, 3);
    expect(idx.query(const Rect(240, 0, 20, 20)).map((e) => e.$1), ['wall']);
    expect(idx.query(const Rect(-1000, -1000, 3000, 3000)).map((e) => e.$1), ['a', 'b', 'wall']);
    expect(idx.query(const Rect(2000, 2000, 10, 10)), isEmpty);
  });
}
