---
name: progress
description: "Shows design progress, ready systems, blocked dependencies, and ADR counts. Use when the user asks what system can start next or wants to refresh PROGRESS.md."
argument-hint: ""
user-invocable: true
allowed-tools:
  - AskUserQuestion
  - 'Bash(bash .claude/scripts/progress-board.sh)'
  - 'Bash(bash .claude/scripts/progress-board.sh --write)'
model: sonnet
---

# Design Progress

Run `bash .claude/scripts/progress-board.sh` and show the board. If the helper
reports an invalid or missing input, show the diagnostic and stop.

If the user requested a saved board, ask whether to write `PROGRESS.md` at the
project root. After approval, run `bash .claude/scripts/progress-board.sh --write`.
Report the written path or the helper's error. Do not edit the board by hand.
