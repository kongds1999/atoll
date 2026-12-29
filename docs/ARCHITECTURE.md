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
        └── Create / complete notifications
```

## Layers

- `Domain`: task, status, session models. No UI, no I/O.
- `Store`: SQLite schema, migrations, monotonic numbering.
- `Server`: loopback HTTP + SSE, plus MCP JSON-RPC at `POST /mcp`. Token required except `/v1/health`.
- `Notch`: screen geometry and a non-activating `NSPanel`.
- `UI`: board, detail overlay, island. The island body stays opaque black; only the outer rim uses a progressive backdrop blur. Detail uses the same dark rounded overlay surface as the island.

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
