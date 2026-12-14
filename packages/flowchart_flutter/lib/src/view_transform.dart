import 'dart:math' as math;
import 'dart:ui';

/// Maps document coordinates to screen coordinates: `screen = doc * scale +
/// offset`. This is view state only; the document never stores it.
class ViewTransform {
  const ViewTransform({this.scale = 1, this.offset = Offset.zero});

  static const double minScale = 0.05;
  static const double maxScale = 8;

  final double scale;

  /// Where the document origin lands on screen.
  final Offset offset;

  Offset toScreen(Offset doc) => doc * scale + offset;

  Offset toDocument(Offset screen) => (screen - offset) / scale;

  Rect toDocumentRect(Rect screen) => Rect.fromPoints(toDocument(screen.topLeft), toDocument(screen.bottomRight));

  Rect toScreenRect(Rect doc) => Rect.fromPoints(toScreen(doc.topLeft), toScreen(doc.bottomRight));

  /// The same view with scale [newScale] (clamped) such that the document
  /// point under [focal] (a screen position) stays under it.
  ViewTransform zoomedAt(Offset focal, double newScale) {
    final s = newScale.clamp(minScale, maxScale);
    final docPoint = toDocument(focal);
    return ViewTransform(scale: s, offset: focal - docPoint * s);
  }

  ViewTransform panned(Offset screenDelta) => ViewTransform(scale: scale, offset: offset + screenDelta);

  /// A view showing [docRect] centered in [viewport], zoomed to fit with
  /// [padding] (screen pixels) around it, at most [maxFitScale].
  static ViewTransform fit(Rect docRect, Size viewport, {double padding = 48, double maxFitScale = 1.5}) {
    if (docRect.isEmpty || viewport.isEmpty) return const ViewTransform();
    final sx = (viewport.width - 2 * padding) / docRect.width;
    final sy = (viewport.height - 2 * padding) / docRect.height;
    final s = math.max(minScale, math.min(math.min(sx, sy), maxFitScale));
    return ViewTransform(scale: s, offset: Offset(viewport.width / 2, viewport.height / 2) - docRect.center * s);
  }

  /// A view that keeps the scale and puts [docPoint] at the center.
  ViewTransform centeredOn(Offset docPoint, Size viewport) =>
      ViewTransform(scale: scale, offset: Offset(viewport.width / 2, viewport.height / 2) - docPoint * scale);

  @override
  bool operator ==(Object other) => other is ViewTransform && other.scale == scale && other.offset == offset;

  @override
  int get hashCode => Object.hash(scale, offset);

  @override
  String toString() => 'ViewTransform(scale: $scale, offset: $offset)';
}
