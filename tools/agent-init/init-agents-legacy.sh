#!/usr/bin/env bash
# Adds the orchestration rules (roles, models, how to call them) to a repo's AGENTS.md (creates it if missing).
# Re-running replaces only the managed block between the BEGIN/END markers.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATEWAY="${LLM_GATEWAY:-http://localhost:8790}"
PLAN="${LLM_PLAN_MODEL:-claude-opus-5-5}"
REVIEW="${LLM_REVIEW_MODEL:-claude-sonnet-5-5}"
READ="${LLM_READ_MODEL:-claude-haiku-5-5}"
BIG="${LLM_BIG_MODEL:-qwen38-27b-gsq-coder}"
QUICK="${LLM_QUICK_MODEL:-qwen38-35b-a3b-distill}"
FIXUP="${LLM_FIXUP_MODEL:-claude-sonnet-5-5}"
ASK="$HERE/llm-ask"
DIR="$PWD"
DRY=0
CLAUDE_MD=1

usage() {
  cat <<USAGE
Usage: init-agents-legacy.sh [options]

Run inside a repo. Writes the model-routing block into AGENTS.md (creates it if missing)
and creates CLAUDE.md containing @AGENTS.md if there is none.

  --dir DIR         repo to initialise (default: current directory)
  --gateway URL     gateway base URL        (default: $GATEWAY, env LLM_GATEWAY)
  --plan MODEL      planner      (default: $PLAN, env LLM_PLAN_MODEL)
  --review MODEL    reviewer     (default: $REVIEW, env LLM_REVIEW_MODEL)
  --read MODEL      reader       (default: $READ, env LLM_READ_MODEL)
  --big MODEL       big implementor (default: $BIG, env LLM_BIG_MODEL)
  --quick MODEL     quick edits  (default: $QUICK, env LLM_QUICK_MODEL)
  --fixup MODEL     fix-up       (default: $FIXUP, env LLM_FIXUP_MODEL)
  --no-claude-md    do not create CLAUDE.md
  --dry-run         show what would change, write nothing
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dir) DIR="$2"; shift 2 ;;
    --gateway) GATEWAY="${2%/}"; shift 2 ;;
    --plan) PLAN="$2"; shift 2 ;;
    --review) REVIEW="$2"; shift 2 ;;
    --read) READ="$2"; shift 2 ;;
    --big) BIG="$2"; shift 2 ;;
    --quick) QUICK="$2"; shift 2 ;;
    --fixup) FIXUP="$2"; shift 2 ;;
    --no-claude-md) CLAUDE_MD=0; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

for tool in curl jq git awk sed; do
  command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
[ -d "$DIR" ] || { echo "no such directory: $DIR" >&2; exit 1; }
ROOT="$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)" || { echo "not a git repo: $DIR" >&2; exit 1; }
NAME="$(basename "$ROOT")"

echo "repo:    $ROOT"
echo "gateway: $GATEWAY"

# Checks only warn: the block is still written when the gateway is down.
if health="$(curl -s -m 4 "$GATEWAY/health")" && [ -n "$health" ]; then
  models="$(curl -s -m 6 "$GATEWAY/v1/models" | jq -r '.data[].id' 2>/dev/null || true)"
  for m in "$PLAN" "$REVIEW" "$READ" "$BIG" "$QUICK" "$FIXUP"; do
    if printf '%s\n' "$models" | grep -qxF "$m"; then echo "model:   $m ok"; else echo "warning: model '$m' is not in the gateway's model list"; fi
  done
  bank="$(curl -s -m 5 -G "$GATEWAY/debug/bank" --data-urlencode "cwd=$ROOT" | jq -r '.bank // empty' 2>/dev/null || true)"
  echo "bank:    ${bank:-unknown}"
else
  echo "warning: gateway not reachable at $GATEWAY (block written anyway)"
fi

BLOCK="$(mktemp)"; OUT="$(mktemp)"; trap 'rm -f "$BLOCK" "$OUT"' EXIT
sed -e "s|{{GATEWAY}}|$GATEWAY|g" -e "s|{{ASK}}|$ASK|g" -e "s|{{PLAN}}|$PLAN|g" -e "s|{{REVIEW}}|$REVIEW|g" \
    -e "s|{{READ}}|$READ|g" -e "s|{{BIG}}|$BIG|g" -e "s|{{QUICK}}|$QUICK|g" -e "s|{{FIXUP}}|$FIXUP|g" "$HERE/routing.md.tmpl" > "$BLOCK"

TARGET="$ROOT/AGENTS.md"
if [ ! -f "$TARGET" ]; then
  { printf '# AGENTS.md: %s\n\n' "$NAME"; cat "$BLOCK"; } > "$OUT"; action="create"
elif grep -q 'BEGIN local-model-routing' "$TARGET"; then
  awk -v blockfile="$BLOCK" '
    /<!-- BEGIN local-model-routing/ { while ((getline line < blockfile) > 0) print line; skip = 1; next }
    /<!-- END local-model-routing -->/ { skip = 0; next }
    !skip { print }
  ' "$TARGET" > "$OUT"; action="update"
elif grep -qE '^## (Model routing|Orchestration)' "$TARGET"; then
  echo "AGENTS.md already has an '## Orchestration' or '## Model routing' section that this script does not manage." >&2
  echo "Wrap it in <!-- BEGIN local-model-routing ... --> / <!-- END local-model-routing --> or remove it, then re-run." >&2
  exit 1
else
  { cat "$TARGET"; printf '\n'; cat "$BLOCK"; } > "$OUT"; action="append"
fi

if [ -f "$TARGET" ] && cmp -s "$TARGET" "$OUT"; then
  echo "AGENTS.md: unchanged"
else
  echo "AGENTS.md: $action"
  [ "$DRY" -eq 1 ] && { [ -f "$TARGET" ] && diff -u "$TARGET" "$OUT" | head -40 || head -20 "$OUT"; }
  [ "$DRY" -eq 0 ] && cp "$OUT" "$TARGET"
fi

if [ "$CLAUDE_MD" -eq 1 ]; then
  C="$ROOT/CLAUDE.md"
  if [ ! -f "$C" ]; then
    echo "CLAUDE.md: create (@AGENTS.md)"; [ "$DRY" -eq 0 ] && printf '@AGENTS.md\n' > "$C"
  elif grep -qF '@AGENTS.md' "$C"; then
    echo "CLAUDE.md: already imports AGENTS.md"
  else
    echo "CLAUDE.md: exists without @AGENTS.md, left alone (add the line yourself)"
  fi
fi
[ "$DRY" -eq 1 ] && echo "dry run: nothing written"
exit 0
