import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'controller.dart';
import 'convert.dart';
import 'hit_test.dart';
import 'icons.dart';
import 'theme.dart';

/// Keeps laid-out text between frames so painting does not re-measure it.
class TextCache {
  final Map<String, TextPainter> _m = {};

  TextPainter layout(String text, double width, TextStyle style, {int? maxLines, TextAlign align = TextAlign.center}) {
    final key = '${style.fontSize}|${style.color?.toARGB32()}|${style.fontWeight?.value}|${style.fontStyle?.index}|${width.round()}|$maxLines|${align.index}|$text';
    final hit = _m[key];
    if (hit != null) return hit;
    if (_m.length > 4000) _m.clear();
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '\u2026',
    )..layout(minWidth: width, maxWidth: width);
    return _m[key] = tp;
  }

  int get length => _m.length;
}

/// Draws the dashes of [source] following [pattern] (on, off, on, ...).
ui.Path dashPath(ui.Path source, List<double> pattern) {
  final out = ui.Path();
  for (final m in source.computeMetrics()) {
    var d = 0.0;
    var i = 0;
    while (d < m.length) {
      final len = pattern[i % pattern.length];
      if (i.isEven) out.addPath(m.extractPath(d, math.min(d + len, m.length)), ui.Offset.zero);
      d += len;
      i++;
    }
  }
  return out;
}

/// Builds a drawable path from engine geometry.
ui.Path pathOf(fe.RoutedPath p) {
  final path = ui.Path();
  final pts = p.points;
  if (pts.isEmpty) return path;
  path.moveTo(pts.first.x, pts.first.y);
  if (p.kind == fe.PathKind.polyline) {
    for (final q in pts.skip(1)) {
      path.lineTo(q.x, q.y);
    }
  } else {
    for (var i = 1; i + 2 < pts.length; i += 3) {
      path.cubicTo(pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y, pts[i + 2].x, pts[i + 2].y);
    }
  }
  return path;
}

TextStyle nodeTextStyle(fe.FlowNode n, FlowchartThemeData theme) => TextStyle(
      color: parseColor(n.style.textColor) ?? theme.nodeText,
      fontSize: n.style.fontSize ?? theme.fontSize,
      fontWeight: n.style.bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: n.style.italic ? FontStyle.italic : FontStyle.normal,
      fontFamily: theme.fontFamily,
      height: 1.25,
    );

void _arrow(ui.Canvas canvas, fe.Point tip, double angle, double size, ui.Paint paint) {
  final a = angle + math.pi - 0.45, b = angle + math.pi + 0.45;
  final p = ui.Path()
    ..moveTo(tip.x, tip.y)
    ..lineTo(tip.x + math.cos(a) * size, tip.y + math.sin(a) * size)
    ..lineTo(tip.x + math.cos(b) * size, tip.y + math.sin(b) * size)
    ..close();
  canvas.drawPath(p, paint);
}

/// Draws the document: grid, groups, connectors, nodes and labels. It reads
/// the controller's document and view; it never changes either. The same
/// painter renders the screen and exports (so export is not a screenshot).
class FlowchartScenePainter extends CustomPainter {
  FlowchartScenePainter({required this.controller, required this.theme, required this.textCache, this.showGrid = true, this.paintBackground = true, this.maxSemanticNodes = 150, this.textDirection = TextDirection.ltr, this.overviewCache, this.overviewScale = 0.3, this.icons = flowchartIcons});

  final FlowchartController controller;
  final FlowchartThemeData theme;
  final TextCache textCache;
  final bool showGrid;

  /// False leaves the background transparent (for export).
  final bool paintBackground;
  final int maxSemanticNodes;

  /// Reading direction of the surrounding UI, used for accessibility labels.
  final TextDirection textDirection;

  /// Below this zoom the scene is drawn as an overview (see [OverviewCache]).
  /// Null cache: always draw in full detail (used by export).
  final OverviewCache? overviewCache;
  final double overviewScale;

  /// Icon names a node's style may use.
  final Map<String, IconData> icons;


  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    final view = controller.view;
    final doc = controller.document;
    if (paintBackground) canvas.drawRect(ui.Offset.zero & size, ui.Paint()..color = theme.background);
    canvas.save();
    canvas.clipRect(ui.Offset.zero & size);
    canvas.translate(view.offset.dx, view.offset.dy);
    canvas.scale(view.scale);
    final visible = view.toDocumentRect(ui.Offset.zero & size);
    final margin = 24 / view.scale;
    final cull = visible.inflate(margin);

