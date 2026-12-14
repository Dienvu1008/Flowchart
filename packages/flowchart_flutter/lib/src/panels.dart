import 'dart:math' as math;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';

import 'controller.dart';
import 'convert.dart';
import 'strings.dart';
import 'theme.dart';

/// A search field with a type filter, a match count and previous/next
/// buttons. Matching items are highlighted on the canvas; the current one is
/// selected and brought into view.
class FlowchartSearchBar extends StatefulWidget {
  const FlowchartSearchBar({super.key, required this.controller, this.strings = const FlowchartStrings(), this.onClose});

  final FlowchartController controller;
  final FlowchartStrings strings;

  /// Shows a close button that clears the search and calls this.
  final VoidCallback? onClose;

  @override
  State<FlowchartSearchBar> createState() => _FlowchartSearchBarState();
}

class _FlowchartSearchBarState extends State<FlowchartSearchBar> {
  late final TextEditingController _text = TextEditingController(text: widget.controller.searchText);
  String? _type;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _run() => widget.controller.setSearch(_text.text, types: _type == null ? null : {_type!});

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = widget.strings;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final n = c.searchMatches.length;
        final i = c.searchIndex;
        final active = c.searchText.isNotEmpty || c.searchTypes != null;
        return Row(children: [
          Expanded(
            child: TextField(
              key: const ValueKey('search-field'),
              controller: _text,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: s.search, border: const OutlineInputBorder()),
              onChanged: (_) => _run(),
              onSubmitted: (_) => c.nextMatch(),
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<String?>(
            key: const ValueKey('search-type'),
            value: _type,
            hint: Text(s.allTypes),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(s.allTypes)),
              for (final d in c.registry.types) DropdownMenuItem<String?>(value: d.id, child: Text(s.nodeType(d.id))),
            ],
            onChanged: (v) {
              setState(() => _type = v);
              _run();
            },
          ),
          const SizedBox(width: 8),
          Text(!active ? '' : (n == 0 ? s.noMatches : '${i + 1}/$n'), key: const ValueKey('search-count')),
          IconButton(key: const ValueKey('search-prev'), tooltip: s.previous, icon: const Icon(Icons.keyboard_arrow_up), onPressed: n == 0 ? null : c.previousMatch),
          IconButton(key: const ValueKey('search-next'), tooltip: s.next, icon: const Icon(Icons.keyboard_arrow_down), onPressed: n == 0 ? null : c.nextMatch),
          if (widget.onClose != null)
            IconButton(
              key: const ValueKey('search-close'),
              tooltip: s.cancel,
              icon: const Icon(Icons.close),
              onPressed: () {
                _text.clear();
                setState(() => _type = null);
                c.clearSearch();
                widget.onClose!();
              },
            ),
        ]);
      },
    );
  }
}

/// The findings of the diagram checks: errors, warnings and hints. A tap
/// selects the items a finding names and brings them into view.
class FlowchartDiagnosticsPanel extends StatefulWidget {
  const FlowchartDiagnosticsPanel({super.key, required this.controller, this.strings = const FlowchartStrings(), this.profile, this.onSelected});

  final FlowchartController controller;
  final FlowchartStrings strings;

  /// Null: the profile named in the document settings.
  final fe.DiagramProfile? profile;

  /// Called after a finding was focused (for example to close a sheet).
  final VoidCallback? onSelected;

  @override
  State<FlowchartDiagnosticsPanel> createState() => _FlowchartDiagnosticsPanelState();
}

