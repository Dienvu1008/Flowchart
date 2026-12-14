# Phase F3: Flutter editor core (milestone report)

- Packages: `packages/flowchart_flutter` 0.1.0 (new), `packages/flowchart_engine` (basic routing and `rollbackTransaction` added), `apps/flowchart_demo` (new).
- Toolchain: Flutter 3.47.2, Dart 3.13.2. Host: Windows 11, 16 GB RAM, 12 cores.
- Android device: Samsung Galaxy Note10+ (SM-N975F), Android 12 (API 31), arm64, 1440x3040 px; density override 640, so Flutter sees 360x745 logical px at device pixel ratio 4.0. Connected over wireless debugging.

## Scope completed

| Brief item (F3) | Where | Notes |
|---|---|---|
| Canvas, pan, zoom | `canvas.dart`, `view_transform.dart` | Mouse wheel at cursor, middle button and Space + drag, trackpad pinch/pan, one-finger pan, two-finger pinch. Document coordinates are the source of truth; a test changes zoom and pan and checks the saved JSON is unchanged. |
| Node rendering | `painters.dart`, `shapes.dart` | All 13 built-in shapes; semantic type and shape stay separate; custom shapes via `ShapeRegistry.withShape`. |
| Edge rendering | `painters.dart`, engine `route/routing.dart` | Straight, elbow, curved; waypoints; arrowheads per direction; dashed and dotted lines; labels; parallel edges spaced; self loops. |
| Port rendering | overlay painter | Ports shown on hover and on selected nodes. |
| Selection | controller, canvas | Tap, Shift/Ctrl add and toggle, rectangle (mouse drag; long press then drag on touch), select all, Tab navigation. |
| Drag and drop | canvas, palette | Move nodes and groups (one undo step per drag, snapping, Escape cancels); palette drag onto canvas. |
| Resize | controller, canvas | Corner handles, minimum size, opposite corner fixed, one undo step. |
| Inline editing | `NodeTextEditor` | Double tap/click, F2 or Enter; multi-line; Ctrl/Cmd+Enter or tap outside saves; Escape discards; canvas shortcuts inactive while typing. |
| Connection creation | controller, canvas | Drag from a port; drop on a node (router picks the port) or on a port (both recorded); invalid targets refused; one undo step. |
| Basic routing | engine `BasicRouter` | See limits. |
| Keyboard | canvas | Shortcut list in `packages/flowchart_flutter/README.md`; Ctrl and Cmd both work. |
| Touch | canvas, hit test | Larger touch targets; long press menu; pinch cancels a drag; node body wins over nearby ports when small on screen. |
| Undo/redo UI | toolbar, shortcuts | |
| Context menus | `context_menu.dart` | Right click and long press; host can replace it. |
| Properties panel | `properties_panel.dart` | Node text, note, type, shape, fill; edge label, condition, connector, arrows, line; group and document title; commits on focus loss (one undo step per edit). |
| Basic export | `export.dart` | PNG from the model with the same painter (not a screenshot), light or dark export theme, transparent option, size capped at 16,000 px. |
| Standalone demo | `apps/flowchart_demo` | Save/open canonical JSON files (atomic write; newer-version and damaged files listed but not opened or overwritten), PNG export, JSON copy/paste, diagram check with click-to-focus, light/dark, wide and narrow layouts. |
| Localization, RTL, accessibility | `strings.dart`, semantics | All strings replaceable; canvas works inside RTL; visible nodes announced with type, text and selected state; toolbar buttons labelled; 48 px touch targets checked by tests. |

## Tests executed

| Suite | Result |
|---|---|
| `flowchart_engine`: `dart analyze --fatal-infos`, `dart test` | no issues; **116 passed** (97 from F2 + 18 routing + 1 rollback) |
| `tools/check_engine_purity.dart` | OK |
| `flowchart_flutter`: `flutter analyze`, `flutter test` | no issues; **134 passed** (unit 40, canvas 62, widgets 22, group move 8, strings 2) |
| `flowchart_demo`: `flutter analyze`, `flutter test` | no issues; **15 passed** |
| Integration tests on **Windows** (`integration_test/editor_test.dart -d windows`) | **8 of 8 passed** (the narrow-screen sheet test returns early on the wide layout and checks nothing there) |
| Integration tests on **Android** (Note10+, debug build) | **8 of 8 passed** (final version of editor_test.dart); performance test run separately in profile mode, passed |

