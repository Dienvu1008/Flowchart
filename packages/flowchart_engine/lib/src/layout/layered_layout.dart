import 'dart:math' as math;

import '../graph/graph.dart';
import '../model/document.dart';
import '../model/geometry.dart';
import '../model/node.dart';
import '../ops/operations.dart';
import '../types/registry.dart';
import 'lanes.dart';

/// Settings of [layeredLayout].
class LayoutOptions {
  const LayoutOptions({
    this.direction,
    this.nodeGap = 40,
    this.rankGap = 70,
    this.sweeps = 8,
    this.respectLanes = true,
    this.clearWaypoints = true,
    this.groupPadding = 24,
    this.lanePadding = 30,
    this.laneHeader = 40,
    this.minLaneSize = 120,
    this.maxSpan = 40,
  });

  /// Null: the document's own direction setting.
  final LayoutDirection? direction;

  /// Space between neighbouring nodes of one rank.
  final double nodeGap;

  /// Space between ranks.
  final double rankGap;

  /// Crossing-reduction passes (alternating down and up).
  final int sweeps;

  /// Keep each node inside its lane's band and resize lanes to fit.
  final bool respectLanes;

  /// Remove manual waypoints of edges between moved nodes (they would point
  /// to the old places). The removed ones are listed in the result.
  final bool clearWaypoints;
  final double groupPadding;
  final double lanePadding;

  /// Room left at the start of each lane for its title.
  final double laneHeader;
  final double minLaneSize;

  /// Edges spanning more ranks than this are left out of the ordering (they
  /// are still drawn). Bounds the work on large tangled graphs.
  final int maxSpan;
}

/// What a layout proposes. Nothing is changed until [operation] is applied,
/// so a host can preview, apply as one undo step, or discard.
class LayoutResult {
  LayoutResult({
    required this.positions,
    required this.laneSizes,
    required this.groupBounds,
    required this.clearedWaypoints,
    required this.feedbackEdges,
    required this.crossings,
    required this.direction,
    this.notes = const [],
    this.timings = const {},
  });

  /// New top-left corners of the laid-out nodes, and of annotations whose
  /// place became covered (the others keep theirs).
  final Map<String, Point> positions;
  final Map<String, double> laneSizes;
  final Map<String, Rect> groupBounds;

  /// Edges whose manual waypoints the operation removes.
  final List<String> clearedWaypoints;

  /// Edges that run against the flow (loops); they are kept, drawn backward.
  final int feedbackEdges;

  /// Crossings between consecutive ranks after ordering (straight-line count).
  final int crossings;

  /// The direction actually used.
  final LayoutDirection direction;

  /// Plain-language remarks, for example a direction changed to fit lanes.
  final List<String> notes;

  /// Milliseconds spent in each phase, for profiling.
  final Map<String, int> timings;

  /// The proposal as one undoable operation on [doc].
  FlowOp operation(FlowchartDocument doc) {
    final ops = <FlowOp>[];
    for (final id in positions.keys.toList()..sort()) {
      final n = doc.nodes[id];
      if (n != null && n.position != positions[id]) ops.add(PutNode(n.copyWith(position: positions[id])));
    }
    for (final id in laneSizes.keys.toList()..sort()) {
      final l = doc.lanes[id];
      if (l != null && l.size != laneSizes[id]) ops.add(PutLane(l.copyWith(size: laneSizes[id])));
    }
    for (final id in groupBounds.keys.toList()..sort()) {
      final g = doc.groups[id];
      if (g != null && g.bounds != groupBounds[id]) ops.add(PutGroup(g.copyWith(bounds: groupBounds[id])));
    }
    for (final id in clearedWaypoints) {
      final e = doc.edges[id];
      if (e != null) ops.add(PutEdge(e.copyWith(waypoints: const [])));
    }
    // Direction is saved too, so the next layout uses the same one.
    if (doc.settings.direction != direction) ops.add(SetSettings(doc.settings.copyWith(direction: direction)));
    return Batch('Auto layout', ops);
  }
}

