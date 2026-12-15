#!/usr/bin/env python3
"""Install the studio and its client integrations in an existing Git project."""

import argparse
import base64
from collections import Counter
from contextlib import contextmanager, nullcontext
import errno
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True

SOURCE = Path(__file__).resolve().parents[2]
SKIP_PATHS = {
    ".gitattributes", ".gitignore", "CHANGELOG.md", "CONTRIBUTING.md",
    "LICENSE", "README.md", "SECURITY.md", "UPGRADING.md",
}
SKIP_PREFIXES = (
    ".github/", "docs/superpowers/", "studio-tests/bevy-capture/", "studio-tests/kinds/",
    "studio-tests/libgdx-runtime/", "studio-tests/studio-init/",
    "tests/", "tools/agent-init/", "tools/studio-init/",
)
IGNORE_LINES = (
    ".claude/settings.local.json", ".claude/agent-memory/", ".claude/worktrees/",
    "CLAUDE.local.md", "project.local.yaml", "production/session-logs/",
    "production/session-state/", ".studio-backup/",
)
BEGIN = "<!-- BEGIN studio-init -->"
END = "<!-- END studio-init -->"
KIND_BEGIN = "<!-- BEGIN studio-init kind -->"
KIND_END = "<!-- END studio-init kind -->"
ATTRIBUTES = """\
.claude/**/*.sh text eol=lf
.claude/**/*.awk text eol=lf
.claude/**/*.tsv text eol=lf
.claude/**/*.md text eol=lf
.agents/skills/**/*.sh text eol=lf
.studio/**/*.sh text eol=lf
.studio/**/*.tsv text eol=lf
.worktreeinclude text eol=lf
"""


def git(directory, *args):
    result = subprocess.run(
        ["git", "-C", str(directory), *args], capture_output=True, check=False
    )
    if result.returncode:
        raise ValueError(result.stderr.decode(errors="replace").strip())
    return result.stdout


def repo_root(directory):
    return Path(os.fsdecode(git(directory, "rev-parse", "--show-toplevel").rstrip(b"\r\n")))


def legacy_agent_instructions(source, old, studio_claude, current_claude):
    heading = studio_claude.splitlines()[0]
    if not old.startswith(heading + b"\n"):
        return False
    if old in {studio_claude, current_claude}:
        return True
    # A target's CLAUDE.md may have been edited since the old installer cloned it.
    objects = git(source, "rev-list", "--objects", "HEAD", "--", "CLAUDE.md")
    for entry in objects.splitlines():
        if entry.endswith(b" CLAUDE.md") and old == git(source, "cat-file", "blob", entry.split()[0].decode()):
            return True
    return False


def managed_instructions(existing, content, filename, begin=BEGIN, end=END):
    block = f"{begin}\n{content.rstrip()}\n{end}\n"
    if begin in existing or end in existing:
        if existing.count(begin) != 1 or existing.count(end) != 1:
            raise ValueError(f"invalid studio-init markers in {filename}")
        before, remainder = existing.split(begin)
        if end not in remainder:
            raise ValueError(f"invalid studio-init marker order in {filename}")
        _, after = remainder.split(end)
        return before + block.rstrip("\n") + after
    return f"{existing.rstrip()}\n\n{block}" if existing.strip() else block


def merge_settings(current, studio):
    """Keep project settings and add studio keys and list entries."""
    if isinstance(current, dict) and isinstance(studio, dict):
        merged = current.copy()
        for key, value in studio.items():
            merged[key] = merge_settings(merged[key], value) if key in merged else value
        return merged
    if isinstance(current, list) and isinstance(studio, list):
        return current + [item for item in studio if item not in current]
    if isinstance(current, (dict, list)) or isinstance(studio, (dict, list)):
        raise ValueError("existing studio setting has an incompatible type")
    return current


def merge_codex_hooks(current, studio):
    """Upgrade the old Studio handlers in place. Preserve project hooks."""
    existing = current.get("hooks")
    if not isinstance(existing, dict):
        return merge_settings(current, studio)
    existing = existing.copy()

    def without_windows(group):
        if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
            return group
        return {
            **group,
            "hooks": [{key: value for key, value in hook.items() if key != "commandWindows"}
                      if isinstance(hook, dict) else hook for hook in group["hooks"]],
        }

    for event, groups in studio["hooks"].items():
        current_groups = existing.get(event, [])
        if not isinstance(current_groups, list):
            raise ValueError(f"existing {event} hook groups must be a list")
        current_groups = current_groups.copy()
        for group in groups:
            legacy = without_windows(group)
            matches = [installed for installed in current_groups if without_windows(installed) == legacy]
            if not matches:
                current_groups.append(group)
                continue
            preferred = next((installed for installed in matches if installed != legacy), group)
            first = current_groups.index(matches[0])
            current_groups = [installed for installed in current_groups if installed not in matches]
            current_groups.insert(first, preferred)
        existing[event] = current_groups
    return {**current, "hooks": existing}