class _FlowchartDiagnosticsPanelState extends State<FlowchartDiagnosticsPanel> {
  final Set<fe.Severity> _shown = {...fe.Severity.values};

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = widget.strings;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final all = c.diagnostics(profile: widget.profile);
        final counts = {for (final v in fe.Severity.values) v: all.where((d) => d.severity == v).length};
        final list = [for (final d in all) if (_shown.contains(d.severity)) d];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Wrap(spacing: 8, children: [
              for (final v in fe.Severity.values)
                FilterChip(
                  key: ValueKey('diag-filter-${v.name}'),
                  avatar: Icon(_icon(v), size: 18),
                  label: Text('${counts[v]}'),
                  selected: _shown.contains(v),
                  onSelected: (on) => setState(() => on ? _shown.add(v) : _shown.remove(v)),
                ),
            ]),
          ),
          Expanded(
            child: all.isEmpty
                ? Center(child: Text(s.noProblems, key: const ValueKey('diag-none')))
                : ListView(children: [
                    for (final d in list)
                      ListTile(
                        key: ValueKey('diag-${d.id}'),
                        leading: Icon(_icon(d.severity), color: _color(context, d.severity)),
                        title: Text(d.message),
                        subtitle: Text(d.ruleId),
                        onTap: () {
                          c.focusDiagnostic(d);
                          widget.onSelected?.call();
                        },
                      ),
                  ]),
          ),
        ]);
      },
    );
  }

  static IconData _icon(fe.Severity v) => switch (v) {
        fe.Severity.error => Icons.error_outline,
        fe.Severity.warning => Icons.warning_amber_outlined,
        fe.Severity.info => Icons.info_outline,
      };

  static Color _color(BuildContext context, fe.Severity v) => switch (v) {
        fe.Severity.error => Theme.of(context).colorScheme.error,
        fe.Severity.warning => const Color(0xFFE65100),
        fe.Severity.info => Theme.of(context).colorScheme.primary,
      };
}

/// A small overview of the whole diagram with the visible area marked. Tap
/// or drag in it to move the view there.
class FlowchartMiniMap extends StatelessWidget {
  const FlowchartMiniMap({super.key, required this.controller, this.width = 180, this.height = 120, this.theme, this.strings = const FlowchartStrings()});

  final FlowchartController controller;
  final double width;
  final double height;
  final FlowchartThemeData? theme;
  final FlowchartStrings strings;

  /// The document area the map shows: content and the current view.
  static Rect worldOf(FlowchartController c) {
    final content = c.contentBounds();
    final visible = c.viewportSize.isEmpty ? null : c.visibleDocumentRect;
    final r = content == null ? (visible ?? const Rect.fromLTWH(0, 0, 100, 100)) : (visible == null ? content : content.expandToInclude(visible));
    return r.inflate(math.max(r.width, r.height) * 0.04 + 1);
  }

  /// Maps a point of the map (local pixels) to the document.
  static Offset toDocument(Rect world, Size map, Offset local) {
    final s = math.min(map.width / world.width, map.height / world.height);
    final ox = (map.width - world.width * s) / 2, oy = (map.height - world.height * s) / 2;
    return Offset(world.left + (local.dx - ox) / s, world.top + (local.dy - oy) / s);
  }

  @override
  Widget build(BuildContext context) {
    final th = theme ?? FlowchartThemeData.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final world = worldOf(controller);
        void go(Offset local) {
          if (controller.viewportSize.isEmpty) return;
          controller.view = controller.view.centeredOn(toDocument(world, Size(width, height), local), controller.viewportSize);
        }

        return Semantics(
          label: strings.miniMap,
          child: Material(
            elevation: 2,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            color: th.background,
            child: GestureDetector(
              key: const ValueKey('minimap'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => go(d.localPosition),
              onPanUpdate: (d) => go(d.localPosition),
              child: CustomPaint(size: Size(width, height), painter: _MiniMapPainter(controller, th, world)),
            ),
          ),
        );
      },
    );
  }
}

class _MiniMapPainter extends CustomPainter {
  _MiniMapPainter(this.c, this.theme, this.world);
  final FlowchartController c;
  final FlowchartThemeData theme;
  final Rect world;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / world.width, size.height / world.height);
    final ox = (size.width - world.width * s) / 2, oy = (size.height - world.height * s) / 2;
    canvas.save();
    canvas.translate(ox, oy);
    canvas.scale(s);
    canvas.translate(-world.left, -world.top);
    final fills = <Color, Path>{};
    for (final n in c.document.nodesSorted) {
      fills.putIfAbsent(parseColor(n.style.fill) ?? theme.nodeStroke.withValues(alpha: 0.55), Path.new).addRect(n.bounds.rect);
    }
    for (final e in fills.entries) {
      canvas.drawPath(e.value, Paint()..color = e.key);
    }
    if (!c.viewportSize.isEmpty) {
      final v = c.visibleDocumentRect;
      canvas.drawRect(v, Paint()..color = theme.selection.withValues(alpha: 0.12));
      canvas.drawRect(
          v,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 / s
            ..color = theme.selection);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter old) => true;
}
