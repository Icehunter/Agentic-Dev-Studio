import importlib.util
import re
import tomllib
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[2]


class AgentRenderingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location(
            "studio_agents", ROOT / "tools/studio-init/agents.py"
        )
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        cls.render = staticmethod(module.render_agents)
        cls.output = {}
        cls.render(ROOT, cls.output.__setitem__)

    def test_native_roles_cover_the_source_catalog(self):
        names = {path.stem for path in (ROOT / ".claude/agents").glob("*.md")}
        for prefix, extension in [(".codex/agents/", "toml"), (".opencode/agents/", "md")]:
            self.assertEqual(
                {Path(path).stem for path in self.output if path.startswith(prefix)}, names
            )
            for name in names:
                content = self.output[f"{prefix}{name}.{extension}"]
                if extension == "toml":
                    agent = tomllib.loads(content)
                    self.assertEqual(agent["name"], name)
                    self.assertTrue(agent["developer_instructions"])
                    self.assertNotIn("model", agent)
                else:
                    frontmatter = content.split("---", 2)[1]
                    self.assertIn("mode: subagent", frontmatter)
                    self.assertNotIn("\nmodel:", frontmatter)

    def test_permissions_and_delegation_match_the_role(self):
        writer = self.output[".opencode/agents/writer.md"]
        self.assertIn('action: shell\n    resource: "*"\n    effect: deny', writer)
        self.assertIn('action: subagent\n    resource: "*"\n    effect: deny', writer)
        self.assertFalse(tomllib.loads(self.output[".codex/agents/writer.toml"])["features"]["shell_tool"])
        for path in [".opencode/agents/godot-specialist.md", ".codex/agents/godot-specialist.toml"]:
            self.assertIn("godot-gdscript-specialist", self.output[path])
            self.assertNotIn("subagent_type:", self.output[path])
        self.assertIn("@", self.output[".opencode/agents/qa-lead.md"])
        self.assertIn("separate Git worktree", self.output[".opencode/agents/prototyper.md"])

    def test_claude_model_and_effort_are_not_applied_to_generated_roles(self):
        with TemporaryDirectory() as temp:
            role = Path(temp) / "review-fixture.md"
            role.write_text("""---
name: review-fixture
description: Reviews bounded sources.
tools: Read, Glob, Grep
model: opus
effort: high
---

Report findings with citations.
""", encoding="utf-8")
            output = {}
            self.render(ROOT, output.__setitem__, [role])
            native = tomllib.loads(output[".codex/agents/review-fixture.toml"])
            for key in ("model", "effort", "model_reasoning_effort"):
                self.assertNotIn(key, native)
            frontmatter = output[".opencode/agents/review-fixture.md"].split("---", 2)[1]
            for key in ("model:", "effort:", "reasoningEffort:"):
                self.assertNotIn(f"\n{key}", frontmatter)
            self.assertIn("Report findings with citations.", native["developer_instructions"])

    def test_project_instructions_discover_workflow_and_rules(self):
        self.assertEqual(
            {name for name in self.output if name.endswith("AGENTS.md")},
            {"AGENTS.md", "src/AGENTS.md", "docs/AGENTS.md", "design/AGENTS.md", "studio-tests/AGENTS.md"},
        )
        root = self.output["AGENTS.md"]
        self.assertIsNone(re.search(r"^@", root, re.MULTILINE))
        for reference in [
            ".agents/skills/", ".claude/docs/directory-structure.md",
            ".claude/rules/ui-code.md", "Source/**", "write-guard.sh",
            "Technology Stack", "Engine Version Reference", "CLAUDE.md",
            ".studio/powershell/studio.ps1 status", ".studio/powershell/studio.ps1 bash",
        ]:
            self.assertIn(reference, root)
        for name in ["src", "docs", "design"]:
            self.assertIn(f"# {name.title() if name != 'src' else 'Source'} Directory", self.output[f"{name}/AGENTS.md"])

    def test_software_role_keeps_declared_write_scope(self):
        with TemporaryDirectory() as temp:
            role = Path(temp) / "architect.md"
            role.write_text('''---
name: architect
description: Owns the design record.
tools: Read, Glob, Grep, Write, Edit, Bash
studio-write-paths: ["docs/design/adr/*", "docs/design/design-record.md"]
---

Work on the design record.
''', encoding="utf-8")
            output = {}
            self.render(ROOT, output.__setitem__, [role])
            for path in [".opencode/agents/architect.md", ".codex/agents/architect.toml"]:
                self.assertIn("Write only to these project paths", output[path])
                self.assertIn("`docs/design/adr/*`", output[path])
                self.assertIn("`docs/design/design-record.md`", output[path])


if __name__ == "__main__":
    unittest.main()
