"""Exercise staged GDD section warnings through the real commit hook."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HOOK = ROOT / ".claude/hooks/validate-commit.sh"
STANDARD = """## Summary

## Overview

## Detailed Design

## Edge Cases

## Dependencies

None — this system references no other GDD.

## Acceptance Criteria
"""


class ValidateCommitGddTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        hooks = self.root / ".claude/hooks"
        hooks.mkdir(parents=True)
        shutil.copy(ROOT / ".claude/hooks/yaml-helper.sh", hooks)
        self.write("project.yaml", "modes:\n  workflow: standard\n")
        self.git("init", "-q")

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, check=True, capture_output=True)

    def write(self, relative, text):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def run_hook(self):
        payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "git commit -m test"}})
        result = subprocess.run(
            ["bash", str(HOOK)], cwd=self.root, input=payload, text=True, capture_output=True,
            timeout=15, env={**os.environ, "CLAUDE_PROJECT_DIR": str(self.root)},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout + result.stderr

    def test_summary_and_section_names_must_be_headings(self):
        self.write("design/gdd/test.md", STANDARD.replace(
            "## Summary", "This summary mentions edge cases."
        ).replace("## Edge Cases", "```markdown\n<!--\n## Edge Cases\n```"))
        self.git("add", "design")
        output = self.run_hook()
        self.assertIn("workflow=standard: Summary", output)
        self.assertIn("workflow=standard: Edge Cases", output)
        self.assertNotIn("Detailed Rules", output)
        self.assertNotIn("Dependencies", output)
        self.assertNotIn("Acceptance Criteria", output)

    def test_category_and_dependency_use_the_committed_versions(self):
        self.write("design/gdd/test.md", STANDARD.replace(
            "None — this system references no other GDD.", "- Movement"
        ))
        self.write("design/gdd/systems-index.md", """| System Name | Category | Design Doc |
| --- | --- | --- |
| Combat | Gameplay | [Combat](test.md) |
| Movement | Core | design/gdd/movement.md |
""")
        self.git("add", "design")
        self.write("design/gdd/systems-index.md", "")
        output = self.run_hook()
        self.assertIn("Visual/Audio", output)
        self.assertIn("Game Feel", output)
        self.assertIn("Cross-References", output)
        self.assertNotIn("DESIGN: design/gdd/systems-index.md", output)

    def test_standard_tuning_override(self):
        self.write("project.yaml", "modes:\n  workflow: standard\nworkflow_overrides:\n  tuning_knobs: true\n")
        self.write("design/gdd/test.md", STANDARD)
        self.git("add", "design")
        self.assertIn("Tuning Knobs", self.run_hook())

    def test_full_workflow_recognizes_gdd_links_without_an_index(self):
        self.write("project.yaml", "modes:\n  workflow: full\n")
        body = STANDARD.replace("None — this system references no other GDD.", "See [another system](design/gdd/related.md).")
        self.write("design/gdd/test.md", body)
        self.git("add", "design")
        output = self.run_hook()
        for section in ("Player Fantasy", "Formulas", "Tuning Knobs", "Cross-References"):
            self.assertIn(f"workflow=full: {section}", output)

    def test_complete_standard_and_optional_minimal(self):
        self.write("design/gdd/test.md", STANDARD)
        self.git("add", "design")
        self.assertNotIn("DESIGN:", self.run_hook())
        self.write("project.yaml", "modes:\n  workflow: minimal\n")
        self.write("design/gdd/test.md", "# Draft\n")
        self.git("add", "design")
        self.assertNotIn("DESIGN:", self.run_hook())


if __name__ == "__main__":
    unittest.main()
