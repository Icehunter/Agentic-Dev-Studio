# Acceptance Contracts

The structured layer under a story's acceptance criteria: every checkable claim
gets a sensor, a threshold and a reference, so "done" is a verdict against
evidence — never a vibe. The failure this exists for: a screenshot and a
description go to a model, and what comes back is half-built or plainly broken,
because nothing between the model and the reader holds it to a bar. The
contract is that bar, in a file.

Design origin: `docs/superpowers/specs/2026-12-20-harness-split-design.md`
(Phase 1). Verdict-producing sensors live in the runtime — on the aingineer
retarget, its driver code. This repo ships the schema, the conventions, and
the skill flow that enforces them.

**Naming.** An "acceptance contract" here is the criteria rubric below. Bare
"contract" elsewhere in this repo means the skill-authoring contract
(`.claude/docs/templates/SKILL-CONTRACT-TEMPLATE.md` and the shipped
`CONTRACT.md` files) — a different thing. Never conflate the two.

## Relationship to acceptance criteria

The story's `## Acceptance Criteria` section stays the human-readable source.
The contract structures the same criteria: one row per criterion, keyed
`(Story, AC)` — the story file's own AC numbers. There is no second
numbering: story 003's AC-2 is contract row `003 · AC-2`. What the contract
adds is what a criteria row cannot carry: how the claim is checked (`Sensor`),
what passes (`Threshold`), and what it is checked against (`Reference`).

The row set is **derived, not enumerated**: it comes from the criteria in the
epic's story files as written. A story's new criterion is a new row; a row
whose criterion is gone — or whose `What` does not match the criterion at
its number — is stale, and `/story-readiness` names both. AC numbers are
bullet positions in an unnumbered list: an inserted criterion shifts every
later key, so the `What` check is load-bearing, not a nicety.

## File

`production/contracts/<epic-slug>.md`, laid out as
`.claude/docs/templates/acceptance-contract.md`, produced by
`/contract-generator` during `/create-stories` and approved in its ask-once.
A retarget may store the same fields in another format — the aingineer
retarget uses `production/contracts/<epic>.yaml`; the fields below are the
portable part.

## Item fields

| Field | Rule |
|---|---|
| `Story` | The story's number (`003`) — half of the item's key. |
| `AC` | The criterion's number in that story's `## Acceptance Criteria` (`2`). |
| `What` | One observable claim, one sentence. "The shop panel shows exactly 6 slots, all inside the frame at 720p" — not "the shop looks right". |
| `Type` | The story's type: Logic, Integration, Visual/Feel, UI, Config/Data. |
| `Sensor` | From the vocabulary below. A sensor the project's runtime cannot run is not a sensor: the row reads `NOT SOURCEABLE — <sensor> is not runnable on <engine/kind>`, and the contract's verdict is PARTIAL — never a silent downgrade to prose. |
| `Threshold` | What passes, checkable as written: a number with a unit, a boolean on a named state, or a named reference comparison. "Looks good", "works", "responsive", "smooth" are not thresholds. A claim that cannot be made checkable reads `NOT SOURCEABLE — no checkable threshold for AC-N`. |
| `Reference` | What the claim is checked against. A Visual/Feel or UI row needs a **visual** reference — a screenshot or spec path — because that is what the sensor compares; a GDD or brief section is the source of the `What`, never the reference of a visual row. Other rows may cite a GDD section or a named test. A row whose reference cannot be sourced reads `NOT SOURCEABLE — no reference for AC-N`. |

The canonical phrasing of an unsourced row is
`NOT SOURCEABLE — <what> is not covered by <input>`; the three field rules give
its canonical instances for their fields (`no reference for AC-N`,
`<sensor> is not runnable on <engine/kind>`, `no checkable threshold for
AC-N`). Those instance strings are the row's verdict-facing form; the grammar
covers any other unsourced case.

## Sensor vocabulary

Shared across retargets; each runtime maps a sensor to what it can actually
run.

| Sensor | Means | In this framework |
|---|---|---|
| `visual-diff` | The rendered output matches the reference within the threshold | run-and-observe capture → retained image under `production/qa/evidence/[story-slug]/` → `/story-done` opens it and judges the row against its threshold |
| `unit` | The named test exists and passes when the suite runs | A test under the test root; the suite result is cited from a run that happened — the user relay, a CI log, or Completion Notes |
| `interaction` | A scripted input sequence produces the expected state | A retained run result covering the sequence; on the aingineer retarget, browser automation |
| `custom-cmd` | A named command exits 0 | From `project.yaml` `commands.*`, or the row names the command; the exit-code result is cited from a run that happened |
| `demo-200` | The built product answers HTTP 200 | **Retarget-only** — the aingineer gate. Not assignable here: a row carrying it is `NOT SOURCEABLE — demo-200 is not runnable here`; use `custom-cmd` |
| `lighthouse` | A perf or a11y budget is met by the audit | **Retarget-only** — web retargets with the tool wired. Not runnable here by default; same `NOT SOURCEABLE` rule, use `custom-cmd` |

