import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[2]
TOOLS = SOURCE / "tools" / "studio-init"
POWERSHELL = os.environ.get("STUDIO_TEST_POWERSHELL") or shutil.which("pwsh") or shutil.which("powershell.exe")


class WindowsInstall(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.target = Path(scratch.name).resolve() / "Studio project"
        self.target.mkdir()
        self.run_cli("git", "init", "-q", cwd=self.target)

    def run_cli(self, *args, cwd=SOURCE):
        result = subprocess.run(args, cwd=cwd, capture_output=True, text=True, encoding="utf-8")
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def install(self):
        return self.run_cli(sys.executable, TOOLS / "install.py", self.target)

    def test_install_keeps_shared_shell_files_lf_on_windows_checkouts(self):
        self.run_cli("git", "config", "core.autocrlf", "true", cwd=self.target)
        self.install()
        files = [
            ".claude/statusline.sh",
            ".claude/scripts/yaml-get.awk",
            ".studio/kind/gate.sh",
        ]
        self.assertEqual(
            self.run_cli("git", "check-attr", "eol", "--", *files, cwd=self.target).splitlines(),
            [f"{file}: eol: lf" for file in files],
        )
        self.run_cli("git", "add", ".gitattributes", *files, cwd=self.target)
        for relative in files:
            (self.target / relative).unlink()
        self.run_cli("git", "checkout-index", "--", *files, cwd=self.target)
        for relative in files:
            self.assertNotIn(b"\r\n", (self.target / relative).read_bytes(), relative)
        self.assertTrue((self.target / ".studio/powershell/studio.ps1").is_file())

    def test_adds_windows_command_without_duplicating_existing_codex_hook(self):
        self.install()
        path = self.target / ".codex/hooks.json"
        existing = json.loads(path.read_text(encoding="utf-8"))
        studio = existing["hooks"]["SessionStart"][0]
        self.assertTrue(studio["hooks"][0].pop("commandWindows"))
        local_hook = {"hooks": [{"type": "command", "command": "my-local-check"}]}
        existing["hooks"]["SessionStart"].insert(0, local_hook)
        path.write_text(json.dumps(existing), encoding="utf-8")

        self.install()
        lines = json.loads(path.read_text(encoding="utf-8"))["hooks"]["SessionStart"]
        self.assertEqual(len(lines), 2)
        self.assertEqual(lines[0], local_hook)
        self.assertIn("commandWindows", lines[1]["hooks"][0])
        self.assertIn("done: 0 added, 0 replaced", self.install())

    @unittest.skipUnless(POWERSHELL, "PowerShell is not available")
    def test_powershell_installer_and_project_bridge(self):
        self.run_cli(POWERSHELL, "-NoProfile", "-NonInteractive", "-File", TOOLS / "studio-init.ps1",
                     "-DryRun", self.target)
        self.assertFalse((self.target / ".studio").exists())
        self.run_cli(POWERSHELL, "-NoProfile", "-NonInteractive", "-File", TOOLS / "studio-init.ps1", self.target)

        script = self.target / "check.ps1"
        script.write_text('''$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$studio = "./.studio/powershell/studio.ps1"
& $studio status
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $studio artifact "production/qa/missing file.md" qa-lead
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $studio bash -c @'
printf '<%s>\n' "$1" "$2" "$3"
'@ _ 'two words' 'a"b é' ''
exit $LASTEXITCODE
''', encoding="utf-8-sig")
        output = self.run_cli(POWERSHELL, "-NoProfile", "-NonInteractive", "-File", script, cwd=self.target)
        self.assertIn("Minimal", output)
        self.assertIn("not on disk: production/qa/missing file.md", output)
        self.assertIn('<two words>\n<a"b é>\n<>', output)


if __name__ == "__main__":
    unittest.main()
