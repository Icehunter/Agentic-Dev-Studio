from contextlib import redirect_stderr, redirect_stdout
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / ".claude/scripts/board-sync.py"
SPEC = importlib.util.spec_from_file_location("studio_board_sync", SCRIPT)
board = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(board)


class BoardSyncTest(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.story = self.root / "production/epics/core/story-001.md"
        self.story.parent.mkdir(parents=True)
        self.story.write_text(
            "# Story 001: Save game\n\n"
            "> **Status**: Blocked — BLOCKED: private reason\n"
            "> **Type**: Visual/Feel\n> **Estimate**: M\n\n"
            "## Notes\n**Status**: Done\n"
        )
        options = {"Stage": ["Blocked", "Done"], "Type": ["Visual"], "Size": ["M"], "Epic": ["core"]}
        self.fields = [
            {"id": name, "name": name, "options": [
                {"id": f"{name}-{value}", "name": value} for value in values
            ]}
            for name, values in options.items()
        ]
        self.unmanaged = {"id": "other", "content": {"id": "manual", "title": "Story 001: Save game",
                                                    "body": "Unrelated"}, "isArchived": False}
        self.items = [self.unmanaged]
        self.mutations = []

    def run_cli(self, *flags):
        output, errors = io.StringIO(), io.StringIO()
        with patch.object(board.sys, "argv", [str(SCRIPT), "--root", str(self.root), *flags]), \
                patch.object(board.subprocess, "run", side_effect=self.github), \
                redirect_stdout(output), redirect_stderr(errors):
            code = board.main()
        return code, json.loads(output.getvalue()) if output.getvalue() else None, errors.getvalue()

    def github(self, args, **kwargs):
        if args[1:3] == ["project", "view"]:
            self.assertEqual(args[3:], ["3", "--owner", "org", "--format", "json"])
            data = {"id": "P", "url": "https://github.com/orgs/org/projects/3"}
        else:
            self.assertEqual(args, ["gh", "api", "graphql", "--input", "-"])
            payload = json.loads(kwargs["input"])
            query, variables = payload["query"], payload["variables"]
            data = self.mutate(query, variables["input"]) if query.startswith("mutation") else {
                "node": self.fetch(query, variables)
            }
            data = {"data": data}
        return subprocess.CompletedProcess(args, 0, json.dumps(data), "")

    def fetch(self, query, variables):
        self.assertEqual(variables["id"], "P")
        fields = "fields(first:" in query
        name = "fields" if fields else "items"
        values = self.fields if fields else self.items
        if variables["after"] is None and len(values) > 1:
            page = {"nodes": values[:1], "pageInfo": {"hasNextPage": True, "endCursor": "next"}}
        else:
            start = 1 if variables["after"] == "next" else 0
            page = {"nodes": values[start:], "pageInfo": {"hasNextPage": False, "endCursor": None}}
        return {name: page}

    def mutate(self, query, value):
        self.mutations.append((query, value))
        if "addProjectV2DraftIssue" in query:
            self.assertNotIn("private reason", value["body"])
            self.items.append({
                "id": "new", "content": {"id": "D", "title": value["title"], "body": value["body"]},
                "isArchived": False,
            })
            return {"addProjectV2DraftIssue": {"projectItem": {"id": "new"}}}
        if "updateProjectV2DraftIssue" in query:
            self.items[1]["content"]["title"] = value["title"]
            return {"updateProjectV2DraftIssue": {"draftIssue": {"id": "D"}}}
        self.assertIn("updateProjectV2ItemFieldValue", query)
        self.assertEqual(value["itemId"], "new")
        field = value["fieldId"]
        option = value["value"]["singleSelectOptionId"]
        self.items[1][field.lower()] = {"name": option.split("-", 1)[1]}
        return {"updateProjectV2ItemFieldValue": {"projectV2Item": {"id": "new"}}}

    def test_local_preview_uses_only_header_and_never_invokes_gh(self):
        with patch.object(self, "github", side_effect=AssertionError("unexpected GitHub access")):
            code, preview, _ = self.run_cli("--epic", "core")
        self.assertEqual(code, 0)
        self.assertEqual(preview["stories"][0]["fields"], {
            "Stage": "Blocked", "Type": "Visual", "Size": "M", "Epic": "core",
        })

    def test_preview_then_apply_reconciles_and_is_idempotent(self):
        args = ("--owner", "org", "--project", "3", "--source", "org/repo")
        original = self.story.read_bytes()
        code, preview, _ = self.run_cli(*args)
        self.assertEqual((code, len(preview["changes"]), self.mutations), (0, 1, []))
        self.assertIsNone(preview["changes"][0]["item_id"])
        code, _, _ = self.run_cli(*args, "--apply", "--expect", preview["fingerprint"])
        self.assertEqual(code, 0)
        self.assertEqual(len(self.mutations), 5)
        self.assertEqual(self.story.read_bytes(), original)
        self.assertEqual(self.items[0], self.unmanaged)
        self.items[1]["content"]["body"] = "Manual note\n\n" + self.items[1]["content"]["body"]
        _, preview, _ = self.run_cli(*args)
        code, preview, _ = self.run_cli(*args, "--apply", "--expect", preview["fingerprint"])
        self.assertEqual((code, preview["changes"], len(self.mutations)), (0, [], 5))
        self.story.write_text(self.story.read_text().replace("Save game", "Save slot").replace(
            "Blocked — BLOCKED: private reason", "Complete"
        ))
        _, preview, _ = self.run_cli(*args)
        code, preview, _ = self.run_cli(*args, "--apply", "--expect", preview["fingerprint"])
        self.assertEqual(code, 0)
        self.assertEqual(len(self.mutations), 7)
        self.assertEqual(preview["changes"][0]["fields"]["Stage"]["before"], "Blocked")
        self.assertEqual(self.items[1]["content"]["title"], "Story 001: Save slot")
        self.assertTrue(self.items[1]["content"]["body"].startswith("Manual note\n"))

    def test_rerun_after_failed_field_update_keeps_the_created_item(self):
        args = ("--owner", "org", "--project", "3", "--source", "org/repo")
        _, preview, _ = self.run_cli(*args)
        mutate = self.mutate

        def fail_field(query, value):
            if "updateProjectV2ItemFieldValue" in query:
                raise ValueError("fixture: field update failed")
            return mutate(query, value)

        with patch.object(self, "mutate", side_effect=fail_field):
            code, _, errors = self.run_cli(*args, "--apply", "--expect", preview["fingerprint"])
        self.assertEqual(code, 1)
        self.assertIn("field update failed", errors)
        self.assertEqual(len(self.items), 2)
        code, preview, _ = self.run_cli(*args)
        self.assertEqual(code, 0)
        self.assertEqual(preview["changes"][0]["item_id"], "new")
        self.assertEqual(len(self.items), 2)

    def test_apply_rejects_a_stale_preview_fingerprint(self):
        args = ("--owner", "org", "--project", "3", "--source", "org/repo")
        _, preview, _ = self.run_cli(*args)
        self.story.write_text(self.story.read_text().replace("Save game", "Load game"))
        code, _, errors = self.run_cli(*args, "--apply", "--expect", preview["fingerprint"])
        self.assertEqual((code, self.mutations), (1, []))
        self.assertIn("preview changed", errors)

    def test_missing_option_prevents_all_writes(self):
        self.fields[0]["options"] = [{"id": "stage-done", "name": "Done"}]
        args = ("--owner", "org", "--project", "3", "--source", "org/repo")
        _, preview, _ = self.run_cli(*args)
        code, preview, _ = self.run_cli(*args, "--apply", "--expect", preview["fingerprint"])
        self.assertEqual(code, 1)
        self.assertIn("Stage needs exactly one option named 'Blocked'", preview["errors"])
        self.assertEqual(self.mutations, [])
