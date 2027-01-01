# Atoll

本地 Mac 上的 agent 任务看板。应用常驻本机，任务存在 SQLite 里。任意本机 agent 通过 MCP 接入：stdio 命令是 `atoll mcp`，也可以 `POST http://127.0.0.1:47821/mcp`。未知来源会显示通用 fallback icon。

看板列：

- Queued
- In Progress
- For Review
- Done
- Canceled

没有任务的列会收到看板最右侧，叠在同一列的紧凑标题里，点击后再展开。

每个任务有稳定编号（`#001`），并绑定对应 agent 会话。卡片上使用各产品官方 App 图标；未知来源显示通用 fallback icon。点开任务后，详情以和看板同一套材质的圆角浮层从右侧展开，不挤压看板列表；详情里保留备注编辑区。设置里可以把外观设为跟随系统、浅色或深色，看板和详情会一起切换。工具栏最右侧是 Toggle Sidebar，用来开关这块详情浮层。刘海区域有 Dynamic Island，交互分四档：平时收起贴在刘海两侧；鼠标移到刘海上，岛体只是向外扩充一点点（hover），内容不变，能感受到有应用在岛内；点击岛体或在 hover 时向下滑动，探出一块约 500pt 宽的一览（peek），只列最多 3 条优先任务——待审阅优先，其次进行中、排队——点行直接打开对应任务；在 peek 上点击空白处或继续向下滑动，才展开和主看板同结构的简版列视图（每列先露出 3 张卡片，其余在列内滚动，高度停在 Dock 上方，空列同样收到右侧，宽度按实际列数拟合），在展开态的刘海顶部条带向上滑动或点收起按钮回到 peek，鼠标离开后带一点滞后自动收起。岛体保持不透明的黑色，展开时两侧用反向圆角接到屏幕顶边，顶部与屏幕齐平；面板固定为展开最大尺寸、永不 resize，形变完全在 SwiftUI 内部由弹簧驱动单个岛体 shape，内容层各自钉死尺寸只被 shape 裁剪、交叉淡入淡出，文字不缩放也不重排。创建、进入待审阅或完成任务时只由岛展开提示，不再另发系统通知；提示里带上任务标题，标题最长显示 12 个字，超出部分用省略号收住。待审阅列只展示任务，不再放批准或退回按钮。

## 为什么是这套技术

- **原生 SwiftUI + AppKit**：刘海几何、非激活浮层和菜单栏都走系统能力，不套一层浏览器。
- **零第三方运行时依赖**：SQLite、Network.framework 都是系统库。安装包小，启动快，后续升级不被外部框架绑死。
- **本地优先**：数据在 `~/Library/Application Support/Atoll/board.sqlite`，接口只监听 `127.0.0.1`。
- **MCP 接入**：`atoll mcp` 和 `POST /mcp` 把看板暴露成标准 MCP 工具。HTTP API、CLI、inbox 和 `atoll://` 深链仍可用。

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

产物在 `dist/Atoll-1.1.0.dmg`。打开 DMG 后把 `Atoll.app` 拖进 Applications。当前是本机开发签名，第一次打开如果被拦住，在访达里右键应用选“打开”。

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

也可以继续用 CLI，或把 JSON 丢进 `~/Library/Application Support/Atoll/inbox/`。文件可以是一条任务草稿，或 `{ "number": 12, "patch": { ... } }` / `{ "draft": { ... } }` 信封。

状态值：`queued` | `in_progress` | `for_review` | `done` | `canceled`

## 测试

```bash
xcodebuild -scheme Atoll -destination 'platform=macOS' test
```
