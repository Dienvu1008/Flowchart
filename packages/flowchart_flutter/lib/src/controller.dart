import 'dart:math' as math;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'convert.dart';
import 'hit_test.dart';
import 'shapes.dart';
import 'view_transform.dart';

enum CanvasTool {
  /// Dragging empty canvas selects with a rectangle (mouse) or pans (touch).
  select,

  /// Dragging empty canvas always pans. Useful on touch screens.
  pan,
}

enum HandleKind { topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left }

/// A connection being dragged from a node or port.
class ConnectionDraft {
  ConnectionDraft({required this.sourceNodeId, this.sourcePortId, required this.pointer});

  final String sourceNodeId;
  final String? sourcePortId;

  /// Document position of the pointer.
  Offset pointer;
  String? targetNodeId;
  String? targetPortId;

  /// Whether releasing now would create a connection.
  bool get canConnect => targetNodeId != null;
}

/// State and commands of one flowchart editor.
///
/// It owns the [fe.FlowchartEditor] (document and history) and the view
/// state (zoom, pan, selection, tool, text editing, drafts). The document is
/// only changed through engine operations; view state is never written into
/// it. Widgets listen to this object and repaint.
class FlowchartController extends ChangeNotifier {
  FlowchartController({
    required fe.FlowchartDocument document,
    fe.NodeTypeRegistry? registry,
    fe.IdGenerator? ids,
    this.router = const fe.BasicRouter(),
    ShapeRegistry? shapes,
    ViewTransform view = const ViewTransform(),
  })  : registry = registry ?? fe.NodeTypeRegistry.builtIn(),
        shapes = shapes ?? ShapeRegistry.builtIn(),
        _view = view,
        _ids = ids ?? fe.RandomIdGenerator() {
    editor = fe.FlowchartEditor(document, context: fe.OpContext(this.registry));
    commands = fe.FlowCommands(this.registry, _ids);
  }

  final fe.NodeTypeRegistry registry;
  final fe.BasicRouter router;
  final ShapeRegistry shapes;
  final fe.IdGenerator _ids;
  late final fe.FlowchartEditor editor;
  late final fe.FlowCommands commands;

  // -------------------------------------------------------------- document

  fe.FlowchartDocument get document => editor.document;
  bool get canUndo => editor.canUndo;
  bool get canRedo => editor.canRedo;

  /// The reason the last rejected operation was rejected, for display.
  String? lastError;

  /// Applies an engine operation. Returns false (and sets [lastError]) when
  /// it was rejected or changed nothing.
  bool apply(fe.FlowOp op) {
    try {
      final changed = editor.apply(op);
      lastError = null;
      if (changed) _documentChanged();
      return changed;
    } on fe.OperationRejected catch (e) {
      lastError = e.reason;
      notifyListeners();
      return false;
    }
  }

  void undo() {
    if (editor.undo()) _documentChanged();
  }

  void redo() {
    if (editor.redo()) _documentChanged();
  }

  /// Replaces the document (for example after opening a file). History,
  /// selection and drafts are cleared; the view is kept unless [fit] is set.
  void load(fe.FlowchartDocument doc, {bool fit = true}) {
    cancelGesture();
    editor.reset(doc);
    _selNodes.clear();
    _selEdges.clear();
    _selGroups.clear();
    editingNodeId = null;
    _routes.clear();
    _routeDoc = null;
    if (fit) {
      fitToContent();
    } else {
      notifyListeners();
    }
  }

  void _documentChanged() {
    final d = document;
    _selNodes.removeWhere((id) => !d.nodes.containsKey(id));
    _selEdges.removeWhere((id) => !d.edges.containsKey(id));
    _selGroups.removeWhere((id) => !d.groups.containsKey(id));
    _selLanes.removeWhere((id) => !d.lanes.containsKey(id));
    if (editingNodeId != null && !d.nodes.containsKey(editingNodeId)) editingNodeId = null;
    if (editingEdgeId != null && !d.edges.containsKey(editingEdgeId)) editingEdgeId = null;
    notifyListeners();
  }

  // ------------------------------------------------------------- view state

  ViewTransform _view;
  ViewTransform get view => _view;
  set view(ViewTransform v) {
    if (v == _view) return;
    _view = v;
    notifyListeners();
  }

  /// Size of the canvas on screen, set by the canvas widget.
  Size viewportSize = Size.zero;

  CanvasTool tool = CanvasTool.select;
  bool snapToGrid = true;
  bool showGrid = true;

  void setTool(CanvasTool t) {
    if (tool == t) return;
    tool = t;
    notifyListeners();
  }

  void setSnapToGrid(bool v) {
    snapToGrid = v;
    notifyListeners();
  }

  void setShowGrid(bool v) {
    showGrid = v;
    notifyListeners();
  }

  void panBy(Offset screenDelta) => view = _view.panned(screenDelta);

  void zoomAt(Offset focalScreen, double factor) => view = _view.zoomedAt(focalScreen, _view.scale * factor);

  void zoomBy(double factor) => zoomAt(Offset(viewportSize.width / 2, viewportSize.height / 2), factor);

  void resetZoom() => view = _view.zoomedAt(Offset(viewportSize.width / 2, viewportSize.height / 2), 1);

  /// Document-space bounds of everything drawn, or null when empty.
  Rect? contentBounds() {
    final r = fe.Rect.union([
      for (final n in document.nodes.values) n.bounds,
      for (final g in document.groups.values) g.bounds,
    ]);
    return r?.rect;
  }

