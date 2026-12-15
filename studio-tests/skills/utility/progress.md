# Skill Test Spec: /progress

## Fixture

- `project.yaml` records the Systems Design stage.
- The systems index lists one Implemented system, one Not Started system that
  depends on it, and one Not Started system with an In Review prerequisite.
- Architecture contains one Accepted ADR.

## Cases

1. Run `/progress`. It runs the helper without flags and presents its stage,
   readiness, blocker status, and ADR count. It creates no file.
2. Ask `/progress` to save the board. It shows the board and asks to write
   `PROGRESS.md`. On approval it runs the helper with `--write`; on decline
   it leaves the file untouched.
3. Misspell a dependency in the systems index. The skill reports the helper's
   diagnostic naming the affected row and stops before offering to write.

Helper regression tests live in `tests/test_progress_board.py`.
