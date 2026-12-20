# Harness split: contract-gate enforcement across conduit, aingineer, dev-studios

Date: 2026-12-20. Status: revised after adversarial review — the capture
audit, the flywheel claim, the self-deploy policy, and the platform facts were
corrected against the real repos. Architecture stands; build approval pending.

## Intent and why

The pain case (from the 2026-12-20 Open WebUI discussion, exported to
`~/Downloads/conversation-export-self-learning-harness.md`): a screenshot plus a
description goes to a frontier model through a chat-style CLI, and what comes
back is either half-built — not meeting the bar — or plainly broken. The cause
is not the model's intelligence. It is that nothing between the model and the
owner holds it to a bar. The CLI decides when it is done; "all tests passed"
in prose is worthless.

The ambition behind it: one system that **owns a goal against a standard**. It
finds or defines what "done, good" means, works toward it, tests against that
standard rather than against "did it run", reflects on the gap, and — when the
gap is knowledge — goes and studies it before shipping. It judges itself before
anything reaches the owner, and "I do not know X yet, and I need X to hit this
bar" becomes something it acts on. That is the self-directed learning the
export calls the differentiator. Whether a "real intelligence" emerges from
this is genuinely open; what is buildable is the loop above, and the evidence
is whether it keeps closing its own gaps unprompted over time.

The key finding of this design pass: **the harness is not greenfield.** Across
three repos the owner already runs, most of the skeleton exists — though
enforcement is partial (conduit's flywheel is off by default; the history plane
is deployed but not wired). This doc's job is to assign each piece a home,
specify the missing half, and keep the trust boundaries the existing systems
already depend on.

| Piece (from the export) | Already exists | Where |
|---|---|---|
| Thin orchestrator between user and model | yes — worker loop, queue, recovery | `aingineer` `src/brain/` |
| Cold auditor (second model, clean context) | yes — fresh session, own endpoint, no author context | `aingineer` `src/brain/verify.ts` |
| "Author is never the verifier" gate | yes — deterministic driver code | `aingineer` `src/brain/gate.ts` |
| In-CLI completion enforcement | yes — completion-gate blocks on failed checks | `conduit` `internal/app/` |
| Training-data flywheel (approach 3) | yes — episode ledger, SFT/DPO export, human labels | `conduit` `docs/training.md` |
| Household access ("anyone in the house") | yes — intake form, single-household service | `aingineer` |
| History plane (Honcho + Hindsight) | deployed on the rack, **not wired to aingineer** | rack `192.168.0.84` |
| Contract generator (screenshot + description → rubric) | **no** | — |
| Sensors beyond "demo answers 200" (visual diff, perf, interactions) | **no** | — |
| Lesson write-back from failures | **no** | — |
| Learning loop (gap → study → self-deploy) | **no** | — |

## Goals

- One harness spanning the existing ecosystem. No new runtime, no new app.
- Fix the pain case first: screenshot + description in, acceptance contract
  out, build/test/reflect until the contract passes. The output ships or fails
  against the contract — never against vibes.
- Shareable setup: the repo-agnostic patterns live in dev-studios (MIT).
  aingineer pulls them through `scripts/studio-sync.sh` — a dry-run diff of
  upstream against its vendored CCGS 1.3.0 snapshot — plus a per-skill triage
  (`new`/`upstream-only` adopted, `override-conflict` hand-merged: of 27, 11
  took upstream rules and 16 kept their text, `excluded`), applied by hand in
  merge stories. The script's pinned SHA is still a placeholder and the
  recorded triage ran against the vendored overlay with no network, so the live
  upstream path is not currently wired. New patterns here reach aingineer as
  reviewable candidates, not automatically — and aingineer's `.claude/` is
  guarded free of game terms (`tests/team.test.ts`), so game-adjacent material
  is triaged on its merits, never assumed.
- Household reach: the runtime is aingineer on the rack, beside Honcho and
  Hindsight, reachable by anyone in the house.
- Beyond websites: sensor coverage for Tauri desktop apps and wgpu games, not
  just web demos.
- Team coherence: the conventions are baked into the shared layer
  (`.claude/docs/`, `.claude/rules/`, coordination-rules) so the 49-agent dev
  team and every kind inherit them natively — routed through the existing
  skills, not opted into via a separate pack.
