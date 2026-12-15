#!/usr/bin/env bash
# --kind / --studio-dir / pack resolution. Bash 3.2 compatible.
set -u
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
trap cleanup_tests EXIT
unset DEV_STUDIOS
STUDIO="$TESTS_DIR/fixtures/studio"
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

# expect_fail <label> <repo> <expected-substring> args...  (exit 1, message, empty tree)
expect_fail() {
  local label="$1" repo="$2" want="$3" out rc; shift 3
  out="$(run_init "$repo" "$@")"; rc=$?
  [ $rc -eq 1 ] || bad "$label: exit $rc, want 1"
  printf '%s\n' "$out" | grep -qF -- "$want" || { bad "$label: missing '$want' in:"; printf '%s\n' "$out"; }
  [ -z "$(cd "$repo" && find . -path ./.git -prune -o -type f -print)" ] || bad "$label: repo not empty"
  [ -z "$(cd "$repo" && find . -path ./.git -prune -o -mindepth 1 -type d -print)" ] || bad "$label: repo has dirs"
  [ "$fail" -eq 0 ] && ok "$label"
}

# 1. dry-run lists the pack files
R="$(new_repo)"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO" --dry-run)"; rc=$?
[ $rc -eq 0 ] || bad "dry-run exit $rc"
for f in .opencode/agents/architect.md .opencode/skills/premise-check/SKILL.md \
         .opencode/skills/api-failure-checklist/SKILL.md .opencode/scripts/gate.sh .opencode/scripts/gate.tsv; do
  printf '%s\n' "$out" | grep -qxF "create:    $f" || bad "dry-run missing 'create:    $f'"
done
[ -z "$(cd "$R" && find . -path ./.git -prune -o -type f -print)" ] || bad "dry-run wrote files"
# generic: no agents/skills/gate, still lists gate.sh from _software
out="$(run_init "$R" --kind generic --studio-dir "$STUDIO" --dry-run)"
printf '%s\n' "$out" | grep -qxF "create:    .opencode/skills/premise-check/SKILL.md" || bad "generic missing base skill"
printf '%s\n' "$out" | grep -qF "api-failure-checklist" && bad "generic listed service skill"
# none: no pack files
out="$(run_init "$R" --kind none --dry-run)"
printf '%s\n' "$out" | grep -qF "gate.sh" && bad "none listed pack files"
# studio from env
out="$(DEV_STUDIOS="$STUDIO" run_init "$R" --kind service --dry-run)"
printf '%s\n' "$out" | grep -qxF "create:    .opencode/scripts/gate.tsv" || bad "DEV_STUDIOS not honoured"
# real run stages the pack (contents: test-kind-stage.sh)
R2="$(new_repo)"
out="$(run_init "$R2" --kind service --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || bad "real run exit $rc"
[ -f "$R2/.opencode/scripts/gate.tsv" ] || bad "real run did not stage gate.tsv"
printf '%s\n' "$out" | grep -qF "not implemented" && bad "real run still deferred"
[ "$fail" -eq 0 ] && ok "real run stages"

# Tool pack is staged from the real studio.
TOOL_REPO="$(new_repo)"
run_init "$TOOL_REPO" --kind tool --studio-dir "$TESTS_DIR/../../.." >/dev/null || bad "tool install failed"
[ -f "$TOOL_REPO/.opencode/skills/tool-contract-checklist/SKILL.md" ] || bad "tool skill not staged"
grep -q 'tool contract recorded' "$TOOL_REPO/.opencode/scripts/gate.tsv" || bad "tool gate not staged"

# 2. failures
R3="$(new_repo)"; expect_fail "bogus" "$R3" "unknown kind: bogus" --kind bogus --studio-dir "$STUDIO"
R4="$(new_repo)"; expect_fail "bogus dry" "$R4" "unknown kind: bogus" --kind bogus --studio-dir "$STUDIO" --dry-run
for k in game engine mod library; do
  R5="$(new_repo)"; expect_fail "$k" "$R5" "$k has no pack; omit --kind" --kind "$k" --studio-dir "$STUDIO" --dry-run
done
INIT_REAL="$INIT"; INIT="$(outside_init)"
R6="$(new_repo)"; expect_fail "no studio" "$R6" '--studio-dir' --kind service --dry-run
out="$(run_init "$R6" --kind service)"
printf '%s\n' "$out" | grep -qF '$DEV_STUDIOS' || bad "no-studio message lacks \$DEV_STUDIOS"
INIT="$INIT_REAL"
EMPTY="$TEST_TMP/emptystudio"; mkdir -p "$EMPTY"
R7="$(new_repo)"; expect_fail "pack not found" "$R7" "pack not found: $EMPTY/.claude/kinds/service" --kind service --studio-dir "$EMPTY" --dry-run
R8="$(new_repo)"; expect_fail "pack not found real" "$R8" "pack not found: $EMPTY/.claude/kinds/service" --kind service --studio-dir "$EMPTY"

if [ $fail -eq 0 ]; then echo "PASS: test-kind-args"; else echo "FAIL: test-kind-args"; exit 1; fi
