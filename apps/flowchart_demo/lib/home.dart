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
/// save, open, templates, export, search, the diagram check, a mini-map and
/// subprocess navigation. It uses only the public API of `flowchart_engine`
/// and `flowchart_flutter`.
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

/// A diagram left open while its subprocess is shown.
class _Parent {
  _Parent(this.document, this.savedFingerprint, this.view);
  final fe.FlowchartDocument document;
  final String savedFingerprint;
  final ViewTransform view;
}

class _DemoHomeState extends State<DemoHome> {
  late final FlowchartController _c = widget.controller ?? FlowchartController(document: sampleDocument());
  FlowchartStore? _store;
  late String _savedFingerprint = fe.contentFingerprint(_c.document);
  final fe.IdGenerator _ids = fe.RandomIdGenerator();
  final fe.TemplateLibrary _templates = fe.TemplateLibrary.builtIn();
  final List<_Parent> _parents = [];

  /// Subprocess documents opened in this session, by id, with their last state.
  final Map<String, fe.FlowchartDocument> _open = {};
  bool _searching = false;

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
    _c.onOpenSubflow = (id) => unawaited(_openSubflow(id));
    _c.isSubflowEmpty = (id) => _open[id]?.nodes.isEmpty;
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

  void _loaded(fe.FlowchartDocument doc, {String? savedFingerprint}) {
    _c.load(doc);
    _savedFingerprint = savedFingerprint ?? fe.contentFingerprint(doc);
    _dirtyFor = null;
    setState(() {});
  }

  /// Opening another top-level diagram leaves any subprocess navigation.
  void _loadTop(fe.FlowchartDocument doc) {
    _parents.clear();
    _open.clear();
    _loaded(doc);
  }

  Future<void> _new() async {
    if (!await _confirmDiscard()) return;
    _loadTop(blankDocument(_ids.next('fc_')));
  }

  Future<void> _sample() async {
    if (!await _confirmDiscard()) return;
    _loadTop(sampleDocument(id: _ids.next('fc_')));
  }

  Future<void> _fromTemplate() async {
    final picked = await showDialog<fe.FlowchartTemplate>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('New from template'),
        content: SizedBox(
          width: 460,
          child: ListView(shrinkWrap: true, children: [
            for (final t in _templates.templates)
              ListTile(
                key: ValueKey('template-${t.info.id}'),
                leading: const Icon(Icons.account_tree_outlined),
                title: Text(t.info.title),
                subtitle: Text('${t.info.category} · ${t.info.description}'),
                onTap: () => Navigator.pop(c, t),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
      ),
    );
    if (picked == null || !await _confirmDiscard()) return;
    _loadTop(picked.instantiate(documentId: _ids.next('fc_'), now: DateTime.now().toUtc()));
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

  Future<void> _open_() async {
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
        _loadTop(document);
      case fe.Unsupported():
        _say('This file was written by a newer version and was not opened.');
      case fe.Malformed(:final problems):
        _say('Could not open: ${problems.first.message}');
    }
  }

  // ------------------------------------------------------- subprocesses

  /// Opens the flowchart a subprocess step stands for, creating it (linked
  /// to the step) when it has none. The parent stays open in memory; Back
  /// returns to it with its edits.
  Future<void> _openSubflow(String nodeId) async {
    final node = _c.document.nodes[nodeId];
    if (node == null) return;
    var targetId = node.subflowId;
    fe.FlowchartDocument? target;
    if (targetId == null) {
      targetId = _ids.next('fc_');
      _c.updateNode(nodeId, (n) => n.copyWith(subflowId: targetId));
      final now = DateTime.now().toUtc();
      target = fe.FlowchartDocument(id: targetId, title: node.text.trim().isEmpty ? 'Subprocess' : node.text.trim(), createdAt: now, nodes: [
        fe.FlowNode(id: 'start', type: 'start', text: 'Start', position: const fe.Point(0, 0), size: const fe.Size(120, 60)),
        fe.FlowNode(id: 'end', type: 'end', text: 'End', position: const fe.Point(0, 200), size: const fe.Size(120, 60)),
      ], edges: [
        fe.FlowEdge(id: 'e1', sourceId: 'start', targetId: 'end'),
      ]);
    } else {
      target = _open[targetId];
      final store = _store;
      if (target == null && store != null) {
        final f = store.fileFor(targetId);
        if (await f.exists()) {
          final r = await store.read(f);
          if (r is fe.Decoded) target = r.document;
        }
      }
      if (target == null) {
        if (mounted) _say('The linked flowchart was not found.');
        return;
      }
    }
    if (!mounted) return;
    _parents.add(_Parent(_c.document, _savedFingerprint, _c.view));
    _open[_c.document.id] = _c.document;
    _loaded(target, savedFingerprint: '');
  }

  void _back() {
    if (_parents.isEmpty) return;
    _open[_c.document.id] = _c.document;
    final p = _parents.removeLast();
    _c.load(p.document, fit: false);
    _c.view = p.view;
    _savedFingerprint = p.savedFingerprint;
    _dirtyFor = null;
    setState(() {});
  }

  // ------------------------------------------------------------- other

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
        if (await _confirmDiscard()) _loadTop(document);
      case fe.Unsupported(:final formatVersion):
        _say('That JSON uses format version $formatVersion, which this app cannot read.');
      case fe.Malformed(:final problems):
        _say('Not a flowchart: ${problems.first.message}');
    }
  }

