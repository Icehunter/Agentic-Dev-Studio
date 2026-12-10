#!/usr/bin/env bash
# Reports whether the LAN gateway behind router/* models answers.
curl -s -m 5 "http://127.0.0.1:9/health" || { echo "gateway down: http://127.0.0.1:9" >&2; exit 1; }
