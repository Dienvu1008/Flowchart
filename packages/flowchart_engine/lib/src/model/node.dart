import '../util/json.dart';
import 'geometry.dart';
import 'port.dart';
import 'style.dart';

/// A pointer to something outside the diagram (a task, a document, ...).
/// The engine never resolves it; the host decides what [type] and [id] mean
/// and whether the user may see the target.
class ResourceRef {
  const ResourceRef(this.type, this.id, {this.unknown = const {}});

  factory ResourceRef.fromJson(JsonReader r) => ResourceRef(r.string('type'), r.string('id'), unknown: r.unknown(const {'type', 'id'}));

  final String type;
  final String id;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {...unknown, 'type': type, 'id': id};

  @override
  bool operator ==(Object other) => other is ResourceRef && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hash(type, id);

  @override
  String toString() => '$type:$id';
}

/// One step of the diagram. [type] is the semantic meaning (`decision`),
/// [shape] the way it is drawn (`diamond`); they are independent. A null
/// [shape] means the default of the type. A null [ports] means the default
/// ports of the type (see `NodeTypeRegistry`).
class FlowNode {
  FlowNode({
    required this.id,
    required this.type,
    required this.position,
    required this.size,
    this.shape,
    this.text = '',
    this.note = '',
    List<FlowPort>? ports,
    this.groupId,
    this.laneId,
    this.style = const BoxStyle(),
    List<String> tags = const [],
    List<ResourceRef> refs = const [],
    this.subflowId,
    Map<String, Object?> extensions = const {},
    Map<String, Object?> unknown = const {},
  })  : ports = ports == null ? null : List.unmodifiable(ports),
        tags = List.unmodifiable(tags),
        refs = List.unmodifiable(refs),
        extensions = Map.unmodifiable(extensions),
        unknown = Map.unmodifiable(unknown);

  factory FlowNode.fromJson(JsonReader r) {
    final ports = r.map.containsKey('ports') ? r.objects('ports').map(FlowPort.fromJson).toList() : null;
    final sub = r.optObject('sub');
    return FlowNode(
      id: r.string('id'),
      type: r.string('type'),
      shape: r.optString('shape'),
      text: r.optString('text') ?? '',
      note: r.optString('note') ?? '',
      position: Point(r.number('x'), r.number('y')),
      size: Size(r.number('w'), r.number('h')),
      ports: ports,
      groupId: r.optString('group'),
      laneId: r.optString('lane'),
      style: r.optObject('style') == null ? const BoxStyle() : BoxStyle.fromJson(r.optObject('style')!),
      tags: r.strings('tags'),
      refs: r.objects('refs').map(ResourceRef.fromJson).toList(),
      subflowId: sub?.optString('flowchartId'),
      extensions: r.rawObject('extensions'),
      unknown: r.unknown(_known),
    );
  }

  static const _known = {'id', 'type', 'shape', 'text', 'note', 'x', 'y', 'w', 'h', 'ports', 'group', 'lane', 'style', 'tags', 'refs', 'sub', 'extensions'};

  final String id;
  final String type;
  final String? shape;
  final String text;
  final String note;
  final Point position;
  final Size size;
  final List<FlowPort>? ports;
  final String? groupId;
  final String? laneId;
  final BoxStyle style;
  final List<String> tags;
  final List<ResourceRef> refs;

  /// Id of another flowchart this node stands for (subprocess).
  final String? subflowId;
  final Map<String, Object?> extensions;
  final Map<String, Object?> unknown;

  Rect get bounds => Rect.fromPositionSize(position, size);

  FlowNode copyWith({
    String? type,
    Object? shape = keep,
    String? text,
    String? note,
    Point? position,
    Size? size,
    Object? ports = keep,
    Object? groupId = keep,
    Object? laneId = keep,
    BoxStyle? style,
    List<String>? tags,
    List<ResourceRef>? refs,
    Object? subflowId = keep,
    Map<String, Object?>? extensions,
  }) =>
      FlowNode(
        id: id,
        type: type ?? this.type,
        shape: identical(shape, keep) ? this.shape : shape as String?,
        text: text ?? this.text,
        note: note ?? this.note,
        position: position ?? this.position,
        size: size ?? this.size,
        ports: identical(ports, keep) ? this.ports : ports as List<FlowPort>?,
        groupId: identical(groupId, keep) ? this.groupId : groupId as String?,
        laneId: identical(laneId, keep) ? this.laneId : laneId as String?,
        style: style ?? this.style,
        tags: tags ?? this.tags,
        refs: refs ?? this.refs,
        subflowId: identical(subflowId, keep) ? this.subflowId : subflowId as String?,
        extensions: extensions ?? this.extensions,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        'id': id,
        'type': type,
        if (shape != null) 'shape': shape,
        if (text.isNotEmpty) 'text': text,
        if (note.isNotEmpty) 'note': note,
        'x': canonicalNumber(position.x),
        'y': canonicalNumber(position.y),
        'w': canonicalNumber(size.width),
        'h': canonicalNumber(size.height),
        if (ports != null) 'ports': [for (final p in ports!) p.toJson()],
        if (groupId != null) 'group': groupId,
        if (laneId != null) 'lane': laneId,
        if (!style.isEmpty) 'style': style.toJson(),
        if (tags.isNotEmpty) 'tags': tags,
        if (refs.isNotEmpty) 'refs': [for (final r in refs) r.toJson()],
        if (subflowId != null) 'sub': {'flowchartId': subflowId},
        if (extensions.isNotEmpty) 'extensions': extensions,
      };

  @override
  bool operator ==(Object other) => other is FlowNode && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;

  @override
  String toString() => 'FlowNode($id, $type, "$text")';
}
