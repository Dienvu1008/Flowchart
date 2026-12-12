import '../util/json.dart';
import 'geometry.dart';
import 'style.dart';

enum RouteMode { auto, straight, elbow, orthogonal, curved }

/// Which ends carry an arrowhead, and so which way the flow runs:
/// [forward] source to target, [backward] target to source, [both] either
/// way, [none] undirected (treated as either way for connectivity).
enum EdgeDirection { forward, backward, both, none }

/// A connection between two nodes. Several edges may join the same two nodes
/// (parallel), an edge may point back to an earlier node (backward, a loop),
/// and an edge may join a node to itself.
class FlowEdge {
  FlowEdge({
    required this.id,
    required this.sourceId,
    required this.targetId,
    this.sourcePortId,
    this.targetPortId,
    this.label,
    this.condition,
    this.route = RouteMode.auto,
    List<Point> waypoints = const [],
    this.direction = EdgeDirection.forward,
    this.style = const EdgeStyle(),
    Map<String, Object?> extensions = const {},
    Map<String, Object?> unknown = const {},
  })  : waypoints = List.unmodifiable(waypoints),
        extensions = Map.unmodifiable(extensions),
        unknown = Map.unmodifiable(unknown);

  factory FlowEdge.fromJson(JsonReader r) {
    T named<T extends Enum>(List<T> values, String key, T fallback) {
      final v = r.optString(key);
      if (v == null) return fallback;
      return values.firstWhere((e) => e.name == v, orElse: () => throw FormatProblem('${r.path}.$key', 'unknown value "$v"'));
    }

    return FlowEdge(
      id: r.string('id'),
      sourceId: r.string('from'),
      targetId: r.string('to'),
      sourcePortId: r.optString('fromPort'),
      targetPortId: r.optString('toPort'),
      label: r.optString('label'),
      condition: r.optString('condition'),
      route: named(RouteMode.values, 'route', RouteMode.auto),
      waypoints: [for (final w in r.objects('waypoints')) Point(w.number('x'), w.number('y'))],
      direction: named(EdgeDirection.values, 'dir', EdgeDirection.forward),
      style: r.optObject('style') == null ? const EdgeStyle() : EdgeStyle.fromJson(r.optObject('style')!),
      extensions: r.rawObject('extensions'),
      unknown: r.unknown(_known),
    );
  }

  static const _known = {'id', 'from', 'to', 'fromPort', 'toPort', 'label', 'condition', 'route', 'waypoints', 'dir', 'style', 'extensions'};

  final String id;
  final String sourceId;
  final String targetId;
  final String? sourcePortId;
  final String? targetPortId;
  final String? label;
  final String? condition;
  final RouteMode route;

  /// Hints in document coordinates. A router may ignore waypoints that no
  /// longer fit after nodes moved.
  final List<Point> waypoints;
  final EdgeDirection direction;
  final EdgeStyle style;
  final Map<String, Object?> extensions;
  final Map<String, Object?> unknown;

  bool get isSelfLoop => sourceId == targetId;

  /// True when the edge carries a label or a condition (a decision branch is
  /// "explained" by either).
  bool get isExplained => (label?.trim().isNotEmpty ?? false) || (condition?.trim().isNotEmpty ?? false);

  FlowEdge copyWith({
    String? sourceId,
    String? targetId,
    Object? sourcePortId = keep,
    Object? targetPortId = keep,
    Object? label = keep,
    Object? condition = keep,
    RouteMode? route,
    List<Point>? waypoints,
    EdgeDirection? direction,
    EdgeStyle? style,
    Map<String, Object?>? extensions,
  }) =>
      FlowEdge(
        id: id,
        sourceId: sourceId ?? this.sourceId,
        targetId: targetId ?? this.targetId,
        sourcePortId: identical(sourcePortId, keep) ? this.sourcePortId : sourcePortId as String?,
        targetPortId: identical(targetPortId, keep) ? this.targetPortId : targetPortId as String?,
        label: identical(label, keep) ? this.label : label as String?,
        condition: identical(condition, keep) ? this.condition : condition as String?,
        route: route ?? this.route,
        waypoints: waypoints ?? this.waypoints,
        direction: direction ?? this.direction,
        style: style ?? this.style,
        extensions: extensions ?? this.extensions,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        'id': id,
        'from': sourceId,
        'to': targetId,
        if (sourcePortId != null) 'fromPort': sourcePortId,
        if (targetPortId != null) 'toPort': targetPortId,
        if (label != null) 'label': label,
        if (condition != null) 'condition': condition,
        if (route != RouteMode.auto) 'route': route.name,
        if (waypoints.isNotEmpty) 'waypoints': [for (final w in waypoints) {'x': canonicalNumber(w.x), 'y': canonicalNumber(w.y)}],
        if (direction != EdgeDirection.forward) 'dir': direction.name,
        if (!style.isEmpty) 'style': style.toJson(),
        if (extensions.isNotEmpty) 'extensions': extensions,
      };

  @override
  bool operator ==(Object other) => other is FlowEdge && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;

  @override
  String toString() => 'FlowEdge($id: $sourceId -> $targetId)';
}
