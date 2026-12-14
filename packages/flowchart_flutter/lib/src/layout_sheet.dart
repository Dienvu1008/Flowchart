import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';

import 'controller.dart';
import 'strings.dart';

/// Shows a panel to preview the automatic layout in each direction and apply
/// it as one undo step. Closing the panel any other way discards the preview.
/// Returns whether the layout was applied.
Future<bool> showFlowchartLayoutSheet(BuildContext context, FlowchartController controller, {FlowchartStrings strings = const FlowchartStrings()}) async {
  controller.previewLayout(controller.document.settings.direction);
  final applied = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    // Keep the canvas visible above the panel so the preview can be judged.
    barrierColor: Colors.transparent,
    builder: (_) => _LayoutSheet(controller: controller, strings: strings),
  );
  if (applied == true) {
    controller.applyLayoutPreview();
    return true;
  }
  controller.cancelLayoutPreview();
  return false;
}

class _LayoutSheet extends StatefulWidget {
  const _LayoutSheet({required this.controller, required this.strings});
  final FlowchartController controller;
  final FlowchartStrings strings;

  @override
  State<_LayoutSheet> createState() => _LayoutSheetState();
}

class _LayoutSheetState extends State<_LayoutSheet> {
  late fe.LayoutDirection _dir = widget.controller.layoutPreview?.direction ?? widget.controller.document.settings.direction;

  void _choose(fe.LayoutDirection d) {
    final r = widget.controller.previewLayout(d);
    setState(() => _dir = r.direction);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final r = widget.controller.layoutPreview;
    final icons = {
      fe.LayoutDirection.topToBottom: Icons.south,
      fe.LayoutDirection.bottomToTop: Icons.north,
      fe.LayoutDirection.leftToRight: Icons.east,
      fe.LayoutDirection.rightToLeft: Icons.west,
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.autoLayout, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in fe.LayoutDirection.values)
              ChoiceChip(
                key: ValueKey('layout-${d.code}'),
                avatar: Icon(icons[d], size: 18),
                label: Text(s.layoutDirections[d.code] ?? d.code),
                selected: _dir == d,
                onSelected: (_) => _choose(d),
              ),
          ]),
          if (r != null) ...[
            const SizedBox(height: 8),
            for (final n in r.notes) Text(n, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(key: const ValueKey('layout-cancel'), onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
            const SizedBox(width: 8),
            FilledButton(key: const ValueKey('layout-apply'), onPressed: () => Navigator.pop(context, true), child: Text(s.apply)),
          ]),
        ]),
      ),
    );
  }
}
