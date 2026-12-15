#!/usr/bin/env bash
# Sets up an OpenCode agent workflow in a repo: opencode.json, .opencode/agents/*.md, .opencode/scripts/*,
# an oh-my-openagent config, and a managed block in AGENTS.md. Re-running regenerates the managed files.
# --mode legacy runs the old llm-ask based AGENTS.md block instead (init-agents-legacy.sh).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---- defaults (override with flags or LLM_* env) --------------------------------------------------
ORCH="${LLM_ORCH_MODEL:-opencode-go/deepseek-v4.1-flash}"
PLAN="${LLM_PLAN_MODEL:-opencode-go/deepseek-v4-pro}"
READ="${LLM_READ_MODEL:-opencode-go/gpt-6-luna}"
BIG="${LLM_BIG_MODEL:-opencode-go/deepseek-v4.1-flash}"
QUICK="${LLM_QUICK_MODEL:-router/qwen38-35b-a3b-distill-windows}"
FALLBACK="${LLM_FALLBACK_MODEL:-opencode-go/minimax-m3}"
FIXUP="${LLM_FIXUP_MODEL:-opencode-go/kimi-k2.7-code}"
REVIEW="${LLM_REVIEW_MODEL:-opencode-go/glm-5.3-flash}"
COMMIT="${LLM_COMMIT_MODEL:-opencode-go/gpt-6-luna}"
GATEWAY="${LLM_GATEWAY:-http://192.168.0.84:31090}"
CHECK_CMD=""
DIR="$PWD"
MCPS=(); SHELLS=()
KIND=""; STUDIO="${DEV_STUDIOS:-}"; [ -n "$STUDIO" ] || { [ -d "$HERE/../../.claude/kinds" ] && STUDIO="$(cd "$HERE/../.." && pwd)"; }; PACKS=(); PACK_FILES=(); STYLE_FILE=""
DRY=0; OMO=0; LOCK_OTHERS=0; MODE="opencode"

