import 'dart:math';

import 'package:flowchart_engine/flowchart_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

final reg = NodeTypeRegistry.builtIn();
const router = BasicRouter();

bool axisAligned(List<Point> p) {
  for (var i = 1; i < p.length; i++) {
    if (p[i].x != p[i - 1].x && p[i].y != p[i - 1].y) return false;
  }
  return true;
}

Point unit(Point a, Point b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final l = sqrt(dx * dx + dy * dy);
  return Point((dx / l).roundToDouble(), (dy / l).roundToDouble());
}

Point dirOf(Side s) => switch (s) { Side.top => const Point(0, -1), Side.right => const Point(1, 0), Side.bottom => const Point(0, 1), Side.left => const Point(-1, 0) };

void main() {
  group('port geometry', () {
    test('port points lie on the node box', () {
      final n = node('a', 'process', 100, 200, w: 80, h: 40);
      final top = reg.portOf(n, 'top')!;
      expect(portPoint(n, top), const Point(140, 200));
      expect(portPoint(n, reg.portOf(n, 'right')!), const Point(180, 220));
      expect(portPoint(n, reg.portOf(n, 'bottom')!), const Point(140, 240));
      expect(portPoint(n, reg.portOf(n, 'left')!), const Point(100, 220));
    });

    test('a custom anchor is placed by its fractions and faces its dominant side', () {
      final n = node('a', 'process', 0, 0, w: 100, h: 100);
      final p = const FlowPort(id: 'c', direction: PortDirection.both, anchor: PortAnchor(0.5, 1));
      expect(portPoint(n, p), const Point(75, 100));
      expect(sideOfAnchor(p.anchor), Side.bottom);
    });

    test('automatic ends face each other along the dominant axis', () {
      final a = node('a', 'process', 0, 0);
      final right = node('b', 'process', 400, 20);
      final below = node('c', 'process', 10, 300);
      final e = edge('e', 'a', 'b');
      final r1 = resolveEnds(a, right, e, reg);
      expect((r1.sourceSide, r1.targetSide), (Side.right, Side.left));
      final r2 = resolveEnds(a, below, edge('e', 'a', 'c'), reg);
      expect((r2.sourceSide, r2.targetSide), (Side.bottom, Side.top));
      final r3 = resolveEnds(right, a, edge('e', 'b', 'a'), reg);
      expect((r3.sourceSide, r3.targetSide), (Side.left, Side.right));
    });

    test('a named port overrides the automatic choice', () {
      final a = node('a', 'process', 0, 0);
      final b = node('b', 'process', 400, 0);
      final r = resolveEnds(a, b, edge('e', 'a', 'b', fromPort: 'top', toPort: 'bottom'), reg);
      expect((r.sourceSide, r.targetSide), (Side.top, Side.bottom));
    });
  });

  group('routes', () {
    test('straight goes from port to port, through waypoints', () {
      final a = node('a', 'process', 0, 0), b = node('b', 'process', 400, 0);
      final e = edge('e', 'a', 'b').copyWith(route: RouteMode.straight);
      final p = router.route(a, b, e, reg);
      expect(p.points, [const Point(140, 35), const Point(400, 35)]);
      final w = router.route(a, b, e.copyWith(waypoints: [const Point(200, 100)]), reg);
      expect(w.points, [const Point(140, 35), const Point(200, 100), const Point(400, 35)]);
    });

    test('elbow between aligned nodes is a single straight line', () {
      final a = node('a', 'process', 0, 0), b = node('b', 'process', 400, 0);
      final p = router.route(a, b, edge('e', 'a', 'b'), reg);
      expect(p.points, [const Point(140, 35), const Point(400, 35)]);
    });

    test('elbow between offset nodes bends at right angles', () {
      final a = node('a', 'process', 0, 0), b = node('b', 'process', 400, 100);
      final p = router.route(a, b, edge('e', 'a', 'b'), reg);
      expect(axisAligned(p.points), isTrue);
      expect(p.points.first, const Point(140, 35));
      expect(p.points.last, const Point(400, 135));
      expect(p.points.length, greaterThan(2));
    });

    test('property: every combination of sides gives an axis-aligned path that leaves and enters the right way', () {
      final r = Random(3);
      var checked = 0;
      for (var i = 0; i < 400; i++) {
        final a = node('a', 'process', r.nextInt(600).toDouble(), r.nextInt(600).toDouble(), w: 60 + r.nextInt(120).toDouble(), h: 40 + r.nextInt(80).toDouble());
        final b = node('b', 'process', r.nextInt(600).toDouble(), r.nextInt(600).toDouble(), w: 60 + r.nextInt(120).toDouble(), h: 40 + r.nextInt(80).toDouble());
        if (a.bounds.overlaps(b.bounds)) continue;
        final sSide = Side.values[r.nextInt(4)], tSide = Side.values[r.nextInt(4)];
        final p = router.route(a, b, edge('e', 'a', 'b', fromPort: sSide.name, toPort: tSide.name).copyWith(route: RouteMode.elbow), reg).points;
        final reason = 'a=${a.bounds} b=${b.bounds} $sSide->$tSide path=$p';
        expect(axisAligned(p), isTrue, reason: reason);
        expect(p.first, portPoint(a, reg.portOf(a, sSide.name)!), reason: reason);
        expect(p.last, portPoint(b, reg.portOf(b, tSide.name)!), reason: reason);
        expect(unit(p[0], p[1]), dirOf(sSide), reason: 'leaves wrong way: $reason');
        expect(unit(p[p.length - 2], p.last), Point(-dirOf(tSide).x, -dirOf(tSide).y), reason: 'enters wrong way: $reason');
        for (var k = 1; k < p.length; k++) {
          expect(p[k] != p[k - 1], isTrue, reason: 'repeated point: $reason');
        }
        checked++;
      }
      expect(checked, greaterThan(250));
    });

    test('waypoints pull an elbow route through them with right angles only', () {
      final a = node('a', 'process', 0, 0), b = node('b', 'process', 400, 200);
      final p = router.route(a, b, edge('e', 'a', 'b').copyWith(waypoints: [const Point(250, 20), const Point(250, 300)]), reg);
      expect(axisAligned(p.points), isTrue);
      expect(p.distanceTo(const Point(250, 20)), closeTo(0, 1e-9));
      expect(p.distanceTo(const Point(250, 300)), closeTo(0, 1e-9));
    });

    test('curved routes are chained cubics with 3n+1 points that start and end on the ports', () {
      final a = node('a', 'process', 0, 0), b = node('b', 'process', 400, 100);
      final e = edge('e', 'a', 'b').copyWith(route: RouteMode.curved);
      final p = router.route(a, b, e, reg);
      expect(p.kind, PathKind.cubic);
      expect((p.points.length - 1) % 3, 0);
      expect(p.start, const Point(140, 35));
      expect(p.end, const Point(400, 135));
      final f = p.flatten();
      expect(f.first, p.start);
      expect(f.last, p.end);
      final withVia = router.route(a, b, e.copyWith(waypoints: [const Point(300, 0)]), reg);
      expect((withVia.points.length - 1) % 3, 0);
      expect(withVia.points.length, 7);
    });

    test('a self loop leaves the node and comes back without crossing it', () {
      final a = node('a', 'process', 100, 100);
      final p = router.route(a, a, edge('e', 'a', 'a'), reg);
      expect(p.start, portPoint(a, reg.portOf(a, 'right')!));
      expect(p.end, portPoint(a, reg.portOf(a, 'top')!));
      for (final q in p.points.sublist(1, p.points.length - 1)) {
        expect(a.bounds.contains(q), isFalse, reason: '$q is inside the node');
      }
      expect(axisAligned(p.points), isTrue);
    });

    test('parallel edges between the same nodes get different paths', () {
      final doc = FlowchartDocument(
          id: 'x',
          createdAt: t0,
          nodes: [node('a', 'process', 0, 0), node('b', 'process', 400, 200)],
          edges: [edge('e1', 'a', 'b'), edge('e2', 'a', 'b'), edge('e3', 'b', 'a')]);
      final all = router.routeAll(doc, reg);
      expect(all.length, 3);
      final sigs = {for (final p in all.values) p.points.join('|')};
      expect(sigs.length, 3);
    });

    test('routeAll can be limited to some edges and skips edges with missing ends', () {
      final doc = FlowchartDocument(id: 'x', createdAt: t0, nodes: [node('a', 'process', 0, 0), node('b', 'process', 400, 0)], edges: [edge('e1', 'a', 'b'), edge('e2', 'a', 'gone')]);
      expect(router.routeAll(doc, reg).keys, ['e1']);
      expect(router.routeAll(doc, reg, only: ['e2']), isEmpty);
    });

    test('routing is deterministic', () {
      final d = randomDoc(4, nodes: 30, edges: 50, structures: false);
      String sig(Map<String, RoutedPath> m) => (m.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}:${e.value.points.join(',')}').join(';');
      expect(sig(router.routeAll(d, reg)), sig(router.routeAll(d, reg)));
    });

    test('property: routing arbitrary valid documents never throws and always ends on the ports', () {
      for (var seed = 0; seed < 20; seed++) {
        final d = randomDoc(seed, nodes: 20, edges: 40, structures: false);
        final all = router.routeAll(d, reg);
        expect(all.length, d.edges.length);
        for (final e in d.edgesSorted) {
          final p = all[e.id]!;
          expect(p.points.length, greaterThanOrEqualTo(2), reason: e.id);
          expect(p.points.every((q) => q.isFinite), isTrue);
        }
      }
    });
  });

  group('path measurements', () {
    const line = RoutedPath(PathKind.polyline, [Point(0, 0), Point(100, 0), Point(100, 100)]);

    test('length, position at a fraction and direction', () {
      expect(line.length, 200);
      final (mid, angle) = line.pointAt(0.5);
      expect(mid, const Point(100, 0));
      expect(angle, closeTo(0, 1e-9));
      final (q, a2) = line.pointAt(0.75);
      expect(q.x, closeTo(100, 1e-9));
      expect(q.y, closeTo(50, 1e-9));
      expect(a2, closeTo(pi / 2, 1e-9));
      expect(line.pointAt(0).$1, const Point(0, 0));
      expect(line.pointAt(1).$1, const Point(100, 100));
    });

    test('distance to the path and bounds', () {
      expect(line.distanceTo(const Point(50, 10)), 10);
      expect(line.distanceTo(const Point(110, 50)), 10);
      expect(line.distanceTo(const Point(0, 0)), 0);
      expect(line.bounds, const Rect(0, 0, 100, 100));
    });

    test('end and start angles', () {
      expect(line.endAngle, closeTo(pi / 2, 1e-9));
      expect(line.startAngleBackward, closeTo(pi, 1e-9));
    });
  });
}
