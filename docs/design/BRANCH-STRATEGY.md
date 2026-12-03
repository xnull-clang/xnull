# 分支与 2.x 策略（唯一口径）

> 2026-12-03 建立。起因：`dev` 已落后 `main` 324 个提交、分支名与里程碑命名混用、
> 2.x 完成度在文档里各说各话。本文件把分支、版本线、合并规则写死，其余文档只引用这里。

## 1. 分支现状（2026-12-03）

| 分支 | 位置 | 状态 | 处置 |
| --- | --- | --- | --- |
| `main` | 本地 / origin | 唯一主线（trunk），所有开发落这里 | 保留 |
| `dev` | origin | 落后 `main` 324 个提交，无独有提交 | **归档**：打 tag `archive/dev-2026-12-03` 后删除远端分支 |
| `reset/minimal-xnull` | origin | 历史重置线 | 归档为 tag，不再接受提交 |
| `b5-plan`（历史工作分支） | 本地 | 已合并 | 删除 |

规则：**不在 `main` 之外开长期分支**；短期分支只用于"需要 PR 审"的改动，存活 ≤ 2 周。

## 2. 版本线

| 线 | 内容 | 规则 |
| --- | --- | --- |
| 1.x | 已发布（`mini-1.0.0` 等 tag）；旧契约与 1.x 包 | 只修 bug，不回改 2.x 设计；改动走 `release/1.x` 短分支 + tag |
| 2.x | 当前主线 = `main`；76 包 / 704 类型的 2.x 合同 | 所有新工作在此；里程碑用 tag（`2x-m1`…），不用分支名表达 |
| 未来 3.x | `POST-1.0.md` 里尚未立项的项 | 不提前拉分支 |

## 3. 合并规则

1. 每次合并必须过 `.github/workflows/ci.yml` 的 `gate`（ubuntu + macos）。
2. 文档与代码**同一个提交**：改计数、改状态、改合同，要么同 commit 要么说明为何分开。
3. 计数唯一来源 `src/xdk/xdk2-packages.tsv`，由 `check_doc_counts.py` 守门。
4. 生成物 `src/mini/bin/mini.c` 允许入库，但提交信息必须写"是否由源码变化引起"；
   只有源码变化导致的再生成才允许进 diff（见 `.gitattributes` 的 `-diff` 标记）。
5. 门禁失败不允许"先合后修"；夜间已知失败清单见 `src/mini/tests/xdk2/known-failures.txt`，
   只许减不许增。

## 4. 发布流程

```
main ──(CI gate)──► tag mini-2.x.y / 2x-mN ──► RELEASE-NOTES 更新 ──► 归档产物
```

- tag 打之前：`sh src/mini/build.sh` 自举 + `xdk2` 通过数与基线一致 + 文档门禁绿。
- 1.x 修复：从 tag 拉 `release/1.x`，只 cherry-pick 修复提交，打完 tag 立即删除分支。

## 5. 文档必须对齐的三处（2026-12-03 已收口）

| 位置 | 之前的问题 | 现状 |
| --- | --- | --- |
| `2X-REMAINING.md` | 自带 76/704 之外的分层小计，与 tsv 漂移 | 已改为只引用 tsv，小计保留但标注"分层口径" |
| `EXECUTION-PLAN.md` | "B5–B10 未开工" 自带结论 | 状态统一指向 `IMPLEMENTATION-STATUS.md` |
| `MINI-1.0.md` | 把 1.0 交付范围写成"不做 Windows/嵌入式" | 已加"范围更正"块，平台口径以 `PLATFORM-ROADMAP.md` 为准 |

守门：`check_doc_counts.py`（计数）与 `check_file_size.py`（规模）已进 CI 的 Doc gates 段。
