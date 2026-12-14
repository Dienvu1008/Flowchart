import 'dart:async';
import 'dart:math' as math;

import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'context_menu.dart';
import 'controller.dart';
import 'convert.dart';
import 'hit_test.dart';
import 'painters.dart';
import 'palette.dart';
import 'strings.dart';
import 'theme.dart';
import 'view_transform.dart';

enum _Mode { idle, pending, panning, pinching, moving, resizing, connecting, marquee, waypoint }

/// Pointer distance, in logical pixels, before a press becomes a drag.
const double _touchSlop = 14;
const double _mouseSlop = 3;
const Duration _longPress = Duration(milliseconds: 500);
const Duration _doubleTap = Duration(milliseconds: 350);

/// The interactive flowchart canvas.
///
/// Mouse: left drag on a node moves it, on empty canvas selects with a
/// rectangle; middle drag or Space + drag pans; the wheel zooms at the
/// cursor; right click opens the context menu; drag from a port to connect;
/// drag a handle to resize; double click edits text.
///
/// Touch: drag a node to move it, drag empty canvas to pan, pinch to zoom,
/// tap to select (ports and handles appear on the selected node), drag from
/// a port to connect, long press for the context menu (on empty canvas it
/// starts a selection rectangle), double tap to edit text.
///
/// Keyboard shortcuts work while the canvas has focus; they are not active
/// while a node's text is being edited.
class FlowchartCanvas extends StatefulWidget {
  const FlowchartCanvas({
    super.key,
    required this.controller,
    this.theme,
    this.strings = const FlowchartStrings(),
    this.readOnly = false,
    this.autofocus = true,
    this.fitOnStart = true,
    this.showGrid = true,
    this.onContextMenu,
    this.onEdgeActivated,
  });

  final FlowchartController controller;
  final FlowchartThemeData? theme;
  final FlowchartStrings strings;

  /// A read-only canvas can pan, zoom and select, but not change anything.
  final bool readOnly;
  final bool autofocus;

  /// Fit the diagram into view when first shown.
  final bool fitOnStart;
  final bool showGrid;

  /// Replaces the built-in context menu.
  final void Function(FlowchartContextMenuRequest request)? onContextMenu;

  /// Called when an edge is double-tapped (for example to edit its label).
  final void Function(String edgeId)? onEdgeActivated;

  @override
  State<FlowchartCanvas> createState() => _FlowchartCanvasState();
}

class _FlowchartCanvasState extends State<FlowchartCanvas> {
  final FocusNode _focus = FocusNode(debugLabel: 'FlowchartCanvas');
  final TextCache _text = TextCache();
  final OverviewCache _overview = OverviewCache();

  _Mode _mode = _Mode.idle;
  final Map<int, Offset> _pointers = {};
  int? _primary;
  Offset _downLocal = Offset.zero;
  Offset _downDoc = Offset.zero;
  PointerDeviceKind _kind = PointerDeviceKind.mouse;
  int _buttons = 0;
  Hit _downHit = const HitNone();
  bool _additive = false;
  bool _suppressTap = false;
  bool _touch = false;
  Timer? _longPressTimer;

  Timer? _tapTimer;
  String? _lastTapKey;
  Offset _lastTapPos = Offset.zero;

  double _pinchStartDist = 1;
  Offset _pinchStartMid = Offset.zero;
  ViewTransform _pinchStartView = const ViewTransform();
  ViewTransform? _panZoomStart;

  String? _lastEditing;

