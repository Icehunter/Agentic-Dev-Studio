#!/usr/bin/env bash
# Shared helpers for agent-init tests. Bash 3.2 compatible.
#
# Determinism notes (init-agents.sh probes the network and opencode):
#  - gateway: always --gateway http://127.0.0.1:9 (discard port, curl fails fast), so every
#    router/* model prints "warning: gateway unreachable" and never "model: ... ok".
#  - opencode: run_init uses a shim PATH dir holding symlinks to only git awk sed jq curl and
#    the coreutils the script needs, so `opencode` is absent and "warning: 'opencode models'
#    unavailable" is printed for every model. (Task brief says PATH unchanged; a shim is
#    required for determinism because the dev machine has opencode installed.)
#  - repo name: new_repo makes a unique dir name (agent-init-test-<pid>-<random>) so BRIEFS
#    (/private/tmp/<name>-briefs, created by real runs) never collides; run_init removes it after.
#  - paths: norm replaces the repo path (and its /private realpath form) with <ROOT> and the
#    briefs dir with <BRIEFS>, and the unique repo name with <NAME>.
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INIT="$TESTS_DIR/../init-agents.sh"
TEST_TMP="${TEST_TMP:-$(mktemp -d /private/tmp/agent-init-tests.XXXXXX)}"
SHIM="$TEST_TMP/shim"

_mkshim() {
  [ -d "$SHIM" ] && return 0
  mkdir -p "$SHIM"
  local t p
  for t in bash env git awk sed jq curl grep cat cmp mkdir mktemp rm chmod cp mv rmdir basename dirname printf tr sort head tail wc date cut diff ls find uname sh touch tee; do
    p="$(command -v "$t" 2>/dev/null)" && [ -x "$p" ] && ln -sf "$p" "$SHIM/$t"
  done
  return 0
}

# new_repo: print the path of a fresh git-init repo with a distinct name
new_repo() { # called as $(new_repo), a subshell, so a counter would not advance: mktemp makes it unique
  local d; d="$(mktemp -d "$TEST_TMP/agent-init-test-$$-XXXXXX")" || return 1
  git -C "$d" init -q && (cd "$d" && pwd -P)
}

# briefs_of <repo>: briefs dir the script uses for that repo
briefs_of() { echo "/private/tmp/$(basename "$1")-briefs"; }

# outside_init: a copy of the script outside any dev-studios checkout, so its default studio dir is unset
outside_init() {
  local d="$TEST_TMP/outside"
  [ -f "$d/init-agents.sh" ] || { mkdir -p "$d"; cp "$TESTS_DIR/../init-agents.sh" "$TESTS_DIR/../routing.md.tmpl" "$TESTS_DIR/../llm-ask" "$d/"; }
  echo "$d/init-agents.sh"
}
# run_init <repo> args...: run init-agents.sh --dir <repo> --check true, no opencode, dead gateway
run_init() {
  local repo="$1"; shift
  _mkshim
  PATH="$SHIM" bash "$INIT" --dir "$repo" --check true --gateway http://127.0.0.1:9 "$@" 2>&1
  local rc=$?
  rm -rf "$(briefs_of "$repo")"
  return $rc
}

# norm <repo>: stdin filter; replace temp repo path / briefs / name with placeholders
norm() {
  local repo="$1" name; name="$(basename "$1")"
  sed -e "s#/private/tmp/$name-briefs#<BRIEFS>#g" \
      -e "s#$repo#<ROOT>#g" \
      -e "s#${repo#/private}#<ROOT>#g" \
      -e "s#$name#<NAME>#g"
}

# norm_tree <repo> <dest>: copy written files into dest with the same normalisation applied
norm_tree() {
  local repo="$1" dest="$2" f
  rm -rf "$dest"; mkdir -p "$dest"
  for f in $(cd "$repo" && find .opencode opencode.json AGENTS.md CLAUDE.md -type f 2>/dev/null | sort); do
    mkdir -p "$dest/$(dirname "$f")"
    norm "$repo" < "$repo/$f" > "$dest/$f"
  done
}

cleanup_tests() { rm -rf "$TEST_TMP"; }

# ---- permission resolver: a port of OpenCode's evaluate() (packages/core/src/permission.ts) ---------
# The last rule whose action and resource both match wins (findLast). Wildcard.match
# (packages/core/src/util/wildcard.ts): backslashes in input and pattern become '/', regex specials
# (. + ^ $ { } ( ) | [ ] \) are literal, '*' is any run and '?' any one character, both crossing
# newlines (the 's' flag), a trailing " *" also matches nothing ("rm *" matches "rm"), case-sensitive.
# oc_rules FILE -> JSON array of {a,r,e} from the agent frontmatter (YAML/JSON string escapes decoded)
oc_rules() {
  awk '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { exit }
    fm && /^  - action: / { a = $0; sub(/^  - action: /, "", a) }
    fm && /^    resource: / { r = $0; sub(/^    resource: /, "", r) }
    fm && /^    effect: / { e = $0; sub(/^    effect: /, "", e); print "{\"a\":" a ",\"r\":" r ",\"e\":" e "}" }
  ' "$1" | jq -s -c .
}
OC_JQ='
def rx: gsub("\\\\"; "/")
  | gsub("(?<c>[.+^${}()|\\[\\]\\\\])"; "\\\(.c)")
  | gsub("\\*"; "[\\s\\S]*") | gsub("\\?"; "[\\s\\S]")
  | (if endswith(" [\\s\\S]*") then .[0:-8] + "( [\\s\\S]*)?" else . end)
  | "\\A(?:" + . + ")\\z";
def m($p): gsub("\\\\"; "/") | test($p | rx);
def eff($act; $res): [ $rules[] | . as $u | select(($act | m($u.a)) and ($res | m($u.r))) ] | last | (.e // "none");
'
# oc_resolve FILE ACTION RESOURCE -> effect of the last matching rule, or none
oc_resolve() {
  jq -n -r --argjson rules "$(oc_rules "$1")" --arg act "$2" --arg res "$3" "$OC_JQ"' eff($act; $res)'
}
# oc_resolve_many FILE ACTION < resources separated by \036 (RS) -> one effect per line, in order
oc_resolve_many() {
  jq -R -s -r --argjson rules "$(oc_rules "$1")" --arg act "$2" "$OC_JQ"'
    split("\u001e") | map(select(. != "")) | .[] as $res | eff($act; $res)'
}