- Evidence over vibes: every phase has a prove-it-works test before it counts
  as done.

## Non-goals

- No new orchestrator. aingineer's worker is the orchestrator.
- No rebuild of the cold auditor (`verify.ts` is one) or of the training-data
  flywheel (`conduit` episodes are one).
- No change to conduit. It is the hands layer; the harness sits above it, not
  inside it.
- No fine-tuning in this phase. The flywheel records from day one; the
  distillation decision is deferred.
- No public/multi-tenant hosting of aingineer. It stays a private household
  service; only the *patterns* derived from dev-studios are shared.

## Anti-goals (failure even if it "works")

- **A harness that is only prose.** A contract file the gate never reads is a
  failure even if it ships. (Mirrors the kind-packs anti-goal.)
- **Weakening author-≠-verifier.** The harness must not let the agent that
  wrote a story be the one that judges it. `gate.ts` and `verify.ts` invariants
  hold.
- **Unbounded self-modification.** The learning loop auto-deploys within a
  per-project allowlist (each product declares what it may revise).
  aingineer's self-improvement auto-deploys **what the allowlist permits,
  except mechanism changes** — it is not unconditional. "Auto-deploy" means
  *no human approval step*, not *no verification*: a self-improvement is judged
  by a cold session (separate endpoint, no author context — the `verify.ts`
  mechanism) before it deploys, so author-≠-verifier holds. The exclusion list
  must **inherit and extend** the surface `promote-push.ts` already gates behind
  owner sign-off (`Jenkinsfile`, `deploy/`, `compose.yaml`, `docker/`,
  `Dockerfile`, `.claude/settings*`, `.claude/hooks/`) — the learning loop must
  not invent a parallel list that could auto-deploy infra changes the current
  mechanism blocks. The gate, the verifier, the contract format, and the
  allowlist itself are always human-gated. And a cold read of a *prose*
  revision is a plausibility check, not a proof: auto-deploy is restricted to
  **non-weakening additions**, and any change to a threshold is human-gated.
- **Re-litigating settled decisions downstream.** The export's decision table
  is settled; later docs implement it, they do not reopen it.

## Constraints

- aingineer runs in `automation: autonomous` — "agents never ask; they record
  assumptions in `production/assumptions.md` and continue." Its anti-goal is
  "stopping to ask a person a question mid-epic." The contract-approval step
  therefore lives at **intake**, not mid-epic (see Resolved tensions).
- `verify.ts` is a fresh headless session with its own endpoint
  (`AINGINEER_VERIFY_LLM_*`) whose prompt carries nothing from the author's
  session. `gate.ts` is deterministic driver code; agent sessions only write or
  repair `production/demo.yaml` and the product. Extend both; do not replace.
- conduit's completion-gate and episode ledger exist in-CLI, but recording and
  enforcement **default to off** (`docs/training.md`) and are repository opt-in.
  The harness must not duplicate them or bypass the ledger, and must not assume
  they are on.
- dev-studios rule: helpers in `.claude/scripts/` "emit observations, never
  verdicts." This harness deliberately produces verdicts, so its verdict-
  producing sensors live in aingineer's driver code. dev-studios ships the
  *spec and convention* only.
- Honcho (personal memory) and Hindsight (repo memory) are deployed on the
  rack server (`192.168.0.84`) beside aingineer. Lesson write-back targets
  them. aingineer has no Honcho/Hindsight integration today (verified: zero
  references in `src/` and `docs/`).
- The source manifest ("The Harness Is the Machine") is inspiration, not
  authority: its model names and stats (18% → 89%) are invented. Take the
  seven invariants and the brain/hands/history separation; quote no numbers.
- aingineer is private and never released (its design spec). Patterns derived
  from dev-studios are MIT-shareable. Keep the two clean: aingineer code stays
  private; the harness *conventions* live here.
- The harness is **model-agnostic**: it configures its model endpoint rather
  than hardcoding a provider. Current default is the local Qwen box at
  `192.168.0.71:1240`.
- The harness builds **more than websites**: Tauri desktop apps
  (Windows/macOS/Linux) and wgpu games are in scope. Sensor capture must be
  engine- and platform-aware, and the rack (Linux) must not assume the target
  renders there. A Windows build machine is known to exist in the household
  (owner infrastructure, not documented in aingineer) — **confirm its role and
  reachability before Phase 1 non-web work**; cross-machine capture (SSH,
  sidecar, or WinRM) is an open design point, not a solved clause (see Open
  questions).

