import 'dart:collection';

import '../util/json.dart';
import 'edge.dart';
import 'group_lane.dart';
import 'node.dart';

/// The identity string and current version of the canonical format.
const String flowchartFormat = 'flowchart';
const int flowchartFormatVersion = 1;

/// Direction in which automatic layout flows.
enum LayoutDirection {
  topToBottom('tb'),
  bottomToTop('bt'),
  leftToRight('lr'),
  rightToLeft('rl');

  const LayoutDirection(this.code);
  final String code;
}

/// Per-document choices that are content, not presentation.
class FlowchartSettings {
  const FlowchartSettings({this.profile = 'basic', this.direction = LayoutDirection.topToBottom, this.grid = 20, this.unknown = const {}});

  factory FlowchartSettings.fromJson(JsonReader r) {
    final d = r.optString('direction');
    return FlowchartSettings(
      profile: r.optString('profile') ?? 'basic',
      direction: d == null
          ? LayoutDirection.topToBottom
          : LayoutDirection.values.firstWhere((e) => e.code == d, orElse: () => throw FormatProblem('${r.path}.direction', 'unknown value "$d"')),
      grid: r.optNumber('grid') ?? 20,
      unknown: r.unknown(const {'profile', 'direction', 'grid'}),
    );
  }

  /// Name of the diagnostics profile (see `DiagramProfile`).
  final String profile;
  final LayoutDirection direction;

  /// Grid spacing in document units; 0 turns the grid off.
  final double grid;
  final Map<String, Object?> unknown;

  FlowchartSettings copyWith({String? profile, LayoutDirection? direction, double? grid}) =>
      FlowchartSettings(profile: profile ?? this.profile, direction: direction ?? this.direction, grid: grid ?? this.grid, unknown: unknown);

  Map<String, Object?> toJson() => {
        ...unknown,
        if (profile != 'basic') 'profile': profile,
        if (direction != LayoutDirection.topToBottom) 'direction': direction.code,
        if (grid != 20) 'grid': canonicalNumber(grid),
      };

  @override
  bool operator ==(Object other) => other is FlowchartSettings && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;
}

DateTime _millis(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch, isUtc: true);

/// An immutable flowchart. Items are stored by id; iteration order of the
/// maps is insertion order and carries no meaning. Use [nodesSorted] and the
/// other sorted accessors wherever the result must be deterministic.
///
/// The aggregate's optimistic-lock version is not part of the document; the
/// host owns it.
class FlowchartDocument {
  FlowchartDocument({
    required this.id,
    this.title = '',
    this.description = '',
    required DateTime createdAt,
    DateTime? updatedAt,
    this.settings = const FlowchartSettings(),
    Iterable<FlowNode> nodes = const [],
    Iterable<FlowEdge> edges = const [],
    Iterable<FlowGroup> groups = const [],
    Iterable<FlowLane> lanes = const [],
    Map<String, Object?> extensions = const {},
    Map<String, Object?> unknown = const {},
  })  : createdAt = _millis(createdAt),
        updatedAt = _millis(updatedAt ?? createdAt),
        nodes = _index(nodes, (n) => n.id),
        edges = _index(edges, (e) => e.id),
        groups = _index(groups, (g) => g.id),
        lanes = _index(lanes, (l) => l.id),
        extensions = Map.unmodifiable(extensions),
        unknown = Map.unmodifiable(unknown);

  FlowchartDocument._raw({
    required this.id,
    required this.title,
    required this.description,
    required this.createdAt,
    required this.updatedAt,
    required this.settings,
    required this.nodes,
    required this.edges,
    required this.groups,
    required this.lanes,
    required this.extensions,
    required this.unknown,
  });

  static Map<String, T> _index<T>(Iterable<T> items, String Function(T) id) {
    final m = <String, T>{};
    for (final i in items) {
      m[id(i)] = i;
    }
    return UnmodifiableMapView(m);
  }

