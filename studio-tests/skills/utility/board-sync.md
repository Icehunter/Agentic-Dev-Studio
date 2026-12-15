# Skill Test Spec for /board-sync

## Fixture

- Two local story files have different statuses, types, and epic directories.
- A stub GitHub Projects v2 project has the required single-select fields.
  It contains one managed draft and one unrelated item with a similar title.

## Cases

1. Run `/board-sync` without a destination. It renders the story headers and
   calls no GitHub command. Restrict it to one epic and verify the other story
   is absent.
2. Request a remote preview. It reports card and field changes, the destination
   and the fingerprint. Decline apply and verify no writes were attempted.
3. Approve the named project changes. The apply command uses the preview
   fingerprint. Verify the source files and unrelated item remain untouched.
4. Change a story or remove an option after generating the preview. Apply
   refuses writes and shows the updated preview or its validation errors.
5. Simulate a field failure after creating a draft. Preview again and verify it
   plans the remaining updates on the existing draft.

The offline adapter regression tests are in `tests/test_board_sync.py`.