## The split

| Layer | Repo | Role | Status |
|---|---|---|---|
| Enforcement + data | **conduit** | In-CLI completion-gate, episode/training flywheel, role routing | Available, off by default; untouched |
| Household runtime | **aingineer** | Orchestrator, cold verifier, demo gate, queue/recovery, intake | Extended |
| Shareable patterns | **dev-studios** | Contract schema, sensor spec, auditor definition, lesson schema, learning-loop doc | New (this pack) |

Why this split: each piece already has a natural home with the right trust
boundary. conduit is the **hands** — enforcement inside the CLI, plus the data
flywheel. aingineer is the **household service** on the rack — unattended,
queued, recoverable, reachable by the house. dev-studios is the **shareable
source** that aingineer syncs from (`studio-sync.sh` + triage), so a pattern
lands here once and reaches aingineer — and anyone else who adopts the setup —
as a reviewable candidate.

The export's three approaches map onto this: the **contract-gate harness** and
the **self-driving loop** are aingineer extensions; the **self-training
flywheel** is conduit's existing ledger, recorded from day one as a byproduct.

### Alternatives rejected

- *Build the harness inside conduit.* Rejected: conduit is a CLI (the export's
  "hands"); the harness must sit between the owner and the CLI, and must serve
  the household unattended, which a terminal TUI cannot.
- *Build a fourth, standalone orchestrator.* The export settled "thin custom
  orchestrator (Python or TypeScript)"; this doc reframes that row rather than
  reopening it — the orchestrator it describes already exists as aingineer.
  Rejected: aingineer already is one, with queue, recovery, retry ceiling, cold
  verifier and household intake. A new runtime would duplicate all of it and
  orphan the rack deployment.
- *Put everything in dev-studios.* Rejected: dev-studios is a template that
  ships as someone's project; a personal/household runtime does not belong in
  it. Only the shareable patterns do.

## Harness architecture (the loop)

```
intake  (plain prose + optional screenshot/reference)
   |
contract generator  ->  acceptance-contract file (checkable rubric)
   |   [the one human step: approve at intake; autonomous after]
   v
plan  ->  stories carry contract-item references
   |
build  (bounded session; author never verifies)
   |
sensors  ->  run each contract item: demo-200, visual-diff, lighthouse,
   |         interaction, unit, custom-cmd   — exit codes gate
   |         failures -> structured lesson
   v
cold auditor  (verify.ts, separate endpoint)  judges diff vs contract, per item
   |
   +-- pass -> merge; accepted pattern -> lessons
   +-- fail -> retry (<= 5 per epic)
                 +-- cause is a typo/bug -> fix and re-run sensors
                 +-- cause is knowledge  -> learning loop
                                             notice gap -> study (docs /
                                             scratch build) -> deploy revision
                                             to rubric/skill (within allowlist)
```

## The missing components

### 1. Contract generator — aingineer intake + dev-studios schema

- **Input:** the intake form (prose + screenshot/reference). aingineer intake
  already accepts screenshots.
- **Output:** an acceptance-contract file, proposed at
  `production/contracts/<epic>.yaml` — a rubric of checkable items.
- **Format (proposal):** a list of items, each `{ id, what, sensor, threshold,
  reference }`. `sensor` is one of `demo-200`, `visual-diff`, `lighthouse`,
  `interaction`, `unit`, `custom-cmd`. `reference` points at the screenshot or
  spec the item is judged against. *(Superseded for the dev-studios build:
  rows are keyed (Story, AC) and the build's sensor set is the one in
  `.claude/docs/acceptance-contracts.md` — see Build notes below.)*
- **Generator:** a constrained model call at intake — emit only the contract
  file, no prose, no alternatives (the local-model routing lesson: an
  unconstrained request ran 7+ minutes; a constrained one took 29 seconds).
- **Approval:** the owner approves at intake via the dashboard — the single
  human step. In fully autonomous mode it auto-approves with an audit trail.
- **dev-studios contribution:** the contract-file schema + a
  `contract-generator` skill convention any retarget can reuse.

### 2. Contract-aware sensors — extend aingineer `gate.ts`

