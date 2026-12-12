# Phase F0: Repository audit and baseline

- Date: 2026-12 (audit run on the machine of the owner, Windows 11, Flutter 3.47.2, Dart 3.13.2)
- Audited: `https://github.com/Dienvu1008/LifeFlow`, `main` at `172dd76` ("Merge UX19: a PDF as a document of its own (ADR-0135)")
- Audit clone: `D:\Workspace\LifeFlow` (read-only; working tree clean after the audit)
- Raw logs: [baseline/](baseline/)

## 1. Starting state

| Item | Finding |
|---|---|
| Flowchart workspace | `D:\Workspace\Flowchart` is an empty git repo on `main`, no commits, remote `https://github.com/Dienvu1008/Flowchart.git`. |
| LifeFlow checkout | None existed locally. Cloned to `D:\Workspace\LifeFlow` for the audit. |
| LifeFlow README | Stale. It says "pre-P01 scaffold"; the code is about 190k lines of Dart and `docs/adr` holds 135 ADRs. Code and ADRs were used as the source of truth, not the README. |
| Toolchain | Flutter 3.47.2 / Dart 3.13.2 (same Flutter version CI pins). Windows desktop, Android SDK 36 and Visual Studio 2026 are installed. No Android device or emulator was connected at audit time. |

## 2. Test baseline (before any modification)

| Suite | Result | Notes |
|---|---|---|
| `foundation` | 18 passed | `dart test` |
| `time_kernel` | 94 passed | |
| `domain` | 189 passed | |
| `application` | 22 passed | |
| `infrastructure` | 856 passed, 5 skipped, 0 failed | 2 min 49 s. `dart analyze`: no issues. |
| `ui` | 869 passed, 1 skipped, 0 failed | 5 min 13 s including analyze. `flutter analyze`: no issues. |
| `lifeflow_app` | 72 passed, 2 skipped, **1 failed** in the full run | `flutter analyze`: no issues. |
| FF-ARCH-01, 04, 06/09, 08, 07 (+ self-test), 10 | all OK | FF-ARCH-07: 176 shipped packages, all with accepted licenses. FF-ARCH-10: 44 raw UI strings, none above baseline. |

Baseline failure to remember: `apps/lifeflow_app/test/assistant_integration_test.dart`, "Settings → Assistant: this platform's models, the cloud off, a key kept out of sight", failed in the full run (`ai-model-qwen3.5-2b-q4km` key not found) and **passes when run alone** (2/2). It is order- or timing-dependent and unrelated to this work. It was not modified. Any later red result in that test must be compared against this note.

Two first-run problems were caused by the audit itself, not by the code: running `dart run tools/fitness/ff_arch_06_09.dart` (which starts the infrastructure tests) in parallel with `dart test` locked `sqlite3mc.dll`, so the first infrastructure run aborted before any test ran. It was rerun alone. `flutter pub get` regenerated three tracked Windows plugin-registrant files; they were reverted.

Not run at F0: the Supabase pgTAP and REST contract stages of CI (need Docker and a local Supabase stack), and any Android run.

## 3. Architecture as implemented

### 3.1 Packages and dependency rules

```
foundation -> (uuid)                       pure Dart
time_kernel -> foundation                  pure Dart
domain -> foundation, time_kernel          pure Dart (FF-ARCH-01)
application -> domain, foundation          pure Dart; ports + view models
infrastructure -> application, domain, ... Drift, sqlite3mc, http, pdfrx_engine, crypto
ui -> application, foundation              Flutter, Riverpod, go_router (FF-ARCH-04: no domain/infrastructure/drift imports)
apps/lifeflow_app -> everything            composition root
```

Package sizes (Dart lines, tests count files): foundation 469, domain 5,016, application 4,572, infrastructure 81,318 (69 test files), ui 91,091 (85 test files), app 4,746. All dependencies between LifeFlow packages are `path:`. There is no Dart pub workspace.

### 3.2 Mutation path

- `CommandGateway.execute(Command, CommandHandler)` (application `ports.dart`; `DriftCommandGateway` in `infrastructure/command_gateway.dart`).
- Order inside the gateway: idempotency pre-check on `operationId`; **authorize before domain**; one Drift transaction with in-transaction version re-read and optimistic check (`expectedVersion`), `handler.apply`, audit row (with `aiProvenance` for approved AI changes), outbox row, shared-space `changed_by` stamp, event log, dedupe row; events dispatched after commit.
- A domain rejection aborts the transaction and surfaces as `validationFailed`; a version mismatch as `versionConflict`.
- The service layer (`DriftDocumentService`) builds a `Command` from `ProfileStore.commandContext()` and calls the gateway. UI never touches Drift.

