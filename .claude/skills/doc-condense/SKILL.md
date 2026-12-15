---
name: doc-condense
description: "Move review history and superseded material out of one approved design document while preserving its current requirements and acceptance criteria."
argument-hint: "<design-document.md>"
user-invocable: true
disable-model-invocation: true
allowed-tools:
  - Read
  - Glob
  - Grep
  - Edit
  - Write
  - AskUserQuestion
  - 'Bash(git status --short*)'
  - 'Bash(git diff *)'
  - 'Bash(git branch --show-current)'
model: opus
---

# Condense an approved design document

## Phase 1: Establish the baseline

Take exactly one project-relative Markdown path. Use an approved design
document or art bible, or an accepted ADR. If its recorded status and review
history do not establish approval of the current text, stop. Run this as a
separate change from the approving review, on a dedicated branch. If the
document or any intended destination already has unrelated local changes,
stop and report the affected paths.

Locate headings with Grep and read bounded sections. Record the baseline line
count, supersession markers, and exact active acceptance-criterion IDs and
their text. Preserve active rules, formulas, values, ranges, conditions, source
and citation statuses, incoming-debt metadata, and the complete Summary
section verbatim, including its layout.

## Phase 2: Propose the moves

For each proposed move, identify the source section, the exact passage,
where it will go, and any incoming references that need updates.

- Archive a superseded passage only if a subsequent completed review left the
  supersession in place. Confirm which current rule replaces it. Search
  design docs, ADRs, registries and review logs for remaining live use by
  identifiers, distinctive wording, and relevant spelling, case and accent
  variants. Record the search, scope and result. If live use, review history
  or reusable reasoning is uncertain, leave the passage in place.
- Move procedural review narrative and dated measurements to the review log
  or archive verbatim. Keep the applicable result and its validity conditions
  in the current text.
- Move a copied decision to the review log and leave its decision ID and a
  link to the authoritative record. For repeated passages, keep one complete
  active occurrence and replace the others with links to it.

Use the project's existing archive and review-log conventions. For GDDs, use
`design/gdd/archive/<document>-archive.md` and the usual review log in
`design/gdd/reviews/`. For other documents without a convention, use `archive/`
and `reviews/` alongside the document. Keep every destination inside the
project. Put the
archival date and replacement reference next to each superseded passage,
outside its verbatim text. Keep one archive pointer per group in the source.

Present the move list and ask for explicit approval before editing anything.
If any acceptance criterion, active requirement or approval status would
change, stop and route that change through the document's normal review.

## Phase 3: Apply and verify

Write the destination passages first, then remove their verified copies
from the source and update the identified references. Leave unchanged content
alone. After each section, confirm the source pointer resolves and the
destination contains the exact moved text.

Review the final diff against the baseline. Verify that each planned move
has its destination, active acceptance IDs and text match, and the protected
content and approval status are unchanged. Keep earlier review receipts as
historical evidence and let their normal checks report content changes. Use bounded reads to resolve
uncertainty before reporting completion. If a check fails and the approved
move cannot be corrected, report the incomplete check and stop.

Return a review-ready summary with before and after line and supersession
marker counts, the active acceptance IDs, each moved passage and destination,
search evidence for each retired passage, and every updated reference.