- Today `gate.ts` probes for exactly one HTTP 200. Extend the deterministic
  driver to read the epic's contract file and run each item's sensor.
- **`visual-diff` is not a single headless-browser tool.** The house builds
  websites, but also Tauri desktop apps (Windows/macOS/Linux) and wgpu games.
  The sensor is two layers:
  - **Capture adapters** (per engine/platform) producing a PNG or frame
    sequence. Extend `run-and-observe.md`, which already documents Godot
    (`--write-movie`), Unity (`ScreenCapture.CaptureScreenshot`), Unreal
    (`HighResShot`) and Web (`page-shot.sh`), plus a generic OS-capture
    fallback (Windows `CopyFromScreen`, Linux `xvfb-run`). Add **sections**
    (not `engines.tsv` rows — a desktop target sets no `engine.name`) for:
    - **Tauri desktop** — launch the built app, capture its window via the OS
      fallback; the macOS `screencapture` leg is new (the existing fallback
      names only Windows and Linux).
    - **wgpu games** — the renderer must expose a screenshot hook (render to
      texture → PNG) or the window must be captured; frames must be stepped
      deterministically, as the Godot row already does.
  - **A common diff step** — compares the captured frame(s) to the contract
    item's reference at the item's threshold. Because capture normalizes every
    target to PNG/frame sequences, the diff step is engine-agnostic by
    construction — it works the same for web, desktop and games. Pixel-strict
    (pixelmatch) vs perceptual (SSIM) is then a per-contract-item tolerance
    choice, not a cross-platform problem.
- **Platform boundary:** the rack runs Linux, but targets include Windows
  desktop apps (built on the Jenkins/Proxmox Windows machine, `192.168.0.82`)
  and macOS apps. A sensor either runs on the target machine or drives a
  remote capture path; the design must not assume the demo renders on the rack.
- **Determinism is the hard part, not capture.** A single-screenshot diff is
  fragile for anything that moves — animation, vsync, particles, timing. The
  adapters must honour: step the simulation deterministically (fixed timestep,
  seeded RNG), capture at a settled state (as Godot's `--quit-after N` and
  Bevy's settling time already do), and compare with a tolerance (perceptual
  SSIM or a pixelmatch threshold), never an exact match. "Feel" — timing,
  responsiveness, animation curves — stays a human check, exactly as
  `run-and-observe.md` already says.
- **The demo gate itself is web-specific.** "Answers HTTP 200" does not apply
  to a desktop app or a game. Non-web products need a different "does it run
  and render" gate — e.g. the app launches and captures a frame, exit-code
  gated. This expands aingineer's product types beyond web (an aingineer-side
  design question — see Open questions; aingineer's inherited team layer is
  web/service/backend only and does not carry this today).
- `lighthouse` / `interaction`: perf audit and browser-automation steps —
  these remain web-oriented; desktop/game equivalents (frame-time budgets,
  scripted input) are a later extension, not Phase 1.
- `demo-200` / `unit` / `custom-cmd`: the existing probe, the product's test
  runner, and an arbitrary exit-code-gated command.
- The author-never-verifies invariant holds: sensors are driver code; the agent
  only writes or repairs `production/demo.yaml` and the product.
- **dev-studios contribution:** the sensor-spec doc — what each sensor type
  means, how thresholds are set, and the capture-adapter table — extending
  `run-and-observe.md`, except here verdicts are the point and live in
  aingineer's driver.

### 3. Cold auditor — extend aingineer `verify.ts`, do not rebuild

- `verify.ts` is already a fresh headless session, separate endpoint, no author
  context. That is the export's "second model call, clean context."
- Extend its prompt to judge the diff against the contract file **item by
  item**, emitting a per-item verdict (pass/fail + reason) rather than prose
  only. Its verdicts feed the same lesson write-back path as the sensors.

### 4. Lesson write-back — aingineer → Honcho / Hindsight

- On failure or rejection, write a structured lesson: what was missed, which
  contract item, which convention. Route to **Honcho** (personal, cross-project
  memory) and/or **Hindsight** (repo-local memory).
- On success, optionally record the accepted pattern.
- This is new wiring — aingineer has no Honcho/Hindsight integration today.
- **dev-studios contribution:** a lesson schema + write-back rules, mirroring
  `agent-memory.md`: record the *method*, not the *state*; a durable lesson
  states what would invalidate it.