def is_link(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    return stat.S_ISLNK(info.st_mode) or bool(
        getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    )


def ensure_safe_path(target, relative):
    path = Path(relative)
    if path.is_absolute() or ".." in path.parts:
        raise ValueError(f"invalid install path: {relative}")
    current = target
    for segment in path.parts:
        current /= segment
        if is_link(current):
            raise ValueError(f"install path is a symlink or reparse point: {current}")
        if current != target / path and current.exists() and not current.is_dir():
            raise ValueError(f"install parent is not a directory: {current}")
    if current.exists() and not current.is_file():
        raise ValueError(f"install destination is not a regular file: {current}")
    return current


def render_install(source, target, files, emit):
    from agents import render_agents
    from hooks import render_hooks
    from kinds import render_kinds
    from skills import render_skills

    for raw in git(source, "ls-files", "-z").split(b"\0"):
        if not raw:
            continue
        relative = os.fsdecode(raw)
        if relative in SKIP_PATHS or relative.startswith(SKIP_PREFIXES):
            continue
        original = source / relative
        if original.is_file():
            files[relative] = (original.read_bytes(), stat.S_IMODE(original.stat().st_mode))

    with tempfile.TemporaryDirectory(prefix="studio-kind-") as scratch:
        extra_agents, extra_skills = render_kinds(source, Path(scratch), emit)
        render_agents(source, emit, extra_agents)
        render_skills(source, emit, extra_skills)
    render_hooks(source, emit)

    # Ship the Studio notice with installed files without changing the target's license.
    studio_license = (SOURCE / "LICENSE").read_bytes()
    emit(".studio/licenses/agentic-dev-studio.txt", studio_license)
    if source != SOURCE and (source / "LICENSE").is_file():
        template_license = (source / "LICENSE").read_bytes()
        if template_license != studio_license:
            emit(".studio/licenses/template.txt", template_license)
    for name in ("python.ps1", "studio.ps1"):
        emit(f".studio/powershell/{name}", (Path(__file__).resolve().parent / name).read_bytes())

    attributes = ensure_safe_path(target, ".gitattributes")
    emit(".gitattributes", managed_instructions(
        attributes.read_bytes().decode() if attributes.exists() else "",
        ATTRIBUTES, ".gitattributes",
        "# BEGIN studio-init LF assets", "# END studio-init LF assets",
    ))

    ignore = ensure_safe_path(target, ".gitignore")
    current_ignore = ignore.read_bytes() if ignore.exists() else b""
    new_lines = [line.encode() for line in IGNORE_LINES if line.encode() not in current_ignore.splitlines()]
    if new_lines:
        additions = b"\n".join([b"# === Studio local files ===", *new_lines, b""])
        updated_ignore = current_ignore.rstrip(b"\n") + b"\n\n" + additions if current_ignore else additions
        files[".gitignore"] = (updated_ignore, 0o644)
    return bool(extra_agents)


def build_plan(source, target, refresh_skills):
    from kinds import KIND_GUIDANCE
    from skills import render_skills

    files = {}
    generated = set()

    def emit(relative, content):
        if relative in generated:
            raise ValueError(f"duplicate generated path: {relative}")
        generated.add(relative)
        files[relative] = (content.encode() if isinstance(content, str) else content, 0o644)

    current_claude = studio_claude = b""
    has_kind_workflow = False
    if refresh_skills:
        render_skills(target, emit)
        if not files:
            raise ValueError(f"no canonical studio skills under {target / '.claude/skills'}")
    else:
        has_kind_workflow = render_install(source, target, files, emit)
        claude = ensure_safe_path(target, "CLAUDE.md")
        current_claude = claude.read_bytes() if claude.exists() else b""
        studio_claude = files["CLAUDE.md"][0]

    counts = Counter()
    changes = []
    for relative, (data, mode) in sorted(files.items()):
        destination = ensure_safe_path(target, relative)
        exists = destination.exists()
        previous = destination.read_bytes() if exists else b""
        if exists and relative in (".claude/settings.json", ".codex/hooks.json"):
            try:
                current = json.loads(previous)
                studio = json.loads(data)
                if not isinstance(current, dict):
                    raise ValueError("expected a JSON object")
                merge = merge_codex_hooks if relative == ".codex/hooks.json" else merge_settings
                combined = merge(current, studio)
            except ValueError as error:
                raise ValueError(f"{destination}: {error}") from error
            data = previous if combined == current else (json.dumps(combined, indent=2) + "\n").encode()
        elif relative in generated and Path(relative).name == "AGENTS.md":
            # The old shell function copied CLAUDE.md verbatim into AGENTS.md.
            legacy = relative == "AGENTS.md" and legacy_agent_instructions(
                source, previous, studio_claude, current_claude,
            )
            body = data.decode()
            if relative == "AGENTS.md" and has_kind_workflow:
                body += f"\n\n## Workflow by project kind\n\n{KIND_GUIDANCE}\n"
            data = managed_instructions("" if legacy else previous.decode(), body, relative).encode()
        elif exists and relative.endswith("CLAUDE.md"):
            if previous != data and BEGIN.encode() not in previous:
                if previous.startswith(data.splitlines()[0] + b"\n"):
                    # Studio workflows update the installed engine sections in place.
                    data = previous
                else:
                    data = managed_instructions(previous.decode(), data.decode(), relative).encode()
            elif BEGIN.encode() in previous:
                # Keep changes made by studio workflows inside the installed block.
                data = previous
        elif exists and relative not in generated and not relative.startswith(".claude/"):
            # Project configuration, docs and game artifacts belong to the target.
            if relative != ".gitignore":
                data = previous
        if relative == "CLAUDE.md" and has_kind_workflow:
            data = managed_instructions(
                data.decode(), f"## Workflow by project kind\n\n{KIND_GUIDANCE}",
                relative, KIND_BEGIN, KIND_END,
            ).encode()

        if exists and data == previous:
            counts["unchanged"] += 1
            continue
        action = "replaced" if exists else "added"
        counts[action] += 1
        if exists:
            mode = stat.S_IMODE(destination.stat().st_mode)
        changes.append((relative, destination, exists, data, mode))
    return counts, changes


def write_atomic(destination, data, mode):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=destination.parent, prefix=".studio-init-", delete=False) as stream:
        staged = Path(stream.name)
        try:
            stream.write(data)
            stream.close()
            staged.chmod(mode)
            staged.replace(destination)
        finally:
            staged.unlink(missing_ok=True)


