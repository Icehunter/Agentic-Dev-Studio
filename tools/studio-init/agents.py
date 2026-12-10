"""Render native studio agents and shared project instructions."""

import json
import re
from collections.abc import Callable, Iterable
from pathlib import Path


PORTABLE_HEADER = """## Using the studio from Codex or OpenCode

Use the instructions in this file and the applicable `AGENTS.md` near the files
you are working on. Read the **Technology Stack** and **Engine Version Reference**
sections of the root `CLAUDE.md` when needed. Studio setup keeps
those sections current. Check `project.yaml` and the matching
`docs/engine-reference/<engine>/VERSION.md` before making engine API decisions.
Run `bash .claude/statusline.sh --project-only` for the current studio stage
and progress. In native Windows PowerShell, run
`& ./.studio/powershell/studio.ps1 status` from the project root.

Load the named skill from `.agents/skills/<name>/SKILL.md`. In Codex use the
skill picker or `$<name>`. In OpenCode mention `@<name>` in the prompt or load
the skill by ID. Use the repository's named studio agents for delegation. In
Codex request the agent by name. In OpenCode use the native subagent tool with
the studio agent ID. If the session cannot delegate, report which agent could
not be launched and follow the skill's fallback.

Before working on a file, read the rules below whose path patterns match it.
Before finishing a guarded write, run
`bash .claude/scripts/write-guard.sh check <project-relative-path>` when the
skill calls for it, and follow the skill's handling of the resulting rows.
Pass a proposed file as the second argument when checking before a write.
From native Windows PowerShell, prefix script paths and arguments with
`& ./.studio/powershell/studio.ps1 bash`. For compound Bash commands, pass
the complete command as a single-quoted PowerShell here-string after `bash -c`.
The guard reports observations. The collaboration protocol still governs
whether to proceed and who can approve the action.
"""


def _split_frontmatter(path: Path) -> tuple[str, str]:
    contents = path.read_text(encoding="utf-8")
    frontmatter, separator, body = contents.removeprefix("---\n").partition("\n---\n")
    if not contents.startswith("---\n") or not separator:
        raise ValueError(f"Missing frontmatter in {path}")
    return frontmatter, body.lstrip("\n")


def _list(value: str) -> set[str]:
    return {item.strip() for item in value.strip("[]").split(",") if item.strip()}


def _quote(value: str) -> str:
    # JSON basic strings are valid YAML double-quoted and TOML basic strings.
    return json.dumps(value, ensure_ascii=False).replace("\x7f", "\\u007F")


def _toml_multiline(value: str) -> str:
    escaped = "\n".join(_quote(line)[1:-1] for line in value.split("\n"))
    return f'"""\n{escaped}"""'


def _portable_references(content: str, skill_names: set[str]) -> str:
    def skill_reference(match: re.Match) -> str:
        name = match[1]
        return name if name in skill_names else match[0]

    content = re.sub(r"(?<![\w./])/(?P<name>[a-z][a-z0-9-]*)\b", skill_reference, content)
    for name in sorted(skill_names):
        content = content.replace(f".claude/skills/{name}/SKILL.md", f".agents/skills/{name}/SKILL.md")
    return re.sub(r"(?m)^@([^\s]+)[ \t]*$", r"Read `\1` before applying this guidance.", content)


def _project_instructions(source: Path, emit: Callable, skill_names: set[str]) -> None:
    root = (source / "CLAUDE.md").read_text(encoding="utf-8")
    root = re.sub(r"(?m)^# .+", "# Game Studio Project Instructions", root, count=1)
    root = re.sub(r"(?s)(?<=\n\n)Indie game development.+?(?=\n\n##)", PORTABLE_HEADER.rstrip(), root, count=1)
    root = re.sub(r"(?ms)^## (?:Technology Stack|Engine Version Reference)\n.*?(?=^## |\Z)", "", root)
    root = root.replace(
        "- Started outside this file's folder? Warn first: hooks, deny rules and the\n"
        "  ask-first mode load only when Claude Code starts here",
        "- Start the client at the project root so project settings and project instructions are in scope",
    )
    root = root.replace("before using Write/Edit tools", "before creating or editing files")
    root = root.replace('Say "make me a game" (`/prototype`), or run `/start` to begin',
                        'Say "make me a game" to load `prototype`, or load `start` to begin')
    root = root.replace("@.claude/docs/coordination-rules.md", """Read the **Agent Coordination Rules** and **Parallel Task Protocol** sections
of `.claude/docs/coordination-rules.md`. For delegation, use the client tools
described above. If you are following a skill that names `AskUserQuestion`, use
the client’s question tool if available, or ask in the conversation and wait.""")
    rules = []
    for path in sorted((source / ".claude/rules").glob("*.md")):
        frontmatter, _ = _split_frontmatter(path)
        patterns = [json.loads(line.strip().removeprefix("- "))
                    for line in frontmatter.splitlines() if line.strip().startswith('- "')]
        if path.name == "skill-authoring.md":
            patterns.extend([".agents/skills/**", ".codex/agents/**", ".opencode/agents/**"])
        patterns_text = ", ".join(f"`{pattern}`" for pattern in patterns)
        rules.append(f"- `{path.relative_to(source).as_posix()}` for {patterns_text}")
    root += "\n## Path-specific rules\n\n" + "\n".join(rules) + "\n"
    emit("AGENTS.md", _portable_references(root, skill_names))

    for directory in ("design", "docs", "src", "studio-tests"):
        path = source / directory / "CLAUDE.md"
        if not path.is_file():
            continue
        body = path.read_text(encoding="utf-8")
        body = body.replace("Run `/", "Load the skill `/")
        emit(f"{directory}/AGENTS.md", _portable_references(body, skill_names))