### 5. Learning loop — the differentiator (aingineer + dev-studios)

- **Gap detection:** when a sensor or audit fails and the cause is "I did not
  know X" (not a typo), log a knowledge gap.
- **Self-study:** the agent fetches docs or tests in a scratch build to resolve
  the gap — bounded by an iteration ceiling, never touching policy or the gate.
- **Self-deploy:** file the learned revision into the rubric or skill, within
  the declared allowlist (anti-goals).
- **Evidence:** track whether gaps are closed *unprompted* over time — the
  export's empirical test of the "real intelligence" question.
- This is the layer the manifest lacks. It is why the harness is the owner's
  and not a copy of anyone else's.

### 6. Data flywheel — conduit, available but off by default and out of path

- The episode ledger and SFT/DPO export exist (`conduit` `docs/training.md`),
  but **recording and enforcement default to off** and are repository opt-in.
- The ledger records **conduit's own bounded coding workflow**. The harness's
  builder is aingineer, which runs headless Claude Code sessions in per-product
  Docker containers and merges through its own pipeline — conduit is not in
  that path. So "records from day one, no new work" is only true for
  conduit-mediated work.
- Making aingineer-built artifacts reach the ledger is **new work** (aingineer
  would write conduit-format episodes — format coupling, and arguably a change
  to conduit's data contract, which the Non-goals forbid). Either scope the
  flywheel claim to conduit-mediated work and put aingineer artifacts out of
  scope, or accept that wiring as a separate decision. Until then: **do not
  bypass the ledger**, and do not claim aingineer output is recorded.

## Resolved tensions

1. **Human-approved contract vs "never stop to ask mid-epic."** Approval
   happens at intake (the dashboard/form). After that the run is fully
   autonomous. Note the default: aingineer as deployed is **autonomous
   ("never ask the user")**, so contract auto-approve-with-audit-trail is the
   default reality and the human intake review is an opt-in dashboard step —
   the export settled "human approves," so make explicit which mode is on where
   it runs.
2. **Do not rebuild the cold auditor.** `verify.ts` already is one. Extend
   what it judges (contract items, per-item verdicts); keep its isolation
   (separate endpoint, no author context).
3. **Sensors are verdicts vs "helpers emit observations, never verdicts."**
   The verdict-producing sensors live in aingineer's deterministic driver code,
   not in dev-studios helpers. dev-studios ships the spec and convention only.

## Phasing

- **Phase 0 — capture coverage (prerequisite, dev-studios side).** Extend
  `run-and-observe.md` with Tauri-desktop and raw-wgpu sections that reuse the
  existing OS capture fallback and the Bevy one-shot pattern, marking
  verification status honestly. This improves the **template**; it does **not**
  flow into aingineer by triage (aingineer's inherited `run-and-observe.md` is
  web-only and its `.claude/` is guarded free of game terms). aingineer-side
  desktop/game capture is separate aingineer design work (see Open questions).
  Web-first sensors proceed in Phase 1 in parallel.
- **Phase 1 — fix the pain case.** Contract generator + contract-aware sensors
  + cold-auditor extension, and weaving the conventions into the shared layer
  (docs, rules, coordination-rules, coding-standards, run-and-observe) so the
  49-agent team inherits them natively. Sensors land web-first (the existing
  HTTP-200 demo gate + visual-diff for web products); Tauri-desktop and wgpu
  capture adapters follow as products require. After this, screenshot +
  description work ships or fails against the contract. This alone resolves the
  "half-assed output" problem before any learning exists.
- **Phase 2 — lessons become infrastructure.** Lesson write-back to
  Honcho/Hindsight. Every failure class leaves a durable trace.
- **Phase 3 — self-direction.** The learning loop: gap detection → study →
  deploy. The allowlist is per-project configuration; aingineer's
  self-improvement auto-deploys what the allowlist permits, except mechanism
  changes (anti-goals). The differentiator.
- **Flywheel:** records from Phase 1 (conduit ledger); the fine-tuning decision
  is a later, separate call.

## Decisions and open questions

### Decided (2026-12-20, owner)

- **Model endpoint:** the harness is model-agnostic — it configures its model
  endpoint rather than hardcoding a provider. Current default: the local Qwen
  box at `192.168.0.71:1240`.
- **Lesson routing:** convention-level lessons → Honcho (personal,
  cross-project); product-level lessons → Hindsight (repo-local). Agreed.
- **Fine-tuning trigger:** deferred. The flywheel records from Phase 1; the
  distillation decision is a later, separate call. Agreed.
- **Where the patterns live:** not a standalone pack or kind. Baked into the
  shared layer (`.claude/docs/`, `.claude/rules/`, coordination-rules,
  coding-standards, run-and-observe) so all 49 agents and every kind inherit
  the harness conventions natively and the dev team stays coherent. aingineer's
  retarget keeps the shared layer and adopts new conventions through the same
  manual triage — but that layer has diverged and is guarded free of game
  terms, so inheritance is candidate-by-candidate, never automatic. Baked in
  means *routed through*, not just documented: existing skills (dev-story, story-readiness,
  gate-check, story-done) carry contract items and read the contract, so the
  orchestrator enforces the conventions rather than merely describing them
  (the kind-packs lesson — a skill the orchestrator never routes through is a
  failure even if it ships).
- **Self-deploy allowlist:** per-project configuration — each product declares
  what the learning loop may revise. aingineer's self-improvement auto-deploys
  **what the allowlist permits, except mechanism changes** (gate, verifier,
  contract format, allowlist, and the `promote-push.ts` sign-off surface). The
  author-≠-verifier boundary is not negotiable; auto-deploy is restricted to
  non-weakening additions, and threshold changes are human-gated.
- **Diff tooling:** not a single tool choice. Capture adapters normalize every
  target (web, desktop, games) to PNG/frame sequences, so the common diff step
  is engine-agnostic by construction; pixel-strict (pixelmatch) vs perceptual
  (SSIM) is a per-contract-item tolerance decision, not a cross-platform one.
- **aingineer beyond web:** **not** inheritance. aingineer's team layer is
  retargeted for web/service/backend and guarded free of game terms; it does
  not carry dev-studios' engine capture assets. Non-web support is therefore a
  **dev-studios capture-coverage question for the template AND a separate
  aingineer design question** (product types beyond web, retarget scope,
  triage of game-adjacent material, cross-machine capture). See the audit
  finding below.

### Skill-completeness prerequisite (audit finding, 2026-12-20 — corrected twice)

The question: does aingineer have the capture paths to build desktop apps and
wgpu games, or must they be built? An adversarial review caught this audit's
first "correction" answering the wrong tree — it listed dev-studios' assets as
aingineer's inheritance. Verified against both repos:

- **dev-studios (the template) has reusable capture patterns:** an OS capture
  fallback (Windows `CopyFromScreen`, Linux `xvfb-run`), a Bevy one-shot
  capture module (`engines/bevy/studio_screenshot.rs`, tested in
  `studio-tests/bevy-capture/`; Bevy renders through wgpu), `rust-verify`,
  `engine-programmer`, web (`page-shot.sh`), and the game kinds. The narrow
  gap here is **target-specific guidance** — launch arguments, state
  reachability, deterministic frame stepping, and the swapchain→PNG readback
  hook a non-Bevy wgpu game must supply. Phase 0 fills it by extending
  `run-and-observe.md` (the Tauri/wgpu sections built here).
- **aingineer has none of it.** Its inherited `run-and-observe.md` is a 75-line
  web-only adaptation (no engine table, no OS fallback, no Bevy); its
  `engines.tsv` is a single `Web` row; `studio_screenshot.rs` and `rust-verify`
  are absent; `engine-programmer` and every game-only agent are `excluded` in
  its triage; and `tests/team.test.ts` guards its `.claude/` free of game
  terms. So the first-pass "zero Tauri, zero wgpu **for aingineer**" was right.

Consequence: Phase 0 improves the **template**, not aingineer. aingineer-side
desktop/game support is **separate aingineer design work** — product types
beyond web, retarget scope, how game-adjacent capture material is triaged past
the game-terms guard, cross-machine capture, and whether its base image can
even build Tauri/wgpu targets. It is not inheritance and not free.

### Build notes — Phase 1 baseline (2026-12-20)

The dev-studios side of Phase 1 is built (the template half; the aingineer-side
work above stays open). Three deliberate deviations from this doc, and two
items delivered early:

- **Item keying:** the design proposed `{id, what, sensor, threshold,
  reference}`; the build keys rows `(Story, AC)` — the story's own criterion
  numbers — instead of a separate id scheme, to avoid double numbering. The
  fragility that introduces (AC numbers are bullet positions; an inserted
  criterion shifts later keys) is mitigated by a `What`-mismatch staleness
  check in `/story-readiness`.
- **gate-check weaving:** the design named gate-check among the skills that
  carry contract items. Its structure is production-stage gating, so the
  contract item landed in the Pre-Production → Production gate's artifact
  checklist (`gate-check/references/gate-production.md`): epics whose stories
  carry Visual/Feel or UI criteria have a contract at the resolved tier.
  Story-level enforcement lives in story-readiness/story-done, where criteria
  are actually verified.
- **Story files carry no link to the contract.** Rows resolve by (Story, AC)
  through the epic slug: `/dev-story` and `/story-done` glob
  `production/contracts/<epic-slug>.md`. The key is the link, not a
  back-reference in the story.
- `.claude/rules/contract-rows.md` exists (the design's Goals named
  `.claude/rules/`): the path-scoped summary of row rules for work inside
  `production/`.
- The lesson schema shipped in `.claude/docs/lessons-and-learning.md` ahead of
  its Phase 2 slot; its runtime write-back wiring stays Phase 2.

### Open questions

- **Cross-machine capture mechanism.** The rack is Linux; Windows/macOS targets
  need a named path (SSH, a capture sidecar, WinRM). Nothing in aingineer
  connects to another machine today. Not designed.
- **aingineer beyond web.** Product types past HTTP-200, retarget scope, how
  game-adjacent capture material is triaged past the game-terms guard, and
  whether aingineer's base image can build Tauri/wgpu targets.
- **Windows build machine.** Confirm its role and reachability before Phase 1
  non-web work.
- **Flywheel wiring.** Whether aingineer-built artifacts should reach
  conduit's episode ledger (format coupling vs. the no-change-to-conduit
  Non-goal), or stay out of scope.