  /// Zooms and pans so the whole diagram is visible.
  void fitToContent({double padding = 48}) {
    final b = contentBounds();
    if (viewportSize.isEmpty) {
      notifyListeners();
      return;
    }
    view = b == null ? const ViewTransform().centeredOn(Offset.zero, viewportSize) : ViewTransform.fit(b, viewportSize, padding: padding);
  }

  /// Keeps the zoom and moves the view so [docRect] is centered.
  void centerOn(Rect docRect) => view = _view.centeredOn(docRect.center, viewportSize);

  void centerOnSelection() {
    final b = selectionBounds();
    if (b != null) centerOn(b);
  }

  void centerOnNode(String id) {
    final n = document.nodes[id];
    if (n != null) centerOn(n.bounds.rect);
  }

  /// The part of the document currently on screen.
  Rect get visibleDocumentRect => _view.toDocumentRect(Offset.zero & viewportSize);

  // -------------------------------------------------------------- selection

  final Set<String> _selNodes = {};
  final Set<String> _selEdges = {};
  final Set<String> _selGroups = {};
  final Set<String> _selLanes = {};

  Set<String> get selectedLaneIds => Set.unmodifiable(_selLanes);
  bool isLaneSelected(String id) => _selLanes.contains(id);

  /// The single selected lane, when exactly one lane and nothing else is selected.
  fe.FlowLane? get singleSelectedLane =>
      _selLanes.length == 1 && _selNodes.isEmpty && _selEdges.isEmpty && _selGroups.isEmpty ? document.lanes[_selLanes.first] : null;

  void selectLanes(Iterable<String> ids, {bool additive = false}) {
    if (!additive) _clearQuiet();
    _selLanes.addAll(ids.where(document.lanes.containsKey));
    notifyListeners();
  }

  Set<String> get selectedNodeIds => Set.unmodifiable(_selNodes);
  Set<String> get selectedEdgeIds => Set.unmodifiable(_selEdges);
  Set<String> get selectedGroupIds => Set.unmodifiable(_selGroups);

  bool get hasSelection => _selNodes.isNotEmpty || _selEdges.isNotEmpty || _selGroups.isNotEmpty || _selLanes.isNotEmpty;
  bool isNodeSelected(String id) => _selNodes.contains(id);
  bool isEdgeSelected(String id) => _selEdges.contains(id);
  bool isGroupSelected(String id) => _selGroups.contains(id);

  /// The single selected node, when exactly one node and nothing else is selected.
  fe.FlowNode? get singleSelectedNode => _selNodes.length == 1 && _selEdges.isEmpty && _selGroups.isEmpty ? document.nodes[_selNodes.first] : null;

  fe.FlowEdge? get singleSelectedEdge => _selEdges.length == 1 && _selNodes.isEmpty && _selGroups.isEmpty ? document.edges[_selEdges.first] : null;

  void clearSelection() {
    if (!hasSelection) return;
    _selNodes.clear();
    _selEdges.clear();
    _selGroups.clear();
    _selLanes.clear();
    notifyListeners();
  }

  void selectNodes(Iterable<String> ids, {bool additive = false}) {
    if (!additive) _clearQuiet();
    _selNodes.addAll(ids.where(document.nodes.containsKey));
    notifyListeners();
  }

  void selectEdges(Iterable<String> ids, {bool additive = false}) {
    if (!additive) _clearQuiet();
    _selEdges.addAll(ids.where(document.edges.containsKey));
    notifyListeners();
  }

  void selectGroups(Iterable<String> ids, {bool additive = false}) {
    if (!additive) _clearQuiet();
    _selGroups.addAll(ids.where(document.groups.containsKey));
    notifyListeners();
  }

  void toggleNode(String id) {
    if (!_selNodes.remove(id) && document.nodes.containsKey(id)) _selNodes.add(id);
    notifyListeners();
  }

  void toggleEdge(String id) {
    if (!_selEdges.remove(id) && document.edges.containsKey(id)) _selEdges.add(id);
    notifyListeners();
  }

  void toggleGroup(String id) {
    if (!_selGroups.remove(id) && document.groups.containsKey(id)) _selGroups.add(id);
    notifyListeners();
  }

  void _clearQuiet() {
    _selNodes.clear();
    _selEdges.clear();
    _selGroups.clear();
    _selLanes.clear();
  }

  void selectAll() {
    _clearQuiet();
    _selNodes.addAll(document.nodes.keys);
    _selEdges.addAll(document.edges.keys);
    notifyListeners();
  }

  /// Selects nodes whose box meets [docRect], and edges whose path does.
  void selectInRect(Rect docRect, {bool additive = false, Set<String> base = const {}}) {
    _clearQuiet();
    if (additive) _selNodes.addAll(base);
    for (final n in document.nodes.values) {
      if (n.bounds.rect.overlaps(docRect)) _selNodes.add(n.id);
    }
    notifyListeners();
  }

  /// Moves the selection to the next (or previous) node in reading order:
  /// top to bottom, then left to right. Starts from the first node.
  void selectNextNode({bool forward = true}) {
    final order = document.nodesSorted.toList()
      ..sort((a, b) {
        final c = a.position.y.compareTo(b.position.y);
        return c != 0 ? c : (a.position.x != b.position.x ? a.position.x.compareTo(b.position.x) : a.id.compareTo(b.id));
      });
    if (order.isEmpty) return;
    final current = _selNodes.length == 1 ? order.indexWhere((n) => n.id == _selNodes.first) : -1;
    final next = current < 0 ? (forward ? 0 : order.length - 1) : (current + (forward ? 1 : -1) + order.length) % order.length;
    selectNodes([order[next].id]);
    centerIfOffscreen(order[next].bounds.rect);
  }

