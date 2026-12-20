---
name: contract-generator
description: "Generate an epic's acceptance contract — one structured row per checkable claim (sensor, threshold, reference) from the stories' criteria and any reference supplied. Use from /create-stories, or directly when a screenshot and a description need a bar before building."
argument-hint: "[epic-slug | story-path] [--reference <path>]"
user-invocable: true
allowed-tools:
  - Read
  - Glob
  - Grep
  - Write
  - AskUserQuestion
  - 'Bash(bash "${CLAUDE_SKILL_DIR}/../../hooks/yaml-helper.sh" resolve_config *)'
  - 'Bash(bash .claude/scripts/md-section.sh extract *)'
model: sonnet
---

!`bash "${CLAUDE_SKILL_DIR}/../../hooks/yaml-helper.sh" resolve_config --keys workflow,qa.level,automation,engine_values`

Resolved above — use as-is. No block → defaults in `.claude/docs/config-resolution.md`.

Ask with the question tool. Without one, list the options numbered and end your turn
to wait. A skipped or dismissed question is not an answer: ask again in plain text.

# Contract Generator

Produces `production/contracts/<epic-slug>.md` — the epic's acceptance
contract, laid out as `.claude/docs/templates/acceptance-contract.md`, per the
schema and tier policy in `.claude/docs/acceptance-contracts.md`. Read that
file first: it is the authority on fields, sensors and verdicts — the
vocabulary this skill feeds.

Constrained output is the point: rows, not prose. A contract padded with
explanatory paragraphs is a contract nobody checks.

## Phase 1: Inputs

1. Resolve the epic: the argument's slug or path, or the session state's
   current epic. Missing and unresolvable: **BLOCKED** — name what is missing.
2. Read once, by section: the epic's stories
   (`production/epics/<epic-slug>/story-*.md` — each `## Acceptance Criteria`
   section and the `Type` header), the GDD section the stories trace to
   (`md-section.sh extract`, never whole files), and at `minimal`,
   `design/game-brief.md`.
3. References: a `--reference <path>` (screenshot, spec), or one the user
   attached or named. A Visual/Feel or UI row that needs a reference and has
   none is `NOT SOURCEABLE` — never a guessed reference, never a silent drop.

## Phase 2: Rows

One row per criterion the tier policy requires
(`.claude/docs/acceptance-contracts.md`, "Tier policy"), keyed (Story, AC):

- **What:** one observable claim, one sentence.
- **Threshold:** a number with a unit, a boolean on a named state, or a named
  reference comparison. "Looks right", "works", "responsive", "smooth" are
  rejected as thresholds — rewrite the claim until it is checkable, or mark
  the row `NOT SOURCEABLE — no checkable threshold for AC-N`. The rewrite
  preserves the criterion's observable intent — made checkable, never weakened:
  a number the criterion does not state is not yours to pick, and if the intent
  cannot be made checkable without one, the row is NOT SOURCEABLE.
- **Sensor:** from the vocabulary, per the tier policy — including its
  `qa.level: minimal` rule (no `unit` rows when tests are waived; Logic and
  Integration take `custom-cmd`). Runnability comes from the `engine_values`
  line: `demo-200` and `lighthouse` are retarget-only and are never assigned
  here. A sensor this project's runtime cannot run makes the row
  `NOT SOURCEABLE — <sensor> is not runnable on <engine/kind>`.
- The row set is **derived from the stories' criteria as written** — a new
  story's new criterion is a new row; nothing ships outside the set.
- Every unsourced row uses its field's canonical `NOT SOURCEABLE` form:
  `no reference for AC-N`, `<sensor> is not runnable on <engine/kind>`, or
  `no checkable threshold for AC-N`. The grammar
  `NOT SOURCEABLE — <what> is not covered by <input>` covers any other
  unsourced case.

## Phase 3: Verdict

Exactly one of:

- **COMPLETE** — every required row is sourced: what, sensor, threshold,
  reference.
- **PARTIAL** — at least one required row is `NOT SOURCEABLE`. List each with
  its reason. PARTIAL outranks COMPLETE and never reads as success.
- **BLOCKED** — no stories, no GDD, no brief to generate from. Name the
  missing input; no file is written and Phase 4 is skipped — there is nothing
  to ask.

A tier where rows are optional says so in the output, by name:
`Contract: prose criteria at minimal — rows for Visual/Feel and UI only`. A
skipped generation announces itself; silence is not a skip.

**Zero required rows** — minimal with no Visual/Feel or UI criteria: there is
no file and no verdict. The output says `Contract: none — zero required rows
at minimal`, and Phase 4 is skipped entirely: nothing to ask, nothing to
write.

## Phase 4: Ask, then write

Show the rows (the table, compact) and the verdict. Ask once, naming the
file: "May I write this contract to `production/contracts/<epic-slug>.md`?"
Every ask and every write follows `.claude/docs/automation-modes.md`
(collaborative asks always · guided major-only · autonomous logs and
proceeds). Write nothing before the yes — or before the autonomous-mode log.
In autonomous mode the log entry names the file and the verdict: the entry is
the audit trail, and "wrote the contract" names neither.

Write the file as a file, never through a shell command: a shell write skips
the project's write checks. `NOT SOURCEABLE` rows are listed in the file with
their reasons, never dropped.

## Next step

Inside `/create-stories`: its Phase 6 ask covers this file by name and Phase 7
writes it with the stories. Standalone: `/story-readiness` on the epic's
stories once the contract is written.