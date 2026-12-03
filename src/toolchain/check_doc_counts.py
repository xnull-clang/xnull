#!/usr/bin/env python3
"""check_doc_counts.py — 文档计数口径守卫。

唯一权威：src/xdk/xdk2-packages.tsv（76 包 / 704 类型；implemented/design/1.x）。

检查两件事：
1. tsv 自身自洽（76 行、704 类型、状态集合限定）；
2. docs/ 下不出现旧口径（75/698、75 包、698 类型、48/14/14），
   且所有 "<n> 包 / <m> 类型" 写法与权威值一致。

用法：python3 src/toolchain/check_doc_counts.py [docs_dir]
退出码：0 通过；1 有不一致（逐条打印 file:line）。
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TSV = os.path.join(ROOT, "src", "xdk", "xdk2-packages.tsv")
STALE = ["75/698", "75 包/698 类型", "75 包/组", "48/14/14"]
# 只校验“全局口径”的说法，避免误伤分层/子包自己的计数（如 core 15 包 / 186 类型）
GLOBAL = re.compile(r"(?:全库|整体|包矩阵|总计)[^。\n|]{0,24}?(\d+)\s*包[^。\n|]{0,8}?(\d+)\s*类型")
# 历史文档（1.x 发布稿、已合并的旧计划）可保留当年数字，需显式打标记
HISTORICAL = "<!-- counts: historical -->"
ALLOWED_STATUS = {"implemented", "design", "1.x", "blocked"}


def load_authority():
    rows = []
    with open(TSV, encoding="utf-8") as f:
        header = f.readline().rstrip("\n").split("\t")
        for line in f:
            line = line.rstrip("\n")
            if not line:
                continue
            rows.append(dict(zip(header, line.split("\t"))))
    packages = len(rows)
    types = sum(int(r["types"]) for r in rows)
    status = {}
    for r in rows:
        if r["status"] not in ALLOWED_STATUS:
            print(f"tsv: 非法 status {r['status']} ({r['package']})")
            return None
        status[r["status"]] = status.get(r["status"], 0) + 1
    if packages != 76 or types != 704:
        print(f"tsv: 期望 76 包 / 704 类型，实际 {packages} / {types}")
        return None
    return packages, types, status


def main():
    docs = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "docs")
    authority = load_authority()
    if authority is None:
        return 1
    packages, types, status = authority
    print(f"authority: {packages} packages / {types} types "
          f"(implemented={status.get('implemented',0)}, design={status.get('design',0)}, "
          f"1.x={status.get('1.x',0)}, blocked={status.get('blocked',0)})")

    bad = []
    for dirpath, _dirnames, filenames in os.walk(docs):
        for name in filenames:
            if not name.endswith(".md"):
                continue
            path = os.path.join(dirpath, name)
            with open(path, encoding="utf-8", errors="replace") as f:
                text = f.read()
                if HISTORICAL in text[:2000]:
                    continue
                for lineno, line in enumerate(text.splitlines(), 1):
                    for token in STALE:
                        if token in line:
                            bad.append((path, lineno, f"旧口径 `{token}`"))
                    m = GLOBAL.search(line)
                    if m:
                        p, t = int(m.group(1)), int(m.group(2))
                        if (p, t) != (packages, types):
                            bad.append((path, lineno, f"全局计数 {p}/{t} 与权威 {packages}/{types} 不一致"))

    if bad:
        for path, lineno, msg in bad:
            print(f"{os.path.relpath(path, ROOT)}:{lineno}: {msg}")
        print(f"FAIL: {len(bad)} 处文档计数不一致")
        return 1
    print("doc counts: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
