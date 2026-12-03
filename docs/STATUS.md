# XNull 状态台账

> 本文件由 `src/toolchain/gen_status.py` 生成，**不要手改**。
> 数据源：`src/xdk/xdk2-packages.tsv`（包/类型/状态）、`src/mini/tests/xdk2/` 下的真实场景、
> `known-failures.txt`（当前已知失败）。重算命令：`python3 src/toolchain/gen_status.py`。

更新于：仓库 `main` 分支当前提交；74 个 xdk2 场景在 WSL2 Ubuntu 24.04 / gcc 13 上严格模式全绿，
macOS 由 GitHub Actions `gate (macos-latest)` 覆盖编译与核心门禁，未跑 xdk2 全量；Windows 尚未支持。

## 1. 平台完成表

| 能力 | Linux | macOS | Windows | 证据 |
|---|---|---|---|---|
| 自举编译（`sh src/mini/build.sh`） | 可用 | 可用 | 不可用 | CI `gate` 双平台 success |
| 编译器/语言门禁（lex..xdk_core 共 20 个） | 通过 | 通过 | 未跑 | `.github/workflows/ci.yml` gate 步骤 |
| XDK 1.x 表面门禁（`xdk.sh`） | 通过 | 通过 | 未跑 | 同上 |
| XDK 2.x 场景（74 个） | 74/74 通过 | 未跑 | 未跑 | 本地严格模式 `xdk2: PASS (74 scenario(s), 0 known failure(s) skipped)` |
| 网络（TCP/HTTP/WebSocket/service） | 可用 | 未验证 | 不可用 | xdk2 场景 + `shutdown` 修复 |
| 运行时源文件 `_WIN32` 分支 | — | — | 0 处 | `src/runtime/*.c` 无 Windows 分支，POSIX-only |
| 夜间全量（cron 02:00 CST） | 跑 74 场景 | 不跑 | 不跑 | `xdk2-nightly` 仅 ubuntu-latest |

Windows 的准确结论：**未支持**，不是“部分支持”。运行时、FFI、构建脚本均按 POSIX 写，
没有 `_WIN32` 分支，也没有 Windows CI。要支持需另开平台适配，不在 1.0 交付范围内（见 `docs/design/PLATFORM-ROADMAP.md`）。

## 2. 包完成度分档

| 档位 | 包数 | 类型数 | 含义 |
|---|---:|---:|---|
| A 已实现且被 xdk2 场景验证 | 45 | 447 | — |
| B 已实现但无独立场景 | 5 | 17 | — |
| C1 只覆盖 1.x 子集 | 14 | 169 | — |
| C2 只有设计与类型，无实现 | 12 | 71 | — |
| D 阻塞 | 0 | 0 | — |
| **合计** | **76** | **704** | 76 包 / 704 类型 |

口径说明：A/B 都要求 `status=implemented`（源码里类与函数已落地）；差别只在有没有被
xdk2 场景真实执行过。C1/C2 是“写了类型、没写实现”或“只实现 1.x 子集”，不计入完成。

### A 已实现且被场景验证（45 包）

| 包 | 层 | 类型 | 场景 |
|---|---|---:|---|
| `xdk.accel` | L8 | 14 | `accel` |
| `xdk.agent` | L8 | 17 | `agent` |
| `xdk.annotations` | L0 | 14 | `annotations`, `annotations_args`, `annotations_basic` |
| `xdk.api` | L8 | 15 | `api` |
| `xdk.audit` | L7 | 5 | `audit` |
| `xdk.auth` | L8 | 6 | `auth` |
| `xdk.cache` | L7 | 4 | `cache` |
| `xdk.codec` | L4 | 13 | `codec` |
| `xdk.compress` | L4 | 13 | `compress`, `tar`, `zip` |
| `xdk.crypto` | L4 | 17 | `crypto` |
| `xdk.db` | L8 | 11 | `db` |
| `xdk.embedded` | L8 | 12 | `embedded` |
| `xdk.event` | L7 | 3 | `event` |
| `xdk.execution` | L1 | 17 | `execution` |
| `xdk.functional` | L4 | 3 | `functional` |
| `xdk.geo` | L6 | 6 | `geo` |
| `xdk.graph` | L4 | 2 | `graph` |
| `xdk.i18n` | L7 | 7 | `i18n` |
| `xdk.jsonrpc` | L8 | 5 | `jsonrpc` |
| `xdk.jwt` | L5 | 6 | `jwt` |
| `xdk.linalg` | L6 | 7 | `linalg` |
| `xdk.mcp` | L8 | 16 | `mcp` |
| `xdk.metrics` | L7 | 11 | `metrics` |
| `xdk.ml` | L8 | 20 | `ml` |
| `xdk.net` | L5 | 28 | `net` |
| `xdk.net.http` | L5 | 40 | `http` |
| `xdk.net.service` | L5 | 13 | `service` |
| `xdk.net.websocket` | L5 | 12 | `websocket` |
| `xdk.numerics` | L8 | 12 | `numerics`, `transcendental` |
| `xdk.os` | L6 | 5 | `cpu_memory`, `os`, `storage` |
| `xdk.queue` | L7 | 5 | `queue` |
| `xdk.random` | L4 | 4 | `random` |
| `xdk.resilience` | L7 | 7 | `resilience` |
| `xdk.schedule` | L7 | 8 | `schedule` |
| `xdk.sql` | L5 | 12 | `sql` |
| `xdk.stats` | L4 | 7 | `stats` |
| `xdk.tensor` | L6 | 5 | `tensor` |
| `xdk.terminal` | L7 | 8 | `terminal` |
| `xdk.test` | L7 | 7 | `test` |
| `xdk.toml` | L4 | 2 | `toml` |
| `xdk.trace` | L7 | 9 | `trace` |
| `xdk.uuid` | L4 | 3 | `uuid` |
| `xdk.validate` | L7 | 8 | `validate` |
| `xdk.xml` | L4 | 3 | `xml` |
| `xdk.yaml` | L4 | 5 | `yaml` |


