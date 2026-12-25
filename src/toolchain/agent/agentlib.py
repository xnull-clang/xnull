#!/usr/bin/env python3
"""Shared loading and capability resolution for the XNull agent team."""
import fnmatch
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
CORE_PATH = ROOT / "src" / "toolchain" / "agent" / "team-core.yaml"
BINDING_PATH = ROOT / "src" / "toolchain" / "agent" / "bindings" / "xnull.yaml"

CAPABILITY_KEYS = ("domains", "inputs", "outputs", "may_decide", "must_escalate", "prohibitions")


def load(core_path=CORE_PATH, binding_path=BINDING_PATH):
    core = yaml.safe_load(Path(core_path).read_text(encoding="utf-8"))
    binding = yaml.safe_load(Path(binding_path).read_text(encoding="utf-8"))
    return core, binding


def _union(*values):
    result = []
    for value in values:
        for item in value:
            if item not in result:
                result.append(item)
    return result


def resolve_agent(core, binding, period: str, agent_id: str):
    period_core = (core.get("periods") or {}).get(period) or {}
    agent = next((a for a in period_core.get("agents") or [] if a.get("id") == agent_id), None)
    if agent is None:
        return None
    bound = ((binding.get("periods") or {}).get(period) or {}).get("agents", {}).get(agent_id)
    if bound is None:
        return None

    profiles = agent.get("profiles") or []
    capability = {}
    for key in CAPABILITY_KEYS:
        capability[key] = _union(*[
            (core.get("profiles", {}).get(profile, {}) or {}).get(key, []) for profile in profiles
        ])
    return {
        "id": agent_id,
        "period": period,
        "slots": agent.get("slots", []),
        "profiles": profiles,
        "capability": capability,
        "write": bound.get("write", []),
        "read_only": bound.get("read_only", []),
        "capacity": bound.get("capacity", {}),
    }


def normalize(value: str) -> str:
    return value.strip().replace("\\", "/").lstrip("./")


def matches(path: str, rule: str) -> bool:
    rule = normalize(rule).rstrip("/")
    if not rule:
        return False
    if "*" in rule or "?" in rule:
        return fnmatch.fnmatchcase(path, rule)
    return path == rule or path.startswith(rule + "/")


def frozen_paths(binding, period: str) -> list[str]:
    return [
        f for f in ((binding.get("periods") or {}).get(period) or {}).get("frozen", [])
        if isinstance(f, str) and f.startswith(("docs/", "src/", "release/", "xdk/", ".github/"))
    ]
