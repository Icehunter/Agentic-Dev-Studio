#!/usr/bin/env bash
# Compares current init-agents.sh output to the captured baseline. Use --capture to (re)write it.
# Bash 3.2 compatible.
set -u
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
BASE="$TESTS_DIR/fixtures/baseline"
trap cleanup_tests EXIT

REPO_D="$(new_repo)"; REPO_R="$(new_repo)"
if [ "${1:-}" = "--capture" ]; then
  mkdir -p "$BASE"
  run_init "$REPO_D" --dry-run | norm "$REPO_D" > "$BASE/dry-run.txt"
  run_init "$REPO_R" | norm "$REPO_R" > "$BASE/run.txt"
  norm_tree "$REPO_R" "$BASE/tree"
  echo "captured baseline into $BASE"; exit 0
fi

fail=0
run_init "$REPO_D" --dry-run | norm "$REPO_D" > "$TEST_TMP/dry-run.txt"
run_init "$REPO_R" | norm "$REPO_R" > "$TEST_TMP/run.txt"
norm_tree "$REPO_R" "$TEST_TMP/tree"
diff -u "$BASE/dry-run.txt" "$TEST_TMP/dry-run.txt" || fail=1
diff -u "$BASE/run.txt" "$TEST_TMP/run.txt" || fail=1
diff -r "$BASE/tree" "$TEST_TMP/tree" || fail=1
[ -d "$(briefs_of "$REPO_R")" ] && { echo "briefs dir leaked"; fail=1; }
if [ $fail -eq 0 ]; then echo "PASS: test-parity"; else echo "FAIL: test-parity"; exit 1; fi
