import '../model/document.dart';
import '../model/edge.dart';
import '../model/geometry.dart';
import '../model/group_lane.dart';
import '../model/node.dart';
import '../types/registry.dart';
import '../util/ids.dart';
import '../util/json.dart';
import 'operations.dart';

/// A part of a diagram copied out of it: nodes and the edges whose both ends
/// are among them. Pasting creates new ids, so the clipboard can be pasted
/// many times and into other documents.
class FlowClipboard {
  FlowClipboard(Iterable<FlowNode> nodes, Iterable<FlowEdge> edges)
      : nodes = List.unmodifiable(nodes),
        edges = List.unmodifiable(edges);

  factory FlowClipboard.fromJson(Object? json) {
    final r = JsonReader.root(json);
    return FlowClipboard(r.objects('nodes').map(FlowNode.fromJson), r.objects('edges').map(FlowEdge.fromJson));
  }

  final List<FlowNode> nodes;
  final List<FlowEdge> edges;

  bool get isEmpty => nodes.isEmpty;

  Map<String, Object?> toJson() => {
        'nodes': [for (final n in nodes) n.toJson()],
        'edges': [for (final e in edges) e.toJson()],
      };
}

/// Builds operations for the edits an editor offers. Each method validates
/// against [doc] and returns a ready-to-apply operation (usually a [Batch]
/// with a label for the undo menu). Failures throw [OperationRejected].
class FlowCommands {
  FlowCommands(this.registry, this.ids);

  final NodeTypeRegistry registry;
  final IdGenerator ids;

  String _fresh(String prefix, bool Function(String) taken) {
    for (var i = 0; i < 1000; i++) {
      final id = ids.next(prefix);
      if (!taken(id)) return id;
    }
    throw OperationRejected('could not generate a free id');
  }

  FlowNode _node(FlowchartDocument doc, String id) => doc.nodes[id] ?? (throw OperationRejected('node $id does not exist'));

  /// A new node of semantic [type] with its top-left corner at [at].
  ({FlowOp op, String id}) addNode(FlowchartDocument doc, String type, Point at, {String text = '', String? shape, String? laneId, String? groupId}) {
    final id = _fresh('n', doc.nodes.containsKey);
    final node = FlowNode(id: id, type: type, position: at, size: registry.defaultSizeOf(type), shape: shape, text: text, laneId: laneId, groupId: groupId);
    return (op: PutNode(node), id: id);
  }

  /// Replaces node [id] with the result of [change].
  FlowOp updateNode(FlowchartDocument doc, String id, FlowNode Function(FlowNode) change) => PutNode(change(_node(doc, id)));

  FlowOp setText(FlowchartDocument doc, String id, String text) => PutNode(_node(doc, id).copyWith(text: text));

  /// Moves nodes by [delta]. Edge waypoints are not touched here; a router
  /// decides which of them still make sense.
  FlowOp moveNodes(FlowchartDocument doc, Iterable<String> nodeIds, Point delta) {
    final list = nodeIds.toSet().toList()..sort();
    return Batch('Move', [for (final id in list) PutNode(_node(doc, id).copyWith(position: _node(doc, id).position + delta))]);
  }

  /// Moves a group with everything inside it: member nodes, nested groups
  /// and their members.
  FlowOp moveGroup(FlowchartDocument doc, String groupId, Point delta) {
    if (!doc.groups.containsKey(groupId)) throw OperationRejected('group $groupId does not exist');
    final all = _descendantGroups(doc, groupId)..add(groupId);
    final ops = <FlowOp>[
      for (final gid in all.toList()..sort()) PutGroup(doc.groups[gid]!.copyWith(bounds: doc.groups[gid]!.bounds.shift(delta))),
      for (final n in doc.nodesSorted)
        if (n.groupId != null && all.contains(n.groupId)) PutNode(n.copyWith(position: n.position + delta)),
    ];
    return Batch('Move group', ops);
  }

  Set<String> _descendantGroups(FlowchartDocument doc, String root) {
    final out = <String>{};
    final stack = [root];
    while (stack.isNotEmpty) {
      final cur = stack.removeLast();
      for (final g in doc.groups.values) {
        if (g.parentId == cur && out.add(g.id)) stack.add(g.id);
      }
    }
    return out;
  }

  /// Sets a node's box. Identity, ports and links are kept.
  FlowOp resizeNode(FlowchartDocument doc, String id, {Point? position, required Size size}) {
    if (!size.isPositive) throw OperationRejected('size must be positive and finite');
    final n = _node(doc, id);
    return Batch('Resize', [PutNode(n.copyWith(position: position ?? n.position, size: size))]);
  }

