import '../model/document.dart';
import '../model/edge.dart';
import '../model/group_lane.dart';
import '../model/node.dart';
import '../types/registry.dart';
import '../util/ids.dart';

/// What operations need to know besides the document.
class OpContext {
  const OpContext(this.registry);
  final NodeTypeRegistry registry;
}

/// An operation cannot be applied. The document is unchanged.
class OperationRejected implements Exception {
  OperationRejected(this.reason);
  final String reason;

  @override
  String toString() => 'OperationRejected: $reason';
}

/// The result of applying an operation: the new document and the operation
/// that undoes it exactly.
class OpOutcome {
  const OpOutcome(this.document, this.inverse);
  final FlowchartDocument document;
  final FlowOp inverse;
}

/// A change to a document. Operations are values: applying one never
/// mutates anything, and every application yields an exact inverse.
///
/// All edits, whether from the UI, a paste, an import or an AI proposal that
/// the user approved, reduce to this small set, so undo, redo and replay are
/// uniform. An operation that changes nothing returns the same document
/// instance.
sealed class FlowOp {
  const FlowOp();

  String get label;

  OpOutcome apply(FlowchartDocument doc, OpContext ctx);
}

OperationRejected _no(String reason) => OperationRejected(reason);

/// Adds or replaces a node (same id replaces).
class PutNode extends FlowOp {
  const PutNode(this.node);
  final FlowNode node;

  @override
  String get label => 'Put node';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final n = node;
    if (!isValidId(n.id)) throw _no('invalid node id "${n.id}"');
    if (n.type.isEmpty) throw _no('node ${n.id} has no type');
    if (n.groupId != null && !doc.groups.containsKey(n.groupId)) throw _no('node ${n.id} refers to unknown group ${n.groupId}');
    if (n.laneId != null && !doc.lanes.containsKey(n.laneId)) throw _no('node ${n.id} refers to unknown lane ${n.laneId}');
    final ports = ctx.registry.portsOf(n);
    final portIds = {for (final p in ports) p.id};
    if (portIds.length != ports.length) throw _no('node ${n.id} has duplicate port ids');
    for (final e in doc.edgesOf(n.id)) {
      if (e.sourceId == n.id && e.sourcePortId != null && !portIds.contains(e.sourcePortId)) {
        throw _no('edge ${e.id} uses port ${e.sourcePortId} that node ${n.id} would no longer have');
      }
      if (e.targetId == n.id && e.targetPortId != null && !portIds.contains(e.targetPortId)) {
        throw _no('edge ${e.id} uses port ${e.targetPortId} that node ${n.id} would no longer have');
      }
    }
    final prev = doc.nodes[n.id];
    if (prev == n) return OpOutcome(doc, this);
    final map = Map<String, FlowNode>.of(doc.nodes)..[n.id] = n;
    return OpOutcome(doc.copyWith(nodes: map), prev == null ? RemoveNodes([n.id]) : PutNode(prev));
  }
}

/// Adds or replaces an edge. Both endpoints, and any named ports, must exist.
class PutEdge extends FlowOp {
  const PutEdge(this.edge);
  final FlowEdge edge;

  @override
  String get label => 'Put edge';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final e = edge;
    if (!isValidId(e.id)) throw _no('invalid edge id "${e.id}"');
    final s = doc.nodes[e.sourceId];
    final t = doc.nodes[e.targetId];
    if (s == null) throw _no('edge ${e.id}: source node ${e.sourceId} does not exist');
    if (t == null) throw _no('edge ${e.id}: target node ${e.targetId} does not exist');
    if (e.sourcePortId != null && ctx.registry.portOf(s, e.sourcePortId!) == null) {
      throw _no('edge ${e.id}: node ${s.id} has no port ${e.sourcePortId}');
    }
    if (e.targetPortId != null && ctx.registry.portOf(t, e.targetPortId!) == null) {
      throw _no('edge ${e.id}: node ${t.id} has no port ${e.targetPortId}');
    }
    final prev = doc.edges[e.id];
    if (prev == e) return OpOutcome(doc, this);
    final map = Map<String, FlowEdge>.of(doc.edges)..[e.id] = e;
    return OpOutcome(doc.copyWith(edges: map), prev == null ? RemoveEdges([e.id]) : PutEdge(prev));
  }
}

/// Adds or replaces a group. Its parent must exist and must not be itself or
/// one of its own descendants.
class PutGroup extends FlowOp {
  const PutGroup(this.group);
  final FlowGroup group;

  @override
  String get label => 'Put group';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final g = group;
    if (!isValidId(g.id)) throw _no('invalid group id "${g.id}"');
    var cursor = g.parentId;
    final seen = <String>{};
    while (cursor != null) {
      if (cursor == g.id) throw _no('group ${g.id} would contain itself');
      if (!seen.add(cursor)) throw _no('group parents form a cycle');
      final p = doc.groups[cursor];
      if (p == null) throw _no('group ${g.id} refers to unknown parent $cursor');
      cursor = p.parentId;
    }
    final prev = doc.groups[g.id];
    if (prev == g) return OpOutcome(doc, this);
    final map = Map<String, FlowGroup>.of(doc.groups)..[g.id] = g;
    return OpOutcome(doc.copyWith(groups: map), prev == null ? RemoveGroup(g.id) : PutGroup(prev));
  }
}

/// Adds or replaces a swimlane.
class PutLane extends FlowOp {
  const PutLane(this.lane);
  final FlowLane lane;

