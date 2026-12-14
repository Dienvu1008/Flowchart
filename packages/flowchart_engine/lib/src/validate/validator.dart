import 'dart:math' as math;

import '../graph/graph.dart';
import '../model/geometry.dart';
import '../route/obstacle_router.dart';
import '../route/routing.dart';
import '../model/document.dart';
import '../model/edge.dart';
import '../model/group_lane.dart';
import '../model/node.dart';
import '../model/style.dart';
import '../ops/operations.dart';
import '../types/registry.dart';
import '../util/ids.dart';
import 'diagnostics.dart';

/// Checks [doc] and returns every finding, sorted: errors first, then
/// warnings, then hints; within a level by rule id and affected id.
///
/// [profile] defaults to the profile named in the document's settings.
/// [isSubflowEmpty] lets the host say whether a subprocess target is empty
/// (`null`: unknown); the engine cannot know other documents.
List<Diagnostic> validateFlowchart(
  FlowchartDocument doc, {
  NodeTypeRegistry? registry,
  DiagramProfile? profile,
  FlowchartLimits limits = const FlowchartLimits(),
  bool? Function(String flowchartId)? isSubflowEmpty,
  Map<String, RoutedPath>? routes,
}) {
  final reg = registry ?? NodeTypeRegistry.builtIn();
  final prof = profile ?? DiagramProfile.byId(doc.settings.profile);
  final out = <Diagnostic>[];
  _structural(doc, reg, limits, out);
  _process(doc, reg, prof, isSubflowEmpty, out);
  _layout(doc, reg, prof, routes, out);
  out.sort(_compare);
  return out;
}

// ----------------------------------------------------- informational

