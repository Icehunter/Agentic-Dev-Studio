# /review-all-gdds — Phase 1: Load Everything

> Part of `/review-all-gdds`. `SKILL.md` names when to read this file; the settings it
> resolved and the rules under its later headings still apply here.

## Phase 1: Load Everything

**In this file:**

- Phase 1a — L0: Summary Scan (fast, low tokens)
- Phase 1b — Registry Pre-Load (fast baseline)
- Phase 1c — L1/L2: Section Load

### Phase 1a — L0: Summary Scan (fast, low tokens)

Before reading any full document, use Grep to extract `## Summary` sections
from all GDD files:

```
Grep pattern="## Summary" glob="design/gdd/*.md" output_mode="content" -A 5
```

**Fail open on a missing Summary.** Establish the denominator: glob
`design/gdd/*.md` and count **N**. A scan matching fewer than N means those GDDs
predate `## Summary` — never treat an absent Summary as a system out of scope.
A zero-match scan means "no GDD carries a Summary yet", not "nothing to review".
This review is holistic and loads its in-scope GDDs regardless (see Phase 1c);
the Summary scan only builds the manifest and narrows `since-last-review`, it
never shrinks the review set.

Display a manifest to the user:
```
Found [N] GDDs. Summaries:
  • combat.md — [summary text]
  • inventory.md — [summary text]
  ...
```

For `since-last-review` mode, compute the scope deterministically instead of
reasoning through git history:

```
Bash: bash .claude/scripts/review-scope.sh
```

It prints `PRIOR_REVIEW:`, a `CHANGED:` list, and a `DEPS ...:` list of each
changed GDD's declared dependencies. Use those lists as the scope — the
dependency lines are already the "Key deps" expansion, so no second pass is
needed. If `PRIOR_REVIEW: NONE`, a full review is required; fall back to `full`
mode.

Show the user which GDDs are in scope based on summaries before doing any full
reads. Only proceed to L1 for the `CHANGED` set plus the GDDs named on the
`DEPS` lines.

### Phase 1b — Registry Pre-Load (fast baseline)

Check the entity registry with `bash .claude/scripts/registry.sh list entities`.
If it has entries, use their names and references as the conflict baseline.
Search the in-scope GDDs for registered names. Use
`bash .claude/scripts/registry.sh get <name>` for the exact values and source
of matching entries before raising a conflict.

If the registry is empty or absent: proceed without it. Note in the report:
"Entity registry is empty. Consistency checks rely on the scoped GDD sections.
Run `/consistency-check` after this review to populate the registry."

### Phase 1c — L1/L2: Section Load

Read whole (small, and every part is used):

1. `design/gdd/game-concept.md` — game vision, core loop, MVP definition (or
   `design/game-brief.md`, the one-page brief that replaces it at `rigor: minimal` —
   pitch, core loop, Features list)
2. `design/gdd/game-pillars.md` if it exists — design pillars and anti-pillars
3. `design/gdd/systems-index.md` — authoritative system list, layers, dependencies, status

Read each document by section: find the headings with the Grep tool (pattern `^#`,
content mode) and Read those ranges with offset and limit. A document read whole
is read in ranges the same way, since a whole-file Read over 40 KB is refused.

Then, for **every in-scope system GDD**, load the sections this review actually
consumes — **not the whole file**:

List headings per GDD with `bash .claude/scripts/md-section.sh list <file>`.
Read the Dependencies, Detailed Rules or Detailed Design, Formulas, Tuning
Knobs, Acceptance Criteria and Player Fantasy ranges. Split long ranges into
bounded batches and retain their evidence and citations.

That list is not a guess — it is exactly the union the Parallel Execution
contract below already enumerates: Phase 2 needs Dependencies, Detailed
Design/Rules, Formulas, Tuning Knobs and Acceptance Criteria; Phase 3 needs
Player Fantasy and progression/reward structure. Overview is narrative restated
by the Summary this skill already scanned in Phase 1a, and Edge Cases feeds no
checklist item here (`/design-review` owns per-GDD completeness). Loading them
put content in three context windows — this one and both sub-agents' — that no
checklist item ever read.

Accept **either** `## Detailed Rules` or `## Detailed Design`; the design standard
and the GDD template disagree on the name and they denote the same section.

Follow a scanned cross-reference to the named source range. A GDD with
**zero** recognized headings still belongs to the review. Report the legacy
layout, search for rules relevant to the checklist and review the
unstructured text in bounded ranges if needed to establish coverage.

Report: "Loaded [N] system GDDs covering [M] systems. Pillars: [list]. Anti-pillars: [list]."

If fewer than 2 system GDDs exist (count the files present; an empty one is handled under NOT ASSESSED in Phase 5, not here), stop:
> "Cross-GDD review requires at least 2 system GDDs. Write more GDDs first,
> then re-run `/review-all-gdds`."

---
