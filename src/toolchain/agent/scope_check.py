#!/usr/bin/env python3
"""Capability-first and path-second check for a work item.

Capability: the item's domain and output must belong to the agent's profiles.
Coordinate: any changed path must fall inside the binding write set, and must
not touch a frozen path.

Examples:
  python3 src/toolchain/agent/scope_check.py --period seed --agent seed.compiler \
      --domain codegen --output machine_code --path src/mini/main.x
  git diff --name-only | python3 src/toolchain/agent/scope_check.py \
      --period seed --agent seed.compiler --stdin
  python3 src/toolchain/agent/scope_check.py --period seed --agent seed.compiler --show

Exit codes: 0 all allowed, 1 at least one denied, 2 unknown agent / input error.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

from agentlib import CORE_PATH, BINDING_PATH, ROOT, load, resolve_agent, normalize, matches, frozen_paths


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--core", default=str(CORE_PATH))
    parser.add_argument("--binding", default=str(BINDING_PATH))
    parser.add_argument("--period", required=True, choices=["seed", "growth", "mature"])
    parser.add_argument("--agent", required=True)
    parser.add_argument("--domain", action="append", default=[])
    parser.add_argument("--output-kind", action="append", default=[])
    parser.add_argument("--path", action="append", default=[])
    parser.add_argument("--stdin", action="store_true")
    parser.add_argument("--git-diff", action="store_true")
    parser.add_argument("--show", action="store_true")
    args = parser.parse_args(argv)

    core, binding = load(args.core, args.binding)
    resolved = resolve_agent(core, binding, args.period, args.agent)
    if resolved is None:
        print(f"scope_check: unknown agent {args.agent} in period {args.period}", file=sys.stderr)
        return 2

    capability = resolved["capability"]
    if args.show:
        print(json.dumps(resolved, ensure_ascii=False, indent=2))
        return 0

    denied = 0
    checked_capability = False

    for domain in args.domain:
        checked_capability = True
        if domain in capability["domains"]:
            print(f"ALLOW domain {domain}")
        else:
            print(f"DENY  capability  domain {domain} not in {args.agent}")
            denied += 1

    for output in args.output_kind:
        checked_capability = True
        if output in capability["outputs"]:
            print(f"ALLOW output {output}")
        else:
            print(f"DENY  capability  output {output} not in {args.agent}")
            denied += 1

    if not checked_capability:
        print("NOTE  capability not checked; pass --domain and/or --output-kind")

    paths = list(args.path)
    if args.stdin:
        paths.extend(sys.stdin.read().splitlines())
    if args.git_diff:
        result = subprocess.run(["git", "-C", str(ROOT), "diff", "--name-only", "HEAD"],
                                capture_output=True, text=True)
        if result.returncode != 0:
            print(f"scope_check: git diff failed: {result.stderr.strip()}", file=sys.stderr)
            return 2
        paths.extend(result.stdout.splitlines())

    paths = [p for p in (normalize(item) for item in paths) if p]
    frozen = frozen_paths(binding, args.period)
    for path in paths:
        if any(matches(path, rule) for rule in frozen):
            print(f"DENY  frozen  {path}")
            denied += 1
        elif any(matches(path, rule) for rule in resolved["write"]):
            print(f"ALLOW path {path}")
        else:
            print(f"DENY  outside-write-set  {path}")
            denied += 1

    if not paths and not checked_capability:
        print("scope_check: nothing to check", file=sys.stderr)
        return 2

    if denied:
        print(f"scope_check: {denied} denial(s) for {args.agent}", file=sys.stderr)
        return 1
    print(f"scope_check: PASS ({args.agent})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
