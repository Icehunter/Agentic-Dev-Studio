#!/usr/bin/env bash
# Kind record in the AGENTS.md block, re-runs, kind switches, --kind none, --style-file. Bash 3.2 compatible.
set -u
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
trap cleanup_tests EXIT
unset DEV_STUDIOS
STUDIO="$TESTS_DIR/fixtures/studio"
BASE="$TESTS_DIR/fixtures/baseline"
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }
step() { [ "$fail" -eq 0 ] && ok "$1"; return 0; }

# record order: pack chain order (base first), agents, skills, scripts per pack; gate.tsv last
SVC_FILES=".opencode/agents/architect.md .opencode/agents/design-reviewer.md .opencode/agents/notes-reader.md .opencode/skills/premise-check/SKILL.md .opencode/scripts/gate.sh .opencode/skills/api-failure-checklist/SKILL.md .opencode/scripts/gate.tsv"
GEN_FILES=".opencode/agents/architect.md .opencode/agents/design-reviewer.md .opencode/agents/notes-reader.md .opencode/skills/premise-check/SKILL.md .opencode/scripts/gate.sh .opencode/scripts/gate.tsv"
ONLY_SVC=".opencode/skills/api-failure-checklist/SKILL.md"

# block REPO -> the managed block of AGENTS.md
block() { awk '/<!-- BEGIN opencode-routing/{b=1} b{print} /<!-- END opencode-routing -->/{b=0}' "$1/AGENTS.md"; }
rec_kind() { block "$1" | sed -n -E 's/^<!-- kind: (.*) -->$/\1/p'; }
rec_files() { block "$1" | sed -n -E 's/^<!-- kind-files: (.*) -->$/\1/p'; }
# only_unchanged OUT LABEL: every file line is unchanged:, no create/update/remove/kept
only_unchanged() {
  printf '%s\n' "$1" | grep -qE '^(create|update|remove|kept):' && { bad "$2: not only unchanged:"; printf '%s\n' "$1" | grep -E '^(create|update|remove|kept):'; }
  printf '%s\n' "$1" | grep -q '^unchanged: AGENTS.md$' || bad "$2: AGENTS.md not unchanged"
}
treefiles() { (cd "$1" && find . -path ./.git -prune -o -type f -print | sort); }

# ---- (a) block records the table, the kind and every installed file -------------------------------
R="$(new_repo)"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || { bad "a: exit $rc"; printf '%s\n' "$out"; }
B="$(block "$R")"
printf '%s\n' "$B" | grep -qxF '### Kind pack: service' || bad "a: no '### Kind pack: service'"
printf '%s\n' "$B" | grep -qxF '| Role/Skill | File |' || bad "a: no table header"
for x in architect design-reviewer notes-reader; do
  printf '%s\n' "$B" | grep -qxF "| \`$x\` | \`.opencode/agents/$x.md\` |" || bad "a: no row for $x"
done
for x in premise-check api-failure-checklist; do
  printf '%s\n' "$B" | grep -qxF "| \`$x\` | \`.opencode/skills/$x/SKILL.md\` |" || bad "a: no row for skill $x"
done
[ "$(rec_kind "$R")" = "service" ] || bad "a: recorded kind '$(rec_kind "$R")'"
[ "$(rec_files "$R")" = "$SVC_FILES" ] || bad "a: kind-files '$(rec_files "$R")'"
# the kind lines sit right before the END marker, inside the block
[ "$(block "$R" | tail -3 | head -1 | cut -c1-12)" = "<!-- kind: s" ] || bad "a: kind line not before kind-files/END"
step "a: block record"

# ---- (b) plain re-run reuses the kind, prints only unchanged: -------------------------------------
out="$(run_init "$R" --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || bad "b: exit $rc"
only_unchanged "$out" "b"
for f in $SVC_FILES; do printf '%s\n' "$out" | grep -qxF "unchanged: $f" || bad "b: no 'unchanged: $f'"; done
[ "$(rec_kind "$R")" = "service" ] || bad "b: kind lost"
out="$(DEV_STUDIOS="$STUDIO" run_init "$R")"; only_unchanged "$out" "b env"
# recorded kind but no studio dir: same error as --kind without one, nothing changed
cp "$R/AGENTS.md" "$TEST_TMP/agents.before"
INIT_REAL="$INIT"; INIT="$(outside_init)"
out="$(run_init "$R")"; rc=$?
INIT="$INIT_REAL"
[ $rc -eq 1 ] || bad "b: no-studio exit $rc, want 1"
printf '%s\n' "$out" | grep -qF -- '--studio-dir' || bad "b: no-studio message"
cmp -s "$R/AGENTS.md" "$TEST_TMP/agents.before" || bad "b: no-studio changed AGENTS.md"
step "b: plain re-run"