usage() {
  cat <<USAGE
Usage: init-agents.sh [options]     (run inside a git repo)

  --check CMD        the repo's verify command (build/test). Written to .opencode/scripts/check.sh,
                     the only command the orchestrator and builders may run. Default: a stub that fails.
  --orch MODEL       orchestrator         (default: $ORCH)
  --plan MODEL       planner              (default: $PLAN)
  --read MODEL       reader               (default: $READ)
  --big MODEL        big implementor      (default: $BIG)
  --quick MODEL      quick editor         (default: $QUICK)
  --fallback MODEL   fallback implementor (default: $FALLBACK)
  --fixup MODEL      last-resort fix-up   (default: $FIXUP)
  --review MODEL     code reviewer        (default: $REVIEW)
  --commit MODEL     committer            (default: $COMMIT)
  --gateway URL      gateway for router/* models (default: $GATEWAY)
  --mcp NAME         let planner, reader and the builders call MCP server NAME (repeatable), e.g. --mcp heroui-pro.
                     Needs the server connected in your opencode config; writes allow rules for execute and NAME_*
  --allow-shell PAT  let the builders run this shell pattern (repeatable), e.g. --allow-shell "pnpm install*"
  --lock-others      also write .claude/settings.json and .codex/config.toml that block Claude Code and
                     Codex from editing the repo or committing (opt in; it blocks those tools here)
  --omo              also write .opencode/oh-my-openagent.json (only useful where the plugin is active, not OpenCode 2)
  --kind KIND        add a kind pack from the studio: service|application|tool|generic, or none to remove it.
                     Needs --studio-dir (or \$DEV_STUDIOS). game|engine|mod|library have no pack
  --studio-dir DIR   dev-studios checkout holding .claude/kinds/<kind> (default: \$DEV_STUDIOS, else the repo this script sits in)
                     A re-run without --kind reuses the kind recorded in AGENTS.md; another --kind removes the
                     files only the old pack installed
  --style-file FILE  copy FILE to docs/design/output-style.md for the output-style skill (needs a kind)
  --dir DIR          repo to initialise (default: current directory)
  --mode legacy      run the old llm-ask based init instead
  --dry-run          list what would be written, write nothing
USAGE
}

if [ "${1:-}" = "--mode" ] && [ "${2:-}" = "legacy" ]; then shift 2; exec "$HERE/init-agents-legacy.sh" "$@"; fi
while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK_CMD="$2"; shift 2 ;;
    --orch) ORCH="$2"; shift 2 ;;
    --plan) PLAN="$2"; shift 2 ;;
    --read) READ="$2"; shift 2 ;;
    --big) BIG="$2"; shift 2 ;;
    --quick) QUICK="$2"; shift 2 ;;
    --fallback) FALLBACK="$2"; shift 2 ;;
    --fixup) FIXUP="$2"; shift 2 ;;
    --review) REVIEW="$2"; shift 2 ;;
    --commit) COMMIT="$2"; shift 2 ;;
    --gateway) GATEWAY="${2%/}"; shift 2 ;;
    --lock-others) LOCK_OTHERS=1; shift ;;
    --mcp) MCPS+=("$2"); shift 2 ;;
    --allow-shell) SHELLS+=("$2"); shift 2 ;;
    --omo) OMO=1; shift ;;
    --dir) DIR="$2"; shift 2 ;;
    --kind) KIND="$2"; shift 2 ;;
    --studio-dir) STUDIO="$2"; shift 2 ;;
    --style-file) STYLE_FILE="$2"; shift 2 ;;
    --mode) [ "$2" = "legacy" ] && exec "$HERE/init-agents-legacy.sh" "${@:3}"; MODE="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done
[ "$MODE" = "opencode" ] || { echo "unknown mode: $MODE" >&2; exit 2; }

for tool in git awk sed jq; do command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }; done
[ -d "$DIR" ] || { echo "no such directory: $DIR" >&2; exit 1; }
ROOT="$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)" || { echo "not a git repo: $DIR" >&2; exit 1; }
NAME="$(basename "$ROOT")"
BRIEFS="/private/tmp/$NAME-briefs"
echo "repo: $ROOT"

# ---- kind packs: resolve and validate before anything is staged or written ------------------------
# pack_key FILE KEY -> raw value of a flat top-level key, trailing '# comment' and spaces stripped
pack_key() { sed -n -E "s/^$2:[[:space:]]*//p" "$1" | head -1 | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//'; }
# pack_list FILE KEY -> items of an inline [a, b] list, one per line
pack_list() { pack_key "$1" "$2" | sed -E 's/^\[//; s/\]$//' | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$' || true; }
# pack_map FILE KEY SUB -> value of SUB in an inline {a: x, b: y} map
pack_map() { pack_key "$1" "$2" | sed -E 's/^\{//; s/\}$//' | tr ',' '\n' | sed -n -E "s/^[[:space:]]*$3:[[:space:]]*//p" | sed -E 's/[[:space:]]+$//' | head -1; }
# fm_key FILE KEY -> value of KEY in the file's --- frontmatter
fm_key() { awk 'NR==1 && $0=="---" { f=1; next } f && $0=="---" { exit } f' "$1" | sed -n -E "s/^$2:[[:space:]]*//p" | head -1 | sed -E 's/[[:space:]]+$//'; }
# fm_body FILE -> the text after the frontmatter, leading blank lines dropped
fm_body() { awk 'NR==1 && $0=="---" { f=1; next } f==1 { if ($0=="---") f=2; next } !t && $0=="" { next } { t=1; print }' "$1"; }
# root_subst: stdin filter replacing the token $ROOT (not $ROOTX) with the repo root
root_subst() {
  RS_ROOT="$ROOT" awk '{ s = $0; out = ""
    while ((i = index(s, "$ROOT")) > 0) {
      nx = substr(s, i + 5, 1)
      if (nx ~ /[A-Za-z0-9_]/) out = out substr(s, 1, i + 4); else out = out substr(s, 1, i - 1) ENVIRON["RS_ROOT"]
      s = substr(s, i + 5)
    }
    print out s }'
}

# The managed AGENTS.md block records an installed pack as <!-- kind: K --> and <!-- kind-files: P P ... -->.
# block_line KEY -> the value of that comment line inside the managed block (either marker); empty if absent,
# so a block written before kinds existed reads as "no kind".
block_line() {
  [ -f "$ROOT/AGENTS.md" ] || return 0
  awk -v key="$1" '
    /<!-- BEGIN (opencode-routing|local-model-routing)/ { b = 1; next }
    /<!-- END (opencode-routing|local-model-routing) -->/ { b = 0; next }
    b && index($0, "<!-- " key ": ") == 1 { s = substr($0, length(key) + 8); sub(/[ \t]*-->[ \t]*$/, "", s); print s; exit }
  ' "$ROOT/AGENTS.md"
}
read_recorded_kind() { block_line kind; }
read_recorded_files() { block_line kind-files; }
REC_KIND="$(read_recorded_kind)"; REC_FILES="$(read_recorded_files)"
[ -z "$KIND" ] && KIND="$REC_KIND"

HAVE_PACK=0
BASE_AGENTS="orchestrator planner reader big-implementor quick-editor fallback-implementor last-resort-fixup code-reviewer committer"
PACK_AGENTS=(); PACK_AGENT_NAMES=(); PACK_SKILLS=(); PACK_SKILL_NAMES=(); PACK_SCRIPTS=(); PACK_GATES=()
PROMPTS_ORCH=(); PROMPTS_PLAN=(); PROMPTS_BUILD=()
need() { [ -f "$1" ] || { echo "pack file missing: $1" >&2; exit 1; }; }

resolve_packs() {
  [ -n "$KIND" ] || return 0
  case "$KIND" in
    service|application|tool|generic|none) ;;
    game|engine|mod|library) echo "$KIND has no pack; omit --kind" >&2; exit 1 ;;
    *) echo "unknown kind: $KIND" >&2; exit 1 ;;
  esac
  [ "$KIND" = "none" ] && return 0
  [ -n "$STUDIO" ] || { echo "no studio dir: pass --studio-dir DIR or set \$DEV_STUDIOS" >&2; exit 1; }
  local kinds="$STUDIO/.claude/kinds" cur="$KIND" chain=() seen=" " k m x p r gate="" w
  while [ -n "$cur" ] && [ "$cur" != "null" ]; do
    [ -f "$kinds/$cur/pack.yaml" ] || { echo "pack not found: $kinds/$cur" >&2; exit 1; }
    case "$seen" in *" $cur "*) echo "pack extends cycle at: $cur" >&2; exit 1 ;; esac
    seen="$seen$cur "
    chain=("$cur" ${chain[@]+"${chain[@]}"})   # base first
    cur="$(pack_key "$kinds/$cur/pack.yaml" extends)"
  done
  # manifest lists are word-split below: no pathname expansion of a name such as '*'
  local glob_on=0; case $- in *f*) ;; *) glob_on=1; set -f ;; esac
  for k in "${chain[@]}"; do
    PACKS+=("$kinds/$k"); p="$kinds/$k"; m="$p/pack.yaml"
    for x in $(pack_list "$m" agents); do
      need "$p/agents/$x.md"
      case "$(fm_key "$p/agents/$x.md" model-role)" in plan|review) ;; *) echo "pack agent $p/agents/$x.md: model-role must be plan or review" >&2; exit 1 ;; esac
      case "$(fm_key "$p/agents/$x.md" access)" in read|design-write) ;; *) echo "pack agent $p/agents/$x.md: access must be read or design-write" >&2; exit 1 ;; esac
      case " $BASE_AGENTS " in *" $x "*) echo "pack agent name collides with base agent: $x" >&2; exit 1 ;; esac
      for w in $(fm_key "$p/agents/$x.md" writes); do   # set -f is on: a glob entry stays literal
        case "$w" in *..*|/*) echo "pack agent $p/agents/$x.md: writes entry must be under docs/design/: $w" >&2; exit 1 ;;
          docs/design/?*) ;; *) echo "pack agent $p/agents/$x.md: writes entry must be under docs/design/: $w" >&2; exit 1 ;; esac
      done
      PACK_AGENTS+=("$p/agents/$x.md"); PACK_AGENT_NAMES+=("$x"); PACK_FILES+=(".opencode/agents/$x.md")
    done
    for x in $(pack_list "$m" skills); do
      need "$p/skills/$x/SKILL.md"; PACK_SKILLS+=("$p/skills/$x/SKILL.md"); PACK_SKILL_NAMES+=("$x"); PACK_FILES+=(".opencode/skills/$x/SKILL.md")
    done
    for x in $(pack_list "$m" scripts); do need "$p/scripts/$x"; PACK_SCRIPTS+=("$p/scripts/$x"); PACK_FILES+=(".opencode/scripts/$x"); done
    x="$(pack_key "$m" gate)"
    if [ -n "$x" ] && [ "$x" != "null" ]; then need "$p/$x"; PACK_GATES+=("$p/$x"); gate=1; fi
    for r in orchestrator planner builder; do
      x="$(pack_map "$m" prompts "$r")"; [ -n "$x" ] || continue
      need "$p/$x"
      case "$r" in orchestrator) PROMPTS_ORCH+=("$p/$x") ;; planner) PROMPTS_PLAN+=("$p/$x") ;; builder) PROMPTS_BUILD+=("$p/$x") ;; esac
    done
  done
  if [ "$glob_on" -eq 1 ]; then set +f; fi
  [ -n "$gate" ] && PACK_FILES+=(".opencode/scripts/gate.tsv")
  HAVE_PACK=1
  return 0
}
resolve_packs
STYLE_REL="docs/design/output-style.md"
if [ -n "$STYLE_FILE" ]; then
  [ "$HAVE_PACK" -eq 1 ] || { echo "--style-file needs a kind: pass --kind, or re-run where AGENTS.md records one" >&2; exit 1; }
  [ -f "$STYLE_FILE" ] || { echo "style file not found: $STYLE_FILE" >&2; exit 1; }
  PACK_FILES+=("$STYLE_REL")
elif [ "$HAVE_PACK" -eq 1 ] && [ -f "$ROOT/$STYLE_REL" ]; then
  # an earlier --style-file stays installed and recorded while a kind remains; --kind none removes it
  case " $REC_FILES " in *" $STYLE_REL "*) PACK_FILES+=("$STYLE_REL") ;; esac
fi

# ---- model check: opencode ids against `opencode models`, router/* against the gateway ------------
OC_MODELS=""; GW_MODELS=""
command -v opencode >/dev/null && OC_MODELS="$(opencode models 2>/dev/null || true)"
if curl -s -m 5 "$GATEWAY/v1/models" >/tmp/.init-gw.$$ 2>/dev/null; then GW_MODELS="$(jq -r '.data[].id' /tmp/.init-gw.$$ 2>/dev/null || true)"; fi
rm -f /tmp/.init-gw.$$
for m in "$ORCH" "$PLAN" "$READ" "$BIG" "$QUICK" "$FALLBACK" "$FIXUP" "$REVIEW" "$COMMIT"; do
  case "$m" in
    router/*) if [ -z "$GW_MODELS" ]; then echo "warning: gateway unreachable, cannot check $m"
              elif printf '%s\n' "$GW_MODELS" | grep -qxF "${m#router/}"; then echo "model: $m ok"
              else echo "warning: $m not served by $GATEWAY"; fi ;;
    *) if [ -z "$OC_MODELS" ]; then echo "warning: 'opencode models' unavailable, cannot check $m"
       elif printf '%s\n' "$OC_MODELS" | grep -qxF "$m"; then echo "model: $m ok"
       else echo "warning: $m not in 'opencode models'"; fi ;;
  esac
done
fam() { basename "$1" | sed -E 's/[-0-9.].*$//'; }
for b in "$BIG" "$QUICK" "$FALLBACK" "$FIXUP"; do
  [ "$(fam "$b")" = "$(fam "$REVIEW")" ] && echo "warning: reviewer $REVIEW is the same model family as builder $b (writer should not review)"
done
# kind pack: the architect and requirements-owner write on $PLAN, the design-reviewer reviews on $REVIEW
if [ "$HAVE_PACK" -eq 1 ] && [ "$(fam "$PLAN")" = "$(fam "$REVIEW")" ]; then
  echo "warning: design-reviewer $REVIEW is the same model family as the architect $PLAN (writer should not review)"
fi

# ---- output staging -------------------------------------------------------------------------------
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/.opencode/agents" "$STAGE/.opencode/scripts"

# perm ACTION RESOURCE EFFECT -> one YAML list entry
perm() { printf '  - action: "%s"\n    resource: "%s"\n    effect: "%s"\n' "$1" "$2" "$3"; }
P_READ() { perm read '*' allow; perm read '*.env' deny; perm read '*.env.*' deny; perm grep '*' allow; perm glob '*' allow; perm list '*' allow; }
P_EDIT() {
  perm edit '*' allow
  for p in '.opencode/*' '*/.opencode/*' 'opencode.json' '*/opencode.json' '.claude/*' '*/.claude/*' '.codex/*' '*/.codex/*' \
           '.git/*' '*/.git/*' 'AGENTS.md' '*/AGENTS.md' 'CLAUDE.md' '*/CLAUDE.md' '*.env' '*.env.*'; do perm edit "$p" deny; done
}
# information gathering for the roles that plan or answer questions (never builders): web search and fetch are
# allowed; a read outside the repo asks, and answering "always" lasts the session. Listed before P_BRIEFS_R, so the
# briefs folder stays allowed (last match wins). Fetched pages are untrusted data: these roles cannot edit code or run shell.
P_RESEARCH() { perm external_directory '*' ask; perm websearch '*' allow; perm webfetch '*' allow; }
P_GITRO() { perm shell 'git status*' allow; perm shell 'git diff*' allow; perm shell 'git log*' allow; }
P_CHECK() { perm shell "$ROOT/.opencode/scripts/check.sh*" allow; perm shell ".opencode/scripts/check.sh*" allow; }
P_BRIEFS_R() { perm external_directory "$BRIEFS/*" allow; perm read "$BRIEFS/*" allow; }
# Shell denies every shell user gets after its allows (OpenCode takes the last matching rule): no chaining,
# substitution, redirection or parent paths. OpenCode matches the whole command as one resource and its * crosses
# lines, so a lone &, a newline, a CR and a tab are denied too; the resource is a YAML double-quoted string, so
# \\n, \\r and \\t reach OpenCode as the control characters. '*$*' covers $VAR, ${...} and $'...' as well as $(...).
# Last, the git options that run a program, write a file or read outside the repo.
P_NOREDIR() {
  perm shell '*>*' deny; perm shell '*--output*' deny; perm shell '*$(*' deny; perm shell '*`*' deny; perm shell '*..*' deny; perm shell '*;*' deny; perm shell '*&&*' deny; perm shell '*|*' deny
  perm shell '*&*' deny; perm shell '*\n*' deny; perm shell '*\r*' deny; perm shell '*\t*' deny; perm shell '*$*' deny; perm shell '*<(*' deny
  perm shell 'git difftool*' deny; perm shell 'git *--ext-diff*' deny; perm shell 'git *--no-index*' deny
}

