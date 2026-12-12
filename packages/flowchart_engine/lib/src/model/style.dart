import '../util/json.dart';

/// Sentinel for `copyWith` parameters that may be set to null.
class Keep {
  const Keep();
}

const keep = Keep();

final RegExp _colorPattern = RegExp(r'^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$');

/// True for `#RRGGBB` or `#RRGGBBAA`.
bool isValidColor(String c) => _colorPattern.hasMatch(c);

/// Appearance of a node, group or lane. Pure data; the renderer decides what
/// it means. Colors are `#RRGGBB` or `#RRGGBBAA` strings; null means "theme".
class BoxStyle {
  const BoxStyle({
    this.fill,
    this.stroke,
    this.textColor,
    this.strokeWidth,
    this.fontSize,
    this.bold = false,
    this.italic = false,
    this.icon,
    this.unknown = const {},
  });

  factory BoxStyle.fromJson(JsonReader r) => BoxStyle(
        fill: r.optString('fill'),
        stroke: r.optString('stroke'),
        textColor: r.optString('text'),
        strokeWidth: r.optNumber('strokeWidth'),
        fontSize: r.optNumber('fontSize'),
        bold: r.optBool('bold'),
        italic: r.optBool('italic'),
        icon: r.optString('icon'),
        unknown: r.unknown(_known),
      );

  static const _known = {'fill', 'stroke', 'text', 'strokeWidth', 'fontSize', 'bold', 'italic', 'icon'};

  final String? fill;
  final String? stroke;
  final String? textColor;
  final double? strokeWidth;
  final double? fontSize;
  final bool bold;
  final bool italic;

  /// An icon name from the host's icon set; the engine does not interpret it.
  final String? icon;
  final Map<String, Object?> unknown;

  bool get isEmpty => toJson().isEmpty;

  /// Every color string in this style, for validation.
  Iterable<String> get colors => [if (fill != null) fill!, if (stroke != null) stroke!, if (textColor != null) textColor!];

  BoxStyle copyWith({
    Object? fill = keep,
    Object? stroke = keep,
    Object? textColor = keep,
    Object? strokeWidth = keep,
    Object? fontSize = keep,
    bool? bold,
    bool? italic,
    Object? icon = keep,
  }) =>
      BoxStyle(
        fill: identical(fill, keep) ? this.fill : fill as String?,
        stroke: identical(stroke, keep) ? this.stroke : stroke as String?,
        textColor: identical(textColor, keep) ? this.textColor : textColor as String?,
        strokeWidth: identical(strokeWidth, keep) ? this.strokeWidth : strokeWidth as double?,
        fontSize: identical(fontSize, keep) ? this.fontSize : fontSize as double?,
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        icon: identical(icon, keep) ? this.icon : icon as String?,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        if (fill != null) 'fill': fill,
        if (stroke != null) 'stroke': stroke,
        if (textColor != null) 'text': textColor,
        if (strokeWidth != null) 'strokeWidth': canonicalNumber(strokeWidth!),
        if (fontSize != null) 'fontSize': canonicalNumber(fontSize!),
        if (bold) 'bold': true,
        if (italic) 'italic': true,
        if (icon != null) 'icon': icon,
      };

  @override
  bool operator ==(Object other) => other is BoxStyle && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;
}

enum LineDash { solid, dashed, dotted }

/// Appearance of an edge.
class EdgeStyle {
  const EdgeStyle({this.stroke, this.width, this.dash = LineDash.solid, this.unknown = const {}});

  factory EdgeStyle.fromJson(JsonReader r) {
    final dash = r.optString('dash');
    return EdgeStyle(
      stroke: r.optString('stroke'),
      width: r.optNumber('width'),
      dash: dash == null
          ? LineDash.solid
          : LineDash.values.firstWhere((d) => d.name == dash, orElse: () => throw FormatProblem('${r.path}.dash', 'unknown dash "$dash"')),
      unknown: r.unknown(_known),
    );
  }

  static const _known = {'stroke', 'width', 'dash'};

  final String? stroke;
  final double? width;
  final LineDash dash;
  final Map<String, Object?> unknown;

  bool get isEmpty => toJson().isEmpty;

  Iterable<String> get colors => [if (stroke != null) stroke!];

  EdgeStyle copyWith({Object? stroke = keep, Object? width = keep, LineDash? dash}) => EdgeStyle(
        stroke: identical(stroke, keep) ? this.stroke : stroke as String?,
        width: identical(width, keep) ? this.width : width as double?,
        dash: dash ?? this.dash,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        if (stroke != null) 'stroke': stroke,
        if (width != null) 'width': canonicalNumber(width!),
        if (dash != LineDash.solid) 'dash': dash.name,
      };

  @override
  bool operator ==(Object other) => other is EdgeStyle && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;
}
