import 'dart:ui' as ui;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;

/// Conversions between the engine's plain geometry and dart:ui types. The
/// engine never sees screen coordinates; widgets convert at the boundary.
extension FePointToUi on fe.Point {
  ui.Offset get offset => ui.Offset(x, y);
}

extension UiOffsetToFe on ui.Offset {
  fe.Point get point => fe.Point(dx, dy);
}

extension FeRectToUi on fe.Rect {
  ui.Rect get rect => ui.Rect.fromLTWH(left, top, width, height);
}

extension UiRectToFe on ui.Rect {
  fe.Rect get feRect => fe.Rect(left, top, width, height);
}

extension FeSizeToUi on fe.Size {
  ui.Size get size => ui.Size(width, height);
}

/// Parses `#RRGGBB` or `#RRGGBBAA`; null for anything else.
ui.Color? parseColor(String? s) {
  if (s == null || !fe.isValidColor(s)) return null;
  final hex = s.substring(1);
  final v = int.parse(hex, radix: 16);
  if (hex.length == 6) return ui.Color(0xFF000000 | v);
  return ui.Color(((v & 0xFF) << 24) | (v >> 8));
}

/// `#RRGGBB` (or `#RRGGBBAA` when not opaque) for [c].
String colorToHex(ui.Color c) {
  String two(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase();
  final rgb = '#${two(c.r)}${two(c.g)}${two(c.b)}';
  return c.a >= 1 ? rgb : '$rgb${two(c.a)}';
}
