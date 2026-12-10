# Source this file from ~/.config/zsh/functions.zsh:
#   source /path/to/dev-studios/tools/agent-init/ai-init.zsh
# AI_INIT is the script; override it before sourcing to point somewhere else.
export AI_INIT="${AI_INIT:-${${(%):-%x}:A:h}/init-agents.sh}"

# ai-init                      routing block into AGENTS.md only
# ai-init claude               ...then start Claude Code here
# ai-init codex                ...then start Codex here
# ai-init --dry-run            options go to the script; add claude/codex first to launch
# ai-init --kind service       also install the dev-studios kind pack (studio defaults to this repo)
ai-init() {
  local agent=""
  case "${1:-}" in claude|codex) agent="$1"; shift ;; esac
  "$AI_INIT" "$@" || return $?
  [[ -n "$agent" ]] && "$agent"
}
