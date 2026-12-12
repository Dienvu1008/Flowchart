# ADR-0002: Repository and package layout

- Status: Accepted (owner decision, 2026-12: develop in the Flowchart repository)
- Related: ADR-0001; LifeFlow ADR-0018, ADR-0004

## Decision
The `Flowchart` repository (`github.com/Dienvu1008/Flowchart`) is the home of the reusable packages. Layout:

```
packages/
  flowchart_engine/   pure Dart. No Flutter, Drift, Supabase, Riverpod, LifeFlow.
  flowchart_flutter/  Flutter. Depends only on flowchart_engine and Flutter.
apps/
  flowchart_demo/     standalone demo (Windows, Android). Depends on both.
docs/                 ADRs, specs, reports
spikes/               throwaway code, never imported
tools/                repository checks
```

- `flowchart_engine` depends on nothing but the Dart SDK. Test dependencies only: `test`, `lints`.
- Dependency rule is checked by a script in `tools/` (imports in `lib/` of the engine must be `dart:core`-level libraries, `dart:math`, `dart:convert`, `dart:typed_data`, `dart:collection`, and the package itself). It runs in CI.
- LifeFlow consumes the packages through a **git dependency pinned to a commit** (`path:` is not usable across repositories, and the LifeFlow license scan already reads git sources from `pubspec.lock`). LifeFlow-specific code (aggregate, handlers, tables, AI purposes, resource resolution, UI wiring) stays in LifeFlow's existing layers, as the brief requires. Nothing in LifeFlow changes before F5.
- SDK constraint: `>=3.5.0 <4.0.0` for the engine (matches LifeFlow's pure packages). The Flutter package follows the Flutter version LifeFlow pins (3.47.2).
- Versioning: `0.x` until the F8 exit gate. Each LifeFlow integration pins a commit.

## Alternatives
- Copy packages into `LifeFlow/packages`: simple for LifeFlow CI but breaks independence and doubles maintenance.
- Develop only in LifeFlow: contradicts the reusable-product goal.

## Consequences
- LifeFlow's FF-ARCH-07 inventory must list the two packages when they are added in F5.
- LifeFlow's FF-ARCH-01 list of pure packages is for packages inside LifeFlow; the engine's purity is checked by this repository's own script.
