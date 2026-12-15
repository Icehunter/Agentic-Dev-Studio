# Bevy window capture fixture

This fixture compiles the same Bevy 0.19 capture module shipped with the
studio. It opens a window with a blue background and a warm rectangle, saves
a PNG, then exits. Use a trusted checkout and a graphical session with a
working Bevy graphics backend.

```sh
cargo fetch --locked --manifest-path studio-tests/bevy-capture/Cargo.toml
evidence_dir=$(mktemp -d)
cargo run --frozen --manifest-path studio-tests/bevy-capture/Cargo.toml -- \
  --studio-screenshot "$evidence_dir/bevy.png"
cargo run --frozen --manifest-path studio-tests/bevy-capture/Cargo.toml -- \
  --verify-image "$evidence_dir/bevy.png"
```

The verifier checks the relative center and edge colors so a black frame,
wrong scene, or missing PNG fails. A second capture at the same path must
fail without replacing the earlier image. Keep the PNG and launch log
together as verification evidence. Cargo's frozen mode keeps dependency
resolution and fetching offline. Execute the game in the environment
appropriate for the project's own display and security constraints.
