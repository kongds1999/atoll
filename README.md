# Atoll

本地 Mac 上的 agent 任务看板。应用常驻本机，任务存在 SQLite 里，Grok Build / Codex / Claude / Cursor 等会话通过本地接口或 `atoll` 命令更新状态。未知来源会显示通用 fallback icon。

看板列：

- Queued
- In Progress
- For Review
- Done
- Canceled

没有任务的列会收到看板最右侧，叠在同一列的紧凑标题里，点击后再展开。

每个任务有稳定编号（`#001`），并绑定对应 agent 会话。卡片上使用各产品官方 App 图标；未知来源显示通用 fallback icon。点开任务后，详情以和看板同一套材质的圆角浮层从右侧展开，不挤压看板列表；详情里保留备注编辑区。设置里可以把外观设为跟随系统、浅色或深色，看板和详情会一起切换。工具栏最右侧是 Toggle Sidebar，用来开关这块详情浮层。刘海区域有 Dynamic Island：平时收起，悬停展开一块和主看板同结构的简版列视图，每列先露出 3 张卡片，其余在列内滚动，高度停在 Dock 上方；空列同样收到右侧。展开和收起时岛体会平滑变形，内容随尺寸缩放淡入淡出。创建、进入待审阅或完成任务时只由岛展开提示，不再另发系统通知；提示里带上任务标题，标题最长显示 12 个字，超出部分用省略号收住。待审阅列只展示任务，不再放批准或退回按钮。

## 为什么是这套技术

- **原生 SwiftUI + AppKit**：刘海几何、非激活浮层和菜单栏都走系统能力，不套一层浏览器。
- **零第三方运行时依赖**：SQLite、Network.framework 都是系统库。安装包小，启动快，后续升级不被外部框架绑死。
- **本地优先**：数据在 `~/Library/Application Support/Atoll/board.sqlite`，接口只监听 `127.0.0.1`。
- **可演化接口**：版本化 HTTP API、CLI、inbox 投递、`atoll://` 深链。以后加新的 agent 连接器，不用改看板本身。

这不是演示壳。任务创建、编号、会话绑定、状态流转、持久化和岛提示都走同一套存储。

## 运行

需要 macOS 15+，本机开发用 Xcode 26/27。仓库里已经带了 `Atoll.xcodeproj`，没有 `xcodegen` 也可以直接编。

```bash
./Scripts/run.sh
```

如果改了 `project.yml`，再装 `xcodegen` 后重新生成工程：

```bash
brew install xcodegen
xcodegen generate
```

应用打开后，本地接口在 `http://127.0.0.1:47821`。

打 DMG：

```bash
./Scripts/package-dmg.sh
```

产物在 `dist/Atoll-1.0.0.dmg`。打开 DMG 后把 `Atoll.app` 拖进 Applications。当前是本机开发签名，第一次打开如果被拦住，在访达里右键应用选“打开”。

## 给 agent 用

```bash
# 构建 CLI
xcodebuild -scheme AtollCLI -configuration Debug -destination 'platform=macOS' build

atoll create --title "做任务看板" --progress "正在接本地接口" --session bc-xxxx --session-title "Mac agent 任务看板"
atoll move 1 --to in_progress
atoll update 1 --progress "看板已能显示会话绑定"
atoll move 1 --to for_review
```

也可以把 JSON 丢进 `~/Library/Application Support/Atoll/inbox/`。文件可以是一条任务草稿，或 `{ "number": 12, "patch": { ... } }` / `{ "draft": { ... } }` 信封。

状态值：`queued` | `in_progress` | `for_review` | `done` | `canceled`

## 测试

```bash
xcodebuild -scheme Atoll -destination 'platform=macOS' test
```