### 3.3 Documents (closest existing analogue)

- `domain/documents.dart`: `DocumentBody` is LifeFlow's own block format with deterministic `encode()`; `decode()` throws `FormatException('a newer document format')` for `v > documentFormatVersion` (currently 2). Callers show such a body as unreadable and never write over it. This is exactly the "unknown newer format" rule the Flowchart format needs.
- `application/documents.dart`: `DocumentService` (create, save, rename, move, trash, restore, restoreRevision, link, unlink) and `DocumentQueries` (watchTree, document, revisions, revisionContent, linksOf, trashed, documentsOf, linkTargets, backlinks, linkCandidates). Failures are returned as `CommandResult`, not thrown.
- Revisions: every save writes exactly one immutable `document_revisions` row (whole title and body). Restore of a revision writes a new revision. Revisions sync as append-only.
- `DocumentKind` precedent (ADR-0135): a PDF became a *document kind* stored inside the body (`"kind":"pdf"`), explicitly to avoid a new schema version, because a new record schema makes older builds stop applying new records until updated.
- Ordering: `order_key.dart` (fractional order keys) for tree siblings.
- Trash: a soft delete (`deletedAt`) with subtree; restore brings back the same rows.

### 3.4 Sync, conflicts, export

- Every user record kind is registered once in `infrastructure/record_kinds.dart` (`RecordKind`: JSON read/write, parser, table name). Export, validation, restore, undo and clean-install restore all iterate this registry; a guard test fails if a table is neither registered nor deliberately excluded.
- `domain/sync_merge.dart`: per-kind merge as a pure function of base, local and server JSON. It is never global last-writer-wins (LF-INV-SYNC-003). For `document`, a body changed on both sides keeps the newer and records a review item ("Changes to review"); each side's save is a revision, so nothing is lost. `deletedAndEdited` is also a review reason. Revisions are append-only kinds.
- `recordSchemaVersion` and `currentSchemaVersion` are both 27. Migrations are an `if (from < N)` chain in `app_database.dart` (up to 26 steps seen). A new record kind raises `recordSchemaVersion`, which makes older builds say "update needed".
- Search: FTS5 virtual tables (`documents_fts`, `tasks_fts`) filled by triggers that note changed rows (`search_pending`) and a Dart catch-up that indexes NFC-normalized text. Adding Flowchart text means a new FTS table (or extending the documents one) plus triggers and a catch-up path.
- Export and restore: `profile_export.dart`, `profile_restore.dart`, `export_archive.dart`, all registry-driven.

### 3.5 AI platform and governance

- Application ports: `AiContextBuilder`, `AiHistoryService` (sessions, messages, proposals), `AiAssistant`, `AiSetupService`, `AiEngine`. Purposes today: `planDay`, `fixConflict`, `askDocument`, `chat`.
- `DataClassification` (public, personal, ...) and an egress checkpoint enforced by FF-ARCH-08 (no Restricted item toward cloud AI; only the router builds assistant requests). Approved AI changes carry `aiProvenance` into the audit row (ADR-0082).
- A Flowchart AI feature must add purposes and context items to these ports, and route proposals through `AiProposalView` approval. No new provider abstraction is needed or allowed.

### 3.6 Fitness functions that a new package must satisfy

- FF-ARCH-01 has a **hard-coded list** of pure packages (`foundation`, `time_kernel`, `domain`). A new pure package is not scanned until added.
- FF-ARCH-04: `ui` may not import `domain`, `infrastructure` or Drift. `ui` re-reads domain types through `application` re-exports. A Flutter package such as `flowchart_flutter` can be a UI dependency, but `ui` must not import LifeFlow `domain`.
- FF-ARCH-06/09 (atomic set per handler, authorize before domain) and FF-ARCH-08 (AI egress) are tagged tests that new handlers and AI paths must join.
- FF-ARCH-07 reads `apps/lifeflow_app/pubspec.lock` (hosted and git sources) against a reviewed inventory, `tools/fitness/license_inventory.txt`. Each new package needs an inventory row and a verified-sources row (ADR-0018 rule 4/5).
- CI installs Flutter 3.47.2 and runs each package by directory. A new package needs a CI step.

### 3.7 Existing visual-document plans (relevant to scope)

