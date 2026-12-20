# Skill Spec Test — /create-stories

**Date**: 2026-12-20
**Spec**: studio-tests/skills/pipeline/create-stories.md
**Skill**: .claude/skills/create-stories/SKILL.md
**Final verdict**: PASS (post-fix, verified by focused retest)

## First run (full spec)

**Verdict**: PARTIAL — 0 FAIL; 3 PARTIAL (Case 1, Case 7, Protocol line 3); all statics PASS.

Findings:

1. Case 1 / Protocol line 3 — the skill's only explicit "Then ask" sentence sat
   inside the paragraph opening "At `minimal`"; at standard/full the phase text
   never explicitly instructed the ask-once step (it rested on the phase title,
   the checklist, and CLAUDE.md).
2. Case 7 — the Phase 6 Contract line carried only the NOT SOURCEABLE count
   ("PARTIAL — N NOT SOURCEABLE"); the spec expects the verdict shown "with the
   reason" and "names the unsourced row". The generator lists each row with its
   reason (Phase 3), but create-stories never surfaced the listing.

## Fixes

- SKILL.md Phase 6: the ask split into its own tier-agnostic paragraph —
  "Then ask — at every tier —:" — clear of the minimal-list-format paragraph.
- SKILL.md Phase 6: on a PARTIAL verdict, each NOT SOURCEABLE row gets one line
  under the Contract line — `[Story] · AC-[N] — [reason]` — so the list names
  the unsourced rows, not just their count.

## Retest (focused on affected cases)

Case 1 ask, Case 7 naming, Protocol line 3: **all PASS**. Consistency sweep: no
new contradictions — the PARTIAL note is gated on a PARTIAL verdict (cannot fire
on the zero-rows branch), the qa.level-minimal test-waiver line and Cases 3/5/6/8
flows untouched; grep confirms :309 is the only story-write ask in the file.

## Notes

- Pre-existing, cosmetic: the spec says "Step 2"/"Step 5" (:267/:315) where the
  skill says "Phase" — vocabulary only, no assertion affected.
- Follow-up (coverage, not correctness): Cases 3/5/6 do not assert the Phase 6
  Contract line; Cases 1/7/8 cover the contract paths.