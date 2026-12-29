# Atoll

本地 Mac 上的 agent 任务看板。应用常驻本机，任务存在 SQLite 里。任意本机 agent 通过 MCP 接入：stdio 命令是 `atoll mcp`，也可以 `POST http://127.0.0.1:47821/mcp`。未知来源会显示通用 fallback icon。

看板列：

- Queued
- In Progress
- For Review
- Done
- Canceled

没有任务的列会收成顶部的紧凑标题，点击后再展开。

每个任务有稳定编号（`#001`），并绑定对应 agent 会话。卡片上使用各产品官方 App 图标；未知来源显示通用 fallback icon。点开任务后，详情以和顶部刘海岛同一套深色圆角浮层从右侧展开，不挤压看板列表；详情里保留备注编辑区。刘海区域有 Dynamic Island：平时收成一条紧凑胶囊，悬停展开当前任务和少量状态；创建或完成任务时岛会展开提示，同时发系统通知。完整列表留在看板窗口。

## 为什么是这套技术

- **原生 SwiftUI + AppKit**：刘海几何、非激活浮层、菜单栏和系统通知都走系统能力，不套一层浏览器。
- **零第三方运行时依赖**：SQLite、Network.framework、UserNotifications 都是系统库。安装包小，启动快，后续升级不被外部框架绑死。
- **本地优先**：数据在 `~/Library/Application Support/Atoll/board.sqlite`，接口只监听 `127.0.0.1`。
- **MCP 接入**：`atoll mcp` 和 `POST /mcp` 把看板暴露成标准 MCP 工具。HTTP API、CLI、inbox 和 `atoll://` 深链仍可用。

这不是演示壳。任务创建、编号、会话绑定、状态流转、持久化和通知都走同一套存储。

## 运行

需要 macOS 15+，本机开发用 Xcode 26/27。

```bash
xcodegen generate
xcodebuild -scheme Atoll -configuration Debug -destination 'platform=macOS' build
open "$(xcodebuild -scheme Atoll -configuration Debug -showBuildSettings | awk -F' = ' '/TARGET_BUILD_DIR/ {print $2; exit}')/Atoll.app"
```

或直接：

```bash
./Scripts/run.sh
```

应用打开后，本地接口在 `http://127.0.0.1:47821`。

## 给 agent 用

先打开 Atoll，再把 MCP 配进 agent：

```json
{
  "mcpServers": {
    "atoll": {
      "command": "atoll",
      "args": ["mcp"]
    }
  }
}
```

工具：`list_tasks`、`get_task`、`create_task`、`update_task`、`move_task`、`bind_session`、`delete_task`。详见 `docs/MCP.md`。

也可以继续用 CLI 或把 JSON 丢进 `~/Library/Application Support/Atoll/inbox/`。

状态值：`queued` | `in_progress` | `for_review` | `done` | `canceled`

## 测试

```bash
xcodebuild -scheme Atoll -destination 'platform=macOS' test
```