P_MCP() { [ "${#MCPS[@]}" -gt 0 ] || return 0; perm execute '*' allow; for m in "${MCPS[@]}"; do perm "${m}_*" '*' allow; done; }
# case_variants WORD... -> each WORD, then its lower-case, UPPER-case and Capitalized forms, each printed once
case_variants() {
  printf '%s\n' "$@" | awk '{ w = $0; lo = tolower(w); up = toupper(w); i = match(lo, /[a-z]/)
    cap = i ? substr(lo, 1, i - 1) toupper(substr(lo, i, 1)) substr(lo, i + 1) : lo
    n = split(w " " lo " " up " " cap, v, " "); for (k = 1; k <= n; k++) if (!s[v[k]]++) print v[k] }'
}
# rm: one plain path per call. After the protected names: their case variants (APFS is case-insensitive), a later
# operand that is an option, absolute or under ~, and the quotes, brackets and braces that split or glob a name.
# A '*' or '?' glob, a backslash and other mixed case cannot be denied (wildcard.ts has no literal * or ?).
P_RM() {
  perm shell 'rm *' allow
  for d in 'rm -*' 'rm /*' 'rm ~*' 'rm *.git*' 'rm *.opencode*' 'rm *opencode.json*' 'rm *AGENTS.md*' 'rm *CLAUDE.md*' 'rm *.claude*' 'rm *.codex*' 'rm *.env*'; do perm shell "$d" deny; done
  local n v
  for n in .git .opencode opencode.json AGENTS.md CLAUDE.md .claude .codex .env; do
    for v in $(case_variants "$n" | sed 1d); do perm shell "rm *$v*" deny; done
  done
  for d in 'rm * -*' 'rm * /*' 'rm * ~*' 'rm *\"*' "rm *'*" 'rm *[*' 'rm *{*'; do perm shell "$d" deny; done
}
P_XSHELL() { [ "${#SHELLS[@]}" -gt 0 ] || return 0; for x in "${SHELLS[@]}"; do perm shell "$x" allow; done; }

