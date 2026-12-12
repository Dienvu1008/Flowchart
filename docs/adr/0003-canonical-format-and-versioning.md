# ADR-0003: Canonical JSON format and versioning

- Status: Accepted (F1). Full proposal: [../flowchart/canonical-format-proposal.md](../flowchart/canonical-format-proposal.md)

## Decision
1. The canonical form is JSON, UTF-8, produced by one encoder in `flowchart_engine`. The same document always yields the same bytes.
2. The document carries `"format": "flowchart"` and an integer `"formatVersion"`. A reader refuses a `formatVersion` newer than it knows (`UnsupportedFormatVersion`) and never re-serializes such a document. This mirrors LifeFlow's `DocumentBody.decode` rule (`FormatException('a newer document format')`).
3. Within a known version, unknown keys are kept in the model (`extensions` for known extension points, `unknown` for the rest) and written back, so an older minor reader does not erase newer additive data.
4. View state (zoom, camera, selection, panels, hover, temporary connection) is not part of the document.
5. Mermaid and diagrams.net are adapters. Neither is the model.
6. Migrations are pure functions `vN -> vN+1` over the decoded JSON map, each with a golden input and output test.

## Alternatives
- Mermaid text as canonical: no coordinates, ports, waypoints or sizes.
- Reuse a package's JSON (`diagram_editor` schema_version 2, Vyuh JSON): ties the format to a Flutter-bound model.

## Consequences
- We own the encoder, decoder and migrations, and need property tests for round trips and determinism.
