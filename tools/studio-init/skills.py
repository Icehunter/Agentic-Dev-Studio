"""Render the Studio's Claude skills for Codex and OpenCode."""

import re
from collections.abc import Iterable
from pathlib import Path
from typing import Callable


Emit = Callable[[str, str | bytes], None]
FRONTMATTER_FIELD = re.compile(r"^([A-Za-z][\w-]*):\s*(.*)$")
SHELL_INJECTION = re.compile(r"^!`([^`\n]+)`[ \t]*$", re.MULTILINE)
CANONICAL_SKILL = re.compile(r"\.claude/skills/([a-z0-9-]+)/(references/)")
WINDOWS_BASH = "& ./.studio/powershell/studio.ps1 bash"
QUESTION_TOOL = re.compile(r"(?:\b(an?|the) )?`?\bAskUserQuestion\b`?")
AGENT_TOOL = re.compile(
    r"(?:\b(an?|the) )?(?:`?\bAgent`? tool\b|`Agent`)",
)


def render_skills(source: Path, emit: Emit, extra_skills: Iterable[Path] = ()) -> None:
    """Emit portable skill definitions and their skill-local supporting files."""
    entries = {entry.parent.name: entry
               for entry in (source / ".claude" / "skills").glob("*/SKILL.md")}
    entries.update((entry.parent.name, entry) for entry in extra_skills)
    for name, entry in sorted(entries.items()):
        folder = entry.parent
        destination = Path(".agents") / "skills" / name
        if folder.is_symlink() or entry.is_symlink():
            raise ValueError(f"Studio skill must be a regular file: {entry}")
        header, body = render_entry(name, entry.read_text(encoding="utf-8"))
        emit((destination / entry.name).as_posix(), header + body)
        if "disable-model-invocation: true\n" in header:
            emit((destination / "agents/openai.yaml").as_posix(),
                 "policy:\n  allow_implicit_invocation: false\n")

        for path in sorted(folder.rglob("*")):
            relative = path.relative_to(folder)
            if path == entry or any(part.startswith(".") for part in relative.parts):
                continue
            if path.is_symlink():
                raise ValueError(f"Studio skill support file must be a regular file: {path}")
            if path.is_dir():
                continue
            if path.suffix == ".md":
                content = adapt_body(name, path.name, path.read_text(encoding="utf-8"))
            else:
                content = path.read_bytes()
            emit((destination / relative).as_posix(), content)


def render_entry(name: str, text: str) -> tuple[str, str]:
    # The source uses one-line scalars for discovery fields and a YAML sequence
    # for Claude's tool preapprovals. Keep the scalar syntax exactly as authored.
    lines = text.splitlines(keepends=True)
    if not lines or lines[0].strip() != "---":
        raise ValueError(f"Studio skill {name} has no frontmatter")
    end = next((index for index, line in enumerate(lines[1:], 1)
                if line.strip() == "---"), None)
    if end is None:
        raise ValueError(f"Studio skill {name} has unclosed frontmatter")
    fields = {}
    for line in lines[1:end]:
        match = FRONTMATTER_FIELD.fullmatch(line.rstrip("\n"))
        if match:
            fields[match[1]] = match[2]
    if fields.get("name", "").strip("\"'") != name or not fields.get("description"):
        raise ValueError(f"Studio skill {name} needs a matching name and a description")
    header = f"---\nname: {fields['name']}\ndescription: {fields['description']}\n"
    if fields.get("disable-model-invocation") == "true":
        header += "disable-model-invocation: true\n"

    body = "".join(lines[end + 1:]).lstrip("\n")
    hint = fields.get("argument-hint", "").strip("\"'")
    guidance = [
        "Run project commands from the Git root. Resolve this skill's supporting files "
        f"relative to `.agents/skills/{name}/`.",
        "Use the client's read, search, edit, and shell tools for the corresponding "
        "workflow steps. Follow its permission policy and any approval gates below.",
        "In native Windows PowerShell, call a Bash script with "
        f"`{WINDOWS_BASH} .claude/scripts/<script>.sh <args>`. For a Bash pipeline, "
        "redirection, or multiline snippet, pass the entire Bash snippet after `bash -c` "
        "as a PowerShell single-quoted here-string (`@'` and `'@` on separate lines). "
        "Use one command variant for each step.",
        "A Studio slash name in this workflow refers to the corresponding skill. Use "
        "`$skill-name` in Codex or `@skill-name` in OpenCode. Load the skill in the "
        "current session for a workflow handoff and carry over its arguments.",
    ]
    if hint:
        guidance.append(f"Read arguments from the user's request after the skill name. "
                        f"Expected arguments: `{hint}`. Treat omitted arguments as empty.")
    if "AskUserQuestion" in text:
        guidance.append("Use the client's interactive question tool for decisions when "
                        "available. Otherwise ask the same question in chat and wait.")
    if re.search(r"^  - Agent$", text, re.MULTILINE):
        guidance.append("Delegate to the named Studio role using the client's subagent tool. "
                        "If the role is unavailable, give a generic subagent its instructions "
                        "from `.claude/agents/<role>.md` and preserve its task boundaries. "
                        "An independent review requires a separate agent. Report a blocked "
                        "review if the client cannot provide one.")
    if re.search(r"\b(?:return contract|Write your full output to)\b", body, re.IGNORECASE):
        guidance.append("For a handoff that names an output file, put the exact project-relative "
                        "path in the subagent's prompt using `Write your full output to` followed by "
                        "the path in backticks. After the subagent actually finishes, run "
                        '`bash .claude/hooks/validate-agent-artifact.sh --path "<actual path>" "<role>"` '
                        "from the project root, quoting the actual path as one shell argument. "
                        "A missing file or skipped check leaves the phase unverified. Follow the "
                        "error recovery steps below before continuing. A handoff that only asks "
                        "for a reply requires no file check.")
    if re.search(r"^  - TaskCreate$", text, re.MULTILINE):
        guidance.append("Use the client's task list or plan tool to track phases. Keep a "
                        "checklist in the session if neither tool is available.")
    if name in {"setup-engine", "project-settings", "prototype"}:
        guidance.append("Keep any engine setup writes in `CLAUDE.md`. Read the updated "
                        "Technology Stack and engine-version reference there before continuing.")
    if name == "skill-improve":
        guidance.append("Test and edit the canonical skill under `.claude/skills/`. The "
                        "portable copy is generated. Run `studio-init --refresh-skills` at the "
                        "project root after the user keeps a change. If the shell function is "
                        "unavailable, ask the user to run it from their studio-enabled shell.")

    prelude = "<!-- Generated from the canonical Studio skill. -->\n\n"
    prelude += "\n\n".join(guidance) + "\n\n"
    return header + "---\n\n", prelude + adapt_body(name, "SKILL.md", body)


