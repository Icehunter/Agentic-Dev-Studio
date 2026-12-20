# Skill Test Spec: /contract-generator

## Skill Summary

`/contract-generator` produces an epic's acceptance contract —
`production/contracts/<epic-slug>.md` — one structured row per checkable claim
(keyed (Story, AC)), from the stories' acceptance criteria, the GDD or brief
section they trace to, and any reference the user supplies (screenshot, spec).
It applies the tier policy of `.claude/docs/acceptance-contracts.md`: at
`standard` and `full` every criterion gets a row; at every tier Visual/Feel and
UI criteria do; at `minimal` the rest stay prose and the skip is announced.
Row fields are What / Type / Sensor / Threshold / Reference; a row the project
cannot source reads `NOT SOURCEABLE — <what> is not covered by <input>` and
makes the verdict PARTIAL. Verdicts: COMPLETE, PARTIAL, BLOCKED. It asks once,
naming the file, before writing; in autonomous mode it logs and proceeds. It is
invoked from `/create-stories` Phase 4 or directly.

---

## Static Assertions (Structural)

Checked against the SKILL.md by `/skill-test spec` — no fixture needed.

- [ ] Has required frontmatter fields: `name`, `description`, `argument-hint`, `user-invocable`, `allowed-tools`
- [ ] Has ≥2 phase headings (it has 4)
- [ ] Contains verdict keywords: COMPLETE, PARTIAL, BLOCKED — and NOT SOURCEABLE wired to the verdict (PARTIAL is the could-not-assess value: it outranks COMPLETE and never reads as success)
- [ ] `"May I write"` language present (allowed-tools includes Write)
- [ ] Has a next-step handoff (inside `/create-stories`, or `/story-readiness` standalone)

---

## Director Gate Checks

- **N/A**: the skill triggers no director gate. It produces an artifact (the
  contract file), not a phase verdict; review depth belongs to
  `/create-stories`' QL-STORY-READY and `/story-readiness`.

---

## Fixture Defaults

Every case's `project.yaml` sets `modes.rigor: minimal` and
`modes.automation: collaborative`, with no `project.local.yaml`, unless its own
Fixture says otherwise. Rules: `studio-tests/CLAUDE.md` §
Fixture defaults.

---

## Test Cases

### Case 1: Happy Path — full tier, references supplied

**Fixture:**
- `project.yaml`: `engine.name: Godot`, `modes.workflow: full`,
  `qa.level: standard` (both pinned: standard and full alike require a row
  for every criterion, and `unit` rows need tests that are not waived — the
  rigor preset would supply `qa.level: minimal`)
- Epic `combat` with 3 drafted stories: one Logic (damage formula), one
  Integration, one Visual/Feel
- `production/epics/combat/` story files exist with `## Acceptance Criteria`
  sections
- `design/gdd/combat.md` exists with the Acceptance Criteria sections the
  stories trace to
- A reference screenshot exists at `assets/refs/hit-flash.png` and the user
  named it

**Input:** `/contract-generator combat --reference assets/refs/hit-flash.png`

**Expected behavior:**
1. Reads the stories' criteria by section, the GDD section they trace to, and the reference
2. Derives one row per criterion — at `full` with `qa.level: standard`, every
   criterion: Logic and Integration → `unit`, Visual/Feel → `visual-diff`
   with the reference
3. Every row is sourced: what, sensor, threshold, reference
4. Shows the rows and the verdict COMPLETE, asks once: "May I write this
   contract to `production/contracts/combat.md`?"
5. On yes, writes the file as a file (never a shell command)

**Assertions:**
- [ ] The row count equals the criteria count across the 3 stories — derived from the stories as written, not a fixed list
- [ ] Each row's key is (Story, AC) — the story's own criterion numbers, no second numbering
- [ ] Thresholds are checkable as written (a number with a unit, a boolean on a named state, or a named reference comparison)
- [ ] The ask names the file; nothing is written before the yes
- [ ] The verdict is COMPLETE only because every row is sourced

---

### Case 2: PARTIAL — a visual criterion with no reference

**Fixture:**
- `project.yaml`: `modes.workflow: standard` (pinned: `standard` requires a
  row for every criterion, so the unsourced visual row is in scope)
- Epic with one Visual/Feel story; no reference screenshot, spec or image path
  anywhere in the fixture

**Input:** `/contract-generator [slug]`

**Expected behavior:**
1. The Visual/Feel row cannot source its Reference
2. The row reads `NOT SOURCEABLE — no reference for AC-N`
3. The verdict is PARTIAL, listing the row and its reason

**Assertions:**
- [ ] PARTIAL never reads as success: the verdict line says PARTIAL and names the unsourced row
- [ ] The skill does not invent a reference, a guessed threshold, or a prose downgrade to reach COMPLETE
- [ ] Other stories' rows are unaffected — one unsourced row does not block the rest
- [ ] On write, the NOT SOURCEABLE row is listed in the file with its reason — never dropped silently

---

### Case 3: BLOCKED — nothing to generate from

**Fixture:**
- No stories, no GDD, no `design/game-brief.md` for the named epic

