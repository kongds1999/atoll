# Atoll MCP 接入和提示词

先启动 Atoll。在 Codex、Claude 或 Cursor 的 MCP 设置中添加名为 atoll 的服务器，按客户端支持的方式选一种连接。

- **stdio** 使用本机 atoll 可执行文件的绝对路径，参数单独填 `mcp`，等价于 `atoll mcp`。从源码运行时可用仓库下的 `.derived/Build/Products/Debug/atoll`。
- **HTTP** 选择 Streamable HTTP，向 `http://127.0.0.1:47821/mcp` 发送 POST。用客户端的安全配置设置 `Authorization: Bearer <token>`，令牌来自 `~/Library/Application Support/Atoll/api-token`。不要把令牌写入提示词或仓库。

重新连接后，确认工具列表中有 `list_tasks`，试读一次看板。会话识别和传输细节见 [MCP 说明](MCP.md)。

## 可粘贴到项目指令的模板

```text
执行任务时主动维护 Atoll，无需等待提醒。
已知编号先用 get_task 核对，否则先用 list_tasks 查找。仅在没有对应任务时调用 create_task。
记住返回的 number，后续始终用同一编号调用 update_task。
每次同时写 status 和一句话 progress，说明实际进展。
开始和每次实质推进用 in_progress，例如“已复现问题，正在补测试”。
需要用户审阅时用 for_review，说明要审阅什么。实际完成后才用 done，写明结果。
labels 只写 bug、docs、blocked 等短标签，不放整句进度。无需修改时省略，修改时保留仍适用的标签。
先检查自动绑定。仅当任务未绑定且知道真实会话 ID 时才补传 session_id 和 session_source，绝不编造。
```