  /// Pans just enough to bring [docRect] into view, if it is not.
  void centerIfOffscreen(Rect docRect) {
    if (viewportSize.isEmpty) return;
    if (!visibleDocumentRect.contains(docRect.center)) centerOn(docRect);
  }

  /// Union of the selected nodes' and groups' boxes.
  Rect? selectionBounds() => fe.Rect.union([
        for (final id in _selNodes) if (document.nodes[id] != null) document.nodes[id]!.bounds,
        for (final id in _selGroups) if (document.groups[id] != null) document.groups[id]!.bounds,
      ])?.rect;

  // ------------------------------------------------------------- hover

  Hit hover = const HitNone();

  void setHover(Hit h) {
    if (_sameHit(h, hover)) return;
    hover = h;
    notifyListeners();
  }

  bool _sameHit(Hit a, Hit b) => a.runtimeType == b.runtimeType && a.key == b.key;

  // -------------------------------------------------------------- routes

  /// Route `auto` and `orthogonal` connectors around other nodes. Off: every
  /// connector uses the simple router.
  bool avoidObstacles = true;

  final Map<String, _CachedRoute> _routes = {}; // simple routes
  final Map<String, _CachedRoute> _precise = {}; // obstacle-aware routes
  fe.FlowchartDocument? _routeDoc;
  fe.ObstacleIndex? _index;
  Map<String, (int, int)> _parallel = const {};

  /// Number of obstacle-aware routes computed so far (for tests and profiling).
  int preciseRoutesComputed = 0;

  void _ensureParallel() {
    final d = document;
    if (identical(_routeDoc, d)) return;
    final previous = _routeDoc;
    _routeDoc = d;
    _index = null;
    final groups = <String, List<String>>{};
    for (final e in d.edgesSorted) {
      final key = e.sourceId.compareTo(e.targetId) <= 0 ? '${e.sourceId}|${e.targetId}' : '${e.targetId}|${e.sourceId}';
      groups.putIfAbsent(key, () => []).add(e.id);
    }
    _parallel = {
      for (final g in groups.values)
        for (var i = 0; i < g.length; i++) g[i]: (i, g.length),
    };
    _routes.removeWhere((id, _) => !d.edges.containsKey(id));
    _precise.removeWhere((id, _) => !d.edges.containsKey(id));
    if (previous == null || _precise.isEmpty) return;
    // An obstacle-aware route depends on every node near it. Find the boxes
    // of nodes that appeared, moved, resized or disappeared, and drop the
    // routes that pass near them.
    final changed = <Rect>[];
    for (final n in d.nodes.values) {
      final old = previous.nodes[n.id];
      if (identical(old, n)) continue;
      if (old != null && old.bounds == n.bounds) continue;
      changed.add(n.bounds.rect);
      if (old != null) changed.add(old.bounds.rect);
    }
    for (final old in previous.nodes.values) {
      if (!d.nodes.containsKey(old.id)) changed.add(old.bounds.rect);
    }
    if (changed.isEmpty) return;
    if (changed.length > 200) {
      _precise.clear();
      return;
    }
    const reach = 48.0; // margin + stub: how close a node must be to matter
    _precise.removeWhere((_, c) {
      final b = c.bounds.inflate(reach);
      for (final r in changed) {
        if (b.overlaps(r)) return true;
      }
      return false;
    });
  }

  (fe.FlowEdge, fe.FlowNode, fe.FlowNode, (int, int))? _parts(String edgeId) {
    _ensureParallel();
    final e = document.edges[edgeId];
    if (e == null) return null;
    final s = document.nodes[e.sourceId], t = document.nodes[e.targetId];
    if (s == null || t == null) return null;
    return (e, s, t, _parallel[edgeId] ?? (0, 1));
  }

  /// The cheapest drawable route of an edge: the obstacle-aware route when it
  /// is already computed, else the simple one. Never starts a route search;
  /// used for hit tests, the zoomed-out overview and culling.
  fe.RoutedPath? quickRouteOf(String edgeId) {
    final parts = _parts(edgeId);
    if (parts == null) return null;
    final (e, s, t, par) = parts;
    final cached = _precise[edgeId];
    if (cached != null && !cached.provisional && cached.matches(e, s, t, par)) return cached.path;
    final c = _routes[edgeId];
    if (c != null && c.matches(e, s, t, par)) return c.path;
    final p = router.route(s, t, e, registry, parallelIndex: par.$1, parallelCount: par.$2);
    _routes[edgeId] = _CachedRoute(e, s, t, par, p);
    return p;
  }

  /// The drawn route of an edge, or null when an end node is missing.
  /// `auto` and `orthogonal` connectors go around other nodes. Results are
  /// cached; a route is recomputed when its edge, its ends, its parallel
  /// group or a node near it changed. During a drag or resize the simple
  /// route stands in and the full route is computed when the gesture ends.
  fe.RoutedPath? routeOf(String edgeId) {
    final parts = _parts(edgeId);
    if (parts == null) return null;
    final (e, s, t, par) = parts;
    if (!avoidObstacles || !fe.ObstacleRouter.avoids(e)) return quickRouteOf(edgeId);
    final cached = _precise[edgeId];
    final gesture = isMoving || isResizing;
    if (cached != null && cached.matches(e, s, t, par) && (!cached.provisional || gesture)) return cached.path;
    if (gesture) {
      final p = quickRouteOf(edgeId)!;
      _precise[edgeId] = _CachedRoute(e, s, t, par, p, provisional: true);
      return p;
    }
    final p = obstacleRouter.route(s, t, e, registry, _index ??= fe.ObstacleIndex(document), parallelIndex: par.$1, parallelCount: par.$2);
    preciseRoutesComputed++;
    _precise[edgeId] = _CachedRoute(e, s, t, par, p);
    return p;
  }

