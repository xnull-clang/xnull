#!/bin/sh
# M3 运行时构建与测试（验收基线：-O2 -Werror 零缺陷）
set -e
cd "$(dirname "$0")"

export XNULL_GC_STACK_SCAN=0

# S8-21：--lib 按运行时源文件内容 SHA-256 缓存静态库 libxnrt.a。
# 命中缓存直接复用；未命中才编译 11 个 C 源。缓存键含编译旗标版本。
if [ "${1:-}" = "--lib" ]; then
  SRCS="rt.c rt_policy.c rt_gc.c rt_weak.c xrt_abi.c rt_std_runtime.c rt_std_text.c rt_std_sys.c rt_std_bytes.c rt_task.c rt_sync.c"
  hash=$( { echo "cflags=-D_GNU_SOURCE -std=gnu11 -O2 -pthread -I. v1"; cat $SRCS; } | shasum -a 256 | awk '{print $1}')
  cache=".cache/libxnrt-$hash.a"
  mkdir -p .cache
  if [ -f "$cache" ]; then
    cp "$cache" libxnrt.a
    echo "libxnrt.a 命中缓存：$cache"
    exit 0
  fi
  obj=$(mktemp -d)
  trap 'rm -rf "$obj"' EXIT
  for f in $SRCS; do
    cc -D_GNU_SOURCE -std=gnu11 -O2 -pthread -I. -c "$f" -o "$obj/${f%.c}.o"
  done
  ar rcs libxnrt.a "$obj"/*.o
  cp libxnrt.a "$cache"
  echo "libxnrt.a 已构建并缓存：$cache"
  exit 0
fi
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_rt test_rt.c rt.c rt_policy.c rt_gc.c rt_weak.c -lm
/tmp/xnull_test_rt
cc -D_GNU_SOURCE -std=gnu11 -O2 -pthread -I. -o /tmp/xnull_test_crypto \ -lm
  test_crypto.c rt_std_ext.c rt.c rt_policy.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c rt_sync.c -lz
/tmp/xnull_test_crypto
cc -D_GNU_SOURCE -std=gnu11 -O2 -pthread -I. -o /tmp/xnull_test_secure_random \ -lm
  test_secure_random.c rt_std_ext.c rt.c rt_policy.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c rt_sync.c -lz
/tmp/xnull_test_secure_random
cc -D_GNU_SOURCE -std=gnu11 -O2 -pthread -I. -o /tmp/xnull_test_gc_stack \ -lm
  test_gc_stack.c rt_gc.c rt.c rt_weak.c rt_policy.c xrt_abi.c rt_std_runtime.c -lz
/tmp/xnull_test_gc_stack
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_gc test_gc.c rt.c rt_gc.c rt_weak.c -lm
/tmp/xnull_test_gc
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_hard test_hard.c rt.c rt_gc.c rt_weak.c -lm
/tmp/xnull_test_hard
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_abi test_abi.c rt.c rt_gc.c rt_weak.c xrt_abi.c -lm
/tmp/xnull_test_abi
# S7-05：稳定 ABI v1 原生链接测试（只 include xrt.h）+ 初始化顺序 + 弱表门禁
# S3-06：弱表并发/复用池 + 仅安全点收集的写屏障合同
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_weak test_weak.c rt.c rt_gc.c rt_weak.c xrt_abi.c -lm
/tmp/xnull_test_weak
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_abi_link \ -lm
  test_abi_link.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_std_bytes.c
/tmp/xnull_test_abi_link
# S7-05 最小验收：XRT_ABI_VERSION 编译期断言 + init 顺序（正例/子进程负例）
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_abi_v1 \ -lm
  test_abi_v1.c rt.c rt_gc.c rt_weak.c xrt_abi.c
/tmp/xnull_test_abi_v1
# 弱表 bindings-only：应用层（未定义 XRT_BINDINGS_LAYER）引用必须编译失败
printf '#include "xrt.h"\nint main(void) { return xrt_weak_bind(0) != 0; }\n' > /tmp/xnull_weak_app.c
if cc -D_GNU_SOURCE -std=gnu11 -I. -c /tmp/xnull_weak_app.c -o /tmp/xnull_weak_app.o 2>/dev/null; then
  echo "弱表门禁失败：应用层引用 xrt_weak_* 竟然编译通过（S7 §6.2）" >&2
  exit 1
fi
# 绑定层定义宏后可编译
printf '#define XRT_BINDINGS_LAYER 1\n#include "xrt.h"\nint main(void) { return xrt_weak_bind(0) != 0; }\n' > /tmp/xnull_weak_bind.c
cc -D_GNU_SOURCE -std=gnu11 -I. -c /tmp/xnull_weak_bind.c -o /tmp/xnull_weak_bind.o
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_std test_std.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c rt_std_runtime.c rt_std_text.c rt_std_sys.c rt_std_bytes.c -lm
/tmp/xnull_test_std
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_task test_task.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c -lm
/tmp/xnull_test_task
# S7-06：.unaware + @longRunning 伴生路由压力/一致性
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_companion test_companion.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c -lm
/tmp/xnull_test_companion
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_sync test_sync.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c rt_sync.c -lm
/tmp/xnull_test_sync
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_sysasync test_sysasync.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c rt_std_sys.c -lm
/tmp/xnull_test_sysasync
# S6-09/ADR-009：socket plain/Async + net.http 最小面
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -o /tmp/xnull_test_net test_net.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c rt_std_net.c rt_std_bytes.c -lm
/tmp/xnull_test_net
# 资源表（S8 §5.6）：构建期生成器 + 手工样例验证合同
XNULL_RES_DIR=$(mktemp -d)
printf 'hello' > "$XNULL_RES_DIR/a.txt"
printf '\x01\x02\xff' > "$XNULL_RES_DIR/b.bin"
XNULL_RES_C=$(mktemp -d)/res_table.c
python3 ../../src/toolchain/gen_res_table.py "$XNULL_RES_DIR" "$XNULL_RES_C" || exit 1
rm -rf "$XNULL_RES_DIR"
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -I. -o /tmp/xnull_test_res test_res.c "$XNULL_RES_C" -lm
/tmp/xnull_test_res
# 资源读取 5 API（S6 §4.8 / XDK-10）：资源表进构建 + 运行时 rt_std_res.c
XNULL_RES_API_DIR=$(mktemp -d)
printf 'hello' > "$XNULL_RES_API_DIR/a.txt"
printf '\x01\x02\xff' > "$XNULL_RES_API_DIR/b.bin"
printf '\xff\xfe' > "$XNULL_RES_API_DIR/bad.txt"
mkdir -p "$XNULL_RES_API_DIR/dir1" "$XNULL_RES_API_DIR/dir2"
printf 'x' > "$XNULL_RES_API_DIR/dir1/x.txt"
printf 'yy' > "$XNULL_RES_API_DIR/dir1/y.txt"
printf 'zzz' > "$XNULL_RES_API_DIR/dir2/z.txt"
printf 'R' > "$XNULL_RES_API_DIR/xres_only.txt"
XNULL_RES_API_C=$(mktemp -d)/res_api_table.c
python3 ../../src/toolchain/gen_res_table.py "$XNULL_RES_API_DIR" "$XNULL_RES_API_C" || exit 1
rm -rf "$XNULL_RES_API_DIR"
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -I. -o /tmp/xnull_test_res_api \ -lm
  test_res_api.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c \
  rt_std_res.c rt_std_bytes.c rt_std_text.c rt_std_sys.c "$XNULL_RES_API_C"
/tmp/xnull_test_res_api
# 零资源工程 / 手工 cc 测试：rt_std_res_empty.c 弱兜底闭合 xrt_resource_* 符号
cc -D_GNU_SOURCE -std=gnu11 -Wall -Wextra -Werror -O2 -pthread -I. -o /tmp/xnull_test_res_empty \ -lm
  test_res_empty.c rt.c rt_gc.c rt_weak.c xrt_abi.c rt_task.c \
  rt_std_res.c rt_std_res_empty.c rt_std_bytes.c rt_std_text.c
/tmp/xnull_test_res_empty
