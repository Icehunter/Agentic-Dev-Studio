#!/usr/bin/env bash
# The only command orchestrator and builders may run to build or test. Edit CHECK below, not the agent files.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
CHECK='true'
if [ -z "$CHECK" ]; then echo "check.sh: no check command set; edit CHECK in $0" >&2; exit 2; fi
exec bash -c "$CHECK"
