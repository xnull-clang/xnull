# XDK 设计文档入口

> 状态：现行。本页只做导航，不放数字。

| 想知道 | 打开 |
|---|---|
| 哪些是真的完成、哪些没有 | [`../STATUS.md`](../STATUS.md)（脚本生成，唯一口径） |
| 全部文档怎么分类、哪些已过期 | [`../INDEX.md`](../INDEX.md) |
| 76 个包各自干什么 | [`PACKAGE-MAP.md`](PACKAGE-MAP.md) |
| 2.x 分层与抽象边界 | [`ARCHITECTURE.md`](ARCHITECTURE.md) |
| 还剩哪些债 | [`DEBT-REGISTER.md`](DEBT-REGISTER.md) |
| 平台到哪一步 | [`PLATFORM-ROADMAP.md`](PLATFORM-ROADMAP.md) |
| 1.0 交付了什么 | [`MINI-1.0.md`](MINI-1.0.md) + [`RELEASE-NOTES-1.0.0.md`](RELEASE-NOTES-1.0.0.md) |

## 阅读顺序

1. [`../STATUS.md`](../STATUS.md) — 先知道底线在哪，避免读到过期口径。
2. [`ARCHITECTURE.md`](ARCHITECTURE.md) — 分层、包角色、注解优先。
3. [`PACKAGE-MAP.md`](PACKAGE-MAP.md) — 逐包角色与依赖。
4. 需要动某个包时，读 `docs/design/<层>/<包>/` 下的契约，与实现同批改。

## 已废弃口径

早期的批次计划（`PLAN.md`、`EXECUTION-PLAN.md`、`B5-PLAN.md`）和“23 implemented / 39 design”
一类数字已不再维护，分类见 [`../INDEX.md`](../INDEX.md) §3.2。本页不再重复这些数字。
