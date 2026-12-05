#!/usr/bin/env python3
"""Validate the B-014 pirate & castaway scenario library.

Two layers, reported separately:

* schema  - the B-014 lead-order schema (Notion Agent Orchestrator, 2026-11-21):
            unique ids, allowed categories/zones/trigger types, 2-4 choices,
            2-3 outcomes per choice, outcome chances summing to 1, intro lines
            (max 3, 60 chars), approved weather/phase enums (owner decision
            B-014 #2, 2026-12-06). Schema errors always fail.
* runtime - references that need an authoritative runtime contract before the
            library can be integrated. Nothing is aliased or invented here:
              - effects.items keys must be ResourceId values parsed from
                server/src/resource.ts (RESOURCE_CATALOGUE)
              - effects.next_event must be null or an existing scenario id
              - spawn/unlock must be null (no local spawn or unlock registry yet)
            Runtime gaps are listed; they fail only with --strict.

Owner decisions applied 2026-12-06 (docs/content/B014_CONTRACT_DECISIONS.md):
  1 items      canonical ResourceId only; no separate item catalogue, no aliases
  2 weather    enum WEATHER_STATES, day phase enum DAY_PHASES (night is a phase)
  3 next_event unresolved follow-ups nulled until authored
  4 debits     negative item deltas are allowed: a choice is unavailable unless
               the player holds the largest debit of every item it can debit
               (fail, never clamp); server/src/scenarios/scenarios.ts enforces it

Usage: validate_b014_scenarios.py [library.json] [--strict] [--json]
"""
import argparse
import json
import math
import pathlib
import re
import sys
from collections import Counter

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_LIBRARY = ROOT / "server" / "src" / "scenarios" / "b014-scenario-library.json"
RESOURCE_SOURCE = ROOT / "server" / "src" / "resource.ts"

CATEGORIES = {"pirate", "castaway", "wildlife", "weather", "sea", "discovery", "mythos", "faction", "mystery"}
ZONES = {"beach", "jungle", "cliff", "reef", "cave", "outpost", "sea", "isle"}
TRIGGER_TYPES = {"random", "time", "location", "action"}
EFFECT_KEYS = {"items", "hp", "morale", "rep", "spawn", "pet_xp", "unlock", "next_event"}
REP_KEYS = {"utc", "tideborn", "free"}
WEATHER_STATES = {"clear", "calm", "rain", "wind", "storm"}
DAY_PHASES = {"day", "night"}
MAX_INTRO_LINES = 3
MAX_INTRO_CHARS = 60


def load_resource_ids(source=RESOURCE_SOURCE):
    text = pathlib.Path(source).read_text()
    block = re.search(r"RESOURCE_CATALOGUE\s*=\s*Object\.freeze\(\[(.*?)\]\)", text, re.S)
    if not block:
        raise SystemExit(f"cannot find RESOURCE_CATALOGUE in {source}")
    ids = re.findall(r'id:\s*"([^"]+)"', block.group(1))
    if not ids:
        raise SystemExit(f"RESOURCE_CATALOGUE in {source} has no ids")
    return frozenset(ids)


