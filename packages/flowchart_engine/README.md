# flowchart_engine

Pure Dart engine for flowcharts: a directed graph model, edit operations with exact undo/redo, validation and process diagnostics, a deterministic JSON format, search, and interchange contracts. No Flutter, storage or host dependency (ADR-0002). Basic connector routing (straight, elbow, curved, waypoints, parallel spacing, self loops) is included; obstacle-aware routing and automatic layout arrive in phase F4. The Flutter editor is `flowchart_flutter`.

## Quick start

```dart
import 'package:flowchart_engine/flowchart_engine.dart';

final registry = NodeTypeRegistry.builtIn();
final commands = FlowCommands(registry, RandomIdGenerator());
final editor = FlowchartEditor(
  FlowchartDocument(id: 'fc1', title: 'Orders', createdAt: DateTime.now().toUtc()),
  context: OpContext(registry),
);

final start = commands.addNode(editor.document, 'start', const Point(0, 0), text: 'Start');
editor.apply(start.op);
final check = commands.addNode(editor.document, 'decision', const Point(0, 120), text: 'In stock?');
editor.apply(check.op);
editor.apply(commands.connect(editor.document, start.id, check.id).op);

editor.undo();                       // the edge is gone, the node stays
final text = encodeFlowchart(editor.document);   // canonical JSON
final result = decodeFlowchart(text);            // Decoded | Unsupported | Malformed
final findings = validateFlowchart(editor.document, profile: DiagramProfile.process);
```

## Concepts

| Concept | Where |
|---|---|
| Immutable document, nodes, ports, edges, groups, lanes | `FlowchartDocument`, `FlowNode`, `FlowPort`, `FlowEdge`, `FlowGroup`, `FlowLane` |
| Semantic type vs visual shape, default ports, custom types | `NodeTypeRegistry`, `NodeTypeDefinition`, `NodeRole` |
| Edits as values with exact inverses | `FlowOp` (`PutNode`, `PutEdge`, `RemoveNodes`, `Batch`, ...) |
| Editor-level commands (move, group, duplicate, paste, lanes) | `FlowCommands` |
| Undo/redo and transactions | `FlowchartEditor` |
| Traversal, cycles, components | `FlowGraph` |
| Structural errors, process warnings, profiles | `validateFlowchart`, `DiagramProfile`, `Diagnostic` |
| Canonical JSON, versions, migrations | `encodeFlowchart`, `decodeFlowchart`, `CodecOptions` |
| Search | `searchFlowchart` |
| Port positions, connector geometry, path measurement | `portPoint`, `resolveEnds`, `BasicRouter`, `RoutedPath` |
| Import/export contracts with loss reports | `FlowchartImporter`, `FlowchartExporter`, `LossItem` |

## Guarantees

- Documents are immutable. An operation either applies completely or throws `OperationRejected`; a rejected operation changes nothing.
- Every applied operation returns an exact inverse. Undoing every step restores the original document byte for byte (property-tested).
- `encodeFlowchart` is deterministic: keys sorted, lists sorted by id (lanes by order), numbers rounded to three decimals, defaults omitted. Content built in a different order encodes to the same text.
- `decodeFlowchart` never throws. A newer `formatVersion` yields `Unsupported` with the untouched text; it is never re-encoded. Unknown fields in a known version are kept and written back.
- Cycles, parallel edges, several starts and several ends are valid. Process rules report them only as configurable warnings or hints.
- The engine never resolves `ResourceRef` values; hosts do, with their own authorization.

## Commands

```
dart pub get
dart analyze
dart test
dart run benchmark/bench.dart                      # JIT
dart compile exe benchmark/bench.dart -o bench.exe  # realistic numbers
powershell -File tool/mutation_check.ps1            # proves tests catch deliberate bugs
dart run ../../tools/check_engine_purity.dart       # from repo root: dart run tools/check_engine_purity.dart
```

## Known limits (F2)

- No automatic layout yet (F4). `BasicRouter` ignores unrelated nodes, so a connector can cross one; `orthogonal` is drawn like `elbow` until F4.
- Search matches by code unit with platform case folding; it does not normalize accents. Hosts that need that should normalize text first.
- Diagnostics `I001` to `I003` (crossings, long connectors, density) need routing and are not implemented.
- Draw order follows id order; there is no z-order field in format version 1.
- `sdk: >=3.5.0` is declared but only Dart 3.13.2 has been exercised.
