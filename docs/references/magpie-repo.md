> 进度：只收录 magpie 的仓库做法，还没改 Atoll。动手前先和你确认。

# 参考仓库：magpie

来源：[yetone/magpie](https://github.com/yetone/magpie)。2026-09-23 创建，看的是 2027-01-01 的 `main`。这是最近一个维护很勤的公开仓库，用来对照 Atoll 以后的标准化管理、测试和验收。

这条只作为以后整理仓库时的对照，不表示现在要照着改。不要搬 magpie 的产品代码，也不要把它那套和 Atoll 无关的插件规则抄过来。

## 它实际有的

- 根目录有 `README.md` 和 `README.zh-CN.md`，另有 `LICENSE`、`AGENTS.md`、`CLAUDE.md`、`LESSONS.md`。
- `CLAUDE.md` 只指向 `AGENTS.md` 和 `LESSONS.md`，不另写一套说明。
- `AGENTS.md` 很短，改代码前先读对应文档：子系统设计、代码标准、评审规则、社区 PR 规则、近期教训。
- `docs/subsystems/` 按子系统写当前行为。改了职责、接口、状态或失败行为，同一个 PR 里更新对应文档。
- `docs/code-standards.md` 写评审看什么，以及合并或发布前的验收条件。没跑的检查要写明没跑。
- `.github/workflows/test.yml` 在推到 `main` 和每个 PR 上跑测试。格式、vet、测试分开，并按系统跑对应检查。
- `.github/ISSUE_TEMPLATE/` 有缺陷和需求模板。
- 发布、漏洞检查和测试是分开的 workflow。

## 以后可以对照的点

这些是对照项，不是现在的任务。

1. `AGENTS.md` 指向具体文档和验证命令，`CLAUDE.md` 只做入口。
2. PR 在合并前有 CI：至少在 macOS 上编译并跑 Atoll 现有测试。
3. PR 说明写清改了什么行为、怎么验证、哪些检查没跑。
4. 评审对照行为和测试，文档跟着行为一起改。
5. README 让人能装上、跑起来、知道怎么验收。需要的话再补许可证和 issue 模板。

Atoll 现在已有 `README.md`、`AGENTS.md`、`docs/` 和 `AtollTests`。还没有 `.github` workflow，也没有 `LICENSE` 和 `CLAUDE.md`。
