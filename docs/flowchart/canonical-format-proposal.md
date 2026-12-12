# Canonical Flowchart JSON: proposal (format version 1)

Status: proposal for F2. It becomes the specification when the F2 encoder and its tests exist; this file is then updated to match the code.

## 1. Encoding rules

| Rule | Detail |
|---|---|
| Text | UTF-8, no BOM, `\n` only, no insignificant whitespace in the stored form (a pretty form exists for humans and diffs). |
| Key order | Object keys sorted by Unicode code point, at every level. |
| Lists | Order is meaningful only where stated; otherwise sorted by `id` (nodes, edges, groups, lanes by `order` then `id`). Waypoints and port lists keep their order. |
| Numbers | Coordinates and sizes are finite doubles rounded to 3 decimals. Whole values print without a fraction (`120`, not `120.0`). `-0` prints `0`. NaN and Infinity are rejected on write and read. Versions and counts are integers. |
| Defaults | A field equal to its default is omitted. `null` is never written; absence means null. |
| Ids | Non-empty strings, unique per kind inside a document, opaque and stable. Generated through an injectable `IdGenerator`. Length at most 64, characters `[A-Za-z0-9_-]`. |
| Time | UTC ISO-8601 with `Z`, millisecond precision. |
| Limits | Defaults: 20,000 nodes, 60,000 edges, text 10,000 characters, document 20 MB. Exceeding a limit is a structural error. |

## 2. Top level

```json
{
  "format": "flowchart",
  "formatVersion": 1,
  "id": "fc_01",
  "title": "Order handling",
  "description": "",
  "createdAt": "2026-12-01T08:00:00.000Z",
  "updatedAt": "2026-12-01T09:30:00.000Z",
  "settings": { "profile": "basic", "direction": "tb", "grid": 20 },
  "nodes": [], "edges": [], "groups": [], "lanes": [],
  "extensions": {}
}
```

- `version` (the aggregate's optimistic-lock counter) is **not** in the document. The host owns it. This keeps equal content equal bytes regardless of how often it was saved.
- `updatedAt` is also host-supplied on save and is excluded from the content hash used to detect "nothing changed".
- `profile` selects the diagnostics profile (`basic`, `process`, `strict`; custom names allowed).

## 3. Node

```json
{
  "id": "n1", "type": "decision", "shape": "diamond",
  "text": "Paid?", "note": "Check the ledger",
  "x": 240, "y": 120, "w": 140, "h": 80,
  "ports": [
    { "id": "in", "dir": "in", "anchor": "top" },
    { "id": "yes", "dir": "out", "anchor": "bottom", "label": "Yes" },
    { "id": "no", "dir": "out", "anchor": "right", "label": "No" }
  ],
  "group": "g1", "lane": "l1",
  "style": { "fill": "#FFFFFF", "stroke": "#222222", "text": "#111111" },
  "tags": ["billing"],
  "refs": [ { "type": "task", "id": "t_9" } ],
  "sub": { "flowchartId": "fc_02" },
  "extensions": {}
}
```

- `type` is the semantic type (`start`, `end`, `process`, `decision`, `input`, `output`, `document`, `database`, `subprocess`, `connector`, `manualOperation`, `annotation`, or a custom id such as `acme.review`). `shape` is the visual shape and is independent. When `shape` is omitted, the registered default of the type applies. An unknown `type` or `shape` is kept and drawn with a fallback shape, with an info diagnostic. It is not an error.
- `ports` may be omitted; then the type's default ports apply (generated at load, not stored).
- `anchor`: `top`, `right`, `bottom`, `left`, or `{ "ax": -1..1, "ay": -1..1 }` relative to the node.
- `refs` are opaque `{type, id}` pairs. The engine never resolves them.
- `sub.flowchartId` links to another flowchart; the host decides whether the target exists and is authorized.

## 4. Edge

```json
{
  "id": "e1", "from": "n1", "fromPort": "yes", "to": "n2", "toPort": "in",
  "label": "Yes", "condition": "paid == true",
  "route": "orthogonal", "waypoints": [ { "x": 300, "y": 200 } ],
  "dir": "forward",
  "style": { "stroke": "#222222", "width": 2, "dash": "solid" },
  "extensions": {}
}
```

- `route`: `straight`, `elbow`, `orthogonal`, `curved`, or `auto` (default). `dir`: `forward` (default), `backward`, `both`, `none`.
- `fromPort` and `toPort` are optional; when absent, the router chooses a port. When present they must exist on the node (structural error otherwise).
- Parallel edges and cycles are valid. Two edges may share the same endpoints and ports.
- `waypoints` are document coordinates. They are hints; see ADR-0004.

## 5. Group and lane

```json
{ "id": "g1", "title": "Checkout", "parent": null, "collapsed": false, "x": 0, "y": 0, "w": 400, "h": 300, "style": {} }
{ "id": "l1", "title": "Finance", "orientation": "horizontal", "order": 0, "size": 160, "style": {} }
```

- A group's members are the nodes whose `group` equals its id. Groups nest through `parent`; a cycle of parents is a structural error. Bounds are stored so an empty group keeps a shape; the editor recomputes them from members when members move.
- A lane's band position is derived from `order` and the sizes of earlier lanes, so lanes never overlap and cannot be inconsistent with stored bounds. All lanes of a document share one `orientation`.

## 6. Reading rules

1. Read the JSON. If `format` is not `flowchart`, reject.
2. If `formatVersion` is greater than the reader's, return `Unsupported` carrying the original text. The host shows it read-only or as unreadable and must not write it back.
3. If it is lower, run migrations in order, each pure and tested.
4. Parse known fields; keep unknown keys in `unknown` per object and write them back.
5. Validate structure. Errors are returned as diagnostics with severity `error`; a document with structural errors can still be loaded for repair in a "damaged" state, never silently fixed or dropped.
6. Write via the one encoder and compare bytes in tests: `encode(decode(x)) == x` for canonical `x`.

## 7. Not in the document

Zoom, camera position, selection, active tool, open panels, hover, in-progress connection, layout previews, undo history. Persisting any of these needs a stated product requirement and a separate per-device store.
