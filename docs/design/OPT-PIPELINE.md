# 编译流水线：从"直接发 C"到"自带优化层"

> 2026-12-03 建立。回答的问题：现在没有 XNull 自己的优化层，常量折叠/内联/SSA/寄存器分配全靠 cc；
> 生成代码的形态（大量临时变量、无内联、无公共子表达式消除）决定了 cc 的优化上限。

## 1. 现状（工程事实）

| 项 | 现状 | 证据 |
| --- | --- | --- |
| 流水线 | `Parser → Mono → AnnotationChecker → Checker → CGen`，AST 直接发 C | `src/mini/main.x` 类顺序 |
| 优化 | 无 X 层 pass；只靠 `cc -O2` | `src/toolchain/xnull-build.sh:138`、`src/mini/build.sh` |
| 生成形态 | 每个子表达式一个 `xn_tN` 临时；字符串拼接用 GNU 语句表达式按序求值 | `CGen.expr` 生成物 |
| 诊断 | 语义错误现在可多条收集（上限 32），有错即 `return 1`，不进 CGen | `Checker.errors`、`--sema`/`--emit-c` 分支 |
| 性能度量 | 只有本地 `m10_perf`，无基线、无回归门 | `src/mini/tests/m10_parity.sh` 等 |

结论：性能上限被"源码形态"锁死的判断成立——临时变量与不内联的调用形态进了 C，cc 很难还原。

## 2. 目标形态

```
AST ──► XIR（typed, SSA-lite） ──► pass 管线 ──► CGen ──► cc -O2（最后一道）
                                   ├─ const-fold        常量折叠/字符串拼接折叠
                                   ├─ dead-branch       常量条件剪枝
                                   ├─ inline-small      小函数内联（≤N 语句，非虚调用）
                                   ├─ cse-local         基本块内公共子表达式
                                   └─ ssa/regalloc      P3 再做；现阶段 cc 兜底
```

XIR 最小面：`Const | Local | Global | Call | Bin | Un | Load | Store | Branch | Jump | Ret | Phi?`。
第一版**不做 Phi**（用局部变量 + 复制传播替代），避免一上来就背 SSA 的复杂度。

## 3. 分阶段交付（每阶段都必须能被门禁验证）

| 阶段 | 内容 | 验收 | 风险 |
| --- | --- | --- | --- |
| O0（本轮） | 多诊断 + 语义错阻断 codegen（已落地） | 坏文件输出 ≥2 条诊断且不产 C；`--emit-c` 退出码 1 | 低 |
| O1 | `const-fold` + `dead-branch`：整型/布尔字面量运算、`if true/false` 剪枝、字符串字面量拼接 | 全部 `.x` 场景 `.out` 不变；`xdk2` 66/74 基线不退化；新增 `opt_fold` 单测 | 中：求值语义要与运行时一致（溢出用 `xn_int_wrap`） |
| O2 | `cse-local` + 强度削减（`x*2^n`→`shl`） | 同上 + `m10_perf` 有基线表 | 中：副作用调用不得 CSE |
| O3 | `inline-small`：非虚、≤24 语句、无递归 | 同上；代码体积增长 ≤10% | 高：递归/异常路径 |
| O4 | SSA + 寄存器分配 | 与 cc 结果等价；性能基线提升可量化 | 很高：放最后 |

## 4. 语义安全规则（写进实现里，不靠 review 记）

1. 只对**纯**表达式折叠：字面量、算术、比较、字符串字面量拼接；任何调用、属性访问、`await` 一律不折。
2. 整型溢出走 `xn_int_wrap`，与运行时一致；除法/取模遇 0 不折（保留运行时错误）。
3. 折叠结果必须带原节点的 `line/col`，诊断定位不漂移。
4. 每个 pass 前后跑 `--emit-c` 快照对比，差异必须能解释（diff 进 PR 描述）。

## 5. 开关与观测

- `XNULL_OPT=0|1`（默认 1）：关掉即回退到当前直发模式，用于二分。
- `--dump-xir`：打印 pass 前后的 XIR，便于定位"优化后行为变了"。
- `--opt-stats`：折叠/剪枝/内联次数，进 `m10_perf` 输出。

## 6. 不在本文件范围

- 目标后端（Windows/嵌入式）见 `PLATFORM-ROADMAP.md`。
- 编译器单文件拆分见 `MAIN-X-SPLIT.md`；优化层落地依赖拆分后的 `cgen/` 目录。
