# 平台路线（Linux / Windows / macOS / 嵌入式）

> 2026-12-03 建立。起因：`MINI-1.0.md` 把"1.0 不交付 Windows/嵌入式/实时"写成了"明确不做"，
> 被当成项目定位，导致对外口径与工程规划都不一致。本文件是平台范围的**唯一口径**。

## 1. 定位

XNull 的目标平台是四个：**Linux、Windows、macOS、嵌入式（Linux-based / RTOS 后端）**。
"1.0 交付哪些"和"项目支持哪些"是两件事，任何文档不得用前者否定后者。

## 2. 现状（以工程事实为准）

| 平台 | 现状 | 证据 | 缺口 |
| --- | --- | --- | --- |
| Linux | 可用（WSL Ubuntu 24.04 / gcc 13.3 已验证） | 自举 PASS；`xnull run hello.x` 输出正确；22 个语言/核心门禁 + `xdk.sh`/`xdk_core.sh` 绿 | CI 首次真跑待 push 后确认 |
| macOS | 原研发平台，历史 PASS | `src/runtime` 的 `__APPLE__` 分支、历史门禁记录 | 无 CI 回归（夜间 xdk2 会出现已知失败） |
| Windows | **未支持** | `src/runtime` 无 `_WIN32` 分支；POSIX-only（`pthread`、`mmap`、`fork`） | 线程/文件/时钟/网络四组原语移植；脚本层 `.sh` 依赖 bash |
| 嵌入式 | **未支持** | 无交叉编译目标、无 allocator 抽象、无 no-libc 构建 | 目标三元组、freestanding 运行时、静态分配选项 |

## 3. 1.x 路线（按可验证性排序）

1. **P0 Linux 稳定化**：CI 真跑、xdk2 已知失败清零（见 `src/mini/tests/xdk2/known-failures.txt`）。
2. **P1 Windows 移植**：先做运行时四组原语的 `_WIN32` 分支（thread/mutex/clock/file/net），
   再让 `xnull-build` 提供 PowerShell 等价脚本；验收 = Windows 原生 `xnull run hello.x`。
3. **P2 嵌入式后端**：`--target` 三元组 + freestanding 运行时（无 libc、无动态分配的可选模式），
   验收 = 交叉编译产物在 qemu 跑通 hello 与 xdk.core 子集。
4. **P3 macOS 回归**：纳入 CI 矩阵（已有 `macos-latest` 门禁，需补 xdk2 夜间）。

## 4. 口径规则

- 写"不交付"必须带范围限定词（"1.0 不交付""本批不做"），禁止裸写"不做 Windows/嵌入式"。
- 平台能力以 `runtime` 的分支与门禁为准，不以计划文档为准。
- 新增平台支持时，先加目标与门禁，再改本文档状态表。