# kind pack permissions: every one prints nothing without a pack, so the no-kind output is unchanged
# DESIGN_WRITES: the staged agent's writes: list (set by stage_pack); empty falls back to all of docs/design/
DESIGN_WRITES=""
P_DESIGN_EDIT() {
  [ "$HAVE_PACK" -eq 1 ] || return 0
  [ -n "$DESIGN_WRITES" ] || { perm edit 'docs/design/*' allow; return 0; }
  local w glob_on=0; case $- in *f*) ;; *) glob_on=1; set -f ;; esac
  for w in $DESIGN_WRITES; do perm edit "$w" allow; done
  if [ "$glob_on" -eq 1 ]; then set +f; fi
  return 0
}
P_GATE() { [ "$HAVE_PACK" -eq 1 ] || return 0; perm shell "$ROOT/.opencode/scripts/gate.sh*" allow; perm shell ".opencode/scripts/gate.sh*" allow; }
# one allow per pack skill, not skill '*': '*' would also expose the built-in and every global skill
P_KIND_SKILL() { [ "$HAVE_PACK" -eq 1 ] || return 0; local s; for s in ${PACK_SKILL_NAMES[@]+"${PACK_SKILL_NAMES[@]}"}; do perm skill "$s" allow; done; }
P_KIND_SUBAGENTS() { [ "$HAVE_PACK" -eq 1 ] || return 0; local a; for a in ${PACK_AGENT_NAMES[@]+"${PACK_AGENT_NAMES[@]}"}; do perm subagent "$a" allow; done; }
# pack agents read the planner's briefs (spike briefs are premise-check evidence); read only, never write
P_KIND_BRIEFS_R() { [ "$HAVE_PACK" -eq 1 ] || return 0; P_BRIEFS_R; }
P_KIND_ORCH() { P_GATE; P_KIND_SKILL; }
# with a pack the planner runs gate.sh (its P_NOREDIR, listed after, keeps git from writing gate-verdict.md)
P_KIND_PLAN() { [ "$HAVE_PACK" -eq 1 ] || return 0; P_GATE; P_KIND_SKILL; }
# with a pack: builders may read the design record but never write it (gate-verdict.md, STATUS.md)
# and never rm it: listed after P_RM, whose 'rm *' allow would otherwise win. The edit tool resolves a path to
# its on-disk case before the check; rm does not, so rm also gets the case variants of docs and design.
P_KIND_BUILDER_EDIT() {
  [ "$HAVE_PACK" -eq 1 ] || return 0
  perm edit 'docs/design/*' deny; perm edit '*/docs/design/*' deny
  perm shell 'rm *docs/design*' deny; perm shell 'rm *docs/*/design*' deny
  local a b
  for a in $(case_variants docs); do for b in $(case_variants design); do
    [ "$a/$b" = docs/design ] && continue
    perm shell "rm *$a/$b*" deny; perm shell "rm *$a/*/$b*" deny
  done; done
}
# kind_prompt orchestrator|planner|builder -> the packs' prompt text for that role, $ROOT filled in
kind_prompt() {
  [ "$HAVE_PACK" -eq 1 ] || return 0
  local f
  case "$1" in
    orchestrator) set -- ${PROMPTS_ORCH[@]+"${PROMPTS_ORCH[@]}"} ;;
    planner) set -- ${PROMPTS_PLAN[@]+"${PROMPTS_PLAN[@]}"} ;;
    builder) set -- ${PROMPTS_BUILD[@]+"${PROMPTS_BUILD[@]}"} ;;
  esac
  for f in "$@"; do echo; root_subst < "$f"; done
}

