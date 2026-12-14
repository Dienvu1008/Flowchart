import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';

import 'controller.dart';
import 'convert.dart';
import 'icons.dart';
import 'strings.dart';

/// Fill colors offered by the panel. Pastel on purpose: the dark text stays
/// readable.
const List<String> flowchartSwatches = ['#FFCDD2', '#FFE0B2', '#FFF9C4', '#C8E6C9', '#B3E5FC', '#D1C4E9', '#F8BBD0', '#CFD8DC'];

/// Text and line colors offered by the panel: strong enough on light fills.
const List<String> flowchartInkSwatches = ['#212121', '#C62828', '#EF6C00', '#2E7D32', '#1565C0', '#6A1B9A', '#00838F', '#757575'];

/// Edits the selected item: a node's text, look and note; an edge's label,
/// condition, connector and line; a group's title and color; a lane's title,
/// width, color and place; or, with nothing selected, the document title,
/// its checks profile and its swimlanes. Every change is one undoable
/// operation through the controller.
class FlowchartPropertiesPanel extends StatelessWidget {
  const FlowchartPropertiesPanel({super.key, required this.controller, this.strings = const FlowchartStrings(), this.icons = flowchartIcons});

  final FlowchartController controller;
  final FlowchartStrings strings;
  final Map<String, IconData> icons;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final node = c.singleSelectedNode;
        final edge = c.singleSelectedEdge;
        final lane = c.singleSelectedLane;
        final groups = c.selectedGroupIds;
        final List<Widget> body;
        if (node != null) {
          body = _node(context, node);
        } else if (edge != null) {
          body = _edge(context, edge);
        } else if (lane != null) {
          body = _lane(context, lane);
        } else if (groups.length == 1 && c.selectedNodeIds.isEmpty && c.selectedEdgeIds.isEmpty) {
          body = _group(context, c.document.groups[groups.first]!);
        } else if (c.selectedNodeIds.length > 1) {
          body = [Text(strings.manySelected), const SizedBox(height: 8), _swatches(context, strings.fillColor, flowchartSwatches, null, _fillMany, key: 'fill')];
        } else {
          body = _document(context);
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

  static const _gap = SizedBox(height: 12);

  /// Pastel fills get dark text so it stays readable in a dark theme too;
  /// clearing the fill removes that automatic color but keeps a chosen one.
  static String? _autoText(String? fill, String? current) {
    const auto = '#212121';
    if (fill == null) return current == auto ? null : current;
    return current ?? auto;
  }

  void _fillMany(String? hex) {
    final ids = controller.selectedNodeIds.toList()..sort();
    controller.apply(fe.Batch('Fill', [
      for (final id in ids)
        fe.PutNode(controller.document.nodes[id]!.copyWith(style: controller.document.nodes[id]!.style.copyWith(fill: hex, textColor: _autoText(hex, controller.document.nodes[id]!.style.textColor)))),
    ]));
  }

  // --------------------------------------------------------------- node

  List<Widget> _node(BuildContext context, fe.FlowNode n) {
    final c = controller;
    final types = [for (final d in c.registry.types) d.id];
    if (!types.contains(n.type)) types.add(n.type);
    final shapes = c.registry.shapes.toList();
    if (n.shape != null && !shapes.contains(n.shape)) shapes.add(n.shape!);
    void style(fe.BoxStyle Function(fe.BoxStyle) f) => c.updateNode(n.id, (x) => x.copyWith(style: f(x.style)));
    final isSub = c.registry.roleOf(n) == fe.NodeRole.subprocess || n.subflowId != null;
    return [
      CommitTextField(key: ValueKey('n-text-${n.id}'), label: strings.text, value: n.text, maxLines: 4, onCommit: (v) => c.updateNode(n.id, (x) => x.copyWith(text: v))),
      _gap,
      _dropdown<String>(strings.type, n.type, types, (v) => c.updateNode(n.id, (x) => x.copyWith(type: v)), (t) => strings.nodeType(t), const ValueKey('prop-type')),
      _gap,
      _dropdown<String?>(strings.shape, n.shape, [null, ...shapes], (v) => c.updateNode(n.id, (x) => x.copyWith(shape: v)), (s) => s ?? '${c.registry.shapeOf(n)} (${strings.defaultColor})', const ValueKey('prop-shape')),
      if (isSub) ...[
        _gap,
        OutlinedButton.icon(
          key: const ValueKey('prop-subflow'),
          icon: const Icon(Icons.open_in_new),
          label: Text(n.subflowId == null ? strings.createSubprocess : strings.openSubprocess),
          onPressed: c.onOpenSubflow == null ? null : () => c.requestOpenSubflow(n.id),
        ),
      ],
      _gap,
      _swatches(context, strings.fillColor, flowchartSwatches, n.style.fill, (hex) => style((s) => s.copyWith(fill: hex, textColor: _autoText(hex, s.textColor))), key: 'fill'),
      _gap,
      _swatches(context, strings.textColor, flowchartInkSwatches, n.style.textColor, (hex) => style((s) => s.copyWith(textColor: hex)), key: 'text'),
      _gap,
      _swatches(context, strings.lineColor, flowchartInkSwatches, n.style.stroke, (hex) => style((s) => s.copyWith(stroke: hex)), key: 'stroke'),
      _gap,
      Wrap(spacing: 8, children: [
        FilterChip(key: const ValueKey('prop-bold'), label: Text(strings.bold), selected: n.style.bold, onSelected: (v) => style((s) => s.copyWith(bold: v))),
        FilterChip(key: const ValueKey('prop-italic'), label: Text(strings.italic), selected: n.style.italic, onSelected: (v) => style((s) => s.copyWith(italic: v))),
      ]),
      _gap,
      _slider(strings.fontSize, n.style.fontSize ?? 14, 10, 32, (v) => style((s) => s.copyWith(fontSize: v)), const ValueKey('prop-font-size')),
      _gap,
      _iconPicker(context, n),
      _gap,
      CommitTextField(
        key: ValueKey('n-tags-${n.id}'),
        label: strings.tags,
        value: n.tags.join(', '),
        onCommit: (v) {
          final tags = {for (final t in v.split(',')) if (t.trim().isNotEmpty) t.trim()}.toList();
          c.updateNode(n.id, (x) => x.copyWith(tags: tags));
        },
      ),
      _gap,
      CommitTextField(key: ValueKey('n-note-${n.id}'), label: strings.note, value: n.note, maxLines: 4, onCommit: (v) => c.updateNode(n.id, (x) => x.copyWith(note: v))),
    ];
  }

  Widget _iconPicker(BuildContext context, fe.FlowNode n) {
    final names = icons.keys.toList();
    final current = n.style.icon;
    return DropdownButtonFormField<String?>(
      key: const ValueKey('prop-icon'),
      initialValue: names.contains(current) ? current : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: strings.icon, border: const OutlineInputBorder(), isDense: true),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(strings.defaultColor)),
        for (final name in names) DropdownMenuItem<String?>(value: name, child: Row(children: [Icon(icons[name], size: 18), const SizedBox(width: 8), Text(name)])),
      ],
      onChanged: (v) => controller.updateNode(n.id, (x) => x.copyWith(style: x.style.copyWith(icon: v))),
    );
  }

  // --------------------------------------------------------------- edge

  List<Widget> _edge(BuildContext context, fe.FlowEdge e) {
    final c = controller;
    String? blank(String v) => v.isEmpty ? null : v;
    return [
      CommitTextField(key: ValueKey('e-label-${e.id}'), label: strings.label, value: e.label ?? '', onCommit: (v) => c.updateEdge(e.id, (x) => x.copyWith(label: blank(v)))),
      _gap,
      CommitTextField(key: ValueKey('e-cond-${e.id}'), label: strings.condition, value: e.condition ?? '', onCommit: (v) => c.updateEdge(e.id, (x) => x.copyWith(condition: blank(v)))),
      _gap,
      _dropdown<fe.RouteMode>(strings.route, e.route, fe.RouteMode.values, (v) => c.updateEdge(e.id, (x) => x.copyWith(route: v)), (v) => v.name, const ValueKey('prop-route')),
      _gap,
      _dropdown<fe.EdgeDirection>(strings.direction, e.direction, fe.EdgeDirection.values, (v) => c.updateEdge(e.id, (x) => x.copyWith(direction: v)), (v) => v.name, const ValueKey('prop-direction')),
      _gap,
      _dropdown<fe.LineDash>(strings.lineStyle, e.style.dash, fe.LineDash.values, (v) => c.updateEdge(e.id, (x) => x.copyWith(style: x.style.copyWith(dash: v))), (v) => v.name, const ValueKey('prop-dash')),
      _gap,
      _swatches(context, strings.lineColor, flowchartInkSwatches, e.style.stroke, (hex) => c.updateEdge(e.id, (x) => x.copyWith(style: x.style.copyWith(stroke: hex))), key: 'edge-stroke'),
      _gap,
      _slider(strings.lineWidth, e.style.width ?? 1.5, 1, 6, (v) => c.updateEdge(e.id, (x) => x.copyWith(style: x.style.copyWith(width: v))), const ValueKey('prop-line-width')),
      _gap,
      Row(children: [
        Expanded(child: Text('${strings.waypoints}: ${e.waypoints.length}')),
        TextButton.icon(
          key: const ValueKey('prop-reset-route'),
          icon: const Icon(Icons.restart_alt),
          label: Text(strings.resetRoute),
          onPressed: e.waypoints.isEmpty ? null : () => c.updateEdge(e.id, (x) => x.copyWith(waypoints: const [])),
        ),
      ]),
    ];
  }

  // -------------------------------------------------------------- group

  List<Widget> _group(BuildContext context, fe.FlowGroup g) {
    final c = controller;
    return [
      CommitTextField(key: ValueKey('g-title-${g.id}'), label: strings.title, value: g.title, onCommit: (v) => c.apply(fe.PutGroup(g.copyWith(title: v)))),
      _gap,
      _swatches(context, strings.fillColor, flowchartSwatches, g.style.fill, (hex) => c.apply(fe.PutGroup(c.document.groups[g.id]!.copyWith(style: c.document.groups[g.id]!.style.copyWith(fill: hex)))), key: 'group-fill'),
    ];
  }

  // --------------------------------------------------------------- lane

  List<Widget> _lane(BuildContext context, fe.FlowLane l) {
    final c = controller;
    final lanes = c.document.lanesSorted;
    final index = lanes.indexWhere((x) => x.id == l.id);
    fe.FlowLane current() => c.document.lanes[l.id]!;
    return [
      CommitTextField(key: ValueKey('l-title-${l.id}'), label: strings.title, value: l.title, onCommit: (v) => c.apply(fe.PutLane(current().copyWith(title: v)))),
      _gap,
      _slider(strings.laneSize, l.size, 80, 800, (v) => c.apply(fe.PutLane(current().copyWith(size: v.roundToDouble()))), const ValueKey('prop-lane-size')),
      _gap,
      _swatches(context, strings.fillColor, flowchartSwatches, l.style.fill, (hex) => c.apply(fe.PutLane(current().copyWith(style: current().style.copyWith(fill: hex)))), key: 'lane-fill'),
      _gap,
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          key: const ValueKey('prop-lane-up'),
          icon: const Icon(Icons.arrow_upward),
          label: Text(strings.moveEarlier),
          onPressed: index <= 0 ? null : () => c.apply(c.commands.moveLane(c.document, l.id, index - 1)),
        ),
        OutlinedButton.icon(
          key: const ValueKey('prop-lane-down'),
          icon: const Icon(Icons.arrow_downward),
          label: Text(strings.moveLater),
          onPressed: index >= lanes.length - 1 ? null : () => c.apply(c.commands.moveLane(c.document, l.id, index + 1)),
        ),
        OutlinedButton.icon(
          key: const ValueKey('prop-lane-delete'),
          icon: const Icon(Icons.delete_outline),
          label: Text(strings.deleteLane),
          onPressed: c.deleteSelection,
        ),
      ]),
    ];
  }

  // ----------------------------------------------------------- document

  List<Widget> _document(BuildContext context) {
    final c = controller;
    final d = c.document;
    final lanes = d.lanesSorted;
    final orientation = lanes.isEmpty ? fe.LaneOrientation.horizontal : lanes.first.orientation;
    return [
      Text(strings.nothingSelected, style: Theme.of(context).textTheme.bodySmall),
      _gap,
      CommitTextField(key: const ValueKey('doc-title'), label: strings.title, value: d.title, onCommit: (v) => c.apply(fe.SetMeta(title: v))),
      _gap,
      _dropdown<String>(strings.profile, fe.DiagramProfile.builtIn.containsKey(d.settings.profile) ? d.settings.profile : 'basic', fe.DiagramProfile.builtIn.keys.toList(),
          (v) => c.apply(fe.SetSettings(c.document.settings.copyWith(profile: v))), (p) => strings.profiles[p] ?? p, const ValueKey('prop-profile')),
      _gap,
      Text(strings.lanes, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      _dropdown<fe.LaneOrientation>(strings.laneOrientation, orientation, fe.LaneOrientation.values, (v) {
        c.apply(fe.Batch('Lane direction', [for (final l in c.document.lanesSorted) fe.PutLane(l.copyWith(orientation: v))]));
        c.laneOrientationForNew = v;
      }, (o) => o == fe.LaneOrientation.horizontal ? strings.laneRows : strings.laneColumns, const ValueKey('prop-lane-orientation')),
      const SizedBox(height: 8),
      for (final l in lanes)
        ListTile(
          key: ValueKey('lane-row-${l.id}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.view_stream_outlined),
          title: Text(l.title.isEmpty ? l.id : l.title),
          onTap: () => c.selectLanes([l.id]),
        ),
      OutlinedButton.icon(
        key: const ValueKey('prop-add-lane'),
        icon: const Icon(Icons.add),
        label: Text(strings.addLane),
        onPressed: () => c.addLane('${strings.lanes.split(' ').first} ${lanes.length + 1}'),
      ),
    ];
  }

  // ------------------------------------------------------------ widgets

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

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onCommit, Key key) => _CommitSlider(key: key, label: label, value: value.clamp(min, max), min: min, max: max, onCommit: onCommit);

  Widget _swatches(BuildContext context, String label, List<String> colors, String? current, ValueChanged<String?> onPick, {required String key}) {
    Widget dot(String? hex) {
      final color = parseColor(hex);
      final selected = hex == current;
      return Semantics(
        button: true,
        selected: selected,
        label: '$label ${hex ?? strings.defaultColor}',
        child: InkResponse(
          key: ValueKey(key == 'fill' ? 'swatch-${hex ?? 'none'}' : 'swatch-$key-${hex ?? 'none'}'),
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
      Wrap(children: [dot(null), for (final s in colors) dot(s)]),
    ]);
  }
}

/// A slider that changes the document once, when the thumb is released.
class _CommitSlider extends StatefulWidget {
  const _CommitSlider({super.key, required this.label, required this.value, required this.min, required this.max, required this.onCommit});
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onCommit;

  @override
  State<_CommitSlider> createState() => _CommitSliderState();
}

class _CommitSliderState extends State<_CommitSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final v = _dragging ?? widget.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${widget.label}: ${v.round()}', style: Theme.of(context).textTheme.labelMedium),
      Slider(
        value: v,
        min: widget.min,
        max: widget.max,
        onChanged: (x) => setState(() => _dragging = x),
        onChangeEnd: (x) {
          setState(() => _dragging = null);
          if (x != widget.value) widget.onCommit(x);
        },
      ),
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