  @override
  String get label => 'Put lane';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final l = lane;
    if (!isValidId(l.id)) throw _no('invalid lane id "${l.id}"');
    final prev = doc.lanes[l.id];
    if (prev == l) return OpOutcome(doc, this);
    final map = Map<String, FlowLane>.of(doc.lanes)..[l.id] = l;
    return OpOutcome(doc.copyWith(lanes: map), prev == null ? RemoveLane(l.id) : PutLane(prev));
  }
}

/// Removes nodes and, deterministically, every edge that touches them.
/// The inverse restores nodes first, then edges, each sorted by id.
class RemoveNodes extends FlowOp {
  const RemoveNodes(this.ids);
  final List<String> ids;

  @override
  String get label => 'Remove nodes';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final set = ids.toSet();
    for (final id in set) {
      if (!doc.nodes.containsKey(id)) throw _no('node $id does not exist');
    }
    if (set.isEmpty) return OpOutcome(doc, this);
    final removedNodes = [for (final id in set.toList()..sort()) doc.nodes[id]!];
    final removedEdges = doc.edgesSorted.where((e) => set.contains(e.sourceId) || set.contains(e.targetId)).toList();
    final nodes = Map<String, FlowNode>.of(doc.nodes);
    for (final id in set) {
      nodes.remove(id);
    }
    final edges = Map<String, FlowEdge>.of(doc.edges);
    for (final e in removedEdges) {
      edges.remove(e.id);
    }
    return OpOutcome(
      doc.copyWith(nodes: nodes, edges: edges),
      Batch('Restore nodes', [for (final n in removedNodes) PutNode(n), for (final e in removedEdges) PutEdge(e)]),
    );
  }
}

/// Removes edges.
class RemoveEdges extends FlowOp {
  const RemoveEdges(this.ids);
  final List<String> ids;

  @override
  String get label => 'Remove edges';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final set = ids.toSet();
    for (final id in set) {
      if (!doc.edges.containsKey(id)) throw _no('edge $id does not exist');
    }
    if (set.isEmpty) return OpOutcome(doc, this);
    final removed = [for (final id in set.toList()..sort()) doc.edges[id]!];
    final edges = Map<String, FlowEdge>.of(doc.edges);
    for (final id in set) {
      edges.remove(id);
    }
    return OpOutcome(doc.copyWith(edges: edges), Batch('Restore edges', [for (final e in removed) PutEdge(e)]));
  }
}

/// Removes a group but keeps what it held: member nodes and child groups move
/// up to the removed group's parent (or to no group).
class RemoveGroup extends FlowOp {
  const RemoveGroup(this.id);
  final String id;

  @override
  String get label => 'Remove group';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final g = doc.groups[id];
    if (g == null) throw _no('group $id does not exist');
    final members = doc.nodesSorted.where((n) => n.groupId == id).toList();
    final children = doc.groupsSorted.where((c) => c.parentId == id).toList();
    final groups = Map<String, FlowGroup>.of(doc.groups)..remove(id);
    for (final c in children) {
      groups[c.id] = c.copyWith(parentId: g.parentId);
    }
    final nodes = Map<String, FlowNode>.of(doc.nodes);
    for (final n in members) {
      nodes[n.id] = n.copyWith(groupId: g.parentId);
    }
    return OpOutcome(
      doc.copyWith(groups: groups, nodes: nodes),
      Batch('Restore group', [PutGroup(g), for (final c in children) PutGroup(c), for (final n in members) PutNode(n)]),
    );
  }
}

/// Removes a lane. Nodes that were in it stay, with no lane.
class RemoveLane extends FlowOp {
  const RemoveLane(this.id);
  final String id;

  @override
  String get label => 'Remove lane';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final l = doc.lanes[id];
    if (l == null) throw _no('lane $id does not exist');
    final members = doc.nodesSorted.where((n) => n.laneId == id).toList();
    final lanes = Map<String, FlowLane>.of(doc.lanes)..remove(id);
    final nodes = Map<String, FlowNode>.of(doc.nodes);
    for (final n in members) {
      nodes[n.id] = n.copyWith(laneId: null);
    }
    return OpOutcome(doc.copyWith(lanes: lanes, nodes: nodes), Batch('Restore lane', [PutLane(l), for (final n in members) PutNode(n)]));
  }
}

/// Changes the title and/or description.
class SetMeta extends FlowOp {
  const SetMeta({this.title, this.description});
  final String? title;
  final String? description;

  @override
  String get label => 'Edit properties';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    final t = title ?? doc.title;
    final d = description ?? doc.description;
    if (t == doc.title && d == doc.description) return OpOutcome(doc, this);
    return OpOutcome(doc.copyWith(title: t, description: d), SetMeta(title: doc.title, description: doc.description));
  }
}

/// Replaces the document settings.
class SetSettings extends FlowOp {
  const SetSettings(this.settings);
  final FlowchartSettings settings;

  @override
  String get label => 'Change settings';

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    if (settings == doc.settings) return OpOutcome(doc, this);
    return OpOutcome(doc.copyWith(settings: settings), SetSettings(doc.settings));
  }
}

/// Several operations applied in order as one step. If any is rejected the
/// whole batch is rejected and nothing changes.
class Batch extends FlowOp {
  const Batch(this.name, this.ops);
  final String name;
  final List<FlowOp> ops;

  @override
  String get label => name;

  @override
  OpOutcome apply(FlowchartDocument doc, OpContext ctx) {
    var current = doc;
    final inverses = <FlowOp>[];
    for (final op in ops) {
      final o = op.apply(current, ctx);
      if (!identical(o.document, current)) inverses.add(o.inverse);
      current = o.document;
    }
    if (identical(current, doc)) return OpOutcome(doc, this);
    return OpOutcome(current, Batch(name, inverses.reversed.toList()));
  }
}