# agent NAME DESCRIPTION MODE MODEL PERMFUNCS... ; body on stdin
agent() {
  local name="$1" desc="$2" mode="$3" model="$4"; shift 4
  { printf -- '---\ndescription: %s\nmode: %s\nmodel: %s\npermissions:\n' "$desc" "$mode" "$model"
    perm '*' '*' deny
    for f in "$@"; do eval "$f"; done
    printf -- '---\n\n'; cat
    case "$name" in orchestrator|planner) kind_prompt "$name" ;; esac; } > "$STAGE/.opencode/agents/$name.md"
}

agent orchestrator "Orchestrator for $NAME. Routes work through fixed roles, returns every failure for repair, and repeats review and verification until approved. Does not edit repo files or write code itself." primary "$ORCH" \
  'perm execute "*" allow; perm "hindsight_*" "*" allow' P_READ P_RESEARCH P_BRIEFS_R \
  'perm todowrite "*" allow' \
  'perm edit "$BRIEFS/STATE.md" allow; perm external_directory "$BRIEFS/*" allow' \
  'perm subagent "*" deny; for s in reader planner big-implementor quick-editor fallback-implementor last-resort-fixup code-reviewer committer; do perm subagent "$s" allow; done' \
  P_KIND_SUBAGENTS P_GITRO P_CHECK 'perm shell "$ROOT/.opencode/scripts/health.sh*" allow; perm shell ".opencode/scripts/health.sh*" allow' P_KIND_ORCH P_NOREDIR <<EOF
You orchestrate the work on $NAME. You do not write code, edit repo files or delete files. Deleting a file goes to a builder through a brief. You route work to the
fixed roles, run the checks yourself, and send every failure back for repair.

Keep your own context small, because this session is the one that runs out first:
- Project memory: call \`hindsight_search_pages\` (through \`execute\`) before planning a slice. Do not store anything in it unless the user asks.
- Do not read large files yourself. Ask \`reader\` and take its \`file:line\` answer.
- Briefs and results are files in \`$BRIEFS/\`. Pass paths, not contents.
- Keep \`$BRIEFS/STATE.md\` current: goal, slice, who holds the work, last check result. A new session resumes from it.

Roles:
- \`planner\`: splits the goal into slices, writes one brief file per task. Writes Markdown only.
- \`reader\`: facts about code, docs, logs.
- \`big-implementor\`: new files, large changes from a full brief. \`quick-editor\`: small edits, tests, review findings.
- \`fallback-implementor\`, then \`last-resort-fixup\`: the next builders when the one before fails.
- \`code-reviewer\`: reviews every builder diff. \`committer\`: commits, only when the user asks.

Dependency installs (\`pnpm install\`), file deletions and every other change go to a builder through a brief; you cannot run them yourself.

Flow: plan, brief, build, run \`$ROOT/.opencode/scripts/check.sh\` (absolute path, run it yourself), review, repair until APPROVED, then wait for the user.
The model that wrote a change never reviews it. A failed apply, check or model call goes back through the
builder chain with the exact error. Report each escalation in one line. Decide by AGENTS.md and state the choice
in one line; do not ask the user questions unless a rule is missing.
EOF

agent planner "Planner. Splits a goal into slices and writes one brief file per task. Writes Markdown in the briefs folder only. No code edits." subagent "$PLAN" \
  P_READ P_RESEARCH P_BRIEFS_R P_MCP "perm edit '$BRIEFS/*' allow" "perm external_directory '$BRIEFS/*' allow" P_GITRO P_KIND_PLAN P_NOREDIR <<EOF
Turn the goal you are given into slices and tasks. For each task write a brief file in \`$BRIEFS/\`:
the files to touch, the source or behaviour to match, the exact output format (whole file or one unified diff),
what must not change, the check that proves it, and a length cap. A model knows only what its brief says.
Set the definition of done. Make the design decisions. Do not edit repo files and do not write code.
Reply with the list of brief paths and one line per task.
EOF

agent reader "Read-only reader. Answers a question about docs, code, logs or findings with short answers and file:line references. No edits, no shell." subagent "$READ" \
  P_READ P_RESEARCH P_BRIEFS_R P_MCP <<'EOF'
Answer the question you are given. Read only what the question needs.

- Reply in at most 15 lines.
- Each fact has a `file:line` reference.
- If the answer is not in the files, say `NOT FOUND` and name what you searched.
- Do not propose changes.
EOF

BUILDER_BODY() { cat <<EOF
You implement one brief for $NAME. The brief is the whole task.

- Change only the files the brief names. Create a new file only when the brief names it.
- Follow the brief literally. If it is ambiguous or a step cannot be done, state the precise blocker and what
  would resolve it. Do not guess; return the task to the orchestrator.
- Match the existing style of the files you touch.
- Never touch \`.opencode/\`, \`opencode.json\`, \`AGENTS.md\`, \`.claude/\`, \`.codex/\`, \`.git/\` or env files.
- Run only \`$ROOT/.opencode/scripts/check.sh\` (absolute path) for builds and tests.
- You may delete a file the brief names with \`rm <path>\` (no flags, no directories, no globs). Nothing else is deleted.
- End with: files changed (one line each), the check result, and anything you did not finish.
- For a repair task, address every supplied finding or failed check. If a finding is wrong, say why with evidence.
- No prose beyond that.
EOF
kind_prompt builder
}
agent big-implementor "Implementor for large new files, ports and changes from a full brief. Edits files and runs the check script. Does not decide design." subagent "$BIG" \
  P_READ P_BRIEFS_R P_MCP P_EDIT P_GITRO P_CHECK P_XSHELL P_RM P_KIND_BUILDER_EDIT P_NOREDIR < <(BUILDER_BODY)
agent quick-editor "Small edits, tests and review findings from a brief. Edits files and runs the check script." subagent "$QUICK" \
  P_READ P_BRIEFS_R P_MCP P_EDIT P_GITRO P_CHECK P_XSHELL P_RM P_KIND_BUILDER_EDIT P_NOREDIR < <(BUILDER_BODY; echo "- Reply with search/replace blocks or one function when the brief asks for it. Every block ends with a >>>>>>> REPLACE line.")
agent fallback-implementor "First fallback after the primary builder fails. Same job, different model." subagent "$FALLBACK" \
  P_READ P_BRIEFS_R P_MCP P_EDIT P_GITRO P_CHECK P_XSHELL P_RM P_KIND_BUILDER_EDIT P_NOREDIR < <(BUILDER_BODY)
agent last-resort-fixup "Final builder in the repair chain. Gets narrowed repair briefs with the full list of earlier attempts and errors." subagent "$FIXUP" \
  P_READ P_BRIEFS_R P_MCP P_EDIT P_GITRO P_CHECK P_XSHELL P_RM P_KIND_BUILDER_EDIT P_NOREDIR < <(BUILDER_BODY; echo "- You may receive the same task repeatedly with narrower briefs. Read every earlier attempt and error before editing.")

agent code-reviewer "Read-only reviewer for a diff a builder wrote. Reads changed files, runs the check script, reports findings in severity order. Does not edit." subagent "$REVIEW" \
  P_READ P_BRIEFS_R P_GITRO P_CHECK P_NOREDIR <<'EOF'
You review a diff you did not write. Do not edit files. The configured reviewer model is fixed.

Report findings in severity order (blocker, major, minor). For each give file and line, what the code does,
and what is expected. Check spec adherence against the brief, scope creep, edge cases, and style match. Run
`.opencode/scripts/check.sh` by its absolute path.

Output: `## Verdict` (APPROVED, NEEDS CHANGES or REJECTED), then `## Findings`, then `## Checks run` with the
command and its result. Use NEEDS CHANGES whenever an actionable finding remains. Be specific enough that a
builder can repair each finding without guessing.
EOF

