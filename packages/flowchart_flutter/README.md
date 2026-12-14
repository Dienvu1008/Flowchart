# flowchart_flutter

Flutter widgets for editing flowcharts built on `flowchart_engine`. Depends only on Flutter and the engine; no host-app code. The document is changed only through engine operations, so every edit is undoable and the saved JSON never contains view state (zoom, pan, selection).

## Pieces

| Widget / class | Purpose |
|---|---|
| `FlowchartController` | Document, history, selection, view (zoom/pan), tool, drafts, clipboard, text editing. Listenable. |
| `FlowchartCanvas` | The interactive canvas: painting, pointer, touch, keyboard, inline text editor, context menu, palette drops. |
| `FlowchartToolbar` | Undo/redo, delete, duplicate, group, zoom, fit, pan tool, snap, grid. 48 px buttons. `compact` for phones. |
| `FlowchartPalette` | Node types of the registry; tap to add at the view center, drag to place (long press first on touch). |
| `FlowchartPropertiesPanel` | Text, note, type, shape, fill for nodes; label, condition, connector, arrows, line for edges; group and document title. |
| `renderFlowchartPng` / `renderFlowchartImage` | Export from the model with the same painter as the screen (not a screenshot). Light or dark export theme. |
| `FlowchartStrings` | Every visible string; pass a translated instance. |
| `ShapeRegistry` | How shape ids are drawn; add custom shapes with `withShape`. |
| `FlowchartThemeData` | Colors and metrics; `light()`, `dark()`, `of(context)`. |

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

Mouse: drag a node to move; drag empty canvas for a selection rectangle (Shift adds); middle button or Space + drag pans; wheel zooms at the cursor; trackpad pinch and two-finger pan; right click for the context menu; drag from a port to connect; drag a corner handle to resize; double click to edit text.

Touch: tap selects (ports and corner handles appear on the selected node); drag a node to move; drag empty canvas to pan; pinch to zoom (a second finger cancels a drag); long press on a node or edge for the menu, on empty canvas to start a selection rectangle; drag from a port to connect; double tap to edit text. Groups (mouse and touch): tap an empty spot inside a group to select it, then drag the move button (four arrows) shown above it; the frame line and title strip can also be dragged. Touch targets are larger than mouse targets, and inside a node a port or handle only wins when it is closer than the node's center, so small nodes stay movable when zoomed out.

Keyboard (canvas focused, not while typing): Ctrl/Cmd+Z undo, Ctrl/Cmd+Shift+Z or Ctrl+Y redo, Delete/Backspace delete, Ctrl/Cmd+C/X/V/D copy, cut, paste, duplicate, Ctrl/Cmd+A select all, Ctrl/Cmd+G and Shift+G group and ungroup, Escape cancels a gesture or clears the selection, F2/Enter edit text, Tab/Shift+Tab next and previous node, arrows nudge (Shift: 5 steps) or pan when nothing is selected, Ctrl/Cmd+0 fit, Ctrl/Cmd+1 actual size, Ctrl/Cmd+= and - zoom. In the text editor: Enter new line, Ctrl/Cmd+Enter or clicking elsewhere saves, Escape discards.

## Rendering and performance

Visible items only are painted (culling). Below 30 % zoom the scene switches to an overview: node boxes and connector lines batched by color into a few draw calls and recorded once per document (`OverviewCache`); labels and arrowheads are left out because they are unreadable at that size. Measurements are in `docs/flowchart/F3-editor-report.md`.

## Known limits (F3)

- Connectors are straight, elbow or curved and do not avoid unrelated nodes (obstacle-aware routing is F4). Manual waypoints are drawn but cannot yet be edited on the canvas.
- No edge-label editing on the canvas (properties panel only), no mini-map, no alignment guides, no swimlane drawing (lanes exist in the model; rendering in F4).
- Resizing uses the four corners; side midpoints are ports.
- Text has bold/italic/size/color from the style, not rich text.
- Screen readers get one labelled, tappable element per visible node (at most 150); edges are not announced.
