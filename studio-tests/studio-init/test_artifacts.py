import importlib.util
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


SOURCE = Path(__file__).resolve().parents[2]


def load_module(name):
    spec = importlib.util.spec_from_file_location(name, SOURCE / "tools/studio-init" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class ArtifactValidation(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        for folder in ("hooks", "scripts"):
            shutil.copytree(SOURCE / ".claude" / folder, self.root / ".claude" / folder)
        (self.root / "docs").mkdir()
        (self.root / "docs/report with spaces.md").write_text("Review\n", encoding="utf-8")
        self.hook = self.root / ".claude/hooks/validate-agent-artifact.sh"
        self.runtime = load_module("hook-runtime")

    def shell(self, *args, payload=None):
        return subprocess.run(
            ["bash", self.hook, *args], cwd=self.root, text=True, capture_output=True,
            input=json.dumps(payload) if payload else "", check=True,
        ).stdout

    def event(self, **fields):
        result = self.runtime.evaluate(self.root, {
            "hook_event_name": "SubagentStop", "agent_type": "qa-tester", **fields,
        })
        self.assertEqual("", result["blocked"])
        return result["warnings"]

    def test_explicit_file_and_missing_file(self):
        self.assertEqual("", self.shell("--path", "docs/report with spaces.md"))
        self.assertEqual("", self.shell("--path", str(self.root / "docs/report with spaces.md")))
        self.assertIn("not on disk: docs/missing.md", self.shell("--path", "docs/missing.md"))
        self.assertIn("not a regular file", self.shell("--path", "docs"))

    def test_the_check_never_uses_unsafe_or_placeholder_paths(self):
        (self.root / "docs/link").symlink_to(self.root.parent, target_is_directory=True)
        for path in ("../private.md", "/private.md", "docs/link/private.md", "./docs/<path>"):
            self.assertIn("check did not run", self.shell("--path", path))

    def test_runtime_uses_only_the_originating_contract(self):
        self.assertEqual("", self.event(last_assistant_message="Write your full output to `docs/no.md`"))
        self.assertEqual("", self.event(agent_prompt="Write your full output to `docs/[placeholder].md`"))
        self.assertEqual("", self.event(agent_prompt="Write your full output to `docs/report with spaces.md`"))
        warning = self.event(agent_prompt="Write your full output to `<path>`; Write your full output to `docs/missing.md`")
        self.assertIn("qa-tester", warning)
        self.assertIn("not on disk: docs/missing.md", warning)

    def test_claude_transcript_fallback_preserves_the_first_user_prompt(self):
        messages = [
            {"type": "user", "message": "Write your full output to `<path>`; Write your full output to `docs/report with spaces.md`"},
            {"type": "user", "message": "Write your full output to `docs/no.md`"},
        ]
        transcript = self.root / "transcript.jsonl"
        payload = {"agent_type": "qa-tester", "agent_transcript_path": str(transcript)}
        transcript.write_text("\n".join(map(json.dumps, messages)), encoding="utf-8")
        self.assertEqual("", self.shell(payload=payload))
        messages[0]["message"] = "Write your full output to `docs\\report with spaces.md`"
        transcript.write_text("\n".join(map(json.dumps, messages)), encoding="utf-8")
        self.assertEqual("", self.shell(payload=payload))
        messages[0]["message"] = "Write your full output to `docs/missing.md`"
        transcript.write_text("\n".join(map(json.dumps, messages)), encoding="utf-8")
        self.assertIn("not on disk: docs/missing.md", json.loads(self.shell(payload=payload))["systemMessage"])

    def test_portable_skills_check_named_artifacts_after_completion(self):
        converter = load_module("skills")
        for name, expected in [("team-qa", True), ("settings", False)]:
            source = (SOURCE / ".claude/skills" / name / "SKILL.md").read_text(encoding="utf-8")
            _, body = converter.render_entry(name, source)
            self.assertEqual(expected, "bash .claude/hooks/validate-agent-artifact.sh --path" in body)


if __name__ == "__main__":
    unittest.main()