def _is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def validate(library, resource_ids):
    schema, runtime = [], []
    if not isinstance(library, list) or not library:
        return ["root must be a non-empty JSON array"], runtime
    ids = Counter(s.get("id") for s in library if isinstance(s, dict))
    for dup, count in ids.items():
        if count > 1:
            schema.append(f"{dup}: duplicate id ({count} times)")
    known_ids = set(ids)

    for index, scenario in enumerate(library):
        if not isinstance(scenario, dict):
            schema.append(f"[{index}]: scenario must be an object")
            continue
        sid = scenario.get("id") or f"[{index}]"
        if not isinstance(scenario.get("id"), str) or not scenario["id"]:
            schema.append(f"{sid}: missing id")
        if scenario.get("category") not in CATEGORIES:
            schema.append(f"{sid}: category {scenario.get('category')!r} not allowed")
        zones = scenario.get("zones")
        if not isinstance(zones, list) or not zones or any(z not in ZONES for z in zones):
            schema.append(f"{sid}: zones {zones!r} must be a non-empty list of {sorted(ZONES)}")
        trigger = scenario.get("trigger")
        if not isinstance(trigger, dict):
            schema.append(f"{sid}: trigger must be an object")
            trigger = {}
        if trigger.get("type") not in TRIGGER_TYPES:
            schema.append(f"{sid}: trigger.type {trigger.get('type')!r} not allowed")
        chance = trigger.get("chance")
        if not _is_number(chance) or not 0 < chance <= 1:
            schema.append(f"{sid}: trigger.chance {chance!r} must be in (0, 1]")
        if trigger.get("weather") is not None and trigger.get("weather") not in WEATHER_STATES:
            schema.append(f"{sid}: trigger.weather {trigger['weather']!r} not in {sorted(WEATHER_STATES)}")
        if trigger.get("phase") is not None and trigger.get("phase") not in DAY_PHASES:
            schema.append(f"{sid}: trigger.phase {trigger['phase']!r} not in {sorted(DAY_PHASES)}")
        if trigger.get("needs_item") is not None and trigger.get("needs_item") not in resource_ids:
            runtime.append(f"{sid}: trigger.needs_item {trigger['needs_item']!r} is not a ResourceId")
        lines = scenario.get("intro_lines")
        if not isinstance(lines, list) or not 1 <= len(lines) <= MAX_INTRO_LINES:
            schema.append(f"{sid}: intro_lines must have 1-{MAX_INTRO_LINES} lines")
        else:
            for line in lines:
                if not isinstance(line, str) or len(line) > MAX_INTRO_CHARS:
                    schema.append(f"{sid}: intro line over {MAX_INTRO_CHARS} chars: {line!r}")
        choices = scenario.get("choices")
        if not isinstance(choices, list) or not 2 <= len(choices) <= 4:
            schema.append(f"{sid}: needs 2-4 choices")
            continue
        for cindex, choice in enumerate(choices):
            where = f"{sid} choice {cindex + 1}"
            outcomes = choice.get("outcomes") if isinstance(choice, dict) else None
            if not isinstance(outcomes, list) or not 2 <= len(outcomes) <= 3:
                schema.append(f"{where}: needs 2-3 outcomes")
                continue
            total = 0.0
            for oindex, outcome in enumerate(outcomes):
                owhere = f"{where} outcome {oindex + 1}"
                ochance = outcome.get("chance") if isinstance(outcome, dict) else None
                if not _is_number(ochance) or not 0 < ochance <= 1:
                    schema.append(f"{owhere}: chance {ochance!r} must be in (0, 1]")
                else:
                    total += ochance
                effects = outcome.get("effects") if isinstance(outcome, dict) else None
                if not isinstance(effects, dict) or set(effects) != EFFECT_KEYS:
                    schema.append(f"{owhere}: effects must have exactly {sorted(EFFECT_KEYS)}")
                    continue
                rep = effects.get("rep")
                if not isinstance(rep, dict) or set(rep) != REP_KEYS:
                    schema.append(f"{owhere}: rep must have exactly {sorted(REP_KEYS)}")
                items = effects.get("items")
                if not isinstance(items, dict):
                    schema.append(f"{owhere}: items must be an object")
                    items = {}
                for key, delta in items.items():
                    if not isinstance(delta, int) or isinstance(delta, bool) or delta == 0:
                        schema.append(f"{owhere}: item {key!r} delta {delta!r} must be a non-zero integer")
                    if key not in resource_ids:
                        runtime.append(f"{owhere}: item {key!r} is not a ResourceId")
                nxt = effects.get("next_event")
                if nxt is not None and nxt not in known_ids:
                    runtime.append(f"{owhere}: next_event {nxt!r} does not resolve to a scenario id")
                for key in ("spawn", "unlock"):
                    if effects.get(key) is not None:
                        runtime.append(f"{owhere}: {key} {effects[key]!r} has no runtime registry")
            if not math.isclose(total, 1.0, abs_tol=1e-9):
                schema.append(f"{where}: outcome chances sum to {total:g}, expected 1")
    return schema, runtime


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("library", nargs="?", default=str(DEFAULT_LIBRARY))
    parser.add_argument("--strict", action="store_true", help="also fail on unresolved runtime contract gaps")
    parser.add_argument("--json", action="store_true", help="print a machine-readable summary")
    args = parser.parse_args(argv)
    library = json.loads(pathlib.Path(args.library).read_text())
    schema, runtime = validate(library, load_resource_ids())
    kinds = Counter(re.sub(r"^.*?: ", "", gap).split(" ")[0] for gap in runtime)
    if args.json:
        print(json.dumps({"scenarios": len(library) if isinstance(library, list) else 0,
                          "schema_errors": schema, "runtime_gaps": len(runtime),
                          "runtime_gap_kinds": dict(kinds)}, indent=2))
    else:
        for line in schema:
            print(f"SCHEMA {line}")
        for line in runtime:
            print(f"RUNTIME {line}")
        count = len(library) if isinstance(library, list) else 0
        print(f"B-014: {count} scenarios, {len(schema)} schema errors, {len(runtime)} runtime contract gaps")
    status_stream = sys.stderr if args.json else sys.stdout
    if schema:
        print("B-014 schema FAIL", file=status_stream)
        return 1
    if runtime and args.strict:
        print("B-014 runtime contract FAIL (not runtime-ready)", file=status_stream)
        return 1
    print("B-014 schema PASS" + ("" if not runtime else " (runtime contract gaps remain; see --strict)"),
          file=status_stream)
    return 0


if __name__ == "__main__":
    sys.exit(main())
