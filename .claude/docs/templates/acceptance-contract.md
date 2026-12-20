# Acceptance Contract: [epic name]

> **Epic:** [epic-slug] · **Generated:** [date] by `/contract-generator` ·
> **Tier:** [workflow] · **Verdict:** [COMPLETE | PARTIAL — N NOT SOURCEABLE]
>
> One row per checkable claim, keyed (Story, AC) — the story file's own
> criterion numbers. Thresholds are checkable as written: a number with a
> unit, a boolean on a named state, or a named reference comparison. "Looks
> good" is not a threshold. Schema and rules:
> `.claude/docs/acceptance-contracts.md`.

## Rows

| Story | AC | What | Type | Sensor | Threshold | Reference |
|---|---|---|---|---|---|---|
| [001] | [1] | [one observable claim] | [Logic] | [unit] | [named test passes: tests/unit/[system]/[file]] | [test path] |
| [001] | [2] | [observable claim] | [Visual/Feel] | [visual-diff] | [what must be true on screen, at what resolution] | [reference screenshot or spec path] |
| [003] | [1] | [observable claim] | [UI] | [visual-diff] | [layout / legibility bar] | [screenshot path — a visual row's reference must be visual] |

---

## NOT SOURCEABLE

[Each row the project cannot source, with its reason — the field's canonical
form: `NOT SOURCEABLE — no reference for AC-N`,
`NOT SOURCEABLE — <sensor> is not runnable on <engine/kind>`, or
`NOT SOURCEABLE — no checkable threshold for AC-N`; the grammar
`NOT SOURCEABLE — <what> is not covered by <input>` covers any other unsourced
case. These make the contract PARTIAL; `/story-done` reads them as NOT ASSESSED
until sourced. Never drop a row silently.]

---

## Notes

[Tier skips, announced by name: what stayed prose and why. Never blank where a
rule applies — blank means unchecked.]