    if (showGrid && controller.showGrid) _grid(canvas, visible, view.scale, doc.settings.grid);
    final cache = overviewCache;
    if (cache != null && view.scale < overviewScale) {
      canvas.drawPicture(cache.pictureFor(controller, theme));
    } else {
      _lanes(canvas, doc, cull, view.scale);
      _groups(canvas, doc, cull, view.scale);
      _edges(canvas, doc, cull, view.scale);
      _nodes(canvas, doc, cull, view.scale);
      _edgeLabels(canvas, doc, cull, view.scale);
    }
    canvas.restore();
  }

  void _grid(ui.Canvas canvas, ui.Rect visible, double scale, double spacing) {
    if (spacing <= 0) return;
    var g = spacing;
    while (g * scale < 8 && g < 1e6) {
      g *= 2;
    }
    final minor = ui.Paint()
      ..color = theme.grid
      ..strokeWidth = 0;
    final major = ui.Paint()
      ..color = theme.grid.withValues(alpha: math.min(1, theme.grid.a * 1.8))
      ..strokeWidth = 0;
    final x0 = (visible.left / g).floor(), x1 = (visible.right / g).ceil();
    final y0 = (visible.top / g).floor(), y1 = (visible.bottom / g).ceil();
    if ((x1 - x0) * (y1 - y0) > 400000) return;
    for (var i = x0; i <= x1; i++) {
      canvas.drawLine(ui.Offset(i * g, visible.top), ui.Offset(i * g, visible.bottom), i % 5 == 0 ? major : minor);
    }
    for (var j = y0; j <= y1; j++) {
      canvas.drawLine(ui.Offset(visible.left, j * g), ui.Offset(visible.right, j * g), j % 5 == 0 ? major : minor);
    }
  }

  void _lanes(ui.Canvas canvas, fe.FlowchartDocument doc, ui.Rect cull, double scale) {
    final bands = fe.laneBands(doc);
    if (bands.isEmpty) return;
    final (from, to) = fe.laneExtent(doc, header: laneHeaderSize);
    final line = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 1 / scale
      ..color = theme.groupStroke;
    for (var i = 0; i < bands.length; i++) {
      final b = bands[i];
      final r = b.rect(from, to).rect;
      if (!r.overlaps(cull)) continue;
      final fill = parseColor(b.lane.style.fill) ?? (i.isEven ? theme.laneFill : theme.laneFillAlt);
      canvas.drawRect(r, ui.Paint()..color = fill);
      final header = b.horizontal ? ui.Rect.fromLTWH(r.left, r.top, laneHeaderSize, r.height) : ui.Rect.fromLTWH(r.left, r.top, r.width, laneHeaderSize);
      canvas.drawRect(header, ui.Paint()..color = theme.laneHeaderFill);
      canvas.drawRect(r, line);
      canvas.drawRect(header, line);
      if (b.lane.title.isEmpty || 13 * scale < 3) continue;
      final style = TextStyle(color: theme.nodeText, fontSize: 13, fontWeight: FontWeight.w600, fontFamily: theme.fontFamily);
      if (b.horizontal) {
        // Title written upward along the header strip of a row.
        final tp = textCache.layout(b.lane.title, math.max(20, r.height - 16), style, maxLines: 1);
        canvas.save();
        canvas.translate(header.center.dx - tp.height / 2, header.bottom - 8);
        canvas.rotate(-math.pi / 2);
        tp.paint(canvas, ui.Offset.zero);
        canvas.restore();
      } else {
        final tp = textCache.layout(b.lane.title, math.max(20, r.width - 16), style, maxLines: 1);
        tp.paint(canvas, ui.Offset(header.left + 8, header.center.dy - tp.height / 2));
      }
    }
  }

  void _groups(ui.Canvas canvas, fe.FlowchartDocument doc, ui.Rect cull, double scale) {
    for (final g in doc.groupsSorted) {
      final r = g.bounds.rect;
      if (!r.overlaps(cull)) continue;
      final rr = ui.RRect.fromRectAndRadius(r, const ui.Radius.circular(10));
      canvas.drawRRect(rr, ui.Paint()..color = parseColor(g.style.fill) ?? theme.groupFill);
      canvas.drawPath(
          dashPath(ui.Path()..addRRect(rr), [8 / scale, 5 / scale]),
          ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 1.2 / scale
            ..color = parseColor(g.style.stroke) ?? theme.groupStroke);
      if (g.title.isNotEmpty && 12 * scale >= 3) {
        final tp = textCache.layout(g.title, math.max(20, r.width - 20), TextStyle(color: theme.groupStroke, fontSize: 12, fontWeight: FontWeight.w600, fontFamily: theme.fontFamily), maxLines: 1, align: TextAlign.left);
        tp.paint(canvas, ui.Offset(r.left + 10, r.top + 6));
      }
    }
  }

  /// The route to draw for [e], or null when it is far from [cull]. The
  /// cheap route decides first, with room for a detour, so obstacle-aware
  /// routes are computed only for connectors near the view.
  fe.RoutedPath? _visibleRoute(fe.FlowEdge e, ui.Rect cull) {
    final quick = controller.quickRouteOf(e.id);
    if (quick == null || !quick.bounds.rect.inflate(_detourRoom).overlaps(cull)) return null;
    final route = controller.routeOf(e.id);
    return route != null && route.bounds.rect.overlaps(cull) ? route : null;
  }

  static const double _detourRoom = 480;

  void _edges(ui.Canvas canvas, fe.FlowchartDocument doc, ui.Rect cull, double scale) {
    for (final e in doc.edgesSorted) {
      final route = _visibleRoute(e, cull);
      if (route == null) continue;
      final color = parseColor(e.style.stroke) ?? theme.edge;
      final width = e.style.width ?? theme.edgeWidth;
      var path = pathOf(route);
      if (e.style.dash == fe.LineDash.dashed) path = dashPath(path, [width * 5, width * 3]);
      if (e.style.dash == fe.LineDash.dotted) path = dashPath(path, [width, width * 2.2]);
      canvas.drawPath(
          path,
          ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeJoin = ui.StrokeJoin.round
            ..color = color);
      final fill = ui.Paint()..color = color;
      final size = 7 + width * 1.5;
      if (e.direction == fe.EdgeDirection.forward || e.direction == fe.EdgeDirection.both) _arrow(canvas, route.end, route.endAngle, size, fill);
      if (e.direction == fe.EdgeDirection.backward || e.direction == fe.EdgeDirection.both) _arrow(canvas, route.start, route.startAngleBackward, size, fill);
    }
  }

  void _nodes(ui.Canvas canvas, fe.FlowchartDocument doc, ui.Rect cull, double scale) {
    for (final n in doc.nodesSorted) {
      final r = n.bounds.rect;
      if (!r.overlaps(cull)) continue;
      final role = controller.registry.roleOf(n);
      final def = controller.shapes.of(controller.registry.shapeOf(n));
      final outline = def.outline(r);
      canvas.drawPath(outline, ui.Paint()..color = parseColor(n.style.fill) ?? theme.fillFor(role));
      final stroke = ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = n.style.strokeWidth ?? theme.strokeWidth
        ..strokeJoin = ui.StrokeJoin.round
        ..color = parseColor(n.style.stroke) ?? theme.nodeStroke;
      canvas.drawPath(outline, stroke);
      if (def.decoration != null) canvas.drawPath(def.decoration!(r), stroke);
      if (14 * scale >= 3) {
        final iconData = n.style.icon == null ? null : icons[n.style.icon];
        if (iconData != null) {
          final size = math.min(18.0, r.shortestSide * 0.4);
          final ip = textCache.layout(String.fromCharCode(iconData.codePoint), size * 1.2,
              TextStyle(fontFamily: iconData.fontFamily, package: iconData.fontPackage, fontSize: size, color: stroke.color, height: 1), align: TextAlign.left);
          ip.paint(canvas, ui.Offset(r.left + 6, r.top + 5));
        }
        // A linked subprocess shows a small "+" box at the bottom; an unlinked
        // one an empty box.
        if (n.subflowId != null || role == fe.NodeRole.subprocess) {
          final m = ui.Rect.fromCenter(center: ui.Offset(r.center.dx, r.bottom - 9), width: 12, height: 12);
          canvas.drawRect(m, ui.Paint()..color = parseColor(n.style.fill) ?? theme.fillFor(role));
          canvas.drawRect(m, ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = stroke.color);
          if (n.subflowId != null) {
            final plus = ui.Paint()
              ..strokeWidth = 1.4
              ..color = stroke.color;
            canvas.drawLine(ui.Offset(m.left + 3, m.center.dy), ui.Offset(m.right - 3, m.center.dy), plus);
            canvas.drawLine(ui.Offset(m.center.dx, m.top + 3), ui.Offset(m.center.dx, m.bottom - 3), plus);
          }
        }
      }
      if (n.text.isEmpty || controller.editingNodeId == n.id) continue;
      final style = nodeTextStyle(n, theme);
      if ((style.fontSize ?? 14) * scale < 3) continue; // too small to read; skip the work
      final tr = def.textRect(r);
      if (tr.width < 4 || tr.height < 4) continue;
      final lines = math.max(1, (tr.height / ((style.fontSize ?? 14) * 1.25)).floor());
      final tp = textCache.layout(n.text, tr.width, style, maxLines: lines);
      canvas.save();
      canvas.clipRect(tr.inflate(2));
      tp.paint(canvas, ui.Offset(tr.left, tr.center.dy - tp.height / 2));
      canvas.restore();
    }
  }

  void _edgeLabels(ui.Canvas canvas, fe.FlowchartDocument doc, ui.Rect cull, double scale) {
    if (12 * scale < 3) return;
    for (final e in doc.edgesSorted) {
      final text = (e.label != null && e.label!.isNotEmpty) ? e.label! : (e.condition ?? '');
      if (text.isEmpty) continue;
      final route = _visibleRoute(e, cull);
      if (route == null) continue;
      final tp = textCache.layout(text, 120, TextStyle(color: theme.nodeText, fontSize: 12, fontFamily: theme.fontFamily, height: 1.2), maxLines: 2);
      final (p, _) = route.pointAt(0.5);
      final w = math.min(120.0, tp.width), h = tp.height;
      final box = ui.Rect.fromCenter(center: p.offset, width: w + 10, height: h + 4);
      canvas.drawRRect(ui.RRect.fromRectAndRadius(box, const ui.Radius.circular(6)), ui.Paint()..color = theme.edgeLabelBackground.withValues(alpha: 0.92));
      tp.paint(canvas, ui.Offset(box.left + 5, box.top + 2));
    }
  }

  @override
  bool shouldRepaint(covariant FlowchartScenePainter old) => true;

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
        final view = controller.view;
        final visible = view.toDocumentRect(ui.Offset.zero & size);
        final out = <CustomPainterSemantics>[];
        for (final n in controller.document.nodesSorted) {
          if (out.length >= maxSemanticNodes) break;
          if (!n.bounds.rect.overlaps(visible)) continue;
          final label = n.text.trim().isEmpty ? n.type : '${n.type}: ${n.text.trim()}';
          out.add(CustomPainterSemantics(
            key: ValueKey<String>(n.id),
            rect: view.toScreenRect(n.bounds.rect),
            properties: SemanticsProperties(
              label: label,
              textDirection: textDirection,
              selected: controller.isNodeSelected(n.id),
              button: true,
              onTap: () => controller.selectNodes([n.id]),
            ),
          ));
        }
        return out;
      };

  @override
  bool shouldRebuildSemantics(covariant CustomPainter oldDelegate) => true;
}