# ---- (h) dry-run of a switch lists remove: and removes nothing ------------------------------------
cp "$R/AGENTS.md" "$TEST_TMP/agents.before"; before="$(treefiles "$R")"
out="$(run_init "$R" --kind generic --studio-dir "$STUDIO" --dry-run)"; rc=$?
[ $rc -eq 0 ] || bad "h: exit $rc"
printf '%s\n' "$out" | grep -qxF "remove:    $ONLY_SVC" || { bad "h: no remove line"; printf '%s\n' "$out"; }
[ -f "$R/$ONLY_SVC" ] || bad "h: dry run removed the file"
cmp -s "$R/AGENTS.md" "$TEST_TMP/agents.before" || bad "h: dry run changed AGENTS.md"
[ "$before" = "$(treefiles "$R")" ] || bad "h: dry run changed the tree"
step "h: dry-run switch"

# ---- (c) service -> generic removes exactly the service-only files --------------------------------
out="$(run_init "$R" --kind generic --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || bad "c: exit $rc"
[ "$(printf '%s\n' "$out" | grep -c '^remove:')" -eq 1 ] || { bad "c: remove count"; printf '%s\n' "$out"; }
printf '%s\n' "$out" | grep -qxF "remove:    $ONLY_SVC" || bad "c: no remove line for $ONLY_SVC"
[ -e "$R/$ONLY_SVC" ] && bad "c: $ONLY_SVC still there"
[ -d "$R/.opencode/skills/api-failure-checklist" ] && bad "c: empty skill dir left"
for f in $GEN_FILES .opencode/agents/orchestrator.md .opencode/scripts/check.sh; do [ -f "$R/$f" ] || bad "c: lost $f"; done
[ "$(rec_kind "$R")" = "generic" ] || bad "c: kind '$(rec_kind "$R")'"
[ "$(rec_files "$R")" = "$GEN_FILES" ] || bad "c: kind-files '$(rec_files "$R")'"
block "$R" | grep -qF 'api-failure-checklist' && bad "c: table still lists api-failure-checklist"
out="$(run_init "$R" --studio-dir "$STUDIO")"; only_unchanged "$out" "c re-run"
step "c: switch"

# ---- (d) already-gone file, disallowed paths, .. and symlink escapes ------------------------------
R="$(new_repo)"
run_init "$R" --kind service --studio-dir "$STUDIO" >/dev/null
rm "$R/$ONLY_SVC"                                     # gone by hand
mkdir -p "$R/src"; echo keep > "$R/src/app.ts"; echo keep > "$R/src/b.ts"; echo keep > "$R/src/c.ts"; echo keep > "$R/src/d.ts"
ln -s ../src "$R/.opencode/esc"                       # dir symlink escaping .opencode/
ln -s ../../src/d.ts "$R/.opencode/agents/link.md"    # file symlink escaping .opencode/
extra="src/app.ts .opencode/../src/b.ts .opencode/esc/c.ts .opencode/agents/link.md /etc/hosts"
sed -E "s#^(<!-- kind-files: .*) -->\$#\\1 $extra -->#" "$R/AGENTS.md" > "$TEST_TMP/a.md" && cp "$TEST_TMP/a.md" "$R/AGENTS.md"
rec_files "$R" | grep -qF 'src/app.ts' || bad "d: test could not edit kind-files"
out="$(run_init "$R" --kind generic --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || { bad "d: exit $rc"; printf '%s\n' "$out"; }
printf '%s\n' "$out" | grep -qF "$ONLY_SVC" && bad "d: gone file mentioned"
for p in $extra; do
  printf '%s\n' "$out" | grep -qxF "note: refusing to remove $p" || bad "d: no refusal for $p"
  printf '%s\n' "$out" | grep -qxF "remove:    $p" && bad "d: remove line for $p"
done
for f in app.ts b.ts c.ts d.ts; do [ "$(cat "$R/src/$f" 2>/dev/null)" = keep ] || bad "d: src/$f touched"; done
[ -L "$R/.opencode/agents/link.md" ] || bad "d: symlink removed"
[ -f /etc/hosts ] || bad "d: /etc/hosts"
[ "$(rec_files "$R")" = "$GEN_FILES" ] || bad "d: refused paths kept in kind-files: '$(rec_files "$R")'"
step "d: refusals"

