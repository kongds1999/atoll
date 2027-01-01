> 进度：只收录参考，还没动手改产品。看板 label 已记入后续优化，动手前先和你确认。

# 参考案例：Zoes software factory

来源：[Mingo 的这条帖子](https://x.com/mingo_labs/status/2137396642634719717)（2026-12-28）。正文只有一句 “I think software factory is new trend today”，内容在 16 秒演示视频里。作者做的是 [zoes.dev](https://zoes.dev)，给多个 coding agent 用的工作区。

这条只作为以后优化 Atoll 时的对照，不表示现在要照着做。不要抄它的界面或代码，也不要为了像它而另起一套看板。

## 视频里实际看到的

- 左侧是导航加一份 agent 名册。每个 agent 有名字、角色（Lead、Claude Code、Codex、Cursor、Reviewer）和当前在做什么，例如 “Next ticket”“APP-250 · Opening PR”。
- 主区是四列看板：To do、Working、In review、Merged。列头带数量。
- 卡片有编号（APP-271）、标题、底部一句实时进度（Editing api/routes.ts、Opening PR、Checks running、Approved）、类型点（Infra / Feature / Bug），有改动时右上角显示 `+41 -50`。
- 卡片自己从一列飞到下一列，旁边的卡片让位。agent 的形象贴在正在处理的卡片上。
- 进 In review 时进度变成 “Checks running”。APP-274 到 In review 后，Reviewer 角色的 Pebble 接上，进度写成 “Pebble is reviewing”。最后一列是 Merged。
- 结尾标语是 “Zoes / Your software factory”。中间的明暗切换是宣传转场，不当成产品交互来学。

## 以后可以对照的点

这些是对照项，不是今天的任务。要做之前先确认。

1. agent 名册要能看出谁在跑哪张卡、做到哪一步，而不是只在任务上留一个静态会话。
2. 卡片上的进度是一句正在发生的事，并跟着状态一起走：编辑、开 PR、检查、审阅、合并。
3. 审阅是另一个角色接手，不是同一张卡自己改个状态。
4. 列的移动要看得出是同一张卡过去，旁边的卡让位，而不是整列重排看不出谁动了。
5. 看板上用 label 展示关键信息。这一条已单独记在 [后续优化](later-optimizations.md)。
