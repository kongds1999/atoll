# AGENTS.md

Atoll 是原生 SwiftUI + AppKit 的本地 macOS agent 任务看板，运行环境是带刘海的 Mac。主看板与刘海岛是两套界面：改岛时不要顺手改主看板样式，反之亦然，除非任务明确要求。

## 刘海岛架构约定（2027-01-01 定版）

岛的丝滑来自架构，不是参数。以下约定是硬约束，改岛代码前先读完；违反任何一条，形变就会重新开始卡顿或错位。

### 固定面板，形变只在 SwiftUI 内发生

- `NSPanel` 一次开到展开最大尺寸（宽 `min(屏宽-24, 980)` + 阴影边距，高为展开最大高 + 阴影边距），顶边贴屏幕顶、水平居中，**之后永不 resize**。仅屏幕参数变化时瞬时 `setFrame`，不做动画。
- 形变是单个 `IslandChromeShape` 的 width / height / 上下圆角，由一根 SwiftUI spring 一起驱动（展开约 `interactiveSpring(response: 0.38, dampingFraction: 0.82)`，收起略干脆）。禁止逐帧改窗口 frame、禁止 `NSAnimationContext` 驱动岛体、禁止手动弹簧模拟器。
- 内容层（compact / peek / alert / expanded）各自钉死目标尺寸、常驻挂载、被 shape 裁剪，靠 opacity 交叉淡入（进场可带约 0.05s delay 让 shape 先开出空间，退场不 delay）。内容不随形变 relayout，文字不缩放；非当前层 `allowsHitTesting(false)`。
- 阴影用 SwiftUI `.shadow`，靠面板预留边距；顶部零边距，shape 钉死面板顶边。禁止 CABackdropLayer / CoreImage 外圈模糊遮罩这类每帧重算的方案。
- 内容 top inset 只算一次：`notchHeight + 8`（无刘海时 12），几何公式与视图共用 `metrics.topInset`，禁止叠加 clearance 双算——那是展开顶部出现空白间隙的来源。

这套架构参考 DynamicNotchKit 与 NotchKit（均为 MIT）的固定面板思路，在本仓库内自行实现，不引入第三方依赖。boring.notch 等 GPL 项目只可借鉴行为概念，禁止抄代码。

### 状态机

`IslandMode` 五态：`collapsed / hover / peek / alerting / expanded`，所有 switch 必须穷尽。

- `collapsed`：刘海 + 左右翼（左状态点、右标题与计数）。
- `hover`：指针进入 collapsed 区**立即**微扩（宽 +28、高 +6），内容不变，只是让用户感受到岛活着；离开滞后区回 `collapsed`。悬停不展开、不进 peek，也不要加 dwell 延迟。
- `peek`：点击岛体或 hover 态下滑进入，约 500pt 宽的一览（header + 最多 3 条优先任务 + 底部提示）。点击空白或下滑进 `expanded`。
- `expanded`：完整看板列，宽度按列拟合、上限 980。刘海顶部条带上滑或 chevron 回 `peek`；列内滚动不得误触发收起。
- `alerting`：创建/待审阅/完成提示。回退落点：原 expanded 且指针在原板区回 expanded，原 hover 且指针仍在岛上回 hover，指针在岛上回 peek，否则 collapsed。不要把 hover 擅自升成 peek。
- `peek` / `expanded` 离开带滞后收起（约 0.35s / 0.45s），判定区外扩防边缘闪烁。
- 滑动手势：方向按 `isDirectionInvertedFromDevice` 归一化（正值恒为手指/滚轮向下），忽略 momentum，带阈值与冷却；改阈值前先在真机确认自然滚动方向。

### Hit testing 与鼠标穿透

- 面板大部分透明，精确 hit testing 不是可选项：hosting view 的 `hitTest` 只认当前岛体矩形，形变中点击区跟随视觉（当前动画尺寸由视图 `onGeometryChange` 回写 `presentation.currentSize`，视图本身不读它，避免每帧 invalidate）。
- `panel.ignoresMouseEvents` 按 live ∪ target 矩形判定，保证静止指针下岛长过来也能点按钮。
- 坐标换算集中在 `NotchMetrics.islandRect(inPanel:size:)` 一处（AppKit 左下原点），hover / click / scroll / passthrough 共用，禁止各处自算。
- 几何尺寸函数集中在 `NotchMetrics.targetSize(for:)` 与面板尺寸函数；改尺寸公式时同步改 `AtollTests` 的 `NotchGeometryTests`（hover 只比 collapsed 大一点、面板与 mode 无关且容得下所有 mode、面板与岛矩形顶边齐屏顶等不变量必须保持）。

## 验证

- 编译与测试只能在带刘海的 Mac 上完成：`xcodebuild -scheme Atoll -destination 'platform=macOS' test`，运行 `./Scripts/run.sh`。在 Linux 上改代码时不要声称编译通过，交付时列明真机验证项。
- 改岛后真机至少验：hover 微扩手感与边缘闪烁、点击进 peek 不跳级、顶部与屏幕齐平无间隙、五态互转丝滑度、透明区点击穿透、滑动方向、alert 四种回退落点。
- 新增源文件要同步 Xcode 工程（`project.yml` + 重新生成或手改 pbxproj），优先改现有文件。
