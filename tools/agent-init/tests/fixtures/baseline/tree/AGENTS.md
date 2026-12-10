# AGENTS.md: <NAME>

<!-- BEGIN opencode-routing (managed by agent-init/init-agents.sh: re-run it, do not edit this block) -->
## OpenCode agents (rule)

OpenCode is the only agent workflow for this repo. Agents live in `.opencode/agents/`, config in `opencode.json`.
`build`, `plan` and `general` are disabled, so the session starts in `orchestrator`. Other tools (Claude Code, Codex,
Cursor) do not edit this repo.

| Agent | Model | Mode | Does |
|---|---|---|---|
| `orchestrator` | `opencode-go/deepseek-v4.1-flash` | primary | Plans routing, runs checks, returns failures for repair. No repo edit. |
| `planner` | `opencode-go/deepseek-v4-pro` | subagent | Splits work into slices, writes briefs to `<BRIEFS>/`. Markdown only. |
| `reader` | `opencode-go/gpt-6-luna` | read-only | Facts with file:line. No edits, no shell. |
| `big-implementor` | `opencode-go/deepseek-v4.1-flash` | subagent | New files, large changes from a full brief. |
| `quick-editor` | `router/qwen38-35b-a3b-distill-windows` | subagent | Small edits, tests, review findings. |
| `fallback-implementor` | `opencode-go/minimax-m3` | subagent | First fallback when a builder fails. |
| `last-resort-fixup` | `opencode-go/kimi-k2.7-code` | subagent | Final builder; gets repeated narrowed briefs. |
| `code-reviewer` | `opencode-go/glm-5.3-flash` | read-only | Reviews every builder diff. |
| `committer` | `opencode-go/gpt-6-luna` | subagent | git add of named paths and git commit, only when the user asks. |

### Failure chain
- Large work: `big-implementor`, retry with the exact error, `fallback-implementor`, `last-resort-fixup`.
- Small work: `quick-editor`, retry, `big-implementor`, `fallback-implementor`, `last-resort-fixup`.
- Escalation moves to the next role and never changes a model. Failed applies, checks and model calls go back
  through the same path; every non-approved review goes back to the builder chain, then to the same reviewer.
- Report each escalation in one line: which role failed, the failure, the next role.

### Rules
- The model that wrote a change never reviews it.
- Verification runs in the orchestrator through `.opencode/scripts/check.sh`, the only build/test command any agent may run.
- Only builders delete files (`rm <path>`, no flags), and never the protected paths below. Builders cannot edit `.opencode/`, `opencode.json`, `AGENTS.md`, `.git/`, `.claude/`, `.codex/` or env files.
- Orchestrator shell is limited to `check.sh`, `health.sh` and read-only git. Redirects, pipes, `;`, `&&`, `$(...)`,
  backticks and `..` are denied.
- Briefs and `STATE.md` live in `<BRIEFS>/`, not in the repo.
- Commits happen only when the user asks, through `committer`, after `code-reviewer` returned APPROVED and the check passed.
<!-- END opencode-routing -->
