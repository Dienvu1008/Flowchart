# flowchart_flutter

Flutter widgets for editing flowcharts built on `flowchart_engine`. Depends only on Flutter and the engine; no host-app code. The document is changed only through engine operations, so every edit is undoable and the saved JSON never contains view state (zoom, pan, selection, search).

## Pieces

| Widget / class | Purpose |
|---|---|
| `FlowchartController` | Document, history, selection (nodes, edges, groups, lanes), view (zoom/pan), tool, drafts, clipboard, text and label editing, search, layout preview, diagnostics, routes. Listenable. |
| `FlowchartCanvas` | The interactive canvas: painting, pointer, touch, keyboard, inline text and label editors, context menu, palette drops. |
| `FlowchartToolbar` | Undo/redo, delete, duplicate, group, auto layout, zoom, fit, pan tool, snap, grid. 48 px buttons. `compact` for phones. |
| `FlowchartPalette` | Node types of the registry; tap to add at the view center, drag to place (long press first on touch). |
| `FlowchartPropertiesPanel` | Nodes: text, type, shape, fill, text and line colors, bold, italic, size, icon, tags, note, subprocess. Connectors: label, condition, connector, arrows, line, color, width, bend points. Groups, lanes, and the document (title, checks profile, lanes). |
| `showFlowchartLayoutSheet` | Preview automatic layout in each direction on the canvas; Apply is one undo step, closing discards. Also `controller.previewLayout / applyLayoutPreview / cancelLayoutPreview`. |
| `FlowchartSearchBar` | Text and type search with count and next/previous; matches outlined on the canvas. |
| `FlowchartDiagnosticsPanel` | The diagram checks by severity; a tap selects and shows the items. |
| `FlowchartMiniMap` | Overview of the whole diagram with the visible area; tap or drag to move the view. |
| `renderFlowchartPng` / `renderFlowchartImage` | Export from the model with the same painter as the screen (not a screenshot). Light or dark export theme. |
| `FlowchartStrings` | Every visible string; pass a translated instance. |
| `ShapeRegistry` | How shape ids are drawn; add custom shapes with `withShape`. |
| `flowchartIcons` | Icon names a node's style may use; pass your own map to the panel and painter. |
| `FlowchartThemeData` | Colors and metrics; `light()`, `dark()`, `of(context)`. Value equality (caches rely on it). |
| `controller.onOpenSubflow` | Called when the user opens or creates a subprocess; the host finds, creates and shows the linked flowchart. `controller.isSubflowEmpty` feeds rule P008. |

```dart
final controller = FlowchartController(document: doc);
Row(children: [
  SizedBox(width: 220, child: FlowchartPalette(controller: controller)),
  Expanded(child: FlowchartCanvas(controller: controller)),
  SizedBox(width: 280, child: FlowchartPropertiesPanel(controller: controller)),
]);
// later: save fe.encodeFlowchart(controller.document)
```

## Input

Mouse: drag a node to move; drag empty canvas for a selection rectangle (Shift adds); middle button or Space + drag pans; wheel zooms at the cursor; trackpad pinch and two-finger pan; right click for the context menu; drag from a port to connect; drag a corner handle to resize; double click to edit text or a connector's label.

Touch: tap selects (ports and corner handles appear on the selected node); drag a node to move; drag empty canvas to pan; pinch to zoom (a second finger cancels a drag); long press on a node or edge for the menu, on empty canvas to start a selection rectangle; drag from a port to connect; double tap to edit text or a label. Touch targets are larger than mouse targets, and inside a node a port or handle only wins when it is closer than the node's center, so small nodes stay movable when zoomed out.

Groups: tap an empty spot inside a group to select it, then drag the move button (four arrows) shown above it; the frame line and title strip can also be dragged.

Connectors: select one to see its bend points and "+" handles; drag "+" to add a bend point, drag a point to move it, double tap a point to remove it. "+" handles too close to the middle are hidden, so the middle stays free for the label.

Swimlanes: tap a lane's title strip to select it and edit it in the panel. A step dropped in another lane's band joins that lane.

Keyboard (canvas focused, not while typing): Ctrl/Cmd+Z undo, Ctrl/Cmd+Shift+Z or Ctrl+Y redo, Delete/Backspace delete, Ctrl/Cmd+C/X/V/D copy, cut, paste, duplicate, Ctrl/Cmd+A select all, Ctrl/Cmd+G and Shift+G group and ungroup, Escape cancels a gesture or clears the selection, F2/Enter edit text, Tab/Shift+Tab next and previous node, arrows nudge (Shift: 5 steps) or pan when nothing is selected, Ctrl/Cmd+0 fit, Ctrl/Cmd+1 actual size, Ctrl/Cmd+= and - zoom. In the text editor: Enter new line, Ctrl/Cmd+Enter or clicking elsewhere saves, Escape discards.

## Rendering and performance

Visible items only are painted (culling). `auto` and `orthogonal` connectors near the view are routed around other nodes; the routes are cached and recomputed only when something near them changes; hit tests, the overview and drags use the cheap route. Below 30 % zoom the scene switches to an overview: lanes, node boxes and connector lines batched by color into a few draw calls and recorded once per document (`OverviewCache`); labels and arrowheads are left out because they are unreadable at that size. Measurements: `docs/flowchart/F3-editor-report.md`, `docs/flowchart/F4-advanced-editing-report.md`.

## Known limits

- Group collapse/expand is not implemented.
- No alignment or snap guides to other nodes (grid snap only).
- Lanes are resized from the panel, not by dragging their border.
- Curved connectors and connectors with bend points do not avoid nodes.
- Resizing uses the four corners; side midpoints are ports.
- Text styles are per node (bold, italic, size, color), not rich text.
- Screen readers get one labelled, tappable element per visible node (at most 150); connectors, groups and lanes are not announced.
