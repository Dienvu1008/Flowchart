import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'controller.dart';
import 'strings.dart';
import 'theme.dart';

/// What is dragged from the palette onto the canvas.
class FlowchartPaletteItem {
  const FlowchartPaletteItem(this.type);

  /// The semantic node type to create.
  final String type;
}

/// A list of the node types of the controller's registry. Tap a tile to add
/// the shape at the center of the view; drag it to place it. On touch
/// platforms a drag starts after a short press, so the list can still scroll.
class FlowchartPalette extends StatelessWidget {
  const FlowchartPalette({super.key, required this.controller, this.strings = const FlowchartStrings(), this.theme, this.types, this.columns = 2});

  final FlowchartController controller;
  final FlowchartStrings strings;
  final FlowchartThemeData? theme;

  /// Which types to offer, in order. Default: every type of the registry.
  final List<String>? types;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final th = theme ?? FlowchartThemeData.of(context);
    final ids = types ?? [for (final d in controller.registry.types) d.id];
    return GridView.count(
      crossAxisCount: columns,
      padding: const EdgeInsets.all(8),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.35,
      children: [for (final id in ids) _tile(context, id, th)],
    );
  }

  Widget _tile(BuildContext context, String type, FlowchartThemeData th) {
    final label = strings.nodeType(type);
    Widget face({bool dragging = false}) => Material(
          color: dragging ? th.selection.withValues(alpha: 0.12) : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Expanded(child: CustomPaint(painter: _ShapePreview(controller, type, th), child: const SizedBox.expand())),
              const SizedBox(height: 4),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium),
            ]),
          ),
        );
    final data = FlowchartPaletteItem(type);
    final feedback = SizedBox(width: 110, height: 80, child: Opacity(opacity: 0.85, child: face(dragging: true)));
    final touch = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    final tile = Semantics(
      button: true,
      excludeSemantics: true,
      label: '${strings.palette}: $label',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => controller.addNode(type),
        child: face(),
      ),
    );
    return touch
        ? LongPressDraggable<FlowchartPaletteItem>(data: data, dragAnchorStrategy: pointerDragAnchorStrategy, feedback: feedback, child: tile)
        : Draggable<FlowchartPaletteItem>(data: data, dragAnchorStrategy: pointerDragAnchorStrategy, feedback: feedback, child: tile);
  }
}

class _ShapePreview extends CustomPainter {
  _ShapePreview(this.controller, this.type, this.theme);
  final FlowchartController controller;
  final String type;
  final FlowchartThemeData theme;

  @override
  void paint(Canvas canvas, Size size) {
    final def = controller.registry.definitionOf(type);
    final shape = controller.shapes.of(def?.defaultShape ?? 'rectangle');
    final role = def?.role ?? fe.NodeRole.process;
    final aspect = def == null ? 1.6 : def.defaultSize.width / def.defaultSize.height;
    var w = size.width * 0.9, h = w / aspect;
    if (h > size.height * 0.95) {
      h = size.height * 0.95;
      w = h * aspect;
    }
    final r = Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
    final path = shape.outline(r);
    canvas.drawPath(path, Paint()..color = theme.fillFor(role));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = theme.nodeStroke;
    canvas.drawPath(path, stroke);
    if (shape.decoration != null) canvas.drawPath(shape.decoration!(r), stroke);
  }

  @override
  bool shouldRepaint(covariant _ShapePreview old) => old.type != type || old.theme != theme;
}
