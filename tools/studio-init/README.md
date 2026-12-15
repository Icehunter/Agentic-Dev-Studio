# Install the studio for Claude Code, OpenCode, and Codex

Run from the root of an existing Git project or pass its path. The installer
requires Python 3.10+ and Git. The studio workflows also use Bash and their
[normal runtime dependencies](../../.claude/docs/setup-requirements.md).

Keep this checkout separate from your target project. The installer preserves
the target's root license and includes the Studio's MIT notice at
`.studio/licenses/agentic-dev-studio.txt`. Keep that notice with the Studio
files when redistributing them.

### Windows PowerShell

Install [Git for Windows](https://git-scm.com/install/windows) and put
`git.exe` and Python (`py.exe` or `python.exe`) on PATH. Run the installer
from Windows PowerShell 5.1 or PowerShell 7. Git for Windows supplies the Bash
engine for shared scripts. The clients and installer can run natively on
Windows.

```powershell
& 'C:\src\Agentic-Dev-Studio\tools\studio-init\studio-init.ps1' -DryRun 'C:\src\My Game'
& 'C:\src\Agentic-Dev-Studio\tools\studio-init\studio-init.ps1' 'C:\src\My Game'
```

The installed project has a PowerShell entry point for shared helpers:

```powershell
& ./.studio/powershell/studio.ps1 status
& ./.studio/powershell/studio.ps1 artifact 'production/qa/report.md' qa-lead
& ./.studio/powershell/studio.ps1 bash .claude/scripts/kind-read.sh
```

Use a single-quoted PowerShell here-string after `bash -c` for a whole Bash
command with pipes, redirections, or variables. Use `-RefreshSkills` on
`studio-init.ps1` after changing a local Claude skill. Set
`$env:STUDIO_DESKTOP_NOTIFICATIONS = '1'` before starting the client to enable
the shared desktop alerts.

Codex uses the generated `commandWindows` registrations. Open `/hooks` to
review the updated definitions. OpenCode finds Windows Python from PATH.
The shared bridge and adapters locate Git Bash through Git for Windows. Set
`$env:STUDIO_BASH` to the full path of Git for Windows' `bin\bash.exe` if the
automatic search misses a custom installation.

### macOS and Linux

For a persistent alias to the checkout, follow the [zsh link setup](../../README.md#link-studio-init-in-zsh). To source the checkout directly:

```zsh
source /path/to/Agentic-Dev-Studio/tools/studio-init/studio-init.zsh
studio-init --dry-run /path/to/project
studio-init /path/to/project
```

The direct entry point is `python3 /path/to/Agentic-Dev-Studio/tools/studio-init/install.py`.
`STUDIO_TEMPLATE` selects a different template checkout. The installer uses
current working-tree contents for the tracked base files and generates the
client integrations from the skills, agents, and kind packs in that checkout.
The OpenCode integration targets OpenCode 2.

- **Claude Code** uses `CLAUDE.md` and the native `.claude` skills, roles, and settings.
- **OpenCode** uses `AGENTS.md`, the adapted `.agents/skills`, named definitions
  under `.opencode/agents`, and the project plugin in `.opencode/plugins`. Mention
  a skill with `@skill-name`.
- **Codex** uses `AGENTS.md`, `.agents/skills`, `.codex/agents` TOML definitions,
  and `.codex/hooks.json`. Invoke a skill with `$skill-name`.

The adapted skills run startup shell commands as explicit steps, use the client's
question and delegation tools, and read inputs from the current request.
Use a local attachment path when a client cannot export a chat attachment.

## Upgrades

Edit the studio sources under `.claude` in the template checkout, then rerun
`studio-init` in the target. The installer preserves existing project artifacts
and merges the shared instruction blocks and hook configuration. Files it
replaces, including older definitions with the same installed paths, are
backed up under `.studio-backup/install-*/`. Changes made by
the studio inside `CLAUDE.md` for the current stack and engine version are kept.
An unchanged rerun produces zero file changes.
`studio-init --refresh-skills` regenerates the portable skills from a target's
local Claude skill sources after a skill-authoring workflow.

Existing project instructions outside the managed block stay in effect.

## Hook coverage

OpenCode and Codex use the shared validators through adapters. The validators
see native write and patch operations where the client exposes their inputs,
native reads in OpenCode, simple direct file reads in Codex, and Git commit and
push commands. Arbitrary filesystem I/O inside shell scripts is opaque to these
adapters. Each client supplies its own sandbox and approval controls.

### Enable and check the hooks

1. In Claude Code, accept the workspace trust prompt for the project. Claude
   loads its hook registrations from `.claude/settings.json`.
   [Workspace trust](https://code.claude.com/docs/en/hooks#workspace-trust)
2. In OpenCode, open the project with project configuration enabled. The
   server loads `.opencode/plugins/studio-hooks.js` from the project plugin
   directory.
   [Local plugin loading](https://opencode.ai/docs/build/plugins/#load)
3. In Codex, trust the workspace, then open `/hooks` and review the entries from
   `.codex/hooks.json`. Codex remembers approval for each hook definition and
   asks again for new or changed definitions. For managed fleets, administrators
   can register reviewed scripts through a host-owned `requirements.toml`.
   [Codex hook review and managed configuration](https://learn.chatgpt.com/docs/hooks#review-and-trust-hooks)

### Check a delegated artifact

Name the expected file in the dispatch prompt. After the agent finishes, run
the same check in any client:

```bash
bash .claude/hooks/validate-agent-artifact.sh --path 'production/qa/report.md' qa-lead
```

The check prints an advisory for a missing or uncheckable file and stays quiet
when the file is present. The orchestrating skill uses that result before
advancing. Claude's completion hook can extract the path from its transcript.
In OpenCode 2, the subagent tool returns a child session before the work
finishes. The orchestrating skill waits for the child's report and runs the
explicit check. Codex's completion payload lacks the dispatch prompt, so its
orchestrating skill also calls the explicit check after completion.
[OpenCode subagent behavior](https://opencode.ai/docs/tools/#subagent)

### Enable desktop alerts

Set `STUDIO_DESKTOP_NOTIFICATIONS=1` in the environment that launches the client
to route supported events through the same notifier. For OpenCode's background
server, set it with `opencode service set env STUDIO_DESKTOP_NOTIFICATIONS 1`.
The events depend on the client. Claude supplies its notification events.
Codex and OpenCode supply permission-request and successful turn events.
Each client continues to handle its own approval prompts.

### Shared project status

Run `bash .claude/statusline.sh --project-only` from the project root to see
the same studio stage and progress data in any client. Claude Code also renders
that data in its native status line. Codex and OpenCode keep their own model
and context meters.
