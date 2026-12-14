import 'package:flowchart_engine/flowchart_engine.dart' as fe;
import 'package:flutter/material.dart';

import 'controller.dart';
import 'hit_test.dart';
import 'strings.dart';

/// What the user asked a context menu for: a right click or a long press.
class FlowchartContextMenuRequest {
  const FlowchartContextMenuRequest({required this.hit, required this.globalPosition, required this.documentPoint});

  /// What lies under the pointer (the item is already selected).
  final Hit hit;

  /// Where to show the menu, in global coordinates.
  final Offset globalPosition;

  /// The same place in document coordinates (for "add step here").
  final Offset documentPoint;
}

/// The built-in context menu. A host that wants its own menu passes
/// `onContextMenu` to the canvas instead.
Future<void> showFlowchartContextMenu(BuildContext context, FlowchartController c, FlowchartContextMenuRequest r, {FlowchartStrings strings = const FlowchartStrings()}) async {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final position = RelativeRect.fromRect(Rect.fromLTWH(r.globalPosition.dx, r.globalPosition.dy, 0, 0), Offset.zero & overlay.size);
  final hit = r.hit;
  final onNode = hit is HitNode;
  final onGroup = hit is HitGroup;
  final onEdge = hit is HitEdge;
  PopupMenuItem<String> item(String id, String label, {bool enabled = true}) => PopupMenuItem<String>(value: id, enabled: enabled, height: 48, child: Text(label));
  final node = hit is HitNode ? c.document.nodes[hit.id] : null;
  final isSub = node != null && (node.subflowId != null || c.registry.roleOf(node) == fe.NodeRole.subprocess);
  final items = <PopupMenuEntry<String>>[
    if (onNode) item('edit', strings.editText),
    if (isSub && c.onOpenSubflow != null) item('subflow', node.subflowId == null ? strings.createSubprocess : strings.openSubprocess),
    if (onEdge) item('label', strings.editLabel),
    if (onNode) item('duplicate', strings.duplicate),
    if (onNode) item('copy', strings.copy),
    if (onNode) item('cut', strings.cut),
    if (onNode && c.selectedNodeIds.length > 1) item('group', strings.group),
    if ((onNode && c.selectedNodeIds.any((id) => c.document.nodes[id]?.groupId != null)) || onGroup) item('ungroup', strings.ungroup),
    if (onNode) item('upstream', strings.selectUpstream),
    if (onNode) item('downstream', strings.selectDownstream),
    if (onNode) item('connected', strings.selectConnected),
    if (onNode || onEdge || onGroup) item('delete', strings.delete),
    if (!onNode && !onEdge && !onGroup) item('add', strings.addStep),
    if (!onNode && !onEdge && !onGroup) item('paste', strings.paste, enabled: c.canPaste),
    if (!onNode && !onEdge && !onGroup) item('selectAll', strings.selectAll),
    if (!onNode && !onEdge && !onGroup) item('fit', strings.fitToScreen),
  ];
  final choice = await showMenu<String>(context: context, position: position, items: items);
  switch (choice) {
    case 'edit' when hit is HitNode:
      c.beginEdit(hit.id);
    case 'subflow' when hit is HitNode:
      c.requestOpenSubflow(hit.id);
    case 'label' when hit is HitEdge:
      c.beginEdgeEdit(hit.id);
    case 'upstream' when hit is HitNode:
      c.selectUpstream(hit.id);
    case 'downstream' when hit is HitNode:
      c.selectDownstream(hit.id);
    case 'connected' when hit is HitNode:
      c.selectConnected(hit.id);
    case 'duplicate':
      c.duplicateSelection();
    case 'copy':
      c.copy();
    case 'cut':
      c.cut();
    case 'group':
      c.groupSelection();
    case 'ungroup':
      c.ungroupSelection();
    case 'delete':
      c.deleteSelection();
    case 'add':
      c.addNode('process', at: r.documentPoint);
    case 'paste':
      c.paste();
    case 'selectAll':
      c.selectAll();
    case 'fit':
      c.fitToContent();
  }
}
