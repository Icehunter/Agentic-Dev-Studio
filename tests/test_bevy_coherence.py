"""Check Bevy version evidence and Cargo manifest protection offline."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / ".claude/scripts"


class BevyCoherenceTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.project = Path(temporary.name)

    def coherence(self, version, locked):
        (self.project / "project.yaml").write_text(f'engine:\n  name: Bevy\n  version: "{version}"\n')
        if locked is not None:
            (self.project / "Cargo.lock").write_bytes(locked.encode("utf-8"))
        return subprocess.run(
            ["/bin/bash", ".claude/scripts/project-coherence.sh"],
            cwd=ROOT, env={**os.environ, "CLAUDE_PROJECT_DIR": str(self.project)},
            text=True, capture_output=True, check=True,
        ).stdout

    def test_lockfile_matches_version_series_and_ignores_other_crates(self):
        output = self.coherence("0.20", (
            'version = 4\n\n'
            '[[package]]\nname = "bevy_internal"\nversion = "0.19.0"\n\n'
            '[[package]]\nname = "bevy"\nversion = "0.20.1"\n'
        ).replace("\n", "\r\n"))
        self.assertRegex(output, r"\[MATCH\].*engine.version 0.20 matches Bevy 0.20.1 in Cargo.lock")

    def test_lockfile_version_mismatch(self):
        output = self.coherence("0.20", '[[package]]\nname = "bevy"\nversion = "0.19.3"\n')
        self.assertRegex(output, r"\[DIFFERS\].*Cargo.lock resolves Bevy '0.19.3'")

    def test_exact_pin_distinguishes_patch_releases(self):
        output = self.coherence("0.19.0", '[[package]]\nname = "bevy"\nversion = "0.19.1"\n')
        self.assertRegex(output, r"\[DIFFERS\].*Cargo.lock resolves Bevy '0.19.1'")

    def test_missing_lockfile_is_not_a_match(self):
        output = self.coherence("0.20", None)
        self.assertRegex(output, r"\[NOT CHECKED\].*Cargo.lock.*no readable resolved bevy package")

    def test_multiple_resolved_versions_do_not_pick_one(self):
        output = self.coherence("0.20", (
            '[[package]]\nname = "bevy"\nversion = "0.19.3"\n\n'
            '[[package]]\nname = "bevy"\nversion = "0.20.1"\n'
        ))
        self.assertRegex(output, r"\[NOT CHECKED\].*multiple versions resolved: 0.19.3 0.20.1")

    def test_manifest_guard_allows_creation_and_edit_but_reports_overwrite(self):
        command = ["bash", str(SCRIPTS / "write-guard.sh"), "--root", str(self.project),
                   "overwrite", "Cargo.toml"]

        def run(*args):
            return subprocess.run([*command, *args], text=True, capture_output=True, check=True).stdout

        self.assertNotIn("OVERWRITE", run())
        (self.project / "Cargo.toml").write_text("[workspace]\n")
        self.assertIn("OVERWRITE\tCargo.toml\t", run())
        self.assertNotIn("OVERWRITE", run("--tool", "Edit"))


if __name__ == "__main__":
    unittest.main()
