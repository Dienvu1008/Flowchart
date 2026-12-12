import '../util/json.dart';
import 'geometry.dart';
import 'style.dart';

/// A logical grouping of nodes. Members are the nodes whose `groupId` is this
/// group's id; groups nest through [parentId]. [bounds] is stored so an empty
/// group keeps its shape; editors recompute it when members move.
class FlowGroup {
  FlowGroup({
    required this.id,
    required this.title,
    required this.bounds,
    this.parentId,
    this.collapsed = false,
    this.style = const BoxStyle(),
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory FlowGroup.fromJson(JsonReader r) => FlowGroup(
        id: r.string('id'),
        title: r.optString('title') ?? '',
        bounds: Rect(r.number('x'), r.number('y'), r.number('w'), r.number('h')),
        parentId: r.optString('parent'),
        collapsed: r.optBool('collapsed'),
        style: r.optObject('style') == null ? const BoxStyle() : BoxStyle.fromJson(r.optObject('style')!),
        unknown: r.unknown(_known),
      );

  static const _known = {'id', 'title', 'x', 'y', 'w', 'h', 'parent', 'collapsed', 'style'};

  final String id;
  final String title;
  final Rect bounds;
  final String? parentId;
  final bool collapsed;
  final BoxStyle style;
  final Map<String, Object?> unknown;

  FlowGroup copyWith({String? title, Rect? bounds, Object? parentId = keep, bool? collapsed, BoxStyle? style}) => FlowGroup(
        id: id,
        title: title ?? this.title,
        bounds: bounds ?? this.bounds,
        parentId: identical(parentId, keep) ? this.parentId : parentId as String?,
        collapsed: collapsed ?? this.collapsed,
        style: style ?? this.style,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        'id': id,
        if (title.isNotEmpty) 'title': title,
        'x': canonicalNumber(bounds.left),
        'y': canonicalNumber(bounds.top),
        'w': canonicalNumber(bounds.width),
        'h': canonicalNumber(bounds.height),
        if (parentId != null) 'parent': parentId,
        if (collapsed) 'collapsed': true,
        if (!style.isEmpty) 'style': style.toJson(),
      };

  @override
  bool operator ==(Object other) => other is FlowGroup && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;
}

enum LaneOrientation { horizontal, vertical }

/// A swimlane: a band that says who owns the steps inside it. Lanes are laid
/// out one after another by [order]; each is [size] thick, so a lane's band
/// is derived and can never disagree with stored bounds. The extent along the
/// band is the document's choice (the renderer spans the content).
class FlowLane {
  FlowLane({
    required this.id,
    required this.title,
    required this.order,
    required this.size,
    this.orientation = LaneOrientation.horizontal,
    this.style = const BoxStyle(),
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory FlowLane.fromJson(JsonReader r) {
    final o = r.optString('orientation');
    return FlowLane(
      id: r.string('id'),
      title: r.optString('title') ?? '',
      order: r.integer('order'),
      size: r.number('size'),
      orientation: o == null
          ? LaneOrientation.horizontal
          : LaneOrientation.values.firstWhere((e) => e.name == o, orElse: () => throw FormatProblem('${r.path}.orientation', 'unknown value "$o"')),
      style: r.optObject('style') == null ? const BoxStyle() : BoxStyle.fromJson(r.optObject('style')!),
      unknown: r.unknown(_known),
    );
  }

  static const _known = {'id', 'title', 'order', 'size', 'orientation', 'style'};

  final String id;
  final String title;
  final int order;
  final double size;
  final LaneOrientation orientation;
  final BoxStyle style;
  final Map<String, Object?> unknown;

  FlowLane copyWith({String? title, int? order, double? size, LaneOrientation? orientation, BoxStyle? style}) => FlowLane(
        id: id,
        title: title ?? this.title,
        order: order ?? this.order,
        size: size ?? this.size,
        orientation: orientation ?? this.orientation,
        style: style ?? this.style,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        'id': id,
        if (title.isNotEmpty) 'title': title,
        'order': order,
        'size': canonicalNumber(size),
        if (orientation != LaneOrientation.horizontal) 'orientation': orientation.name,
        if (!style.isEmpty) 'style': style.toJson(),
      };

  @override
  bool operator ==(Object other) => other is FlowLane && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;
}
