import 'dart:math' as math;
import 'dart:ui';

/// How one visual shape is drawn: its outline, optional extra strokes
/// (inner lines), and the area available for text. A shape knows nothing
/// about what a node means.
class ShapeDefinition {
  const ShapeDefinition(this.outline, {this.decoration, this.textRect = _defaultTextRect});

  final Path Function(Rect r) outline;

  /// Extra lines drawn with the outline's stroke (not filled).
  final Path Function(Rect r)? decoration;

  /// Where text may be placed inside the node's box.
  final Rect Function(Rect r) textRect;
}

Rect _defaultTextRect(Rect r) => r.deflate(math.min(8, math.min(r.width, r.height) / 4));

Path _poly(List<Offset> pts) {
  final p = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (final q in pts.skip(1)) {
    p.lineTo(q.dx, q.dy);
  }
  return p..close();
}

/// The shapes the editor can draw. Immutable; extend with [withShape] to teach it
/// a custom shape id (the engine only stores the id).
class ShapeRegistry {
  const ShapeRegistry._(this._shapes);

  factory ShapeRegistry.builtIn() => ShapeRegistry._({
        'rectangle': _rectangle,
        'roundedRectangle': ShapeDefinition((r) => Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(12))), textRect: (r) => r.deflate(8)),
        'oval': ShapeDefinition((r) => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide / 2))),
            textRect: (r) => Rect.fromLTRB(r.left + r.height * 0.3, r.top + 4, r.right - r.height * 0.3, r.bottom - 4)),
        'circle': ShapeDefinition((r) => Path()..addOval(r), textRect: (r) => Rect.fromCenter(center: r.center, width: r.width * 0.72, height: r.height * 0.72)),
        'diamond': ShapeDefinition((r) => _poly([r.topCenter, r.centerRight, r.bottomCenter, r.centerLeft]),
            textRect: (r) => Rect.fromCenter(center: r.center, width: r.width * 0.6, height: r.height * 0.55)),
        'parallelogram': ShapeDefinition((r) {
          final s = r.width * 0.2;
          return _poly([Offset(r.left + s, r.top), r.topRight, Offset(r.right - s, r.bottom), r.bottomLeft]);
        }, textRect: (r) => Rect.fromLTRB(r.left + r.width * 0.2, r.top + 4, r.right - r.width * 0.2, r.bottom - 4)),
        'trapezoid': ShapeDefinition((r) {
          final s = r.width * 0.15;
          return _poly([r.topLeft, r.topRight, Offset(r.right - s, r.bottom), Offset(r.left + s, r.bottom)]);
        }, textRect: (r) => Rect.fromLTRB(r.left + r.width * 0.15, r.top + 4, r.right - r.width * 0.15, r.bottom - 4)),
        'hexagon': ShapeDefinition((r) {
          final s = r.width * 0.2;
          return _poly([Offset(r.left + s, r.top), Offset(r.right - s, r.top), r.centerRight, Offset(r.right - s, r.bottom), Offset(r.left + s, r.bottom), r.centerLeft]);
        }, textRect: (r) => Rect.fromLTRB(r.left + r.width * 0.2, r.top + 4, r.right - r.width * 0.2, r.bottom - 4)),
        'pentagon': ShapeDefinition((r) => _poly([r.topLeft, r.topRight, Offset(r.right, r.top + r.height * 0.65), r.bottomCenter, Offset(r.left, r.top + r.height * 0.65)]),
            textRect: (r) => Rect.fromLTRB(r.left + 6, r.top + 4, r.right - 6, r.top + r.height * 0.65)),
        'document': ShapeDefinition((r) {
          final k = math.min(14.0, r.height * 0.15);
          return Path()
            ..moveTo(r.left, r.top)
            ..lineTo(r.right, r.top)
            ..lineTo(r.right, r.bottom - k)
            ..cubicTo(r.right - r.width * 0.25, r.bottom - 2 * k, r.left + r.width * 0.25, r.bottom, r.left, r.bottom - k)
            ..close();
        }, textRect: (r) => Rect.fromLTRB(r.left + 8, r.top + 6, r.right - 8, r.bottom - r.height * 0.22)),
        'cylinder': ShapeDefinition((r) {
          final eh = math.min(r.height * 0.25, 28.0);
          return Path()
            ..moveTo(r.left, r.top + eh / 2)
            ..arcTo(Rect.fromLTWH(r.left, r.top, r.width, eh), math.pi, math.pi, false)
            ..lineTo(r.right, r.bottom - eh / 2)
            ..arcTo(Rect.fromLTWH(r.left, r.bottom - eh, r.width, eh), 0, math.pi, false)
            ..close();
        }, decoration: (r) {
          final eh = math.min(r.height * 0.25, 28.0);
          return Path()..addArc(Rect.fromLTWH(r.left, r.top, r.width, eh), 0, math.pi);
        }, textRect: (r) {
          final eh = math.min(r.height * 0.25, 28.0);
          return Rect.fromLTRB(r.left + 8, r.top + eh, r.right - 8, r.bottom - eh / 2);
        }),
        'doubleRectangle': ShapeDefinition((r) => Path()..addRect(r), decoration: (r) {
          final i = math.min(10.0, r.width / 6);
          return Path()
            ..moveTo(r.left + i, r.top)
            ..lineTo(r.left + i, r.bottom)
            ..moveTo(r.right - i, r.top)
            ..lineTo(r.right - i, r.bottom);
        }, textRect: (r) => Rect.fromLTRB(r.left + 14, r.top + 6, r.right - 14, r.bottom - 6)),
        'callout': ShapeDefinition((r) {
          final y = r.top + r.height * 0.8;
          return _poly([r.topLeft, r.topRight, Offset(r.right, y), Offset(r.left + r.width * 0.3, y), Offset(r.left + r.width * 0.12, r.bottom), Offset(r.left + r.width * 0.15, y), Offset(r.left, y)]);
        }, textRect: (r) => Rect.fromLTRB(r.left + 8, r.top + 6, r.right - 8, r.top + r.height * 0.78)),
      });

  static const ShapeDefinition _rectangle = ShapeDefinition(_rectPath);
  static Path _rectPath(Rect r) => Path()..addRect(r);

  final Map<String, ShapeDefinition> _shapes;

  /// The definition of [id]; unknown shapes are drawn as rectangles.
  ShapeDefinition of(String id) => _shapes[id] ?? _rectangle;

  bool knows(String id) => _shapes.containsKey(id);

  Iterable<String> get ids => _shapes.keys;

  /// A registry that also knows [id]. (Named with a trailing underscore
  /// because `with` is a Dart keyword.)
  ShapeRegistry withShape(String id, ShapeDefinition d) => ShapeRegistry._({..._shapes, id: d});
}
