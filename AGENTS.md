# AGENTS.md

Atoll 是原生 SwiftUI + AppKit 的本地 macOS agent 任务看板，运行环境是带刘海的 Mac。主看板与刘海岛是两套界面：改岛时不要顺手改主看板样式，反之亦然，除非任务明确要求。

## 刘海岛架构约定（2027-01-01 定版，v3 修订）

岛的丝滑来自架构，不是参数。以下约定是硬约束，改岛代码前先读完；违反任何一条，形变就会重新开始卡顿或错位。

### 固定面板，形变只在 SwiftUI 内发生

- `NSPanel` 一次开到岛的最大尺寸（peek 满行与 alert 取大，宽约 500 + 阴影边距），顶边贴屏幕顶、水平居中，**之后永不 resize**。仅屏幕参数变化时瞬时 `setFrame`，不做动画。
- 形变是单个 `IslandChromeShape` 的 width / height / 上下圆角，由一根 SwiftUI spring 一起驱动（展开约 `interactiveSpring(response: 0.38, dampingFraction: 0.82)`，收起略干脆）。禁止逐帧改窗口 frame、禁止 `NSAnimationContext` 驱动岛体、禁止手动弹簧模拟器。
- 内容层（compact / peek / alert）各自钉死目标尺寸、常驻挂载、被 shape 裁剪，靠 opacity 交叉淡入（进场可带约 0.05s delay 让 shape 先开出空间，退场不 delay）。内容不随形变 relayout，文字不缩放；非当前层 `allowsHitTesting(false)`。compact 层钉死在 hover 尺寸，状态点与计数以相对岛中心的固定 offset 放置，collapsed 时被 shape 裁掉右翼——这样形变时两者不漂移。
- 顶部圆角在所有 mode 都是凹角 inverse flare 贴屏幕顶边（collapsed 8、hover 10、peek/alert 16），不存在凸圆角药丸顶；`IslandChromeShape` 只有 inverse/bottom 两个半径。
- 阴影用 SwiftUI `.shadow`，靠面板预留边距；顶部零边距，shape 钉死面板顶边。禁止 CABackdropLayer / CoreImage 外圈模糊遮罩这类每帧重算的方案。
- 内容 top inset 只算一次：`notchHeight + 8`（无刘海时 12），几何公式与视图共用 `metrics.topInset`，禁止叠加 clearance 双算——那是展开顶部出现空白间隙的来源。

这套架构参考 DynamicNotchKit 与 NotchKit（均为 MIT）的固定面板思路，在本仓库内自行实现，不引入第三方依赖。boring.notch 等 GPL 项目只可借鉴行为概念，禁止抄代码。

### 状态机

`IslandMode` 四态：`collapsed / hover / peek / alerting`，所有 switch 必须穷尽。**岛内只保留一览页，完整看板只在主页面**——岛内列视图与主页面重复且局促，v3 已删除，不要加回。

- `collapsed`：刘海宽 + 72（左右翼各 36 对称）、高 = 刘海高 + 4；左侧翼正中一个极简状态点，右侧翼空，不显示标题与数字。无刘海时同公式得约 240×32 小药丸。
- `hover`：指针进入 collapsed 区**立即**微扩（宽 +28、高 +6），右侧翼淡入活跃计数（仅数字），状态点位置不动；离开滞后区回 `collapsed`、数字淡出。悬停不展开、不进 peek，也不要加 dwell 延迟。
- `peek`：点击岛体或 hover 态下滑进入，约 500pt 宽的一览（状态摘要 + 最多 3 条优先任务）。一览页不显示 Atoll 名称，也不再放底部说明。点任务行在主窗口打开任务，点「打开看板」进主页面；背景点击无动作，上滑回 `hover`，离开带滞后（约 0.35s）收起。
- `alerting`：创建/待审阅/完成提示。回退落点：原 hover 且指针仍在岛上回 hover，指针在岛上回 peek，否则 collapsed。不要把 hover 擅自升成 peek。
- 滑动手势：方向按 `isDirectionInvertedFromDevice` 归一化（正值恒为手指/滚轮向下，下滑打开、上滑收回），忽略 momentum，带阈值与冷却；改阈值前先在真机确认自然滚动方向。

### Hit testing 与鼠标穿透

- 面板大部分透明，精确 hit testing 不是可选项：hosting view 的 `hitTest` 只认当前岛体矩形，形变中点击区跟随视觉（当前动画尺寸由视图 `onGeometryChange` 回写 `presentation.currentSize`，视图本身不读它，避免每帧 invalidate）。
- `panel.ignoresMouseEvents` 按 live ∪ target 矩形判定，保证静止指针下岛长过来也能点按钮。
- 坐标换算集中在 `NotchMetrics.islandRect(inPanel:size:)` 一处（AppKit 左下原点），hover / click / scroll / passthrough 共用，禁止各处自算。
- 几何尺寸函数集中在 `NotchMetrics.targetSize(for:)` 与面板尺寸函数；改尺寸公式时同步改 `AtollTests` 的 `NotchGeometryTests`（collapsed = 刘海 + 72、hover 只比 collapsed 大一点、面板与 mode 无关且容得下 peek/alert、面板与岛矩形顶边齐屏顶等不变量必须保持）。

## 主窗口与菜单栏图标

- 主看板窗口的 frame 归用户：启动时用 `setFrameAutosaveName("AtollBoardWindow")` 绑定并恢复上次大小/位置，之后任何代码（尤其从岛打开主页面）都不得 `setFrame` 把它撑满屏幕。首次启动用 scene 的 defaultSize。
- 菜单栏图标用 `Assets.xcassets/MenuBarIcon` 模板图（岛药丸 + 状态点 + 两行看板，与 Dock 图标同母题、单色自适应菜单栏），不要换回系统符号。

## 验证

- 编译与测试只能在带刘海的 Mac 上完成：`xcodebuild -scheme Atoll -destination 'platform=macOS' test`，运行 `./Scripts/run.sh`。在 Linux 上改代码时不要声称编译通过，交付时列明真机验证项。
- 改岛后真机至少验：collapsed 长度与顶部凹角是否贴合刘海、hover 微扩与数字淡入、点击进 peek、peek 上滑收起、顶部与屏幕齐平无间隙、四态互转丝滑度、透明区点击穿透、滑动方向、alert 回退落点。
- 新增源文件要同步 Xcode 工程（`project.yml` + 重新生成或手改 pbxproj），优先改现有文件。

### 桌面可见性与接入验收

- 岛只在桌面显示。按岛所在屏幕判断：只有窗口盖住该屏完整画面（含顶边）才算全屏。铺满菜单栏或刘海下方的普通窗口仍是桌面，岛保持显示。全屏时隐藏整个面板、放行鼠标并丢弃提示，回桌面从 collapsed 开始。另一屏全屏不影响本屏。只响应系统通知和窗口状态变化，不持续轮询，主窗口不参与。
- 本地隔离构建用 `xcodebuild -scheme Atoll -destination 'platform=macOS' -derivedDataPath .derived-codex test`。见 [CI](.github/workflows/test.yml)、[本地验收](README.md#本地验收)、[提示词模板](docs/agent-prompt.md)、[MCP](docs/MCP.md)、[API](docs/API.md) 和 [优化进度](docs/references/later-optimizations.md)。
