# Implementation plan and acceptance criteria (F2 to F8)

Principle: engine first, tested without Flutter. Each phase ends with a milestone report listing tests actually run.

## Package boundaries

`flowchart_engine` lib layout (proposed):

| Folder | Content |
|---|---|
| `model/` | Immutable `FlowchartDocument`, `FlowNode`, `FlowPort`, `FlowEdge`, `FlowGroup`, `FlowLane`, style value types, ids |
| `types/` | `NodeTypeRegistry`: semantic types, default shapes and ports, custom type registration |
| `ops/` | Operations (add, move, resize, connect, delete, group, lane moves, paste) as value objects with `apply` returning a new document and an inverse |
| `history/` | Undo/redo stack over operations, with transaction grouping |
| `graph/` | Traversal, reachability, components, cycle detection, tracing |
| `validate/` | Structural validation and the diagnostics rules with profiles |
| `route/` | Routers and obstacle model |
| `layout/` | Layered layout, direction transform, lane constraints |
| `codec/` | Canonical encoder and decoder, migrations |
| `interop/` | Mermaid and diagrams.net adapters returning `ImportResult` with a loss report |
| `render/` | Pure-Dart scene description (paths, text, boxes) used for SVG, and as the input for Flutter and PDF painters |
| `search/` | Text search and filters over a document |

`flowchart_flutter` consumes the document and operations only. It owns view state, gestures, painting, panels and keyboard. It must not re-implement graph rules.

Operations rather than mutable objects: the document stays immutable, undo is exact, and the same operations can later feed sync merge or AI proposals.

## Phases and acceptance criteria

### F2 Engine
Scope: model, registry, operations, undo/redo, graph utilities, structural validation, diagnostics (initial rule set), canonical codec with migration scaffold, search, import/export contracts, benchmark harness.
Acceptance:
- `dart analyze` clean; `dart test` green; no import outside the allowed list (checked by script).
- Round trip `encode(decode(x)) == x`; the same document built in two different operation orders encodes to the same bytes.
- Newer `formatVersion` is rejected and never re-encoded; malformed inputs give errors, never exceptions escaping the codec (property and fuzz tests).
- Deleting a node removes its incident edges in a defined order and the inverse operation restores them exactly.
- Parallel edges and cycles pass validation; diagnostics tests cover each rule in both directions (fires, does not fire).
- Benchmarks recorded for 100, 500, 1,000 and 5,000 nodes: decode, encode, update, validate, search, layout, routing (using realistic template-shaped graphs plus a dense stress graph), with the machine and Dart version.

### F3 Editor core
Scope: canvas, node and edge painting from the engine, selection, drag, resize, inline text edit, connection creation with ports, basic (straight/elbow) routing, pan/zoom, keyboard, touch, undo/redo UI, basic export, standalone demo.
Acceptance:
- Widget tests for every item in brief section 13.2 that belongs to this phase.
- Demo runs on Windows and on an Android emulator or device; checklist with actual results recorded. Android gestures verified on a device or emulator, not inferred.
- Document coordinates are the source of truth; a test changes zoom and checks the document is unchanged.
- First step of F3 is a short gesture spike (pinch, long-press, drag vs pan disambiguation, IME text editing) on Android.

### F4 Advanced editing
Orthogonal and curved routing with obstacle avoidance, waypoints, auto layout (4 directions) as a preview-then-apply undoable operation, groups, swimlanes, subprocess navigation, search UI, diagnostics panel with click-to-focus, templates, node customization, mini-map.
Acceptance: layout deterministic on shuffled input; no node overlap; golden layout tests for the 9 templates; routing never passes through unrelated nodes in test graphs where a path exists; manual waypoints survive a move when still valid.

### F5 LifeFlow integration
As ADR-0005. Done in a LifeFlow branch (not `main`) with its own PR. Acceptance: all brief 13.3 items that apply; LifeFlow baseline from F0 unchanged (856 infrastructure, 869 ui, application, domain, app suites) and all fitness functions green, with the two new packages in the license inventory.

### F6 Interop
Native JSON, Mermaid import/export, diagrams.net import, SVG, PNG, PDF. Acceptance: loss report for every lossy path; fixtures from real Mermaid and draw.io files; export built from the engine's scene, not a screenshot; compatibility report.

### F7 AI
Through LifeFlow's AI platform only (generate, explain, diagnose, to-tasks, to-document, lanes, mind map). Acceptance: proposals validated by engine and diagnostics before display; no write without approval; FF-ARCH-08 extended; offline editor unaffected.

### F8 Quality and release
Full suites, fitness functions, license report, Windows and Android checklists with recorded evidence, benchmark report, security and privacy review, docs, examples, API reference, release strategy.

## Diagnostics: initial rule set

| Id | Level (default `process` profile) | Fires when |
|---|---|---|
| `S001` duplicate id | error | two items of one kind share an id |
| `S002` missing endpoint | error | an edge refers to a node that does not exist |
| `S003` missing port | error | an edge names a port the node does not have |
| `S004` bad dimension | error | non-finite coordinate, or width or height not positive |
| `S005` bad group or lane reference | error | unknown group or lane id, or group parent cycle |
| `S006` unsupported field | error | critical field malformed |
| `P001` no start | warning | no node of type `start` |
| `P002` no end | warning | no node of type `end` |
| `P003` decision outputs | warning | a decision has fewer than two outgoing edges |
| `P004` unlabeled branch | warning | a decision has outgoing edges without label or condition |
| `P005` unreachable | warning | node not reachable from any start (only if a start exists) |
| `P006` dead end | warning | a non-end process node without outgoing edges |
| `P007` disconnected components | info in `basic`, warning in `process` | more than one weakly connected component |
| `P008` empty subprocess | warning | `sub` set and the target is known empty (host-provided check) |
| `P009` suspicious loop | info | a cycle with no decision node on it |
| `I001` crossings | info | crossings per edge above a threshold |
| `I002` long connector | info | route length above a multiple of the straight distance |
| `I003` density | info | nodes per area above a threshold |

Multiple starts, multiple ends, loops and disconnected parts are never errors in any built-in profile.

## Risks carried into F2

1. Router performance (spike: 6 to 130 ms per edge with grid A*). Mitigation in ADR-0004; measured in F2.
2. 5,000-node scale is unproven; do not promise it before measurement.
3. Layout quality beyond crossing reduction (coordinates, labels, lane constraints) needs iteration with golden tests.
4. Android verification needs an emulator or device that is not present yet.
5. Whole-body sync review may annoy users with large diagrams; revisit after F5 with real use.
