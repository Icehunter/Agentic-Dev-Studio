---
paths:
  - "production/epics/**"
  - "production/contracts/**"
---

# Acceptance Contract Rows

Story criteria carry acceptance-contract rows; at `standard`/`full` every
criterion does, at every tier Visual/Feel and UI criteria do.
`.claude/docs/acceptance-contracts.md` is the authority — this rule is the
path-scoped summary for work inside `production/`.

- A row is `What` / `Type` / `Sensor` / `Threshold` / `Reference`, keyed
  (Story, AC) — the story's own criterion numbers. Rows are derived from the
  criteria as written, never enumerated.
- A threshold is checkable as written: a number with a unit, a boolean on a
  named state, or a named reference comparison. "Looks good" is not a
  threshold. A Visual/Feel or UI row needs a **visual** reference — a
  screenshot or spec path; a GDD section is the `What`'s source, not the
  reference.
- A row that cannot be sourced uses its field's canonical form —
  `no reference for AC-N`, `<sensor> is not runnable on <engine/kind>`, or
  `no checkable threshold for AC-N`; the grammar
  `NOT SOURCEABLE — <what> is not covered by <input>` covers any other
  unsourced case — never a guessed reference, never a silent downgrade to
  prose.
- A row that could not be checked is NOT ASSESSED: it ranks above a pass and
  below a known failure.
- The agent that wrote a story does not issue its rows' pass verdicts
  (coordination-rules rule 8).