class _V {
  _V(this.id, this.along, this.across, this.lane, {this.dummy = false});
  final String id;
  final double along; // thickness along the flow
  final double across; // breadth across the flow
  final int lane; // band index; -1 = no lane
  final bool dummy;
  int layer = 0;
  int idx = 0; // position in its rank
  double pos = 0; // centre across the flow
  /// Groups containing this vertex, outermost first (for a bend point: the
  /// groups shared by both ends of its edge).
  List<String> chain = const [];
  final List<_V> up = [];
  final List<_V> down = [];
}

/// Arranges [doc] in ranks along a direction (Sugiyama-style).
///
/// Steps: edges that close a loop are found by a depth-first search from the
/// Start nodes and treated as reversed only for ranking (they stay as they
/// are in the document); nodes get ranks by longest path; edges spanning
/// several ranks get invisible bend points; ranks are ordered by barycenter
/// sweeps to reduce crossings; nodes are then placed across the flow near the
/// average of their neighbours without overlapping. With lanes, nodes stay in
/// their lane's band and lanes are resized to fit.
///
/// The result is deterministic: equal documents give equal layouts whatever
/// the order in which they were built. Annotations keep their place.
LayoutResult layeredLayout(FlowchartDocument doc, {NodeTypeRegistry? registry, LayoutOptions options = const LayoutOptions()}) {
  final reg = registry ?? NodeTypeRegistry.builtIn();
  final notes = <String>[];
  final clock = Stopwatch()..start();
  final timings = <String, int>{};
  void phase(String name) {
    timings[name] = clock.elapsedMilliseconds;
    clock.reset();
  }
  var direction = options.direction ?? doc.settings.direction;
  final bands = options.respectLanes ? laneBands(doc) : const <LaneBand>[];
  final hasLanes = bands.isNotEmpty;
  if (hasLanes) {
    final horizontalLanes = bands.first.horizontal;
    final across = direction == LayoutDirection.leftToRight || direction == LayoutDirection.rightToLeft;
    // Lanes must run along the flow: rows for left-right, columns for top-down.
    if (horizontalLanes != across) {
      final adjusted = horizontalLanes ? LayoutDirection.leftToRight : LayoutDirection.topToBottom;
      notes.add('Direction changed from ${direction.code} to ${adjusted.code} so that the flow runs along the lanes.');
      direction = adjusted;
    }
  }
  final horizontalFlow = direction == LayoutDirection.leftToRight || direction == LayoutDirection.rightToLeft;
  final laneIndex = {for (var i = 0; i < bands.length; i++) bands[i].lane.id: i};

  // ----------------------------------------------------------- vertices
  final verts = <String, _V>{};
  final placed = <FlowNode>[];
  // An annotation in a group is laid out with the group (in the rank of the
  // nearest node of that group) so that the group's box takes it in;
  // other annotations are placed at the end.
  final groupNotes = <String, FlowNode>{}; // annotation id -> nearest member
  for (final n in doc.nodesSorted) {
    if (reg.roleOf(n) != NodeRole.annotation || n.groupId == null) continue;
    // In its own group, else in the nearest enclosing group with nodes.
    for (final g in _groupChain(doc, n.groupId).reversed) {
      FlowNode? near;
      var best = double.infinity;
      for (final m in doc.nodesSorted) {
        if (reg.roleOf(m) == NodeRole.annotation || !_groupChain(doc, m.groupId).contains(g)) continue;
        final d = m.bounds.center.distanceTo(n.bounds.center);
        if (d < best) {
          best = d;
          near = m;
        }
      }
      if (near != null) {
        groupNotes[n.id] = near;
        break;
      }
    }
  }
  for (final n in doc.nodesSorted) {
    if (reg.roleOf(n) == NodeRole.annotation && !groupNotes.containsKey(n.id)) continue;
    final along = horizontalFlow ? n.size.width : n.size.height;
    final across = horizontalFlow ? n.size.height : n.size.width;
    verts[n.id] = _V(n.id, along, across, n.laneId == null ? -1 : (laneIndex[n.laneId] ?? -1))..chain = _groupChain(doc, n.groupId);
    placed.add(n);
  }
  if (verts.isEmpty) {
    return LayoutResult(positions: const {}, laneSizes: const {}, groupBounds: const {}, clearedWaypoints: const [], feedbackEdges: 0, crossings: 0, direction: direction, notes: notes);
  }

  // Flow arcs between laid-out nodes, one per ordered pair, self loops dropped.
  final graph = FlowGraph(doc);
  final out = <String, List<String>>{for (final id in verts.keys) id: []};
  for (final id in verts.keys.toList()..sort()) {
    // Links to annotations do not shape the flow.
    if (groupNotes.containsKey(id)) continue;
    for (final s in graph.successors(id)) {
      if (s != id && verts.containsKey(s) && !groupNotes.containsKey(s)) out[id]!.add(s);
    }
  }

  // ------------------------------------------------- cycle removal (DFS)
  final roots = [
    for (final n in placed) if (reg.roleOf(n) == NodeRole.start) n.id,
    for (final n in placed) if (reg.roleOf(n) != NodeRole.start && graph.predecessors(n.id).where(verts.containsKey).isEmpty) n.id,
    for (final n in placed) n.id,
  ];
  final state = <String, int>{};
  final reversed = <(String, String)>{};
  final discovery = <String>[];
  for (final r in roots) {
    if (state.containsKey(r)) continue;
    final stack = <(String, int)>[(r, 0)];
    state[r] = 1;
    discovery.add(r);
    while (stack.isNotEmpty) {
      final (u, i) = stack.removeLast();
      final succ = out[u]!;
      if (i < succ.length) {
        stack.add((u, i + 1));
        final v = succ[i];
        final sv = state[v] ?? 0;
        if (sv == 1) {
          reversed.add((u, v));
        } else if (sv == 0) {
          state[v] = 1;
          discovery.add(v);
          stack.add((v, 0));
        }
      } else {
        state[u] = 2;
      }
    }
  }
  final dag = <String, List<String>>{for (final id in verts.keys) id: []};
  final dagIn = <String, List<String>>{for (final id in verts.keys) id: []};
  for (final u in out.keys.toList()..sort()) {
    for (final v in out[u]!) {
      final (a, b) = reversed.contains((u, v)) ? (v, u) : (u, v);
      if (!dag[a]!.contains(b)) {
        dag[a]!.add(b);
        dagIn[b]!.add(a);
      }
    }
  }

  phase('cycles');
  // ------------------------------------------------------------ ranking
  final indeg = {for (final id in verts.keys) id: dagIn[id]!.length};
  final queue = [for (final id in discovery) if (indeg[id] == 0) id];
  final topo = <String>[];
  for (var qi = 0; qi < queue.length; qi++) {
    final u = queue[qi];
    topo.add(u);
    for (final v in dag[u]!) {
      verts[v]!.layer = math.max(verts[v]!.layer, verts[u]!.layer + 1);
      indeg[v] = indeg[v]! - 1;
      if (indeg[v] == 0) queue.add(v);
    }
  }
  // Pull sources that are not Start nodes down next to what they feed.
  for (final u in topo.reversed) {
    final n = doc.nodes[u]!;
    if (dagIn[u]!.isEmpty && dag[u]!.isNotEmpty && reg.roleOf(n) != NodeRole.start) {
      verts[u]!.layer = dag[u]!.map((v) => verts[v]!.layer).reduce(math.min) - 1;
    }
  }

  for (final e in groupNotes.entries) {
    verts[e.key]!.layer = verts[e.value.id]!.layer;
  }

  phase('ranking');
  // ------------------------------------------------------------ dummies
  // An edge spanning several ranks gets one invisible point per rank, so the
  // ordering sees it. Edges longer than [LayoutOptions.maxSpan] ranks do not:
  // on large tangled graphs they would add hundreds of thousands of points;
  // they are still drawn, by the router.
  var dummyCount = 0;
  var skippedLong = 0;
  for (final u in topo) {
    for (final v in dag[u]!) {
      final vu = verts[u]!, vv = verts[v]!;
      final lu = vu.layer, lv = vv.layer;
      if (lv - lu - 1 > options.maxSpan) {
        skippedLong++;
        continue;
      }
      var prev = vu;
      final shared = <String>[
        for (var i = 0; i < math.min(vu.chain.length, vv.chain.length) && vu.chain[i] == vv.chain[i]; i++) vu.chain[i],
      ];
      for (var l = lu + 1; l < lv; l++) {
        final id = '\u0000d${dummyCount++}';
        final lane = l - lu <= (lv - lu) / 2 ? vu.lane : vv.lane;
        final d = _V(id, 0, 8, lane, dummy: true)
          ..layer = l
          ..chain = shared;
        verts[id] = d;
        prev.down.add(d);
        d.up.add(prev);
        prev = d;
      }
      prev.down.add(vv);
      vv.up.add(prev);
    }
  }
  if (skippedLong > 0) notes.add('$skippedLong long edge(s) spanning more than ${options.maxSpan} ranks were left out of the ordering.');
  final depth = verts.values.map((v) => v.layer).reduce(math.max) + 1;
  final layers = List.generate(depth, (_) => <_V>[]);
  // Initial order: discovery order of real nodes, then dummies in creation order.
  final seen = <String>{};
  for (final id in discovery) {
    if (seen.add(id)) layers[verts[id]!.layer].add(verts[id]!);
  }
  for (final v in verts.values) {
    if (seen.add(v.id)) layers[v.layer].add(v);
  }
  int laneKey(_V v) => v.lane < 0 ? 1 << 20 : v.lane;
  void reindex(List<_V> l) {
    for (var i = 0; i < l.length; i++) {
      l[i].idx = i;
    }
  }

  for (final l in layers) {
    reindex(l);
    l.sort((a, b) {
      final k = laneKey(a).compareTo(laneKey(b));
      return k != 0 ? k : a.idx.compareTo(b.idx);
    });
    reindex(l);
  }

  phase('dummies');
  // ------------------------------------------------ crossing reduction
  int crossings() {
    var total = 0;
    for (var l = 0; l + 1 < layers.length; l++) {
      final es = <int>[];
      final width = layers[l + 1].length + 1;
      for (final v in layers[l]) {
        for (final t in v.down) {
          es.add(v.idx * width + t.idx);
        }
      }
      es.sort();
      final m = width + 1;
      final bit = List<int>.filled(m + 1, 0);
      var count = 0;
      for (final e in es) {
        final j = e % width;
        var q = 0;
        for (var i = j + 1; i > 0; i -= i & -i) {
          q += bit[i];
        }
        total += count - q;
        for (var i = j + 1; i <= m; i += i & -i) {
          bit[i]++;
        }
        count++;
      }
    }
    return total;
  }

  List<List<_V>> snapshot() => [for (final l in layers) List.of(l)];
  var best = snapshot();
  var bestCross = crossings();
  for (var s = 0; s < options.sweeps && bestCross > 0; s++) {
    final downward = s.isEven;
    for (var step = 0; step < depth - 1; step++) {
      final l = downward ? step + 1 : depth - 2 - step;
      final layer = layers[l];
      final bary = <_V, double>{};
      for (final v in layer) {
        final ns = downward ? v.up : v.down;
        if (ns.isEmpty) {
          bary[v] = v.idx.toDouble();
        } else {
          var sum = 0;
          for (final x in ns) {
            sum += x.idx;
          }
          bary[v] = sum / ns.length;
        }
      }
      layer.sort((a, b) {
        final k = laneKey(a).compareTo(laneKey(b));
        if (k != 0) return k;
        final c = bary[a]!.compareTo(bary[b]!);
        return c != 0 ? c : a.idx.compareTo(b.idx);
      });
      reindex(layer);
    }
    final c = crossings();
    if (c < bestCross) {
      bestCross = c;
      best = snapshot();
    }
  }
  for (var l = 0; l < depth; l++) {
    layers[l] = best[l];
    reindex(layers[l]);
  }
  // Members of a group sit next to each other in every rank, so that the
  // group's box can be kept clear of other nodes. Each group is put at the
  // average place of its members; order inside is kept.
  final hasGroups = verts.values.any((v) => v.chain.isNotEmpty);
  final groupPlace = <String, double>{};
  if (hasGroups) {
    // A group's place: the average relative place (0..1) of its members.
    final sum = <String, double>{}, count = <String, int>{};
    for (final layer in layers) {
      for (final v in layer) {
        for (final g in v.chain) {
          sum[g] = (sum[g] ?? 0) + (v.idx + 1) / (layer.length + 1);
          count[g] = (count[g] ?? 0) + 1;
        }
      }
    }
    groupPlace.addAll({for (final g in sum.keys) g: sum[g]! / count[g]!});
    for (final layer in layers) {
      // Level i of a key: the place of the vertex's i-th group (or of the
      // vertex itself), with the group or vertex as tie-break, so that two
      // vertices tie at a level only when they share that group. A group's
      // place is the same in every rank, so that groups side by side keep
      // their order from rank to rank and their boxes can be kept apart.
      final rel = 1 / (layer.length + 1);
      List<(double, int, String)> key(_V v) => [
            for (final g in v.chain) (groupPlace[g]!, 0, g),
            ((v.idx + 1) * rel, 1, v.id),
          ];
      final keys = {for (final v in layer) v: key(v)};
      layer.sort((a, b) {
        final k = laneKey(a).compareTo(laneKey(b));
        if (k != 0) return k;
        final ka = keys[a]!, kb = keys[b]!;
        for (var i = 0; i < math.min(ka.length, kb.length); i++) {
          var c = ka[i].$1.compareTo(kb[i].$1);
          if (c == 0) c = ka[i].$2.compareTo(kb[i].$2);
          if (c == 0) c = ka[i].$3.compareTo(kb[i].$3);
          if (c != 0) return c;
        }
        return a.idx.compareTo(b.idx);
      });
      reindex(layer);
    }
    bestCross = crossings();
  }

  phase('ordering');
  // ------------------------------------------- coordinates across flow
  final gap = options.nodeGap;
  final laneSizes = <String, double>{};
  if (hasLanes) {
    // Each lane is as wide as its widest rank (plus padding); nodes of a rank
    // in a lane are centred in the band. Nodes without a lane go after the
    // last lane.
    final laneCount = bands.length + 1;
    final need = List<double>.filled(laneCount, 0);
    for (final l in layers) {
      final sums = List<double>.filled(laneCount, 0);
      final counts = List<int>.filled(laneCount, 0);
      for (final v in l) {
        final k = v.lane < 0 ? bands.length : v.lane;
        sums[k] += v.across;
        counts[k]++;
      }
      for (var k = 0; k < laneCount; k++) {
        if (counts[k] > 0) need[k] = math.max(need[k], sums[k] + gap * (counts[k] - 1));
      }
    }
    final starts = <double>[];
    var at = 0.0;
    for (var k = 0; k < bands.length; k++) {
      final size = math.max(options.minLaneSize, need[k] + 2 * options.lanePadding);
      laneSizes[bands[k].lane.id] = size;
      starts.add(at);
      at += size;
    }
    starts.add(at + options.lanePadding); // unassigned region
    for (final l in layers) {
      for (var k = 0; k < laneCount; k++) {
        final members = [for (final v in l) if ((v.lane < 0 ? bands.length : v.lane) == k) v];
        if (members.isEmpty) continue;
        final width = members.map((v) => v.across).reduce((a, b) => a + b) + gap * (members.length - 1);
        final bandSize = k < bands.length ? laneSizes[bands[k].lane.id]! : width;
        var x = starts[k] + (bandSize - width) / 2;
        for (final v in members) {
          v.pos = x + v.across / 2;
          x += v.across + gap;
        }
      }
    }
  } else {
    // Pack each rank, then several passes pull nodes toward the average of
    // their neighbours, keeping order and spacing.
    for (final l in layers) {
      var x = 0.0;
      for (final v in l) {
        v.pos = x + v.across / 2;
        x += v.across + gap;
      }
    }
    for (var pass = 0; pass < 8; pass++) {
      final downward = pass.isEven;
      for (var step = 0; step < depth - 1; step++) {
        final l = downward ? step + 1 : depth - 2 - step;
        final layer = layers[l];
        final desired = List<double>.filled(layer.length, 0);
        for (var i = 0; i < layer.length; i++) {
          final ns = downward ? layer[i].up : layer[i].down;
          if (ns.isEmpty) {
            desired[i] = layer[i].pos;
          } else {
            var sum = 0.0;
            for (final x in ns) {
              sum += x.pos;
            }
            desired[i] = sum / ns.length;
          }
        }
        _placeInOrder(layer, desired, gap);
      }
    }
    if (hasGroups) _clearGroups(layers, options.groupPadding, gap, groupPlace);
  }
  phase('placement');
  // ----------------------------------------------- coordinates along flow
  final thickness = [for (final l in layers) l.isEmpty ? 0.0 : l.map((v) => v.along).reduce(math.max)];
  final rankStart = <double>[];
  var along = hasLanes ? options.laneHeader + options.lanePadding : 0.0;
  for (var l = 0; l < depth; l++) {
    rankStart.add(along);
    along += thickness[l] + options.rankGap;
  }
  final totalAlong = along - options.rankGap;

  // --------------------------------------------------- to document space
  final positions = <String, Point>{};
  for (final n in placed) {
    final v = verts[n.id]!;
    // Centre the node in its rank's thickness.
    final a0 = rankStart[v.layer] + (thickness[v.layer] - v.along) / 2;
    final c0 = v.pos - v.across / 2;
    positions[n.id] = switch (direction) {
      LayoutDirection.topToBottom => Point(c0, a0),
      LayoutDirection.bottomToTop => Point(c0, totalAlong - a0 - v.along + (hasLanes ? options.laneHeader + options.lanePadding : 0)),
      LayoutDirection.leftToRight => Point(a0, c0),
      LayoutDirection.rightToLeft => Point(totalAlong - a0 - v.along + (hasLanes ? options.laneHeader + options.lanePadding : 0), c0),
    };
  }

  // Without lanes, keep the diagram where it was: same top-left corner.
  if (!hasLanes) {
    final before = Rect.union([for (final n in placed) n.bounds])!;
    final after = Rect.union([for (final n in placed) Rect.fromPositionSize(positions[n.id]!, n.size)])!;
    final dx = before.left - after.left, dy = before.top - after.top;
    for (final k in positions.keys.toList()) {
      positions[k] = Point(_round(positions[k]!.x + dx), _round(positions[k]!.y + dy));
    }
  } else {
    for (final k in positions.keys.toList()) {
      positions[k] = Point(_round(positions[k]!.x), _round(positions[k]!.y));
    }
  }

  // ----------------------------------------------------- annotations
  // An annotation keeps its place when that is free; otherwise it goes
  // beside the node it was nearest to, or past the side of the diagram.
  final notesToPlace = [for (final n in doc.nodesSorted) if (reg.roleOf(n) == NodeRole.annotation && !verts.containsKey(n.id)) n];
  if (notesToPlace.isNotEmpty) {
    final taken = <Rect>[for (final n in placed) Rect.fromPositionSize(positions[n.id]!, n.size)];
    final boxes = _groupBoxes(doc, (n) => positions[n.id] == null ? null : Rect.fromPositionSize(positions[n.id]!, n.size), options.groupPadding);
    final all = Rect.union(taken)!;
    for (final a in notesToPlace) {
      final mine = _groupChain(doc, a.groupId).toSet();
      final blocked = [...taken, for (final e in boxes.entries) if (!mine.contains(e.key)) e.value];
      // An annotation alone in its groups gets their box around it: keep
      // that much room.
      final room = math.max(gap / 2, options.groupPadding * mine.length + 1);
      bool free(Point p) {
        final r = Rect.fromPositionSize(p, a.size).inflate(room - 0.01);
        return !blocked.any(r.overlaps);
      }

      Point? chosen = free(a.position) ? a.position : null;
      if (chosen == null) {
        // Nearest laid-out node, by the old places.
        final c = a.bounds.center;
        final real = [for (final n in placed) if (!groupNotes.containsKey(n.id)) n];
        FlowNode near = real.first;
        var best = double.infinity;
        for (final n in real) {
          final d = n.bounds.center.distanceTo(c);
          if (d < best) {
            best = d;
            near = n;
          }
        }
        final r = Rect.fromPositionSize(positions[near.id]!, near.size);
        final sideways = horizontalFlow
            ? [Point(r.left, r.bottom + gap), Point(r.left, r.top - gap - a.size.height)]
            : [Point(r.right + gap, r.top), Point(r.left - gap - a.size.width, r.top)];
        for (final p in sideways) {
          if (free(p)) {
            chosen = p;
            break;
          }
        }
        // Past the side of everything, stepping along the flow until free.
        if (chosen == null) {
          var p = horizontalFlow ? Point(r.left, all.bottom + gap) : Point(all.right + gap, r.top);
          for (var i = 0; i < 10000 && !free(p); i++) {
            p = horizontalFlow ? Point(p.x + a.size.width + gap, p.y) : Point(p.x, p.y + a.size.height + gap);
          }
          chosen = p;
        }
      }
      final p = Point(_round(chosen.x), _round(chosen.y));
      if (p != a.position) positions[a.id] = p;
      taken.add(Rect.fromPositionSize(p, a.size));
    }
  }

  // ---------------------------------------------------------- groups
  final groupBounds = _groupBoxes(doc, (n) => Rect.fromPositionSize(positions[n.id] ?? n.position, n.size), options.groupPadding);

  final cleared = <String>[
    if (options.clearWaypoints)
      for (final e in doc.edgesSorted)
        if (e.waypoints.isNotEmpty && (positions.containsKey(e.sourceId) || positions.containsKey(e.targetId))) e.id,
  ];

  return LayoutResult(
    positions: positions,
    laneSizes: laneSizes,
    groupBounds: groupBounds,
    clearedWaypoints: cleared,
    feedbackEdges: reversed.length,
    crossings: bestCross,
    direction: direction,
    notes: notes,
    timings: timings..['finish'] = clock.elapsedMilliseconds,
  );
}

