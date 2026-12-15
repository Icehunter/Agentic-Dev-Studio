---
name: rust-verify
description: "Verify an existing Cargo workspace with locked offline checks, tests, and Clippy. Use when explicitly asked to run the Rust verification pass."
argument-hint: "[path/to/Cargo.toml]"
user-invocable: true
disable-model-invocation: true
allowed-tools:
  - Read
  - Glob
  - Grep
  - AskUserQuestion
  - 'Bash(rustup toolchain list)'
  - 'Bash(cargo locate-project *)'
  - 'Bash(cargo check *)'
  - 'Bash(cargo test *)'
  - 'Bash(cargo clippy *)'
model: sonnet
---

# Verify a Rust workspace

## Phase 1: Find the workspace

Accept an optional path to an existing `Cargo.toml` within the project. Use
the current directory when it belongs to a Cargo workspace. If it does not
and there is more than one candidate, ask which workspace to verify.

Use the project's existing toolchain and Cargo configuration. If the project
pins a toolchain and uses rustup, verify that the requested toolchain is
installed with `rustup toolchain list` before invoking its Cargo shim. Stop
if it is unavailable.

Run `cargo locate-project --workspace --message-format plain --locked --offline`
from the selected manifest's directory. Use the returned workspace root for
all subsequent commands and check its toolchain if the root differs. Report
a missing workspace or Cargo executable before running checks.

Check for `Cargo.lock` next to the workspace manifest.
If it is missing, report that locked verification requires an existing
lockfile. Do not create a lockfile, install a toolchain or component, or
download dependencies.

Build scripts, procedural macros, and tests execute project code. Run these
checks only for a workspace the user trusts. If the task requires network
isolation for that code, use a no-network execution sandbox in addition to
Cargo's `--offline` flag.

## Phase 2: Run the checks

Run each command separately and retain its exit status and diagnostics.

```bash
cargo check --workspace --all-targets --locked --offline
cargo test --workspace --locked --offline --no-fail-fast
cargo clippy --workspace --all-targets --locked --offline
```

The test command exercises Cargo's default test targets, including enabled
doctests. Use the default feature selection and report it as such. Keep
workspace Clippy settings and report warnings separately from errors. Do not
apply fixes or edit source, manifests, or configuration. Cargo can still
write normal build outputs.

Continue to the next check after a compilation, test, or lint failure. If
Cargo reports a stale lockfile or an unavailable dependency in the local
cache, report which prerequisite blocked verification and skip the remaining
commands. If Clippy is unavailable, mark only that check blocked.

## Phase 3: Report the evidence

Report the workspace, the command and exit status for each attempted check,
and the first relevant diagnostics. For each test harness use its final
result to report the observed passed, failed, and ignored counts. Say
**no tests ran** if no test passed or failed, even when Cargo exits zero.
When counts are unavailable, say so. Distinguish failures, missing
prerequisites, and skipped checks. Call the full pass verified only if all
three commands succeed and test output confirms that at least one test ran.
