# Phase F1: Feasibility and architecture evaluation

- Date: 2026-12
- Toolchain: Flutter 3.47.2 / Dart 3.13.2, Windows 11
- Evidence labels: **[tested]** I ran it here. **[source]** I read the package source or official docs. **[metadata]** pub.dev or GitHub API only. **[not examined]** no evidence gathered; do not rely on it.

## 1. Requirements that decide the choice

R1 pure-Dart engine with no Flutter import (brief, package A). R2 flowchart semantics separated from shapes. R3 deterministic canonical JSON with refusal of newer versions. R4 orthogonal routing that avoids unrelated nodes. R5 deterministic layered layout with cycles, 4 directions, lanes. R6 export (SVG, PDF, PNG) from the model, not a screenshot. R7 Windows and Android. R8 license accepted by LifeFlow ADR-0018. R9 maintainable by one owner.

## 2. Candidates

### 2.1 `diagram_editor` 2.0.0 (MIT) [source]
- Model and widgets are one package and depend on Flutter (`Offset`, `Alignment`, `Size`); only `meta`, `uuid`, Flutter as dependencies. Nodes are arbitrary widgets (`componentBuilder`), so a node is not a painted shape. Cannot satisfy R1 or R6 without a second model.
- Has: named ports with alignment anchors, connection validator, links with `direct`, `orthogonal`, `smooth` routing and editable joints, parent containers, snapshot undo/redo with transactions, clipboard, minimap, snap guides, culling, versioned JSON (`schema_version: 2`, rejects other versions), a 1,000-node benchmark example.
- Routing: no obstacle avoidance found (searching `lib/` for obstacle, avoid, A*, crossing returns nothing).
- Layout: `LayeredDiagramLayout` is about 70 lines. It assigns columns by longest path from a queue. For cycles it picks `remaining.first`, with no feedback-edge selection. It does no crossing reduction, supports left-to-right only, and has no lanes. Not enough for R5.
- Verdict: good reference for interaction design. Not a base for the engine.

### 2.2 Vyuh Diagram (`vyuh_diagram_*`) [metadata, tested resolution, vendor site]
- Core, types, JSON and SVG codecs and the Flutter canvas are Apache-2.0 and the core is headless Dart. Editor controls and "commercial toolkit extensions" are paid (Team US$2,999 per year, from the vendor pricing page) and are not on pub.dev, so they are not usable under ADR-0018 without an owner decision.
- 4.10.0 needs Dart ^3.14. **[tested]** here `flutter pub add vyuh_diagram_flutter` resolves to 3.13.0.
- The Flutter package pulls `mobx`, `listen`, `cryptography`, `web`, `material_ui`, `flutter_svg`, `file_selector`. That is a heavy dependency set and a state-management style (MobX) foreign to LifeFlow's Riverpod.
- Layout, flowchart diagnostics, swimlanes and a flowchart semantic model are not part of the free packages as far as the site and metadata show. **[not examined]** at source level.
- Verdict: not adopted. License-gated editor, SDK pin, heavy dependencies. The Apache core could be studied for design only.

### 2.3 `vyuh_node_flow` 0.32.0 and `node_flow` 0.2.2 (both MIT) [source/README]
- Both are node-graph editors in the React Flow style (workflow, pipelines). Bezier, smoothstep, step or straight edges. No obstacle avoiding routing, no auto layout, no swimlanes, no flowchart shapes.
- `node_flow` has zero dependencies beyond Flutter, but is version 0.2.x with 1 like and explicitly leaves persistence and undo to the app. `vyuh_node_flow` adds `mobx`, `http`, `json_annotation`; 0.x API.
- Both own their widget graph model inside Flutter.
- Verdict: technical node editors, not flowchart editors. Not adopted.

### 2.4 Others [metadata only]
`graph_flow` (node editor engine, MIT), `flutter_flow_chart` (MIT, flowchart widgets, Flutter-bound), `graphview` (MIT, layouts for display, not an editor, 518 likes), `fldraw` (0.1.0, no platform tags). **[not examined]** at source level. `graphview` is the only one with relevant layout code. It is a viewer and Flutter-bound, so its code cannot serve a pure-Dart engine.

### 2.5 Drawnix / Plait [metadata]
Both MIT, TypeScript. Drawnix is active (pushed 2026-12-09, about 15k stars); `plait` core has 11 stars, last push 2024-06. They are a web whiteboard stack (Angular/React plugins). Reuse in Flutter would require a WebView. Useful as an architecture reference (plugin model, board/element separation). **[not examined]** at source level.

### 2.6 React Flow / xyflow [metadata and public docs]
MIT, active (pushed 2026-12-10, about 39k stars), TypeScript. Benchmark for handles (ports), custom nodes, validation, minimap, keyboard. React-only runtime; usable here only through a WebView.

### 2.7 Mermaid [official docs read]
MIT, very active. Flowchart grammar: directions (TB, TD, BT, RL, LR), subgraphs, node shapes (about 12 classic plus 30 added in v11.3 with `A@{ shape: ... }`), edge types and labels, `classDef`, `style`, `linkStyle`, `click`. It carries no coordinates, ports, waypoints or sizes. Layout is chosen by the renderer (`dagre` by default). Conclusion: good interchange and AI-friendly text, lossy for visual data. Never canonical.

### 2.8 diagrams.net (draw.io) XML [not examined]
Known from general knowledge: `mxfile` with `diagram` elements whose content is often deflate+base64 compressed, `mxCell` with `style` strings, `source` and `target`. Needs `xml` (MIT) and `dart:io`'s zlib. To be verified with real sample files in F6 before promising fidelity.

