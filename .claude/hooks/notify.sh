#!/usr/bin/env bash

# --- work from the project root ----------------------------------------------
# Every path below is repo-relative, so a hook invoked with a working directory
# that is not the repo root would silently read and write the WRONG TREE --
# returning a near-empty result instead of the session-recovery block, and
# creating stray trees such as docs/production/session-logs/ on write.
#
# PRECEDENCE IS LOAD-BEARING. A cwd that IS a project root carries real
# information and must win: a caller sitting inside another project means that
# project, not this one. Resolving to the script's own location first would
# override them. So, in order:
#   1. cwd holds project.yaml   -> cwd   (a project root)
#   2. cwd holds .claude/       -> cwd   (a project root not yet configured),
#      unless cwd is itself named .claude: a stray .claude/.claude/ would
#      make .claude/ a root, and the hooks would write .claude/production/
#   3. CLAUDE_PROJECT_DIR       -> that  (populated in the hook environment),
#      unless it names a .claude folder, for the same reason as rule 2
#   4. this script's location   -> <root>/.claude/hooks/../.. by construction
# Rule 4 always works and needs no environment at all; rules 1-2 stop it from
# overriding a caller that legitimately means somewhere else.
#
# NOT an upward search: that resolves a nested project to its parent's config.
if [ -f "project.yaml" ] || { [ -d ".claude" ] && [ "${PWD##*/}" != ".claude" ]; }; then
  CCGS_ROOT="$PWD"
elif [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "${CLAUDE_PROJECT_DIR}" ] && case "${CLAUDE_PROJECT_DIR%/}" in */.claude|*\\.claude) false ;; *) true ;; esac; then
  CCGS_ROOT="$CLAUDE_PROJECT_DIR"
else
  CCGS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)"
fi
[ -n "$CCGS_ROOT" ] && cd "$CCGS_ROOT" 2>/dev/null || true

# Notification sink for the Claude hook and the studio-init client adapters.
# Claude keeps its existing default Windows balloon. Portable notifications
# are opt-in via STUDIO_DESKTOP_NOTIFICATIONS=1.

PORTABLE=0
[ "${1:-}" = --portable ] && PORTABLE=1
ENABLED=${STUDIO_DESKTOP_NOTIFICATIONS:-0}
[ "$PORTABLE" = 1 ] && [ "$ENABLED" = 0 ] && exit 0

# Read notification JSON from stdin
INPUT=$(cat)

# Extract message — try jq first, fall back to grep
if command -v jq &>/dev/null; then
  MESSAGE=$(echo "$INPUT" | jq -r '.message // empty' 2>/dev/null)
fi
if [ -z "${MESSAGE:-}" ]; then
  # `[[:space:]]*` around the colon, like every other hook's fallback. This one
  # required `"message":"` with no space, so a pretty-printed or space-separated
  # payload fell through to the generic text below and the real notification was
  # lost. Nothing reported that -- the hook still fired, just saying nothing.
  MESSAGE=$(echo "$INPUT" | grep -oE '"message"[[:space:]]*:[[:space:]]*"[^"]*"' \
            | head -1 | sed 's/"message"[[:space:]]*:[[:space:]]*"//;s/"$//')
fi
TITLE="Claude Code"
[ "$PORTABLE" = 1 ] && TITLE="Studio"
MESSAGE=${MESSAGE:-"$TITLE needs your attention"}

MESSAGE=$(printf '%s' "$MESSAGE" | head -c 200)

# Print first, then spawn: the line is the hook's output and must not wait on,
# or interleave with, the background child.
printf 'Notification: %s\n' "$MESSAGE"

if ! command -v powershell.exe >/dev/null 2>&1; then
  [ "$ENABLED" = 1 ] || exit 0
  if [ "$(uname -s)" = Darwin ] && command -v osascript >/dev/null 2>&1; then
    osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' \
      -e 'end run' "$TITLE" "$MESSAGE" </dev/null >/dev/null 2>&1 &
  elif command -v notify-send >/dev/null 2>&1; then
    notify-send -- "$TITLE" "$MESSAGE" </dev/null >/dev/null 2>&1 &
  fi
  exit 0
fi

# Show Windows balloon tip notification (works on all Windows 10/11 without extra modules).
# Both stdout and stderr are detached, so the backgrounded child holds no pipe
# that Claude Code waits on.
# Pass strings as data, including quotes PowerShell would parse as delimiters.
STUDIO_NOTIFICATION_TITLE="$TITLE" STUDIO_NOTIFICATION_MESSAGE="$MESSAGE" \
powershell.exe -NonInteractive -WindowStyle Hidden -Command '
  Add-Type -AssemblyName System.Windows.Forms
  $notify = New-Object System.Windows.Forms.NotifyIcon
  $notify.Icon = [System.Drawing.SystemIcons]::Information
  $notify.BalloonTipTitle = $env:STUDIO_NOTIFICATION_TITLE
  $notify.BalloonTipText = $env:STUDIO_NOTIFICATION_MESSAGE
  $notify.Visible = $true
  $notify.ShowBalloonTip(5000)
  Start-Sleep -Seconds 6
  $notify.Dispose()
' </dev/null >/dev/null 2>&1 &