/// I001 crossings, I002 long connectors (both need [routes], the drawn
/// geometry), I003 overlapping nodes.
void _layout(FlowchartDocument doc, NodeTypeRegistry reg, DiagramProfile prof, Map<String, RoutedPath>? routes, List<Diagnostic> out) {
  void add(String rule, String message, {List<String> nodes = const [], List<String> edges = const [], Map<String, String> params = const {}}) {
    final level = prof.levelOf(rule, Severity.info);
    if (level == null) return;
    out.add(Diagnostic(ruleId: rule, severity: level, message: message, params: params, nodeIds: nodes, edgeIds: edges));
  }

  // I003: boxes of two nodes overlap (annotations may sit on anything).
  final idx = ObstacleIndex(doc);
  final realNodes = [for (final n in doc.nodesSorted) if (reg.roleOf(n) != NodeRole.annotation) n];
  for (final n in realNodes) {
    for (final (id, r) in idx.query(n.bounds)) {
      if (id.compareTo(n.id) <= 0) continue;
      final other = doc.nodes[id]!;
      if (reg.roleOf(other) == NodeRole.annotation) continue;
      if (n.bounds.overlaps(r)) {
        add('I003', 'Steps "${_name(n)}" and "${_name(other)}" overlap.', nodes: [n.id, id]);
      }
    }
  }
  if (routes == null) return;

  // I002: a connector much longer than the straight distance between its ends.
  for (final e in doc.edgesSorted) {
    final p = routes[e.id];
    if (p == null || p.points.length < 2) continue;
    final direct = p.start.distanceTo(p.end);
    final len = p.length;
    if (len > 400 && len > 3 * direct) {
      add('I002', 'Connector ${e.id} is ${len.round()} long for ends ${direct.round()} apart; moving its steps closer could make it shorter.',
          edges: [e.id], params: {'length': '${len.round()}', 'direct': '${direct.round()}'});
    }
  }

  // I001: crossings between connectors, counted with a bucket grid of
  // segments. Reported once, naming the edges with the most crossings.
  final segs = <(String, Point, Point)>[];
  for (final e in doc.edgesSorted) {
    final f = routes[e.id]?.flatten(stepsPerCurve: 6);
    if (f == null) continue;
    for (var i = 1; i < f.length; i++) {
      if (f[i] != f[i - 1]) segs.add((e.id, f[i - 1], f[i]));
    }
  }
  const bucket = 200.0;
  final grid = <int, List<int>>{};
  int key(int x, int y) => (x & 0x1FFFFF) << 21 | (y & 0x1FFFFF);
  for (var s = 0; s < segs.length; s++) {
    final (_, a, b) = segs[s];
    for (var bx = (math.min(a.x, b.x) / bucket).floor(); bx <= (math.max(a.x, b.x) / bucket).floor(); bx++) {
      for (var by = (math.min(a.y, b.y) / bucket).floor(); by <= (math.max(a.y, b.y) / bucket).floor(); by++) {
        (grid[key(bx, by)] ??= []).add(s);
      }
    }
  }
  final pairs = <int>{};
  final perEdge = <String, int>{};
  for (final cell in grid.values) {
    for (var i = 0; i < cell.length; i++) {
      for (var j = i + 1; j < cell.length; j++) {
        final si = cell[i], sj = cell[j];
        final (ei, a, b) = segs[si];
        final (ej, c, d) = segs[sj];
        if (ei == ej) continue;
        if (!_properlyCross(a, b, c, d)) continue;
        final pk = si < sj ? si * segs.length + sj : sj * segs.length + si;
        if (!pairs.add(pk)) continue;
        perEdge[ei] = (perEdge[ei] ?? 0) + 1;
        perEdge[ej] = (perEdge[ej] ?? 0) + 1;
      }
    }
  }
  final total = pairs.length;
  final threshold = math.max(5, doc.edges.length ~/ 2);
  if (total > threshold) {
    final worst = perEdge.entries.toList()..sort((a, b) => a.value != b.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    add('I001', 'Connectors cross $total times; an automatic layout may untangle them.',
        edges: ([for (final e in worst.take(10)) e.key]..sort()), params: {'count': '$total'});
  }
}

/// Whether segments a-b and c-d cross at a point inside both (touching ends
/// and overlapping collinear runs do not count).
bool _properlyCross(Point a, Point b, Point c, Point d) {
  double cross(Point o, Point p, Point q) => (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x);
  final d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

int _rank(Severity s) => s.index;

int _compare(Diagnostic a, Diagnostic b) {
  final s = _rank(a.severity).compareTo(_rank(b.severity));
  if (s != 0) return s;
  final r = a.ruleId.compareTo(b.ruleId);
  return r != 0 ? r : a.id.compareTo(b.id);
}

// ------------------------------------------------------------ structural --

void _structural(FlowchartDocument doc, NodeTypeRegistry reg, FlowchartLimits lim, List<Diagnostic> out) {
  Diagnostic err(String rule, String message, {List<String> nodes = const [], List<String> edges = const [], List<String> groups = const [], List<String> lanes = const [], SuggestedFix? fix, Map<String, String> params = const {}}) =>
      Diagnostic(ruleId: rule, severity: Severity.error, message: message, params: params, nodeIds: nodes, edgeIds: edges, groupIds: groups, laneIds: lanes, fix: fix);

  if (!isValidId(doc.id)) out.add(err('S006', 'Document id "${doc.id}" is not a valid id.'));

  // S007 limits.
  void limit(String what, int count, int max) {
    if (count > max) out.add(err('S007', 'Too many $what: $count (limit $max).', params: {'what': what, 'count': '$count', 'max': '$max'}));
  }

  limit('nodes', doc.nodes.length, lim.maxNodes);
  limit('edges', doc.edges.length, lim.maxEdges);
  limit('groups', doc.groups.length, lim.maxGroups);
  limit('lanes', doc.lanes.length, lim.maxLanes);

  void checkText(String what, String id, String text, {bool node = false, bool edge = false}) {
    if (text.length > lim.maxTextLength) {
      out.add(err('S007', '$what of $id is ${text.length} characters (limit ${lim.maxTextLength}).', nodes: node ? [id] : const [], edges: edge ? [id] : const []));
    }
  }

  void checkColors(Iterable<String> colors, String what, {List<String> nodes = const [], List<String> edges = const [], List<String> groups = const [], List<String> lanes = const []}) {
    for (final c in colors) {
      if (!isValidColor(c)) out.add(err('S006', 'Invalid color "$c" on $what.', nodes: nodes, edges: edges, groups: groups, lanes: lanes, params: {'value': c}));
    }
  }

  for (final n in doc.nodesSorted) {
    if (!isValidId(n.id)) out.add(err('S006', 'Node id "${n.id}" is not a valid id.', nodes: [n.id]));
    if (n.type.isEmpty) out.add(err('S006', 'Node ${n.id} has no type.', nodes: [n.id]));
    if (!n.position.isFinite) out.add(err('S004', 'Node ${n.id} has a position that is not finite.', nodes: [n.id]));
    if (!n.size.isPositive) out.add(err('S004', 'Node ${n.id} has size ${n.size.width} x ${n.size.height}; both must be positive.', nodes: [n.id]));
    checkText('Text', n.id, n.text, node: true);
    checkText('Note', n.id, n.note, node: true);
    if (n.groupId != null && !doc.groups.containsKey(n.groupId)) {
      out.add(err('S005', 'Node ${n.id} is in group ${n.groupId}, which does not exist.',
          nodes: [n.id], groups: [n.groupId!], fix: SuggestedFix('removeGroupRef', op: PutNode(n.copyWith(groupId: null)))));
    }
    if (n.laneId != null && !doc.lanes.containsKey(n.laneId)) {
      out.add(err('S005', 'Node ${n.id} is in lane ${n.laneId}, which does not exist.',
          nodes: [n.id], lanes: [n.laneId!], fix: SuggestedFix('removeLaneRef', op: PutNode(n.copyWith(laneId: null)))));
    }
    final ports = reg.portsOf(n);
    final seen = <String>{};
    for (final p in ports) {
      if (!seen.add(p.id)) out.add(err('S001', 'Node ${n.id} has two ports with id ${p.id}.', nodes: [n.id], params: {'port': p.id}));
      if (!isValidId(p.id)) out.add(err('S006', 'Port id "${p.id}" of node ${n.id} is not a valid id.', nodes: [n.id]));
      if (!p.anchor.isValid) out.add(err('S004', 'Port ${p.id} of node ${n.id} has an anchor outside the node.', nodes: [n.id]));
    }
    checkColors(n.style.colors, 'node ${n.id}', nodes: [n.id]);
    if (n.style.strokeWidth != null && !(n.style.strokeWidth! >= 0 && n.style.strokeWidth!.isFinite)) {
      out.add(err('S004', 'Node ${n.id} has an invalid stroke width.', nodes: [n.id]));
    }
  }

  for (final e in doc.edgesSorted) {
    if (!isValidId(e.id)) out.add(err('S006', 'Edge id "${e.id}" is not a valid id.', edges: [e.id]));
    final s = doc.nodes[e.sourceId];
    final t = doc.nodes[e.targetId];
    final fix = SuggestedFix('removeEdge', op: RemoveEdges([e.id]));
    if (s == null) out.add(err('S002', 'Edge ${e.id} starts at node ${e.sourceId}, which does not exist.', edges: [e.id], fix: fix, params: {'node': e.sourceId}));
    if (t == null) out.add(err('S002', 'Edge ${e.id} ends at node ${e.targetId}, which does not exist.', edges: [e.id], fix: fix, params: {'node': e.targetId}));
    if (s != null && e.sourcePortId != null && reg.portOf(s, e.sourcePortId!) == null) {
      out.add(err('S003', 'Edge ${e.id} uses port ${e.sourcePortId}, which node ${s.id} does not have.',
          nodes: [s.id], edges: [e.id], fix: SuggestedFix('clearPort', op: PutEdge(e.copyWith(sourcePortId: null))), params: {'port': e.sourcePortId!}));
    }
    if (t != null && e.targetPortId != null && reg.portOf(t, e.targetPortId!) == null) {
      out.add(err('S003', 'Edge ${e.id} uses port ${e.targetPortId}, which node ${t.id} does not have.',
          nodes: [t.id], edges: [e.id], fix: SuggestedFix('clearPort', op: PutEdge(e.copyWith(targetPortId: null))), params: {'port': e.targetPortId!}));
    }
    for (final w in e.waypoints) {
      if (!w.isFinite) {
        out.add(err('S004', 'Edge ${e.id} has a waypoint that is not finite.', edges: [e.id]));
        break;
      }
    }
    checkText('Label', e.id, e.label ?? '', edge: true);
    checkText('Condition', e.id, e.condition ?? '', edge: true);
    checkColors(e.style.colors, 'edge ${e.id}', edges: [e.id]);
    if (e.style.width != null && !(e.style.width! > 0 && e.style.width!.isFinite)) {
      out.add(err('S004', 'Edge ${e.id} has an invalid line width.', edges: [e.id]));
    }
  }

  for (final g in doc.groupsSorted) {
    if (!isValidId(g.id)) out.add(err('S006', 'Group id "${g.id}" is not a valid id.', groups: [g.id]));
    if (!g.bounds.isFinite || g.bounds.width <= 0 || g.bounds.height <= 0) {
      out.add(err('S004', 'Group ${g.id} has invalid bounds.', groups: [g.id]));
    }
    checkColors(g.style.colors, 'group ${g.id}', groups: [g.id]);
    if (g.parentId != null) {
      if (!doc.groups.containsKey(g.parentId)) {
        out.add(err('S005', 'Group ${g.id} has parent ${g.parentId}, which does not exist.',
            groups: [g.id], fix: SuggestedFix('removeGroupRef', op: PutGroup(g.copyWith(parentId: null)))));
      } else {
        var cur = g.parentId;
        final seen = <String>{g.id};
        while (cur != null && doc.groups.containsKey(cur)) {
          if (!seen.add(cur)) {
            out.add(err('S005', 'Group ${g.id} is inside itself through its parents.', groups: [g.id]));
            break;
          }
          cur = doc.groups[cur]!.parentId;
        }
      }
    }
  }

  final orientations = <LaneOrientation>{};
  for (final l in doc.lanesSorted) {
    orientations.add(l.orientation);
    if (!isValidId(l.id)) out.add(err('S006', 'Lane id "${l.id}" is not a valid id.', lanes: [l.id]));
    if (!(l.size.isFinite && l.size > 0)) out.add(err('S004', 'Lane ${l.id} has an invalid size.', lanes: [l.id]));
    checkColors(l.style.colors, 'lane ${l.id}', lanes: [l.id]);
  }
  if (orientations.length > 1) {
    out.add(err('S006', 'Lanes mix horizontal and vertical orientation.', lanes: [for (final l in doc.lanesSorted) l.id]));
  }
}

// --------------------------------------------------------------- process --

void _process(FlowchartDocument doc, NodeTypeRegistry reg, DiagramProfile prof, bool? Function(String)? isSubflowEmpty, List<Diagnostic> out) {
  if (doc.nodes.isEmpty) return;
  final graph = FlowGraph(doc);

  void add(String rule, Severity fallback, String message, {List<String> nodes = const [], List<String> edges = const [], Map<String, String> params = const {}, SuggestedFix? fix}) {
    final level = prof.levelOf(rule, fallback);
    if (level == null) return;
    out.add(Diagnostic(ruleId: rule, severity: level, message: message, params: params, nodeIds: nodes, edgeIds: edges, fix: fix));
  }

  NodeRole role(FlowNode n) => reg.roleOf(n);
  final real = [for (final n in doc.nodesSorted) if (role(n) != NodeRole.annotation) n];
  if (real.isEmpty) return;
  final starts = [for (final n in real) if (role(n) == NodeRole.start) n.id];
  final ends = [for (final n in real) if (role(n) == NodeRole.end) n.id];

  if (starts.isEmpty) add('P001', Severity.warning, 'The process has no Start node.');
  if (ends.isEmpty) add('P002', Severity.warning, 'The process has no End node.');

  for (final n in real) {
    final r = role(n);
    final outs = graph.outArcs(n.id);
    if (r == NodeRole.decision) {
      if (outs.length < 2) {
        add('P003', Severity.warning, 'Decision "${_name(n)}" has ${outs.length} outgoing path${outs.length == 1 ? '' : 's'}; a decision needs at least two.',
            nodes: [n.id], edges: [for (final a in outs) a.edge.id], params: {'count': '${outs.length}'});
      } else {
        final bare = [for (final a in outs) if (!a.edge.isExplained) a.edge.id];
        if (bare.isNotEmpty) {
          add('P004', Severity.warning, 'Decision "${_name(n)}" has ${bare.length} outgoing path${bare.length == 1 ? '' : 's'} without a label or condition.',
              nodes: [n.id], edges: (bare.toSet().toList()..sort()), params: {'count': '${bare.length}'});
        }
      }
    }
    if ((r == NodeRole.process || r == NodeRole.subprocess || r == NodeRole.start || r == NodeRole.connector) && outs.isEmpty) {
      add('P006', Severity.warning, '"${_name(n)}" has no outgoing connection and is not an End.', nodes: [n.id]);
    }
    if (r == NodeRole.subprocess) {
      final target = n.subflowId;
      if (target == null) {
        add('P008', Severity.warning, 'Subprocess "${_name(n)}" does not point to a flowchart.', nodes: [n.id], params: {'reason': 'noTarget'});
      } else if (isSubflowEmpty != null && isSubflowEmpty(target) == true) {
        add('P008', Severity.warning, 'Subprocess "${_name(n)}" points to an empty flowchart.', nodes: [n.id], params: {'reason': 'emptyTarget'});
      }
    }
  }

  if (starts.isNotEmpty) {
    final reached = graph.reachableFrom(starts);
    final lost = [for (final n in real) if (!reached.contains(n.id)) n.id];
    if (lost.isNotEmpty) {
      add('P005', Severity.warning, '${lost.length} node${lost.length == 1 ? ' is' : 's are'} not reachable from any Start.', nodes: lost, params: {'count': '${lost.length}'});
    }
  }

  final realIds = {for (final n in real) n.id};
  final comps = graph.weakComponents(include: realIds.contains);
  if (comps.length > 1) {
    final ordered = [...comps]..sort((a, b) => a.length != b.length ? b.length.compareTo(a.length) : a.first.compareTo(b.first));
    for (final c in ordered.skip(1)) {
      add('P007', Severity.warning, 'A separate part of ${c.length} node${c.length == 1 ? '' : 's'} is not connected to the rest.', nodes: c, params: {'size': '${c.length}'});
    }
  }

  for (final c in graph.cycles()) {
    final hasDecision = c.any((id) => role(doc.nodes[id]!) == NodeRole.decision);
    if (!hasDecision) {
      add('P009', Severity.info, 'A loop of ${c.length} node${c.length == 1 ? '' : 's'} has no decision, so it has no way out.', nodes: c, params: {'size': '${c.length}'});
    }
  }

  for (final e in doc.edgesSorted) {
    final s = doc.nodes[e.sourceId];
    final t = doc.nodes[e.targetId];
    if (s == null || t == null) continue;
    if (e.direction == EdgeDirection.forward || e.direction == EdgeDirection.backward) {
      final fromNode = e.direction == EdgeDirection.forward ? s : t;
      final fromPort = e.direction == EdgeDirection.forward ? e.sourcePortId : e.targetPortId;
      final toNode = e.direction == EdgeDirection.forward ? t : s;
      final toPort = e.direction == EdgeDirection.forward ? e.targetPortId : e.sourcePortId;
      final fp = fromPort == null ? null : reg.portOf(fromNode, fromPort);
      final tp = toPort == null ? null : reg.portOf(toNode, toPort);
      if ((fp != null && !fp.direction.canEmit) || (tp != null && !tp.direction.canReceive)) {
        add('P010', Severity.warning, 'Edge ${e.id} leaves an input port or enters an output port.', nodes: ({fromNode.id, toNode.id}.toList()..sort()), edges: [e.id]);
      }
    }
  }

  final byShape = <String, List<String>>{};
  for (final e in doc.edgesSorted) {
    byShape.putIfAbsent('${e.sourceId}|${e.sourcePortId}|${e.targetId}|${e.targetPortId}|${e.direction.name}', () => []).add(e.id);
  }
  for (final ids in byShape.values) {
    if (ids.length > 1) {
      add('P011', Severity.info, '${ids.length} edges join the same ports in the same way.', edges: ids, params: {'count': '${ids.length}'});
    }
  }
}

String _name(FlowNode n) => n.text.trim().isEmpty ? n.id : n.text.trim().replaceAll(RegExp(r'\s+'), ' ');
