# Local API

Base URL: `http://127.0.0.1:47821`

Auth: `Authorization: Bearer <token>`  
Token file: `~/Library/Application Support/Atoll/api-token`

`GET /v1/health` does not require a token.

## Tasks

- `GET /v1/tasks`
- `POST /v1/tasks`
- `GET /v1/tasks/:number`
- `PATCH /v1/tasks/:number`
- `POST /v1/tasks/:number/status` body `{ "status": "in_progress" }`
- `DELETE /v1/tasks/:number`

创建和 PATCH 支持字符串数组 `labels`，列表和单条任务均返回该字段。省略时保留原标签，传数组整体替换，传 `[]` 清空。中英文逗号和换行分隔标签，去除首尾空白、空项和重复项。

CLI 示例为 `atoll create --title "检查接口" --labels bug,docs` 和 `atoll update 12 --labels ""`。用 `atoll list` 或 `atoll show 12` 查看。

Create body:

```json
{
  "title": "做任务看板",
  "labels": ["docs"],
  "progress": "正在接本地接口",
  "detail": "备注，可随时改",
  "status": "queued",
  "session": {
    "id": "bc-xxxx",
    "title": "Mac agent 任务看板",
    "source": "grok-build",
    "url": "https://cursor.com/agents/bc-xxxx",
    "status": "running"
  }
}
```

`source` 可用：`grok-build`、`cursor`、`claude`、`codex`、`gemini`、`copilot`、`windsurf`、`custom`。未知值会落到 `custom`，界面显示通用 fallback icon。

`PATCH /v1/tasks/:number` 可以只改 `detail` 备注。

Inbox 目录接受同样的任务草稿 JSON，或带 `number` + `patch` 的更新信封。

## MCP

`POST /mcp` 接受 JSON-RPC。stdio 入口是 `atoll mcp`。工具和传输见 `docs/MCP.md`。

## Events

- `GET /v1/events` Server-Sent Events。只推送当前变化，不保存历史记录。