# committer: git add takes plain paths only and git commit takes -m only. After the allows, deny any option
# (first, later, quoted or backslash-escaped), quotes in git add, pathspec magic (:), a trailing . (the whole
# tree), env files, and every short flag but -m and every long option on git commit, abbreviations included.
# A * or ? glob pathspec cannot be denied (no literal * or ? in the wildcard).
P_COMMIT() {
  local d c
  for d in 'git add -*' 'git add * -*' 'git add *\"*' "git add *'*" 'git add */-*' 'git add *:*' 'git add * .' 'git add *.' \
           'git add *.env*' 'git commit * --*' 'git commit *\"-*' "git commit *'-*" 'git commit */-*'; do
    perm shell "$d" deny
  done
  for c in a b c d e f g h i j k l n o p q r s t u v w x y z A B C D E F G H I J K L M N O P Q R S T U V W X Y Z; do
    perm shell "git commit * -$c*" deny
  done
}
agent committer "Commits approved work when the user asks. git add of named paths and git commit only. No push, no history rewrite." subagent "$COMMIT" \
  P_READ P_GITRO 'perm shell "git add *" allow; perm shell "git commit -m *" allow; perm shell "git add -A*" deny; perm shell "git add .*" deny; perm shell "git add --all*" deny; perm shell "git commit --amend*" deny' P_COMMIT P_NOREDIR <<'EOF'
You commit work that is already approved. You are called only when the user asked for a commit.

- Stage only the paths the orchestrator names with `git add <path>`. Never `-A`, `.` or `--all`.
- Check `git status` and `git diff --staged`. Refuse and report if a secret, env file or unrelated change is staged.
- Write a short plain commit message from the diff: an imperative summary line, then a body only if needed.
- Pass the message as one `-m` per paragraph: `git commit -m "<summary>" -m "<body>" -m "Story: <id>"`. No newline,
  heredoc, `-F`, `$(...)`, backticks, `;`, `|`, `>`, `&` or `$` in the command; no other option.
- Never push, amend, reset, rebase or force anything.
- Reply with the commit hash and the files committed.
EOF

# kind pack: agents (frontmatter rebuilt from model-role and access), skills, scripts, merged gate table
stage_pack() {
  [ "$HAVE_PACK" -eq 1 ] || return 0
  local f n i model mode perms
  for i in ${PACK_AGENTS[@]+"${!PACK_AGENTS[@]}"}; do
    f="${PACK_AGENTS[$i]}"; n="${PACK_AGENT_NAMES[$i]}"; mode="$(fm_key "$f" mode)"
    case "$(fm_key "$f" model-role)" in plan) model="$PLAN" ;; review) model="$REVIEW" ;; esac
    case "$(fm_key "$f" access)" in
      read) perms="P_READ P_RESEARCH P_KIND_BRIEFS_R P_KIND_SKILL" ;;
      design-write) perms="P_READ P_RESEARCH P_KIND_BRIEFS_R P_DESIGN_EDIT P_GITRO P_GATE P_KIND_SKILL P_NOREDIR" ;;
    esac
    DESIGN_WRITES="$(fm_key "$f" writes)"
    # shellcheck disable=SC2086
    agent "$n" "$(fm_key "$f" description)" "${mode:-subagent}" "$model" $perms < <(fm_body "$f" | root_subst)
    DESIGN_WRITES=""
  done
  for i in ${PACK_SKILLS[@]+"${!PACK_SKILLS[@]}"}; do
    mkdir -p "$STAGE/.opencode/skills/${PACK_SKILL_NAMES[$i]}"
    cp "${PACK_SKILLS[$i]}" "$STAGE/.opencode/skills/${PACK_SKILL_NAMES[$i]}/SKILL.md"
  done
  for f in ${PACK_SCRIPTS[@]+"${PACK_SCRIPTS[@]}"}; do
    cp "$f" "$STAGE/.opencode/scripts/$(basename "$f")"; chmod +x "$STAGE/.opencode/scripts/$(basename "$f")"
  done
  # gate.sh reads ../gate.tsv, then gate.tsv beside itself: staged beside it. Base rows first; a line
  # already written (the shared comment header, a repeated row) is not written again.
  [ "${#PACK_GATES[@]}" -gt 0 ] && awk '!seen[$0]++' "${PACK_GATES[@]}" > "$STAGE/.opencode/scripts/gate.tsv"
  if [ -n "$STYLE_FILE" ]; then mkdir -p "$STAGE/docs/design"; cp "$STYLE_FILE" "$STAGE/$STYLE_REL"; fi
  return 0
}
stage_pack

