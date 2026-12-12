# ADR-0001: Build a native Dart engine and Flutter editor

- Status: Accepted (F1, 2026-12). Owner may overrule.
- Evidence: [../flowchart/F1-feasibility.md](../flowchart/F1-feasibility.md)

## Context
Three routes were compared: reuse a Dart/Flutter diagram package, host a JavaScript engine in a WebView, or build a native engine. The brief requires a pure-Dart engine (no Flutter), deterministic format, model-based export, Windows and Android, and licenses that pass LifeFlow ADR-0018.

## Decision
Build `flowchart_engine` (pure Dart) and `flowchart_flutter` (Flutter) ourselves. No diagram package is a dependency.

## Alternatives rejected
1. **Adapt `diagram_editor` 2.0.0 (MIT).** Its model is Flutter-bound and nodes are widgets, so there is no pure-Dart engine and no model-based export. Its layout is a column assignment without crossing reduction, cycle handling or lanes, and its routing has no obstacle avoidance. Kept as an interaction-design reference.
2. **Vyuh Diagram.** Editor controls and extensions are commercial and not on pub.dev. The free Flutter package pulls MobX and other heavy dependencies; 4.10.0 needs Dart 3.14 (resolves to 3.13.0 here). No flowchart layout or semantics in the free part.
3. **`vyuh_node_flow`, `node_flow`.** Node-graph editors, no routing around obstacles, no layout, no flowchart shapes, 0.x APIs.
4. **WebView with a JS engine (React Flow, Plait).** The official `webview_flutter` has no Windows support; Windows plugins are old (2024). It needs a bridge, a second data model, separate keyboard/IME/accessibility work. The brief demands a spike for this route; it was not run because the route is rejected on platform and data-ownership grounds.

## Consequences
- More code to own: routing, layout, hit testing, gestures, export.
- The engine is testable with `dart test` alone.
- No new third-party runtime dependency in the engine. Candidate dependencies for adapters (F6) must each pass ADR-0018 before use: `xml` (MIT) for draw.io, `pdf` (Apache-2.0) for PDF.
- Reconsider if the F3 editor-core estimate is exceeded by more than half; the fallback is to use `diagram_editor` for interaction only, behind the engine's model.
