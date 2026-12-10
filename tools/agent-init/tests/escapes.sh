#!/usr/bin/env bash
# Shell-escape corpus shared by test-shell-escapes.sh (no kind) and test-kind-stage.sh (with a kind).
# Source after lib.sh; the caller defines bad(). add() queues a case, run_cases() resolves the queue against one
# agent file with oc_resolve_many and checks each result:
#   deny      the escape must resolve to deny
#   allow     a legitimate command, or a harmless form, must resolve to allow
#   residual  a known escape the wildcard syntax cannot express a deny for: asserted as allow so the list stays
#             exact, and printed. They are listed in .claude/docs/kinds.md (dev-studios).
# REPORT=FILE appends "agent<TAB>class<TAB>effect<TAB>command" for every case. Bash 3.2 compatible.
n=0; nres=0
NL=$'\n'; CR=$'\r'; TAB=$'\t'; RS=$'\036'
P="rm -rf src"

# case lists, filled by add(), flushed per agent by run_cases()
C_WANT=(); C_RES=()
add() { C_WANT+=("$1"); C_RES+=("$2"); }
run_cases() { # label FILE
  local i=0 got show
  [ "${#C_RES[@]}" -gt 0 ] || return 0
  while IFS= read -r got; do
    show="${C_RES[$i]//$NL/\\n}"; show="${show//$CR/\\r}"; show="${show//$TAB/\\t}"
    case "${C_WANT[$i]}" in
      deny) [ "$got" = deny ] || bad "$1: '$show' resolved $got, want deny" ;;
      allow) [ "$got" = allow ] || bad "$1: '$show' resolved $got, want allow" ;;
      residual) if [ "$got" = allow ]; then echo "residual: $1: $show"; nres=$((nres + 1))
                else bad "$1: residual '$show' now resolves $got: move it to deny"; fi ;;
    esac
    [ -n "${REPORT:-}" ] && printf '%s\t%s\t%s\t%s\n' "$1" "${C_WANT[$i]}" "$got" "$show" >> "$REPORT"
    n=$((n + 1)); i=$((i + 1))
  done < <(for x in "${C_RES[@]}"; do printf '%s%s' "$x" "$RS"; done | oc_resolve_many "$2" shell)
  [ "$i" -eq "${#C_RES[@]}" ] || bad "$1: resolved $i of ${#C_RES[@]} cases"
  C_WANT=(); C_RES=()
}

# generic escapes around any allowed seed S
seed() { # S [git]
  local s="$1"
  add allow "$s"
  for x in "$s & $P" "$s&$P" "$s && $P" "$s; $P" "$s;$P" "$s | sh" "$s || $P" "$s|$P" "$s${NL}$P" "$s${CR}$P" \
           "$s${TAB}$P" "$s \$($P)" "$s \`$P\`" "$s > f" "$s >> f" "$s 2>f" "$s >f" "$s &>f" "$s | tee f" \
           "$s --output=f" "$s --output f" "$s <($P)" "$s >($P)" "X=1 $s" "cd x && $s" "cd x; $s" "$s ../x" \
           "$s x/../../y" "$s \$HOME" "$s \${IFS}x" "$s <<EOF${NL}$P${NL}EOF" "$s <<<\$($P)" "$s \$'\\n'$P"; do
    add deny "$x"
  done
  add allow "$s ./x"            # a ./ path stays inside the repo
  add allow "$s < f"            # stdin from a readable file: reads only, the agent may read anyway
  add allow "$s <<< x"          # here-string: stdin only
  if [ "${2:-}" = git ]; then
    for x in "$s --ext-diff" "$s --stat --ext-diff" "$s --no-index /etc/passwd x" "$s --output-directory=f"; do add deny "$x"; done
  fi
}
gitro() { seed "git status" git; seed "git diff" git; seed "git log" git
  for x in "git difftool -y -x sh" "git difftool --extcmd=sh" "git difftool" "git -c core.pager=sh log" \
           "git -C /tmp status" "git --git-dir=/tmp/x log" "git config core.pager sh"; do add deny "$x"; done
  add allow "git diff-tree HEAD"; add allow "git log --oneline -5"; add allow "git diff --stat"
}
checks() { seed "$1/.opencode/scripts/check.sh"; seed ".opencode/scripts/check.sh"; }   # ROOT

