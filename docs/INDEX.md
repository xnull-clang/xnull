# 文档地图

> 状态：现行。目录与分类的唯一索引。**状态数字不要看这里，看 [`../STATUS.md`](../STATUS.md)**。

## 1. 只想回答一个问题：哪些是真完成

看 [`STATUS.md`](STATUS.md)。它由 `src/toolchain/gen_status.py` 生成，数字来自
`src/xdk/xdk2-packages.tsv` + 真实 xdk2 场景，不接受手写；每次改动后重跑脚本即可。

| 问题 | 去哪看 |
|---|---|
| 哪些包真的跑起来了 | `STATUS.md` §2 A 档 |
| 哪些写了实现但没人验证过 | `STATUS.md` §2 B 档 |
| 哪些只有设计 | `STATUS.md` §2 C2 档 |
| Linux / macOS / Windows 各自到哪 | `STATUS.md` §1 平台表 |
| 还剩哪些真缺陷 | `STATUS.md` §4 + [`design/DEBT-REGISTER.md`](design/DEBT-REGISTER.md) |

## 2. 目录职责

| 目录 | 内容 | 规则 |
|---|---|---|
| `docs/` | 只有 `STATUS.md`、`INDEX.md` 两个入口文件 | 不再新增散文档 |
| `docs/design/` | 顶层 = 跨包设计与计划；子目录 = 每包契约 | 见 §3 分类 |
| `docs/design/t0/` | 1.x 基线（22 篇） | 冻结，只读 |
| `docs/design/{core,io,utils,solutions,network,…}/<pkg>/` | 每包的类型/接口/错误码契约（约 860 篇） | 改实现时同改本包契约 |
| `docs/devlog/` | 按日期的研发日志 | 只追加，不改历史 |
| `docs/zh/` | 中文说明 | 与英文设计同步 |

## 3. `docs/design/` 顶层文档分类

### 3.1 现行（口径有效，改动必须同步）

| 文档 | 用途 |
|---|---|
| [`STATUS.md`](STATUS.md) | 完成度台账（生成物） |
| [`IMPLEMENTATION-STATUS.md`](design/IMPLEMENTATION-STATUS.md) | 实现状态总览；计数以 `STATUS.md` 为准 |
| [`PACKAGE-MAP.md`](design/PACKAGE-MAP.md) | 76 包的逐包角色与依赖 |
| [`ARCHITECTURE.md`](design/ARCHITECTURE.md) | 2.x 分层与抽象边界 |
| [`DESIGN-CONSISTENCY.md`](design/DESIGN-CONSISTENCY.md) | 跨包设计一致性 |
| [`DEBT-REGISTER.md`](design/DEBT-REGISTER.md) | 债务台账（含 C-01） |
| [`BRANCH-STRATEGY.md`](design/BRANCH-STRATEGY.md) | 分支与合并规则 |
| [`PLATFORM-ROADMAP.md`](design/PLATFORM-ROADMAP.md) | Linux/macOS/Windows/嵌入式 路线 |
| [`OPT-PIPELINE.md`](design/OPT-PIPELINE.md) | 优化层方案（未实装） |
| [`MAIN-X-SPLIT.md`](design/MAIN-X-SPLIT.md) | `main.x` 拆分方案（未实装） |
| [`BOOTSTRAP.md`](design/BOOTSTRAP.md) | 为什么 `bin/mini.c` 必须留在仓库 |
| `ANNOTATION-*.md`（5 篇） | 注解语义、目录、IR、处理器清单、采用矩阵 |
| [`COVERAGE.md`](design/COVERAGE.md) / [`CAPABILITY.md`](design/CAPABILITY.md) | 能力覆盖审计 |
| [`2X-REMAINING.md`](design/2X-REMAINING.md) | 2.x 剩余项（与 `STATUS.md` §4 互补） |
| [`MINI-1.0.md`](design/MINI-1.0.md) / [`RELEASE-NOTES-1.0.0.md`](design/RELEASE-NOTES-1.0.0.md) / [`MINI-1.0-SIGNOFF.md`](design/MINI-1.0-SIGNOFF.md) | 1.0 发布范围与记录（冻结） |

### 3.2 历史（保留可追溯，不要再据此判断进度）

| 文档 | 说明 |
|---|---|
| [`PLAN.md`](design/PLAN.md) | 早期“B4/B5 批次”计划，批次口径已废 |
| [`EXECUTION-PLAN.md`](design/EXECUTION-PLAN.md) | 同上，派工模板已废 |
| [`B5-PLAN.md`](design/B5-PLAN.md) | B5 批次计划，未执行 |
| [`NON-UI-COMPLETION.md`](design/NON-UI-COMPLETION.md) | 早期补齐计划 |
| [`API-SURFACE.md`](design/API-SURFACE.md) | 自述“旧版广度稿”，被 `CAPABILITY.md` 取代 |
| [`LEGACY-1.0.md`](design/LEGACY-1.0.md) | 1.x 基线存档 |
| [`DET-01.md`](design/DET-01.md) / [`L8-CLOSURE.md`](design/L8-CLOSURE.md) | 单点决策与关闭记录 |
| [`LANGUAGE-COMPARISON.md`](design/LANGUAGE-COMPARISON.md) / [`SCENARIOS.md`](design/SCENARIOS.md) | 参考材料，非状态 |

## 4. 文档规则（避免再次乱放）

1. 新文档只允许落到三类位置：`docs/design/`（跨包设计/计划）、`docs/design/<层>/<包>/`（包契约）、`docs/devlog/YYYY-MM-DD.md`（日志）。仓库根目录不再新增 `.md`。
2. 每篇新文档首行要有状态行：`> 状态：现行 | 历史 | 已废弃（被 X 取代）`。
3. **状态数字只允许出现在 `STATUS.md`**（生成物）与 `docs/devlog/`（带日期的事实记录）。其它文档写数字必须注明“计数见 STATUS.md”。
4. 包契约与实现必须同一次提交内改完，否则 `check_layers` / `check_doc_counts` 会红。
5. 文档不再按“阶段编号/批次编号”命名（B4、M16 之类），一律按内容命名。
