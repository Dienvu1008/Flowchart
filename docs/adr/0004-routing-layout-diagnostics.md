# ADR-0004: Routing, layout and diagnostics approach

- Status: Accepted (F1). Evidence: spike in [../flowchart/F1-feasibility.md](../flowchart/F1-feasibility.md) section 5.

## Decision
**Coordinates.** The document coordinate system (a plane of doubles, y down) is the source of truth. The renderer applies a view transform. No screen coordinates in the engine.

**Layout.** Sugiyama-style layered layout, as pure functions `(graph, options) -> positions`:
cycle removal by DFS over sorted ids (feedback edges kept as real edges, drawn as backward edges) -> layering -> dummy nodes for long edges -> crossing reduction by barycenter sweeps with stable tie-breaks -> coordinate assignment -> direction transform (TB, BT, LR, RL). Determinism comes from sorting by id before every ordering step and from no use of hash iteration order or `Random`. Swimlanes constrain a node's cross-axis band. Layout never writes to the document; it returns a proposal that the editor applies as one undoable operation (F5 of the brief). The spike showed crossings fall 3x to 4x with four sweeps and equal output for reversed inputs.

**Routing.** Router interface `route(edge, obstacles, options) -> List<Point>` with implementations: straight, elbow (one or two bends, tried first), orthogonal with obstacle avoidance, curved (Bezier control points derived from the orthogonal or straight result). Orthogonal avoidance uses a bounded-window search with a bend penalty. The spike's uniform grid A* is correct but too slow (6 to 130 ms per edge); the implementation must use an orthogonal visibility graph or equivalent and re-route only edges touched by a change. Manual waypoints are stored in the edge; when a node moves, a waypoint is kept only if the result stays valid, otherwise the edge falls back to automatic routing and the diagnostics report it. Self-loops and parallel edges get fixed offset rules.

**Diagnostics.** A rule list `Diagnostic rule(Document, Profile)`. Three severities: `error` (structural, data integrity), `warning` (process), `info`. A `DiagramProfile` enables, disables or re-levels process rules, so a loop, multiple starts or disconnected parts are never errors by default. Each result has a stable `ruleId`, severity, message key, affected node/edge ids and an optional suggested fix object. Messages are keys plus parameters, so the UI localizes them.

## Consequences
- Needs a performance benchmark harness in F2 with realistic templates before any claim for 1,000 or 5,000 nodes.
- Layout quality beyond layering (coordinate assignment, labels) is explicitly an iteration target, with golden-layout tests.
