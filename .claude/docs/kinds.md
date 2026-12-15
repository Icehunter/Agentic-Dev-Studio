# Project kinds

`project.kind` in `project.yaml` says what the project is. Absent means `game`.
`service`, `application`, `tool` and `generic` each have a pack in `.claude/kinds/`:
the shared base `_software/` plus the kind's extras. `game` has no pack: it
uses the studio as it stands.

## Install

If you used `studio-init`, the kind roles, skills, and gate are already
installed for Claude Code, OpenCode, and Codex. Set `project.kind` in
`project.yaml` and follow `.studio/kind/workflow.md` from the project root.
Run `bash .studio/kind/gate.sh` to inspect the current software gate.

## Stages

Concept, Design, Technical Setup, Build, Harden, Release. On a fresh repo
(`gate.sh` prints `STAGE: unset`) the orchestrator first has the architect
create `docs/design/STATUS.md` at `stage: Concept`. The design-reviewer writes a
verdict only at Concept and Design, once per stage (again only after a FAIL or
an unaccepted CONCERNS has been repaired). After a `verdict: PASS` (or an
owner-accepted CONCERNS) whose `stage:` names the current stage, the
orchestrator dispatches the architect to advance `STATUS.md` one step: Concept
to Design, Design to Technical Setup. The pack defines no gate rows for
Technical Setup or later, so no verdict is written there: the orchestrator
reports the stage and stops, and Technical Setup to Build, Build to Harden and
Harden to Release happen only on the owner's explicit instruction, relayed
quoted to the architect. Software kinds never advance through `/gate-check`,
which is game-staged. The planner runs only at Technical Setup or later, after
a PASS whose `stage:` is Design or later: a Concept PASS never unlocks it. The
one exception is the premise-check spike: before the design PASS the planner
may write a single `spike-<name>.md` brief (first line `SPIKE: delete when
done`, no `docs/design/` paths), which one builder runs without the design
record, outside the gate.

## Rigor tiers

| Tier | Needs |
|---|---|
| `minimal` (default) | premise-check evidence and a decision log |
| `standard` | adds ADRs for critical decisions |
| `full` | adds ADRs for all decisions and the kind's contract or flow checklist, when defined |

The tiers are the studio's `modes.rigor` tiers: the same three names with the
same meaning. One thing differs, on purpose: a software kind keeps its tier in
the target repo's `docs/design/STATUS.md` (`rigor:`), not in `project.yaml`,
because the software gate uses the design status record. The owner
sets it; the architect copies it unchanged. `gate.sh` reads it
case-insensitively and treats an unknown value as `minimal`.

## docs/design/ files

| File | Written by | Holds |
|---|---|---|
| `constraints.md` | requirements-owner | the `C<n>` constraints |
| `premise-check.md` | architect | `## Sample`, `## Sample fit`, `## Result` |
| `design-record.md` | architect | `## Approach`, `## Constraint check`, `## Decision log` |
| `adr/*.md` | architect | one decision each |
| `gate-verdict.md` | design-reviewer; requirements-owner appends `## Owner acceptance` | PASS, CONCERNS or FAIL, `stage:`, plus `## Owner acceptance` if accepted |
| `slice-review.md` | design-reviewer | one block per finished slice |
| `STATUS.md` | architect | `stage`, `rigor`, `advanced-on` |
| `api-contract.md`, `failure-modes.md` | architect | service extras at `full` |
| `state-flow.md`, `ux-flow.md` | architect | application extras at `full` |
| `tool-contract.md` | architect | tool inputs, outputs, and execution behavior at `full` |

## Write scopes

Each pack agent lists its write scope in `writes:` frontmatter. The installer
includes that scope in the generated role prompt for each client. Client
permissions still govern access. From the Studio checkout, use
`bash .claude/scripts/pack-check.sh <kind>` to validate these paths.
