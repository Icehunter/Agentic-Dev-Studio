# Skill Spec Test — /contract-generator

**Date**: 2026-12-20
**Spec**: studio-tests/skills/pipeline/contract-generator.md
**Skill**: .claude/skills/contract-generator/SKILL.md
**Final verdict**: PASS (post-fix, verified by focused retest + consistency fix)

First spec run for this skill (new in the acceptance-contract changeset).

## First run (full spec)

**Verdict**: PARTIAL — Case 5 assertion 2 and Case 6 Variant B PARTIAL; 0 FAIL.
5 statics, Cases 1–4 and 7, and all 8 protocol lines PASS. Two further notes
from the reviewer's Coverage section.

Findings:

1. Case 5-2 — the spec expects the rewrite of an uncheckable threshold to stay
   faithful to the criterion's observable intent; the skill mandated the
   rewrite-or-NOT-SOURCEABLE path with no fidelity guard (an invented number
   would satisfy a strict reading).
2. Case 6 Variant B — the spec expects the autonomous log entry to record the
   file and the verdict; the skill delegated to automation-modes.md, whose log
   format requires neither, so a correctly-followed run could log "wrote the
   contract" and fail the assertion.
3. Note — the BLOCKED path in Phase 3 did not state that Phase 4 is skipped,
   unlike the zero-rows path which does.
4. Note — the canonical-pattern phrasing was ambiguous against the schema's
   three field-rule instance strings.

## Fixes

- SKILL.md Phase 2: fidelity guard — "the rewrite preserves the criterion's
  observable intent — made checkable, never weakened: a number the criterion
  does not state is not yours to pick, and if the intent cannot be made
  checkable without one, the row is NOT SOURCEABLE."
- SKILL.md Phase 4: "In autonomous mode the log entry names the file and the
  verdict: the entry is the audit trail, and 'wrote the contract' names
  neither." (Compatible with automation-modes.md's fold-in rule — the contract
  write IS the decision logged.)
- SKILL.md Phase 3: BLOCKED bullet states "no file is written and Phase 4 is
  skipped — there is nothing to ask", symmetric with the zero-rows path.
- Canonical framing: the spec note (acceptance-contracts.md) was reworded first
  (instances are the canonical verdict-facing forms; the grammar
  `<what> is not covered by <input>` covers any other unsourced case). The
  retest then found the generator's own bullet still framed the grammar as
  universal — reframed instance-first, and propagated to the template
  (templates/acceptance-contract.md) and the rules file
  (.claude/rules/contract-rows.md). All four defining files agree.

## Retest (focused on affected cases)

Case 5 (fidelity), Case 6 Variant B (autonomous log), Case 3 (BLOCKED + skip):
**all PASS**. The residual item 4 fix was applied after the retest and verified
by grep across all four files; lint clean.

## Notes

- Case 7 (tests waived — `custom-cmd` never `unit`) passed first run: the M3
  waiver rule and its test coverage both hold.