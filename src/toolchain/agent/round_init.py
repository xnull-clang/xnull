#!/usr/bin/env python3
"""Create a scheduling round workspace under .agent/runs/<period>/round-<n>/.

Reads the portable team core and records both core and binding hashes in facts.

Examples:
  python3 src/toolchain/agent/round_init.py --period seed --round 1 --dry-run
  python3 src/toolchain/agent/round_init.py --period seed --round 1
"""
import argparse
import hashlib
import json
import subprocess
import sys
from datetime import datetime
from pathlib import Path

import yaml

from agentlib import CORE_PATH, BINDING_PATH, ROOT

LEDGER = ROOT / "docs" / "状态台账.md"


def git(*args: str) -> str:
    result = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    if result.returncode != 0:
        return ""
    return result.stdout.strip()


def sha256(path: Path) -> str:
    if not path.exists():
        return ""
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--period", required=True, choices=["seed", "growth", "mature"])
    parser.add_argument("--round", required=True, type=int)
    parser.add_argument("--core", default=str(CORE_PATH))
    parser.add_argument("--binding", default=str(BINDING_PATH))
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)

    if args.round < 1:
        print("round_init: round must be >= 1", file=sys.stderr)
        return 2

    core = yaml.safe_load(Path(args.core).read_text(encoding="utf-8"))
    binding = yaml.safe_load(Path(args.binding).read_text(encoding="utf-8"))
    if args.period not in (core.get("periods") or {}):
        print(f"round_init: period {args.period} missing from core", file=sys.stderr)
        return 2
    if args.period not in (binding.get("periods") or {}):
        print(f"round_init: period {args.period} missing from binding", file=sys.stderr)
        return 2

    run_dir = ROOT / ".agent" / "runs" / args.period / f"round-{args.round}"
    if run_dir.exists():
        print(f"round_init: already exists: {run_dir}", file=sys.stderr)
        return 1

    head = git("rev-parse", "HEAD")
    branch = git("rev-parse", "--abbrev-ref", "HEAD")
    dirty = [line for line in git("status", "--porcelain").splitlines() if line]
    ledger_mtime = datetime.fromtimestamp(LEDGER.stat().st_mtime).astimezone().isoformat(timespec="seconds") if LEDGER.exists() else ""

    facts = {
        "period": args.period,
        "round": args.round,
        "generated_at": datetime.now().astimezone().isoformat(timespec="seconds"),
        "head": head,
        "branch": branch,
        "dirty_files": dirty,
        "core": {"path": str(Path(args.core).resolve().relative_to(ROOT)), "sha256": sha256(Path(args.core))},
        "binding": {"path": str(Path(args.binding).resolve().relative_to(ROOT)), "sha256": sha256(Path(args.binding))},
        "ledger": {
            "path": str(LEDGER.relative_to(ROOT)),
            "mtime": ledger_mtime,
            "sha256": sha256(LEDGER),
        },
        "ci": {"status": "unknown", "note": "fill from CI run id before dispatch"},
    }
    decision = {
        "period": args.period,
        "round": args.round,
        "fact_snapshot": {
            "head": head,
            "core_sha256": facts["core"]["sha256"],
            "binding_sha256": facts["binding"]["sha256"],
        },
        "gap_before": [],
        "candidates": [],
        "rejected": [],
        "dispatched": [],
        "withheld": [],
        "decision_note": "",
    }

    if args.dry_run:
        print(f"round_init: would create {run_dir}")
        print(json.dumps(facts, ensure_ascii=False, indent=2))
        return 0

    (run_dir / "dispatch").mkdir(parents=True)
    (run_dir / "reports").mkdir()
    (run_dir / "facts.json").write_text(json.dumps(facts, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (run_dir / "decision.json").write_text(json.dumps(decision, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"round_init: created {run_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