  Future<void> _check() async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Diagram check'),
        contentPadding: const EdgeInsets.only(top: 8),
        content: SizedBox(
          width: 480,
          height: 420,
          child: FlowchartDiagnosticsPanel(controller: _c, profile: fe.DiagramProfile.process, onSelected: () => Navigator.pop(c)),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
      ),
    );
  }

  void _sheet(String title, Widget child) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SizedBox(height: MediaQuery.sizeOf(c).height * 0.6, child: child),
    );
  }

  String get _title {
    final names = [for (final p in _parents) p.document.title.isEmpty ? 'Untitled' : p.document.title, _c.document.title.isEmpty ? 'Untitled' : _c.document.title];
    return names.join(' › ');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= wideLayoutBreakpoint;
      return ListenableBuilder(
        listenable: _c,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            leading: _parents.isEmpty ? null : IconButton(key: const ValueKey('act-back'), tooltip: 'Back to the parent process', icon: const Icon(Icons.arrow_back), onPressed: _back),
            title: Text('$_title${_dirty ? ' •' : ''}', overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(key: const ValueKey('act-search'), tooltip: 'Search', icon: Icon(_searching ? Icons.search_off : Icons.search), onPressed: () {
                setState(() => _searching = !_searching);
                if (!_searching) _c.clearSearch();
              }),
              if (wide) ...[
                IconButton(key: const ValueKey('act-new'), tooltip: 'New', icon: const Icon(Icons.note_add_outlined), onPressed: _new),
                IconButton(key: const ValueKey('act-template'), tooltip: 'New from template', icon: const Icon(Icons.dashboard_customize_outlined), onPressed: _fromTemplate),
                IconButton(key: const ValueKey('act-open'), tooltip: 'Open', icon: const Icon(Icons.folder_open_outlined), onPressed: _open_),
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
                    case 'template':
                      unawaited(_fromTemplate());
                    case 'open':
                      unawaited(_open_());
                    case 'export':
                      unawaited(_exportPng());
                    case 'check':
                      unawaited(_check());
                    case 'layout':
                      unawaited(showFlowchartLayoutSheet(context, _c));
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
                  if (!wide) const PopupMenuItem(value: 'template', child: Text('New from template')),
                  if (!wide) const PopupMenuItem(value: 'open', child: Text('Open')),
                  if (!wide) const PopupMenuItem(value: 'export', child: Text('Export PNG')),
                  if (!wide) const PopupMenuItem(value: 'check', child: Text('Check diagram')),
                  if (!wide) const PopupMenuItem(value: 'layout', child: Text('Auto layout')),
                  const PopupMenuItem(value: 'sample', child: Text('Load sample')),
                  const PopupMenuItem(value: 'copy', child: Text('Copy as JSON')),
                  const PopupMenuItem(value: 'paste', child: Text('Paste JSON')),
                  const PopupMenuItem(value: 'theme', child: Text('Light / dark')),
                ],
              ),
            ],
            bottom: _searching
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(60),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: FlowchartSearchBar(controller: _c, onClose: () => setState(() => _searching = false)),
                    ),
                  )
                : null,
          ),
          body: wide
              ? Row(children: [
                  SizedBox(width: 230, child: FlowchartPalette(controller: _c)),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Column(children: [
                      Align(alignment: Alignment.centerLeft, child: FlowchartToolbar(controller: _c)),
                      const Divider(height: 1),
                      Expanded(child: _canvasWithMap(showMap: true)),
                    ]),
                  ),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 290, child: FlowchartPropertiesPanel(controller: _c)),
                ])
              : _canvasWithMap(showMap: false),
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

  Widget _canvasWithMap({required bool showMap}) => Stack(children: [
        Positioned.fill(child: FlowchartCanvas(controller: _c)),
        if (showMap) Positioned(right: 12, bottom: 12, child: FlowchartMiniMap(controller: _c)),
      ]);
}