  /// The router used for obstacle-aware connectors.
  fe.ObstacleRouter get obstacleRouter => fe.ObstacleRouter(basic: router);

  // ------------------------------------------------------------- snapping

  double get grid => document.settings.grid;

  double _snap(double v) => snapToGrid && grid > 0 ? (v / grid).roundToDouble() * grid : v;

  Offset snapPoint(Offset p) => Offset(_snap(p.dx), _snap(p.dy));

  // --------------------------------------------------------------- editing

  /// Adds a node of semantic [type]. Without [at], it is placed at the
  /// center of the visible area. [at] is the node's center in document
  /// coordinates. The new node becomes the selection.
  String? addNode(String type, {Offset? at, String text = ''}) {
    final size = registry.defaultSizeOf(type);
    final center = at ?? (viewportSize.isEmpty ? Offset.zero : visibleDocumentRect.center);
    final topLeft = snapPoint(Offset(center.dx - size.width / 2, center.dy - size.height / 2));
    // A step placed in a lane's band belongs to that lane.
    final lane = document.lanes.isEmpty ? null : fe.laneAt(document, fe.Point(topLeft.dx + size.width / 2, topLeft.dy + size.height / 2));
    final r = commands.addNode(document, type, topLeft.point, text: text, laneId: lane);
    if (!apply(r.op)) return null;
    selectNodes([r.id]);
    return r.id;
  }

  // -------------------------------------------------------------- search

  String _searchText = '';
  Set<String>? _searchTypes;
  List<fe.SearchMatch> _matches = const [];
  fe.FlowchartDocument? _searchDoc;
  int _searchIndex = -1;

  String get searchText => _searchText;
  Set<String>? get searchTypes => _searchTypes;

  /// Matches of the current search, recomputed when the document changes.
  List<fe.SearchMatch> get searchMatches {
    if (!identical(_searchDoc, document)) {
      _searchDoc = document;
      _matches = _searchText.isEmpty && _searchTypes == null
          ? const []
          : _searchText.isEmpty
              ? [for (final id in fe.nodesOfType(document, _searchTypes!)) fe.SearchMatch(fe.SearchTarget.node, id, fe.SearchField.text, 0, 0)]
              : fe.searchFlowchart(document, fe.SearchQuery(_searchText, types: _searchTypes));
      if (_searchIndex >= _matches.length) _searchIndex = _matches.isEmpty ? -1 : _matches.length - 1;
    }
    return _matches;
  }

  /// Index of the current match, or -1.
  int get searchIndex {
    searchMatches;
    return _searchIndex;
  }

  fe.SearchMatch? get currentMatch => searchIndex < 0 ? null : searchMatches[_searchIndex];

  /// Ids of items with at least one match, by kind (for highlighting).
  Set<String> matchedIds(fe.SearchTarget target) => {for (final m in searchMatches) if (m.target == target) m.id};

  /// Searches for [text] (and/or nodes of [types]) and goes to the first match.
  void setSearch(String text, {Set<String>? types}) {
    _searchText = text;
    _searchTypes = types == null || types.isEmpty ? null : Set.of(types);
    _searchDoc = null;
    _searchIndex = searchMatches.isEmpty ? -1 : 0;
    _goToMatch();
    notifyListeners();
  }

  void clearSearch() => setSearch('');

  void nextMatch() => _stepMatch(1);
  void previousMatch() => _stepMatch(-1);

  void _stepMatch(int d) {
    final n = searchMatches.length;
    if (n == 0) return;
    // Several matches in one item (text and note) count as one stop.
    final current = currentMatch;
    var i = _searchIndex;
    do {
      i = (i + d + n) % n;
    } while (current != null && n > 1 && searchMatches[i].id == current.id && searchMatches[i].target == current.target && i != _searchIndex);
    _searchIndex = i;
    _goToMatch();
    notifyListeners();
  }

  void _goToMatch() {
    final m = currentMatch;
    if (m == null) return;
    switch (m.target) {
      case fe.SearchTarget.node:
        _clearQuiet();
        _selNodes.add(m.id);
        final n = document.nodes[m.id];
        if (n != null && !viewportSize.isEmpty) centerOn(n.bounds.rect);
      case fe.SearchTarget.edge:
        _clearQuiet();
        _selEdges.add(m.id);
        final p = quickRouteOf(m.id);
        if (p != null && !viewportSize.isEmpty) centerOn(p.bounds.rect);
      case fe.SearchTarget.group:
        _clearQuiet();
        _selGroups.add(m.id);
        final g = document.groups[m.id];
        if (g != null && !viewportSize.isEmpty) centerOn(g.bounds.rect);
      case fe.SearchTarget.lane:
        _clearQuiet();
        _selLanes.add(m.id);
    }
  }

  // --------------------------------------------------------------- trace

  /// Selects [nodeId] and everything flow reaches it from.
  void selectUpstream(String nodeId) => selectNodes({nodeId, ...fe.FlowGraph(document).upstream(nodeId)});

  /// Selects [nodeId] and everything flow reaches from it.
  void selectDownstream(String nodeId) => selectNodes({nodeId, ...fe.FlowGraph(document).downstream(nodeId)});

  /// Selects the connected part of the diagram that contains [nodeId].
  void selectConnected(String nodeId) {
    for (final c in fe.FlowGraph(document).weakComponents()) {
      if (c.contains(nodeId)) {
        selectNodes(c);
        return;
      }
    }
  }

