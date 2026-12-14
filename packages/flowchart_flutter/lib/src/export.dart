import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;

import 'controller.dart';
import 'painters.dart';
import 'shapes.dart';
import 'theme.dart';
import 'view_transform.dart';

/// Largest side of an exported image, in pixels. Larger diagrams are
/// rendered at a lower scale instead of failing.
const int maxExportPixels = 16000;

/// Renders the whole [doc] to an image with the same painter as the screen
/// (not a screenshot): selection, handles and the grid are left out.
/// [scale] is pixels per document unit; [padding] is in document units.
/// Use [theme] to pick a light or dark export regardless of the app theme.
Future<ui.Image> renderFlowchartImage(
  fe.FlowchartDocument doc, {
  fe.NodeTypeRegistry? registry,
  ShapeRegistry? shapes,
  FlowchartThemeData? theme,
  double scale = 2,
  double padding = 32,
  bool transparent = false,
  bool showGrid = false,
}) async {
  final c = FlowchartController(document: doc, registry: registry, shapes: shapes);
  try {
    final content = c.contentBounds();
    final bounds = (content ?? const ui.Rect.fromLTWH(0, 0, 240, 120)).inflate(padding);
    final longest = math.max(bounds.width, bounds.height);
    final s = math.max(ViewTransform.minScale / 10, math.min(scale, maxExportPixels / longest));
    final size = ui.Size((bounds.width * s).ceilToDouble(), (bounds.height * s).ceilToDouble());
    c.viewportSize = size;
    c.view = ViewTransform(scale: s, offset: -bounds.topLeft * s);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    FlowchartScenePainter(
      controller: c,
      theme: theme ?? FlowchartThemeData.light(),
      textCache: TextCache(),
      showGrid: showGrid,
      paintBackground: !transparent,
    ).paint(canvas, size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.toInt(), size.height.toInt());
    picture.dispose();
    return image;
  } finally {
    c.dispose();
  }
}

/// [renderFlowchartImage] encoded as PNG.
Future<Uint8List> renderFlowchartPng(
  fe.FlowchartDocument doc, {
  fe.NodeTypeRegistry? registry,
  ShapeRegistry? shapes,
  FlowchartThemeData? theme,
  double scale = 2,
  double padding = 32,
  bool transparent = false,
  bool showGrid = false,
}) async {
  final image = await renderFlowchartImage(doc, registry: registry, shapes: shapes, theme: theme, scale: scale, padding: padding, transparent: transparent, showGrid: showGrid);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
