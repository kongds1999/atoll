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
- `Notch`: screen geometry, a spring-driven island panel, and a non-activating `NSPanel`. The island has four modes — collapsed, peek (a compact priority glance after a short hover dwell), alerting, and expanded (the mini-board, reached by clicking the peek or scrolling down on it; scroll up, the header chevron, or leaving with a grace delay steps back down). Springs are direction-aware: opening is springier than closing.
- `UI`: board, detail overlay, island. The island body stays opaque black; only the outer rim uses a progressive backdrop blur. Hovering the notch dwells briefly, then peeks: a roughly 500pt glance with at most three priority rows (For Review, then In Progress, then Queued), sized by row count. Clicking the peek or scrolling down on it expands to a compact board with the same columns, cards, and empty-column stack, its width fitted to the columns that exist; it shows three cards per column, scrolls the rest, and stays above the Dock. Content cross-fades with a slight rise while the chrome morphs — text is never scaled to fit — and the outer-rim blur mask is cached per mode and size bucket so animation frames do not recompute it. Detail uses the same material language as the board. Appearance can follow the system or lock to light or dark for the whole window. The notch island stays a dark HUD. Create, For Review, and complete announce only on the island. For Review cards do not show approve or return buttons.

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
