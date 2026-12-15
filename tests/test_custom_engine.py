"""Verify explicit commands and evidence for a Custom engine project."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNNER = ROOT / ".claude/scripts/test-run.sh"
CONFIG = ROOT / ".claude/hooks/yaml-helper.sh"


class CustomEngineTest(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.config = self.root / "project.yaml"
        self.log = self.root / "test.log"
        self.config.write_text("engine:\n  name: Custom\n", encoding="utf-8")

    def run_custom(self, *args):
        result = subprocess.run(
            ["bash", RUNNER, "custom", "--root", self.root, "--log", self.log, *args],
            capture_output=True, text=True, timeout=20,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def set_command(self, command):
        with self.config.open("a", encoding="utf-8") as config:
            config.write(f'commands:\n  test: "{command}"\n')

    def test_custom_is_a_valid_engine_name(self):
        result = subprocess.run(
            ["bash", CONFIG, "validate_yaml_enum", self.config],
            capture_output=True, text=True, timeout=20,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_project_command_runs_and_leaves_evidence(self):
        self.set_command("echo 'one custom check completed'")
        report = self.run_custom()
        self.assertIn("engine\tCustom", report)
        self.assertIn("command\tcommands.test\t", report)
        self.assertIn("exit\t0", report)
        self.assertIn("zero_tests\tunknown", report)
        self.assertIn("rule\tcustom:0", report)
        self.assertEqual(self.log.read_text(), "one custom check completed\n")

    def test_explicit_command_overrides_project_command(self):
        self.set_command("exit 0")
        report = self.run_custom("--cmd", "echo 'fixture failed'; exit 7")
        self.assertIn("command\t--cmd\t", report)
        self.assertIn("exit\t7", report)
        self.assertIn("rule\tcustom:nonzero", report)
        self.assertEqual(self.log.read_text(), "fixture failed\n")

    def test_missing_command_does_not_invoke_a_runner(self):
        report = self.run_custom()
        self.assertIn("ran\tno\tno Custom test command", report)
        self.assertIn("rule\trunner-unavailable", report)
        self.assertFalse(self.log.exists())

    def test_dry_run_only_selects_the_command(self):
        self.set_command("touch should-not-exist")
        report = self.run_custom("--dry-run")
        self.assertIn("command\tcommands.test\ttouch should-not-exist", report)
        self.assertIn("ran\tno\tdry run", report)
        self.assertFalse((self.root / "should-not-exist").exists())
        self.assertFalse(self.log.exists())


if __name__ == "__main__":
    unittest.main()