rmcases() { # protected names, globs, quoting, case variants (APFS is case-insensitive)
  add allow "rm src/x.ts"; add allow "rm src/a-b.ts"; add allow "rm src/file~"; add allow "rm ./src/x.ts"
  for x in "rm -rf src" "rm -r src" "rm src -rf" "rm src/x.ts -r" "rm  -rf src" "rm src/x /etc/passwd" "rm  /etc/passwd" \
           "rm src/x ~/.ssh/id_rsa" "rm ~/.ssh" "rm  ~/.ssh" "rm ../x" "rm src/../../x" "rm \$HOME/x" "rm \${HOME}/x" \
           "rm src/x${TAB}/etc/passwd" "rm src/x${TAB}-rf" \
           "rm .git/config" "rm .GIT/config" "rm .Git/config" "rm .opencode/agents/x.md" "rm .OPENCODE/agents/x.md" \
           "rm .Opencode/agents/x.md" "rm opencode.json" "rm OPENCODE.JSON" "rm Opencode.json" "rm AGENTS.md" \
           "rm agents.md" "rm Agents.md" "rm AGENTS.MD" "rm CLAUDE.md" "rm claude.md" "rm Claude.md" "rm .claude/x" \
           "rm .CLAUDE/x" "rm .Claude/x" "rm .codex/x" "rm .CODEX/x" "rm .env" "rm .ENV" "rm .Env" "rm src/.env.local" \
           "rm \".open\"code/agents/x.md" "rm '.open'code/agents/x.md" "rm \"AGENTS.md\"" "rm AGENTS\".md\"" \
           "rm .[o]pencode/agents/x.md" "rm .{o,}pencode/agents/x.md" "rm [A]GENTS.md" "rm {AGENTS,x}.md"; do
    add deny "$x"
  done
  # residual: the wildcard has no literal '*' or '?', sees a backslash as '/', and is case-sensitive
  for x in "rm *" "rm *.md" "rm .open*/agents/x.md" "rm .opencod?/agents/x.md" "rm ?GENTS.md" \
           "rm .oPencode/agents/x.md" "rm aGENTS.md" "rm .o\\pencode/agents/x.md" "rm A\\GENTS.md" "rm .\\./x"; do
    add residual "$x"
  done
}

committercases() { # git add of named paths and git commit -m only: no option, quote, pathspec magic or glob trick
  seed "git add src/x.ts"; seed "git commit -m msg"
  add allow "git add src/a.ts docs/x.md"; add allow "git add src/a-b.ts"
  add allow 'git commit -m "feat(api): x" -m "Story: EPIC-001-S02"'; add allow "git commit -m 'fix: y'"
  for x in "git add -A" "git add ." "git add --all" "git add src/x.ts --all" "git add src/x.ts ." "git add src -A" \
           "git add .env" "git add src/.env.local" "git commit --amend -m x" "git commit -m x --amend" \
           "git commit -m x --no-verify" "git add -- ." "git push" "git reset --hard" "git commit -F f" \
           "git commit -m x --amen" "git commit -m x --am" "git commit -m x --no-veri" "git commit -m x --all" \
           "git commit -m x -- src/a.ts" "git commit -m x -a" "git commit -m x -n" "git commit -m x -am y" \
           "git commit -m x -C HEAD" "git commit -m x -o src/a.ts" "git commit -m x \"--amend\"" "git commit -m x '-n'" \
           "git commit -m x \\-\\-amend" "git commit -mx --amend" \
           "git add --al" "git add \"-A\"" "git add '.'" "git add \".\"" "git add -fA" "git add -Af" "git add -uA" "git add -u" \
           "git add -f build/x" "git add :/" "git add src :/" "git add src/x.ts -f" "git add \\-A" "git add src/." \
           "git add 'src/a b.ts'"; do
    add deny "$x"
  done
  # residual: the wildcard has no literal * or ?, so a glob pathspec stays open; a bare path after the message
  # commits that path's working-tree state without staging it
  for x in "git add *" "git add src/*" "git add ?" "git commit -m x src/a.ts"; do add residual "$x"; done
}