/// Draws what the user is interacting with, on top of the scene: hover,
/// selection, resize handles, ports, the connection being dragged and the
/// selection rectangle. Kept separate so it can repaint without relaying
/// out text.
class FlowchartOverlayPainter extends CustomPainter {
  FlowchartOverlayPainter({required this.controller, required this.theme, this.touch = false, this.showMoveHandle = true});

  final FlowchartController controller;
  final FlowchartThemeData theme;

  /// Draw the move button of a selected group (off for read-only canvases).
  final bool showMoveHandle;

  /// Draw larger handles and ports for finger input.
  final bool touch;

  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    final view = controller.view;
    final doc = controller.document;
    canvas.save();
    canvas.clipRect(ui.Offset.zero & size);
    canvas.translate(view.offset.dx, view.offset.dy);
    canvas.scale(view.scale);
    final s = view.scale;
    final sel = theme.selection;
    ui.Paint stroke(double w, [double alpha = 1]) => ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = w / s
      ..strokeJoin = ui.StrokeJoin.round
      ..color = sel.withValues(alpha: alpha);

    // Hover.
    final h = controller.hover;
    if (h is HitNode && !controller.isNodeSelected(h.id) && doc.nodes[h.id] != null) {
      final n = doc.nodes[h.id]!;
      canvas.drawPath(controller.shapes.of(controller.registry.shapeOf(n)).outline(n.bounds.rect), stroke(2, 0.45));
    } else if (h is HitEdge && !controller.isEdgeSelected(h.id)) {
      final p = controller.routeOf(h.id);
      if (p != null) canvas.drawPath(pathOf(p), stroke(3, 0.35));
    } else if (h is HitGroup && doc.groups[h.id] != null && !controller.isGroupSelected(h.id)) {
      canvas.drawRRect(ui.RRect.fromRectAndRadius(doc.groups[h.id]!.bounds.rect, const ui.Radius.circular(10)), stroke(2, 0.45));
    }

