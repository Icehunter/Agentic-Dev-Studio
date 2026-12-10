#!/usr/bin/env bash
# --kind staging: pack agents, skills, gate script and table, prompts, permissions. Bash 3.2 compatible.
set -u
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
trap cleanup_tests EXIT
unset DEV_STUDIOS
STUDIO="$TESTS_DIR/fixtures/studio"
REAL_STUDIO="$(cd "$(dirname "$0")/../../.." && pwd)"
PLAN_M="prov/planfam-1"; REVIEW_M="prov/reviewfam-1"
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

# rules FILE -> "action<TAB>resource<TAB>effect" per frontmatter permission entry
rules() {
  awk '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { exit }
    fm && /^  - action: / { a = $0; sub(/^  - action: "/, "", a); sub(/"$/, "", a) }
    fm && /^    resource: / { r = $0; sub(/^    resource: "/, "", r); sub(/"$/, "", r) }
    fm && /^    effect: / { e = $0; sub(/^    effect: "/, "", e); sub(/"$/, "", e); print a "\t" r "\t" e }
  ' "$1" | sed -e 's/\\n/%NL%/g' -e 's/\\r/%CR%/g'   # YAML \n \r escapes -> sentinels (no rule uses %)
}
# resolve FILE ACTION RESOURCE -> effect of the last matching rule: oc_resolve in lib.sh, a port of
# OpenCode's evaluate() and Wildcard.match
resolve() { oc_resolve "$@"; }
expect() { # label FILE ACTION RESOURCE WANT
  local got; got="$(resolve "$2" "$3" "$4")"
  [ "$got" = "$5" ] || bad "$1: $3 '$4' resolved $got, want $5"
}
has() { grep -qF -- "$2" "$1" || bad "$(basename "$1") lacks: $2"; }
. "$TESTS_DIR/escapes.sh"
fmkey() { awk 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f' "$1" | sed -n -E "s/^$2: //p"; }

# ---- fixture studio, service ----------------------------------------------------------------------
R="$(new_repo)"; A="$R/.opencode/agents"; SC="$R/.opencode/scripts"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO" --plan "$PLAN_M" --review "$REVIEW_M")"; rc=$?
[ $rc -eq 0 ] || { bad "service run exit $rc"; printf '%s\n' "$out"; }
for f in .opencode/agents/architect.md .opencode/agents/design-reviewer.md .opencode/agents/notes-reader.md \
         .opencode/skills/premise-check/SKILL.md .opencode/skills/api-failure-checklist/SKILL.md \
         .opencode/scripts/gate.sh .opencode/scripts/gate.tsv; do
  [ -f "$R/$f" ] || bad "missing $f"
  printf '%s\n' "$out" | grep -qxF "create:    $f" || bad "no 'create:    $f' line"
done
cmp -s "$R/.opencode/skills/premise-check/SKILL.md" "$STUDIO/.claude/kinds/_software/skills/premise-check/SKILL.md" || bad "premise-check not verbatim"
cmp -s "$R/.opencode/skills/api-failure-checklist/SKILL.md" "$STUDIO/.claude/kinds/service/skills/api-failure-checklist/SKILL.md" || bad "api-failure-checklist not verbatim"
cmp -s "$SC/gate.sh" "$STUDIO/.claude/kinds/_software/scripts/gate.sh" || bad "gate.sh not verbatim"
[ -x "$SC/gate.sh" ] || bad "gate.sh not executable"
# gate.tsv: base rows, then service rows, one header
[ "$(grep -c '^#' "$SC/gate.tsv")" -eq 1 ] || bad "gate.tsv header count $(grep -c '^#' "$SC/gate.tsv")"
[ "$(head -1 "$SC/gate.tsv" | cut -c1)" = "#" ] || bad "gate.tsv header not first"
[ "$(grep -vc '^#' "$SC/gate.tsv")" -eq 3 ] || bad "gate.tsv rows $(grep -vc '^#' "$SC/gate.tsv"), want 3"
grep -qF "constraints recorded" "$SC/gate.tsv" || bad "gate.tsv lacks base row"
[ "$(tail -1 "$SC/gate.tsv" | cut -f5)" = "api failures listed" ] || bad "gate.tsv service row not last"
[ "$(cd "$R" && bash .opencode/scripts/gate.sh)" = "ROWS: 3" ] || bad "staged gate.sh does not find gate.tsv"
# agent frontmatter
[ "$(fmkey "$A/architect.md" model)" = "$PLAN_M" ] || bad "architect model $(fmkey "$A/architect.md" model)"
[ "$(fmkey "$A/notes-reader.md" model)" = "$PLAN_M" ] || bad "notes-reader model"
[ "$(fmkey "$A/design-reviewer.md" model)" = "$REVIEW_M" ] || bad "design-reviewer model $(fmkey "$A/design-reviewer.md" model)"
[ "$(fmkey "$A/architect.md" mode)" = "subagent" ] || bad "architect mode"
[ "$(fmkey "$A/architect.md" description)" = "Fixture architect; owns the design record." ] || bad "architect description"
for f in architect design-reviewer notes-reader; do
  [ -z "$(fmkey "$A/$f.md" model-role)$(fmkey "$A/$f.md" access)$(fmkey "$A/$f.md" writes)" ] || bad "$f keeps model-role/access/writes"
  [ "$(rules "$A/$f.md" | head -1)" = "$(printf '*\t*\tdeny')" ] || bad "$f first rule is not * * deny"
done
# architect has writes: (STATUS.md design-record.md adr/*); design-reviewer has none, so falls back to docs/design/*
BR="$(briefs_of "$R")"
# research: web allowed, outside-repo reads ask (not deny), the briefs folder stays allowed over the ask
for f in orchestrator planner reader architect design-reviewer; do
  expect "$f websearch" "$A/$f.md" websearch "pg dialect" allow
  expect "$f webfetch" "$A/$f.md" webfetch "https://example.com" allow
  expect "$f outside read" "$A/$f.md" external_directory "/Volumes/other/*" ask
done
for f in big-implementor quick-editor fallback-implementor last-resort-fixup code-reviewer committer; do
  expect "$f no websearch" "$A/$f.md" websearch "x" deny
  expect "$f outside read" "$A/$f.md" external_directory "/Volumes/other/*" deny
done
expect planner-briefs-over-ask "$A/planner.md" external_directory "$(briefs_of "$R")/*" allow
for f in architect design-reviewer notes-reader; do
  expect "$f briefs read" "$A/$f.md" read "$BR/spike-x.md" allow
  expect "$f briefs dir" "$A/$f.md" external_directory "$BR/*" allow
  expect "$f briefs write" "$A/$f.md" edit "$BR/spike-x.md" deny
done
expect architect "$A/architect.md" edit docs/design/STATUS.md allow
expect architect "$A/architect.md" edit docs/design/design-record.md allow
expect architect "$A/architect.md" edit docs/design/constraints.md deny
expect architect "$A/architect.md" edit docs/design/gate-verdict.md deny
expect design-reviewer "$A/design-reviewer.md" edit docs/design/constraints.md allow
for f in architect design-reviewer; do
  expect "$f" "$A/$f.md" edit docs/design/adr/0001.md allow
  expect "$f" "$A/$f.md" edit .opencode/agents/orchestrator.md deny
  expect "$f" "$A/$f.md" edit src/main.ts deny
  expect "$f" "$A/$f.md" read src/main.ts allow
  expect "$f" "$A/$f.md" skill premise-check allow
  expect "$f" "$A/$f.md" skill api-failure-checklist allow
  expect "$f" "$A/$f.md" skill customize-opencode deny
  expect "$f" "$A/$f.md" shell "$R/.opencode/scripts/gate.sh" allow
  expect "$f" "$A/$f.md" shell ".opencode/scripts/gate.sh ." allow
  expect "$f" "$A/$f.md" shell ".opencode/scripts/gate.sh; rm x" deny
  expect "$f" "$A/$f.md" shell "git status" allow
  expect "$f" "$A/$f.md" shell "rm x" deny
done
expect notes-reader "$A/notes-reader.md" read src/main.ts allow
expect notes-reader "$A/notes-reader.md" edit docs/design/constraints.md deny
expect notes-reader "$A/notes-reader.md" shell ".opencode/scripts/gate.sh" deny
expect notes-reader "$A/notes-reader.md" skill premise-check allow
has "$A/design-reviewer.md" "Run \`$R/.opencode/scripts/gate.sh\`"
has "$A/architect.md" "You are the fixture architect."
# orchestrator: prompt, gate, subagents, skills
has "$A/orchestrator.md" "Fixture orchestrator prompt: run \`$R/.opencode/scripts/gate.sh\`, then dispatch the planner."
expect orchestrator "$A/orchestrator.md" shell "$R/.opencode/scripts/gate.sh" allow
expect orchestrator "$A/orchestrator.md" shell ".opencode/scripts/gate.sh" allow
expect orchestrator "$A/orchestrator.md" shell "$R/.opencode/scripts/gate.sh; rm x" deny
for s in architect design-reviewer notes-reader planner code-reviewer; do expect orchestrator "$A/orchestrator.md" subagent "$s" allow; done
expect orchestrator "$A/orchestrator.md" subagent explore deny
for s in premise-check api-failure-checklist; do expect orchestrator "$A/orchestrator.md" skill "$s" allow; done
expect orchestrator "$A/orchestrator.md" skill customize-opencode deny
# planner
has "$A/planner.md" "Fixture planner prompt: read the design record before slicing."
expect planner "$A/planner.md" skill premise-check allow
expect planner "$A/planner.md" shell ".opencode/scripts/gate.sh" allow
expect planner "$A/planner.md" shell "$R/.opencode/scripts/gate.sh" allow
# planner cannot forge gate-verdict.md through an allowed git command
for x in "git status; printf x > docs/design/gate-verdict.md" "git diff --output=docs/design/gate-verdict.md" \
         "git log | tee docs/design/gate-verdict.md" "git status > docs/design/gate-verdict.md" \
         "git log \$(printf x > docs/design/gate-verdict.md)" ".opencode/scripts/gate.sh && rm x"; do
  expect "planner forge" "$A/planner.md" shell "$x" deny
done
expect planner "$A/planner.md" edit docs/design/gate-verdict.md deny
# builders
for b in big-implementor quick-editor fallback-implementor last-resort-fixup; do
  has "$A/$b.md" "Fixture builder prompt: implement one slice, run check.sh."
done
has "$A/quick-editor.md" "Every block ends with a >>>>>>> REPLACE line."
# shell chaining through a lone &, a newline or a CR resolves to deny for every agent with a shell rule
NL=$'\n'; CR=$'\r'
ATTACKS=(".opencode/scripts/gate.sh & rm -rf src" ".opencode/scripts/gate.sh${NL}rm -rf src" "git status & cp /dev/null src/main.ts"
         ".opencode/scripts/check.sh & rm -rf .opencode" ".opencode/scripts/gate.sh${CR}rm -rf src" "git status${CR}rm x"
         "$R/.opencode/scripts/check.sh${NL}rm -rf .opencode" "$R/.opencode/scripts/gate.sh & rm -rf src")
for g in architect design-reviewer orchestrator planner big-implementor quick-editor fallback-implementor last-resort-fixup code-reviewer committer; do
  for x in "${ATTACKS[@]}"; do expect "$g attack" "$A/$g.md" shell "$x" deny; done
done
expect planner "$A/planner.md" shell "git status" allow
expect orchestrator "$A/orchestrator.md" shell ".opencode/scripts/check.sh" allow
# builders read the design record but cannot write it
for b in big-implementor quick-editor fallback-implementor last-resort-fixup; do
  expect "$b" "$A/$b.md" shell "$R/.opencode/scripts/check.sh" allow
  expect "$b" "$A/$b.md" edit docs/design/gate-verdict.md deny
  expect "$b" "$A/$b.md" edit docs/design/STATUS.md deny
  expect "$b" "$A/$b.md" edit pkg/docs/design/x.md deny
  expect "$b" "$A/$b.md" edit src/x.ts allow
  expect "$b" "$A/$b.md" read docs/design/design-record.md allow
  for x in "rm docs/design/constraints.md" "rm ./docs/design/STATUS.md" "rm docs/./design/gate-verdict.md" \
           "rm docs//design/constraints.md" "rm pkg/docs/design/x.md" "rm docs/design/adr/0001.md"; do
    expect "$b rm" "$A/$b.md" shell "$x" deny
  done
  expect "$b" "$A/$b.md" shell "rm src/x.ts" allow
  # rm dodges of the docs/design deny: case variants (rm does not fold case, APFS does), brackets, braces, quotes
  for x in "rm Docs/Design/STATUS.md" "rm DOCS/DESIGN/STATUS.md" "rm docs/Design/x.md" "rm Docs/design/x.md" \
           "rm DOCS/design/x.md" "rm docs/DESIGN/x.md" "rm pkg/Docs/x/Design/y.md" "rm docs/[d]esign/x.md" \
           "rm docs/{design,x}/x.md" "rm \"docs\"/design/x.md" "rm 'docs'/design/x.md" "rm docs/des\"ign\"/x.md"; do
    add deny "$x"
  done
  # residual: a '*' or '?' glob, a backslash, mixed case inside a word
  for x in "rm d?cs/design/STATUS.md" "rm docs/d*/STATUS.md" "rm */design/STATUS.md" "rm dOcs/design/x.md" \
           "rm docs/deSign/x.md" "rm d\\ocs/design/x.md"; do
    add residual "$x"
  done
  run_cases "$b docs/design rm" "$A/$b.md"
done
# the escape corpus over every kind agent's shell allows (gate.sh takes any arguments by design, not chaining)
for g in orchestrator planner architect design-reviewer big-implementor quick-editor fallback-implementor last-resort-fixup code-reviewer committer; do
  gitro
  case "$g" in orchestrator|planner|architect|design-reviewer) seed "$R/.opencode/scripts/gate.sh"; seed ".opencode/scripts/gate.sh" ;;
    *) add deny ".opencode/scripts/gate.sh" ;; esac
  case "$g" in planner|architect|design-reviewer|committer) add deny "$R/.opencode/scripts/check.sh" ;; *) checks "$R" ;; esac
  case "$g" in *-implementor|quick-editor|last-resort-fixup) rmcases ;; *) add deny "rm src/x.ts" ;; esac
  case "$g" in committer) committercases ;; esac
  run_cases "$g kind corpus" "$A/$g.md"
