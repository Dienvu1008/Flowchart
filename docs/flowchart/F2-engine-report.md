# Phase F2: pure Dart engine (milestone report)

- Package: `packages/flowchart_engine` 0.1.0, about 2,650 lines in `lib/`, about 980 lines of tests.
- Toolchain used: Dart 3.13.2, Windows 11, 12 cores.

## Scope completed

| Brief item | Where | Notes |
|---|---|---|
| Graph model: document, nodes, ports, edges, groups, lanes, settings | `lib/src/model/` | Immutable. Stable ids. Semantic `type` and visual `shape` are separate fields. |
| Node types and shapes, custom types | `lib/src/types/registry.dart` | All 12 built-in types of the brief. Custom types and shapes through `withType` and `withShape`. Roles (`start`, `end`, `decision`, ...) drive diagnostics. |
| Graph operations | `lib/src/ops/` | 8 primitive operations plus `Batch`; each returns an exact inverse. `FlowCommands` builds move, resize, connect, delete, copy/paste, duplicate, group/ungroup, delete group with contents, add/reorder/remove lanes, move to lane. |
| Undo/redo | `lib/src/history/editor.dart` | Bounded history, transactions, rollback on failure. |
| Graph algorithms | `lib/src/graph/graph.dart` | Reachability, up/downstream trace, weak components, strongly connected components (iterative), cycles. Arrow heads decide flow direction. |
| Structural validation | `lib/src/validate/validator.dart` | `S001`-`S007`, with suggested-fix operations where a safe fix exists. |
| Process diagnostics and profiles | same | `P001`-`P011`; profiles `basic`, `process`, `strict`; custom profiles. |
| Deterministic serialization, versioning, migrations | `lib/src/codec/codec.dart` | See `canonical-format-proposal.md`. |
| Search | `lib/src/search/search.dart` | Text, notes, tags, edge labels, conditions, titles; type filter; offsets for highlighting. |
| Import/export contracts | `lib/src/interop/interop.dart` | Importer/exporter interfaces with loss reports; native JSON adapters. |
| Benchmark harness | `benchmark/bench.dart` | Results below. |
| Purity enforcement | `tools/check_engine_purity.dart`, `.github/workflows/ci.yml` | Fails on any non-allowed import or runtime dependency; shown to fail on `dart:io` and to pass again after restoring. |

Not in F2 by design: layout and routing (F4), `I001`-`I003` diagnostics (need routing), Mermaid/draw.io/SVG/PNG/PDF adapters (F6), Flutter (F3).

## Tests executed

| Check | Result |
|---|---|
| `dart analyze --fatal-infos` | no issues |
| `dart test` | **97 passed, 0 failed** (about 1 s) |
| `dart run tools/check_engine_purity.dart` | OK; verified to fail when `dart:io` is added |
| Mutation check (`tool/mutation_check.ps1`) | 5 of 5 deliberate bugs detected after one test was added (see below) |

What the tests cover: identity, immutability, type/shape separation, parallel edges, cycles, backward edges, rejected operations changing nothing, exact undo of node removal with incident edges, group/lane operations including nesting, clipboard across documents, transactions and rollback, bounded history. A property test applies 40 random operations to 25 random documents (more than 500 applied in total, asserted) and checks that undoing every step restores the original and redoing restores the result, byte for byte. Validation: each rule fires and does not fire when it should not; loops, several starts and several ends raise nothing. Codec: two golden strings, round trip of every field, 40 random documents round-tripped, unknown fields kept, newer version refused with raw text kept, migrations, 13 kinds of malformed input, duplicate ids, 600 fuzzed mutations and 300 wrong-type mutations that must never throw, a 100,000-node chain for stack safety.

Test quality finding: the first mutation run showed that reversing the node list in the encoder was **not** detected, because no test asserted list order with several items. A test for sorted lists was added and the mutation is now detected.

## Benchmark (AOT executable, medians in ms)

Full table: `packages/flowchart_engine/benchmark/result_aot.md`. Highlights:

| Case | Nodes | Edges | JSON KB | Encode | Decode | Move 100 nodes | Validate | SCC + components |
|---|---|---|---|---|---|---|---|---|
| process-shaped | 100 | 122 | 15 | 1.0 | 0.4 | 0.8 | 0.4 | 0.1 |
| process-shaped | 1,000 | 1,223 | 157 | 5.0 | 2.7 | 4.5 | 3.8 | 1.5 |
| process-shaped | 5,000 | 6,124 | 813 | 27.9 | 16.7 | 29.7 | 20.3 | 9.0 |
| dense stress | 5,000 | 16,124 | 1,283 | 50.7 | 43.0 | 47.6 | 43.6 | 19.1 |

Reading: every engine operation measured stays under about 51 ms at 5,000 nodes and 16,000 edges. Moving one node costs 0.3 ms at 5,000 nodes (the document is copied, so cost grows linearly with size). Limits of this evidence: one machine, one Dart version, no forced GC (the RSS column is noisy, including a negative value, and must not be read as memory use), JIT results not recorded, and generated graphs rather than user diagrams. Layout, routing, rendering, panning and zooming are not measured because they do not exist yet.

## Architecture decisions made in this phase

- Operations as values with exact inverses, instead of snapshots or mutable objects (uniform undo, replay, AI proposals, later sync).
- Equality of model classes is defined by canonical JSON, so "equal" and "serializes the same" cannot drift apart.
- `FlowOp` is a sealed class: all edits reduce to `Put*`, `Remove*`, `Set*` and `Batch`.
- Decode never repairs: duplicates, wrong types and unknown enum values are `Malformed`; structurally odd but well-formed documents load and are reported.
- Flow direction follows arrow heads (`backward` flows target to source), so reachability and diagnostics match what the user sees.

## Known limitations

See `packages/flowchart_engine/README.md`. In addition: the SDK constraint `>=3.5.0` was not tested on Dart 3.5; `RouteMode` and `waypoints` are data only; each move of a node does not yet adjust edge waypoints (a router's job in F4); the CI workflow was written but has not run on GitHub.

## Remaining risks

1. Routing speed (F1 spike) is still unresolved and is the next largest risk.
2. Whole-document operations copy maps; at 5,000 nodes a drag at 60 fps would call `moveNodes` about 60 times per second at roughly 0.3 ms each, which is acceptable, but a 20,000-node document is untested.
3. Search does not normalize accents (LifeFlow needs NFC for Vietnamese); the host must handle it or the engine must gain a normalizer without a dependency.
4. No Android device is available yet for F3 verification.

## Exit gate (F2)

| Criterion from the plan | Status |
|---|---|
| analyze clean, tests green, no forbidden imports (script) | met |
| Round trip and construction-order determinism | met (tests) |
| Newer version rejected and never re-encoded; malformed input never throws | met (tests, fuzz) |
| Node deletion order defined; inverse restores exactly | met (tests, property) |
| Parallel edges and cycles valid; every diagnostic rule tested both ways | met |
| Benchmarks for 100, 500, 1,000 and 5,000 nodes with machine and Dart version | met for the engine operations that exist; layout and routing deferred to F4 |

F2 is complete. Not committed or pushed: awaiting your go-ahead.
