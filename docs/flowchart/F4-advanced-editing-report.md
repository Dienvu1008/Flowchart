# Phase F4: advanced graph editing (milestone report)

- Packages changed: `flowchart_engine` (obstacle router, layered layout, lane geometry, templates, diagnostics I001-I003), `flowchart_flutter` (routing integration, swimlanes, layout preview, bend points and labels on the canvas, search, trace, diagnostics panel, mini-map, subprocess hook, node and connector styling), `apps/flowchart_demo` (templates, search, check panel, mini-map, subprocess navigation).
- Same machine and phone as F3 (Windows 11, 16 GB; Galaxy Note10+, Android 12, 360x745 logical px).

## Scope completed

| Brief item | Where | Notes |
|---|---|---|
| Orthogonal routing around obstacles | engine `route/obstacle_router.dart`; controller | `auto` and `orthogonal` connectors without bend points go around other nodes with a 14-unit margin. A clear simple path is kept as is. Sparse grid from nearby node borders, A* with a bend cost, window grown up to twice. Per-edge budget (80 nodes in the window, 20,000 grid cells); beyond it, or when no path exists, the simple path is used (a connector is never dropped). |
| Curved routing | engine `BasicRouter` (F3) | Unchanged; not obstacle-aware. |
| Manual waypoints | controller, canvas, overlay | Selecting a connector shows its bend points and "+" handles; drag "+" to add, drag a point to move, double tap to remove, "Reset route" in the panel. With bend points a connector passes through them (no avoidance). "+" handles that would cover the middle of a short connector are hidden so the middle stays free for the label (finding below). |
| Auto layout | engine `layout/layered_layout.dart`; `showFlowchartLayoutSheet` | Sugiyama-style: loop edges found by DFS from Start nodes (kept in the document), longest-path ranks, invisible bend points for long edges (up to 40 ranks), barycenter sweeps keeping the best ordering, balanced placement across the flow. 4 directions. Preview on the canvas, try other directions, Apply (one undo step) or Cancel (no history). Without lanes the diagram keeps its top-left corner. Group frames refit; stale bend points cleared and listed. |
| Swimlanes | engine `layout/lanes.dart`; painter, hit test, panel | Bands stacked from 0 (rows or columns), title strip, alternating fills. Tap a title strip to select a lane; panel: title, width, color, move up/down, delete (steps stay), add lane, lane direction. A step dropped in another band joins that lane in the same undo step; a step added in a band belongs to it. Layout keeps steps in their lane and sizes lanes; it switches to the direction that runs along the lanes and says so. Cross-lane connectors are ordinary edges. |
| Subprocesses | controller `onOpenSubflow`; painter marker; demo | Subprocess steps show a box (with "+" when linked). "Create/Open subprocess" in the menu and panel call the host. The demo creates a linked flowchart, opens it, keeps the parent and its edits in memory, and returns with Back; the title shows the path. |
| Groups | F3, plus layout refit and group style | Collapse/expand is not implemented (see limits). |
| Advanced selection | controller, context menu | Select incoming path, outgoing path, connected part. |
| Search | engine `searchFlowchart`; controller; `FlowchartSearchBar` | Text, notes, tags, labels, conditions, titles; type filter; count; next/previous; matches outlined in amber, current one selected and centred; follows edits. |
| Diagnostics panel | `FlowchartDiagnosticsPanel` | Findings by severity with filters; tap selects and shows the items. Computed once per document version. New hints: I001 many crossings, I002 long connector (need the drawn routes), I003 overlapping steps. |
| Templates | engine `templates/templates.dart` | The 9 required templates, laid out by the layout engine; each is a canonical document with `extensions.template` metadata, so more can be added from JSON without engine changes. All 9 pass the process checks with no warning (two had dead ends at first; fixed). |
| Node customization | panel, painter, `flowchartIcons` | Fill, text and line colors, bold, italic, text size, icon (20 built-in names, host can supply its own), tags, note; connector color and width; group and lane fills; checks profile. |
| Mini-map | `FlowchartMiniMap` | Overview with the visible area; tap or drag moves the view. Shown in the demo's wide layout. |

## Tests executed

