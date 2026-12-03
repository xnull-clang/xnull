#!/bin/sh
# 本地文档门禁：只依赖仓库内脚本，不再依赖仓库外的 .agent/bin。
# check_ui_scope.py 属于外部工作区产物，缺失时跳过而不阻断。
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../../.." && pwd)

python3 "$ROOT/src/toolchain/check_doc_naming.py" "$ROOT/docs/design/t0"
python3 "$ROOT/src/toolchain/check_links.py" "$ROOT/docs/design"
python3 "$ROOT/src/toolchain/check_annotation_surface.py" "$ROOT/docs/design"
python3 "$ROOT/src/toolchain/check_error_codes.py"
python3 "$ROOT/src/toolchain/check_layers.py"
python3 "$ROOT/src/toolchain/check_doc_counts.py"
python3 "$ROOT/src/toolchain/check_file_size.py"

if [ -n "${AGENT_ROOT:-}" ] && [ -f "$AGENT_ROOT/.agent/bin/check_ui_scope.py" ]; then
    python3 "$AGENT_ROOT/.agent/bin/check_ui_scope.py" "$ROOT/docs/design"
else
    echo "doc_gates: skip check_ui_scope.py (not in repo)"
fi
echo "doc_gates: PASS"
