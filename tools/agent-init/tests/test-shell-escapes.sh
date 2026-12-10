#!/usr/bin/env bash
# Shell permission escapes in the no-kind (baseline) agents. Every allowed shell command ("seed") is
# combined with the escape corpus in escapes.sh (chaining, substitution, redirection, option, path, quoting
# and case tricks) and resolved with oc_resolve_many (lib.sh, a port of OpenCode's evaluate() and
# Wildcard.match). Bash 3.2 compatible.
set -u
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
trap cleanup_tests EXIT
unset DEV_STUDIOS
fail=0
bad() { echo "FAIL: $1"; fail=1; }
. "$TESTS_DIR/escapes.sh"

R="$(new_repo)"; A="$R/.opencode/agents"
run_init "$R" >/dev/null || bad "init exit"
R2="$(new_repo)"; A2="$R2/.opencode/agents"
run_init "$R2" --allow-shell "pnpm test*" --mcp demo >/dev/null || bad "init --allow-shell exit"


for g in orchestrator planner big-implementor quick-editor fallback-implementor last-resort-fixup code-reviewer committer; do
  [ -f "$A/$g.md" ] || { bad "missing $g"; continue; }
  gitro
  case "$g" in orchestrator|big-implementor|quick-editor|fallback-implementor|last-resort-fixup|code-reviewer) checks "$R" ;; esac
  case "$g" in orchestrator) seed "$R/.opencode/scripts/health.sh"; seed ".opencode/scripts/health.sh" ;; esac
  case "$g" in *-implementor|quick-editor|last-resort-fixup) rmcases ;; *) add deny "rm src/x.ts" ;; esac
  case "$g" in committer) committercases ;;
  *) add deny "git add src/x.ts"; add deny "git commit -m msg" ;;
  esac
  run_cases "$g" "$A/$g.md"
done
# the reader has no shell at all
for x in "git status" "ls" "$R/.opencode/scripts/check.sh"; do add deny "$x"; done
run_cases reader "$A/reader.md"
# --allow-shell patterns get the same denies (they are listed before them)
for g in big-implementor quick-editor fallback-implementor last-resort-fixup; do
  seed "pnpm test"; add allow "pnpm test --watch=false"; run_cases "$g --allow-shell" "$A2/$g.md"
done
for g in orchestrator planner code-reviewer committer; do add deny "pnpm test"; run_cases "$g no --allow-shell" "$A2/$g.md"; done

echo "cases: $n, residual: $nres"
if [ $fail -eq 0 ]; then echo "PASS: test-shell-escapes"; else echo "FAIL: test-shell-escapes"; exit 1; fi