    // Search matches: amber outlines, the current one thicker.
    final matchedNodes = controller.matchedIds(fe.SearchTarget.node);
    final matchedEdges = controller.matchedIds(fe.SearchTarget.edge);
    if (matchedNodes.isNotEmpty || matchedEdges.isNotEmpty) {
      const amber = ui.Color(0xFFFFA000);
      final current = controller.currentMatch;
      ui.Paint hl(bool cur) => ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = (cur ? 4 : 2.5) / s
        ..color = amber;
      for (final id in matchedNodes) {
        final n = doc.nodes[id];
        if (n == null) continue;
        canvas.drawPath(controller.shapes.of(controller.registry.shapeOf(n)).outline(n.bounds.rect.inflate(3 / s)), hl(current?.id == id && current?.target == fe.SearchTarget.node));
      }
      for (final id in matchedEdges) {
        final p = controller.quickRouteOf(id);
        if (p != null) canvas.drawPath(pathOf(p), hl(current?.id == id && current?.target == fe.SearchTarget.edge));
      }
    }

    // Selection.
    for (final id in controller.selectedEdgeIds) {
      final p = controller.routeOf(id);
      if (p != null) canvas.drawPath(pathOf(p), stroke(3.5, 0.9));
    }
    if (controller.selectedLaneIds.isNotEmpty) {
      final (from, to) = fe.laneExtent(doc, header: laneHeaderSize);
      for (final b in fe.laneBands(doc)) {
        if (controller.isLaneSelected(b.lane.id)) canvas.drawRect(b.rect(from, to).rect, stroke(2.5));
      }
    }
    for (final id in controller.selectedGroupIds) {
      final g = doc.groups[id];
      if (g != null) canvas.drawRRect(ui.RRect.fromRectAndRadius(g.bounds.rect, const ui.Radius.circular(10)), stroke(2.5));
    }
    for (final id in controller.selectedNodeIds) {
      final n = doc.nodes[id];
      if (n == null) continue;
      canvas.drawPath(controller.shapes.of(controller.registry.shapeOf(n)).outline(n.bounds.rect), stroke(2.5));
    }

