# Lessons and the Learning Loop

How a failure becomes infrastructure, and how the framework improves itself
without being asked. Two halves: the lesson schema — what gets recorded when an
acceptance-contract row fails for a reason worth keeping — and the learning
loop, the limits on self-revision, and the evidence that the loop is working. Built on
`.claude/rules/agent-memory.md` (record the method, not the state) and
implementing the dev-studios side of
`docs/superpowers/specs/2026-12-20-harness-split-design.md`.

## Lesson schema

A lesson is recorded when an acceptance-contract row FAILS (or a story blocks)
and the cause is a convention or a knowledge gap — not a typo, not an access
problem.

| Field | Rule |
|---|---|
| `What was missed` | The false claim or unknown convention, one sentence. |
| `Contract row` | The (Story, AC) row that exposed it, or `N/A — [story/epic]`. |
| `Convention` | The rule, file or system involved — "GDD §4 formula variable naming", "the grid reference under `assets/refs/`". |
| `Lesson` | The method, not the state. "Check the reference's grid before approximating a palette" — not "the palette was wrong on 2026-12-20". |
| `Invalidated when` | What would make this lesson false. A reader with no other context must be able to tell whether it still holds. |
| `Date` + `Source` | When, and from which story, epic or run. |

Recording rules mirror `.claude/rules/agent-memory.md`: never record a
temporary absence as a durable fact; a lesson about a project state states
what invalidates it. A lesson is a method plus its invalidation condition —
never a verdict on a person, and never a substitute for the ask-first
protocol.

## Where lessons go

- **Convention-level** (applies across projects — a tool's behaviour, a format
  rule, a review convention) → personal memory. On the aingineer retarget:
  Honcho. In a plain dev-studios checkout: `.claude/agent-memory/`
  (gitignored, per-agent).
- **Product-level** (this repo's own history — what this codebase got wrong) →
  repo memory. On the retarget: Hindsight. Locally: `production/session-logs/`,
  the session audit trail that already exists.

The runtime wiring — aingineer writing these to Honcho and Hindsight — is
Phase 2 of the design; in a plain checkout, recording happens locally per the
two targets above.

## The learning loop

The loop the harness design calls the differentiator. In dev-studios it runs
as convention; the aingineer retarget runs it as runtime.

1. **Gap detection.** A failure whose cause is "I did not know X" is logged as
   a knowledge gap: the lesson schema above, marked `GAP`.
2. **Self-study.** Resolve the gap within bounds: read the pinned reference
   (`docs/engine-reference/`), the GDD section, a scratch build, the lesson
   store. Bounded by an iteration ceiling per gap (three is the proposal), no
   policy edits mid-study, and the study's output is a lesson — never a silent
   behaviour change.
3. **Self-deploy.** The learned revision goes where the lesson says — a
   reference note, a rule's guidance section, a skill's guidance section —
   within the allowlist below. "Auto-deploy" means no human approval step, not
   no verification: the revision is judged against the same standards it
   improves (a cold read where the tier has one), and it ships as a diff the
   user sees, never a silent edit.
4. **Quality signal.** Counting gap closures alone rewards a loop that deploys
   many weak revisions. Track the post-deploy regression rate: a deployed
   lesson that later shows up as a FAILS row on the same convention is a
   regression against the lesson, and the lesson is revised or retired.

## The allowlist (per project)

Each project declares what the learning loop may revise. The default for this
framework — a project may narrow it, never widen it, without an owner decision:

- **May revise:** `docs/engine-reference/**` notes (with version
  verification), rules' guidance sections, skills' guidance sections, the
  lesson store.
- **Never revises (human-gated):** the gate, the verifier, the
  acceptance-contract schema and sensor vocabulary, this allowlist itself,
  `.claude/hooks/`,
  `.claude/scripts/`, `project.yaml`, and anything whose change would move a
  verdict. Non-weakening additions only: a revision that lowers a threshold,
  waives a check, or narrows a verdict vocabulary requires a human.
- The line is derived, not enumerated by trust: **anything that produces or
  enforces a verdict sits on the never-revise side.**

## Evidence

The loop's proof is unprompted closure: over N runs, count gaps detected →
studied → deployed with no human in the loop, alongside the regression rate
above. A loop that only closes gaps it was told to close is a to-do list.