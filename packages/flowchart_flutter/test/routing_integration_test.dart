import 'dart:math';

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// a -> b with a wall between them.
fe.FlowchartDocument walled() => fe.FlowchartDocument(id: 'w', createdAt: t0, nodes: [
      node('a', 'process', 0, 0),
      node('wall', 'process', 250, -60, w: 80, h: 200),
      node('b', 'process', 500, 0),
      node('far', 'process', 3000, 3000),
    ], edges: [
      fe.FlowEdge(id: 'e', sourceId: 'a', targetId: 'b'),
    ]);

bool crossesWall(fe.RoutedPath p) {
  const r = fe.Rect(250, -60, 80, 200);
  for (var i = 1; i < p.points.length; i++) {
    final a = p.points[i - 1], b = p.points[i];
    if (a.y == b.y && a.y > r.top && a.y < r.bottom && max(a.x, b.x) > r.left && min(a.x, b.x) < r.right) return true;
    if (a.x == b.x && a.x > r.left && a.x < r.right && max(a.y, b.y) > r.top && min(a.y, b.y) < r.bottom) return true;
  }
  return false;
}

void main() {
  test('auto connectors are drawn around other nodes; the switch turns it off', () {
    final c = FlowchartController(document: walled());
    expect(crossesWall(c.routeOf('e')!), isFalse);
    c.avoidObstacles = false;
    c.load(walled(), fit: false);
    expect(crossesWall(c.routeOf('e')!), isTrue);
  });

  test('routes are cached; moving a node far away keeps them, moving the wall recomputes', () {
    final c = FlowchartController(document: walled());
    final first = c.routeOf('e');
    expect(c.preciseRoutesComputed, 1);
    expect(identical(c.routeOf('e'), first), isTrue);
    c.selectNodes(['far']);
    c.nudge(const Offset(10, 0));
    expect(identical(c.routeOf('e'), first), isTrue, reason: 'a far node does not affect the route');
    c.selectNodes(['wall']);
    c.nudge(const Offset(0, 300)); // the wall moves out of the way
    final after = c.routeOf('e')!;
    expect(c.preciseRoutesComputed, 2);
    expect(after.points.length, 2, reason: 'now a straight line');
  });

  test('during a drag the simple route stands in; the full route comes back when the drag ends', () {
    final c = FlowchartController(document: walled())..setSnapToGrid(false);
    c.routeOf('e');
    c.selectNodes(['a']);
    c.beginMove();
    c.moveTo(const Offset(0, 5));
    final during = c.routeOf('e')!;
    expect(crossesWall(during), isTrue, reason: 'simple route while dragging');
    final computedDuring = c.preciseRoutesComputed;
    c.moveTo(const Offset(0, 10));
    c.routeOf('e');
    expect(c.preciseRoutesComputed, computedDuring, reason: 'no searches while dragging');
    c.endMove();
    expect(crossesWall(c.routeOf('e')!), isFalse);
    expect(c.preciseRoutesComputed, computedDuring + 1);
  });

  test('quickRouteOf never searches, and returns the full route once it exists', () {
    final c = FlowchartController(document: walled());
    expect(crossesWall(c.quickRouteOf('e')!), isTrue);
    expect(c.preciseRoutesComputed, 0);
    final full = c.routeOf('e');
    expect(identical(c.quickRouteOf('e'), full), isTrue);
  });

  testWidgets('only connectors near the view get obstacle-aware routes', (t) async {
    // 600 edges spread over a large area; the view shows a small part.
    final r = Random(3);
    final nodes = [for (var i = 0; i < 400; i++) node('n$i', 'process', (i % 20) * 260.0, (i ~/ 20) * 180.0)];
    final edges = [for (var k = 0; k < 600; k++) fe.FlowEdge(id: 'e$k', sourceId: 'n${r.nextInt(400)}', targetId: 'n${r.nextInt(400)}')];
    final c = await pumpCanvas(t, doc: fe.FlowchartDocument(id: 'big', createdAt: t0, nodes: nodes, edges: edges), size: const Size(800, 600));
    await t.pump();
    expect(c.preciseRoutesComputed, greaterThan(0));
    expect(c.preciseRoutesComputed, lessThan(300), reason: '${c.preciseRoutesComputed} of 600 routed');
    // Zoomed out to the overview, nothing more is searched.
    final before = c.preciseRoutesComputed;
    c.fitToContent();
    await t.pump();
    expect(c.view.scale, lessThan(0.3));
    expect(c.preciseRoutesComputed, before);
  });

  testWidgets('a tap on a connector drawn around a node selects it', (t) async {
    final c = await pumpCanvas(t, doc: walled());
    await t.pump();
    final p = c.routeOf('e')!;
    // A point in the middle of the detour, away from the nodes.
    final (mid, _) = p.pointAt(0.5);
    expect(hitTest(c, Offset(mid.x, mid.y), metrics: const HitMetrics.touch()), isA<HitEdge>(), reason: 'route ${p.points} mid $mid');
    // The detour may run above y = 0: shift the view so it is on screen.
    c.view = const ViewTransform(offset: Offset(100, 200));
    await t.pump();
    await t.tapAt(c.view.toScreen(Offset(mid.x, mid.y)));
    await t.pump(const Duration(milliseconds: 400));
    expect(c.selectedEdgeIds, {'e'});
  });
}
