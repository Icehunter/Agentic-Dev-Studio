"""Verify Bevy QA scaffold discovery and non-overwriting behavior."""

from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / ".claude/scripts"
ARTIFACTS = {
    "tests/README.md",
    "production/qa/evidence/.gitkeep",
    "tests/smoke/critical-paths.md",
}


class BevyScaffoldTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.write("project.yaml", "engine:\n  name: Bevy\n  version: 0.20.1\n")
        self.write("Cargo.toml", "[workspace]\n")

    def write(self, path, contents):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(contents, encoding="utf-8")

    def command(self, script, *args):
        return subprocess.run(
            ["bash", str(SCRIPTS / script), "--root", str(self.root), *args],
            text=True, capture_output=True, check=True,
        ).stdout

    def scaffold(self, *options):
        return self.command("test-scaffold.sh", "Bevy", *options, "--date", "2026-12-15")

    def test_list_and_dry_run_report_the_same_local_files(self):
        paths = set(self.scaffold("--list").splitlines())
        self.assertEqual(paths, ARTIFACTS)
        planned = {
            line.split("\t", 1)[1]
            for line in self.scaffold("--dry-run").splitlines()
            if line.startswith("WOULD_CREATE\t")
        }
        self.assertEqual(planned, paths)
        self.assertTrue(all(not (self.root / path).exists() for path in paths))

    def test_creation_writes_cargo_instructions_and_leaves_ci_absent(self):
        output = self.scaffold()
        for path in ARTIFACTS:
            self.assertIn(f"CREATED\t{path}", output)
            self.assertTrue((self.root / path).is_file())
            guard = self.command("write-guard.sh", "overwrite", path)
            self.assertIn(f"OVERWRITE\t{path}\t", guard)
        readme = (self.root / "tests/README.md").read_text(encoding="utf-8")
        self.assertIn("Bevy 0.20.1", readme)
        self.assertIn("cargo test --locked", readme)
        self.assertIn("2026-12-15", readme)
        self.assertFalse((self.root / ".github").exists())

    def test_rerun_preserves_existing_local_files_and_ci(self):
        ci = ".github/workflows/tests.yml"
        for path in ARTIFACTS | {ci}:
            self.write(path, f"local {path}\n")
        output = self.scaffold()
        for path in ARTIFACTS | {ci}:
            self.assertEqual((self.root / path).read_text(), f"local {path}\n")
        self.assertIn("created\t0", output)
        self.assertNotIn(ci, output)


if __name__ == "__main__":
    unittest.main()
