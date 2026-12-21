#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
target="$scratch/game project"
mkdir -p "$target/.codex"
git -C "$target" init -q
printf 'Local instructions\n' > "$target/AGENTS.md"
cp "$target/AGENTS.md" "$target/CLAUDE.md"
printf 'name: local-game\n' > "$target/project.yaml"
printf '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"local-check"}]}]}}\n' > "$target/.codex/hooks.json"

install() { python3 "$root/tools/studio-init/install.py" "$@"; }
printf 'Project-specific license text
' > "$scratch/project-license"
cp "$scratch/project-license" "$target/LICENSE"
install --dry-run "$target" > "$scratch/dry.log"
test ! -e "$target/.claude"
test ! -e "$target/.studio-backup"
install "$target" > "$scratch/first.log"

test -f "$target/.claude/skills/team-qa/SKILL.md"
test -f "$target/.agents/skills/team-qa/SKILL.md"
test -f "$target/.claude/agents/lead-programmer.md"
test -f "$target/.opencode/agents/lead-programmer.md"
test -f "$target/.codex/agents/lead-programmer.toml"
test ! -e "$target/tools/agent-init"
test ! -e "$target/docs/superpowers"
cmp "$scratch/project-license" "$target/LICENSE"
cmp "$root/LICENSE" "$target/.studio/licenses/agentic-dev-studio.txt"
test ! -e "$target/tests/test_plan_math_story_depth.py"
grep -q 'Local instructions' "$target/AGENTS.md"
grep -q 'Local instructions' "$target/CLAUDE.md"
grep -qx 'name: local-game' "$target/project.yaml"
grep -q 'local-check' "$target/.codex/hooks.json"
test -f "$target/.claude/settings.json"
test -f "$target/.opencode/plugins/studio-hooks.js"
grep -q 'PermissionRequest' "$target/.codex/hooks.json"
(
  cd "$target"
  bash .claude/statusline.sh --project-only > "$scratch/status.log"
  grep -q 'Minimal' "$scratch/status.log"
  bash .claude/scripts/write-guard.sh artifact 'production/qa/report.md' > "$scratch/artifact.log"
  grep -qx $'ARTIFACT\tproduction/qa/report.md\tmissing' "$scratch/artifact.log"
  bash .claude/hooks/validate-agent-artifact.sh --path 'production/qa/report.md' qa-lead > "$scratch/artifact-hook.log"
  grep -q 'not on disk: production/qa/report.md' "$scratch/artifact-hook.log"
)
test "$(find "$target/.studio-backup" -name AGENTS.md | wc -l | tr -d ' ')" = 1

install "$target" > "$scratch/rerun.log"
grep -q 'done: 0 added, 0 replaced' "$scratch/rerun.log"
printf 'Three-client install, dry run, local configuration, backup, and idempotence passed.\n'

# Generated instructions in src/ must not make an empty code root look grown.
mkdir -p "$target/prototypes/demo"
printf '<!doctype html><title>Demo</title>\n' > "$target/prototypes/demo/index.html"
bash "$target/.claude/scripts/one-shot-grow.sh" guard demo --root "$target" > "$scratch/grow.log" || :
grep -q $'^guard\troot\tpass\t' "$scratch/grow.log"
printf 'Empty code root remains eligible for one-shot grow.\n'

# A configured software project uses the same gate and native roles in all three clients.
bash "$target/.claude/scripts/kind-read.sh" "$target" > "$scratch/kind.log"
grep -qx 'SOURCE: default' "$scratch/kind.log"
grep -qx 'PACK: no' "$scratch/kind.log"
test -f "$target/.studio/kind/workflow.md"
test -f "$target/.studio/kind/gate.sh"
bash "$target/.claude/scripts/config-set.sh" --root "$target" project.kind service > "$scratch/set-kind.log"
grep -qx $'readback\tservice\tproject.yaml' "$scratch/set-kind.log"
grep -qx 'name: local-game' "$target/project.yaml"
bash "$target/.claude/scripts/kind-read.sh" "$target" > "$scratch/kind.log"
grep -qx 'KIND: service' "$scratch/kind.log"
grep -qx 'PACK: yes' "$scratch/kind.log"
test -f "$target/.claude/agents/architect.md"
test -f "$target/.opencode/agents/architect.md"
test -f "$target/.codex/agents/architect.toml"
test -f "$target/.agents/skills/api-failure-checklist/SKILL.md"
test -f "$target/.claude/skills/api-failure-checklist/SKILL.md"
grep -q "approved check command" "$target/.agents/skills/premise-check/SKILL.md"
bash "$target/.studio/kind/gate.sh" "$target" > "$scratch/gate.log"
grep -q 'api contract recorded' "$scratch/gate.log"
mkdir -p "$target/docs/design"
printf 'stage: Harden\nrigor: full\n' > "$target/docs/design/STATUS.md"
(
  cd "$target"
  test "$(bash .claude/statusline.sh --project-only)" = 'Harden · full'
)
printf 'Software roles and service gate passed.\n'

printf 'project:\n  kind: tool\n' > "$target/project.yaml"
for dir in .claude .agents; do
  test -f "$target/$dir/skills/tool-contract-checklist/SKILL.md"
  grep -q 'kind-read.sh' "$target/$dir/skills/start/SKILL.md"
done
printf 'stage: Design\nrigor: full\n' > "$target/docs/design/STATUS.md"
bash "$target/.studio/kind/gate.sh" "$target" > "$scratch/gate.log"
grep -E '^ARTIFACT: tool contract recorded.*required=true status=ABSENT' "$scratch/gate.log"
printf '# Tool contract\n' > "$target/docs/design/tool-contract.md"
bash "$target/.studio/kind/gate.sh" "$target" > "$scratch/gate.log"
grep -E '^ARTIFACT: tool contract recorded.*required=true status=PRESENT' "$scratch/gate.log"
printf 'Tool workflow and full-rigor gate passed.\n'

for kind in generic library engine; do
  bash "$target/.claude/scripts/config-set.sh" --root "$target" project.kind "$kind" >/dev/null
  bash "$target/.studio/kind/gate.sh" "$target" > "$scratch/$kind-gate.log"
done
cmp "$scratch/generic-gate.log" "$scratch/library-gate.log"
cmp "$scratch/generic-gate.log" "$scratch/engine-gate.log"
printf 'Libraries and engine projects use the shared software gate.\n'

printf '\nLocal workflow refinement.\n' >> "$target/.claude/skills/team-qa/SKILL.md"
install --refresh-skills "$target" > "$scratch/refresh.log"
grep -qx 'Local workflow refinement.' "$target/.claude/skills/team-qa/SKILL.md"
grep -qx 'Local workflow refinement.' "$target/.agents/skills/team-qa/SKILL.md"
grep -q 'done: 0 added, 1 replaced' "$scratch/refresh.log"
printf 'Local skill changes render without replacing the canonical skill.\n'