  FlowchartController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
    if (widget.fitOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !c.viewportSize.isEmpty) c.fitToContent();
      });
    }
  }

  @override
  void didUpdateWidget(FlowchartCanvas old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
    }
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    _longPressTimer?.cancel();
    _tapTimer?.cancel();
    _overview.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Gives focus back to the canvas when text editing ends.
  void _onController() {
    final now = c.editingNodeId;
    if (_lastEditing != null && now == null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    _lastEditing = now;
  }

  // ------------------------------------------------------------- helpers

  HitMetrics get _metrics => _touch ? const HitMetrics.touch() : const HitMetrics();

  Hit _hit(Offset local, {bool? touch}) {
    final t = touch ?? _touch;
    return hitTest(c, c.view.toDocument(local), metrics: t ? const HitMetrics.touch() : const HitMetrics(), allNodePorts: _mode == _Mode.connecting, moveHandle: !widget.readOnly);
  }

  Offset _toGlobal(Offset local) => (context.findRenderObject()! as RenderBox).localToGlobal(local);

  bool get _shift => HardwareKeyboard.instance.isShiftPressed;
  bool get _ctrl => HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
  bool get _space => HardwareKeyboard.instance.logicalKeysPressed.contains(LogicalKeyboardKey.space);

  double get _slop => _kind == PointerDeviceKind.mouse ? _mouseSlop : _touchSlop;

  // ------------------------------------------------------------ pointers

  void _onDown(PointerDownEvent e) {
    _focus.requestFocus();
    _touch = e.kind == PointerDeviceKind.touch;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _startPinch();
      return;
    }
    if (_pointers.length > 2) return;
    _primary = e.pointer;
    _kind = e.kind;
    _buttons = e.buttons;
    _downLocal = e.localPosition;
    _downDoc = c.view.toDocument(e.localPosition);
    _additive = _shift || _ctrl;
    _suppressTap = false;
    _mode = _Mode.pending;
    _downHit = _hit(e.localPosition);
    _longPressTimer?.cancel();

    final middle = e.kind == PointerDeviceKind.mouse && (e.buttons & kMiddleMouseButton) != 0;
    if (middle || c.tool == CanvasTool.pan || (_space && e.kind == PointerDeviceKind.mouse)) {
      _mode = _Mode.panning;
      return;
    }
    if (e.kind == PointerDeviceKind.mouse && (e.buttons & kSecondaryMouseButton) != 0) {
      // Select what is under the pointer first, unless it is already selected.
      _selectForContext(_downHit);
      return;
    }
    if (e.kind != PointerDeviceKind.mouse) {
      _longPressTimer = Timer(_longPress, _onLongPress);
    }
  }

  void _selectForContext(Hit h) {
    switch (h) {
      case HitNode(:final id) when !c.isNodeSelected(id):
        c.selectNodes([id]);
      case HitEdge(:final id) when !c.isEdgeSelected(id):
        c.selectEdges([id]);
      case HitGroup(:final id) when !c.isGroupSelected(id):
        c.selectGroups([id]);
      default:
    }
  }

  void _onLongPress() {
    if (!mounted || _mode != _Mode.pending) return;
    _suppressTap = true;
    final h = _downHit;
    if (h is HitNone) {
      if (widget.readOnly) return;
      // Long press on empty canvas: start a selection rectangle.
      _mode = _Mode.marquee;
      c.beginMarquee(_downDoc, additive: _additive);
      HapticFeedback.selectionClick();
      return;
    }
    _selectForContext(h);
    HapticFeedback.mediumImpact();
    _openContextMenu(h, _downLocal);
    _mode = _Mode.idle;
  }

  void _openContextMenu(Hit h, Offset local) {
    final req = FlowchartContextMenuRequest(hit: h, globalPosition: _toGlobal(local), documentPoint: c.view.toDocument(local));
    if (widget.onContextMenu != null) {
      widget.onContextMenu!(req);
    } else {
      showFlowchartContextMenu(context, c, req, strings: widget.strings);
    }
  }

  void _onMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (_mode == _Mode.pinching) {
      _updatePinch();
      return;
    }
    if (e.pointer != _primary) return;
    final local = e.localPosition;
    final moved = (local - _downLocal).distance;
    switch (_mode) {
      case _Mode.pending:
        if (moved > _slop) {
          _longPressTimer?.cancel();
          _beginDrag();
          _applyMove(e);
        }
      case _Mode.panning:
        c.panBy(e.delta);
      case _Mode.moving:
        c.moveTo((local - _downLocal) / c.view.scale);
      case _Mode.resizing:
        c.resizeTo(c.view.toDocument(local));
      case _Mode.connecting:
        final p = c.view.toDocument(local);
        c.updateConnection(p, hitTest(c, p, metrics: _metrics, allNodePorts: true));
      case _Mode.marquee:
        c.updateMarquee(_downDoc, c.view.toDocument(local));
      case _Mode.waypoint:
        c.dragWaypointTo(c.view.toDocument(local));
      case _Mode.idle || _Mode.pinching:
    }
  }

  void _applyMove(PointerMoveEvent e) {
    // The first move after the slop applies the whole distance so far.
    switch (_mode) {
      case _Mode.moving:
        c.moveTo((e.localPosition - _downLocal) / c.view.scale);
      case _Mode.resizing:
        c.resizeTo(c.view.toDocument(e.localPosition));
      case _Mode.connecting:
        final p = c.view.toDocument(e.localPosition);
        c.updateConnection(p, hitTest(c, p, metrics: _metrics, allNodePorts: true));
      case _Mode.marquee:
        c.updateMarquee(_downDoc, c.view.toDocument(e.localPosition));
      case _Mode.panning:
        c.panBy(e.localPosition - _downLocal);
      case _Mode.waypoint:
        c.dragWaypointTo(c.view.toDocument(e.localPosition));
      default:
    }
  }

  void _beginDrag() {
    final h = _downHit;
    final mouse = _kind == PointerDeviceKind.mouse;
    if (widget.readOnly) {
      _mode = _Mode.panning;
      return;
    }
    if (mouse && (_buttons & kSecondaryMouseButton) != 0) {
      _mode = _Mode.idle;
      _suppressTap = true;
      return;
    }
    switch (h) {
      case HitWaypoint(:final edgeId, :final index):
        c.beginWaypointDrag(edgeId, index: index);
        _mode = _Mode.waypoint;
      case HitWaypointAdd(:final edgeId, :final insertAt, :final at):
        c.beginWaypointDrag(edgeId, insertAt: insertAt, at: at);
        _mode = _Mode.waypoint;
      case HitMoveHandle():
        c.beginMove();
        _mode = c.isMoving ? _Mode.moving : _Mode.panning;
      case HitHandle(:final nodeId, :final handle):
        c.beginResize(nodeId, handle);
        _mode = _Mode.resizing;
      case HitPort(:final nodeId, :final portId):
        final n = c.document.nodes[nodeId];
        final p = n == null ? null : c.registry.portOf(n, portId);
        if (p != null && !p.direction.canEmit) {
          _mode = _Mode.panning;
          return;
        }
        c.beginConnection(nodeId, portId, _downDoc);
        _mode = _Mode.connecting;
      case HitNode(:final id):
        if (!c.isNodeSelected(id)) {
          _additive ? c.selectNodes([id], additive: true) : c.selectNodes([id]);
        }
        c.beginMove();
        _mode = c.isMoving ? _Mode.moving : _Mode.panning;
      case HitGroup(:final id):
        if (!c.isGroupSelected(id)) {
          _additive ? c.selectGroups([id], additive: true) : c.selectGroups([id]);
        }
        c.beginMove();
        _mode = c.isMoving ? _Mode.moving : _Mode.panning;
      case HitEdge() || HitNone() || HitLane():
        if (mouse) {
          c.beginMarquee(_downDoc, additive: _additive);
          _mode = _Mode.marquee;
        } else {
          _mode = _Mode.panning;
        }
    }
  }

  void _onUp(PointerUpEvent e) {
    _longPressTimer?.cancel();
    _pointers.remove(e.pointer);
    if (_mode == _Mode.pinching) {
      if (_pointers.length < 2) {
        _mode = _Mode.idle;
        _primary = null;
      }
      return;
    }
    if (e.pointer != _primary) return;
    switch (_mode) {
      case _Mode.pending:
        if (!_suppressTap) _onTap(e.localPosition);
      case _Mode.moving:
        c.endMove();
      case _Mode.resizing:
        c.endResize();
      case _Mode.connecting:
        c.commitConnection();
      case _Mode.marquee:
        c.endMarquee();
      case _Mode.waypoint:
        c.endWaypointDrag();
      case _Mode.panning || _Mode.idle || _Mode.pinching:
    }
    _mode = _Mode.idle;
    _primary = null;
  }

  void _onCancel(PointerCancelEvent e) {
    _longPressTimer?.cancel();
    _pointers.remove(e.pointer);
    if (e.pointer == _primary || _mode == _Mode.pinching) {
      c.cancelGesture();
      _mode = _Mode.idle;
      _primary = null;
    }
  }

  void _onTap(Offset local) {
    final h = _downHit;
    final isSecondary = _kind == PointerDeviceKind.mouse && (_buttons & kSecondaryMouseButton) != 0;
    if (isSecondary) {
      _openContextMenu(h, local);
      return;
    }
    final key = '${h.runtimeType}:${h.key}';
    final isDouble = (_tapTimer?.isActive ?? false) && _lastTapKey == key && (local - _lastTapPos).distance < _slop * 4;
    _tapTimer?.cancel();
    if (isDouble) {
      _tapTimer = null;
      _lastTapKey = null;
    } else {
      _lastTapKey = key;
      _lastTapPos = local;
      _tapTimer = Timer(_doubleTap, () {});
    }
    switch (h) {
      case HitNode(:final id):
        if (isDouble && !widget.readOnly) {
          c.beginEdit(id);
        } else if (_additive) {
          c.toggleNode(id);
        } else {
          c.selectNodes([id]);
        }
      case HitEdge(:final id):
        if (isDouble) {
          if (widget.onEdgeActivated != null) {
            widget.onEdgeActivated!(id);
          } else if (!widget.readOnly) {
            c.beginEdgeEdit(id);
          }
        } else if (_additive) {
          c.toggleEdge(id);
        } else {
          c.selectEdges([id]);
        }
      case HitGroup(:final id):
        if (_additive) {
          c.toggleGroup(id);
        } else {
          c.selectGroups([id]);
        }
      case HitPort(:final nodeId):
        c.selectNodes([nodeId]);
      case HitHandle(:final nodeId):
        c.selectNodes([nodeId]);
      case HitMoveHandle() || HitWaypointAdd():
        break;
      case HitWaypoint(:final edgeId, :final index):
        if (isDouble && !widget.readOnly) c.removeWaypoint(edgeId, index);
      case HitLane(:final id):
        c.selectLanes([id], additive: _additive);
      case HitNone():
        // An empty spot inside a group selects the group (its move button
        // then appears); elsewhere a tap clears the selection.
        final g = groupAt(c, c.view.toDocument(local));
        if (g != null) {
          _additive ? c.toggleGroup(g) : c.selectGroups([g]);
        } else if (!_additive) {
          c.clearSelection();
        }
    }
  }

  void _onHover(PointerHoverEvent e) {
    if (e.kind != PointerDeviceKind.mouse) return;
    _touch = false;
    if (_mode != _Mode.idle) return;
    c.setHover(hitTest(c, c.view.toDocument(e.localPosition), moveHandle: !widget.readOnly));
  }

  void _onExit(PointerExitEvent e) {
    if (_mode == _Mode.idle) c.setHover(const HitNone());
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(e, (_) {
        final f = math.exp(-e.scrollDelta.dy / 300);
        c.zoomAt(e.localPosition, f);
      });
    }
  }

  void _onPanZoomStart(PointerPanZoomStartEvent e) => _panZoomStart = c.view;

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    final s = _panZoomStart;
    if (s == null) return;
    c.view = s.zoomedAt(e.localPosition, s.scale * e.scale).panned(e.pan);
  }

  void _onPanZoomEnd(PointerPanZoomEndEvent e) => _panZoomStart = null;

  // --------------------------------------------------------------- pinch

  void _startPinch() {
    _longPressTimer?.cancel();
    if (_mode == _Mode.moving || _mode == _Mode.resizing || _mode == _Mode.connecting || _mode == _Mode.marquee || _mode == _Mode.waypoint) c.cancelGesture();
    _mode = _Mode.pinching;
    final pts = _pointers.values.toList();
    _pinchStartDist = math.max(1, (pts[0] - pts[1]).distance);
    _pinchStartMid = (pts[0] + pts[1]) / 2;
    _pinchStartView = c.view;
  }

  void _updatePinch() {
    final pts = _pointers.values.toList();
    if (pts.length < 2) return;
    final dist = math.max(1.0, (pts[0] - pts[1]).distance);
    final mid = (pts[0] + pts[1]) / 2;
    final scale = (_pinchStartView.scale * dist / _pinchStartDist).clamp(ViewTransform.minScale, ViewTransform.maxScale);
    final docAtStart = _pinchStartView.toDocument(_pinchStartMid);
    c.view = ViewTransform(scale: scale, offset: mid - docAtStart * scale);
  }

  // ------------------------------------------------------------ keyboard

  Map<ShortcutActivator, VoidCallback> _bindings() {
    final b = <ShortcutActivator, VoidCallback>{};
    void both(LogicalKeyboardKey key, VoidCallback f, {bool shift = false}) {
      b[SingleActivator(key, control: true, shift: shift)] = f;
      b[SingleActivator(key, meta: true, shift: shift)] = f;
    }

    bool writable() => !widget.readOnly;
    both(LogicalKeyboardKey.keyZ, () {
      if (writable()) c.undo();
    });
    both(LogicalKeyboardKey.keyZ, () {
      if (writable()) c.redo();
    }, shift: true);
    both(LogicalKeyboardKey.keyY, () {
      if (writable()) c.redo();
    });
    both(LogicalKeyboardKey.keyA, c.selectAll);
    both(LogicalKeyboardKey.keyC, c.copy);
    both(LogicalKeyboardKey.keyX, () {
      if (writable()) c.cut();
    });
    both(LogicalKeyboardKey.keyV, () {
      if (writable()) c.paste();
    });
    both(LogicalKeyboardKey.keyD, () {
      if (writable()) c.duplicateSelection();
    });
    both(LogicalKeyboardKey.keyG, () {
      if (writable()) c.groupSelection();
    });
    both(LogicalKeyboardKey.keyG, () {
      if (writable()) c.ungroupSelection();
    }, shift: true);
    both(LogicalKeyboardKey.digit0, c.fitToContent);
    both(LogicalKeyboardKey.digit1, c.resetZoom);
    both(LogicalKeyboardKey.equal, () => c.zoomBy(1.25));
    both(LogicalKeyboardKey.add, () => c.zoomBy(1.25));
    both(LogicalKeyboardKey.minus, () => c.zoomBy(0.8));
    b[const SingleActivator(LogicalKeyboardKey.delete)] = () {
      if (writable()) c.deleteSelection();
    };
    b[const SingleActivator(LogicalKeyboardKey.backspace)] = () {
      if (writable()) c.deleteSelection();
    };
    b[const SingleActivator(LogicalKeyboardKey.escape)] = _escape;
    void edit() {
      final n = c.singleSelectedNode;
      if (writable() && n != null) c.beginEdit(n.id);
    }

    b[const SingleActivator(LogicalKeyboardKey.f2)] = edit;
    b[const SingleActivator(LogicalKeyboardKey.enter)] = edit;
    b[const SingleActivator(LogicalKeyboardKey.numpadEnter)] = edit;
    b[const SingleActivator(LogicalKeyboardKey.tab)] = () => c.selectNextNode();
    b[const SingleActivator(LogicalKeyboardKey.tab, shift: true)] = () => c.selectNextNode(forward: false);
    void arrow(LogicalKeyboardKey k, Offset d) {
      void go(double mult) {
        if (!writable()) return;
        final step = (c.snapToGrid && c.grid > 0 ? c.grid : 1) * mult;
        if (c.selectedNodeIds.isEmpty && c.selectedGroupIds.isEmpty) {
          c.panBy(-d * 40 * mult.clamp(1, 5));
        } else {
          c.nudge(d * step);
        }
      }

      b[SingleActivator(k)] = () => go(1);
      b[SingleActivator(k, shift: true)] = () => go(5);
    }

    arrow(LogicalKeyboardKey.arrowLeft, const Offset(-1, 0));
    arrow(LogicalKeyboardKey.arrowRight, const Offset(1, 0));
    arrow(LogicalKeyboardKey.arrowUp, const Offset(0, -1));
    arrow(LogicalKeyboardKey.arrowDown, const Offset(0, 1));
    return b;
  }

  void _escape() {
    if (c.isGestureActive) {
      c.cancelGesture();
      _mode = _Mode.idle;
    } else {
      c.clearSelection();
    }
  }

  late final Map<ShortcutActivator, VoidCallback> _shortcutMap = _bindings();

  // ---------------------------------------------------------------- build

  MouseCursor _cursor() {
    if (c.tool == CanvasTool.pan || _mode == _Mode.panning) return _mode == _Mode.panning ? SystemMouseCursors.grabbing : SystemMouseCursors.grab;
    if (_mode == _Mode.moving) return SystemMouseCursors.grabbing;
    if (_mode == _Mode.connecting) return SystemMouseCursors.precise;
    return switch (c.hover) {
      HitHandle(:final handle) => switch (handle) {
          HandleKind.topLeft || HandleKind.bottomRight => SystemMouseCursors.resizeUpLeftDownRight,
          HandleKind.topRight || HandleKind.bottomLeft => SystemMouseCursors.resizeUpRightDownLeft,
          HandleKind.top || HandleKind.bottom => SystemMouseCursors.resizeUpDown,
          HandleKind.left || HandleKind.right => SystemMouseCursors.resizeLeftRight,
        },
      HitPort() => SystemMouseCursors.precise,
      HitMoveHandle() || HitWaypoint() || HitWaypointAdd() => SystemMouseCursors.move,
      HitNode() => SystemMouseCursors.grab,
      HitEdge() || HitGroup() || HitLane() => SystemMouseCursors.click,
      HitNone() => SystemMouseCursors.basic,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme ?? FlowchartThemeData.of(context);
    return DragTarget<FlowchartPaletteItem>(
      onAcceptWithDetails: (d) {
        if (widget.readOnly) return;
        final local = (context.findRenderObject()! as RenderBox).globalToLocal(d.offset);
        c.addNode(d.data.type, at: c.view.toDocument(local));
      },
      builder: (context, _, __) => LayoutBuilder(builder: (context, constraints) {
        c.viewportSize = constraints.biggest;
        return ListenableBuilder(
          listenable: c,
          builder: (context, _) => Stack(children: [
            Positioned.fill(
              child: Semantics(
                container: true,
                label: widget.strings.canvasLabel,
                child: CallbackShortcuts(
                  bindings: _shortcutMap,
                  child: Focus(
                    focusNode: _focus,
                    autofocus: widget.autofocus,
                    child: MouseRegion(
                      cursor: _cursor(),
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _onDown,
                        onPointerMove: _onMove,
                        onPointerUp: _onUp,
                        onPointerCancel: _onCancel,
                        onPointerHover: _onHover,
                        onPointerSignal: _onSignal,
                        onPointerPanZoomStart: _onPanZoomStart,
                        onPointerPanZoomUpdate: _onPanZoomUpdate,
                        onPointerPanZoomEnd: _onPanZoomEnd,
                        child: MouseRegion(
                          onExit: _onExit,
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: FlowchartScenePainter(controller: c, theme: theme, textCache: _text, showGrid: widget.showGrid, textDirection: Directionality.of(context), overviewCache: _overview),
                              foregroundPainter: FlowchartOverlayPainter(controller: c, theme: theme, touch: _touch, showMoveHandle: !widget.readOnly),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (c.editingNodeId != null && c.document.nodes[c.editingNodeId] != null)
              NodeTextEditor(key: ValueKey<String>('edit-${c.editingNodeId}'), controller: c, node: c.document.nodes[c.editingNodeId]!, theme: theme),
            if (c.editingEdgeId != null && c.routeOf(c.editingEdgeId!) != null)
              EdgeLabelEditor(key: ValueKey<String>('edit-edge-${c.editingEdgeId}'), controller: c, edgeId: c.editingEdgeId!, theme: theme, strings: widget.strings),
          ]),
        );
      }),
    );
  }
}

/// The text field shown over a node while its text is edited. Enter adds a
/// line; Ctrl/Cmd+Enter, clicking elsewhere or losing focus saves; Escape
/// discards.
class NodeTextEditor extends StatefulWidget {
  const NodeTextEditor({super.key, required this.controller, required this.node, required this.theme});

  final FlowchartController controller;
  final fe.FlowNode node;
  final FlowchartThemeData theme;

  @override
  State<NodeTextEditor> createState() => _NodeTextEditorState();
}

class _NodeTextEditorState extends State<NodeTextEditor> {
  late final TextEditingController _text = TextEditingController(text: widget.node.text);
  final FocusNode _focus = FocusNode(debugLabel: 'NodeTextEditor');
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _commit() {
    if (_done) return;
    _done = true;
    widget.controller.commitEdit(_text.text);
  }

  void _cancel() {
    if (_done) return;
    _done = true;
    widget.controller.cancelEdit();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.controller.view;
    final n = widget.node;
    final def = widget.controller.shapes.of(widget.controller.registry.shapeOf(n));
    final tr = view.toScreenRect(def.textRect(n.bounds.rect));
    final width = math.max(tr.width, 120.0);
    final style = nodeTextStyle(n, widget.theme);
    final scale = view.scale;
    final fontSize = ((style.fontSize ?? 14) * scale).clamp(12.0, 40.0);
    final box = Rect.fromCenter(center: tr.center, width: width, height: math.max(tr.height, fontSize * 2.4));
    return Positioned.fromRect(
      rect: box,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _cancel,
          const SingleActivator(LogicalKeyboardKey.enter, control: true): _commit,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _commit,
        },
        child: Semantics(
          textField: true,
          label: 'Node text',
          child: TextField(
            controller: _text,
            focusNode: _focus,
            maxLines: null,
            expands: true,
            textAlign: TextAlign.center,
            textAlignVertical: TextAlignVertical.center,
            style: style.copyWith(fontSize: fontSize),
            onTapOutside: (_) => _commit(),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: widget.theme.background.withValues(alpha: 0.96),
              contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              border: OutlineInputBorder(borderSide: BorderSide(color: widget.theme.selection, width: 2)),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: widget.theme.selection, width: 2)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: widget.theme.selection, width: 2)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The single-line field shown on a connector while its label is edited.
/// Enter or a tap elsewhere saves; Escape discards; an empty text removes
/// the label.
class EdgeLabelEditor extends StatefulWidget {
  const EdgeLabelEditor({super.key, required this.controller, required this.edgeId, required this.theme, this.strings = const FlowchartStrings()});

  final FlowchartController controller;
  final String edgeId;
  final FlowchartThemeData theme;
  final FlowchartStrings strings;

  @override
  State<EdgeLabelEditor> createState() => _EdgeLabelEditorState();
}

class _EdgeLabelEditorState extends State<EdgeLabelEditor> {
  late final TextEditingController _text = TextEditingController(text: widget.controller.document.edges[widget.edgeId]?.label ?? '');
  final FocusNode _focus = FocusNode(debugLabel: 'EdgeLabelEditor');
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _commit() {
    if (_done) return;
    _done = true;
    widget.controller.commitEdgeEdit(_text.text);
  }

  void _cancel() {
    if (_done) return;
    _done = true;
    widget.controller.cancelEdgeEdit();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final route = c.routeOf(widget.edgeId)!;
    final (mid, _) = route.pointAt(0.5);
    final at = c.view.toScreen(Offset(mid.x, mid.y));
    const width = 180.0, height = 40.0;
    return Positioned(
      left: at.dx - width / 2,
      top: at.dy - height / 2,
      width: width,
      height: height,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
        child: TextField(
          controller: _text,
          focusNode: _focus,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: widget.theme.nodeText),
          onSubmitted: (_) => _commit(),
          onTapOutside: (_) => _commit(),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            hintText: widget.strings.label,
            fillColor: widget.theme.background.withValues(alpha: 0.96),
            contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            border: OutlineInputBorder(borderSide: BorderSide(color: widget.theme.selection, width: 2)),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: widget.theme.selection, width: 2)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: widget.theme.selection, width: 2)),
          ),
        ),
      ),
    );
  }
}