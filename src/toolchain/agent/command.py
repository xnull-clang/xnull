#!/usr/bin/env python3
"""Record /xnull commands into a period inbox under .agent/inbox/.

Examples:
  python3 src/toolchain/agent/command.py --period seed --action message --text "检查 core 场景"
  python3 src/toolchain/agent/command.py --period growth --action task --text "实现 net.http 重试"
  python3 src/toolchain/agent/command.py --period seed --list
  python3 src/toolchain/agent/command.py --period seed --consume S-M-001

Records are JSON lines. Status starts as "pending"; the orchestrator consumes
them at the next scheduling round.
"""
import argparse
import json
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
INBOX = ROOT / ".agent" / "inbox"
PERIOD_LETTER = {"seed": "S", "growth": "G", "mature": "M"}
TYPE_LETTER = {"message": "M", "task": "T"}


def inbox_path(period: str) -> Path:
    return INBOX / f"{period}.jsonl"


def load(period: str) -> list[dict]:
    path = inbox_path(period)
    if not path.exists():
        return []
    records = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            records.append(json.loads(line))
    return records


def save(period: str, records: list[dict]) -> None:
    path = inbox_path(period)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in records), encoding="utf-8")


def next_id(records: list[dict], period: str, kind: str) -> str:
    prefix = f"{PERIOD_LETTER[period]}-{TYPE_LETTER[kind]}-"
    used = [int(r["id"].split("-")[-1]) for r in records if r.get("id", "").startswith(prefix)]
    return f"{prefix}{max(used, default=0) + 1:03d}"


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--period", required=True, choices=sorted(PERIOD_LETTER))
    parser.add_argument("--action", choices=sorted(TYPE_LETTER))
    parser.add_argument("--text", default="")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--all", action="store_true", help="with --list, include consumed records")
    parser.add_argument("--consume", metavar="ID")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)

    records = load(args.period)

    if args.list:
        for record in records:
            if args.all or record.get("status") == "pending":
                print(f"{record['id']}  {record['status']}  {record['text']}")
        return 0

    if args.consume:
        found = False
        for record in records:
            if record["id"] == args.consume:
                record["status"] = "consumed"
                record["consumed_at"] = datetime.now().astimezone().isoformat(timespec="seconds")
                found = True
        if not found:
            print(f"command: unknown id {args.consume}", file=sys.stderr)
            return 1
        if not args.dry_run:
            save(args.period, records)
        print(f"command: consumed {args.consume}")
        return 0

    if not args.action or not args.text.strip():
        print("command: --action and --text are required unless --list/--consume", file=sys.stderr)
        return 2

    record = {
        "id": next_id(records, args.period, args.action),
        "period": args.period,
        "type": args.action,
        "text": args.text.strip(),
        "created_at": datetime.now().astimezone().isoformat(timespec="seconds"),
        "status": "pending",
        "source": "/xnull",
    }
    duplicate = next(
        (r for r in records
         if r.get("status") == "pending" and r.get("type") == args.action and r.get("text") == record["text"]),
        None,
    )
    if duplicate:
        print(f"{duplicate['id']}  duplicate  {duplicate['text']}")
        return 0
    if args.dry_run:
        print(json.dumps(record, ensure_ascii=False, indent=2))
        return 0

    records.append(record)
    save(args.period, records)
    print(f"{record['id']}  pending  {record['text']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
