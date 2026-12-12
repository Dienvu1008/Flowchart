import '../util/json.dart';

enum Side { top, right, bottom, left }

enum PortDirection {
  input('in'),
  output('out'),
  both('both');

  const PortDirection(this.code);
  final String code;

  bool get canReceive => this != output;
  bool get canEmit => this != input;
}

/// Where a port sits on its node, as fractions of the node's box:
/// `ax` and `ay` run from -1 (left, top) to 1 (right, bottom), 0 is the center.
class PortAnchor {
  const PortAnchor(this.ax, this.ay);

  const PortAnchor.side(Side s)
      : ax = s == Side.left ? -1 : (s == Side.right ? 1 : 0),
        ay = s == Side.top ? -1 : (s == Side.bottom ? 1 : 0);

  final double ax;
  final double ay;

  /// The side this anchor is exactly on, or null for a custom position.
  Side? get side {
    for (final s in Side.values) {
      if (this == PortAnchor.side(s)) return s;
    }
    return null;
  }

  bool get isValid => ax.isFinite && ay.isFinite && ax >= -1 && ax <= 1 && ay >= -1 && ay <= 1;

  Object toJson() => side?.name ?? {'ax': canonicalNumber(ax), 'ay': canonicalNumber(ay)};

  static PortAnchor fromJson(Object? v, String path) {
    if (v is String) {
      for (final s in Side.values) {
        if (s.name == v) return PortAnchor.side(s);
      }
      throw FormatProblem(path, 'unknown side "$v"');
    }
    if (v is Map<String, Object?>) {
      final r = JsonReader(v, path);
      return PortAnchor(r.number('ax'), r.number('ay'));
    }
    throw FormatProblem(path, 'expected a side name or {ax, ay}');
  }

  @override
  bool operator ==(Object other) => other is PortAnchor && other.ax == ax && other.ay == ay;

  @override
  int get hashCode => Object.hash(ax, ay);
}

/// A connection point of a node. Ports have stable ids within their node.
/// The first release models control flow; [kind] is reserved for typed
/// (data) ports and defaults to `control`.
class FlowPort {
  const FlowPort({
    required this.id,
    required this.direction,
    required this.anchor,
    this.label,
    this.kind = 'control',
    this.unknown = const {},
  });

  factory FlowPort.fromJson(JsonReader r) {
    final dir = r.string('dir');
    return FlowPort(
      id: r.string('id'),
      direction: PortDirection.values.firstWhere((d) => d.code == dir, orElse: () => throw FormatProblem('${r.path}.dir', 'unknown direction "$dir"')),
      anchor: PortAnchor.fromJson(r.map['anchor'], '${r.path}.anchor'),
      label: r.optString('label'),
      kind: r.optString('kind') ?? 'control',
      unknown: r.unknown(_known),
    );
  }

  static const _known = {'id', 'dir', 'anchor', 'label', 'kind'};

  final String id;
  final PortDirection direction;
  final PortAnchor anchor;
  final String? label;
  final String kind;
  final Map<String, Object?> unknown;

  FlowPort copyWith({String? id, PortDirection? direction, PortAnchor? anchor, Object? label = keepLabel}) => FlowPort(
        id: id ?? this.id,
        direction: direction ?? this.direction,
        anchor: anchor ?? this.anchor,
        label: identical(label, keepLabel) ? this.label : label as String?,
        kind: kind,
        unknown: unknown,
      );

  Map<String, Object?> toJson() => {
        ...unknown,
        'id': id,
        'dir': direction.code,
        'anchor': anchor.toJson(),
        if (label != null) 'label': label,
        if (kind != 'control') 'kind': kind,
      };

  @override
  bool operator ==(Object other) => other is FlowPort && jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => canonicalJson(toJson()).hashCode;
}

const Object keepLabel = Object();