def _agent_body(body: str, metadata: dict[str, str], skill_names: set[str], client: str) -> str:
    body = _portable_references(body, skill_names)
    body = body.replace("Do not use Write/Edit", "Do not create or edit files")
    body = re.sub(
        r"`AskUserQuestion` is not in your `tools:` grant, so whoever called you presents",
        "Your parent agent presents",
        body,
    )
    delegation = "the Codex subagent tool" if client == "codex" else "the OpenCode subagent tool"
    body = re.sub(
        r"You have the `Agent` tool to delegate to your sub-specialists\..*?Use it when",
        f"Use {delegation} and the agent ID to delegate to one of the four specialists below. "
        "If the session cannot delegate, name the required specialist in your report so your parent can launch it. "
        "Delegate when",
        body,
        flags=re.DOTALL,
    )
    body = body.replace("`subagent_type: ", "`")
    body = body.replace(
        "`isolation: worktree` runs you in a separate checkout on your own branch, made\n"
        "from the last commit.",
        "Work in a separate Git worktree on its own branch. Ask your parent to provide\n"
        "that worktree if you were launched in the user's checkout.",
    )
    guidance = ["Follow the project instructions in `AGENTS.md` and the rules matching your paths."]
    tools = _list(metadata["tools"]) - _list(metadata.get("disallowedTools", ""))
    if "Bash" not in tools:
        guidance.append("Do not run shell commands. Ask your parent to gather inputs if direct reads are unavailable.")
    if "Agent" not in tools:
        guidance.append("Return specialty handoffs to your parent for delegation.")
    if "WebSearch" not in tools:
        guidance.append("Use local sources. Ask your parent if external research is needed.")
    if "studio-write-paths" in metadata:
        write_paths = json.loads(metadata["studio-write-paths"])
        if write_paths:
            paths = ", ".join(f"`{path}`" for path in write_paths)
            guidance.append(f"Write only to these project paths: {paths}.")
        else:
            guidance.append("Treat the project as read-only. Return your findings to your parent.")
    if metadata.get("memory") == "project":
        guidance.append(f"If you use `.claude/agent-memory/{metadata['name']}/`, follow `.claude/rules/agent-memory.md`.")
    skills = sorted(_list(metadata.get("skills", "")) & skill_names)
    if skills:
        cue = "$" if client == "codex" else "@"
        names = ", ".join(f"`{cue}{skill}`" for skill in skills)
        guidance.append(f"Consult these studio skills when relevant: {names}.")
    return "\n".join(guidance) + "\n\n" + body


def render_agents(
    source: Path,
    emit: Callable[[str, str | bytes], None],
    extra_agents: Iterable[Path] = (),
) -> None:
    skill_names = {path.parent.name for path in (source / ".claude/skills").glob("*/SKILL.md")}
    _project_instructions(source, emit, skill_names)

    paths = sorted((source / ".claude/agents").glob("*.md")) + sorted(extra_agents)
    for path in paths:
        frontmatter, body = _split_frontmatter(path)
        metadata = {key: value.strip() for key, value in (line.split(":", 1) for line in frontmatter.splitlines())}
        name = metadata["name"]
        description = metadata["description"]
        if description.startswith('"'):
            description = json.loads(description)
        tools = _list(metadata["tools"]) - _list(metadata.get("disallowedTools", ""))

        codex = [
            f"name = {_quote(name)}",
            f"description = {_quote(description)}",
            f"developer_instructions = {_toml_multiline(_agent_body(body, metadata, skill_names, 'codex'))}",
        ]
        if "Bash" not in tools:
            codex.extend(["", "[features]", "shell_tool = false"])
        emit(f".codex/agents/{name}.toml", "\n".join(codex) + "\n")

        opencode = ["---", f"description: {_quote(description)}", "mode: subagent",
                    f"steps: {int(metadata.get('maxTurns', 30))}", "permissions:"]
        restricted = ["question"]
        if "Bash" not in tools:
            restricted.append("shell")
        if "Agent" not in tools:
            restricted.append("subagent")
        if "WebSearch" not in tools:
            restricted.extend(["websearch", "webfetch"])
        if tools.isdisjoint({"Write", "Edit"}):
            restricted.append("edit")
        for action in restricted:
            opencode.extend([f"  - action: {action}", '    resource: "*"', "    effect: deny"])
        opencode.extend(["---", "", _agent_body(body, metadata, skill_names, "opencode")])
        emit(f".opencode/agents/{name}.md", "\n".join(opencode))
