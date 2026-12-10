import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "studio-init"))
from skills import render_skills


class PortableSkills(unittest.TestCase):
    def setUp(self):
        self.files = {}
        render_skills(ROOT, self.files.__setitem__)

    def test_every_skill_and_companion_is_emitted(self):
        source = ROOT / ".claude" / "skills"
        expected = set()
        for skill in sorted(source.glob("*/SKILL.md")):
            local = skill.relative_to(source)
            destination = ".agents/skills/" + local.as_posix()
            for companion in skill.parent.rglob("*"):
                if companion.is_file():
                    expected.add(".agents/skills/" + companion.relative_to(source).as_posix())
            with self.subTest(skill=local.parent.name):
                original = skill.read_text(encoding="utf-8")
                rendered = self.files[destination]
                self.assertIn(f"\nname: {local.parent.name}\n", rendered)
                self.assertNotIn("allowed-tools:", rendered.split("---", 2)[1])
                self.assertNotIn("${CLAUDE_SKILL_DIR}", rendered)
                self.assertNotIn("$ARGUMENTS", rendered)
                self.assertNotRegex(rendered, r"(?m)^!`")
                if "disable-model-invocation: true\n" in original:
                    self.assertIn("disable-model-invocation: true\n", rendered)
                    metadata = f".agents/skills/{local.parent.name}/agents/openai.yaml"
                    expected.add(metadata)
                    self.assertIn("allow_implicit_invocation: false", self.files[metadata])
                for command in re.findall(r"(?m)^!`([^`]+)`$", original):
                    command = command.replace("${CLAUDE_SKILL_DIR}/../../", ".claude/")
                    self.assertIn(f"```bash\n{command}\n```", rendered)
                    self.assertIn(f"bash -c @'\n{command}\n'@", rendered)
                    subprocess.run(["bash", "-n", "-c", command], check=True)
        self.assertEqual(set(self.files), expected)

    def test_role_dispatch_and_attachment_fallback(self):
        team = self.files[".agents/skills/team-qa/SKILL.md"]
        self.assertIn("`role: qa-lead`", team)
        self.assertIn("Spawn `qa-lead` via the subagent tool", team)
        self.assertNotIn("AskUserQuestion", team)
        for stem in ("one-shot-1-card", "one-shot-2-build", "one-shot-3-handover"):
            reference = self.files[f".agents/skills/prototype/references/{stem}.md"]
            self.assertNotIn("CLAUDE_CODE_EFFORT_LEVEL", reference)
            self.assertNotIn("references-save.sh", reference)
        card = self.files[".agents/skills/prototype/references/one-shot-1-card.md"]
        self.assertIn("use a local attachment path supplied by the client", card)
        self.assertIn("4. Go on to One-shot 2.", card)

    def test_windows_routes_posix_commands_via_the_project_bridge(self):
        status = self.files[".agents/skills/sprint-status/SKILL.md"]
        self.assertIn("native Windows PowerShell", status)
        self.assertIn("& ./.studio/powershell/studio.ps1 bash", status)
        self.assertIn("```powershell", status)
        self.assertIn("resolve_config --keys story_granularity,workflow", status)
        changelog = self.files[".agents/skills/write-changelog/SKILL.md"]
        powershell_blocks = re.findall(r"(?s)```powershell\n(.*?)\n```", changelog)
        self.assertTrue(any("bash -c" in block and "2>/dev/null | head -5" in block
                            for block in powershell_blocks))

    def test_extra_kind_skills_keep_companion_data(self):
        kind = ROOT / ".claude" / "kinds" / "_software" / "skills"
        render_skills(ROOT, self.files.__setitem__, extra_skills=kind.glob("*/SKILL.md"))
        self.assertIn(".agents/skills/premise-check/SKILL.md", self.files)
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary) / "sample"
            folder.mkdir()
            entry = folder / "SKILL.md"
            entry.write_text("---\nname: sample\ndescription: sample\n---\n", encoding="utf-8")
            data = b"\x00\xfe"
            (folder / "example.bin").write_bytes(data)
            render_skills(Path(temporary), self.files.__setitem__, extra_skills=[entry])
            self.assertEqual(self.files[".agents/skills/sample/example.bin"], data)


if __name__ == "__main__":
    unittest.main()