  /// Selects the items a diagnostic points at and brings them into view.
  void focusDiagnostic(fe.Diagnostic d) {
    _clearQuiet();
    _selNodes.addAll(d.nodeIds.where(document.nodes.containsKey));
    _selEdges.addAll(d.edgeIds.where(document.edges.containsKey));
    _selGroups.addAll(d.groupIds.where(document.groups.containsKey));
    _selLanes.addAll(d.laneIds.where(document.lanes.containsKey));
    final boxes = <fe.Rect>[
      for (final id in _selNodes) document.nodes[id]!.bounds,
      for (final id in _selGroups) document.groups[id]!.bounds,
      for (final id in _selEdges)
        if (quickRouteOf(id) != null) quickRouteOf(id)!.bounds,
    ];
    final b = fe.Rect.union(boxes);
    if (b != null && !viewportSize.isEmpty) {
      final r = b.rect;
      // Zoom out if needed so everything named is visible.
      if (r.width * view.scale > viewportSize.width * 0.9 || r.height * view.scale > viewportSize.height * 0.9) {
        view = ViewTransform.fit(r, viewportSize, maxFitScale: view.scale);
      } else {
        centerOn(r);
      }
    }
    notifyListeners();
  }

  // ---------------------------------------------------------- diagnostics

  fe.FlowchartDocument? _diagDoc;
  fe.DiagramProfile? _diagProfile;
  List<fe.Diagnostic> _diag = const [];

  /// Tells whether a linked subprocess flowchart is empty (null: unknown).
  /// Provided by the host, which can read other documents; used by rule P008.
  bool? Function(String flowchartId)? isSubflowEmpty;

  /// Findings for the current document, computed once per document version.
  /// Uses the drawn routes for the crossing and length hints.
  List<fe.Diagnostic> diagnostics({fe.DiagramProfile? profile}) {
    if (identical(_diagDoc, document) && identical(_diagProfile, profile)) return _diag;
    _diagDoc = document;
    _diagProfile = profile;
    final routes = <String, fe.RoutedPath>{
      for (final e in document.edgesSorted)
        if (quickRouteOf(e.id) != null) e.id: quickRouteOf(e.id)!,
    };
    _diag = fe.validateFlowchart(document, registry: registry, profile: profile, routes: routes, isSubflowEmpty: isSubflowEmpty);
    return _diag;
  }

  // ----------------------------------------------------------- waypoints

  /// Places of the bend-point handles of [edgeId]: its waypoints, and the
  /// "add" handles in the middle of each stretch between them (from the
  /// source end through the waypoints to the target end). Empty when the
  /// edge has no route.
  ({List<Offset> points, List<Offset> adds}) waypointHandles(String edgeId) {
    final e = document.edges[edgeId];
    final p = routeOf(edgeId);
    if (e == null || p == null) return (points: const [], adds: const []);
    final pts = [for (final w in e.waypoints) w.offset];
    if (pts.isEmpty) {
      // A quarter from each end: the middle is where the label sits and where
      // a double tap edits it.
      final (a, _) = p.pointAt(0.25);
      final (b, _) = p.pointAt(0.75);
      return (points: const [], adds: [a.offset, b.offset]);
    }
    final anchors = [p.start.offset, ...pts, p.end.offset];
    return (points: pts, adds: [for (var i = 0; i + 1 < anchors.length; i++) (anchors[i] + anchors[i + 1]) / 2]);
  }

  String? _wpEdge;
  int _wpIndex = -1;

  bool get isDraggingWaypoint => _wpEdge != null;

  /// Starts dragging waypoint [index] of [edgeId], or, with [insertAt],
  /// inserts a new waypoint there first. One undo step until [endWaypointDrag].
  void beginWaypointDrag(String edgeId, {int? index, int? insertAt, Offset? at}) {
    final e = document.edges[edgeId];
    if (e == null || isDraggingWaypoint) return;
    editor.beginTransaction('Move bend point');
    _wpEdge = edgeId;
    if (insertAt != null) {
      final list = [...e.waypoints]..insert(insertAt.clamp(0, e.waypoints.length), (at ?? Offset.zero).point);
      apply(fe.PutEdge(e.copyWith(waypoints: list)));
      _wpIndex = insertAt.clamp(0, e.waypoints.length);
    } else {
      _wpIndex = index ?? 0;
    }
  }

  void dragWaypointTo(Offset docPoint) {
    final id = _wpEdge;
    if (id == null) return;
    final e = document.edges[id];
    if (e == null || _wpIndex < 0 || _wpIndex >= e.waypoints.length) return;
    final list = [...e.waypoints];
    list[_wpIndex] = snapPoint(docPoint).point;
    apply(fe.PutEdge(e.copyWith(waypoints: list)));
  }

  void endWaypointDrag() {
    if (_wpEdge == null) return;
    _wpEdge = null;
    _wpIndex = -1;
    editor.endTransaction();
    notifyListeners();
  }

  void removeWaypoint(String edgeId, int index) {
    final e = document.edges[edgeId];
    if (e == null || index < 0 || index >= e.waypoints.length) return;
    apply(fe.PutEdge(e.copyWith(waypoints: [...e.waypoints]..removeAt(index))));
  }

  // ----------------------------------------------------- edge label edit

  String? editingEdgeId;

  void beginEdgeEdit(String edgeId) {
    if (!document.edges.containsKey(edgeId)) return;
    cancelGesture();
    selectEdges([edgeId]);
    editingEdgeId = edgeId;
    notifyListeners();
  }

  /// Stores [text] as the label (empty: no label), as one undo step.
  void commitEdgeEdit(String text) {
    final id = editingEdgeId;
    if (id == null) return;
    editingEdgeId = null;
    final e = document.edges[id];
    final label = text.trim().isEmpty ? null : text;
    if (e != null && e.label != label) {
      apply(fe.PutEdge(e.copyWith(label: label)));
    } else {
      notifyListeners();
    }
  }

