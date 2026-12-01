"""Regression tests for scripts/verify_build_acceptance.sh (Prompt 040 follow-up).

Covers the PR #327 review findings: the script must be executable and must only
invoke npm scripts that actually exist, and its production-database guard must
compare the database name rather than a substring of the whole URL.
npm is replaced by a stub on PATH, so no database, migration or network access occurs.
"""
import json
import os
import pathlib
import shutil
import stat
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "verify_build_acceptance.sh"
# Resolve absolute executables once so no subprocess relies on a partial path lookup.
BASH = shutil.which("bash") or "/bin/bash"
GIT = shutil.which("git") or "/usr/bin/git"

STUB_NPM = """#!/usr/bin/env bash
printf '%s\\n' "$*" >> "$NPM_CALLS"
exit 0
"""


class VerifyBuildAcceptanceTest(unittest.TestCase):
    """Runs the acceptance script against a stubbed npm and inspects the calls it makes."""

    def setUp(self):
        """Create a temp PATH whose npm stub records each invocation."""
        tmp = pathlib.Path(self.enterContext(tempfile.TemporaryDirectory()))
        bindir = tmp / "bin"
        bindir.mkdir()
        npm = bindir / "npm"
        npm.write_text(STUB_NPM)
        npm.chmod(0o755)
        self.calls = tmp / "npm-calls.txt"
        self.report = tmp / "report.txt"
        self.env = {
            "PATH": f"{bindir}{os.pathsep}{os.environ.get('PATH', '')}",
            "HOME": str(tmp),
            "NPM_CALLS": str(self.calls),
            "VERIFY_REPORT_PATH": str(self.report),
        }

    def run_script(self, **extra):
        """Run the script with the stub environment plus `extra`; callers assert the exit code."""
        env = dict(self.env)
        env.update(extra)
        return subprocess.run(
            [BASH, str(SCRIPT)], env=env, capture_output=True, text=True, timeout=120, check=False
        )

    def npm_calls(self):
        """Return the argument lines recorded by the npm stub."""
        return self.calls.read_text().splitlines() if self.calls.exists() else []

    def test_script_is_committed_executable(self):
        """The script is executable on disk and committed with git mode 100755."""
        mode = SCRIPT.stat().st_mode
        self.assertTrue(mode & stat.S_IXUSR, "verify_build_acceptance.sh must be executable")
        tracked = subprocess.run(
            [GIT, "ls-files", "-s", str(SCRIPT.relative_to(ROOT))],
            cwd=ROOT, capture_output=True, text=True, check=False,
        )
        if tracked.returncode == 0 and tracked.stdout.strip():
            self.assertTrue(tracked.stdout.startswith("100755"), tracked.stdout)

    def test_only_existing_npm_scripts_are_invoked(self):
        """Every npm call names a script defined in the matching package.json."""
        result = self.run_script(DATABASE_URL="postgres://u:p@127.0.0.1:5432/isles_test")
        calls = self.npm_calls()
        self.assertTrue(calls, result.stdout + result.stderr)
        root_scripts = json.loads((ROOT / "package.json").read_text())["scripts"]
        server_scripts = json.loads((ROOT / "server" / "package.json").read_text())["scripts"]
        for call in calls:
            args = call.split()
            if args[:1] == ["test"]:
                name = "test"
                rest = args[1:]
            else:
                self.assertEqual(args[0], "run", call)
                name = args[1]
                rest = args[2:]
            scripts = server_scripts if "--workspace=server" in rest else root_scripts
            self.assertIn(name, scripts, f"npm script `{name}` does not exist (call: npm {call})")
        migrate = [c for c in calls if "migrate" in c]
        self.assertEqual(migrate, [
            "run migrate:up --workspace=server",
            "run migrate:down --workspace=server",
            "run migrate:up --workspace=server",
        ])

    def assert_refused(self, result):
        """Assert the guard refused and no npm step ran."""
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("REFUSING", result.stdout)
        self.assertEqual(self.npm_calls(), [], "no npm step may run after a refusal")

    def test_refuses_production_environment(self):
        """ENVIRONMENT=production is refused outright."""
        self.assert_refused(self.run_script(
            ENVIRONMENT="production", DATABASE_URL="postgres://u:p@127.0.0.1/isles_test"))

    def test_refuses_isles_test_substring_outside_database_name(self):
        """`isles_test` in the password, host, query or a longer name does not pass the guard."""
        for url in (
            "postgres://u:isles_test@prod-db.internal:5432/isles",
            "postgres://u:p@prod-db.internal:5432/isles?application_name=isles_test",
            "postgres://u:p@db.internal:5432/isles_live?x=isles_test",
            "postgres://u:p@db.internal:5432/isles_test_copy",
        ):
            with self.subTest(url=url):
                if self.calls.exists():
                    self.calls.unlink()
                self.assert_refused(self.run_script(DATABASE_URL=url))

    def test_allow_nontest_db_still_refuses_production_looking_url(self):
        """ALLOW_NONTEST_DB cannot override a production-looking URL."""
        self.assert_refused(self.run_script(
            ALLOW_NONTEST_DB="1", DATABASE_URL="postgres://u:p@prod-db.internal:5432/isles"))

    def test_accepts_isles_test_with_query_string(self):
        """A real isles_test database with query parameters is accepted."""
        url = "postgres://u:p@127.0.0.1:5432/isles_test?sslmode=disable"
        result = self.run_script(DATABASE_URL=url)
        self.assertNotIn("REFUSING", result.stdout)
        self.assertTrue(self.npm_calls())


if __name__ == "__main__":
    unittest.main()