## 3. WebView route [metadata]

| Package | Platforms tagged | Last release |
|---|---|---|
| `webview_flutter` 4.14.1 (official) | Android, iOS, macOS | 2026-07 |
| `webview_windows` 0.4.0 | Windows | 2024-02 |
| `flutter_inappwebview` 6.1.5 | Android, iOS, Windows, macOS, web | 2024-10 |

The official package does not support Windows. Windows needs a separate, older plugin on WebView2. A WebView needs a JavaScript bundle shipped offline, a Flutter-to-JS bridge, separate keyboard, IME and accessibility handling, and a second copy of the data model. The brief requires a spike proving rendering, keyboard, touch, bridge, persistence, accessibility and memory if this route is chosen. It is not chosen, so no spike was run.

## 4. Decision matrix

Scores: 0 fails, 1 weak, 2 adequate, 3 strong. Based on the evidence above, not on a benchmark.

| Criterion | Adapt `diagram_editor` | Vyuh Diagram (free) | WebView + JS engine | Native Dart engine + Flutter editor |
|---|---|---|---|---|
| R1 pure Dart engine | 0 | 2 (core headless) | 0 | 3 |
| R2 semantic vs shape | 1 | 1 | 2 | 3 |
| R3 deterministic format, refuse newer | 2 | 2 | 1 | 3 (owned) |
| R4 obstacle avoiding routing | 0 | 1 | 2 | 2 (to build, spike shows feasible) |
| R5 layered layout, cycles, lanes | 1 | 0 | 2 | 2 (to build, spike below) |
| R6 model-based export | 0 | 2 (SVG codec) | 1 | 3 |
| R7 Windows and Android | 2 | 2 | 1 | 3 |
| R8 license | 3 | 1 (editor paid) | 2 | 3 |
| R9 maintenance risk | 1 (one maintainer, 2.0 recent) | 1 | 0 | 1 (all ours) |
| Integration with LifeFlow contracts | 1 | 1 | 0 | 3 |

Decision: **native Dart engine with a Flutter editor we own** (ADR-0001). `diagram_editor` is kept as a design reference and as a fallback for the interaction layer only if the F3 editor core proves too costly; it is not a dependency.

Cost of this decision: more code to write (routing, layout, hit testing, gestures) and ownership of every bug. The mitigation is the milestone order (engine first, then editor) and pure-Dart testability.

## 5. Spike: layered layout and orthogonal routing in pure Dart

Code: `spikes/layout_routing/bin/spike.dart` (throwaway). Raw output: `spikes/layout_routing/spike_result.txt`. [tested, Dart 3.13.2, Windows, JIT, one run, no warm-up control]

Graph generator: seeded random "process spine plus extra edges" (extra edges can create cycles). Node width 120-160, height 60.

| Nodes | Edges | Layout ms | Layers | Feedback edges | Crossings before to after sweeps | Routing ms (sample) | Routed / failed | Overlap | Deterministic |
|---|---|---|---|---|---|---|---|---|---|
| 100 | 128 | 27 | 45 | 10 | 338 to 99 | 195 (118 edges) | 118 / 0 | 0 | yes |
| 500 | 648 | 179 | 168 | 40 | 6,137 to 2,518 | 3,156 (574 edges) | 574 / 0 | 0 | yes |
| 1,000 | 1,297 | 813 | 278 | 70 | 30,548 to 9,587 | 8,162 (583 edges) | 583 / 0 | 0 | yes |
| 1,000 dense | 1,995 | 10,983 | 389 | 352 | 356,567 to 85,571 | 70,520 (534 edges) | 534 / 0 | 0 | yes |
| 5,000 | n/a | not completed | | | | | | | stopped by me after minutes |

"Deterministic" means the same coordinates when nodes and edges are supplied in reversed order (ids sorted internally). Routing covered only downward edges, a sample of at most 600 edges; backward edges and side ports are not covered.

What this shows:
- Cycle removal, layering, crossing reduction and determinism work in plain Dart, and crossings fall by 3x to 4x with four sweeps.
- Layout time for realistic sizes is acceptable (about 0.2 s at 500 nodes, 0.8 s at 1,000). Dense graphs are not (11 s). The spike has known O(n²) parts (`queue.removeAt(0)`, per-sweep map copies), so this is a lower bound on what a tuned version does, not a limit.
- The grid A* router is the bottleneck: about 6 ms per edge at 500 nodes and 14 ms at 1,000, 130 ms in the dense case. It is correct (no failed routes, no overlap) but too slow to re-route a whole large diagram. Planned fix, not yet tested: route only edges whose endpoints or obstacles changed, search in a bounded window, use an orthogonal visibility graph instead of a uniform grid, cache by edge.
- The 5,000-node case was not measured. It must not be claimed as supported; F2 must measure it with the optimized implementation.
- Layer count (278 for 1,000 nodes) comes from the generator's long spine and is not a typical flowchart. Real process diagrams are wider and shallower. A second benchmark with realistic templates is needed in F2.
- Not covered by the spike: coordinate assignment quality (Brandes-Köpf), edge label placement, swimlane-constrained layering, nested groups, ports on all four sides.

## 6. Conclusion

The native route is feasible. Its main risks are routing speed and layout quality, both addressable inside the engine and both testable without Flutter. No spike is required for WebView because it was rejected on platform and data-ownership grounds.

Open items before F3: confirm draw.io samples (F6), decide Mermaid subset (F6), verify touch and gestures with a short Flutter spike at the start of F3 (needs the Android emulator or device).