# ---- (i) glob entries in kind-files match nothing: refused with a note, run from the repo and elsewhere
globs=".opencode/skills/*/SKILL.md .opencode/agents/* .opencode/agents/mine.m? .opencode/agents/[m]ine.md"
glob_case() { # label repo|other  (the CWD the script runs from)
  local label="$1" R O out rc p d
  R="$(new_repo)"; O="$(new_repo)"
  run_init "$R" --kind service --studio-dir "$STUDIO" >/dev/null
  for d in "$R" "$O"; do
    mkdir -p "$d/.opencode/skills/own" "$d/.opencode/agents"
    echo mine > "$d/.opencode/skills/own/SKILL.md"; echo mine > "$d/.opencode/agents/mine.md"
  done
  sed -E "s#^(<!-- kind-files: .*) -->\$#\\1 $globs -->#" "$R/AGENTS.md" > "$TEST_TMP/a.md" && cp "$TEST_TMP/a.md" "$R/AGENTS.md"
  rec_files "$R" | grep -qF '.opencode/agents/*' || bad "$label: test could not edit kind-files"
  if [ "$2" = repo ]; then out="$(cd "$R" && run_init "$R" --kind generic --studio-dir "$STUDIO")"; rc=$?
  else out="$(cd "$O" && run_init "$R" --kind generic --studio-dir "$STUDIO")"; rc=$?; fi
  [ $rc -eq 0 ] || { bad "$label: exit $rc"; printf '%s\n' "$out"; }
  for d in "$R" "$O"; do
    [ "$(cat "$d/.opencode/skills/own/SKILL.md" 2>/dev/null)" = mine ] || bad "$label: $d own/SKILL.md deleted"
    [ "$(cat "$d/.opencode/agents/mine.md" 2>/dev/null)" = mine ] || bad "$label: $d mine.md deleted"
  done
  set -f
  for p in $globs; do
    printf '%s\n' "$out" | grep -qxF "note: refusing to remove $p" || bad "$label: no refusal for $p"
  done
  set +f
  [ "$(printf '%s\n' "$out" | grep -c '^remove:')" -eq 1 ] || { bad "$label: remove count"; printf '%s\n' "$out"; }
  printf '%s\n' "$out" | grep -qxF "remove:    $ONLY_SVC" || bad "$label: service-only file not removed"
  [ "$(rec_files "$R")" = "$GEN_FILES" ] || bad "$label: globs kept in kind-files"
}
glob_case "i cwd=repo" repo
glob_case "i cwd=other" other
step "i: glob entries"

# ---- (e) --kind none removes all and strips the kind lines ----------------------------------------
R="$(new_repo)"
run_init "$R" --kind service --studio-dir "$STUDIO" >/dev/null
out="$(run_init "$R" --kind none)"; rc=$?
[ $rc -eq 0 ] || { bad "e: exit $rc"; printf '%s\n' "$out"; }
for f in $SVC_FILES; do
  printf '%s\n' "$out" | grep -qxF "remove:    $f" || bad "e: no 'remove:    $f'"
  [ -e "$R/$f" ] && bad "e: $f still there"
done
[ -d "$R/.opencode/skills/premise-check" ] && bad "e: skill dir left"
block "$R" | grep -qE 'Kind pack|<!-- kind' && bad "e: kind lines left"
norm_tree "$R" "$TEST_TMP/e-tree"
diff -r "$BASE/tree" "$TEST_TMP/e-tree" >/dev/null || { bad "e: tree differs from baseline"; diff -r "$BASE/tree" "$TEST_TMP/e-tree"; }
out="$(run_init "$R")"; only_unchanged "$out" "e re-run"
printf '%s\n' "$out" | grep -q '^remove:' && bad "e: re-run removed"
step "e: --kind none"

