# Skill Spec Test — /story-readiness

**Date**: 2026-12-20
**Spec**: studio-tests/skills/readiness/story-readiness.md
**Skill**: .claude/skills/story-readiness/SKILL.md
**Final verdict**: PASS (post-fix, verified by focused retest)

## First run (full spec)

**Verdict**: FAIL — Case 7a FAIL; Cases 9 and 10 PARTIAL. 65 of 68 assertions
PASS plus the floor check; statics and all 6 protocol lines PASS.

Findings:

1. Case 7a FAIL — the routing assertion ("routes to `/create-epics [layer]` then
   `/create-stories [epic-slug]`") modeled the standard/full two-step route
   without pinning a tier; the fixture defaulted to minimal, where the skill
   routes to `/create-stories` only.
2. Case 9-1 PARTIAL — a deprecated TR-ID's Fix was update-only ("point the
   story at the current requirement"); the spec expects update-or-remove, which
   matters precisely for deprecated requirements that have no current one.
3. Case 10-6 PARTIAL — the stale-row clause said "NEEDS WORK — regenerate"
   without naming `/contract-generator` or the row-naming the spec asserts.
4. Extra (skill-side, pre-existing): "Enough acceptance criteria" named only
   `ac_below_min` while story-facts.sh:257 also emits `no_ac_section`; the
   Deprecated/Superseded ADR fix assumed a successor exists.

## Fixes

- Spec: Case 7a fixture pins `modes.workflow: standard` with the reason per the
  fixture-pin convention; the assertion carries the tier-conditional clause.
- SKILL.md: TR-ID fix reads "point the story at the current requirement, or
  remove the reference if the requirement is gone"; the stale-row clause reads
  "NEEDS WORK — regenerate (`/contract-generator`), naming which row is
  stale"; the AC item names both `ac_below_min` and `no_ac_section`; the ADR fix
  gained a no-successor branch (remove the story's ADR reference, or accept a
  replacement through `/architecture-decision`).

## Retest (focused on affected cases)

Case 7a (all three assertions), Case 9, Case 10's stale-row variant, and both
extra regions: **all PASS**. `story-facts.sh` rule names verified (:253, :257 —
complementary failure modes). Contradiction sweep across the four edited
regions and all other cases: none.

## Notes

- Pre-existing, out of scope: `Superseded` with no successor named has no
  defined fix (a malformed-data state the spec does not test). Case 2's expected
  fix-text wording differs from the skill's ("/architecture-decision accept …")
  — same substance, assertion passes. Spec prose carries stale section numbering
  ("Section 7"/"Phase 8"/"Section 5 template") — no assertion affected.