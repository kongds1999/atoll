# MCP

Atoll 作为 MCP 服务器，给任意支持 MCP 的本机 agent 接入任务看板。应用需要先打开。数据仍写进同一份 SQLite，看板和灵动岛会同步更新。

## 传输

### stdio（推荐）

在 agent 的 MCP 配置里加入：

```json
{
  "mcpServers": {
    "atoll": {
      "command": "/usr/local/bin/atoll",
      "args": ["mcp"]
    }
  }
}
```

`atoll mcp` 使用换行分隔的 JSON-RPC，也接受 `Content-Length` 帧。回复沿用请求的帧格式。它读取 `~/Library/Application Support/Atoll/api-token`，再转发到正在运行的应用。

### Streamable HTTP

`POST http://127.0.0.1:47821/mcp`

请求头：

- `Authorization: Bearer <token>`
- `Content-Type: application/json`

通知返回 `202`。`GET /mcp` 返回 `405`。

## 工具

| 工具 | 作用 |
| --- | --- |
| `list_tasks` | 列出任务，可按 `status` 筛选 |
| `get_task` | 按 `number` 读取任务 |
| `create_task` | 创建任务，可同时绑定会话 |
| `update_task` | 更新标题、进度、备注、状态或会话 |
| `move_task` | 把任务移到另一个状态 |
| `bind_session` | 绑定 agent 会话 |
| `delete_task` | 删除任务，编号不回收 |

状态值：`queued`、`in_progress`、`for_review`、`done`、`canceled`。

会话字段：`session_id`、`session_title`、`session_source`、`session_url`、`session_status`。`session_source` 可用 `grok-build`、`cursor`、`claude`、`codex`、`gemini`、`copilot`、`windsurf`、`custom`。`update_task` 和 `bind_session` 省略或传 `null` 的会话字段会保留原值。

工具执行失败时返回普通结果，并设置 `isError: true`。找不到工具这类协议问题仍返回 JSON-RPC 错误。
