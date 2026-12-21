"""Publish the software-kind templates for all three clients."""

import json

KIND_GUIDANCE = (
    "Use the start skill to choose a workflow at the project root. An unset "
    "project kind can be chosen during onboarding. For software projects, "
    "follow `.studio/kind/workflow.md` and its design gate. "
    "Use game onboarding for games and game mods."
)
GATE_COMMAND = "bash .studio/kind/gate.sh"
KINDS = ("service", "application", "tool", "generic")

# The kind pack's routed planner and builder bodies are shared across clients.
ROUTING_ROLES = {
    "planner": ("Plans approved software slices and writes their briefs.", "planner"),
    "builder": ("Implements a named software brief and verifies the result.", "builder"),
    "reader": ("Checks a software premise-check sample against the actual files.", None),
    "code-reviewer": ("Reviews a software change against the named brief and its constraints.", None),
}


def portable_paths(text):
    return (text.replace("$ROOT/.opencode/scripts/gate.sh", GATE_COMMAND)
            .replace(".opencode/scripts/gate.sh", GATE_COMMAND)
            .replace("`check.sh`", "the project's approved check command")
            .replace("the briefs folder", "`docs/design/briefs/`"))


def native_agent(template, name, description, body, *, tools, model="sonnet", writes=()):
    header = [
        "---", f"name: {name}", f"description: {json.dumps(description, ensure_ascii=False)}",
        f"tools: {tools}", f"model: {model}", "maxTurns: 20", "---",
    ]
    scope = ""
    if writes:
        scope = "Only write these paths: " + ", ".join(f"`{path}`" for path in writes) + ".\n\n"
    template.write_text("\n".join(header) + "\n\n" + scope + portable_paths(body).lstrip(), encoding="utf-8")


def render_kinds(source, scratch, emit):
    kinds = source / ".claude/kinds"
    base = kinds / "_software"
    if not base.is_dir():
        return (), ()
    native_agents = scratch / "agents"
    native_agents.mkdir()
    agents = []
    for path in sorted((base / "agents").glob("*.md")):
        _, fields, body = path.read_text(encoding="utf-8").split("---\n", 2)
        metadata = dict(line.split(": ", 1) for line in fields.splitlines())
        output = native_agents / path.name
        native_agent(output, path.stem, metadata["description"], body,
                     tools="Read, Glob, Grep, Edit, Write, Bash",
                     model="opus" if metadata["model-role"] == "review" else "sonnet",
                     writes=metadata["writes"].split())
        agents.append(output)

    for name, (description, prompt) in ROUTING_ROLES.items():
        output = native_agents / f"{name}.md"
        if prompt:
            body = (base / f"prompts/{prompt}.md").read_text(encoding="utf-8")
        elif name == "reader":
            body = "Inspect the named sample against the real files. Report fit, missing evidence, and exact paths. Do not edit.\n"
        else:
            body = "Read the brief, constraints and diff. Report incorrect behavior, unproven claims and missing checks with file references. Do not edit.\n"
        tools = "Read, Glob, Grep" if not prompt else "Read, Glob, Grep, Bash, Edit, Write"
        writes = ("docs/design/briefs/*.md",) if name == "planner" else ()
        if name == "builder":
            body += "\nWrite only files in your approved brief, outside docs/design/. Run the approved project check and report its actual result.\n"
        native_agent(output, name, description, body, tools=tools, writes=writes)
        agents.append(output)
    for path in agents:
        emit(f".claude/agents/{path.name}", path.read_bytes())

    skills = []
    for pack in (base, *(kinds / kind for kind in KINDS)):
        for entry in sorted((pack / "skills").glob("*/SKILL.md")):
            skill = scratch / "skills" / entry.parent.name / entry.name
            skill.parent.mkdir(parents=True)
            text = portable_paths(entry.read_text(encoding="utf-8"))
            frontmatter, marker, body = text[4:].partition("\n---\n")
            if not text.startswith("---\n") or not marker:
                raise ValueError(f"missing frontmatter: {entry}")
            applicable = ", ".join((*KINDS, "engine", "library")) if pack == base else pack.name
            applicability = f"Use this skill when `bash .claude/scripts/kind-read.sh` reports an applicable kind ({applicable}).\n"
            skill.write_text(f"---\n{frontmatter}\n---\n\n{applicability}{body}", encoding="utf-8")
            emit(f".claude/skills/{entry.parent.name}/SKILL.md", skill.read_bytes())
            skills.append(skill)

    for kind in KINDS:
        tables = [path for path in (base / "gate.tsv", kinds / kind / "gate.tsv") if path.is_file()]
        lines = dict.fromkeys(line for path in tables for line in path.read_text(encoding="utf-8").splitlines())
        emit(f".studio/kind/{kind}.tsv", "\n".join(lines) + "\n")

    gate = (base / "scripts/gate.sh").read_text(encoding="utf-8")
    start = gate.index('TSV="$HERE/')
    end = gate.index('D="$ROOT/docs/design"', start)
    gate = gate[:start] + '''ROOT="${1:-.}"
kind=$(bash "$HERE/../../.claude/scripts/kind-read.sh" "$ROOT" | sed -n 's/^KIND: //p')
case "$kind" in
  service|application|tool|generic) TSV="$HERE/$kind.tsv" ;;
  engine|library) TSV="$HERE/generic.tsv" ;;
  *) printf 'No software gate for project kind: %s\\n' "$kind" >&2; exit 1 ;;
esac
''' + gate[end:]
    emit(".studio/kind/gate.sh", gate)
    workflow = portable_paths((base / "prompts/orchestrator.md").read_text(encoding="utf-8"))
    workflow = workflow.replace("one builder", "the `builder`").replace("optional, installed by ai-init", "optional, provided by the project")
    rules = portable_paths((base / "rules.md").read_text(encoding="utf-8"))
    rules = rules.replace(
        "Each pack agent lists its files in a `writes:` frontmatter line. `ai-init`\n"
        "turns that list into the agent's only edit permissions, so a role cannot edit\n"
        "another role's file.",
        "Each installed role lists the files it may write in its prompt. A role may\n"
        "write only those paths under the current client's permissions.",
    )
    emit(".studio/kind/rules.md", rules)
    emit(".studio/kind/workflow.md",
         "# Software project workflow\n\nRead `.studio/kind/rules.md` for role scopes. "
         "Use the client's native subagent tools to dispatch the named roles. Pick the project's approved check "
         "before sending a build brief. Keep the architect and design reviewer independent, using separate models "
         "when the client exposes that choice.\n\n" + workflow)
    return agents, skills