double _round(double v) => (v * 1000).round() / 1000;

/// Box of every group: its members' rects ([rectOf]; null leaves a node
/// out) and its child groups' boxes, grown by [padding]. Groups with nothing
/// inside get no box.
Map<String, Rect> _groupBoxes(FlowchartDocument doc, Rect? Function(FlowNode) rectOf, double padding) {
  final boxes = <String, Rect>{};
  int depthOf(String id) {
    var d = 0;
    var cur = doc.groups[id]?.parentId;
    while (cur != null && d < 10000) {
      d++;
      cur = doc.groups[cur]?.parentId;
    }
    return d;
  }

  final deepFirst = doc.groupsSorted.toList()..sort((a, b) => depthOf(b.id) != depthOf(a.id) ? depthOf(b.id).compareTo(depthOf(a.id)) : a.id.compareTo(b.id));
  for (final g in deepFirst) {
    final rects = <Rect>[
      for (final n in doc.nodesSorted)
        if (n.groupId == g.id)
          if (rectOf(n) case final r?) r,
      for (final c in doc.groupsSorted)
        if (c.parentId == g.id && boxes[c.id] != null) boxes[c.id]!,
    ];
    final u = Rect.union(rects);
    if (u != null) boxes[g.id] = u.inflate(padding);
  }
  return boxes;
}