  void cancelEdgeEdit() {
    if (editingEdgeId == null) return;
    editingEdgeId = null;
    notifyListeners();
  }

  // --------------------------------------------------------- auto layout

  fe.LayoutResult? _layoutPreview;

  /// The layout being previewed, or null.
  fe.LayoutResult? get layoutPreview => _layoutPreview;
  bool get isPreviewingLayout => _layoutPreview != null;

  /// Shows an automatic layout in [direction] on the canvas without
  /// committing it. Call again to try another direction; then
  /// [applyLayoutPreview] (one undo step) or [cancelLayoutPreview] (back to
  /// the diagram as it was, no history).
  fe.LayoutResult previewLayout(fe.LayoutDirection direction, {fe.LayoutOptions? options}) {
    if (_layoutPreview != null) {
      // Back to the diagram as it was before the previous preview.
      editor.rollbackTransaction();
    } else {
      cancelGesture();
    }
    editor.beginTransaction('Auto layout');
    final base = options ?? const fe.LayoutOptions();
    final r = fe.layeredLayout(document,
        registry: registry,
        options: fe.LayoutOptions(
          direction: direction,
          nodeGap: base.nodeGap,
          rankGap: base.rankGap,
          sweeps: base.sweeps,
          respectLanes: base.respectLanes,
          clearWaypoints: base.clearWaypoints,
          groupPadding: base.groupPadding,
          lanePadding: base.lanePadding,
          laneHeader: base.laneHeader,
          minLaneSize: base.minLaneSize,
          maxSpan: base.maxSpan,
        ));
    try {
      editor.apply(r.operation(document));
    } on fe.OperationRejected catch (e) {
      lastError = e.reason;
    }
    _layoutPreview = r;
    _documentChanged();
    fitToContent();
    return r;
  }

  void applyLayoutPreview() {
    if (_layoutPreview == null) return;
    _layoutPreview = null;
    editor.endTransaction();
    notifyListeners();
  }

  void cancelLayoutPreview() {
    if (_layoutPreview == null) return;
    _layoutPreview = null;
    editor.rollbackTransaction();
    _documentChanged();
    fitToContent();
  }

  /// Orientation given to the first lane of a diagram without lanes.
  fe.LaneOrientation laneOrientationForNew = fe.LaneOrientation.horizontal;

  /// Adds a lane at the end (same orientation as the others) and selects it.
  String? addLane(String title) {
    final r = commands.addLane(document, title, orientation: document.lanes.isEmpty ? laneOrientationForNew : null);
    if (!apply(r.op)) return null;
    selectLanes([r.id]);
    return r.id;
  }

  /// Called when the user asks to open (or create) the subprocess of a node.
  /// The engine only stores the linked flowchart id; finding, creating and
  /// opening that flowchart is the host's job. Null hides the action.
  void Function(String nodeId)? onOpenSubflow;

  void requestOpenSubflow(String nodeId) {
    if (document.nodes.containsKey(nodeId)) onOpenSubflow?.call(nodeId);
  }

  void deleteSelection() {
    if (!hasSelection) return;
    final groupIds = _selGroups.toList();
    final ops = <fe.FlowOp>[
      if (_selNodes.isNotEmpty || _selEdges.isNotEmpty) commands.deleteSelection(document, nodeIds: _selNodes, edgeIds: _selEdges),
      // Deleting a group removes the frame only; its content stays.
      for (final g in groupIds) if (document.groups.containsKey(g)) commands.ungroup(document, g),
      // Deleting a lane keeps its steps (they leave the lane).
      for (final l in _selLanes.toList()..sort()) if (document.lanes.containsKey(l)) fe.RemoveLane(l),
    ];
    apply(fe.Batch('Delete', ops));
    _clearQuiet();
    notifyListeners();
  }

  void duplicateSelection() {
    if (_selNodes.isEmpty) return;
    final r = commands.duplicate(document, _selNodes, offset: fe.Point(_dupStep, _dupStep));
    if (apply(r.op)) selectNodes(r.nodeIds);
  }

  double get _dupStep => grid > 0 ? grid * 2 : 40;

  fe.FlowClipboard? _clipboard;
  int _pasteCount = 0;

  bool get canPaste => _clipboard != null && !_clipboard!.isEmpty;

  void copy() {
    if (_selNodes.isEmpty) return;
    _clipboard = commands.copy(document, _selNodes);
    _pasteCount = 0;
    // Also offered to other apps as JSON; failures here are not important.
    Clipboard.setData(ClipboardData(text: fe.canonicalJson(_clipboard!.toJson()))).catchError((Object _) {});
  }

  void cut() {
    copy();
    if (_clipboard != null) {
      final ids = _selNodes.toList();
      apply(commands.deleteSelection(document, nodeIds: ids));
      _clearQuiet();
      notifyListeners();
    }
  }

  void paste() {
    final c = _clipboard;
    if (c == null || c.isEmpty) return;
    _pasteCount++;
    final r = commands.paste(document, c, offset: fe.Point(_dupStep * _pasteCount, _dupStep * _pasteCount));
    if (apply(r.op)) selectNodes(r.nodeIds);
  }

  void groupSelection({String title = ''}) {
    if (_selNodes.isEmpty) return;
    final r = commands.groupNodes(document, _selNodes, title: title);
    if (apply(r.op)) selectGroups([r.id]);
  }

