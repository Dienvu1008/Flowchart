import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';

import 'controller.dart';
import 'convert.dart';
import 'strings.dart';

/// Fill colors offered by the panel. Pastel on purpose: the dark text stays
/// readable.
const List<String> flowchartSwatches = ['#FFCDD2', '#FFE0B2', '#FFF9C4', '#C8E6C9', '#B3E5FC', '#D1C4E9', '#F8BBD0', '#CFD8DC'];

/// Edits the selected item: a node's text, note, type, shape and color; an
/// edge's label, condition, connector and line; a group's title; or the
/// document title when nothing is selected. Every change is one undoable
/// operation through the controller.
class FlowchartPropertiesPanel extends StatelessWidget {
  const FlowchartPropertiesPanel({super.key, required this.controller, this.strings = const FlowchartStrings()});

  final FlowchartController controller;
  final FlowchartStrings strings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final node = c.singleSelectedNode;
        final edge = c.singleSelectedEdge;
        final groups = c.selectedGroupIds;
        final List<Widget> body;
        if (node != null) {
          body = _node(context, node);
        } else if (edge != null) {
          body = _edge(context, edge);
        } else if (groups.length == 1 && c.selectedNodeIds.isEmpty && c.selectedEdgeIds.isEmpty) {
          final g = c.document.groups[groups.first]!;
          body = [
            CommitTextField(key: ValueKey('g-title-${g.id}'), label: strings.title, value: g.title, onCommit: (v) => c.apply(fe.PutGroup(g.copyWith(title: v)))),
          ];
        } else if (c.selectedNodeIds.length > 1) {
          body = [Text(strings.manySelected), const SizedBox(height: 8), _swatches(context, strings.fillColor, null, (hex) => _fillMany(hex))];
        } else {
          body = [
            Text(strings.nothingSelected, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            CommitTextField(key: const ValueKey('doc-title'), label: strings.title, value: c.document.title, onCommit: (v) => c.apply(fe.SetMeta(title: v))),
          ];
        }
        return Semantics(
          container: true,
          label: strings.properties,
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Text(strings.properties, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            ...body,
          ]),
        );
      },
    );
  }

  void _fillMany(String? hex) {
    final ids = controller.selectedNodeIds.toList()..sort();
    controller.apply(fe.Batch('Fill', [
      for (final id in ids)
        fe.PutNode(controller.document.nodes[id]!.copyWith(style: controller.document.nodes[id]!.style.copyWith(fill: hex, textColor: hex == null ? null : '#212121'))),
    ]));
  }

  List<Widget> _node(BuildContext context, fe.FlowNode n) {
    final c = controller;
    final types = [for (final d in c.registry.types) d.id];
    if (!types.contains(n.type)) types.add(n.type);
    final shapes = c.registry.shapes.toList();
    if (n.shape != null && !shapes.contains(n.shape)) shapes.add(n.shape!);
    return [
      CommitTextField(key: ValueKey('n-text-${n.id}'), label: strings.text, value: n.text, maxLines: 4, onCommit: (v) => c.updateNode(n.id, (x) => x.copyWith(text: v))),
      const SizedBox(height: 12),
      _dropdown<String>(strings.type, n.type, types, (v) => c.updateNode(n.id, (x) => x.copyWith(type: v)), (t) => strings.nodeType(t), const ValueKey('prop-type')),
      const SizedBox(height: 12),
      _dropdown<String?>(strings.shape, n.shape, [null, ...shapes], (v) => c.updateNode(n.id, (x) => x.copyWith(shape: v)), (s) => s ?? '${c.registry.shapeOf(n)} (${strings.defaultColor})', const ValueKey('prop-shape')),
      const SizedBox(height: 12),
      _swatches(context, strings.fillColor, n.style.fill, (hex) => c.updateNode(n.id, (x) => x.copyWith(style: x.style.copyWith(fill: hex, textColor: hex == null ? null : '#212121')))),
      const SizedBox(height: 12),
      CommitTextField(key: ValueKey('n-note-${n.id}'), label: strings.note, value: n.note, maxLines: 4, onCommit: (v) => c.updateNode(n.id, (x) => x.copyWith(note: v))),
    ];
  }

  List<Widget> _edge(BuildContext context, fe.FlowEdge e) {
    final c = controller;
    String? blank(String v) => v.isEmpty ? null : v;
    return [
      CommitTextField(key: ValueKey('e-label-${e.id}'), label: strings.label, value: e.label ?? '', onCommit: (v) => c.updateEdge(e.id, (x) => x.copyWith(label: blank(v)))),
      const SizedBox(height: 12),
      CommitTextField(key: ValueKey('e-cond-${e.id}'), label: strings.condition, value: e.condition ?? '', onCommit: (v) => c.updateEdge(e.id, (x) => x.copyWith(condition: blank(v)))),
      const SizedBox(height: 12),
      _dropdown<fe.RouteMode>(strings.route, e.route, fe.RouteMode.values, (v) => c.updateEdge(e.id, (x) => x.copyWith(route: v)), (v) => v.name, const ValueKey('prop-route')),
      const SizedBox(height: 12),
      _dropdown<fe.EdgeDirection>(strings.direction, e.direction, fe.EdgeDirection.values, (v) => c.updateEdge(e.id, (x) => x.copyWith(direction: v)), (v) => v.name, const ValueKey('prop-direction')),
      const SizedBox(height: 12),
      _dropdown<fe.LineDash>(strings.lineStyle, e.style.dash, fe.LineDash.values, (v) => c.updateEdge(e.id, (x) => x.copyWith(style: x.style.copyWith(dash: v))), (v) => v.name, const ValueKey('prop-dash')),
    ];
  }

  Widget _dropdown<T>(String label, T value, List<T> items, ValueChanged<T> onChanged, String Function(T) name, Key key) {
    return DropdownButtonFormField<T>(
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
      items: [for (final i in items) DropdownMenuItem<T>(value: i, child: Text(name(i), overflow: TextOverflow.ellipsis))],
      onChanged: (v) {
        if (v is T) onChanged(v);
      },
    );
  }

  Widget _swatches(BuildContext context, String label, String? current, ValueChanged<String?> onPick) {
    Widget dot(String? hex) {
      final color = parseColor(hex);
      final selected = hex == current;
      return Semantics(
        button: true,
        selected: selected,
        label: '$label ${hex ?? strings.defaultColor}',
        child: InkResponse(
          key: ValueKey('swatch-${hex ?? 'none'}'),
          onTap: () => onPick(hex),
          radius: 24,
          child: Container(
            width: 36,
            height: 36,
            margin: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color ?? Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor, width: selected ? 3 : 1),
            ),
            child: color == null ? const Icon(Icons.block, size: 18) : null,
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: Theme.of(context).textTheme.labelMedium),
      Wrap(children: [dot(null), for (final s in flowchartSwatches) dot(s)]),
    ]);
  }
}

/// A text field that saves when it loses focus (and on Enter for a single
/// line), not on every keystroke, so one edit is one undo step.
class CommitTextField extends StatefulWidget {
  const CommitTextField({super.key, required this.label, required this.value, required this.onCommit, this.maxLines = 1});

  final String label;
  final String value;
  final int maxLines;
  final ValueChanged<String> onCommit;

  @override
  State<CommitTextField> createState() => _CommitTextFieldState();
}

class _CommitTextFieldState extends State<CommitTextField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  final FocusNode _f = FocusNode();

  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (!_f.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(CommitTextField old) {
    super.didUpdateWidget(old);
    // Follow outside changes (undo, selection) unless the user is typing.
    if (!_f.hasFocus && widget.value != _c.text) _c.text = widget.value;
  }

  void _commit() {
    if (_c.text != widget.value) widget.onCommit(_c.text);
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      focusNode: _f,
      minLines: 1,
      maxLines: widget.maxLines,
      decoration: InputDecoration(labelText: widget.label, border: const OutlineInputBorder(), isDense: true),
      onSubmitted: widget.maxLines == 1 ? (_) => _commit() : null,
    );
  }
}
