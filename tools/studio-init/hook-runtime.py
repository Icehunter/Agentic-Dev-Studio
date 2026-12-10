"""Translate Codex and OpenCode hooks into the Studio's existing shell checks."""

import base64
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path


LIFECYCLE = {
    "SessionStart": ("session-start", "detect-gaps"),
    "PreCompact": ("pre-compact",),
    "Stop": ("session-stop",),
    "SubagentStart": ("log-agent",),
    "SubagentStop": ("log-agent-stop",),
}
PATCH_HEADER = re.compile(r"^\*\*\* (Add|Update|Delete) File: (.+)$")
ARTIFACT_CONTRACT = re.compile(r"Write your full output to `([^`\x00\r\n]+)`")
ARTIFACT_PLACEHOLDER = re.compile(r"\[[^\]]*\]|<[^>]*>|\{[^}]*\}")


def find_git_bash():
    """Locate Git for Windows' Bash without selecting Windows' WSL launcher."""
    git = shutil.which("git.exe")
    candidates = []
    if git:
        git_path = Path(git).resolve()
        candidates.append(git_path.parent.parent)
        if git_path.parent.parent.name.lower().startswith("mingw"):
            candidates.append(git_path.parent.parent.parent)
    for name in ("ProgramW6432", "ProgramFiles", "ProgramFiles(x86)"):
        if directory := os.environ.get(name):
            candidates.append(Path(directory) / "Git")
    if directory := os.environ.get("LOCALAPPDATA"):
        candidates.append(Path(directory) / "Programs" / "Git")
    for candidate in candidates:
        bash = candidate / "bin" / "bash.exe"
        if bash.is_file():
            return bash

    # Package-manager shims may resolve to directories outside Git itself.
    if git:
        result = subprocess.run(
            [git, "--exec-path"], capture_output=True, encoding="utf-8", timeout=5,
        )
        if result.returncode == 0:
            exec_path = Path(result.stdout.strip())
            if len(exec_path.parents) >= 3:
                bash = exec_path.parents[2] / "bin" / "bash.exe"
                if bash.is_file():
                    return bash
    raise FileNotFoundError("Git for Windows Bash was not found. Install Git for Windows or set STUDIO_BASH to its bash.exe.")


def find_bash():
    if override := os.environ.get("STUDIO_BASH"):
        bash = Path(override)
        if bash.is_absolute() and bash.is_file():
            return bash
        raise FileNotFoundError("STUDIO_BASH must name an existing absolute Bash executable.")
    return find_git_bash() if sys.platform == "win32" else "bash"


def bash_environment(bash):
    environment = os.environ.copy()
    if sys.platform == "win32":
        # Starting Bash without a login profile must still expose awk, sed
        # and the other Git for Windows POSIX utilities to existing checks.
        utilities = Path(bash).parent.parent / "usr" / "bin"
        if utilities.is_dir():
            environment["PATH"] = os.pathsep.join([str(utilities), environment.get("PATH", "")])
    return environment


def path_from(directory, path):
    return str((Path(directory) / path).resolve())


def apply_hunks(text, lines):
    """Reconstruct ordinary exact-match patch hunks. Return None on ambiguity."""
    original = text.replace("\r\n", "\n").split("\n")
    if original[-1] == "":
        original.pop()
    output, cursor = [], 0
    hunks = [[]]
    for line in lines:
        if line.startswith("@@"):
            if hunks[-1]:
                hunks.append([])
        else:
            hunks[-1].append(line)
    for hunk in hunks:
        if not hunk:
            continue
        at_end = hunk[-1] == "*** End of File"
        if at_end:
            hunk = hunk[:-1]
        if any(not line or line[0] not in " +-" for line in hunk):
            return None
        old = [line[1:] for line in hunk if line[0] in " -"]
        new = [line[1:] for line in hunk if line[0] in " +"]
        last = len(original) - len(old)
        candidates = range(last, last + 1) if at_end else range(cursor, last + 1)
        matches = [i for i in candidates if i >= cursor and original[i : i + len(old)] == old]
        if len(matches) != 1:
            return None
        start = matches[0]
        output.extend(original[cursor:start])
        output.extend(new)
        cursor = start + len(old)
    output.extend(original[cursor:])
    return "\n".join(output) + "\n" if output else ""