  /// Resizes a group's frame. Members keep their place.
  FlowOp resizeGroup(FlowchartDocument doc, String id, Rect bounds) {
    final g = doc.groups[id] ?? (throw OperationRejected('group $id does not exist'));
    if (!bounds.isFinite || bounds.width <= 0 || bounds.height <= 0) throw OperationRejected('bounds must be positive and finite');
    return PutGroup(g.copyWith(bounds: bounds));
  }

  /// A new edge from [sourceId] to [targetId]. Ports are optional.
  ({FlowOp op, String id}) connect(
    FlowchartDocument doc,
    String sourceId,
    String targetId, {
    String? sourcePort,
    String? targetPort,
    String? label,
    String? condition,
    RouteMode route = RouteMode.auto,
    EdgeDirection direction = EdgeDirection.forward,
  }) {
    final id = _fresh('e', doc.edges.containsKey);
    final e = FlowEdge(
        id: id,
        sourceId: sourceId,
        targetId: targetId,
        sourcePortId: sourcePort,
        targetPortId: targetPort,
        label: label,
        condition: condition,
        route: route,
        direction: direction);
    return (op: PutEdge(e), id: id);
  }

  FlowOp updateEdge(FlowchartDocument doc, String id, FlowEdge Function(FlowEdge) change) =>
      PutEdge(change(doc.edges[id] ?? (throw OperationRejected('edge $id does not exist'))));

  /// Deletes nodes and edges. Edges touching a deleted node go with it, in a
  /// defined order, and come back on undo.
  FlowOp deleteSelection(FlowchartDocument doc, {Iterable<String> nodeIds = const [], Iterable<String> edgeIds = const []}) {
    final nodes = nodeIds.toSet();
    final edges = edgeIds.toSet();
    for (final id in nodes) {
      _node(doc, id);
    }
    // Edges that go anyway with a node are not listed twice.
    final standalone = [
      for (final id in edges.toList()..sort())
        if (doc.edges.containsKey(id) && !nodes.contains(doc.edges[id]!.sourceId) && !nodes.contains(doc.edges[id]!.targetId)) id
        else if (!doc.edges.containsKey(id)) throw OperationRejected('edge $id does not exist')
    ];
    return Batch('Delete', [if (standalone.isNotEmpty) RemoveEdges(standalone), if (nodes.isNotEmpty) RemoveNodes(nodes.toList()..sort())]);
  }

  /// Copies [nodeIds] and the edges between them.
  FlowClipboard copy(FlowchartDocument doc, Iterable<String> nodeIds) {
    final set = nodeIds.toSet();
    final nodes = [for (final id in set.toList()..sort()) _node(doc, id)];
    final edges = doc.edgesSorted.where((e) => set.contains(e.sourceId) && set.contains(e.targetId));
    return FlowClipboard(nodes, edges);
  }

  /// Pastes [clip] shifted by [offset], with new ids. A group or lane that
  /// does not exist in [doc] is dropped from the pasted node (the node is
  /// kept). Returns the ids of the new nodes.
  ({FlowOp op, List<String> nodeIds}) paste(FlowchartDocument doc, FlowClipboard clip, {Point offset = const Point(40, 40)}) {
    final taken = {...doc.nodes.keys};
    final map = <String, String>{};
    for (final n in clip.nodes) {
      final id = _fresh('n', (c) => taken.contains(c));
      taken.add(id);
      map[n.id] = id;
    }
    final takenEdges = {...doc.edges.keys};
    final ops = <FlowOp>[];
    for (final n in clip.nodes) {
      final copy = FlowNode.fromJson(JsonReader.root(n.toJson()));
      ops.add(PutNode(FlowNode(
        id: map[n.id]!,
        type: copy.type,
        shape: copy.shape,
        text: copy.text,
        note: copy.note,
        position: copy.position + offset,
        size: copy.size,
        ports: copy.ports,
        groupId: doc.groups.containsKey(copy.groupId) ? copy.groupId : null,
        laneId: doc.lanes.containsKey(copy.laneId) ? copy.laneId : null,
        style: copy.style,
        tags: copy.tags,
        refs: copy.refs,
        subflowId: copy.subflowId,
        extensions: copy.extensions,
        unknown: copy.unknown,
      )));
    }
    for (final e in clip.edges) {
      final id = _fresh('e', takenEdges.contains);
      takenEdges.add(id);
      ops.add(PutEdge(e.copyWith(sourceId: map[e.sourceId], targetId: map[e.targetId], waypoints: [for (final w in e.waypoints) w + offset]).let(id)));
    }
    return (op: Batch('Paste', ops), nodeIds: [for (final n in clip.nodes) map[n.id]!]);
  }

