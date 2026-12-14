import 'package:flutter/material.dart';

import 'controller.dart';
import 'layout_sheet.dart';
import 'strings.dart';

/// Editing actions as icon buttons: undo and redo, delete, duplicate, group,
/// zoom, tools and view options. Buttons are at least 48 px, so they are
/// usable by touch. Put it in an app bar, a side strip or a bottom bar;
/// [children] adds the host's own buttons.
class FlowchartToolbar extends StatelessWidget {
  const FlowchartToolbar({super.key, required this.controller, this.strings = const FlowchartStrings(), this.axis = Axis.horizontal, this.compact = false, this.children = const []});

  final FlowchartController controller;
  final FlowchartStrings strings;
  final Axis axis;

  /// Show only undo, redo, delete, zoom to fit and the tool toggle (for
  /// narrow screens).
  final bool compact;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final sel = c.hasSelection;
        Widget b(IconData icon, String tip, VoidCallback? onTap, {bool selected = false, Key? key}) => IconButton(
              key: key,
              icon: Icon(icon),
              tooltip: tip,
              isSelected: selected,
              onPressed: onTap,
            );
        final items = <Widget>[
          b(Icons.undo, strings.undo, c.canUndo ? c.undo : null, key: const ValueKey('tb-undo')),
          b(Icons.redo, strings.redo, c.canRedo ? c.redo : null, key: const ValueKey('tb-redo')),
          b(Icons.delete_outline, strings.delete, sel ? c.deleteSelection : null, key: const ValueKey('tb-delete')),
          if (!compact) ...[
            b(Icons.copy_all_outlined, strings.duplicate, c.selectedNodeIds.isNotEmpty ? c.duplicateSelection : null, key: const ValueKey('tb-duplicate')),
            b(Icons.group_work_outlined, strings.group, c.selectedNodeIds.isNotEmpty ? c.groupSelection : null, key: const ValueKey('tb-group')),
            b(Icons.layers_clear_outlined, strings.ungroup, sel ? c.ungroupSelection : null, key: const ValueKey('tb-ungroup')),
            b(Icons.account_tree_outlined, strings.autoLayout, c.document.nodes.isEmpty ? null : () => showFlowchartLayoutSheet(context, c, strings: strings), key: const ValueKey('tb-layout')),
            b(Icons.zoom_out, strings.zoomOut, () => c.zoomBy(0.8), key: const ValueKey('tb-zoom-out')),
            b(Icons.zoom_in, strings.zoomIn, () => c.zoomBy(1.25), key: const ValueKey('tb-zoom-in')),
          ],
          b(Icons.fit_screen_outlined, strings.fitToScreen, c.fitToContent, key: const ValueKey('tb-fit')),
          b(Icons.pan_tool_alt_outlined, c.tool == CanvasTool.pan ? strings.selectTool : strings.panTool, () => c.setTool(c.tool == CanvasTool.pan ? CanvasTool.select : CanvasTool.pan),
              selected: c.tool == CanvasTool.pan, key: const ValueKey('tb-pan')),
          if (!compact) ...[
            b(Icons.grid_4x4, strings.snapToGrid, () => c.setSnapToGrid(!c.snapToGrid), selected: c.snapToGrid, key: const ValueKey('tb-snap')),
            b(Icons.grid_on, strings.showGrid, () => c.setShowGrid(!c.showGrid), selected: c.showGrid, key: const ValueKey('tb-grid')),
          ],
          ...children,
        ];
        return Semantics(container: true, child: Wrap(direction: axis, spacing: 0, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: items));
      },
    );
  }
}