  final String id;
  final String title;
  final String description;
  final DateTime createdAt;
  final DateTime updatedAt;
  final FlowchartSettings settings;
  final Map<String, FlowNode> nodes;
  final Map<String, FlowEdge> edges;
  final Map<String, FlowGroup> groups;
  final Map<String, FlowLane> lanes;
  final Map<String, Object?> extensions;
  final Map<String, Object?> unknown;

  late final List<FlowNode> nodesSorted = (nodes.values.toList()..sort((a, b) => a.id.compareTo(b.id)));
  late final List<FlowEdge> edgesSorted = (edges.values.toList()..sort((a, b) => a.id.compareTo(b.id)));
  late final List<FlowGroup> groupsSorted = (groups.values.toList()..sort((a, b) => a.id.compareTo(b.id)));

  /// Lanes in band order: by `order`, then id.
  late final List<FlowLane> lanesSorted = (lanes.values.toList()..sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : a.id.compareTo(b.id)));

  /// A copy with some parts replaced. Map arguments are taken over without
  /// copying: pass maps you will not change afterwards.
  FlowchartDocument copyWith({
    String? title,
    String? description,
    DateTime? updatedAt,
    FlowchartSettings? settings,
    Map<String, FlowNode>? nodes,
    Map<String, FlowEdge>? edges,
    Map<String, FlowGroup>? groups,
    Map<String, FlowLane>? lanes,
    Map<String, Object?>? extensions,
  }) =>
      FlowchartDocument._raw(
        id: id,
        title: title ?? this.title,
        description: description ?? this.description,
        createdAt: createdAt,
        updatedAt: updatedAt == null ? this.updatedAt : _millis(updatedAt),
        settings: settings ?? this.settings,
        nodes: nodes == null ? this.nodes : UnmodifiableMapView(nodes),
        edges: edges == null ? this.edges : UnmodifiableMapView(edges),
        groups: groups == null ? this.groups : UnmodifiableMapView(groups),
        lanes: lanes == null ? this.lanes : UnmodifiableMapView(lanes),
        extensions: extensions ?? this.extensions,
        unknown: unknown,
      );

  /// Canonical content as JSON-ready values. [includeTimes] false leaves out
  /// `createdAt` and `updatedAt`, which is the form used to decide whether
  /// anything changed.
  Map<String, Object?> toJson({bool includeTimes = true}) => {
        ...unknown,
        'format': flowchartFormat,
        'formatVersion': flowchartFormatVersion,
        'id': id,
        if (title.isNotEmpty) 'title': title,
        if (description.isNotEmpty) 'description': description,
        if (includeTimes) 'createdAt': createdAt.toIso8601String(),
        if (includeTimes) 'updatedAt': updatedAt.toIso8601String(),
        if (settings.toJson().isNotEmpty) 'settings': settings.toJson(),
        if (nodes.isNotEmpty) 'nodes': [for (final n in nodesSorted) n.toJson()],
        if (edges.isNotEmpty) 'edges': [for (final e in edgesSorted) e.toJson()],
        if (groups.isNotEmpty) 'groups': [for (final g in groupsSorted) g.toJson()],
        if (lanes.isNotEmpty) 'lanes': [for (final l in lanesSorted) l.toJson()],
        if (extensions.isNotEmpty) 'extensions': extensions,
      };

  /// True when both documents hold the same content, ignoring timestamps.
  bool contentEquals(FlowchartDocument other) => jsonEquals(toJson(includeTimes: false), other.toJson(includeTimes: false));

  @override
  bool operator ==(Object other) => other is FlowchartDocument && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hash(id, title, nodes.length, edges.length);

  /// Edges that start or end at [nodeId], sorted by id.
  List<FlowEdge> edgesOf(String nodeId) =>
      (edges.values.where((e) => e.sourceId == nodeId || e.targetId == nodeId).toList()..sort((a, b) => a.id.compareTo(b.id)));
}
