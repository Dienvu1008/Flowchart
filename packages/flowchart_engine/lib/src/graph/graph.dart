import '../model/document.dart';
import '../model/edge.dart';

/// One direction of flow along an edge.
class FlowArc {
  const FlowArc(this.edge, this.from, this.to);
  final FlowEdge edge;
  final String from;
  final String to;
}

/// The directed graph of a document, for analysis. Flow follows the arrow
/// heads: a `forward` edge flows source to target, `backward` target to
/// source, and `both` and `none` edges flow either way. Edges whose ends do
/// not exist are ignored (validation reports them).
///
/// Every method returns results in a deterministic order (sorted by id) and
/// is iterative, so deep or large graphs cannot overflow the stack.
class FlowGraph {
  FlowGraph(this.document) {
    for (final id in document.nodes.keys) {
      _out[id] = [];
      _in[id] = [];
    }
    for (final e in document.edgesSorted) {
      if (!document.nodes.containsKey(e.sourceId) || !document.nodes.containsKey(e.targetId)) continue;
      void add(String from, String to) {
        final a = FlowArc(e, from, to);
        _out[from]!.add(a);
        _in[to]!.add(a);
      }

      switch (e.direction) {
        case EdgeDirection.forward:
          add(e.sourceId, e.targetId);
        case EdgeDirection.backward:
          add(e.targetId, e.sourceId);
        case EdgeDirection.both || EdgeDirection.none:
          add(e.sourceId, e.targetId);
          if (!e.isSelfLoop) add(e.targetId, e.sourceId);
      }
    }
    nodeIds = document.nodes.keys.toList()..sort();
  }

  final FlowchartDocument document;
  final Map<String, List<FlowArc>> _out = {};
  final Map<String, List<FlowArc>> _in = {};

  /// All node ids, sorted.
  late final List<String> nodeIds;

  /// Arcs leaving [id], ordered by edge id.
  List<FlowArc> outArcs(String id) => _out[id] ?? const [];

  /// Arcs entering [id], ordered by edge id.
  List<FlowArc> inArcs(String id) => _in[id] ?? const [];

  /// Nodes that flow can reach in one step, sorted, without duplicates.
  List<String> successors(String id) => ({for (final a in outArcs(id)) a.to}.toList()..sort());

  List<String> predecessors(String id) => ({for (final a in inArcs(id)) a.from}.toList()..sort());

  /// Nodes joined to [id] by any edge, either way.
  List<String> neighbors(String id) => ({...successors(id), ...predecessors(id)}.toList()..sort());

  /// Everything flow reaches from [starts] (the starts themselves included).
  Set<String> reachableFrom(Iterable<String> starts) => _walk(starts, (id) => _out[id] ?? const [], (a) => a.to, includeStarts: true);

  /// Nodes reachable in one or more steps from [id]. Contains [id] only if it
  /// lies on a cycle.
  Set<String> downstream(String id) => _walk([id], (n) => _out[n] ?? const [], (a) => a.to, includeStarts: false);

  /// Nodes that can reach [id] in one or more steps.
  Set<String> upstream(String id) => _walk([id], (n) => _in[n] ?? const [], (a) => a.from, includeStarts: false);

  Set<String> _walk(Iterable<String> starts, List<FlowArc> Function(String) arcs, String Function(FlowArc) next, {required bool includeStarts}) {
    final seen = <String>{};
    final stack = <String>[];
    for (final s in starts) {
      if (!document.nodes.containsKey(s)) continue;
      if (includeStarts && seen.add(s)) stack.add(s);
      if (!includeStarts) stack.add(s);
    }
    while (stack.isNotEmpty) {
      final cur = stack.removeLast();
      for (final a in arcs(cur)) {
        final n = next(a);
        if (seen.add(n)) stack.add(n);
      }
    }
    return seen;
  }

  /// Groups of nodes joined by edges when direction is ignored. Each group is
  /// sorted by id; groups are ordered by their first id.
  List<List<String>> weakComponents({bool Function(String nodeId)? include}) {
    final ids = include == null ? nodeIds : nodeIds.where(include).toList();
    final inSet = ids.toSet();
    final seen = <String>{};
    final out = <List<String>>[];
    for (final root in ids) {
      if (!seen.add(root)) continue;
      final comp = <String>[root];
      final stack = [root];
      while (stack.isNotEmpty) {
        final cur = stack.removeLast();
        for (final n in neighbors(cur)) {
          if (inSet.contains(n) && seen.add(n)) {
            comp.add(n);
            stack.add(n);
          }
        }
      }
      out.add(comp..sort());
    }
    return out;
  }

  /// Strongly connected components (Tarjan, iterative). Each is sorted by id;
  /// the list is ordered by first id.
  List<List<String>> stronglyConnectedComponents() {
    final index = <String, int>{};
    final low = <String, int>{};
    final onStack = <String>{};
    final stack = <String>[];
    final result = <List<String>>[];
    var counter = 0;
    final succs = {for (final id in nodeIds) id: successors(id)};
    for (final root in nodeIds) {
      if (index.containsKey(root)) continue;
      final frames = <(String, int)>[(root, 0)];
      index[root] = low[root] = counter++;
      stack.add(root);
      onStack.add(root);
      while (frames.isNotEmpty) {
        final (v, i) = frames.removeLast();
        final succ = succs[v]!;
        if (i < succ.length) {
          frames.add((v, i + 1));
          final w = succ[i];
          if (!index.containsKey(w)) {
            index[w] = low[w] = counter++;
            stack.add(w);
            onStack.add(w);
            frames.add((w, 0));
          } else if (onStack.contains(w)) {
            low[v] = low[v]! < index[w]! ? low[v]! : index[w]!;
          }
        } else {
          if (low[v] == index[v]) {
            final comp = <String>[];
            String w;
            do {
              w = stack.removeLast();
              onStack.remove(w);
              comp.add(w);
            } while (w != v);
            result.add(comp..sort());
          }
          if (frames.isNotEmpty) {
            final parent = frames.last.$1;
            low[parent] = low[parent]! < low[v]! ? low[parent]! : low[v]!;
          }
        }
      }
    }
    result.sort((a, b) => a.first.compareTo(b.first));
    return result;
  }

  /// Components that contain a cycle: more than one node, or one node with an
  /// edge to itself.
  List<List<String>> cycles() => [
        for (final c in stronglyConnectedComponents())
          if (c.length > 1 || outArcs(c.first).any((a) => a.to == c.first)) c
      ];

  bool get hasCycle => cycles().isNotEmpty;
}