  /// Duplicates nodes (and edges among them), offset from the originals.
  ({FlowOp op, List<String> nodeIds}) duplicate(FlowchartDocument doc, Iterable<String> nodeIds, {Point offset = const Point(40, 40)}) {
    final r = paste(doc, copy(doc, nodeIds), offset: offset);
    return (op: Batch('Duplicate', [r.op]), nodeIds: r.nodeIds);
  }

  /// Puts [nodeIds] into a new group whose frame is their bounds plus
  /// [padding]. If all of them already sit in one group, the new group nests
  /// in it.
  ({FlowOp op, String id}) groupNodes(FlowchartDocument doc, Iterable<String> nodeIds, {String title = '', double padding = 24}) {
    final list = nodeIds.toSet().toList()..sort();
    if (list.isEmpty) throw OperationRejected('nothing to group');
    final nodes = [for (final id in list) _node(doc, id)];
    final parents = {for (final n in nodes) n.groupId};
    final parent = parents.length == 1 ? parents.first : null;
    final id = _fresh('g', doc.groups.containsKey);
    final frame = Rect.union(nodes.map((n) => n.bounds))!.inflate(padding);
    return (
      op: Batch('Group', [PutGroup(FlowGroup(id: id, title: title, bounds: frame, parentId: parent)), for (final n in nodes) PutNode(n.copyWith(groupId: id))]),
      id: id
    );
  }

  /// Dissolves a group; its content stays (see [RemoveGroup]).
  FlowOp ungroup(FlowchartDocument doc, String groupId) => Batch('Ungroup', [RemoveGroup(groupId)]);

  /// Deletes a group together with its nodes and nested groups.
  FlowOp deleteGroupWithContents(FlowchartDocument doc, String groupId) {
    if (!doc.groups.containsKey(groupId)) throw OperationRejected('group $groupId does not exist');
    final all = _descendantGroups(doc, groupId)..add(groupId);
    final members = [for (final n in doc.nodesSorted) if (n.groupId != null && all.contains(n.groupId)) n.id];
    // Deepest groups first so each removal finds nothing left to re-parent.
    final depth = {for (final g in all) g: _depthOf(doc, g)};
    final order = all.toList()..sort((a, b) => depth[b]! != depth[a]! ? depth[b]!.compareTo(depth[a]!) : a.compareTo(b));
    return Batch('Delete group', [if (members.isNotEmpty) RemoveNodes(members), for (final g in order) RemoveGroup(g)]);
  }

  int _depthOf(FlowchartDocument doc, String id) {
    var d = 0;
    var cur = doc.groups[id]?.parentId;
    while (cur != null && d < 10000) {
      d++;
      cur = doc.groups[cur]?.parentId;
    }
    return d;
  }

  /// Adds a lane at the end.
  ({FlowOp op, String id}) addLane(FlowchartDocument doc, String title, {double size = 160, LaneOrientation? orientation}) {
    final id = _fresh('l', doc.lanes.containsKey);
    final order = doc.lanes.isEmpty ? 0 : doc.lanes.values.map((l) => l.order).reduce((a, b) => a > b ? a : b) + 1;
    final o = orientation ?? (doc.lanes.isEmpty ? LaneOrientation.horizontal : doc.lanes.values.first.orientation);
    return (op: PutLane(FlowLane(id: id, title: title, order: order, size: size, orientation: o)), id: id);
  }

  /// Moves a lane to position [index] (0-based) among the lanes.
  FlowOp moveLane(FlowchartDocument doc, String laneId, int index) {
    final lanes = [...doc.lanesSorted];
    final i = lanes.indexWhere((l) => l.id == laneId);
    if (i < 0) throw OperationRejected('lane $laneId does not exist');
    final lane = lanes.removeAt(i);
    lanes.insert(index.clamp(0, lanes.length), lane);
    return Batch('Move lane', [
      for (var k = 0; k < lanes.length; k++)
        if (lanes[k].order != k) PutLane(lanes[k].copyWith(order: k)),
    ]);
  }

  /// Puts nodes into a lane (null: out of every lane).
  FlowOp setLane(FlowchartDocument doc, Iterable<String> nodeIds, String? laneId) {
    if (laneId != null && !doc.lanes.containsKey(laneId)) throw OperationRejected('lane $laneId does not exist');
    final list = nodeIds.toSet().toList()..sort();
    return Batch('Move to lane', [for (final id in list) PutNode(_node(doc, id).copyWith(laneId: laneId))]);
  }
}

extension on FlowEdge {
  /// A copy with a new id (edges keep their id otherwise).
  FlowEdge let(String newId) => FlowEdge(
        id: newId,
        sourceId: sourceId,
        targetId: targetId,
        sourcePortId: sourcePortId,
        targetPortId: targetPortId,
        label: label,
        condition: condition,
        route: route,
        waypoints: waypoints,
        direction: direction,
        style: style,
        extensions: extensions,
        unknown: unknown,
      );
}
