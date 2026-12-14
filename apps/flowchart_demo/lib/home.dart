import 'dart:async';

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flowchart_flutter/flowchart_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sample.dart';
import 'store.dart';

/// Width from which the palette and the properties panel sit beside the canvas.
const double wideLayoutBreakpoint = 960;

/// The demo editor: palette, canvas, toolbar and properties panel, with
/// save, open, export and a diagram check. It uses only the public API of
/// `flowchart_engine` and `flowchart_flutter`.
class DemoHome extends StatefulWidget {
  const DemoHome({super.key, required this.openStore, required this.themeMode, required this.onThemeMode, this.controller});

  final Future<FlowchartStore> Function() openStore;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeMode;

  /// For tests: a ready controller. Otherwise the sample diagram is shown.
  final FlowchartController? controller;

  @override
  State<DemoHome> createState() => _DemoHomeState();
}

class _DemoHomeState extends State<DemoHome> {
  late final FlowchartController _c = widget.controller ?? FlowchartController(document: sampleDocument());
  FlowchartStore? _store;
  late String _savedFingerprint = fe.contentFingerprint(_c.document);
  final fe.IdGenerator _ids = fe.RandomIdGenerator();

  fe.FlowchartDocument? _dirtyFor;
  bool _dirtyValue = false;

  /// Whether the document differs from what was saved. Computed only when the
  /// document object changes: pan and zoom notify the controller every frame,
  /// and encoding a 1,000-node document each frame cost about 20 ms on a phone.
  bool get _dirty {
    final d = _c.document;
    // During a drag the document changes every frame and certainly differs
    // from the saved one; the exact check runs once the gesture ends.
    if (_c.isGestureActive && !identical(d, _dirtyFor)) return true;
    if (!identical(d, _dirtyFor)) {
      _dirtyFor = d;
      _dirtyValue = fe.contentFingerprint(d) != _savedFingerprint;
    }
    return _dirtyValue;
  }