Helpers in `.claude/scripts/` keep emitting observations, never verdicts —
the contract does not change that rule. The verdict is the skill flow's,
citing the sensor's evidence.

**Evidence at `/story-done`.** A row's verdict cites what its sensor can
actually produce here, and the framework's verification rule is unchanged:
story-done reports "test file present", never "test passes" — nothing there
runs a suite.

- `visual-diff`: the retained image, opened, judged against the row's
  threshold — the existing "seen on screen" semantics.
- `unit`: the named test file exists **and** a suite result is cited from a
  run that happened — the user relay (story-done's Asked mechanism), a CI
  log, or the story's Completion Notes. `/dev-story` tells the user to run
  the suite; it runs nothing, and its checkpoint carries no suite line.
  Existence alone is `UNTESTED` — it escalates by the gate table like any
  untested criterion — never COVERED.
- `custom-cmd`: the exit-code result cited from a run that happened — the
  user relay, a CI log, or Completion Notes — or the smoke report for
  Config/Data.
- `interaction`: a retained run result covering the scripted sequence;
  otherwise UNTESTED or asked.
- A sensor the project cannot run: the row is NOT ASSESSED with the reason
  named — never a silent prose downgrade.

## Per-row verdicts

`/story-done` verifies each row through its sensor and reports per row, in the
vocabulary it already uses:

- **COVERED** — the row's evidence (per "Evidence at `/story-done`" above)
  meets the threshold, and the verdict cites it: the test path plus the cited
  suite result, or the retained image and what was seen in it.
- **FAILS: [reason]** — the evidence contradicts the threshold. More
  actionable than an unknown; never demoted behind one.
- **NOT ASSESSED** — the row could not be evaluated: sensor unrunnable,
  reference missing, `NOT SOURCEABLE`, code root unresolved. Ranks **above**
  COVERED — a row that could not be checked has not established the claim —
  and **below** FAILS.
- **UNTESTED / DEFERRED** — existing story-done semantics, unchanged: untested
  escalates by the gate table; deferred means a playtest session.

## Author ≠ verifier

The agent that wrote a story does not issue its rows' pass verdicts. Here that
is the existing review depth, and the report's **Reviewed by** line keeps its
existing vocabulary: `/story-done` at `full` runs QL-TEST-COVERAGE and
LP-CODE-REVIEW; at `lean` the code-review question sets the value; at `solo`
(or a lean No) it reads `self, no independent review`. When the line reads
that, every per-row verdict must cite retained evidence — the citation is how
a row passes without a second reader. A claim about review depth that cannot
be sourced is a NOT ASSESSED row, not a confident one. (`/story-readiness`
carries the same boundary at QL-STORY-READY.) The aingineer retarget enforces
it structurally: its cold verifier is a separate session with its own endpoint.

## Tier policy

Keyed on `workflow` — the axis the skills read. `qa.level` governs tests, not
rows, and the two axes can disagree:

| Tier | Rows required |
|---|---|
| Every tier | Visual/Feel and UI criteria: sensor + threshold + reference. This is where the pain case lives — a retained screenshot is required at every `qa.level`. |
| `standard`, `full` | Every criterion: Logic/Integration → `unit` (or `custom-cmd`); Config/Data → `custom-cmd` (smoke); Visual/Feel and UI → `visual-diff` — or `custom-cmd` for a criterion that is a build/smoke check rather than a look. |
| `minimal` | The story's criteria are the spec: rows only for Visual/Feel and UI criteria; the rest stay prose. `/contract-generator` says so in its output — a skipped generation announces itself. |

**When `qa.level: minimal` and `workflow` is `standard` or `full`:** tests are
waived, so a `unit` row can never be satisfied — `/dev-story` orders no test
written. Logic/Integration rows take `custom-cmd` (the project's smoke
command) instead. Never emit a `unit` row into that combination: it is a row
guaranteed NOT ASSESSED, and the story can never reach COMPLETE.

## Backward compatibility

No contract file for an epic is today's behaviour at `/story-done` and
`/dev-story`: prose criteria, their existing verification, an announced
`Contract: none`. The contract is added structure; `/story-readiness`
enforces only what the tier policy above requires. The migration tax is real
and named here rather than discovered: an existing `standard`/`full` project's
stories flip READY → NEEDS WORK ("Contract rows resolve") until
`/contract-generator` runs for their epic. At `minimal`, only Visual/Feel and
UI stories are touched.

## Lifecycle

1. `/create-stories` Phase 4 drafts the stories; `/contract-generator`
   produces the epic's rows from the drafted criteria and any reference the
   user supplied.
2. The Phase 6 ask-once names the contract file with the stories.
3. `/dev-story` Phase 5 hands the programmer the story's rows: the threshold
   is the bar the implementation aims at; the sensor says how it will be
   checked.
4. `/story-done` verifies per row (sensor → evidence → verdict), retains the
   evidence, and reports the per-row table.
5. A `FAILS` row whose cause is knowledge — "I did not know the grid
   convention" — is a lesson, recorded per `.claude/docs/lessons-and-learning.md`.
   (The runtime write-back wiring is Phase 2 of the design; locally the
   closing flow records the lesson.)