    // Bend points of a single selected connector, and the "+" handles that
    // add one.
    final selEdge = controller.singleSelectedEdge;
    if (selEdge != null && controller.editingEdgeId == null) {
      final hs = visibleWaypointHandles(controller, selEdge.id, touch ? const HitMetrics.touch() : const HitMetrics());
      final pr = (touch ? 8.0 : 5.5) / s;
      for (final p in hs.points) {
        canvas.drawCircle(p, pr, ui.Paint()..color = sel);
        canvas.drawCircle(p, pr, ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 1.5 / s
          ..color = theme.handleFill);
      }
      for (final p in hs.adds) {
        if (p.dx.isNaN) continue;
        canvas.drawCircle(p, pr * 0.85, ui.Paint()..color = theme.handleFill);
        canvas.drawCircle(p, pr * 0.85, stroke(1.4));
        final k = pr * 0.45;
        canvas.drawLine(ui.Offset(p.dx - k, p.dy), ui.Offset(p.dx + k, p.dy), stroke(1.4));
        canvas.drawLine(ui.Offset(p.dx, p.dy - k), ui.Offset(p.dx, p.dy + k), stroke(1.4));
      }
    }

    // Resize handles of a single selected node.
    final single = controller.singleSelectedNode;
    if (single != null && controller.editingNodeId == null && !controller.isMoving) {
      final hs = (touch ? 11.0 : 8.0) / s;
      for (final p in handlePositions(single.bounds.rect).values) {
        final r = ui.Rect.fromCenter(center: p, width: hs, height: hs);
        canvas.drawRect(r, ui.Paint()..color = theme.handleFill);
        canvas.drawRect(r, stroke(1.6));
      }
    }

