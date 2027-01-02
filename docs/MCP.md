# MCP

Atoll 作为 MCP 服务器，给任意支持 MCP 的本机 agent 接入任务看板。应用需要先打开。数据仍写进同一份 SQLite，看板和灵动岛会同步更新。

## 给 agent 的默认工作流程

执行任务时自动更新对应任务的进度和状态，无需等待用户提醒。先根据编号用 `get_task` 核对，编号未知时用 `list_tasks` 查找。只有没有对应任务时才调用 `create_task`，记住返回的 `number`，后续始终用同一编号调用 `update_task`。每次同时写 `status` 和一句话 `progress`，说明实际进展。

| 时机 | status | progress 示例 |
| --- | --- | --- |
| 开始处理 | `in_progress` | 正在复现侧栏点击无响应的问题。 |
| 每次实质推进 | `in_progress` | 已定位状态不同步的原因，正在补回归测试。 |
| 进入待审阅 | `for_review` | 修复已通过测试，等待审阅交互变化。 |
| 实际完成 | `done` | 已完成审阅并验证侧栏和列标题的行为一致。 |

`initialize.instructions` 和工具描述会提供这些指引。进度由执行任务的 agent 主动调用工具写入，Atoll 无法观察未上报的工作。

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

[客户端配置与可粘贴的提示词模板](agent-prompt.md)

`create_task` 和 `update_task` 接受 `"labels": ["bug", "blocked"]`。`list_tasks` 和 `get_task` 返回标签数组。省略保留，提供完整数组替换，`[]` 清空。标签只写短的关键信息，整句进度写入 `progress`。

| 工具 | 作用 |
| --- | --- |
| `list_tasks` | 列出任务，可按 `status` 筛选 |
| `get_task` | 按 `number` 读取任务 |
| `create_task` | 创建任务，可同时绑定会话 |
| `update_task` | 更新标题、进度、备注、状态或会话 |
| `move_task` | 切换状态，可同时写入一句话 `progress` 和会话 ID、来源 |
| `bind_session` | 绑定 agent 会话 |
| `delete_task` | 删除任务，编号不回收 |

状态值：`queued`、`in_progress`、`for_review`、`done`、`canceled`。

工具执行失败时返回普通结果，并设置 `isError: true`。找不到工具这类协议问题仍返回 JSON-RPC 错误。

## 自动绑定会话

`create_task`、`move_task`（包括移到 `in_progress`）和 `update_task` 都会尝试为未绑定的任务补上当前会话。状态、进度和绑定在一次写入中生效。

1. 未绑定时优先使用显式传入的 `session_id`。已绑定时，`update_task` 和 `move_task` 会忽略其他会话的绑定信息，照常更新任务。手动换绑请用 `bind_session`、`atoll bind` 或任务详情。`update_task` 的 `clear_session: true` 优先解绑，本次调用不会自动补绑。之后带身份的写入仍可补绑。
2. 两种传输都读取本次 `tools/call` 的 `params._meta`，识别客户端提供的 `session_id`、`sessionId`、`threadId` 或 `conversationId`。来源可用 `session_source`。这些扩展字段取决于客户端。
3. `atoll mcp` 还会使用本条 stdio 连接在 `initialize` 的 `params._meta` 或 `clientInfo` 中提供的上述 ID。否则从启动它的进程环境读取 ID。已知客户端名用于匹配来源，避免误用其他 agent 的变量。直接 HTTP 调用按请求独立处理，不复用其他请求的初始化信息，也不读取 Atoll 应用的环境。
4. 环境变量依次检查 `CODEX_THREAD_ID`、`CODEX_SESSION_ID`、`CURSOR_CONVERSATION_ID`、`CLAUDE_CODE_SESSION_ID`、`GEMINI_SESSION_ID`，跳过空值。普通 CLI 的 `create`、`move`、`update` 同样使用环境变量。`create` 和 `update` 的 `--session` 可显式指定 ID，`update` 只补绑未绑定的任务。

客户端可能只提供产品名和版本。它们、JSON-RPC 请求编号和传输连接标识都不能充当对话 ID。若任务未绑定且你知道真实会话 ID，请主动随工具调用传 `session_id` 和 `session_source`。没有真实 ID 时省略会话字段，任务照常更新，不生成占位 ID，也无需询问用户。

会话字段：`session_id`、`session_title`、`session_source`、`session_url`、`session_status`。`session_source` 可用 `grok-build`、`cursor`、`claude`、`codex`、`gemini`、`copilot`、`windsurf`、`custom`。`update_task` 和 `bind_session` 省略或传 `null` 的会话字段会保留原值。