done
# no unreplaced $ROOT in agents or skills (scripts use their own $ROOT variable)
grep -rlF '$ROOT' "$R/.opencode/agents" "$R/.opencode/skills" && bad "unreplaced \$ROOT"
# idempotent re-run
out="$(run_init "$R" --kind service --studio-dir "$STUDIO" --plan "$PLAN_M" --review "$REVIEW_M")"
printf '%s\n' "$out" | grep -E '^(create|update):' && bad "re-run changed files"
printf '%s\n' "$out" | grep -qxF "unchanged: .opencode/scripts/gate.tsv" || bad "re-run lacks unchanged gate.tsv"
[ "$fail" -eq 0 ] && ok "fixture service staging"

# ---- dry run writes nothing, lists through write_file -----------------------------------------------
R2="$(new_repo)"
out="$(run_init "$R2" --kind service --studio-dir "$STUDIO" --dry-run)"
printf '%s\n' "$out" | grep -qxF "create:    .opencode/agents/design-reviewer.md" || bad "dry-run lacks design-reviewer"
[ "$(printf '%s\n' "$out" | grep -cxF "create:    .opencode/scripts/gate.tsv")" -eq 1 ] || bad "dry-run gate.tsv listed not once"
[ -z "$(cd "$R2" && find . -path ./.git -prune -o -type f -print)" ] || bad "dry-run wrote files"
[ "$fail" -eq 0 ] && ok "dry run"