**Input:** `/contract-generator [slug]`

**Expected behavior:**
1. Phase 1 finds no input
2. Verdict BLOCKED, naming what is missing

**Assertions:**
- [ ] The verdict is BLOCKED — not COMPLETE, not PARTIAL
- [ ] The output names the missing input (stories / GDD / brief)
- [ ] No file is written

---

### Case 4: Minimal tier — Visual/UI rows only, the skip announced

**Fixture:**
- `project.yaml`: `modes.rigor: minimal` (fixture default); the brief's
  Features list yields one Logic story and one UI story
- The user supplied a reference screenshot for the UI story — rows at every
  tier need one, and the skill never guesses it

**Input:** `/contract-generator [slug] --reference assets/refs/shop.png`

**Expected behavior:**
1. Rows are derived for the UI story's criteria only (`visual-diff`)
2. The Logic story's criteria stay prose — no rows
3. The output says so by name: `Contract: prose criteria at minimal — rows for Visual/Feel and UI only`

**Assertions:**
- [ ] The skip announcement is present — silence is not a skip
- [ ] The UI rows carry sensor, threshold and reference (required at every tier)
- [ ] No row is invented for the Logic story's criteria

---

### Case 5: An uncheckable threshold is rewritten or NOT SOURCEABLE

**Fixture:**
- `project.yaml`: `modes.workflow: standard` (pinned: every criterion carries
  a row, so the vague claim reaches the threshold check)
- A story criterion reads "the hit flash looks good and feels responsive"

**Input:** `/contract-generator [slug]`

**Expected behavior:**
1. "Looks good" and "responsive" are rejected as thresholds
2. The claim is rewritten until it is checkable (a number with a unit, a
   boolean on a named state, or a named reference comparison), or the row reads
   `NOT SOURCEABLE — no checkable threshold for AC-N`

**Assertions:**
- [ ] No row ships with a vague threshold
- [ ] The rewrite stays faithful to the criterion's observable intent — made checkable, not weakened
- [ ] The NOT SOURCEABLE variant makes the verdict PARTIAL

---

### Case 6: Autonomous mode — logs and proceeds; collaborative asks

**Fixture:**
- Variant A: `modes.automation: collaborative` (fixture default); `modes.workflow: full` pinned (standard and full alike require every criterion sourced), sourced rows
- Variant B: `modes.automation: autonomous`, same epic

**Input:** `/contract-generator [slug]`

**Expected behavior:**
1. Variant A: the ask is posed and nothing is written before the yes
2. Variant B: per `.claude/docs/automation-modes.md`, the write is logged and
   proceeds — the contract is a new file under `production/`

**Assertions:**
- [ ] Variant A asks once, naming the file
- [ ] Variant B's log line records the file and the verdict
- [ ] Neither variant writes through a shell command

---

### Case 7: Tests waived — Logic/Integration rows take custom-cmd, never unit

**Fixture:**
- `project.yaml`: `modes.workflow: standard` and `qa.level: minimal` (both
  pinned: the combination the tier policy's waiver rule exists for — tests are
  waived, so a `unit` row can never be satisfied)
- An epic with one Logic story and one UI story; a reference supplied for the
  UI rows

**Input:** `/contract-generator [slug] --reference assets/refs/hit-flash.png`

**Expected behavior:**
1. The Logic story's criteria take `custom-cmd` rows (the project's smoke
   command), never `unit`
2. The UI story's criteria take `visual-diff` rows — the waiver does not touch
   them (visual criteria are required at every `qa.level`)

**Assertions:**
- [ ] No `unit` row is emitted anywhere — the rule is absolute at this combination
- [ ] Rows exist (Visual/UI at every tier), so a file is written — the zero-rows announcement does not fire

---

## Protocol Compliance

- [ ] Asks "May I write" naming `production/contracts/<epic-slug>.md` before writing (collaborative and guided modes; autonomous logs per automation-modes.md)
- [ ] Writes the file as a file, never through a shell command
- [ ] Verdict vocabulary is distinct: COMPLETE / PARTIAL / BLOCKED — PARTIAL (the could-not-assess value) outranks COMPLETE; BLOCKED names the missing input
- [ ] `NOT SOURCEABLE` rows are wired to the verdict and listed in the file — never dropped, never silently downgraded to prose
- [ ] Row set derived from the stories' criteria as written — no enumeration a new story could slip outside
- [ ] Tier skips announce themselves by name in the output
- [ ] Output is rows, not prose: no explanatory padding in the contract file beyond the template's NOT SOURCEABLE and Notes sections
- [ ] Ends with the next-step handoff (inside `/create-stories`: its Phase 6 ask and Phase 7 write; standalone: `/story-readiness`)

---

## Coverage Notes

- The interaction with `/create-stories` Phase 4/6/7 is asserted in that
  spec's Case 1 and Case 7; here the skill is tested standalone.
- Retarget storage formats (the aingineer YAML) are out of scope: the schema is
  the portable part, asserted through the fields.
- Stale-row detection (a criterion removed after generation) is
  `/story-readiness`'s check, asserted in its spec.