- ADR-0132 (UX16): the Documents "+" speed dial already lists **New flowchart**, **New mind map**, New sketch, New flashcards. They show "… coming in a later version". The Flowchart entry is `fab-new-flowchart` in `packages/ui/lib/src/documents/documents_screen.dart`, with strings `docNewFlowchart` and `docComingSoon`.
- `docs/roadmap/p07-plan.md` and `docs/testing/p06-exit-gate.md`: mind maps, flowcharts and a drawing board are "a later 'visual documents' phase, after a spike". The owner decides their place.
- Existing graph/canvas code: none reusable. `CustomPaint` appears only in the calendar grid; `InteractiveViewer` only in the item-file viewer. `grep` finds no graph, layout or routing code. Mind map: UI placeholder only.
- No existing generic resource-reference type. Documents link to items through a typed `DocumentItemType { task, event, goal }` plus a `document_links` table and `[[…]]` links in the body. `ResourceRef(workspaceId, entityType, entityId)` exists in `ports.dart` but is the authorization key, not a user-facing link.

## 4. Component inventory: reuse, extend, avoid

| Need | Existing component | Decision for F5 |
|---|---|---|
| Command path, atomic writes, idempotency, version check | `CommandGateway`, `CommandHandler` | Reuse as is. Add a `FlowchartCommandHandler`. |
| Revisions | `document_revisions` pattern (immutable, one per save, restore writes a new one) | Reuse the pattern. Evidence supports it; do not invent another. Table decision is open (section 6). |
| Conflict handling | `sync_merge.dart`, "Changes to review" | Reuse. Add the Flowchart kind to `_reviewedFields` (whole-body review) first. Node-level merge only if proven safe. |
| Deterministic encoded body, newer-format rejection | `DocumentBody.encode/decode` | Copy the contract (not the code) into the Flowchart format. |
| Trash, restore, export, restore-from-export | `RecordKind` registry | Register new kinds. The guard test will force completeness. |
| Search | `search_index.dart` FTS5 + NFC | Extend. |
| Authorization and workspace isolation | `AuthorizationService`, `ProfileStore.commandContext()` | Reuse. Resource references must resolve inside the active workspace, as `linkTargets` does. |
| AI | `AiContextBuilder`, `AiHistoryService`, proposals, egress checkpoint | Extend with new purposes. |
| Order keys | `domain/order_key.dart` | Candidate for stable ordering of lanes and list members; the engine itself must not import it (engine stays dependency-free). |
| Canvas, graph, routing, layout, diagram export | none | Build, or adopt (F1). |

## 5. Dependency and license inventory (current LifeFlow)

- Policy: ADR-0018 (accepted: MIT, Apache-2.0, BSD, MPL-2.0 with conditions; AGPL excluded; LGPL only if no equivalent; unknown licenses rejected; narrow exceptions for desugar, PDFium, llama.cpp). Enforced by FF-ARCH-07, currently green with 176 entries.
- Relevant existing deps: `drift`, `sqlite3` (sqlite3mc), `flutter_riverpod`, `go_router`, `flutter_quill`, `pdfrx`, `uuid`, `crypto`, `cryptography`, `archive`, `http`, `intl`. `pdf` 3.13.1 (Apache-2.0) is a dev dependency of `infrastructure` only. No SVG, XML or graph library is shipped today.

## 6. Open points for the owner (material decisions)

1. **Where the reusable packages live.** The reusable packages are independent of LifeFlow, and `D:\Workspace\Flowchart` (remote `Dienvu1008/Flowchart`) is the natural home. LifeFlow depends only on `path:` packages inside its repo, and its CI and FF-ARCH-07 read a lockfile. Options: (a) develop in the Flowchart repo and consume from LifeFlow through a git dependency pinned to a commit; (b) copy or subtree the packages into `LifeFlow/packages`; (c) develop only in LifeFlow. Default if there is no answer: (a), because it keeps the packages genuinely independent and FF-ARCH-07 already supports git sources. Nothing in LifeFlow changes until F5.
2. **Own aggregate versus a new `DocumentKind`.** The brief requires an own aggregate. ADR-0135 shows the cost: a new record kind bumps `recordSchemaVersion` and older builds show "update needed" until updated. That cost is acceptable but should be a conscious choice. Default: own aggregate with its own tables, as specified.
3. **Replace the "coming later" placeholder.** The "New flowchart" speed-dial entry is a UI change in `packages/ui`. It belongs to F5 only.