### B 已实现但无独立场景（需补验证）（5 包）

| 包 | 层 | 类型 | 状态 |
|---|---|---:|---|
| `xdk.net.mime` | L5 | 2 | implemented |
| `xdk.net.uri` | L5 | 2 | implemented |
| `xdk.os.cpu` | L6 | 5 | implemented |
| `xdk.os.memory` | L6 | 3 | implemented |
| `xdk.os.storage` | L6 | 5 | implemented |


### C1 部分实现（1.x）（14 包）

| 包 | 层 | 类型 | 状态 |
|---|---|---:|---|
| `xdk.bytes` | L2 | 7 | 1.x |
| `xdk.cli` | L3 | 17 | 1.x |
| `xdk.collections` | L2 | 17 | 1.x |
| `xdk.config` | L3 | 12 | 1.x |
| `xdk.errors` | L2 | 16 | 1.x |
| `xdk.fs` | L3 | 12 | 1.x |
| `xdk.io` | L3 | 22 | 1.x |
| `xdk.log` | L3 | 10 | 1.x |
| `xdk.math` | L2 | 4 | 1.x |
| `xdk.meta` | L2 | 11 | 1.x |
| `xdk.runtime` | L1 | 8 | 1.x |
| `xdk.sys` | L3 | 8 | 1.x |
| `xdk.text` | L2 | 11 | 1.x |
| `xdk.time` | L2 | 14 | 1.x |


### C2 仅设计（design）（12 包）

| 包 | 层 | 类型 | 状态 |
|---|---|---:|---|
| `xdk.device` | L6 | 9 | design |
| `xdk.gpu` | L6 | 8 | design |
| `xdk.net.tls` | L5 | 10 | design |
| `xdk.os.container` | L6 | 5 | design |
| `xdk.os.firewall` | L6 | 6 | design |
| `xdk.os.gpu` | L6 | 6 | design |
| `xdk.os.hardware` | L6 | 7 | design |
| `xdk.os.host` | L6 | 2 | design |
| `xdk.os.service` | L6 | 3 | design |
| `xdk.os.virt` | L6 | 5 | design |
| `xdk.reflect` | L4 | 4 | design |
| `xdk.serial` | L6 | 6 | design |


## 3. 场景与包的对应关系（自动推导）

- xdk2 场景文件：74 个（排除 `*Fixture.x`）
- 当前已知失败：0 条（空，严格模式）
- 有场景覆盖的包：46 / 76
- 无场景覆盖的包：30（见 B/C 档）

匹配规则：包名末段或源文件主名与场景目录名一致。名字对不上的包不会被算进 A 档，
所以 A 档数字偏保守——这是刻意的，宁可少算完成。

## 4. 真正未完成的事（按性质）

| # | 事项 | 性质 | 现状 |
|---|---|---|---|
| 1 | 债务 C-01：codegen 类上转型缺显式 cast | 真实缺陷，被 `-Wno-incompatible-pointer-types` 压住 | 未修 |
| 2 | B 档 5 个包无独立场景 | 实现存在但没被验证过，不能算完成 | 待补场景 |
| 3 | C2 档 12 个包只有设计 | 704 类型里 71 个类型无实现 | 未开工 |
| 4 | C1 档 14 个包只有 1.x 子集 | 类型号在，2.x 语义未实现 | 部分 |
| 5 | macOS 未跑 xdk2 全量 | 平台验证缺口 | 待加 matrix |
| 6 | Windows / 嵌入式 / 实时 | 明确不支持 | 见 PLATFORM-ROADMAP |
| 7 | `main.x` 16.6k 行单文件、无优化层 | 结构债 | 已有方案，未动工 |

## 5. 文档地图

见 `docs/INDEX.md`：每篇文档标了“现行 / 历史 / 已废弃”，不再靠猜。