Problems found by running on the device, not by host tests:

1. **Small selected nodes could not be moved or edited by touch.** At the fitted zoom (0.36) a node is about 50x25 px, smaller than the 20 px port targets around it, so a finger in the middle grabbed a port. Fixed: inside a node a port or handle wins only when it is closer than the node's center. Regression test added. Both failing device tests then passed.
2. **Zoomed-out panning was slow** (see below). Fixed with the overview rendering.
3. **The demo re-encoded the whole document on every frame** to show its "unsaved" dot, because it listened to view changes too. Fixed by computing it once per document, and not during a drag.
4. On Windows a test assumed a single text field; the wide layout has more. Test corrected.

## Performance (profile builds, 1,000 nodes, 999 edges)

Late frame = UI or raster thread over 16.7 ms (60 Hz budget). Commands: `flutter drive --profile ... perf_test.dart`.

| Device, scenario | UI ms p50 / p90 / p99 | Raster ms p50 / p90 / p99 | Late frames |
|---|---|---|---|
| Note10+, whole diagram, pan + zoom, before optimization | 49.9 / 68.8 / 87.5 | 60.9 / 71.3 / 91.3 | 195 of 195 |
| Note10+, same, after overview rendering | 31.5 / 37.5 / 55.0 | 9.8 / 13.3 / 26.3 | (old metric) |
| Note10+, same, after the demo fix | 10.2 / 12.0 / 20.5 | 10.0 / 14.8 / 29.6 | 19 of 242 |
| Note10+, actual size, finger on a node (a node drag), before the demo fix | 0.5 / 35.4 / 41.8 | 7.1 / 10.1 / 12.7 | 35 of 182 |
| Note10+, re-run after all fixes: whole diagram, pan + zoom | 9.3 / 12.5 / 22.7 | 9.5 / 14.4 / 30.8 | 22 of 240 |
| Note10+, re-run: actual size, pan | 0.6 / 9.4 / 18.3 | 7.7 / 10.7 / 17.4 | 6 of 181 |
| Note10+, re-run: actual size, node drag | 0.5 / 11.0 / 13.2 | 8.1 / 11.1 / 16.7 | 3 of 184 |
| Windows, whole diagram, pan + zoom | 3.2 / 6.9 / 10.0 | 2.2 / 4.2 / 7.7 | 0 of 242 |
| Windows, actual size, pan | 0.3 / 4.6 / 9.6 | 1.9 / 4.1 / 7.0 | 0 of 181 |
| Windows, actual size, node drag | 0.2 / 4.5 / 11.6 | 2.3 / 4.0 / 8.2 | 1 of 184 |

Breakdown of one frame's painting at actual size, measured on the device: scene 3.56 ms, overlay 0.07 ms, semantics 0.05 ms, route lookups 0.33 ms (Windows: 0.46 / 0.01 / 0.01 / 0.09).

Reading and limits of this evidence:
- The first Android "actual size" row was intended as a pan but measured a node drag, before the fix for finding 3. The corrected run (pan and drag measured separately) was first interrupted when the phone's screen turned off and wireless debugging stopped responding; it was repeated with the screen kept awake and is the "re-run" rows.
- Semantics were enabled during the device runs (reported by the test), so the numbers include accessibility work.
- The pointer events are synthesized by the test driver. They exercise the real engine, renderer and text input, but not a person's fingers.
- One device, one run per row. Debug-build numbers (about 140 ms per frame) are not used.

## Architecture decisions in this phase

- Routing geometry lives in the engine (pure Dart, tested without Flutter); the Flutter package only draws it. Routes are cached per edge and recomputed only when the edge, its nodes or its parallel group change.
- The controller owns view state; the document changes only through engine operations. Gestures run inside engine transactions, so a drag or resize is one undo step and Escape rolls it back with no history (`FlowchartEditor.rollbackTransaction`, added to the engine).
- One painter draws the screen and exports, so exports match the screen without screenshots.
- Overview rendering below 30 % zoom, justified by the measurement above (raster 61 ms to 10 ms).
- Hit-test sizes are screen pixels divided by zoom, larger for touch; node body beats nearby ports inside the node.

## Known limitations

