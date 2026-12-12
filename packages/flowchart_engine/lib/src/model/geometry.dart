import 'dart:math' as math;

/// A point in document coordinates (y grows downward).
class Point {
  const Point(this.x, this.y);
  static const zero = Point(0, 0);

  final double x;
  final double y;

  Point operator +(Point o) => Point(x + o.x, y + o.y);
  Point operator -(Point o) => Point(x - o.x, y - o.y);

  bool get isFinite => x.isFinite && y.isFinite;

  double distanceTo(Point o) => math.sqrt(math.pow(x - o.x, 2) + math.pow(y - o.y, 2));

  @override
  bool operator ==(Object other) => other is Point && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Point($x, $y)';
}

/// A size in document units.
class Size {
  const Size(this.width, this.height);

  final double width;
  final double height;

  bool get isFinite => width.isFinite && height.isFinite;
  bool get isPositive => isFinite && width > 0 && height > 0;

  @override
  bool operator ==(Object other) => other is Size && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'Size($width, $height)';
}

/// An axis-aligned rectangle in document coordinates.
class Rect {
  const Rect(this.left, this.top, this.width, this.height);

  factory Rect.fromPositionSize(Point p, Size s) => Rect(p.x, p.y, s.width, s.height);

  /// The smallest rectangle containing every rectangle in [rects], or null.
  static Rect? union(Iterable<Rect> rects) {
    Rect? out;
    for (final r in rects) {
      out = out == null
          ? r
          : Rect.fromLTRB(
              math.min(out.left, r.left), math.min(out.top, r.top), math.max(out.right, r.right), math.max(out.bottom, r.bottom));
    }
    return out;
  }

  factory Rect.fromLTRB(double l, double t, double r, double b) => Rect(l, t, r - l, b - t);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
  Point get center => Point(left + width / 2, top + height / 2);
  Point get topLeft => Point(left, top);
  Size get size => Size(width, height);
  bool get isFinite => left.isFinite && top.isFinite && width.isFinite && height.isFinite;

  bool contains(Point p) => p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;

  bool overlaps(Rect o) => left < o.right && o.left < right && top < o.bottom && o.top < bottom;

  Rect inflate(double d) => Rect(left - d, top - d, width + 2 * d, height + 2 * d);

  Rect shift(Point d) => Rect(left + d.x, top + d.y, width, height);

  @override
  bool operator ==(Object other) =>
      other is Rect && other.left == left && other.top == top && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'Rect($left, $top, $width, $height)';
}
