"""Verify Bevy test classification with trusted dependency-free Cargo fixtures."""

import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / ".claude/scripts"


@unittest.skipUnless(shutil.which("cargo"), "Cargo is required for the real libtest fixtures")
class BevyTestRunTest(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.environment = {**os.environ, "CARGO_NET_OFFLINE": "true"}
        (self.root / "Cargo.toml").write_text(
            '[package]\nname = "studio_runner_fixture"\nversion = "0.1.0"\nedition = "2021"\n'
        )
        (self.root / "src").mkdir()
        self.source = self.root / "src/lib.rs"
        self.source.touch()
        subprocess.run(
            ["cargo", "generate-lockfile", "--offline"], cwd=self.root,
            env=self.environment, check=True, capture_output=True, timeout=30,
        )

    def run_tests(self, *options):
        result = subprocess.run(
            ["bash", SCRIPTS / "test-run.sh", "Bevy", "--root", self.root,
             "--log", self.root / "run.log", *options],
            env=self.environment, capture_output=True, text=True, timeout=45,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def test_real_libtest_output_distinguishes_success_failure_and_compile_error(self):
        cases = (
            ("#[test] fn sample() { assert_eq!(2, 2); }", "bevy:pass", "passed=1 failed=0"),
            ("#[test] fn sample() { assert_eq!(2, 3); }", "bevy:failed", "passed=0 failed=1"),
            ("fn invalid() { missing_function(); }", "bevy:command-failed", "zero_tests\tunknown"),
        )
        for source, rule, evidence in cases:
            with self.subTest(rule=rule):
                self.source.write_text(source)
                result = self.run_tests()
                self.assertIn(f"rule\t{rule}\t", result)
                self.assertIn(evidence, result)

    def test_ignored_and_unrecognized_results_do_not_pass(self):
        self.source.write_text("#[test] #[ignore] fn skipped() {}")
        result = self.run_tests()
        self.assertIn("rule\tbevy:zero-tests", result)
        self.assertIn("ignored=1", result)
        self.assertIn("rule\tbevy:no-count", self.run_tests("--cmd", "echo fixture"))

    def test_dry_run_uses_engine_defaults_without_building(self):
        result = self.run_tests("--dry-run")
        self.assertIn("command\tdefault\tcargo test --locked", result)
        self.assertIn("ran\tno\tdry run", result)
        self.assertFalse((self.root / "run.log").exists())

    def test_engine_schema_and_specialist_routing(self):
        config = self.root / "project.yaml"
        config.write_text("engine:\n  name: Bevy\n")
        script = SCRIPTS.parent / "hooks/yaml-helper.sh"
        checked = subprocess.run(["bash", script, "validate_yaml_enum", config], capture_output=True, text=True)
        self.assertEqual(checked.returncode, 0, checked.stderr)
        resolved = subprocess.run(
            ["bash", script, "resolve_config", "--keys", "specialists,engine_row"],
            check=True, capture_output=True, text=True, cwd=self.root,
        )
        self.assertIn("primary=bevy-specialist", resolved.stdout)
        self.assertIn("code_root=src(", resolved.stdout)
