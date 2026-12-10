import base64
import json
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch


SOURCE = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SOURCE / "tools/studio-init"))
from hooks import render_hooks


class StudioHooks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.cli("git", "init", "-q")
        for folder in ("hooks", "scripts"):
            shutil.copytree(SOURCE / ".claude" / folder, self.root / ".claude" / folder)
        for path in ("design/game.md", "assets/data/data.json"):
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
        (self.root / "design/game.md").write_text("# Design\n" + "x\n" * 22000)
        (self.root / "assets/data/data.json").write_text("broken json\n")
        self.cli("git", "add", "assets/data/data.json")
        render_hooks(SOURCE, self.install)
        self.runtime = self.root / ".studio/hooks/runtime.py"

    def cli(self, *command, **kwargs):
        return subprocess.run(command, cwd=self.root, check=True, text=True, capture_output=True, **kwargs)

    def install(self, relative, contents):
        destination = self.root / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(contents, str):
            contents = contents.encode()
        destination.write_bytes(contents)

    def event(self, client, event, tool="", **arguments):
        payload = json.dumps({
            "hook_event_name": event, "session_id": "studio-test", "cwd": str(self.root),
            "tool_name": tool, "tool_input": arguments,
        })
        return json.loads(self.cli(sys.executable, self.runtime, client, input=payload).stdout)

    def notification_fixture(self):
        self.install("bin/powershell.exe", '''#!/bin/bash
printf 'title=%s\nmessage=%s\n' "$STUDIO_NOTIFICATION_TITLE" "$STUDIO_NOTIFICATION_MESSAGE" >> "$STUDIO_TEST_TOAST"
''')
        (self.root / "bin/powershell.exe").chmod(0o755)
        toast = self.root / "toasts"
        env = {
            **os.environ,
            "PATH": str(self.root / "bin") + os.pathsep + os.environ["PATH"],
            "STUDIO_TEST_TOAST": str(toast),
            "STUDIO_DESKTOP_NOTIFICATIONS": "0",
        }
        return env, toast

    def toast_text(self, path, expected):
        for _ in range(30):
            if path.exists():
                text = path.read_text()
                if expected in text:
                    return text
            time.sleep(0.02)
        self.fail(f"notification sink did not receive {expected!r}")

    def test_notification_preserves_windows_default_and_portable_opt_in(self):
        env, toast = self.notification_fixture()
        args = ("bash", ".claude/hooks/notify.sh")
        payload = json.dumps({"message": "Studio owner’s 'turn'"}, ensure_ascii=False)
        self.cli(*args, "--portable", input=payload, env=env)
        self.assertFalse(toast.exists())
        self.cli(*args, input=payload, env=env)
        self.assertIn("title=Claude Code", self.toast_text(toast, "message=Studio owner’s 'turn'"))

        env["STUDIO_DESKTOP_NOTIFICATIONS"] = "1"
        self.cli(*args, "--portable", input='{"message":"Provider completed"}', env=env)
        self.assertIn("title=Studio", self.toast_text(toast, "message=Provider completed"))

    def test_codex_notification_does_not_decide_permissions(self):
        env, toast = self.notification_fixture()
        env["STUDIO_DESKTOP_NOTIFICATIONS"] = "1"
        for event, expected in (("PermissionRequest", "Codex needs approval"), ("Stop", "Codex turn complete")):
            payload = json.dumps({"hook_event_name": event, "session_id": "studio-test"})
            result = self.cli(sys.executable, self.runtime, "codex", input=payload, env=env)
            self.assertEqual({}, json.loads(result.stdout))
            self.toast_text(toast, expected)
        repeated = json.dumps({"hook_event_name": "Stop", "stop_hook_active": True})
        self.cli(sys.executable, self.runtime, "codex", input=repeated, env=env)
        self.assertEqual(1, toast.read_text().count("Codex turn complete"))

    def test_codex_registers_permission_notifications_without_changing_trust(self):
        settings = json.loads((self.root / ".codex/hooks.json").read_text())
        self.assertEqual(set(settings), {"hooks"})
        hooks = settings["hooks"]
        notification = hooks["PermissionRequest"]
        self.assertEqual(len(notification), 1)
        self.assertEqual(notification[0]["matcher"], "")
        self.assertIn(".studio/hooks/runtime.py", notification[0]["hooks"][0]["command"])
        self.assertFalse((self.root / ".codex/config.toml").exists())

    def test_codex_windows_hook_uses_the_native_python_launcher(self):
        settings = json.loads((self.root / ".codex/hooks.json").read_text())
        for groups in settings["hooks"].values():
            handler = groups[0]["hooks"][0]
            self.assertIn("commandWindows", handler)
            self.assertIn("git rev-parse --show-toplevel", handler["commandWindows"])
            self.assertIn("python.exe", handler["commandWindows"])
            self.assertIn("py.exe -3", handler["commandWindows"])
            self.assertIn('exit $LASTEXITCODE', handler["commandWindows"])

    def test_powershell_literal_read_keeps_backslashes_and_bounded_reads(self):
        literal = self.event("codex", "PreToolUse", "PowerShell",
                             command="Get-Content -LiteralPath '.\\design\\game.md' -Raw")
        self.assertIn("Read refused", literal["hookSpecificOutput"]["permissionDecisionReason"])
        self.assertEqual(self.event("codex", "PreToolUse", "PowerShell",
                                    command="Get-Content '.\\design\\game.md' -TotalCount 12"), {})

    def test_explicit_bash_entry_forwards_arguments(self):
        result = self.cli(sys.executable, self.runtime, "bash", "-c", 'printf "%s" "$1"', "_",
                          "file with spaces")
        self.assertEqual(result.stdout, "file with spaces")

    def test_base64_bash_entry_preserves_quotes_and_unicode(self):
        args = ["bash", "-c", 'printf "%s|%s" "$1" "$2"', "_", "file ’ with spaces", ""]
        payload = base64.b64encode(json.dumps(args, ensure_ascii=False).encode("utf-8")).decode("ascii")
        result = self.cli(sys.executable, "-X", "utf8", self.runtime, "--encoded-argv", payload)
        self.assertEqual(result.stdout, "file ’ with spaces|")

    def test_windows_bash_resolution_uses_git_installation(self):
        find_git_bash = runpy.run_path(str(self.runtime))["find_git_bash"]
        distribution = self.root / "Git for Windows"
        bash = distribution / "bin/bash.exe"
        bash.parent.mkdir(parents=True)
        bash.touch()
        git = distribution / "cmd/git.exe"
        with patch("shutil.which", return_value=str(git)) as which:
            self.assertEqual(find_git_bash(), bash)
        which.assert_called_once_with("git.exe")

    @unittest.skipUnless(os.name == "nt", "requires the native Windows PowerShell runner")
    def test_native_windows_hook_stdout_and_stdin_from_a_subdirectory(self):
        settings = json.loads((self.root / ".codex/hooks.json").read_text())
        command = settings["hooks"]["PreToolUse"][0]["hooks"][0]["commandWindows"]
        payload = json.dumps({
            "hook_event_name": "PreToolUse", "tool_name": "Bash",
            "cwd": str(self.root / "design"),
            "tool_input": {"command": r"Get-Content -Raw '.\game.md'"},
        })
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", command],
            cwd=self.root / "design", input=payload, capture_output=True, text=True, timeout=30,
            check=True,
        )
        decoded = json.loads(result.stdout)
        self.assertEqual(decoded["hookSpecificOutput"]["permissionDecision"], "deny")

    def test_codex_blocks_invalid_staged_json_and_direct_unbounded_reads(self):
        commit = self.event("codex", "PreToolUse", "Bash", command="git commit -m test")
        self.assertEqual(commit["hookSpecificOutput"]["permissionDecision"], "deny")
        self.assertIn("assets/data/data.json", commit["hookSpecificOutput"]["permissionDecisionReason"])
        large_read = self.event("codex", "PreToolUse", "Bash", command="cat design/game.md")
        self.assertIn("Read refused", large_read["hookSpecificOutput"]["permissionDecisionReason"])
        self.assertEqual(self.event("codex", "PreToolUse", "Bash", command="sed -n '1,10p' design/game.md"), {})

    def test_codex_patch_checks_incoming_content_and_reports_broken_asset(self):
        patch = "*** Begin Patch\n*** Add File: project.yaml\n+modes:\n+  rigor: wrong\n*** End Patch"
        pre = self.event("codex", "PreToolUse", "apply_patch", command=patch)
        self.assertIn("rigor", pre["hookSpecificOutput"]["additionalContext"])
        self.assertNotIn("permissionDecision", pre["hookSpecificOutput"])
        post = self.event("codex", "PostToolUse", "apply_patch", command=(
            "*** Begin Patch\n*** Add File: assets/data/data.json\n+broken json\n*** End Patch"
        ))
        self.assertEqual(post["decision"], "block")
        self.assertIn("not valid JSON", post["reason"])

    def test_windows_crlf_file_can_be_validated_as_a_patch(self):
        (self.root / "project.yaml").write_bytes(b"modes:\r\n  rigor: lean\r\n")
        patch = "*** Begin Patch\n*** Update File: project.yaml\n@@\n modes:\n-  rigor: lean\n+  rigor: wrong\n*** End Patch"
        result = self.event("codex", "PreToolUse", "apply_patch", command=patch)
        self.assertIn("wrong", result["hookSpecificOutput"]["additionalContext"])

    def test_opencode_v2_file_and_shell_shapes(self):
        large_read = self.event("opencode", "PreToolUse", "read", path="design/game.md")
        self.assertIn("Read refused", large_read["blocked"])
        bounded = self.event("opencode", "PreToolUse", "read", path="design/game.md", limit=20)
        self.assertEqual(bounded["blocked"], "")
        push = self.event("opencode", "PreToolUse", "shell", command="git push origin main")
        self.assertIn("push", push["warnings"].lower())
        self.assertEqual(push["blocked"], "")

    @unittest.skipUnless(shutil.which("node"), "Node is needed to validate the OpenCode plugin entrypoint")
    def test_opencode_v2_plugin_calls_runtime_and_stops_a_native_tool(self):
        driver = self.root / "driver.mjs"
        driver.write_text(r'''
import assert from "node:assert/strict";
import plugin from "./.opencode/plugins/studio-hooks.js";
const tool = {};
const session = {};
const cleanup = await plugin.setup({
  location: { directory: process.cwd() },
  tool: { hook: async (name, handler) => { tool[name] = handler; } },
  session: { hook: async (name, handler) => { session[name] = handler; } },
  event: { async *subscribe() {} },
});
const call = { tool: "read", sessionID: "test", input: { path: "design/game.md" } };
await assert.rejects(tool["execute.before"](call), /Read refused/);
await tool["execute.before"]({ ...call, input: { ...call.input, limit: 10 } });
const post = {
  tool: "write", status: "completed", sessionID: "test",
  input: { path: "assets/data/data.json" }, result: { output: "Saved" },
};
await tool["execute.after"](post);
assert.match(post.result.content, /not valid JSON/);
const model = { sessionID: "test", system: [] };
await session.context(model);
assert.match(model.system[0].text, /Session Context/);
const subagent = {
  tool: "subagent", status: "completed", sessionID: "test",
  input: { agent: "qa-tester", prompt: "Write your full output to `design/report.md`" },
  result: { output: "Queued", metadata: { sessionID: "child" } },
};
await tool["execute.after"](subagent);
assert.equal(subagent.result.content, undefined);
const v1 = await plugin.server({ directory: process.cwd() });
const task = { tool: "task", sessionID: "test", args: {
  subagent_type: "qa-tester", prompt: "Write your full output to `design/report.md`",
} };
const foregroundOutput = { output: "Done" };
await v1["tool.execute.after"](task, foregroundOutput);
assert.match(foregroundOutput.output, /not on disk: design\/report\.md/);
const backgroundOutput = { output: "Queued" };
await v1["tool.execute.after"]({ ...task, args: { ...task.args, background: true } }, backgroundOutput);
assert.equal(backgroundOutput.output, "Queued");
cleanup();
''')
        self.cli("node", str(driver))

    @unittest.skipUnless(shutil.which("node"), "Node is needed to validate the OpenCode plugin entrypoint")
    def test_opencode_v2_notification_subscription_filters_child_and_other_projects(self):
        env, toast = self.notification_fixture()
        env["STUDIO_DESKTOP_NOTIFICATIONS"] = "1"
        driver = self.root / "notifications.mjs"
        driver.write_text('''
import assert from "node:assert/strict";
import plugin from "./.opencode/plugins/studio-hooks.js";
const directory = process.cwd();
let finish;
const complete = new Promise((resolve) => { finish = resolve; });
const cleanup = await plugin.setup({
  location: { directory },
  tool: { hook: async () => {} },
  session: {
    hook: async () => {},
    get: async ({ sessionID }) => ({ location: { directory }, parentID: sessionID === "child" ? "root" : undefined }),
  },
  event: { async *subscribe({ types }) {
    assert.deepEqual(types, ["session.execution.succeeded", "permission.asked"]);
    const asked = { type: "permission.asked", location: { directory } };
    yield { ...asked, data: { sessionID: "child" } };
    yield { ...asked, location: { directory: "/unrelated" }, data: { sessionID: "foreign" } };
    yield { ...asked, data: { sessionID: "root" } };
    yield { ...asked, type: "session.execution.succeeded", data: { sessionID: "root" } };
    finish();
  } },
});
await complete;
cleanup();
''')
        self.cli("node", str(driver), env=env)
        toast_output = self.toast_text(toast, "OpenCode turn complete")
        self.assertEqual(1, toast_output.count("OpenCode needs approval"))
        self.assertEqual(1, toast_output.count("OpenCode turn complete"))


if __name__ == "__main__":
    unittest.main()
