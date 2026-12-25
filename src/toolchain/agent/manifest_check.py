#!/usr/bin/env python3
"""Validate the portable team core and the XNull binding, then check the join.

Core:    src/toolchain/agent/team-core.yaml
Binding: src/toolchain/agent/bindings/xnull.yaml

Exit codes: 0 pass (warnings allowed), 1 validation error, 2 missing dependency.
"""
import argparse
import sys
from pathlib import Path

from agentlib import CORE_PATH, BINDING_PATH, ROOT, load

PATHS_ROOTS = ("docs/", "src/", "xdk/", "release/", ".github/")
PROFILE_KEYS = ("domains", "inputs", "outputs", "may_decide", "must_escalate", "prohibitions")


def is_path_like(value: str) -> bool:
    return isinstance(value, str) and value.startswith(PATHS_ROOTS)


def check_rel_path(errors, warnings, value, where, planned):
    if not isinstance(value, str) or not value.strip():
        errors.append(f"{where}: empty path")
        return
    path = Path(value)
    if path.is_absolute() or ".." in path.parts:
        errors.append(f"{where}: path must be repo-relative without '..': {value}")
        return
    if not (ROOT / value).exists() and (value.rstrip("/") + "/") not in planned:
        warnings.append(f"{where}: path does not exist and is not declared planned: {value}")


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--core", default=str(CORE_PATH))
    parser.add_argument("--binding", default=str(BINDING_PATH))
    args = parser.parse_args(argv)

    try:
        core, binding = load(args.core, args.binding)
    except Exception as exc:  # noqa: BLE001
        print(f"manifest_check: cannot load YAML: {exc}", file=sys.stderr)
        return 1

    errors: list[str] = []
    warnings: list[str] = []
    planned = {str(p).rstrip("/") + "/" for p in (binding.get("planned_paths") or [])}

    for key in ("version", "name", "fact_precedence", "profiles", "periods"):
        if key not in core:
            errors.append(f"core: missing {key}")

    profiles = core.get("profiles") or {}
    for name, profile in profiles.items():
        if not isinstance(profile, dict):
            errors.append(f"profile {name}: must be a mapping")
            continue
        for key in PROFILE_KEYS:
            if not profile.get(key):
                errors.append(f"profile {name}: missing {key}")

    core_periods = core.get("periods") or {}
    agent_ids: list[str] = []
    gate_ids: list[str] = []

    for period, info in core_periods.items():
        if not isinstance(info, dict):
            errors.append(f"core.{period}: must be a mapping")
            continue
        for key in ("phase_range", "instances_baseline", "instances_max", "agents", "gates"):
            if key not in info:
                errors.append(f"core.{period}: missing {key}")
        baseline, maximum = info.get("instances_baseline"), info.get("instances_max")
        agents = info.get("agents") or []
        if not isinstance(baseline, int) or not isinstance(maximum, int):
            errors.append(f"core.{period}: instances_baseline/max must be integers")
        else:
            if maximum < baseline:
                errors.append(f"core.{period}: instances_max < instances_baseline")
            if baseline != len(agents):
                errors.append(f"core.{period}: instances_baseline={baseline} but agents={len(agents)}")
        for agent in agents:
            aid = agent.get("id")
            if not aid:
                errors.append(f"core.{period}: agent without id")
                continue
            if aid in agent_ids:
                errors.append(f"duplicate agent id: {aid}")
            agent_ids.append(aid)
            if not agent.get("slots"):
                errors.append(f"{aid}: slots must be non-empty")
            agent_profiles = agent.get("profiles") or []
            if not agent_profiles:
                errors.append(f"{aid}: profiles must be non-empty")
            for profile in agent_profiles:
                if profile not in profiles:
                    errors.append(f"{aid}: unknown profile {profile}")
        for gate in info.get("gates") or []:
            gid = gate.get("id")
            if not gid:
                errors.append(f"core.{period}: gate without id")
                continue
            if gid in gate_ids:
                errors.append(f"duplicate gate id: {gid}")
            gate_ids.append(gid)
            if not isinstance(gate.get("blocking"), bool):
                errors.append(f"{gid}: blocking must be true/false")
            if not gate.get("criterion"):
                errors.append(f"{gid}: criterion must be non-empty")

    if binding.get("version") is None or not binding.get("project"):
        errors.append("binding: missing version/project")
    bound_periods = binding.get("periods") or {}
    if set(bound_periods) != set(core_periods):
        errors.append(f"join: period sets differ: core={sorted(core_periods)} binding={sorted(bound_periods)}")

    for period, info in bound_periods.items():
        core_info = core_periods.get(period) or {}
        core_ids = {a.get("id") for a in core_info.get("agents") or []}
        bound_agents = info.get("agents") or {}
        if set(bound_agents) != core_ids:
            missing = sorted(core_ids - set(bound_agents))
            extra = sorted(set(bound_agents) - core_ids)
            errors.append(f"join.{period}: missing bindings={missing} extra={extra}")
        for aid, bound in bound_agents.items():
            if not bound.get("write"):
                errors.append(f"binding.{aid}: write set must be non-empty")
            capacity = bound.get("capacity") or {}
            if not isinstance(capacity.get("write_items"), int) or capacity.get("write_items") < 1:
                errors.append(f"binding.{aid}: capacity.write_items must be >= 1")
            if not isinstance(capacity.get("read_items"), int) or capacity.get("read_items") < 0:
                errors.append(f"binding.{aid}: capacity.read_items must be >= 0")
            for path in bound.get("write") or []:
                check_rel_path(errors, warnings, path, f"{aid}.write", planned)
            for path in bound.get("read_only") or []:
                if is_path_like(path) and "*" not in path:
                    check_rel_path(errors, warnings, path, f"{aid}.read_only", planned)
        for path in info.get("frozen") or []:
            if is_path_like(path):
                check_rel_path(errors, warnings, path.rstrip("/"), f"{period}.frozen", planned)
        for gid in (info.get("gates") or {}):
            if gid not in gate_ids:
                errors.append(f"binding.{period}.gates: unknown gate {gid}")

    for point in binding.get("shared_write_points") or []:
        path = point.get("path")
        if not path:
            errors.append("binding.shared_write_points: entry without path")
        elif is_path_like(path):
            check_rel_path(errors, warnings, path.rstrip("/"), "shared_write_points", planned)

    for warning in warnings:
        print(f"WARN {warning}")
    for error in errors:
        print(f"FAIL {error}", file=sys.stderr)
    if errors:
        print(f"manifest_check: {len(errors)} error(s), {len(warnings)} warning(s)", file=sys.stderr)
        return 1
    print(f"manifest_check: PASS ({len(agent_ids)} agents, {len(gate_ids)} gates, "
          f"{len(profiles)} profiles, {len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