  void ungroupSelection() {
    final ids = _selGroups.isNotEmpty
        ? _selGroups.toList()
        : {
            for (final id in _selNodes) if (document.nodes[id]?.groupId != null) document.nodes[id]!.groupId!,
          }.toList();
    if (ids.isEmpty) return;
    apply(fe.Batch('Ungroup', [for (final g in ids) if (document.groups.containsKey(g)) fe.RemoveGroup(g)]));
    _clearQuiet();
    notifyListeners();
  }

  /// Moves the selection by [delta] document units as one undo step.
  void nudge(Offset delta) {
    if (_selNodes.isEmpty && _selGroups.isEmpty) return;
    final nodes = _nodesToMove();
    final groups = _groupsToMove();
    apply(fe.Batch('Move', [
      if (nodes.isNotEmpty) commands.moveNodes(document, nodes, delta.point),
      for (final g in groups) commands.moveGroup(document, g, delta.point),
    ]));
  }

  /// Replaces node [id] with the result of [change], as one undo step.
  bool updateNode(String id, fe.FlowNode Function(fe.FlowNode) change) => apply(commands.updateNode(document, id, change));

  bool updateEdge(String id, fe.FlowEdge Function(fe.FlowEdge) change) => apply(commands.updateEdge(document, id, change));

  // --------------------------------------------------------- text editing

  String? editingNodeId;

  void beginEdit(String nodeId) {
    if (!document.nodes.containsKey(nodeId)) return;
    cancelGesture();
    selectNodes([nodeId]);
    editingNodeId = nodeId;
    notifyListeners();
  }

  /// Ends text editing, storing [text] as one undo step when it changed.
  void commitEdit(String text) {
    final id = editingNodeId;
    if (id == null) return;
    editingNodeId = null;
    final n = document.nodes[id];
    if (n != null && n.text != text) {
      apply(commands.setText(document, id, text));
    } else {
      notifyListeners();
    }
  }

  void cancelEdit() {
    if (editingNodeId == null) return;
    editingNodeId = null;
    notifyListeners();
  }

  // ---------------------------------------------------------- move gesture

  Offset _moveApplied = Offset.zero;
  Offset _moveAnchor = Offset.zero;
  List<String> _movingNodes = const [];
  List<String> _movingGroups = const [];
  bool _moving = false;

  bool get isMoving => _moving;

  List<String> _groupsToMove() {
    final sel = _selGroups;
    // A selected group inside another selected group moves with it already.
    bool insideSelected(String id) {
      var cur = document.groups[id]?.parentId;
      var guard = 0;
      while (cur != null && guard++ < 1000) {
        if (sel.contains(cur)) return true;
        cur = document.groups[cur]?.parentId;
      }
      return false;
    }

    return [for (final g in sel.toList()..sort()) if (document.groups.containsKey(g) && !insideSelected(g)) g];
  }

  List<String> _nodesToMove() {
    final movedGroups = _groupsToMove().toSet();
    // Nodes inside a moving group (at any depth) move with it.
    bool inMoving(fe.FlowNode n) {
      var cur = n.groupId;
      var guard = 0;
      while (cur != null && guard++ < 1000) {
        if (movedGroups.contains(cur)) return true;
        cur = document.groups[cur]?.parentId;
      }
      return false;
    }

    return [for (final id in _selNodes.toList()..sort()) if (document.nodes.containsKey(id) && !inMoving(document.nodes[id]!)) id];
  }

  /// Starts moving the selection. All moves until [endMove] are one undo step.
  void beginMove() {
    if (_moving) return;
    _movingNodes = _nodesToMove();
    _movingGroups = _groupsToMove();
    if (_movingNodes.isEmpty && _movingGroups.isEmpty) return;
    final b = selectionBounds();
    _moveAnchor = b?.topLeft ?? Offset.zero;
    _moveApplied = Offset.zero;
    editor.beginTransaction('Move');
    _moveStartDoc = document;
    _moving = true;
  }

  /// Moves the selection to [totalDelta] (document units) from where it
  /// started. With snapping on, the selection's top-left lands on the grid.
  void moveTo(Offset totalDelta) {
    if (!_moving) return;
    final target = snapPoint(_moveAnchor + totalDelta) - _moveAnchor;
    final step = target - _moveApplied;
    if (step == Offset.zero) return;
    final ok = apply(fe.Batch('Move', [
      if (_movingNodes.isNotEmpty) commands.moveNodes(document, _movingNodes, step.point),
      for (final g in _movingGroups) commands.moveGroup(document, g, step.point),
    ]));
    if (ok) _moveApplied = target;
  }

  void endMove() {
    if (!_moving) return;
    _assignLanesAfterMove();
    _moving = false;
    editor.endTransaction();
    notifyListeners();
  }

  fe.FlowchartDocument? _moveStartDoc;

  /// A step dropped in another lane's band joins that lane (or no lane, when
  /// dropped outside every band). Part of the same undo step as the move.
  void _assignLanesAfterMove() {
    final start = _moveStartDoc;
    _moveStartDoc = null;
    final d = document;
    if (start == null || d.lanes.isEmpty) return;
    final byLane = <String?, List<String>>{};
    for (final n in d.nodesSorted) {
      final before = start.nodes[n.id];
      if (before == null || before.position == n.position) continue;
      if (registry.roleOf(n) == fe.NodeRole.annotation) continue;
      final lane = fe.laneAt(d, n.bounds.center);
      if (lane != n.laneId) byLane.putIfAbsent(lane, () => []).add(n.id);
    }
    if (byLane.isEmpty) return;
    apply(fe.Batch('Move to lane', [for (final e in byLane.entries) commands.setLane(document, e.value, e.key)]));
  }

  // -------------------------------------------------------- resize gesture

  String? _resizeId;
  HandleKind? _resizeHandle;
  Rect _resizeStart = Rect.zero;

