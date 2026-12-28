# Atoll

本地 Mac 上的 agent 任务看板。应用常驻本机，任务存在 SQLite 里，Grok Build / Cursor / Claude 等会话通过本地接口或 `atoll` 命令更新状态。

看板列：

- Queued
- In Progress
- For Review
- Done
- Canceled

每个任务有稳定编号（`#001`），并绑定对应 agent 会话。刘海区域有 Dynamic Island：平时收起，悬停展开；状态变化时岛会展开提示，同时发系统通知。

## 为什么是这套技术

- **原生 SwiftUI + AppKit**：刘海几何、非激活浮层、菜单栏和系统通知都走系统能力，不套一层浏览器。
- **零第三方运行时依赖**：SQLite、Network.framework、UserNotifications 都是系统库。安装包小，启动快，后续升级不被外部框架绑死。
- **本地优先**：数据在 `~/Library/Application Support/Atoll/board.sqlite`，接口只监听 `127.0.0.1`。
- **可演化接口**：版本化 HTTP API、CLI、inbox 投递、`atoll://` 深链。以后加新的 agent 连接器，不用改看板本身。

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

```bash
# 构建 CLI
xcodebuild -scheme AtollCLI -configuration Debug -destination 'platform=macOS' build

atoll create --title "做任务看板" --progress "正在接本地接口" --session bc-xxxx --session-title "Mac agent 任务看板"
atoll move 1 --to in_progress
atoll update 1 --progress "看板已能显示会话绑定"
atoll move 1 --to for_review
```

也可以把 JSON 丢进 `~/Library/Application Support/Atoll/inbox/`。

状态值：`queued` | `in_progress` | `for_review` | `done` | `canceled`

## 测试

```bash
xcodebuild -scheme Atoll -destination 'platform=macOS' test
```