## 7. Technical risks

| Risk | Evidence | Mitigation |
|---|---|---|
| Newest Vyuh Diagram needs a newer Dart than LifeFlow | `vyuh_diagram_*` 4.10.0 require Dart `^3.14.0`; LifeFlow and this machine use 3.13.2. F1 check: `flutter pub add vyuh_diagram_flutter` resolves to the older 3.13.0 here, so it is usable only in an older release line. | Recorded in F1 evaluation. (F0 first said "unusable"; that was too strong.) |
| Record schema bump hits older builds | ADR-0135 reasoning | Decide in F5; keep the body versioned and tolerant. |
| Whole-body review is a weak conflict story for a large diagram | `_reviewedFields` keeps newer, queues the other | Acceptable initial policy per brief; keep both revisions recoverable. |
| Search needs FTS and triggers for a new table | `search_index.dart` | Plan an `flowcharts_fts` or an extension of the existing indexer in F5. |
| Heavy suites collide on `sqlite3mc.dll` when run in parallel | Observed at F0 | Run LifeFlow suites sequentially. |
| Flaky app test in the full run | Baseline | Record, do not touch. |
| No Android device attached | `flutter devices` | Needed for F8 verification, and for touch checks in F3. Start an emulator or connect a device before F3 exit gate. |

## 8. Candidate package scan (data verified from pub.dev on the audit date; feature depth is NOT yet verified)

| Package | Version / published | License | Platforms tagged | Dart SDK req. | Notes from metadata only |
|---|---|---|---|---|---|
| `vyuh_diagram_core` / `_types` / `_codec_json` / `_codec_svg` / `vyuh_diagram_flutter` | 4.10.0, 2026-12-08 | Apache-2.0 | Android, Windows | **^3.14.0** | Flutter package depends on `mobx`, `listen`, `cryptography`, `web`, `material_ui`, `flutter_svg`, `file_selector`. The vendor site states that editor controls and "commercial toolkit extensions" are paid (Team US$2,999/year); those packages are not on pub.dev. |
| `node_flow` | 0.2.2, 2026-09-28 | MIT | Android, Windows | >=3.11 | Only depends on Flutter; 1 like. React Flow-style canvas. |
| `vyuh_node_flow` | 0.32.0, 2026-08-30 | MIT | Android, Windows | ^3.9 | Depends on `mobx`, `flutter_mobx`, `equatable`, `json_annotation`, `http`; 170 likes. |
| `diagram_editor` | 2.0.0, 2026-12-04 | MIT | Android, Windows | >=3.11 | Depends on `meta`, `uuid`, Flutter. Describes named ports, editable links, undo/redo and versioned JSON. 184 likes. |
| `graph_flow` | 1.1.0, 2026-11-28 | MIT | Android, Windows | ^3.3 | Node editor engine; Flutter only. |
| `graphview` | 1.5.1, 2025-10-17 | MIT | Android, Windows | >=2.17 | Layout display (tree, layered); 518 likes; viewer, not an editor. |
| `flutter_flow_chart` | 4.1.1, 2025-12-17 | MIT | Android, Windows | >=3.3 | Flowchart elements, `uuid`, Flutter; 198 likes. |
| `fldraw` | 0.1.0, 2025-07-27 | MIT | none tagged | n/a | Early; low points. |
| `xml` (for diagrams.net import) | 7.2.0 | MIT | Android, Windows | n/a | Candidate parser. |
| `pdf` (for PDF export) | 3.13.1 | Apache-2.0 | Android, Windows | n/a | Already a dev dependency of LifeFlow `infrastructure`. |

Mermaid, Drawnix/Plait and React Flow have not been examined yet (F1).

## 9. F0 exit gate

| Criterion | Status |
|---|---|
| Actual architecture audit | Done (sections 3, 4). |
| Existing component inventory | Done (section 4). |
| Existing test baseline | Done, with one flaky app test recorded (section 2). Supabase stages and Android not run. |
| Dependency and license inventory | Done for the current app; candidate scan started (sections 5, 8). |
| Graph-related package research | Metadata only. Feature-level verification moves to F1. |
| Technical risks | Done (section 7). |
| Reusable components | Done (section 4). |
| No unrelated modifications | LifeFlow tree clean. Only new files are under `D:\Workspace\Flowchart\docs\flowchart`. |

Phase F0 is complete. Phase F1 (feasibility, spikes, ADRs) is next.
