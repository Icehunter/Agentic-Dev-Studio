import json
from pathlib import Path


def render_hooks(source: Path, emit):
    assets = Path(__file__).resolve().parent
    emit(".studio/hooks/runtime.py", (assets / "hook-runtime.py").read_bytes())
    emit(".opencode/plugins/studio-hooks.js", (assets / "hook-opencode.js").read_bytes())

    command = 'python3 "$(git rev-parse --show-toplevel)/.studio/hooks/runtime.py" codex'
    # Codex invokes project hooks under PowerShell on Windows. Keep stdout
    # reserved for runtime.py's JSON, and let the native process inherit stdin.
    windows_command = (
        "try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch {}; "
        "$studioRoot = git rev-parse --show-toplevel; "
        "if ($LASTEXITCODE -ne 0 -or -not $studioRoot) { exit 1 }; "
        "$studioRuntime = Join-Path $studioRoot '.studio/hooks/runtime.py'; "
        "if (Get-Command py.exe -CommandType Application -ErrorAction SilentlyContinue) "
        "{ & py.exe -3 -X utf8 $studioRuntime codex } "
        "elseif (Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue) "
        "{ & python.exe -X utf8 $studioRuntime codex } "
        "else { [Console]::Error.WriteLine('Studio hooks require Python 3 on PATH.'); exit 1 }; "
        "exit $LASTEXITCODE"
    )
    hooks = {}
    for event, matcher, timeout in (
        ("SessionStart", "", 30),
        ("PreToolUse", "^(Bash|apply_patch)$", 30),
        ("PermissionRequest", "", 15),
        ("PostToolUse", "^apply_patch$", 30),
        ("PreCompact", "", 15),
        ("Stop", "", 15),
        ("SubagentStart", "", 15),
        ("SubagentStop", "", 15),
    ):
        hooks[event] = [
            {
                "matcher": matcher,
                "hooks": [{
                    "type": "command",
                    "command": command,
                    "commandWindows": windows_command,
                    "timeout": timeout,
                }],
            }
        ]
    emit(".codex/hooks.json", json.dumps({"hooks": hooks}, indent=2) + "\n")
