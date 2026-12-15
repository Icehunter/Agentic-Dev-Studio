---
name: board-sync
description: "Preview or sync GitHub Projects v2 draft cards from local Studio story files. Use for an explicit board export or reconciliation request."
argument-hint: "[--epic slug] [--owner OWNER --project NUMBER --source OWNER/REPO]"
user-invocable: true
disable-model-invocation: true
allowed-tools:
  - AskUserQuestion
  - 'Bash(python3 .claude/scripts/board-sync.py)'
model: sonnet
---

# Board sync

## Phase 1: Preview local stories

Run the helper from the Git project root. Python 3.10+ is sufficient to
preview local stories without GitHub credentials.

```bash
python3 .claude/scripts/board-sync.py
```

## Phase 2: Preview the GitHub changes

For a GitHub comparison, use an existing Project number and the owner who
hosts it. The source repository owns the story files and can differ from the
board owner. Use the GitHub CLI with project access.

```bash
python3 .claude/scripts/board-sync.py --owner OWNER --project NUMBER --source OWNER/REPO
```

Pass `--epic SLUG` to restrict either preview or apply to one epic directory.
Show the intended project, card creations, title edits, and field changes.
The board needs matching single-select fields and options:

| Field | Options |
| --- | --- |
| Stage | Backlog, Ready, In Progress, Blocked, Done, Deferred |
| Type | Logic, Integration, Visual, UI, Config |
| Size | S, M, L |
| Epic | The selected epic directory names |

Only fields used by incoming stories are required. An estimate given in
hours leaves Size alone. A missing field or option blocks the entire apply.
On GitHub, configure the fields once through the Project's settings.

## Phase 3: Apply approved changes

Once the user has seen the preview and approved the named board writes,
rerun with the same arguments and add `--apply --expect FINGERPRINT` using the
preview fingerprint. If it changed, show the new plan for approval. The helper
creates or updates draft cards identified by their generated source marker. The helper retains
manual notes and leaves other cards alone. Draft cards whose source moved or
was removed remain on the board. The helper keeps the source story files
read-only.

If GitHub fails after a write, report the error and run the preview again
before applying. It matches a newly created draft by marker, including one
created before a later field write failed. Use one writer per GitHub Project
so two simultaneous runs cannot create the same draft.