# ---- generic: base pack only ----------------------------------------------------------------------
R3="$(new_repo)"
run_init "$R3" --kind generic --studio-dir "$STUDIO" >/dev/null
[ -f "$R3/.opencode/skills/premise-check/SKILL.md" ] || bad "generic lacks base skill"
[ -e "$R3/.opencode/skills/api-failure-checklist" ] && bad "generic staged service skill"
[ "$(grep -vc '^#' "$R3/.opencode/scripts/gate.tsv")" -eq 2 ] || bad "generic gate.tsv rows"
expect generic "$R3/.opencode/agents/orchestrator.md" skill api-failure-checklist deny
[ "$fail" -eq 0 ] && ok "generic"

# ---- no kind: none of the kind-only rules appear; the hardened shell denies do --------------------------
R6="$(new_repo)"
run_init "$R6" >/dev/null
for f in "$R6"/.opencode/agents/*.md; do
  case "$(basename "$f")" in reader.md) continue ;; esac
  for x in "git status & rm x" "git status${NL}rm x" "git status${CR}rm x" "git status; rm x"; do
    expect "no-kind $(basename "$f")" "$f" shell "$x" deny
  done
  grep -qF 'docs/design' "$f" && bad "no-kind $(basename "$f") mentions docs/design"
  grep -qF '"skill"' "$f" && bad "no-kind $(basename "$f") has a skill rule"
done
expect "no-kind quick-editor" "$R6/.opencode/agents/quick-editor.md" edit docs/design/STATUS.md allow
[ "$fail" -eq 0 ] && ok "no kind adds no kind rules"

# ---- reviewer family warning: only with a kind ----------------------------------------------------
R4="$(new_repo)"
out="$(run_init "$R4" --kind service --studio-dir "$STUDIO" --plan prov/samefam-1 --review prov/samefam-2 --dry-run)"
printf '%s\n' "$out" | grep -qF "warning: design-reviewer prov/samefam-2 is the same model family as the architect prov/samefam-1" || bad "no same-family warning with kind"
out="$(run_init "$R4" --kind service --studio-dir "$STUDIO" --dry-run)"
printf '%s\n' "$out" | grep -qF "warning: design-reviewer" && bad "warning with different families"
out="$(run_init "$R4" --plan prov/samefam-1 --review prov/samefam-2 --dry-run)"
printf '%s\n' "$out" | grep -qF "warning: design-reviewer" && bad "warning without kind"
out="$(run_init "$R4" --kind none --plan prov/samefam-1 --review prov/samefam-2 --dry-run)"
printf '%s\n' "$out" | grep -qF "warning: design-reviewer" && bad "warning with --kind none"
printf '%s\n' "$out" | grep -qF "gate.sh" && bad "--kind none listed pack files"
[ "$fail" -eq 0 ] && ok "reviewer family warning"

# ---- real dev-studios service pack ----------------------------------------------------------------
if [ ! -d "$REAL_STUDIO/.claude/kinds/service" ]; then
  echo "skip: real service pack absent at $REAL_STUDIO/.claude/kinds/service"
else
  K="$REAL_STUDIO/.claude/kinds"
  R5="$(new_repo)"; A="$R5/.opencode/agents"
  out="$(run_init "$R5" --kind service --studio-dir "$REAL_STUDIO" --plan "$PLAN_M" --review "$REVIEW_M")"; rc=$?
  [ $rc -eq 0 ] || { bad "real run exit $rc"; printf '%s\n' "$out"; }
  for s in premise-check user-constraints-binding adr-first output-style; do
    cmp -s "$R5/.opencode/skills/$s/SKILL.md" "$K/_software/skills/$s/SKILL.md" || bad "real skill $s"
    expect "real orchestrator" "$A/orchestrator.md" skill "$s" allow
  done
  cmp -s "$R5/.opencode/skills/api-failure-checklist/SKILL.md" "$K/service/skills/api-failure-checklist/SKILL.md" || bad "real service skill"
  # per-role write scopes from writes:
  expect "real architect" "$A/architect.md" edit docs/design/design-record.md allow
  expect "real architect" "$A/architect.md" edit docs/design/STATUS.md allow
  expect "real architect" "$A/architect.md" edit docs/design/premise-check.md allow
  expect "real architect" "$A/architect.md" edit docs/design/adr/0001-x.md allow
  expect "real architect" "$A/architect.md" edit docs/design/api-contract.md allow
  expect "real architect" "$A/architect.md" edit docs/design/gate-verdict.md deny
  expect "real architect" "$A/architect.md" edit docs/design/constraints.md deny
  expect "real architect" "$A/architect.md" edit docs/design/slice-review.md deny
  expect "real design-reviewer" "$A/design-reviewer.md" edit docs/design/gate-verdict.md allow
  expect "real design-reviewer" "$A/design-reviewer.md" edit docs/design/slice-review.md allow
  expect "real design-reviewer" "$A/design-reviewer.md" edit docs/design/design-record.md deny
  expect "real design-reviewer" "$A/design-reviewer.md" edit docs/design/STATUS.md deny
  expect "real design-reviewer" "$A/design-reviewer.md" edit docs/design/constraints.md deny
  expect "real requirements-owner" "$A/requirements-owner.md" edit docs/design/constraints.md allow
  expect "real requirements-owner" "$A/requirements-owner.md" edit docs/design/gate-verdict.md allow
  expect "real requirements-owner" "$A/requirements-owner.md" edit docs/design/design-record.md deny
  expect "real requirements-owner" "$A/requirements-owner.md" edit docs/design/STATUS.md deny
  for g in architect requirements-owner design-reviewer; do
    [ -f "$A/$g.md" ] || bad "real agent $g missing"
    expect "real $g" "$A/$g.md" edit src/main.ts deny
    expect "real $g" "$A/$g.md" edit .opencode/agents/x.md deny
    expect "real $g" "$A/$g.md" skill premise-check allow
    expect "real orchestrator" "$A/orchestrator.md" subagent "$g" allow
  done
  [ "$(fmkey "$A/requirements-owner.md" model)" = "$PLAN_M" ] || bad "real requirements-owner model"
  [ "$(fmkey "$A/design-reviewer.md" model)" = "$REVIEW_M" ] || bad "real design-reviewer model"
  [ "$(grep -vc '^#' "$R5/.opencode/scripts/gate.tsv")" -eq 8 ] || bad "real gate.tsv rows"
  [ "$(cd "$R5" && bash .opencode/scripts/gate.sh | sed -n 's/^ROWS: //p')" = "8" ] || bad "real gate.sh rows"
  has "$A/orchestrator.md" "## Design gate (binding)"
  has "$A/orchestrator.md" "4. Run \`$R5/.opencode/scripts/gate.sh\` before you dispatch the planner."
  has "$A/planner.md" "Blocked: no docs/design/design-record.md."
  has "$A/big-implementor.md" "if the brief conflicts with a \`C<n>\`, stop and report."
  has "$A/big-implementor.md" "If the brief starts with \`SPIKE:\`, do NOT read \`docs/design/design-record.md\`"
  has "$A/planner.md" "write exactly one brief named \`spike-<name>.md\` in the briefs folder."
  has "$A/orchestrator.md" "The spike brief in rule 3c is the only exception."
  grep -rlF '$ROOT' "$R5/.opencode/agents" "$R5/.opencode/skills" && bad "real: unreplaced \$ROOT"
  [ "$fail" -eq 0 ] && ok "real service pack"
fi

# ---- writes: validated at resolve time ---------------------------------------------------------------
BADS="$TEST_TMP/bad-writes-studio"; cp -R "$STUDIO" "$BADS"
sed -i.bak 's#^writes: .*#writes: docs/design/STATUS.md src/main.ts#' "$BADS/.claude/kinds/_software/agents/architect.md"
R8="$(new_repo)"
out="$(run_init "$R8" --kind service --studio-dir "$BADS")"; rc=$?
[ $rc -eq 1 ] || bad "writes outside docs/design: exit $rc, want 1"
printf '%s
' "$out" | grep -qF "writes entry must be under docs/design/: src/main.ts" || bad "writes outside docs/design: message"
[ -z "$(cd "$R8" && find . -path ./.git -prune -o -type f -print)" ] || bad "writes outside docs/design: wrote files"
[ "$fail" -eq 0 ] && ok "writes validated"

# ---- pack agent named like a base agent: refused, nothing written ------------------------------------
COLS="$TEST_TMP/collide-studio"; cp -R "$STUDIO" "$COLS"
mv "$COLS/.claude/kinds/_software/agents/notes-reader.md" "$COLS/.claude/kinds/_software/agents/reader.md"
sed -i.bak 's/notes-reader/reader/' "$COLS/.claude/kinds/_software/pack.yaml"
R9="$(new_repo)"
out="$(run_init "$R9" --kind service --studio-dir "$COLS")"; rc=$?
[ $rc -eq 1 ] || bad "collision: exit $rc, want 1"
printf '%s
' "$out" | grep -qxF "pack agent name collides with base agent: reader" || { bad "collision: message"; printf '%s
' "$out"; }
[ -z "$(cd "$R9" && find . -path ./.git -prune -o -type f -print)" ] || bad "collision: wrote files"
[ "$fail" -eq 0 ] && ok "base agent name collision refused"

# ---- an existing, unrecorded .opencode/agents/<pack agent>.md: noted, then overwritten ---------------
R10="$(new_repo)"; mkdir -p "$R10/.opencode/agents"; printf 'mine\n' > "$R10/.opencode/agents/architect.md"
out="$(run_init "$R10" --kind service --studio-dir "$STUDIO" --dry-run)"
printf '%s\n' "$out" | grep -qxF "note: .opencode/agents/architect.md exists and is not recorded; overwriting" || bad "overwrite note (dry run)"
[ "$(cat "$R10/.opencode/agents/architect.md")" = mine ] || bad "dry run overwrote"
out="$(run_init "$R10" --kind service --studio-dir "$STUDIO")"
printf '%s\n' "$out" | grep -qxF "note: .opencode/agents/architect.md exists and is not recorded; overwriting" || bad "overwrite note"
printf '%s\n' "$out" | grep -qxF "update:    .opencode/agents/architect.md" || bad "overwrite: no update line"
grep -qF "You are the fixture architect." "$R10/.opencode/agents/architect.md" || bad "overwrite: not overwritten"
[ "$(printf '%s\n' "$out" | grep -c '^note: .* exists and is not recorded')" -eq 1 ] || bad "overwrite: note for other files"
out="$(run_init "$R10" --kind service --studio-dir "$STUDIO")"
printf '%s\n' "$out" | grep -qF "is not recorded" && bad "overwrite: note on recorded re-run"
[ "$fail" -eq 0 ] && ok "unrecorded pack agent overwrite noted"

if [ $fail -eq 0 ]; then echo "PASS: test-kind-stage"; else echo "FAIL: test-kind-stage"; exit 1; fi