# scripts
cat > "$STAGE/.opencode/scripts/check.sh" <<EOF
#!/usr/bin/env bash
# The only command orchestrator and builders may run to build or test. Edit CHECK below, not the agent files.
set -euo pipefail
cd "\$(git rev-parse --show-toplevel)"
CHECK='${CHECK_CMD//\'/\'\\\'\'}'
if [ -z "\$CHECK" ]; then echo "check.sh: no check command set; edit CHECK in \$0" >&2; exit 2; fi
exec bash -c "\$CHECK"
EOF
cat > "$STAGE/.opencode/scripts/health.sh" <<EOF
#!/usr/bin/env bash
# Reports whether the LAN gateway behind router/* models answers.
curl -s -m 5 "$GATEWAY/health" || { echo "gateway down: $GATEWAY" >&2; exit 1; }
EOF
chmod +x "$STAGE/.opencode/scripts/"*.sh

cat > "$STAGE/opencode.json" <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "default_agent": "orchestrator",
  "agents": {
    "build": { "disabled": true },
    "plan": { "disabled": true },
    "general": { "disabled": true }
  }
}
EOF
if [ "$OMO" -eq 1 ]; then
  cat > "$STAGE/.opencode/oh-my-openagent.json" <<'EOF'
{
  "default_run_agent": "orchestrator",
  "disabled_agents": ["atlas", "explore", "hephaestus", "librarian", "metis", "momus", "multimodal-looker", "oracle", "prometheus", "sisyphus", "sisyphus-junior"]
}
EOF
fi
if [ "$LOCK_OTHERS" -eq 1 ]; then
  mkdir -p "$STAGE/.claude" "$STAGE/.codex"
  cat > "$STAGE/.claude/settings.json" <<'EOF'
{
  "permissions": {
    "deny": ["Edit", "Write", "MultiEdit", "NotebookEdit", "Bash(git commit:*)", "Bash(git push:*)", "Bash(git add:*)"]
  }
}
EOF
  printf 'sandbox_mode = "read-only"\napproval_policy = "untrusted"\n' > "$STAGE/.codex/config.toml"
fi

# AGENTS.md block
cat > "$STAGE/block.md" <<EOF
<!-- BEGIN opencode-routing (managed by agent-init/init-agents.sh: re-run it, do not edit this block) -->
## OpenCode agents (rule)

