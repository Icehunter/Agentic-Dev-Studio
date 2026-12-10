# agent-init

`init-agents.sh` writes an OpenCode agent setup (`.opencode/`, `opencode.json`, a managed `AGENTS.md` block) into a
target repo. `ai-init.zsh` defines the `ai-init` shell function that runs it.

This copy was taken from `hindsight/agent-init` (Gitea) on 2026-11-22 and now lives with the kind packs it installs.
The hindsight copy was left in place; the two diverge from here.

## Use

1. In `~/.config/zsh/functions.zsh`, replace the `export AI_INIT=...` line with
   `source /Volumes/Engineering/Icehunter/dev-studios/tools/agent-init/ai-init.zsh`.
2. In a target repo: `ai-init --kind service --check '<test command>'`.

`--studio-dir` defaults to `$DEV_STUDIOS`, else to this repo, so `--kind` works without it. Kinds and gates:
`.claude/docs/kinds.md`.

## Tests

`bash tools/agent-init/tests/<name>.sh` for `test-kind-args`, `test-kind-stage`, `test-kind-rerun`, `test-parity`,
`test-shell-escapes`, `test-e2e-real`. Each passes under bash 5 and `/bin/bash` 3.2.
`bash tests/test-parity.sh --capture` re-captures the no-`--kind` baseline after an intended change.
