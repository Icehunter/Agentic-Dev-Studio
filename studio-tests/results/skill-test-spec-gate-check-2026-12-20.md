# Skill Spec Test — /gate-check

**Date**: 2026-12-20
**Spec**: studio-tests/skills/gate/gate-check.md
**Skill**: .claude/skills/gate-check/SKILL.md (13 files; the change under test
was references/gate-production.md's new acceptance-contract Required Artifacts
item)
**Final verdict**: PASS (post-fix, verified by focused retest + precision pin)

## First run (full spec)

**Verdict**: PARTIAL — Case 8 only. Statics, Cases 1–7 and 9–10, and all 6
protocol lines PASS.

Finding:

1. Case 8 — the new acceptance-contract item contradicted gate-production.md's
   own minimal reduction. Side A: the item survives at minimal (its inline
   sentence states tier behavior; 2b-workflow-tier.md's "items not named keep
   their baseline status" — the drop enumeration never names it;
   acceptance-contracts.md requires Visual/Feel+UI rows at every tier). Side B:
   the reduction's blanket "everything else **drops**" (with "epics" in the
   enumeration) catches it. Case 8's fixture never defined the stories' criteria
   or `production/contracts/`, so under Side A a missing contract could block
   the expected PASS. The file reconciled nothing.

## Fixes

- gate-production.md: the minimal reduction explicitly exempts the item —
  "The acceptance-contract item is **not** dropped: at `minimal` it covers
  Visual/Feel and UI rows only, or the epic announced zero required rows
  (`.claude/docs/acceptance-contracts.md` requires those rows at every tier)" —
  identical to the item's inline minimal sentence.
- Spec Case 8: fixture clarified (the three stories are none of them
  Visual/Feel or UI — zero-rows holds, no contract file required); a variant
  added (one story `Type: UI` with a visual criterion, no contract file); a
  fourth assertion added (the item is evaluated at minimal).

## Retest (focused on Case 8 + the contradiction)

Contradiction resolution: **PASS** — the item is addressed by name, keeps
baseline (blocking) status, and all three sources state the identical rule.
All four Case 8 assertions **PASS** (VS items drop; current-build checks carry
the verdict; floor read via `artifact-check.sh --path minimal` — script supports
`--path`, catalog `paths.minimal` confirms; the contract item evaluates as
fixed).

One precision flag from the retest, applied: the variant originally said "the
verdict is not PASS" — true but compatible with a wrong CONCERNS. The item is a
required/blocking artifact (no "recommended, not blocking" marker), and FAIL is
evaluated first, so the variant pins "**the verdict is FAIL** (FAIL is
evaluated first, as in Case 2 — not CONCERNS)".

## Coverage observation

No dedicated case exercises the acceptance-contract item; Case 8's new variant
and assertion are the covering coverage. If the item grows (more tiers, more
sensors), add a dedicated case.