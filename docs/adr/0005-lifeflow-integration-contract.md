# ADR-0005: LifeFlow integration contract (direction, not yet implemented)

- Status: Proposed (F1). Becomes Accepted at the start of F5 after owner review. Evidence: [../flowchart/F0-audit-report.md](../flowchart/F0-audit-report.md).

## Direction
1. **Own aggregate**, not a `DocumentBody` block and not a new `DocumentKind`. Tables: `flowcharts` (id, workspace, title, body text, version, trash and sync columns shared with other records) and `flowchart_revisions` (immutable, one per save, as `document_revisions`). Links to tasks, events, goals follow the `document_links` pattern.
2. **Application contracts** `FlowchartService` and `FlowchartQueries` shaped like `DocumentService` and `DocumentQueries`: results are `CommandResult`, failures returned, no Drift types.
3. **All writes** through `CommandGateway` with a `FlowchartCommandHandler` that stores the body as the engine's canonical JSON. Version check, audit, outbox, event log and dedupe come from the gateway.
4. **Unknown newer format**: the app shows the flowchart as unreadable and never writes over it, as `DocumentView.isUnreadable` does.
5. **Registry**: register the new kinds in `record_kinds.dart` so export, restore, trash and sync include them. The existing guard test forces this.
6. **Sync policy v1**: add the kind to `_reviewedFields` with the body as a whole-value review field. The newer body stays; the other becomes a "changes to review" item; every save is a revision, so nothing is lost. Node-level merge only if proven safe later.
7. **Schema cost**: a new record kind raises `recordSchemaVersion` (27 now) and older builds show "update needed" until updated. ADR-0135 avoided that for PDFs by hiding a kind in the body. Chosen here: pay the cost, because a separate aggregate gives separate revisions, links and trash, which the brief requires. Owner to confirm at F5 start.
8. **Search**: a new FTS5 table plus triggers and catch-up, following `search_index.dart`.
9. **AI**: new `AiPurpose` values and context items through the existing ports; proposals are the canonical JSON, validated by the engine and diagnostics, shown for approval, applied through the gateway with `aiProvenance`; FF-ARCH-08 must cover the new paths.
10. **Resource references**: the engine holds `{type, id}` pairs as opaque data. LifeFlow resolves them in the active workspace only, as `linkTargets` does.
11. **UI**: replace the "New flowchart" placeholder (`fab-new-flowchart`) in the Documents speed dial. `ui` must not import LifeFlow `domain` (FF-ARCH-04); `flowchart_flutter` is an allowed dependency.