  @override
  void initState() {
    super.initState();
    unawaited(widget.openStore().then((s) {
      if (mounted) setState(() => _store = s);
    }));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text('The diagram has changes that were not saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
        ],
      ),
    );
    return ok ?? false;
  }

  void _loaded(fe.FlowchartDocument doc) {
    _c.load(doc);
    _savedFingerprint = fe.contentFingerprint(doc);
    _dirtyFor = null;
    setState(() {});
  }

  Future<void> _new() async {
    if (!await _confirmDiscard()) return;
    _loaded(blankDocument(_ids.next('fc_')));
  }

  Future<void> _sample() async {
    if (!await _confirmDiscard()) return;
    _loaded(sampleDocument(id: _ids.next('fc_')));
  }

  Future<void> _save() async {
    final store = _store;
    if (store == null) return;
    final doc = _c.document.copyWith(updatedAt: DateTime.now().toUtc());
    try {
      final f = await store.save(doc);
      _savedFingerprint = fe.contentFingerprint(doc);
      _dirtyFor = null;
      if (mounted) {
        setState(() {});
        _say('Saved to ${f.path}');
      }
    } on Object catch (e) {
      if (mounted) _say('Could not save: $e');
    }
  }

  Future<void> _open() async {
    final store = _store;
    if (store == null) return;
    final items = await store.list();
    if (!mounted) return;
    final picked = await showDialog<StoredFlowchart>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Open'),
        content: SizedBox(
          width: 420,
          child: items.isEmpty
              ? const Text('Nothing saved yet.')
              : ListView(shrinkWrap: true, children: [
                  for (final i in items)
                    ListTile(
                      key: ValueKey('open-${i.file.uri.pathSegments.last}'),
                      title: Text(i.title),
                      subtitle: Text(i.readable ? 'Changed ${i.modified.toLocal().toString().split('.').first}' : (i.problem ?? 'Cannot be opened')),
                      enabled: i.readable,
                      leading: Icon(i.readable ? Icons.account_tree_outlined : Icons.lock_outline),
                      onTap: i.readable ? () => Navigator.pop(c, i) : null,
                    ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
      ),
    );
    if (picked == null || !await _confirmDiscard()) return;
    final r = await store.read(picked.file);
    if (!mounted) return;
    switch (r) {
      case fe.Decoded(:final document):
        _loaded(document);
      case fe.Unsupported():
        _say('This file was written by a newer version and was not opened.');
      case fe.Malformed(:final problems):
        _say('Could not open: ${problems.first.message}');
    }
  }

  Future<void> _exportPng() async {
    final store = _store;
    if (store == null) return;
    try {
      final bytes = await renderFlowchartPng(_c.document, registry: _c.registry, shapes: _c.shapes, scale: 2);
      final f = await store.saveExport(bytes, _c.document.title);
      if (mounted) _say('Exported to ${f.path}');
    } on Object catch (e) {
      if (mounted) _say('Could not export: $e');
    }
  }

  Future<void> _copyJson() async {
    await Clipboard.setData(ClipboardData(text: fe.encodeFlowchartPretty(_c.document)));
    if (mounted) _say('Copied as JSON');
  }

  Future<void> _pasteJson() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      _say('The clipboard has no text');
      return;
    }
    final r = fe.decodeFlowchart(text);
    switch (r) {
      case fe.Decoded(:final document):
        if (await _confirmDiscard()) _loaded(document);
      case fe.Unsupported(:final formatVersion):
        _say('That JSON uses format version $formatVersion, which this app cannot read.');
      case fe.Malformed(:final problems):
        _say('Not a flowchart: ${problems.first.message}');
    }
  }

  Future<void> _check() async {
    final findings = fe.validateFlowchart(_c.document, registry: _c.registry, profile: fe.DiagramProfile.process);
    final picked = await showDialog<fe.Diagnostic>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Diagram check'),
        content: SizedBox(
          width: 460,
          child: findings.isEmpty
              ? const Text('No problems found.')
              : ListView(shrinkWrap: true, children: [
                  for (final d in findings)
                    ListTile(
                      key: ValueKey('finding-${d.id}'),
                      leading: Icon(switch (d.severity) {
                        fe.Severity.error => Icons.error_outline,
                        fe.Severity.warning => Icons.warning_amber_outlined,
                        fe.Severity.info => Icons.info_outline,
                      }),
                      title: Text(d.message),
                      subtitle: Text('${d.ruleId} · ${d.severity.name}'),
                      onTap: () => Navigator.pop(c, d),
                    ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
      ),
    );
    if (picked == null) return;
    if (picked.nodeIds.isNotEmpty) {
      _c.selectNodes(picked.nodeIds);
      _c.centerOnSelection();
    } else if (picked.edgeIds.isNotEmpty) {
      _c.selectEdges(picked.edgeIds);
      final p = _c.routeOf(picked.edgeIds.first);
      if (p != null) _c.centerOn(p.bounds.rect);
    }
  }

  void _sheet(String title, Widget child) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SizedBox(height: MediaQuery.sizeOf(c).height * 0.6, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= wideLayoutBreakpoint;
      return ListenableBuilder(
        listenable: _c,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: Text('${_c.document.title.isEmpty ? 'Untitled' : _c.document.title}${_dirty ? ' •' : ''}', overflow: TextOverflow.ellipsis),
            actions: [
              if (wide) ...[
                IconButton(key: const ValueKey('act-new'), tooltip: 'New', icon: const Icon(Icons.note_add_outlined), onPressed: _new),
                IconButton(key: const ValueKey('act-open'), tooltip: 'Open', icon: const Icon(Icons.folder_open_outlined), onPressed: _open),
              ],
              IconButton(key: const ValueKey('act-save'), tooltip: 'Save', icon: const Icon(Icons.save_outlined), onPressed: _store == null ? null : _save),
              if (wide) ...[
                IconButton(key: const ValueKey('act-export'), tooltip: 'Export PNG', icon: const Icon(Icons.image_outlined), onPressed: _exportPng),
                IconButton(key: const ValueKey('act-check'), tooltip: 'Check diagram', icon: const Icon(Icons.rule), onPressed: _check),
              ],
              PopupMenuButton<String>(
                key: const ValueKey('act-more'),
                tooltip: 'More',
                onSelected: (v) {
                  switch (v) {
                    case 'new':
                      unawaited(_new());
                    case 'open':
                      unawaited(_open());
                    case 'export':
                      unawaited(_exportPng());
                    case 'check':
                      unawaited(_check());
                    case 'sample':
                      unawaited(_sample());
                    case 'copy':
                      unawaited(_copyJson());
                    case 'paste':
                      unawaited(_pasteJson());
                    case 'theme':
                      widget.onThemeMode(Theme.of(context).brightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
                  }
                },
                itemBuilder: (_) => [
                  if (!wide) const PopupMenuItem(value: 'new', child: Text('New')),
                  if (!wide) const PopupMenuItem(value: 'open', child: Text('Open')),
                  if (!wide) const PopupMenuItem(value: 'export', child: Text('Export PNG')),
                  if (!wide) const PopupMenuItem(value: 'check', child: Text('Check diagram')),
                  const PopupMenuItem(value: 'sample', child: Text('Load sample')),
                  const PopupMenuItem(value: 'copy', child: Text('Copy as JSON')),
                  const PopupMenuItem(value: 'paste', child: Text('Paste JSON')),
                  const PopupMenuItem(value: 'theme', child: Text('Light / dark')),
                ],
              ),
            ],
          ),
          body: wide
              ? Row(children: [
                  SizedBox(width: 230, child: FlowchartPalette(controller: _c)),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Column(children: [
                      Align(alignment: Alignment.centerLeft, child: FlowchartToolbar(controller: _c)),
                      const Divider(height: 1),
                      Expanded(child: FlowchartCanvas(controller: _c)),
                    ]),
                  ),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 290, child: FlowchartPropertiesPanel(controller: _c)),
                ])
              : FlowchartCanvas(controller: _c),
          bottomNavigationBar: wide
              ? null
              : SafeArea(
                  child: Row(children: [
                    Expanded(child: FlowchartToolbar(controller: _c, compact: true)),
                    IconButton(key: const ValueKey('sheet-shapes'), tooltip: 'Shapes', icon: const Icon(Icons.category_outlined), onPressed: () => _sheet('Shapes', FlowchartPalette(controller: _c, columns: 3))),
                    IconButton(key: const ValueKey('sheet-props'), tooltip: 'Properties', icon: const Icon(Icons.tune), onPressed: () => _sheet('Properties', FlowchartPropertiesPanel(controller: _c))),
                  ]),
                ),
        ),
      );
    });
  }
}
