import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class StatusLine(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.project = Path(temp.name)
        self.statusline = self.project / ".claude/statusline.sh"
        hooks = self.statusline.parent / "hooks"
        hooks.mkdir(parents=True)
        shutil.copyfile(ROOT / ".claude/statusline.sh", self.statusline)
        shutil.copyfile(ROOT / ".claude/hooks/yaml-helper.sh", hooks / "yaml-helper.sh")
        scripts = self.statusline.parent / "scripts"
        scripts.mkdir()
        for name in ("kind-read.sh", "yaml-get.awk"):
            shutil.copyfile(ROOT / ".claude/scripts" / name, scripts / name)
        gate = Path(".claude/kinds/_software/scripts/gate.sh")
        self.write(gate, (ROOT / gate).read_text(encoding="utf-8"))
        self.env = dict(os.environ)
        self.env.pop("CLAUDE_PROJECT_DIR", None)

    def write(self, path, contents):
        path = self.project / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents, encoding="utf-8")

    def run_status(self, *args, payload="", cwd=None):
        result = subprocess.run(
            ["bash", self.statusline, *args], input=payload, capture_output=True,
            text=True, cwd=cwd or self.project, env=self.env, check=True,
        )
        self.assertEqual(result.stderr, "")
        return result.stdout

    def test_project_only_shows_production_breadcrumb(self):
        self.write("project.yaml", "project:\n  stage: Production\nmodes:\n  rigor: standard\n")
        self.write(
            "production/session-state/active.md",
            "<!-- STATUS -->\nEpic: Shipping\nFeature: Saves\nTask: Autosave\n<!-- /STATUS -->\n",
        )
        self.assertEqual(
            self.run_status("--project-only", payload="this is not Claude JSON"),
            "Production · standard | Shipping > Saves > Autosave\n",
        )

    def test_project_only_shows_minimal_story_progress(self):
        self.write("project.yaml", "project:\n  stage: Concept\nmodes:\n  rigor: minimal\n")
        self.write("production/epics/e-001/story-001.md", "> **Status**: Complete, verified")
        self.write("production/epics/e-001/story-002.md", "- Status: Not Done\n")
        self.assertEqual(self.run_status("--project-only"), "Minimal · 1/2 stories\n")

    def test_claude_json_keeps_model_context_and_workspace_root(self):
        self.write("project.yaml", "project:\n  stage: Polish\nmodes:\n  rigor: full\n")
        subdir = self.project / "src"
        subdir.mkdir()
        payload = json.dumps({
            "model": {"display_name": "Claude test"},
            "context_window": {"used_percentage": 42},
            "workspace": {"project_dir": str(self.project), "current_dir": str(subdir)},
        })
        self.assertEqual(
            self.run_status(payload=payload, cwd=subdir),
            "ctx: 42% | Claude test | Polish · full",
        )

    def test_software_kinds_show_the_design_gate_status(self):
        self.write("docs/design/STATUS.md", 'stage: "Design"\nrigor: FULL\n')
        payload = json.dumps({
            "model": {"display_name": "Claude test"},
            "context_window": {"used_percentage": 17},
        })
        for kind in ("service", "application", "tool", "generic", "engine", "library"):
            with self.subTest(kind=kind):
                self.write(
                    "project.yaml",
                    f"project:\n  kind: {kind}\n  stage: Production\nmodes:\n  rigor: minimal\n",
                )
                self.assertEqual(self.run_status("--project-only"), "Design · full\n")
                self.assertEqual(
                    self.run_status(payload=payload), "ctx: 17% | Claude test | Design · full",
                )

    def test_gate_status_only_returns_two_observations(self):
        gate = self.project / ".claude/kinds/_software/scripts/gate.sh"
        result = subprocess.run(
            ["bash", gate, self.project, "--status-only"], capture_output=True,
            text=True, check=True,
        )
        self.assertEqual(result.stdout, "STAGE: unset\nRIGOR: minimal\n")

    def test_project_only_does_not_read_stdin(self):
        command = ["bash", self.statusline, "--project-only"]
        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True, cwd=self.project, env=self.env) as process:
            try:
                self.assertEqual(process.wait(timeout=2), 0)
                self.assertEqual(process.stdout.read(), "Concept\n")
            finally:
                if process.poll() is None:
                    process.kill()


if __name__ == "__main__":
    unittest.main()
