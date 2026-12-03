#!/bin/sh
# XDK 2.x gate: every .x under xdk2/ has a matching .out.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../../.." && pwd)
XNULL="$ROOT/src/cli/xnull"
TMP=$(mktemp)
trap 'rm -f "$TMP" "$TMP.err" "$TMP.exp"' EXIT


python3 - "$ROOT/src/xdk/xdk2-packages.tsv" "$ROOT" <<'PY'
import csv, os, sys
path, root = sys.argv[1], sys.argv[2]
rows = list(csv.DictReader(open(path, encoding="utf-8"), delimiter="\t"))
assert len(rows) == 76, len(rows)
assert sum(int(r["types"]) for r in rows) == 704
for r in rows:
    assert r["package"].startswith("xdk.")
    assert r["path"].startswith("src/xdk/")
    assert r["status"] in {"1.x", "design", "implemented", "blocked"}
    if r["status"] in {"1.x", "implemented"}:
        assert os.path.isfile(os.path.join(root, r["path"])), r["path"]
for d in ("annotations", "execution"):
    assert os.path.isdir(os.path.join(root, "src/xdk", d)), d
print("xdk2 packages: 76 packages / 704 types")
PY

count=0
skipped=0
allow="${XDK2_ALLOW_FAIL:-}"
TO=""
# 单场景超时：默认 300s。`xnull run` 含一次冷编译，实测单个场景（agent）在 ext4 上
# 约 2m46s，用 90s 会把"编译慢"误判成"卡死"（rc=137）。
SCENARIO_TIMEOUT="${XDK2_TIMEOUT:-300}"
command -v timeout >/dev/null 2>&1 && TO="timeout $SCENARIO_TIMEOUT"
for src in $(find "$HERE/xdk2" -name '*.x' ! -name '*Fixture.x' | sort); do
    exp=${src%.x}.out
    [ -f "$exp" ] || { echo "xdk2: missing expected output for $src" >&2; exit 1; }
    # 期望输出一律按 LF 比较：Windows 检出的 CRLF 不应算失败。
    tr -d '\r' <"$exp" >"$TMP.exp"
    if ! $TO "$XNULL" --bootstrap --engine=mini run "$src" >"$TMP" 2>"$TMP.err"; then
        if [ -n "$allow" ] && grep -qxF "${src#$ROOT/}" "$allow"; then
            echo "xdk2: SKIP (known failure) ${src#$ROOT/}" >&2
            skipped=$((skipped + 1))
            continue
        fi
        cat "$TMP.err" >&2
        echo "xdk2: FAIL $src" >&2
        exit 1
    fi
    if ! diff -u "$TMP.exp" "$TMP"; then
        if [ -n "$allow" ] && grep -qxF "${src#$ROOT/}" "$allow"; then
            echo "xdk2: SKIP (known failure) ${src#$ROOT/}" >&2
            skipped=$((skipped + 1))
            continue
        fi
        echo "xdk2: FAIL $src" >&2
        exit 1
    fi
    count=$((count + 1))
done

[ "$count" -gt 0 ] || { echo "xdk2: no scenarios" >&2; exit 1; }
if [ -x "$HERE/xdk2/annotations/annotations_negative.sh" ]; then
    "$HERE/xdk2/annotations/annotations_negative.sh"
fi
if [ -x "$HERE/xdk2/annotations/annotations_ast.sh" ]; then
    "$HERE/xdk2/annotations/annotations_ast.sh"
fi
if [ -x "$HERE/xdk2/generic_methods/generic_methods_negative.sh" ]; then
    "$HERE/xdk2/generic_methods/generic_methods_negative.sh"
fi
echo "xdk2: PASS ($count scenario(s), $skipped known failure(s) skipped)"
