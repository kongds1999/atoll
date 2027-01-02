# Atoll

本地 Mac 上的 agent 任务看板。应用常驻本机，任务存在 SQLite 里。任意本机 agent 通过 MCP 接入：stdio 命令是 `atoll mcp`，也可以 `POST http://127.0.0.1:47821/mcp`。未知来源会显示通用 fallback icon。

看板列：

- Queued
- In Progress
- For Review
- Done
- Canceled

主看板默认展开有任务的列，空列收在右侧。点左侧状态行切换右侧对应列的展开或收起，也可以直接点右侧列标题。手动选择在当前窗口内保留，搜索只改变匹配的任务和计数。左侧栏由系统侧栏按钮或 ⌃⌘S 控制。

每个任务有稳定编号（`#001`），可绑定对应 agent 会话。卡片上使用各产品官方 App 图标；未知来源显示通用 fallback icon。点开任务后，详情以和看板同一套材质的圆角浮层从右侧展开，不挤压看板列表；详情里保留备注编辑区。设置里可以把外观设为跟随系统、浅色或深色，看板和详情会一起切换。工具栏的右侧栏按钮单独开关详情，优先恢复上次查看且仍匹配搜索的任务。再次点击同一卡片、点关闭按钮或按 Esc 可收起详情。

刘海区域有 Dynamic Island。平时收起时岛只比刘海宽一点点（左右各留一小片翼），左侧翼只有一个极简状态点，右侧空着；所有状态下岛的顶部都用凹角外扩贴合屏幕顶边。鼠标移到刘海上，岛体向外扩充一点点（hover），右侧翼淡入活跃任务数；点击岛体或在 hover 时向下滑动，探出一块约 500pt 宽的一览（peek）——这是岛内唯一的页面，只列最多 3 条优先任务（待审阅优先，其次进行中、排队），点行直接在主窗口打开对应任务，点「打开看板」进主页面，完整看板只在主页面，不在岛里再放一份列视图；在 peek 上向上滑动或鼠标离开（带一点滞后）收起。岛体保持不透明的黑色，顶部与屏幕齐平；面板固定为一览最大尺寸、永不 resize，形变完全在 SwiftUI 内部由弹簧驱动单个岛体 shape，内容层各自钉死尺寸只被 shape 裁剪、交叉淡入淡出，文字不缩放也不重排。创建、进入待审阅或完成任务时只由岛展开提示，不再另发系统通知；提示里带上任务标题，标题最长显示 12 个字，超出部分用省略号收住。待审阅列只展示任务，不再放批准或退回按钮。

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

**执行任务时自动更新 Atoll，无需等待用户提醒。** 先用 `list_tasks` 或 `get_task` 找到对应任务，只在没有对应任务时调用 `create_task`。用同一编号调用 `update_task`，每次同时填写 `status` 和一句话 `progress`。开始和每次实质推进用 `in_progress`，进入待审阅用 `for_review`，实际完成后用 `done`。

创建、开始处理、更新任务时，Atoll 会用可识别的真实会话 ID 补绑未绑定的任务。已有绑定会保留。若客户端没有传递 ID，但你能读取当前会话的真实 ID，请主动传 `session_id` 和 `session_source`。拿不到就留空，不要猜测或要求用户每次填写。详见 [会话来源和优先级](docs/MCP.md#自动绑定会话)。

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

## 本地验收

1. 按上面的 DMG 步骤安装并打开 Atoll，或用 `./Scripts/run.sh` 从源码启动。执行 `curl http://127.0.0.1:47821/v1/health` 检查服务。
2. 按 [MCP 配置与可粘贴提示词](docs/agent-prompt.md) 接入客户端。给任务添加标签、进度和真实会话，分别搜索标签及进度，点击名册核对任务编号。完成任务后确认名册移除该项，重启后检查标签仍在。
3. 在带刘海的 Mac 上按 [AGENTS.md](AGENTS.md) 验证一览页、手势和点击穿透。分别在岛所在屏幕和另一屏进入全屏，检查隐藏范围、全屏期间的任务提示以及返回桌面的收起状态。

推送到 main 和每次 PR 都会触发 macOS 测试。合并前检查测试结果，并记录真机验收情况。
