"""Cold-open contract for the 15-minute onboarding sequence.

Static fallback for environments without Godot. It evaluates the declared phase
durations and budget numerically rather than matching literal source text. The
executed contract is client-godot/tests/onboarding_sequence_test.gd (Godot headless).
"""

from __future__ import annotations

import ast
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "onboarding_sequence.gd"
SCENE = ROOT / "scenes" / "onboarding_sequence.tscn"
EXPECTED_ORDER = ["tutorial_cannon_battle", "scripted_shipwreck", "mythos_rescue", "first_campsite_placement"]


def _budget_seconds(script: str) -> int:
    match = re.search(r"const\s+COLD_OPEN_BUDGET_SECONDS\s*:?=\s*([0-9\s*+]+)$", script, re.M)
    if not match:
        raise AssertionError("COLD_OPEN_BUDGET_SECONDS constant not found")
    return _evaluate(ast.parse(match.group(1).strip(), mode="eval").body)


def _evaluate(node: ast.AST) -> int:
    """Evaluate an integer + / * expression without eval()."""
    if isinstance(node, ast.Constant) and isinstance(node.value, int):
        return node.value
    if isinstance(node, ast.BinOp) and isinstance(node.op, (ast.Add, ast.Mult)):
        left, right = _evaluate(node.left), _evaluate(node.right)
        return left + right if isinstance(node.op, ast.Add) else left * right
    raise AssertionError("budget must be an integer + / * expression")


def _phases(script: str) -> list[tuple[str, int, bool]]:
    pattern = r'\{"id":\s*"([a-z_]+)",\s*"seconds":\s*(\d+),\s*"requires_action":\s*(true|false)\}'
    return [(pid, int(sec), action == "true") for pid, sec, action in re.findall(pattern, script)]


class OnboardingSequenceTests(unittest.TestCase):
    def test_cold_open_covers_the_four_published_beats_within_15_minutes(self) -> None:
        script = SCRIPT.read_text(encoding="utf-8")
        phases = _phases(script)
        self.assertEqual([pid for pid, _, _ in phases], EXPECTED_ORDER)
        self.assertTrue(all(seconds > 0 and action for _, seconds, action in phases))
        budget = _budget_seconds(script)
        self.assertEqual(budget, 15 * 60)
        self.assertLessEqual(sum(seconds for _, seconds, _ in phases), budget)
        self.assertIn('path="res://scripts/onboarding_sequence.gd"', SCENE.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
