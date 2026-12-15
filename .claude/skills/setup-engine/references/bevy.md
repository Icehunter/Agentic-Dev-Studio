# Set up Bevy

Use the project's resolved Bevy release. For an existing Cargo project, read
`Cargo.toml` and run `awk -f .claude/scripts/bevy-lock-version.awk Cargo.lock`
when the lockfile exists. With a single locked Bevy version, use that exact
version. If the requested version conflicts, or multiple Bevy versions are
locked, show the result and resolve the intended package before writing Studio
settings. If there is no lockfile, report the dependency as unresolved and
leave the Studio version unset. Read the project toolchain pin when present.

For a new project, agree on an exact release using the
[official Bevy release list](https://bevy.org/news/) and its documented Rust
requirements. Present the manifest and minimal App entry point before writing.
Only create missing files and stop on collisions. Use an exact Bevy dependency
requirement in a new manifest. Keep the game's plugin in the library when the
game needs integration tests importing it, and have the binary run the app.
Follow the version's
[official starter instructions](https://bevy.org/learn/quick-start/getting-started/).
Report dependency resolution separately before claiming a runnable scaffold.

Propose only the following Studio changes and ask before applying them.

- Record `engine.name: Bevy`, `engine.language: Rust` and the resolved version.
  Use `src` and `tests` for a conventional Cargo package. For workspaces,
  record the actual paths and package or binary selection.
- Assign `bevy-specialist` to `specialists.code`, `specialists.shader`, and
  `specialists.ui`. Preserve project-specific additional roles.
- Keep existing project commands. For missing commands, use the Bevy defaults
  from `.claude/engines/engines.tsv`, adapting package or binary selection when
  necessary. Leave physics unset when the project has no confirmed plugin.
- Record the version and the project's render and asset settings in
  `docs/engine-reference/bevy/VERSION.md`, following this repository's template.

Verify through `bash .claude/scripts/project-state.sh`,
`bash .claude/scripts/project-coherence.sh`, and
`bash .claude/scripts/test-run.sh bevy --dry-run`. For a trusted project with
cached dependencies, run the agreed Cargo checks with `--frozen` to verify
offline. Only report checks that ran. Keep launch and visual observation
separate from compilation and tests.