### Resolved 2026-12-20 (owner decisions, aingineer side)

The plan of record for the aingineer side is
`/Volumes/Engineering/Kodeniks/aingineer/docs/superpowers/plans/2026-12-20-contract-harness-epics-14-17.md`
(epics 14-17). Each open question above resolves as follows:

- **Cross-machine capture mechanism:** SSH. Probed 2026-12-20: 192.168.0.82
  port 22 open; WinRM 5985 and SMB 445 closed. Product-side one-shot capture
  hooks are primary; PowerShell screen scraping over SSH is the fallback.
- **aingineer beyond web:** desktop and game sensors are built now (epic 15),
  not deferred. The retarget triage of the contract baseline is small: about
  seven banned-term hits across the four core docs, and the ask-to-log
  mapping is the existing autonomous pattern. Base-image feasibility for
  Tauri/wgpu builds is verified inside epic 15.
- **Windows build machine:** reachable (port 22, ICMP). Role per owner
  environment notes: the Windows Jenkins build machine. Credential
  confirmation rides with epic 15.
- **Flywheel wiring:** out of scope, per the conduit Non-goal.

Two further decisions recorded in the plan: contract files live beside the
epic's stories (self-targeted epics in the aingineer store, cloned-repo
epics in that repo), and self-improvement auto-deploys via
`AINGINEER_SELF_PROMOTE=auto` with the GATED list still blocking.

## Verification (evidence over vibes)

- **Phase 1:** run the export's actual pain case — a real screenshot +
  description that comes back half-built without a contract — through the harness.
  Prove: the contract file exists; the gate reads it; a failing sensor blocks
  the merge with a structured failure; the cold auditor's per-item verdicts
  match the sensor outcomes. Retain the artifacts.
- **Phase 2:** inject a known failure class; confirm the lesson lands in
  Honcho/Hindsight and is *retrieved on a later run* — the agent cites it
  unprompted.
- **Phase 3:** over N runs, count unprompted gap closures (gap detected →
  studied → deployed with no human in the loop) **and** a quality signal —
  post-deploy regression rate of self-deployed revisions. Counting closures
  alone rewards a loop that deploys many weak revisions.
- **Every phase:** author ≠ verifier holds (`gate.ts` + `verify.ts` invariants),
  and the retry ceiling holds (≤ 5 per epic).