/// Groups containing group [groupId] and itself, outermost first.
List<String> _groupChain(FlowchartDocument doc, String? groupId) {
  final chain = <String>[];
  var cur = groupId;
  while (cur != null && doc.groups.containsKey(cur) && !chain.contains(cur) && chain.length < 10000) {
    chain.add(cur);
    cur = doc.groups[cur]!.parentId;
  }
  return chain.reversed.toList();
}

/// Moves vertices that are not in a group out of the group's box, across
/// the flow, in every rank the box covers. Members are contiguous in each
/// rank and groups keep one order in all ranks (see the ordering), so this
/// only ever moves things toward the end: an outsider after a group is
/// pushed on, and an outsider before a group pushes the whole group on (its
/// shape is kept). Neighbours in a rank are then pushed to keep [gap].
/// Nothing moves back, so this settles; the round bound only limits the
/// work on pathological inputs.
void _clearGroups(List<List<_V>> layers, double padding, double gap, Map<String, double> groupPlace) {
  final ids = <String>{for (final l in layers) for (final v in l) ...v.chain}.toList()..sort();
  final members = <String, List<_V>>{for (final g in ids) g: []};
  for (final l in layers) {
    for (final v in l) {
      for (final g in v.chain) {
        members[g]!.add(v);
      }
    }
  }
  bool spread() {
    var moved = false;
    for (final layer in layers) {
      for (var i = 1; i < layer.length; i++) {
        final min = layer[i - 1].pos + layer[i - 1].across / 2 + gap + layer[i].across / 2;
        if (layer[i].pos < min - 1e-6) {
          layer[i].pos = min;
          moved = true;
        }
      }
    }
    return moved;
  }

  for (var round = 0; round < 20 * ids.length + 20; round++) {
    var moved = spread();
    for (final g in ids) {
      var lo = double.infinity, hi = -double.infinity;
      var first = layers.length, last = -1;
      var nesting = 0;
      for (final v in members[g]!) {
        first = math.min(first, v.layer);
        last = math.max(last, v.layer);
        if (v.dummy) continue;
        nesting = math.max(nesting, v.chain.length - 1 - v.chain.indexOf(g));
        lo = math.min(lo, v.pos - v.across / 2);
        hi = math.max(hi, v.pos + v.across / 2);
      }
      if (lo > hi) continue;
      // Inner groups make the box wider than its own padding.
      final reach = padding * (nesting + 1) + gap;
      final centre = (lo + hi) / 2;
      final gChain = members[g]!.first.chain;
      final gPath = gChain.sublist(0, gChain.indexOf(g) + 1);
      // Side of [v] in a rank without members. A vertex in another group
      // takes the side of its group in the order shared by all ranks (so
      // that two groups never chase each other); any other, its own side.
      bool beforeByOrder(_V v) {
        var i = 0;
        while (i < gPath.length && i < v.chain.length && v.chain[i] == gPath[i]) {
          i++;
        }
        if (i < v.chain.length && i < gPath.length) {
          final a = groupPlace[v.chain[i]]!, b = groupPlace[gPath[i]]!;
          return a != b ? a < b : v.chain[i].compareTo(gPath[i]) < 0;
        }
        return v.pos < centre;
      }

      var shift = 0.0;
      for (var l = first; l <= last; l++) {
        final layer = layers[l];
        final firstIn = layer.indexWhere((v) => v.chain.contains(g));
        final lastIn = layer.lastIndexWhere((v) => v.chain.contains(g));
        for (var i = 0; i < layer.length; i++) {
          final v = layer[i];
          if (v.chain.contains(g)) continue;
          final before = firstIn >= 0 ? i < firstIn : beforeByOrder(v);
          if (before) {
            shift = math.max(shift, v.pos + v.across / 2 + reach - lo);
          } else if (firstIn < 0 || i > lastIn) {
            final min = hi + reach + v.across / 2;
            if (v.pos < min - 1e-6) {
              v.pos = min;
              moved = true;
            }
          }
        }
      }
      if (shift > 1e-6) {
        for (final v in members[g]!) {
          v.pos += shift;
        }
        moved = true;
      }
    }
    if (!moved) return;
  }
}

/// Places [layer] (in its order) as close to [desired] centres as possible
/// without overlap: a forward pass pushes right, a backward pass pulls left,
/// and each node ends at the average of the two.
void _placeInOrder(List<_V> layer, List<double> desired, double gap) {
  final n = layer.length;
  if (n == 0) return;
  final fwd = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final minPos = i == 0 ? -double.infinity : fwd[i - 1] + layer[i - 1].across / 2 + gap + layer[i].across / 2;
    fwd[i] = math.max(desired[i], minPos);
  }
  final bwd = List<double>.filled(n, 0);
  for (var i = n - 1; i >= 0; i--) {
    final maxPos = i == n - 1 ? double.infinity : bwd[i + 1] - layer[i + 1].across / 2 - gap - layer[i].across / 2;
    bwd[i] = math.min(desired[i], maxPos);
  }
  // Both passes keep every neighbour at least `gap` apart, so their average
  // does too: no overlap repair is needed (the overlap tests cover this).
  for (var i = 0; i < n; i++) {
    layer[i].pos = (fwd[i] + bwd[i]) / 2;
  }
}
