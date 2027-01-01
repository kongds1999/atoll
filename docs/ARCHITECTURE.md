# Architecture

Atoll is a local-first macOS app. The board, island, MCP server, CLI, and inbox all write through one SQLite database.

```
Agent MCP (stdio `atoll mcp` or POST /mcp)
        │
        ▼
 Local API  127.0.0.1:47821
        │
        ▼
   BoardStore  ──►  BoardDatabase (SQLite WAL)
        │
        ├── Board window
        ├── Notch island
        └── Create / review / complete island alerts (title clipped to 12 characters)
```

## Layers

- `Domain`: task, status, session models. No UI, no I/O.
- `Store`: SQLite schema, migrations, monotonic numbering.
- `Server`: loopback HTTP + SSE, plus MCP JSON-RPC at `POST /mcp`. Token required except `/v1/health`.
- `Notch`: screen geometry and a non-activating `NSPanel`. The panel is created once at the island's maximum size (plus shadow room) and never resizes; it only moves when screen parameters change. The island has four modes — collapsed (barely wider than the notch: one small symmetric wing per side, a status dot in the left wing, nothing on the right), hover (the pointer is on the notch, the island breathes out slightly and the active count fades into the right wing), peek (a compact priority glance, reached by clicking the island or pulling down from hover; pushing up or leaving with a grace delay dismisses it), and alerting. Peek is the island's only page: the full board lives in the main window, and the in-island mini-board was removed in v3 for duplicating it in a cramped form. The controller tracks the pointer against the live island rect, flips modes, and keeps mouse events passing through the panel's transparent margin. Fixed panel + in-SwiftUI morph follows the approach DynamicNotchKit and NotchKit use, implemented locally with no added dependency.
- `UI`: board, detail overlay, island. The island body stays opaque black with a SwiftUI shadow, its top edge flush with the screen; every mode, collapsed included, flares into the top edge with inverse (concave) corners, Alcove-style — there is no convex pill top. A single shape springs between per-mode target sizes (opening springier than closing) while each content layer stays pinned at its mode's size, clipped by the shape and cross-fading in place — text is never scaled and never relayouts mid-morph. Peek is a roughly 500pt glance with at most three priority rows (For Review, then In Progress, then Queued), sized by row count; rows open tasks in the main window. Detail uses the same material language as the board. Appearance can follow the system or lock to light or dark for the whole window. The notch island stays a dark HUD. Create, For Review, and complete announce only on the island. For Review cards do not show approve or return buttons.

## Numbering

`meta.next_number` only increases. Deleting a task does not recycle its number. Display format is `#001`.

## Session binding

A task stores:

- session id
- title
- source (`grok-build`, `cursor`, `claude`, `codex`, `gemini`, `copilot`, `windsurf`, `custom`)
- unknown sources fall back to `custom` and the generic icon
- known sources use the bundled official product icon, then the installed app icon
- URL
- session status
- last activity

Grok Build ids that start with `bc-` get a default `https://cursor.com/agents/<id>` URL.

## Evolution

New connectors should write through the API or inbox, not the UI. Schema changes go through `schema_version` migrations. The CLI stays a thin HTTP client so other languages can do the same.