# ---- (f) baseline AGENTS.md (pre-kind block), then --kind, then plain; and baseline + plain --------
fill() { sed -e "s#<NAME>#$(basename "$1")#g" -e "s#<BRIEFS>#$(briefs_of "$1")#g" -e "s#<ROOT>#$1#g" "$BASE/tree/AGENTS.md"; }
R="$(new_repo)"
{ fill "$R"; printf '\nowner notes below the block\n'; } > "$R/AGENTS.md"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || bad "f: exit $rc"
[ "$(rec_kind "$R")" = "service" ] || bad "f: kind not added"
[ "$(tail -1 "$R/AGENTS.md")" = "owner notes below the block" ] || bad "f: owner text lost"
[ "$(grep -c 'BEGIN opencode-routing' "$R/AGENTS.md")" -eq 1 ] || bad "f: block duplicated"
out="$(run_init "$R" --studio-dir "$STUDIO")"; only_unchanged "$out" "f re-run"
[ "$(rec_kind "$R")" = "service" ] || bad "f: kind not retained"
# baseline + plain: no kind, tree identical to baseline
R="$(new_repo)"; fill "$R" > "$R/AGENTS.md"
out="$(run_init "$R")"; rc=$?
[ $rc -eq 0 ] || bad "f2: exit $rc"
printf '%s\n' "$out" | grep -qE '^remove:|refusing' && bad "f2: removals on a pre-kind block"
[ -z "$(rec_kind "$R")" ] || bad "f2: kind appeared"
norm_tree "$R" "$TEST_TMP/f-tree"
diff -r "$BASE/tree" "$TEST_TMP/f-tree" >/dev/null || { bad "f2: tree differs from baseline"; diff -r "$BASE/tree" "$TEST_TMP/f-tree"; }
# legacy marker: a local-model-routing block without kind lines is 'no kind'; with them, the kind is read
R="$(new_repo)"
printf '# x\n\n<!-- BEGIN local-model-routing (old) -->\nold\n<!-- END local-model-routing -->\n' > "$R/AGENTS.md"
out="$(run_init "$R")"; rc=$?
[ $rc -eq 0 ] || bad "f3: legacy exit $rc"
[ -z "$(rec_kind "$R")" ] || bad "f3: legacy block got a kind"
grep -q 'local-model-routing' "$R/AGENTS.md" && bad "f3: legacy block not replaced"
R="$(new_repo)"
printf '# x\n\n<!-- BEGIN local-model-routing (old) -->\n<!-- kind: generic -->\n<!-- kind-files: .opencode/agents/architect.md -->\n<!-- END local-model-routing -->\n' > "$R/AGENTS.md"
out="$(run_init "$R" --studio-dir "$STUDIO")"; rc=$?
[ $rc -eq 0 ] || bad "f4: legacy-with-kind exit $rc"
[ "$(rec_kind "$R")" = "generic" ] || bad "f4: legacy kind not reused"
# kind lines outside the managed block are not a record
R="$(new_repo)"
printf '# x\n\n<!-- kind: service -->\n' > "$R/AGENTS.md"
out="$(run_init "$R")"; rc=$?
[ $rc -eq 0 ] || bad "f5: exit $rc (kind outside block read as a record)"
[ -z "$(rec_kind "$R")" ] || bad "f5: kind appeared"
step "f: pre-kind blocks"

# ---- (g) --style-file -----------------------------------------------------------------------------
STY="$TEST_TMP/style.md"; printf '# Output style\n\n- plain words & no `fluff`\n' > "$STY"
R="$(new_repo)"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO" --style-file "$STY" --dry-run)"; rc=$?
[ $rc -eq 0 ] || bad "g: dry exit $rc"
printf '%s\n' "$out" | grep -qxF "create:    docs/design/output-style.md" || bad "g: dry run does not list output-style.md"
[ -z "$(treefiles "$R")" ] || bad "g: dry run wrote files"
out="$(run_init "$R" --kind service --studio-dir "$STUDIO" --style-file "$STY")"; rc=$?
[ $rc -eq 0 ] || bad "g: exit $rc"
cmp -s "$STY" "$R/docs/design/output-style.md" || bad "g: style not copied verbatim"
[ "$(rec_files "$R")" = "$SVC_FILES docs/design/output-style.md" ] || bad "g: kind-files '$(rec_files "$R")'"
out="$(run_init "$R" --studio-dir "$STUDIO" --style-file "$STY")"; only_unchanged "$out" "g re-run with style"
out="$(run_init "$R" --studio-dir "$STUDIO")"; only_unchanged "$out" "g re-run without style"
[ -f "$R/docs/design/output-style.md" ] || bad "g: plain re-run dropped the style file"
[ "$(rec_files "$R")" = "$SVC_FILES docs/design/output-style.md" ] || bad "g: plain re-run dropped the record"
out="$(run_init "$R" --kind none)"
printf '%s\n' "$out" | grep -qxF "remove:    docs/design/output-style.md" || bad "g: none did not remove style"
[ -e "$R/docs/design/output-style.md" ] && bad "g: style still there after none"
# errors: nothing written
efail() { # label want args...
  local label="$1" want="$2" r o c; shift 2; r="$(new_repo)"
  o="$(run_init "$r" "$@")"; c=$?
  [ $c -eq 1 ] || bad "$label: exit $c, want 1"
  printf '%s\n' "$o" | grep -qF -- "$want" || { bad "$label: missing '$want'"; printf '%s\n' "$o"; }
  [ -z "$(treefiles "$r")" ] || bad "$label: wrote files"
}
efail "g no kind" "--style-file needs a kind" --style-file "$STY"
efail "g none" "--style-file needs a kind" --kind none --style-file "$STY"
efail "g missing" "style file not found: $TEST_TMP/nope.md" --kind service --studio-dir "$STUDIO" --style-file "$TEST_TMP/nope.md"
efail "g missing dry" "style file not found: $TEST_TMP/nope.md" --kind service --studio-dir "$STUDIO" --style-file "$TEST_TMP/nope.md" --dry-run
step "g: --style-file"

if [ $fail -eq 0 ]; then echo "PASS: test-kind-rerun"; else echo "FAIL: test-kind-rerun"; exit 1; fi