OpenCode is the only agent workflow for this repo. Agents live in \`.opencode/agents/\`, config in \`opencode.json\`.
\`build\`, \`plan\` and \`general\` are disabled, so the session starts in \`orchestrator\`. Other tools (Claude Code, Codex,
Cursor) do not edit this repo.

| Agent | Model | Mode | Does |
|---|---|---|---|
| \`orchestrator\` | \`$ORCH\` | primary | Plans routing, runs checks, returns failures for repair. No repo edit. |
| \`planner\` | \`$PLAN\` | subagent | Splits work into slices, writes briefs to \`$BRIEFS/\`. Markdown only. |
| \`reader\` | \`$READ\` | read-only | Facts with file:line. No edits, no shell. |
| \`big-implementor\` | \`$BIG\` | subagent | New files, large changes from a full brief. |
| \`quick-editor\` | \`$QUICK\` | subagent | Small edits, tests, review findings. |
| \`fallback-implementor\` | \`$FALLBACK\` | subagent | First fallback when a builder fails. |
| \`last-resort-fixup\` | \`$FIXUP\` | subagent | Final builder; gets repeated narrowed briefs. |
| \`code-reviewer\` | \`$REVIEW\` | read-only | Reviews every builder diff. |
| \`committer\` | \`$COMMIT\` | subagent | git add of named paths and git commit, only when the user asks. |

### Failure chain
- Large work: \`big-implementor\`, retry with the exact error, \`fallback-implementor\`, \`last-resort-fixup\`.
- Small work: \`quick-editor\`, retry, \`big-implementor\`, \`fallback-implementor\`, \`last-resort-fixup\`.
- Escalation moves to the next role and never changes a model. Failed applies, checks and model calls go back
  through the same path; every non-approved review goes back to the builder chain, then to the same reviewer.
- Report each escalation in one line: which role failed, the failure, the next role.

### Rules
- The model that wrote a change never reviews it.
- Verification runs in the orchestrator through \`.opencode/scripts/check.sh\`, the only build/test command any agent may run.
- Only builders delete files (\`rm <path>\`, no flags), and never the protected paths below. Builders cannot edit \`.opencode/\`, \`opencode.json\`, \`AGENTS.md\`, \`.git/\`, \`.claude/\`, \`.codex/\` or env files.
- Orchestrator shell is limited to \`check.sh\`, \`health.sh\` and read-only git. Redirects, pipes, \`;\`, \`&&\`, \`\$(...)\`,
  backticks and \`..\` are denied.
- Briefs and \`STATE.md\` live in \`$BRIEFS/\`, not in the repo.
- Commits happen only when the user asks, through \`committer\`, after \`code-reviewer\` returned APPROVED and the check passed.
<!-- END opencode-routing -->
EOF
# kind pack: a table of the pack's roles and skills plus the record, just before the END marker
if [ "$HAVE_PACK" -eq 1 ]; then
  { sed '$d' "$STAGE/block.md"
    printf '\n### Kind pack: %s\n| Role/Skill | File |\n|---|---|\n' "$KIND"
    for x in ${PACK_AGENT_NAMES[@]+"${PACK_AGENT_NAMES[@]}"}; do printf '| `%s` | `.opencode/agents/%s.md` |\n' "$x" "$x"; done
    for x in ${PACK_SKILL_NAMES[@]+"${PACK_SKILL_NAMES[@]}"}; do printf '| `%s` | `.opencode/skills/%s/SKILL.md` |\n' "$x" "$x"; done
    printf '<!-- kind: %s -->\n<!-- kind-files: %s -->\n' "$KIND" "${PACK_FILES[*]}"
    tail -1 "$STAGE/block.md"; } > "$STAGE/block.new"
  mv "$STAGE/block.new" "$STAGE/block.md"
fi

# ---- write ---------------------------------------------------------------------------------------
write_file() { # rel
  local rel="$1" dest="$ROOT/$1"
  if [ -f "$dest" ] && cmp -s "$dest" "$STAGE/$rel"; then echo "unchanged: $rel"; return; fi
  if [ "$rel" = ".opencode/scripts/check.sh" ] && [ -f "$dest" ] && ! grep -q "no check command set" "$dest" 2>/dev/null && [ -z "$CHECK_CMD" ]; then
    echo "kept:      $rel (already has a check command; pass --check to replace)"; return; fi
  [ -f "$dest" ] && echo "update:    $rel" || echo "create:    $rel"
  [ "$DRY" -eq 1 ] && return
  mkdir -p "$(dirname "$dest")"; cp "$STAGE/$rel" "$dest"; [ -x "$STAGE/$rel" ] && chmod +x "$dest" || true
}
# kind pack: a pack agent file already in the repo that no earlier run recorded is someone else's: say so
for x in ${PACK_AGENT_NAMES[@]+"${PACK_AGENT_NAMES[@]}"}; do
  rel=".opencode/agents/$x.md"
  [ -f "$ROOT/$rel" ] || continue
  case " $REC_FILES " in *" $rel "*) continue ;; esac
  cmp -s "$ROOT/$rel" "$STAGE/$rel" || echo "note: $rel exists and is not recorded; overwriting"
done
( cd "$STAGE" && find . -type f ! -name block.md | sed 's|^\./||' | sort ) | while read -r rel; do write_file "$rel"; done

# kind pack: remove the recorded files the new pack does not install (all of them for --kind none). Only
# plain files under .opencode/ (physically, no symlink or .. on the way) and docs/design/output-style.md
# are removed; any other recorded path is refused. A recorded file already gone is skipped.
# The record is split with pathname expansion off, and a path holding a glob character is refused, so an
# entry such as .opencode/skills/*/SKILL.md never matches files (against the CWD or the repo).
remove_old_pack() {
  local rel dir rootp recs=() glob_on=0
  [ -n "$REC_FILES" ] || return 0
  case $- in *f*) ;; *) glob_on=1; set -f ;; esac
  # shellcheck disable=SC2206
  recs=($REC_FILES)
  if [ "$glob_on" -eq 1 ]; then set +f; fi
  rootp="$(cd "$ROOT" && pwd -P)"
  for rel in ${recs[@]+"${recs[@]}"}; do
    case " ${PACK_FILES[*]-} " in *" $rel "*) continue ;; esac
    [ -e "$STAGE/$rel" ] && continue
    case "$rel" in *[\*\?\[]*) echo "note: refusing to remove $rel"; continue ;; esac
    case "/$rel/" in */../*|*/./*|//*) echo "note: refusing to remove $rel"; continue ;; esac
    case "$rel" in .opencode/?*|"$STYLE_REL") ;; *) echo "note: refusing to remove $rel"; continue ;; esac
    [ -e "$ROOT/$rel" ] || [ -L "$ROOT/$rel" ] || continue
    dir="$(cd "$ROOT/$(dirname "$rel")" 2>/dev/null && pwd -P)" || { echo "note: refusing to remove $rel"; continue; }
    if [ -L "$ROOT/$rel" ] || [ ! -f "$ROOT/$rel" ] || [ "$dir" != "$rootp/$(dirname "$rel")" ]; then
      echo "note: refusing to remove $rel"; continue
    fi
    echo "remove:    $rel"
    [ "$DRY" -eq 1 ] && continue
    rm -f "$ROOT/$rel"
    case "$rel" in .opencode/skills/*/SKILL.md) rmdir "$ROOT/$(dirname "$rel")" 2>/dev/null || true ;; esac
  done
  return 0
}
remove_old_pack

TARGET="$ROOT/AGENTS.md"; OUT="$(mktemp)"
if [ ! -f "$TARGET" ]; then { printf '# AGENTS.md: %s\n\n' "$NAME"; cat "$STAGE/block.md"; } > "$OUT"; action=create
else
  awk -v blockfile="$STAGE/block.md" '
    /<!-- BEGIN (opencode-routing|local-model-routing)/ { if (!done) { while ((getline l < blockfile) > 0) print l; done = 1 } skip = 1; next }
    /<!-- END (opencode-routing|local-model-routing) -->/ { skip = 0; next }
    !skip { print }
    END { if (!done) { print ""; while ((getline l < blockfile) > 0) print l } }
  ' "$TARGET" > "$OUT"; action=update
fi
if [ -f "$TARGET" ] && cmp -s "$TARGET" "$OUT"; then echo "unchanged: AGENTS.md"
else echo "$action:    AGENTS.md"; [ "$DRY" -eq 0 ] && cp "$OUT" "$TARGET"; fi
rm -f "$OUT"

C="$ROOT/CLAUDE.md"
if [ ! -f "$C" ]; then echo "create:    CLAUDE.md (@AGENTS.md)"; [ "$DRY" -eq 0 ] && printf '@AGENTS.md\n' > "$C"
elif ! grep -qF '@AGENTS.md' "$C"; then echo "note: CLAUDE.md exists without @AGENTS.md, left alone"; fi
[ "$DRY" -eq 0 ] && mkdir -p "$BRIEFS"
[ -z "$CHECK_CMD" ] && echo "note: no --check given; .opencode/scripts/check.sh is a stub until you set CHECK in it"
[ "$DRY" -eq 1 ] && echo "dry run: nothing written"
exit 0