    // Ports.
    final draft = controller.draft;
    final portR = (touch ? 7.0 : 5.0) / s;
    final ids = draft != null ? doc.nodes.keys.where((id) => doc.nodes[id]!.bounds.rect.overlaps(view.toDocumentRect(ui.Offset.zero & size).inflate(40))) : portNodes(controller);
    for (final id in ids) {
      final n = doc.nodes[id];
      if (n == null) continue;
      for (final p in controller.registry.portsOf(n)) {
        final c = fe.portPoint(n, p).offset;
        final isTarget = draft != null && draft.targetNodeId == id && (draft.targetPortId == null || draft.targetPortId == p.id);
        final isHover = h is HitPort && h.nodeId == id && h.portId == p.id;
        canvas.drawCircle(c, portR * (isTarget || isHover ? 1.5 : 1), ui.Paint()..color = isTarget || isHover ? sel : theme.handleFill);
        canvas.drawCircle(c, portR * (isTarget || isHover ? 1.5 : 1), stroke(1.6));
      }
    }

    // Connection being dragged.
    if (draft != null) {
      final n = doc.nodes[draft.sourceNodeId];
      if (n != null) {
        final port = draft.sourcePortId == null ? null : controller.registry.portOf(n, draft.sourcePortId!);
        final start = port != null ? fe.portPoint(n, port).offset : n.bounds.rect.center;
        final end = draft.pointer;
        final line = ui.Path()
          ..moveTo(start.dx, start.dy)
          ..lineTo(end.dx, end.dy);
        canvas.drawPath(dashPath(line, [7 / s, 5 / s]), stroke(2.2, draft.canConnect ? 1 : 0.6));
        final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
        _arrow(canvas, end.point, angle, 11 / s, ui.Paint()..color = sel.withValues(alpha: draft.canConnect ? 1 : 0.6));
      }
      final tn = draft.targetNodeId == null ? null : doc.nodes[draft.targetNodeId!];
      if (tn != null) canvas.drawPath(controller.shapes.of(controller.registry.shapeOf(tn)).outline(tn.bounds.rect), stroke(3));
    }

    // Move button of a selected group: a circle with four arrows, joined to
    // the selection by a short line.
    final metrics = touch ? const HitMetrics.touch() : const HitMetrics();
    final mh = showMoveHandle ? moveHandlePosition(controller, metrics) : null;
    final selBox = mh == null ? null : controller.selectionBounds();
    if (mh != null && selBox != null) {
      final r = metrics.moveHandleRadius / s;
      final edgeY = mh.dy < selBox.top ? selBox.top : selBox.bottom;
      canvas.drawLine(ui.Offset(mh.dx, edgeY), ui.Offset(mh.dx, mh.dy + (mh.dy < edgeY ? r : -r)), stroke(1.5, 0.7));
      final hovered = h is HitMoveHandle;
      canvas.drawCircle(mh, r, ui.Paint()..color = sel.withValues(alpha: hovered ? 1 : 0.9));
      final arrow = ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2 / s
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round
        ..color = theme.handleFill;
      final len = r * 0.62, head = r * 0.24;
      for (final d in const [ui.Offset(0, -1), ui.Offset(1, 0), ui.Offset(0, 1), ui.Offset(-1, 0)]) {
        final tip = mh + d * len;
        final side = ui.Offset(-d.dy, d.dx);
        canvas.drawLine(mh, tip, arrow);
        canvas.drawPath(
            ui.Path()
              ..moveTo(tip.dx - d.dx * head + side.dx * head, tip.dy - d.dy * head + side.dy * head)
              ..lineTo(tip.dx, tip.dy)
              ..lineTo(tip.dx - d.dx * head - side.dx * head, tip.dy - d.dy * head - side.dy * head),
            arrow);
      }
    }