| Suite | Result |
|---|---|
| `flowchart_engine` analyze (`--fatal-infos`) and test | clean; **152 passed** (116 from F3 + 8 router + 18 layout + 7 templates + 3 hints; 3 layout tests added after the owner's hand test) |
| Engine purity script | OK |
| Layout mutation script (`tool/layout_mutations.ps1`) | 5 of 5 deliberate bugs detected (after fixing a test that could not fail, see below) |
| `flowchart_flutter` analyze and test | clean; **166 passed** (134 from F3 + 6 routing integration + 26 F4 features) |
| `flowchart_demo` analyze and widget tests | clean; **19 passed** |
| Integration tests on **Windows** | **10 of 10 passed** |
| Integration tests on **Android** (Note10+) | **10 of 10 passed** (before the theme equality fix; that fix changes no behaviour, only caching) |

Problems found while testing, all fixed:

1. Validation crashed on a node with a NaN position once I003 used the obstacle index (found by an existing S004 test). The index now ignores non-finite boxes.
2. The router had no bound per edge; a 5,000-node dense case did not finish. Budgets added.
3. Layout spent 13 s on a dense 1,000-node graph (nearly a million invisible bend points). Long edges beyond 40 ranks are left out of the ordering, and the ordering no longer builds maps each pass: 13 s to 15 ms.
4. A layout test meant to prove crossing reduction could not fail (its graph had no crossing to begin with); replaced, now shown to fail when the reduction is disabled.
5. Two templates had steps with no way out (P006). Fixed.
6. On a short connector the "+" handle covered the middle, so a double tap could not edit the label (seen on Windows). Fixed with a regression test.
7. The overview picture was re-recorded every frame because `FlowchartThemeData.of` makes a new theme each build and the theme had no value equality (present since F3, visible now). Fixed; regression test proven to fail without the fix.
8. Owner hand test on the phone: auto layout left shapes on top of each other on the sample. The layout ignored groups (a step outside the "Fulfilment" group was placed inside its box) and left annotations where they were (the note ended up over moved steps). The earlier no-overlap test only compared steps with steps, and its random diagrams had no groups. Fixed in the engine:
   - members of a group are kept next to each other in every rank, and groups keep one order across all ranks;
   - a pass then pushes outsiders out of each group box; it only ever moves things toward the end of the rank, so it settles (an earlier version that pushed both ways chased itself on one random diagram, to a width of 48,000);
   - an annotation in a group is laid out with the group, in the rank of its nearest member; another annotation keeps its place if free, else goes beside its nearest step or past the side of the diagram.
   New tests: the sample case in all 4 directions, a covered annotation, and a property test (25 random diagrams with nested groups and annotations x 4 directions) that checks step/step, annotation/step, group box/outsider and sibling group boxes. A wider probe of 200 diagrams x 4 directions found no overlap. 1,000 nodes with groups lay out in 60 ms (JIT).

## Performance

Engine (AOT, this PC; `benchmark/route_layout_aot.md`, `benchmark/result_aot.md`):

Final run (`route_layout_aot.md`; the per-edge columns include the probe's own checks). An earlier run of the same probe on the same machine was 30-40 % faster (spread grid 1,000: 667 ms total, p99 3.2 ms); the spread is load on the machine, so both are given.

| Case | Nodes | Edges | Layout ms | Obstacle routing of all edges: total ms, p50 / p99 / max per edge | Blocked connectors rerouted clear |
|---|---|---|---|---|---|
| process-shaped (generator overlaps nodes) | 1,000 | 1,223 | 6 | 19 ms; 1 us / 124 us / 0.8 ms | 0 of 44 (ends inside other nodes: simple path kept) |
| process-shaped | 5,000 | 6,124 | 31 | 285 ms; 2 us / 0.9 ms / 5.2 ms | 0 of 209 (same) |
| dense stress | 5,000 | 16,124 | 66 | 9.5 s; 95 us / 2.8 ms / 30 ms | 93 of 10,198 (crowded: budget falls back) |
| spread grid (open space, the router's case) | 1,000 | 1,000 | 6 | 906 ms; 0.5 ms / 4.8 ms / 10.7 ms | 817 of 971 (84 %) |
| spread grid | 5,000 | 5,000 | 61 | 4.8 s; 0.6 ms / 5.4 ms / 14 ms | 3,791 of 4,821 (79 %) |

Routing every connector of a large diagram takes seconds, so the editor never does: only connectors near the view are routed around obstacles, cached, and invalidated only by changes near them; hit tests and the zoomed-out overview use the cheap route; during a drag the simple route stands in and the full one follows on release. A test checks that a 600-edge diagram routes fewer than 300 connectors for a small view and none more when zoomed out.

Editor frame times, profile builds, 1,000 nodes (late = UI or raster over 16.7 ms):

| Device, scenario | UI p50/p90/p99 ms | Raster p50/p90/p99 ms | Late frames |
|---|---|---|---|
| Note10+, overview pan + zoom (after theme fix) | 5.3 / 7.7 / 15.1 | 9.8 / 16.9 / 39.5 | 28 of 243 |
| Note10+, overview, before the theme fix (two runs) | 10.8-11.3 / 14-16 / 23-28 | 10.4-10.8 / 17.6-19.1 / 38-43 | 41 and 46 of 242-243 |
| Note10+, actual size pan | 0.6 / 11.0 / 15.2 | 7.5 / 11.4 / 28.1 | 11 of 182 (5 and 12 in the two earlier runs) |
| Note10+, actual size node drag | 0.5 / 13.2 / 16.1 | 7.6 / 9.7 / 12.9 | 2 of 183 |
| Windows, overview pan + zoom | 3.6 / 5.2 / 7.7 | 3.2 / 3.8 / 4.6 | 0 of 242 |
| Windows, actual size pan | 0.2 / 5.5 / 6.1 | 2.4 / 3.1 / 3.5 | 0 of 182 |
| Windows, actual size node drag | 0.2 / 8.9 / 11.7 | 3.3 / 3.6 / 4.0 | 2 of 183 |

Run-to-run spread on the phone is visible (actual-size pan: 5, 12 and 11 late frames in three runs). The remaining overview lateness on the phone is raster time for about 2,000 shapes.

## Decisions

- Obstacle avoidance applies to `auto` and `orthogonal` connectors without bend points; bend points mean the user took control. The router never fails: it falls back to the simple path.
- Precise routes only for what is visible; cheap routes for everything else. Invalidation by the boxes of changed nodes.
- Layout is a proposal (`LayoutResult`) turned into one operation; the controller previews it inside an engine transaction, so Cancel leaves no history.
- Lanes must run along the flow; the layout chooses the matching direction rather than producing steps outside their bands.
- Subprocess storage and navigation belong to the host; the package only exposes the hook and draws the marker.

## Known limitations

- Group collapse/expand is not implemented (the model field exists).
- No alignment or snap guides to other nodes, no object snapping (only grid snap).
- Lanes are resized from the panel, not by dragging their border.
- Curved connectors and connectors with bend points do not avoid nodes.
- Long edges (over 40 ranks) are ignored when ordering ranks; very large tangled graphs may get more crossings.
- Keeping group members together can add crossings, and clearing group boxes can widen the diagram.
- With swimlanes, the layout keeps steps in their lanes but does not keep group boxes clear of other steps.
- Mermaid, draw.io, SVG and PDF are still F6.
- Screen readers: lanes, groups and connectors are not announced (nodes are).

## Remaining risks

1. Overview panning of 1,000+ node diagrams on the phone still has about 12 % late frames (raster).
2. The owner's hand test covered one phone (Note10+); Windows was checked by integration tests only.
3. The 40-rank and routing budgets are tuned on generated graphs; real diagrams may need adjustment.

## Exit gate (F4)

| Criterion from the plan | Status |
|---|---|
| Layout deterministic on shuffled input | met (test) |
| No node overlap | met after the owner's finding (finding 8): steps, annotations and group boxes (property tests, 15 + 25 seeds x 4 directions). With swimlanes, group boxes are not yet kept clear of other steps |
| Templates checked | met: all 9 pass process checks and have no overlap (tests). The plan said "golden layout tests"; positions are asserted indirectly (determinism, no overlap, lanes), not by golden files |
| Routing does not pass through unrelated nodes where a path exists | met for more than 95 % of blocked connectors in the property test; the rest fall back to the simple path and are counted |
| Manual waypoints survive a move when still valid | partial: bend points are kept on node moves (never dropped); validity is not re-checked |
| Swimlanes, subprocesses, search, diagnostics panel, templates, customization, mini-map | met (tests, Windows and Android runs) |
| Owner hand test | met: on the Note10+ the owner tested bend points, lanes and the properties panel, auto layout (after finding 8), search, templates, subprocess open and Back, and the check panel; all passed |

F4 is complete for the items above; group collapse, alignment guides and lane border dragging are left as listed.
