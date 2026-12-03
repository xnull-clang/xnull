#!/usr/bin/env python3
"""check_file_size.py — 源文件规模 ratchet（只许降，不许涨）。

规则：
- `src/**/*.x|*.c|*.h` 单文件默认 ≤ 3000 行；
- 已超限的历史文件写进 `src/toolchain/file_size_budgets.txt`（path<TAB>上限）；
- 预算即当前实际值：任何增长都失败，逼着新代码进新文件/新模块；
- 生成物（`src/mini/bin/`、`.cache/`）不参与。

用法：python3 src/toolchain/check_file_size.py
退出码：0 通过；1 超限。
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUDGET = os.path.join(ROOT, "src", "toolchain", "file_size_budgets.txt")
DEFAULT_MAX = 3000
EXTS = (".x", ".c", ".h")
SKIP_DIRS = ("bin", ".cache", "tests")


def load_budgets():
    budgets = {}
    if os.path.exists(BUDGET):
        with open(BUDGET, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                path, limit = line.rsplit("\t", 1)
                budgets[path.strip()] = int(limit)
    return budgets


def count_lines(path):
    with open(path, "rb") as f:
        return sum(1 for _ in f)


def main():
    budgets = load_budgets()
    bad = []
    checked = 0
    for dirpath, dirnames, filenames in os.walk(os.path.join(ROOT, "src")):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            if not name.endswith(EXTS):
                continue
            if name == "mini.c":
                continue  # 生成物，由 BOOTSTRAP.md 的规则单独管
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            lines = count_lines(path)
            limit = budgets.get(rel, DEFAULT_MAX)
            checked += 1
            if lines > limit:
                bad.append((rel, lines, limit))

    for rel, lines, limit in bad:
        print(f"{rel}: {lines} 行，超出预算 {limit}")
    if bad:
        print(f"FAIL: {len(bad)} 个文件超预算（新增代码请拆新文件）")
        return 1
    print(f"file size: PASS ({checked} files, default {DEFAULT_MAX}, "
          f"{len(budgets)} grandfathered)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
