# Bevy version reference

Record the exact `bevy` release resolved in this project's `Cargo.lock`, the
Rust toolchain, workspace package, and enabled features here during
`/setup-engine bevy`. For APIs, use the documentation at
`https://docs.rs/bevy/<resolved-version>/bevy/`. Check the applicable
[Bevy migration guide](https://bevy.org/learn/migration-guides/) before changing
the version.

[Bevy’s quick start](https://bevy.org/learn/quick-start/getting-started/)
covers a Cargo project and the Bevy dependency. If the intended targets include
graphics, audio, or input, use the
[platform setup guide](https://bevy.org/learn/quick-start/getting-started/setup/)
for their native dependencies.

Use the existing workspace commands when available. Studio defaults are
`cargo test --locked` for tests and `cargo check --all-targets --locked` for the
compile check. When dependencies are cached, use `--frozen` for offline
verification. A successful compile check does not establish that the game
launched, rendered, or handled input.

Studio’s headless verification fixture uses Bevy 0.19.0 and exercises a
registered ECS system without rendering. This is a verification baseline. Use
the release resolved by your own workspace.

The window capture fixture under `studio-tests/bevy-capture/` in the template
checkout tests the optional screenshot module against Bevy 0.19.0. Use the
[run-and-observe guide](../../../.claude/docs/run-and-observe.md#bevy) to
add a capture command to an existing game.