def adapt_body(name: str, filename: str, text: str) -> str:
    if name == "prototype":
        text = adapt_prototype(filename, text)
    text = text.replace("${CLAUDE_SKILL_DIR}/../../", ".claude/")
    text = text.replace("${CLAUDE_SKILL_DIR}", f".agents/skills/{name}")
    text = SHELL_INJECTION.sub(render_shell_injection, text)
    text = CANONICAL_SKILL.sub(r".agents/skills/\1/\2", text)
    text = re.sub(r"`?\$ARGUMENTS\b`?", "the arguments from the user's request", text)
    text = QUESTION_TOOL.sub(
        lambda match: f"{match[1] or 'the'} interactive question tool", text,
    )
    text = text.replace("`subagent_type:", "`role:")
    text = re.sub(r"`Agent`(?= calls?\b| prompt\b)", "subagent", text)
    text = AGENT_TOOL.sub(
        lambda match: f"{'a' if match[1] in ('a', 'an') else 'the'} subagent tool", text,
    )
    text = text.replace("with the Skill tool", "using the client's skill loader")
    text = text.replace(
        "Use the Bash tool (which uses Git Bash on Windows — the `2>/dev/null` is bash syntax, not PowerShell):",
        "Use the Bash command below. In native Windows PowerShell, send it through the project Bash bridge:",
    )
    text = text.replace("separate Claude session", "separate agent session")
    text = re.sub(r"fresh Claude Code session", "fresh session", text)
    return text


def render_shell_injection(match: re.Match) -> str:
    command = match[1]
    return (
        "Run the command for your shell from the project root and use its output here.\n\n"
        f"```bash\n{command}\n```\n\n"
        "In native Windows PowerShell:\n\n"
        f"```powershell\n{WINDOWS_BASH} -c @'\n{command}\n'@\n```"
    )


def adapt_prototype(filename: str, text: str) -> str:
    # Claude chat attachments and per-spawn effort flags have no shared protocol.
    if filename == "one-shot-1-card.md":
        text = re.sub(
            r"(?m)^- \*\*Effort\*\* .*?(?=\n- \*\*No price or time)",
            "- **Effort** is this session's by default. Use the client's actual effort setting "
            "when known and describe it as this session's otherwise.",
            text, flags=re.DOTALL,
        )
        text = text.replace(
            "the one-shot is tuned on Opus: /model switches before Build it",
            "change models through the client's model selector before Build it",
        )
        text = re.sub(
            r"and a builder runs the build at it; with no Agent\n"
            r"  tool, or one with no `effort` input, the line says `Effort: this session's "
            r"\(type /effort <it>\n  before Build it\)`.",
            "if the client supports setting a builder's effort. Otherwise say "
            "`Effort: this session's` and let them change it through their client before Build it.",
            text,
        )
        text = re.sub(
            r"(?m)^3\. \*\*Pasted images:\*\* .*?(?=\n\d+\. |\n## |\Z)",
            "3. **Pasted images:** use a local attachment path supplied by the client, if "
            "available, and record the reference under `references/` with the person's notes. "
            "For an attachment available only in chat, say it cannot be saved automatically "
            "and ask the person to put the file in `references/`. Continue the build with what "
            "you can see.",
            text, flags=re.DOTALL,
        )
    elif filename == "one-shot-2-build.md":
        text = text.replace(
            "the Agent tool has an `effort` input: `subagent_type` general-purpose, `effort` that level, no\n"
            "   model, in the foreground, and this whole prompt, filled in:",
            "the client supports setting a builder's effort. Use a general-purpose subagent "
            "at that effort, keep the session's model, and send this prompt:",
        )
        text = text.replace(
            "An Agent tool with no `effort` input means `CLAUDE_CODE_EFFORT_LEVEL` fixes every agent's\n"
            "   effort: build it here.",
            "If the client cannot set a builder's effort, build in this session at its current setting.",
        )
        text = text.replace(
            '", or "Building at the effort\n   CLAUDE_CODE_EFFORT_LEVEL sets since <time>".',
            '".',
        )
        text = text.replace(
            '   builder)`, or `set by CLAUDE_CODE_EFFORT_LEVEL`. Never a level nobody set.',
            '   builder)`. Report the setting used.',
        )
    elif filename == "one-shot-3-handover.md":
        text = text.replace(", `<effort> (set on the builder)`\nor `set by CLAUDE_CODE_EFFORT_LEVEL`.",
                            " or `<effort> (set on the builder)`.")
    elif filename == "one-shot-files.md":
        text = text.replace("an image pasted in the chat, saved by references-save.sh",
                            "a local copy of a chat image used as a reference")
    return text
