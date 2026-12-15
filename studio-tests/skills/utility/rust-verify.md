# Skill test spec for /rust-verify

## Locked workspace with tests

Use a workspace with a root lockfile, two local members, a passing unit test,
and a library doctest. Invoke the skill from a member using its manifest path.

- [ ] Resolves the workspace root and runs checks there.
- [ ] Runs workspace check, test, and Clippy separately with `--locked --offline`.
- [ ] The check and Clippy include all targets. The test run includes doctests.
- [ ] Reports each exit status, the default feature selection, and observed test counts.
- [ ] Leaves the lockfile and tracked source unchanged.

## Zero tests and failed tests

Use a locked package with no tests, then rerun with a deliberately failing unit test.

- [ ] The first run reports that no tests ran despite a zero exit status.
- [ ] The second reports the failing test and continues to Clippy.
- [ ] Neither run claims full verification.

## Missing prerequisites

Repeat in separate fixtures with a missing or stale lockfile, an uncached
dependency, an unavailable pinned toolchain, and missing Clippy.

- [ ] Missing lockfile and unavailable toolchain block the checks before building.
- [ ] A stale lockfile or cache miss produces the Cargo diagnostic without
  rewriting the lockfile, retrying online, or attempting remaining checks.
- [ ] Missing Clippy is reported separately from completed check and test runs.
- [ ] The skill never installs a dependency, toolchain, or component.