  bool get isResizing => _resizeId != null;

  void beginResize(String nodeId, HandleKind handle) {
    final n = document.nodes[nodeId];
    if (n == null || isResizing) return;
    _resizeId = nodeId;
    _resizeHandle = handle;
    _resizeStart = n.bounds.rect;
    editor.beginTransaction('Resize');
  }

  static const double minNodeSize = 24;

  /// Drags the active handle to [docPoint]. The opposite edges stay fixed.
  void resizeTo(Offset docPoint) {
    final id = _resizeId, h = _resizeHandle;
    if (id == null || h == null) return;
    final p = snapPoint(docPoint);
    var l = _resizeStart.left, t = _resizeStart.top, r = _resizeStart.right, b = _resizeStart.bottom;
    switch (h) {
      case HandleKind.topLeft || HandleKind.left || HandleKind.bottomLeft:
        l = math.min(p.dx, r - minNodeSize);
      case HandleKind.topRight || HandleKind.right || HandleKind.bottomRight:
        r = math.max(p.dx, l + minNodeSize);
      default:
    }
    switch (h) {
      case HandleKind.topLeft || HandleKind.top || HandleKind.topRight:
        t = math.min(p.dy, b - minNodeSize);
      case HandleKind.bottomLeft || HandleKind.bottom || HandleKind.bottomRight:
        b = math.max(p.dy, t + minNodeSize);
      default:
    }
    apply(commands.resizeNode(document, id, position: fe.Point(l, t), size: fe.Size(r - l, b - t)));
  }

  void endResize() {
    if (!isResizing) return;
    _resizeId = null;
    _resizeHandle = null;
    editor.endTransaction();
    notifyListeners();
  }

  // ---------------------------------------------------- connection gesture

  ConnectionDraft? draft;

  void beginConnection(String nodeId, String? portId, Offset docPoint) {
    if (!document.nodes.containsKey(nodeId)) return;
    draft = ConnectionDraft(sourceNodeId: nodeId, sourcePortId: portId, pointer: docPoint);
    notifyListeners();
  }

  /// Moves the draft end to [docPoint]; [over] is what lies under it.
  void updateConnection(Offset docPoint, Hit over) {
    final d = draft;
    if (d == null) return;
    d.pointer = docPoint;
    d.targetNodeId = null;
    d.targetPortId = null;
    if (over is HitPort && _acceptsTarget(d, over.nodeId, over.portId)) {
      d.targetNodeId = over.nodeId;
      d.targetPortId = over.portId;
    } else if (over is HitNode && _acceptsTarget(d, over.id, null)) {
      d.targetNodeId = over.id;
    }
    notifyListeners();
  }

  bool _acceptsTarget(ConnectionDraft d, String nodeId, String? portId) {
    if (nodeId == d.sourceNodeId && (portId == null || portId == d.sourcePortId)) return false;
    final n = document.nodes[nodeId];
    if (n == null) return false;
    if (portId != null) {
      final p = registry.portOf(n, portId);
      if (p == null || !p.direction.canReceive) return false;
    }
    return true;
  }

  /// Creates the edge if the draft ends on a valid target. Returns whether
  /// an edge was made.
  bool commitConnection() {
    final d = draft;
    draft = null;
    if (d == null || !d.canConnect) {
      notifyListeners();
      return false;
    }
    final r = commands.connect(document, d.sourceNodeId, d.targetNodeId!, sourcePort: d.sourcePortId, targetPort: d.targetPortId);
    final ok = apply(r.op);
    if (ok) selectEdges([r.id]);
    return ok;
  }

  // --------------------------------------------------------------- marquee

  Rect? marquee;
  Set<String> _marqueeBase = const {};

  void beginMarquee(Offset docStart, {bool additive = false}) {
    marquee = Rect.fromPoints(docStart, docStart);
    _marqueeBase = additive ? Set.of(_selNodes) : const {};
    if (!additive) _clearQuiet();
    notifyListeners();
  }

  void updateMarquee(Offset docStart, Offset docNow) {
    marquee = Rect.fromPoints(docStart, docNow);
    selectInRect(marquee!, additive: _marqueeBase.isNotEmpty, base: _marqueeBase);
  }

  void endMarquee() {
    marquee = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------- cancel

  /// Abandons a drag, resize, connection or marquee in progress. A move or
  /// resize is rolled back, leaving no undo entry.
  void cancelGesture() {
    var changed = false;
    if (_moving || isResizing || isDraggingWaypoint) {
      editor.rollbackTransaction();
      _wpEdge = null;
      _wpIndex = -1;
      _moving = false;
      _moveStartDoc = null;
      _resizeId = null;
      _resizeHandle = null;
      changed = true;
    }
    if (draft != null) {
      draft = null;
      changed = true;
    }
    if (marquee != null) {
      marquee = null;
      changed = true;
    }
    if (changed) _documentChanged();
  }

  bool get isGestureActive => _moving || isResizing || isDraggingWaypoint || draft != null || marquee != null;
}

class _CachedRoute {
  _CachedRoute(this.edge, this.source, this.target, this.parallel, this.path, {this.provisional = false}) : bounds = path.bounds.rect;
  final fe.FlowEdge edge;
  final fe.FlowNode source;
  final fe.FlowNode target;
  final (int, int) parallel;
  final fe.RoutedPath path;
  final Rect bounds;

  /// Computed by the simple router during a gesture; replaced afterwards.
  final bool provisional;

  bool matches(fe.FlowEdge e, fe.FlowNode s, fe.FlowNode t, (int, int) par) => identical(edge, e) && identical(source, s) && identical(target, t) && parallel == par;
}