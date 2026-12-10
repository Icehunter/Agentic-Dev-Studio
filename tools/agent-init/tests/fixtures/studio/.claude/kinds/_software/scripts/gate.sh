#!/usr/bin/env bash
# Fixture gate: emits observations only, always exits 0.
HERE="$(cd "$(dirname "$0")" && pwd)"
TSV="$HERE/../gate.tsv"
[ -f "$TSV" ] || TSV="$HERE/gate.tsv"
echo "ROWS: $(grep -vc '^#' "$TSV")"
exit 0
