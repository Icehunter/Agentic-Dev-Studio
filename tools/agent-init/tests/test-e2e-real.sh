#!/usr/bin/env bash
# End to end against the real dev-studios checkout. Bash 3.2 compatible.
# Asserts file installation, the gate.sh observations and re-run/--kind none behaviour. It does not test model behaviour.
set -u
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
trap cleanup_tests EXIT
unset DEV_STUDIOS
STUDIO="$(cd "$(dirname "$0")/../../.." && pwd)"
if [ ! -f "$STUDIO/.claude/scripts/pack-check.sh" ]; then
  echo "SKIP: real studio not found at $STUDIO"
  exit 0
fi
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }
step() { [ "$fail" -eq 0 ] && ok "$1"; return 0; }

# (a) the studio's own pack check
pc="$(cd "$STUDIO" && bash .claude/scripts/pack-check.sh service 2>&1)"; rc=$?
[ $rc -eq 0 ] || { bad "a: pack-check.sh service exit $rc"; printf '%s\n' "$pc"; }
step "a: pack-check service"

# (b) install, recorded files exist
R="$(new_repo)"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || { bad "b: init exit $rc"; printf '%s\n' "$out"; }
files="$(awk '/<!-- BEGIN opencode-routing/{b=1} b{print} /<!-- END opencode-routing -->/{b=0}' "$R/AGENTS.md" \
  | sed -n -E 's/^<!-- kind-files: (.*) -->$/\1/p')"
[ -n "$files" ] || bad "b: no kind-files recorded"
for f in $files; do [ -f "$R/$f" ] || bad "b: recorded file missing: $f"; done
step "b: recorded files exist"

# (c) gate.sh in the target
g="$(cd "$R" && bash .opencode/scripts/gate.sh 2>&1)"; rc=$?
[ $rc -eq 0 ] || bad "c: gate.sh exit $rc"
printf '%s\n' "$g" | grep -qxF 'STAGE: unset' || bad "c: no STAGE: unset"
printf '%s\n' "$g" | grep -qxF 'RIGOR: minimal' || bad "c: no RIGOR: minimal"
printf '%s\n' "$g" | grep -qxF 'ARTIFACT: constraints recorded stage=Concept min_rigor=minimal required=true status=ABSENT glob=docs/design/constraints.md' \
  || { bad "c: Concept constraints row"; printf '%s\n' "$g"; }
step "c: gate.sh output"

# (d) idempotent
out="$(run_init "$R" --kind service --studio-dir "$STUDIO")"
printf '%s\n' "$out" | grep -qE '^(create|update|remove|kept):' && { bad "d: re-run changed something"; printf '%s\n' "$out" | grep -E '^(create|update|remove|kept):'; }
printf '%s\n' "$out" | grep -q '^unchanged: ' || bad "d: no unchanged: lines"
step "d: idempotent"

# (e) --kind none returns to the pre-kind tree
B="$(new_repo)"; run_init "$B" >/dev/null
out="$(run_init "$R" --kind none)"; rc=$?
[ $rc -eq 0 ] || bad "e: --kind none exit $rc"
norm_tree "$R" "$TEST_TMP/e-r"; norm_tree "$B" "$TEST_TMP/e-b"
diff -r "$TEST_TMP/e-b" "$TEST_TMP/e-r" >/dev/null || { bad "e: tree differs from a no-kind run"; diff -r "$TEST_TMP/e-b" "$TEST_TMP/e-r"; }
step "e: --kind none restores pre-kind tree"

[ "$fail" -eq 0 ] && echo "all ok" || { echo "FAILED"; exit 1; }