Listed in `packages/flowchart_flutter/README.md` (no obstacle-aware routing, no on-canvas waypoint or edge-label editing, no mini-map, no alignment guides, lanes not drawn yet, corner-only resize, plain text styles, edges not announced to screen readers) and the engine README.

## Remaining risks

1. Overview pan and zoom on the phone still has 22 of 240 late frames (p99 raster 31 ms); acceptable for now, to be revisited with the F4 rendering work.
2. Wireless debugging dropped during long runs; a cable would make device runs reliable.
3. Gradle's template memory settings froze the host twice; the demo now caps Gradle at 2 GB. LifeFlow's own Android build may need the same care.
4. Touch use by a person (accidental pans, IME behavior with Vietnamese input, long-press timing) has not been tried by hand; see the checklist.

## Verification checklists

### Windows (evidence: integration tests and widget tests above)

| Check | Status |
|---|---|
| App builds and runs (debug and profile) | verified |
| Mouse: select, move, resize, connect, rectangle select, wheel zoom, middle/Space pan, right-click menu | verified by widget tests; move, connect, menu and export also by integration test on Windows |
| Keyboard shortcuts | verified by widget tests |
| Wide layout: palette, toolbar, canvas, properties | verified (demo widget tests; integration run on Windows) |
| PNG export | verified on Windows |
| Frame times with 1,000 nodes | verified, 0-1 late frames |
| High-DPI rendering | widget test at device pixel ratio 2; not checked on a real high-DPI monitor |
| Checked by a person | not done |

### Android (evidence: integration tests on the Note10+)

| Check | Status |
|---|---|
| App builds, installs and runs (debug and profile) | verified |
| Tap select, drag move, undo | verified (after fix 1) |
| One-finger pan, two-finger pinch zoom, document unchanged | verified |
| Double tap edit with the text input path, save on tap outside, one undo step | verified (after fix 1) |
| Drag from a port to connect | verified |
| Long press menu and its action | verified |
| Narrow layout, shapes sheet adds a node | verified |
| PNG export on device | verified |
| Overview pan + zoom with 1,000 nodes | verified, 19 of 242 late frames |
| Pan and node-drag performance with 1,000 nodes at actual size | verified, 6 of 181 and 3 of 184 late frames |
| On-screen keyboard with Vietnamese input, by hand | verified by the owner: natural; a slight lag noticeable on close attention, judged acceptable (debug build) |
| Checked by a person | done by the owner on the Note10+ (debug build), see owner feedback below |

### Owner feedback (Note10+, debug build)

| Topic | Feedback | Action |
|---|---|---|
| Vietnamese typing and in-node editing | Natural; slight lag on close attention, acceptable | none (debug build; recheck in release) |
| Accidental pans or drags | Did not happen. Nodes, ports and corners are easy to hit once zoomed in enough, which is expected | none |
| Pinch zoom | Fine, natural | none |
| Text and button size | Good enough; zoom when needed | none |
| Moving a node | Dragging the body works and feels natural | none |
| Moving a group | Not possible in practice | fixed, see below |

Group move fix: a group could only be grabbed by its frame line or its (invisible when untitled) title strip, and in the sample diagram the steps drawn inside "Fulfilment" were not members of the group, so moving it moved only the frame. Now a tap on an empty spot inside a group selects the innermost group, and a move button (four arrows) appears centered above it, clear of the corner handles and ports (below the group when above is off screen). Dragging it moves the group with its nodes and nested groups as one undo step; dragging an empty spot inside a group still pans. The sample's members were corrected. Tests: 8 widget tests (`group_move_test.dart`) and one device test; device run 9 of 9 passed. An updated debug build was installed for the owner.

## Exit gate (F3)

| Criterion | Status |
|---|---|
| Widget tests for the F3 items of brief 13.2 | met (rendering, editing, connection, ports, dragging, resizing, multi-select, shortcuts, touch, pan/zoom, hit testing, rerouting on move, undo/redo, properties, responsive, export) |
| Demo runs on Windows and Android with recorded results | met |
| Zoom does not change the document | met (tests) |
| Android gestures verified on a device | met for the listed gestures (synthesized input); hand testing open |
| Android large-diagram editing performance | met (re-run) |

F3 is complete. The owner tried the debug build on the Note10+; his one finding (moving a group) is fixed and covered by tests.
