# 后续优化

> 当前进度
>
> 1. 看板已支持短标签的保存、编辑、搜索与接口读写，复用状态和会话来源。已加只读名册和进度搜索。未做改动规模统计或角色系统。
> 2. 已更新 MCP 初始化指令和工具说明，提供[配置与提示词模板](../agent-prompt.md)。仍使用现有两种传输，未自动修改客户端配置。
> 3. 已加入 main 推送和 PR 的 macOS 测试、CLAUDE.md 入口与本地验收说明。未加发布流程，许可证尚未选定。

以下保留最初的参考方向。

## 1. 看板 label

看板里可以加一些 label，用来展示关键信息。参考 [zoes.dev](https://zoes.dev)，以及已收录的 [Zoes software factory 案例](zoes-software-factory.md)。

那条演示里，卡片上能直接看到类型、进度和改动规模。Atoll 以后若加 label，先对照这些关键信息怎么被一眼看到，再决定做哪一种。不要为了像它而另起一套看板。

## 2. MCP 配置和提示词模板

后续注意 MCP 的配置，以及提示词模板的设置。参考最佳实践，包括 Anthropic、Cloudflare 等在 X 上的优秀项目和文章。

今天已经让接入的 agent 自动更新任务状态和一句话进度，并按真实会话 ID 补绑。后面优化配置和模板时，先对照这些最佳实践，再改现有的 MCP 说明和提示，不另起一套接入方式。

## 3. 仓库标准化管理

后续按标准的 GitHub 项目实践整理这个仓库，包括标准化管理、测试和验收。Review、CI，以及 README、AGENTS.md 等，都按这些最佳实践来操作。

参考仓库是 [yetone/magpie](https://github.com/yetone/magpie)，对照记录在 [magpie 仓库做法](magpie-repo.md)。后面动手时先对照它的 AGENTS.md、评审、CI、测试和验收，再补 Atoll 自己的流程。
