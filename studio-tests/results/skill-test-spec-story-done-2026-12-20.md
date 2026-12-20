# Skill Spec Test — /story-done

**Date**: 2026-12-20
**Spec**: studio-tests/skills/readiness/story-done.md
**Skill**: .claude/skills/story-done/SKILL.md
**Final verdict**: PASS (post-fix, verified by focused retest)

## First run (full spec)

**Verdict**: FAIL — Cases 2, 3, 7 FAIL; Cases 1 and 6 PARTIAL. Statics and all
7 protocol lines PASS. Case 9 (per-row verification against the contract) all
7 PASS — the rebuilt fixture is coherent and aligns exactly with SKILL.md "With
contract rows" + acceptance-contracts.md § Per-row verdicts.

Findings:

1. Cases 2/3/7 FAIL — the spec's "does not proceed to Phase 7 on its own"
   contradicted SKILL.md Phase 7, whose report+ask runs on every verdict
   ("Then ask, before writing anything"; on BLOCKED it recommends "Don't close
   yet"); only the file write is gated on an explicit choice. CONTRACT.md's
   "(file update)" parenthetical reconciles the two. **Adjudication: the spec
   was wrong** — reworded at three sites (:132, :152/:157, :291) to the skill's
   real mechanism: the menu appears, recommends "Don't close yet", and closing
   happens only on an explicit choice.
2. Case 1 PARTIAL — stale vocabulary: statuses "auto-verified / confirmed"
   (the skill's are COVERED / UNTESTED / FAILS / DEFERRED / NOT ASSESSED) and
   table column "Test" (the skill's is "Covered by"); the `Code Review:` line
   name (the skill's Completion Notes line is `Reviewed by:`).
3. Case 2 PARTIAL — no instruction produced the spec's expected "Recommend
   adding tests in a follow-up story" sentence.
4. Cases 3/7 PARTIAL — override-close recording: CONTRACT.md guarantees the
   override risk lands in Completion Notes, but the template's Criteria line
   ("[deferred items]") and Deviations line ("[None, or the advisory ones]")
   covered neither unevaluated criteria nor accepted blockers.
5. Case 6 PARTIAL — Phase 8's blocked branch named stories with blockers but
   never suggested clearing them.
6. Case 9 full-review variant wording self-contradictory (implementation files
   present vs "LP-CODE-REVIEW skips with no implementation file").

## Fixes

- Spec: five sites reworded (status vocabulary + column name; `Reviewed by:`;
   three Phase-7-entry assertions; Case 9 variant parenthetical — "the base
   fixture has none; LP-CODE-REVIEW skips without them").
- SKILL.md: template Criteria line names NOT ASSESSED criteria on an
   override close; Deviations line records overridden blockers and the risk
   accepted; guidance sentence — "the override risk lives in the notes, not
   only in the report"; untested/deferred criteria carry the follow-up-story
   recommendation; Phase 8 blocked branch names "the fix that would clear it
   where the verdict named one".

## Retest (focused on affected cases)

All seven items: **PASS** — verified against SKILL.md :163/:165-179 (vocabulary),
:369/:290-292 (Reviewed by), :348-355 + CONTRACT.md :60/:75 (entry gating;
`scope_changes` is in the default automation_always_ask list), :366/:377-380
(template + guidance), :426-427 (Phase 8), and review-gates.md :8-9/:34-35/:48
(Case 9 variant coherence). No new contradictions in edited regions.

## Notes

- Pre-existing nuance: SKILL.md:353 makes the autonomous always-ask conditional
  on the `automation_always_ask` line listing `scope_changes`, while spec :152
  and CONTRACT.md:75 state it unconditionally — they agree under the default
  config and would diverge only if a user removed `scope_changes` from it.