    // Selection rectangle.
    final m = controller.marquee;
    if (m != null) {
      canvas.drawRect(m, ui.Paint()..color = sel.withValues(alpha: 0.10));
      canvas.drawRect(m, stroke(1.2));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FlowchartOverlayPainter old) => true;
}

/// The whole diagram drawn for a zoomed-out view, kept as a picture.
///
/// Measured on a Galaxy Note10+ in profile mode, drawing 1,000 nodes and
/// edges one path at a time took about 113 ms per frame while panning. When
/// nodes are only a few pixels on screen, text and arrowheads cannot be read
/// anyway, so the overview draws node boxes and connector lines batched by
/// color, a handful of draw calls in total, and records them once per
/// document. Panning and zooming then only replay the picture.
class OverviewCache {
  fe.FlowchartDocument? _doc;
  FlowchartThemeData? _theme;
  ui.Picture? _picture;

  /// Number of times the picture was recorded (for tests).
  int recordings = 0;

  ui.Picture pictureFor(FlowchartController c, FlowchartThemeData theme) {
    final doc = c.document;
    if (_picture != null && identical(_doc, doc) && _theme == theme) return _picture!;
    _picture?.dispose();
    final rec = ui.PictureRecorder();
    _record(ui.Canvas(rec), c, theme);
    _picture = rec.endRecording();
    _doc = doc;
    _theme = theme;
    recordings++;
    return _picture!;
  }

  void dispose() {
    _picture?.dispose();
    _picture = null;
  }

  static void _record(ui.Canvas canvas, FlowchartController c, FlowchartThemeData theme) {
    final doc = c.document;
    final bands = fe.laneBands(doc);
    if (bands.isNotEmpty) {
      final (from, to) = fe.laneExtent(doc, header: laneHeaderSize);
      for (var i = 0; i < bands.length; i++) {
        canvas.drawRect(bands[i].rect(from, to).rect, ui.Paint()..color = parseColor(bands[i].lane.style.fill) ?? (i.isEven ? theme.laneFill : theme.laneFillAlt));
      }
    }
    for (final g in doc.groupsSorted) {
      canvas.drawRect(g.bounds.rect, ui.Paint()..color = parseColor(g.style.fill) ?? theme.groupFill);
    }
    // Connectors: one path per color and width.
    final lines = <(ui.Color, double), ui.Path>{};
    for (final e in doc.edgesSorted) {
      final r = c.quickRouteOf(e.id);
      if (r == null) continue;
      final key = (parseColor(e.style.stroke) ?? theme.edge, e.style.width ?? theme.edgeWidth);
      final path = lines.putIfAbsent(key, ui.Path.new);
      final pts = r.flatten(stepsPerCurve: 4);
      path.moveTo(pts.first.x, pts.first.y);
      for (final q in pts.skip(1)) {
        path.lineTo(q.x, q.y);
      }
    }
    for (final MapEntry(key: (color, width), value: path) in lines.entries) {
      canvas.drawPath(
          path,
          ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = width
            ..color = color);
    }
    // Nodes: boxes batched by fill and by stroke color.
    final fills = <ui.Color, ui.Path>{};
    final strokes = <ui.Color, ui.Path>{};
    for (final n in doc.nodesSorted) {
      final r = n.bounds.rect;
      final role = c.registry.roleOf(n);
      fills.putIfAbsent(parseColor(n.style.fill) ?? theme.fillFor(role), ui.Path.new).addRect(r);
      strokes.putIfAbsent(parseColor(n.style.stroke) ?? theme.nodeStroke, ui.Path.new).addRect(r);
    }
    for (final e in fills.entries) {
      canvas.drawPath(e.value, ui.Paint()..color = e.key);
    }
    for (final e in strokes.entries) {
      canvas.drawPath(
          e.value,
          ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = theme.strokeWidth * 2
            ..color = e.key);
    }
  }
}