def patch_files(patch, directory, event):
    lines = patch.split("\n")
    sections = [i for i, line in enumerate(lines) if PATCH_HEADER.fullmatch(line)]
    for start, end in zip(sections, sections[1:] + [len(lines)]):
        kind, path = PATCH_HEADER.fullmatch(lines[start]).groups()
        path = path_from(directory, path)
        body = lines[start + 1 : end]
        if "*** End Patch" in body:
            body = body[: body.index("*** End Patch")]
        moved_to = None
        if body and body[0].startswith("*** Move to: "):
            moved_to = path_from(directory, body.pop(0).removeprefix("*** Move to: "))
        if event == "PostToolUse":
            if kind != "Delete":
                yield "Edit", {"file_path": moved_to or path}
            continue
        if kind == "Add":
            content = "\n".join(line[1:] for line in body if line.startswith("+")) + "\n"
            yield "Write", {"file_path": path, "content": content}
            continue
        args = {"file_path": path}
        new = None
        if kind == "Update":
            try:
                old = Path(path).read_bytes().decode("utf-8")
                new = apply_hunks(old, body)
                if old and new is not None:
                    args.update(old_string=old, new_string=new)
            except (OSError, UnicodeError):
                pass
        yield "Edit", args
        if moved_to:
            args = {"file_path": moved_to}
            if new is not None:
                args["content"] = new
            yield "Write", args


def shell_reads(command, directory, powershell=False):
    """Recognize direct literal reads; arbitrary shell I/O is opaque."""
    if re.search(r"[\n\r$`*?\[~;|&()<>]", command):
        return
    try:
        lexer = shlex.shlex(command, posix=True)
        lexer.whitespace_split = True
        lexer.commenters = ""
        if powershell:
            # PowerShell treats backslashes in file names as literal.
            lexer.escape = ""
        words = list(lexer)
    except ValueError:
        return
    if not words:
        return
    executable = Path(words[0]).name
    if executable.lower() not in ({"cat", "get-content", "gc", "type"} if powershell else {"cat"}):
        return
    paths = words[1:]
    if powershell:
        paths = [word for word in paths if word.lower() not in {"-literalpath", "-path", "-raw"}]
        if len(paths) != 1 or "," in paths[0] or "''" in command or '""' in command:
            return
        paths = [paths[0].replace("\\", "/")]
    elif paths[:1] == ["--"]:
        paths = paths[1:]
    if any(path.startswith("-") for path in paths):
        return
    for path in paths:
        yield "Read", {"file_path": path_from(directory, path)}


def translate(payload, directory):
    tool = payload.get("tool_name", "").lower()
    args = payload.get("tool_input")
    if not isinstance(args, dict):
        return
    if tool in ("apply_patch", "patch"):
        patch = args.get("command") or args.get("patchText") or args.get("patch") or ""
        if isinstance(patch, str):
            yield from patch_files(patch, directory, payload["hook_event_name"])
    elif tool in ("bash", "shell", "powershell") and isinstance(args.get("command"), str):
        powershell = tool == "powershell" or sys.platform == "win32"
        yield "PowerShell" if powershell else "Bash", {"command": args["command"]}
        yield from shell_reads(args["command"], directory, powershell)
    elif tool in ("read", "write", "edit"):
        path = args.get("path", args.get("filePath", args.get("file_path")))
        if isinstance(path, str) and path:
            mapped = {"file_path": path_from(directory, path)}
            for source, target in (
                ("oldString", "old_string"), ("newString", "new_string"),
                ("replaceAll", "replace_all"), ("content", "content"),
                ("offset", "offset"), ("limit", "limit"),
            ):
                if source in args:
                    mapped[target] = args[source]
            yield tool.capitalize(), mapped


