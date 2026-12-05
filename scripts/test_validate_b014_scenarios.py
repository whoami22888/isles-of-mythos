#!/usr/bin/env python3
"""Regression tests for scripts/validate_b014_scenarios.py."""
import copy
import json
import pathlib
import subprocess
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import validate_b014_scenarios as v  # noqa: E402

RESOURCES = frozenset({"resource.wood", "resource.food"})


def effects(**overrides):
    base = {"items": {}, "hp": 0, "morale": 0, "rep": {"utc": 0, "tideborn": 0, "free": 0},
            "spawn": None, "pet_xp": 0, "unlock": None, "next_event": None}
    base.update(overrides)
    return base


def scenario(sid="T-001", **overrides):
    choice = {"label": "Act", "requires": [], "outcomes": [
        {"chance": 0.6, "text": "Good.", "effects": effects(items={"resource.wood": 2})},
        {"chance": 0.4, "text": "Bad.", "effects": effects(hp=-1)},
    ]}
    base = {"id": sid, "category": "castaway", "title": "T", "zones": ["beach"],
            "trigger": {"type": "random", "chance": 0.2, "min_day": 1, "camp_level": 1,
                        "needs_item": None, "weather": None},
            "weight": 1, "cooldown_s": 60, "intro_lines": ["A line."],
            "choices": [copy.deepcopy(choice), copy.deepcopy(choice)], "history_note": "n"}
    base.update(overrides)
    return base


class ValidateB014Test(unittest.TestCase):
    def test_clean_library_has_no_errors_or_gaps(self):
        self.assertEqual(v.validate([scenario(), scenario("T-002")], RESOURCES), ([], []))

    def test_schema_errors(self):
        bad = scenario()
        bad["choices"][0]["outcomes"][0]["chance"] = 0.5  # sums to 0.9
        bad["intro_lines"] = ["x" * 61]
        bad["category"] = "romance"
        schema, _ = v.validate([bad, scenario()], RESOURCES)
        joined = "\n".join(schema)
        self.assertIn("duplicate id", joined)
        self.assertIn("sum to 0.9", joined)
        self.assertIn("over 60 chars", joined)
        self.assertIn("category 'romance'", joined)

    def test_runtime_gaps_are_reported_not_aliased(self):
        gap = scenario()
        gap["choices"][0]["outcomes"][0]["effects"] = effects(items={"timber": 2, "resource.food": -1},
                                                              next_event="missing_event")
        gap["choices"][1]["outcomes"][1]["effects"] = effects(next_event="T-002")
        schema, runtime = v.validate([gap, scenario("T-002")], RESOURCES)
        self.assertEqual(schema, [])
        joined = "\n".join(runtime)
        self.assertIn("item 'timber' is not a ResourceId", joined)  # no timber -> wood alias
        self.assertNotIn("resource.food", joined)  # decision 4: debits have defined semantics
        self.assertIn("next_event 'missing_event'", joined)
        self.assertNotIn("'T-002' does not resolve", joined)

    def test_weather_and_phase_enums_are_schema(self):
        ok = scenario()
        ok["trigger"]["weather"] = "storm"
        ok["trigger"]["phase"] = "night"
        self.assertEqual(v.validate([ok], RESOURCES), ([], []))
        bad = scenario()
        bad["trigger"]["weather"] = "hail"
        bad["trigger"]["phase"] = "dusk"
        schema, _ = v.validate([bad], RESOURCES)
        self.assertIn("weather 'hail'", "\n".join(schema))
        self.assertIn("phase 'dusk'", "\n".join(schema))

    def test_shipped_library_is_runtime_ready(self):
        library = json.loads(v.DEFAULT_LIBRARY.read_text())
        self.assertEqual(len(library), 150)
        self.assertEqual(v.validate(library, v.load_resource_ids()), ([], []))

    def test_resource_ids_come_from_the_server_catalogue(self):
        ids = v.load_resource_ids()
        self.assertIn("resource.wood", ids)
        self.assertNotIn("timber", ids)

    def test_cli_strict_fails_on_runtime_gaps(self):
        tmp = pathlib.Path(self.id().replace(".", "_") + ".json")
        gap = scenario()
        gap["choices"][0]["outcomes"][0]["effects"] = effects(items={"timber": 2})
        tmp.write_text(json.dumps([gap]))
        self.addCleanup(tmp.unlink)
        script = str(pathlib.Path(v.__file__))
        self.assertEqual(subprocess.run([sys.executable, script, str(tmp)], capture_output=True).returncode, 0)
        self.assertEqual(subprocess.run([sys.executable, script, str(tmp), "--strict"], capture_output=True).returncode, 1)


if __name__ == "__main__":
    unittest.main()
