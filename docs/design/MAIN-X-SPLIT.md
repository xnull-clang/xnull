# 单文件编译器拆解方案（main.x）

> 2026-12-03 建立。现状：`src/mini/main.x` **16,567 行**、约 1.1 MB，一个文件里塞了
> Lexer / Parser / Mono / AnnotationChecker / Checker / CGen / A8 processors / CLI 入口。
> 这是结构性风险：改一行要看全文件、review 失效、多人协作必然冲突。本文件给拆解路径，
> 不是一次性重写。

## 1. 现状盘点（按类边界，可直接切）

| 段（行号约） | 内容 | 依赖 |
| --- | --- | --- |
| 1–130 | `Token`、工具函数 | 无 |
| 133–1854 | `Parser` | Token、AstNode、全局诊断槽 |
| 1855–3620 | `Mono`（单态化/泛型实例化） | Parser 产物 |
| 3621–3727 | `AnnotationDiag` / `AnnotationType` / `BuiltinDescriptor` | 无 |
| 3728–4975 | `AnnotationChecker` + 内建注解表 | AstNode、诊断 |
| 4976–7480 | `Checker`（类型/流程/FFI 检查） | AstNode、符号表 |
| 7481–7500 | `AnnotationUseMeta` | 无 |
| 7500–15296 | `CGen`（C 代码生成） | 全部符号表 + 注解元数据 |
| 15297–15470 | `A8Core/Builder/Delegate` processors | AnnotationIR |
| 15471–16357 | `Ir*` + `AnnotationIR` | 无 |
| 16358–16567 | 静态工具 + `main()` CLI | 全部 |

耦合点（拆解必须先处理的）：

1. **全局可变状态**：`loadedFiles`、`unitImportOwners`、`annotationIRJson`、`compilerWarnings` 等模块级变量。
2. **跨 pass 的 AST 字段**：`packageName`、`annotations`、`mangled` 由不同 pass 写。
3. **诊断通道**：Parser/AnnotationChecker/Checker/CGen 各自持有一个错误槽（Checker 已改多诊断）。

## 2. 目标布局

```
src/mini/src/
  ast.x            Token / AstNode / 遍历工具
  lexer.x          lex()
  parser.x         Parser
  mono.x           Mono
  annotations/
    catalog.x      AnnotationType / BuiltinDescriptor / 内建表
    checker.x      AnnotationChecker
    ir.x           Ir* / AnnotationIR
    processors.x   A8 processors
  checker.x        Checker
  cgen/
    emit.x         CGen 主体（表达式/语句）
    types.x        类型到 C 的映射、mangling
    runtime.x      运行时调用名表（xn_* / xrt_*）
  cli.x            main() / 子命令
```

约束：`ast` 不依赖任何 pass；`cgen` 只读 AST 与符号表，不反向调用 checker；
每个文件 ≤ 3,000 行（`check_file_size.py` 卡）。

## 3. 迁移顺序（每步一个可回滚提交）

1. **抽 `ast.x` + `lexer.x`**：纯函数、无全局状态，风险最低；门禁 = 自举 + lex 门禁。
2. **抽 `parser.x`**：把 Parser 的诊断槽改为实例字段；门禁 = lex/parser。
3. **抽 `annotations/*`**：先搬 `Ir*`/`AnnotationIR`（无依赖），再搬 catalog/checker/processors。
4. **抽 `checker.x`**：符号表随类迁移；门禁 = sema + 全部语言门禁。
5. **抽 `cgen/*`**：最后搬，按 `emit/types/runtime` 三段切；门禁 = codegen + xdk2 全量。
6. **收尾**：`main.x` 只剩 `main()` 与 CLI 分发（目标 ≤ 300 行）。

每步验收：`sh src/mini/build.sh` 自举 PASS、`git status` 干净（生成物稳定）、
对应门禁全绿、`xdk2` 通过数不低于 66/74。

## 4. 风险与缓解

| 风险 | 缓解 |
| --- | --- |
| mini 的 import 只支持同目录/相对路径，拆目录后 import 失效 | 先验证 local import 支持子目录；不行就平铺 `src/mini/src/*.x`，只做逻辑分层 |
| 拆完自举产物（mini.c）大改，review 无法看 | 每步只搬不改逻辑，产物 diff 只应是行号/顺序变化；提交信息标注 "move only" |
| 全局状态在拆解中变成隐式单例 | 第 1 步就把全局状态收进 `Program` 上下文对象，逐 pass 传参 |
| 拆一半卡住，长期双形态 | 设 ratchet：`main.x` 行数只许降不许升（CI 卡阈值，逐次下调） |

## 5. 与优化层的关系

`OPT-PIPELINE.md` 的 O1+ pass 直接写在 `cgen/` 之前的新目录 `opt/`；
不先拆 `cgen`，优化 pass 只能继续堆进 16k 行文件，所以顺序是 **拆分 → 优化**。