def install(source, target, dry_run, refresh_skills):
    counts, changes = build_plan(source, target, refresh_skills)
    backup = None
    if dry_run:
        print("DRY RUN: nothing will be written")
    elif counts["replaced"]:
        backup_root = target / ".studio-backup"
        if is_link(backup_root):
            raise ValueError(f"backup directory is a symlink or reparse point: {backup_root}")
        backup_root.mkdir(exist_ok=True)
        backup = Path(tempfile.mkdtemp(prefix="install-", dir=backup_root))
        for relative, destination, exists, _, _ in changes:
            if exists:
                saved = backup / relative
                saved.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(destination, saved)

    print(f"template: {source}\ntarget:   {target}")
    for relative, destination, exists, data, mode in changes:
        print(f"  {'replace' if exists else 'add':8} {relative}")
        if not dry_run:
            write_atomic(destination, data, mode)
    print(f"done: {counts['added']} added, {counts['replaced']} replaced, {counts['unchanged']} unchanged")
    if backup:
        print(f"backups: {backup}")


@contextmanager
def install_lock(path):
    with path.open("a+b") as stream:
        if os.name == "nt":
            import msvcrt

            stream.seek(0)
            while True:
                try:
                    msvcrt.locking(stream.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError as error:
                    if error.errno not in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                        raise
                    time.sleep(0.1)
        else:
            import fcntl

            fcntl.flock(stream, fcntl.LOCK_EX)
        yield


def main():
    parser = argparse.ArgumentParser(
        prog="studio-init", description="Install the studio for Claude Code, OpenCode and Codex."
    )
    parser.add_argument("-n", "--dry-run", action="store_true", help="show the plan without changing the target")
    parser.add_argument("--refresh-skills", action="store_true",
                        help="regenerate portable skills from the target's local Claude skills")
    parser.add_argument("target", nargs="?", type=Path, default=Path.cwd())
    arguments = sys.argv[1:]
    if len(arguments) == 2 and arguments[0] == "--encoded-argv":
        try:
            arguments = json.loads(base64.b64decode(arguments[1], validate=True))
            if not isinstance(arguments, list) or not all(isinstance(item, str) for item in arguments):
                raise ValueError("expected a list of strings")
        except ValueError as error:
            parser.error(f"invalid PowerShell arguments: {error}")
    args = parser.parse_args(arguments)

    try:
        target = args.target.expanduser().resolve(strict=True)
        template = Path(os.environ.get("STUDIO_TEMPLATE") or SOURCE)
        source = target if args.refresh_skills else template.expanduser().resolve(strict=True)
        if repo_root(source) != source or repo_root(target) != target:
            raise ValueError("the template and target must be Git repository roots")
        if target == source and not args.refresh_skills:
            raise ValueError("target is the template itself")
        git_dir = Path(os.fsdecode(git(target, "rev-parse", "--absolute-git-dir").rstrip(b"\r\n")))
        lock = nullcontext() if args.dry_run else install_lock(git_dir / "studio-init.lock")
        with lock:
            install(source, target, args.dry_run, args.refresh_skills)
    except (OSError, ValueError) as error:
        print(f"studio-init: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