def run_hook(root, name, payload, *args):
    try:
        bash = find_bash()
        environment = bash_environment(bash)
        environment["CLAUDE_PROJECT_DIR"] = root.as_posix()
        result = subprocess.run(
            [bash, (root / ".claude/hooks" / f"{name}.sh").as_posix(), *args],
            cwd=root, env=environment, input=(json.dumps(payload) + "\n").encode("utf-8"),
            capture_output=True, timeout=20,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return False, f"Studio hook {name} failed: {error}"
    stdout = result.stdout.decode("utf-8", errors="replace").strip()
    stderr = result.stderr.decode("utf-8", errors="replace").strip()
    if result.returncode == 2:
        return True, stderr or stdout or f"Studio hook {name} refused this operation."
    if result.returncode:
        return False, f"Studio hook {name} failed (exit {result.returncode}): {stderr or stdout}"
    if stdout.startswith("{"):
        try:
            output = json.loads(stdout)
            detail = output.get("hookSpecificOutput", {})
            denied = detail.get("permissionDecision") == "deny"
            message = detail.get("permissionDecisionReason") or detail.get("additionalContext")
            return denied, message or output.get("systemMessage") or stderr
        except (ValueError, AttributeError):
            pass
    return False, stdout or stderr


def artifact_contract(payload):
    prompt = payload.get("agent_prompt")
    if isinstance(prompt, str):
        return next((path for path in ARTIFACT_CONTRACT.findall(prompt)
                     if not ARTIFACT_PLACEHOLDER.search(path)), None)
    return None


def notify_user(root, client, payload):
    if os.environ.get("STUDIO_DESKTOP_NOTIFICATIONS") != "1":
        return
    event = payload["hook_event_name"]
    if client == "codex" and event == "PermissionRequest":
        message = "Codex needs approval"
    elif client == "codex" and event == "Stop" and not payload.get("stop_hook_active"):
        message = "Codex turn complete"
    elif client == "opencode" and event == "Notification":
        message = {
            "permission_prompt": "OpenCode needs approval",
            "idle_prompt": "OpenCode turn complete",
        }.get(payload.get("notification_type"))
    else:
        return
    if message:
        run_hook(root, "notify", {"message": message}, "--portable")


def evaluate(root, payload, client=None):
    event = payload["hook_event_name"]
    calls = []
    if event in ("PreToolUse", "PostToolUse"):
        directory = payload.get("cwd") or root
        native_args = payload.get("tool_input")
        if isinstance(native_args, dict) and isinstance(native_args.get("workdir"), str):
            directory = path_from(directory, native_args["workdir"])
        for tool, args in translate(payload, directory):
            if event == "PostToolUse":
                hooks = ("validate-assets", "validate-skill-change") if tool in ("Write", "Edit") else ()
            else:
                hooks = {
                    "Bash": ("validate-commit", "validate-push"),
                    "PowerShell": ("validate-commit", "validate-push"),
                    "Read": ("validate-read",),
                    "Write": ("validate-registry", "validate-write"),
                    "Edit": ("validate-registry", "validate-write"),
                }[tool]
            calls.extend(
                (hook, {**payload, "cwd": str(directory), "tool_name": tool, "tool_input": args})
                for hook in hooks
            )
    else:
        calls.extend((hook, payload) for hook in LIFECYCLE.get(event, ()))

    warnings, blocks = [], []
    for name, event_payload in calls:
        blocked, message = run_hook(root, name, event_payload)
        if message:
            (blocks if blocked else warnings).append(message)
    if event == "SubagentStop" and (path := artifact_contract(payload)):
        role = payload.get("agent_type")
        role = role if isinstance(role, str) and role.isprintable() else "unnamed"
        _, message = run_hook(root, "validate-agent-artifact", payload, "--path", path, role)
        if message:
            warnings.append(message)
    notify_user(root, client, payload)
    return {"blocked": "\n\n".join(blocks), "warnings": "\n\n".join(warnings)}


def codex_output(event, decision):
    blocked, warnings = decision["blocked"], decision["warnings"]
    output = {}
    detail = {"hookEventName": event}
    if blocked and event == "PreToolUse":
        detail.update(permissionDecision="deny", permissionDecisionReason=blocked)
    elif blocked and event == "PostToolUse":
        output.update(decision="block", reason=blocked)
    if warnings and event in ("SessionStart", "PreToolUse", "PostToolUse"):
        detail["additionalContext"] = warnings
    elif warnings:
        output["systemMessage"] = warnings
    if len(detail) > 1:
        output["hookSpecificOutput"] = detail
    return output


def main(argv):
    if len(argv) == 2 and argv[0] == "--encoded-argv":
        try:
            argv = json.loads(base64.b64decode(argv[1], validate=True))
        except ValueError:
            print("Studio: invalid encoded arguments.", file=sys.stderr)
            return 2
    if not isinstance(argv, list) or not argv or any(not isinstance(arg, str) or "\0" in arg for arg in argv):
        print("Studio: expected a mode and its arguments.", file=sys.stderr)
        return 2
    client_name, *args = argv
    if client_name == "bash":
        try:
            bash = find_bash()
            if args and Path(args[0]).is_absolute():
                args[0] = Path(args[0]).as_posix()
            return subprocess.call([bash, *args], env=bash_environment(bash))
        except OSError as error:
            print(f"Studio: {error}", file=sys.stderr)
            return 1
    if client_name not in {"codex", "opencode"}:
        print(f"Studio: unknown mode {client_name!r}.", file=sys.stderr)
        return 2
    event_payload = json.load(sys.stdin.buffer)
    project = Path(__file__).resolve().parents[2]
    result = evaluate(project, event_payload, client_name)
    if client_name == "codex":
        result = codex_output(event_payload["hook_event_name"], result)
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
