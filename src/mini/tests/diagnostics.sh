#!/bin/sh
# 诊断门禁：一个文件里的多条语义错误必须全部报出，且语义错误必须阻断 codegen。
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../../.." && pwd)
MINI="$ROOT/src/mini/mini"
SRC="src/mini/tests/diagnostics/multi_error.x"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"

# 1) 多诊断：--sema 输出必须与期望逐行一致（≥3 条）。
if "$MINI" --sema "$SRC" >"$TMP/sema.out" 2>"$TMP/sema.err"; then
    echo "diagnostics: sema should fail on $SRC" >&2
    exit 1
fi
cat "$TMP/sema.out" "$TMP/sema.err" >"$TMP/all.out"
diff -u "$HERE/diagnostics/multi_error.err" "$TMP/all.out"

# 2) 多条确实是多条，不是同一条重复。
if [ "$(sort -u "$TMP/all.out" | wc -l)" -lt 3 ]; then
    echo "diagnostics: expected 3 distinct diagnostics" >&2
    exit 1
fi

# 3) 语义错误必须是硬门：--emit-c 非零且不产 C 代码。
if "$MINI" --emit-c "$SRC" >"$TMP/c.out" 2>&1; then
    echo "diagnostics: --emit-c must fail when sema fails" >&2
    exit 1
fi
if grep -q 'int main' "$TMP/c.out"; then
    echo "diagnostics: codegen ran despite semantic errors" >&2
    exit 1
fi

echo "mini diagnostics: PASS"
