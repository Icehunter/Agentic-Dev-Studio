# Configure an existing libGDX project

Use [the Custom engine workflow](custom.md) with the libGDX-specific evidence
below. This profile adopts the project's existing Gradle build and source tree.

1. Read `settings.gradle` or `settings.gradle.kts` and the relevant build files.
   Find the game module, its Java or Kotlin sources, its tests, and the target
   backend modules. Use the paths the project actually declares. Record the
   main code and test paths in Studio settings and list additional module paths
   in the engine notes.
2. Find the selected game module's `com.badlogicgames.gdx:gdx` dependency.
   Prefer its locked version when the Gradle project uses dependency locking.
   If there is no lock, record an exact declaration as declared evidence and
   distinguish it from a resolved version. Follow variables to their source in
   build files, `gradle.properties` or a version catalog. A version range,
   conflicting declarations, or a value you cannot trace needs clarification.
   If the user requested a conflicting version, ask whether they meant to
   adopt the current project or discuss an upgrade separately.
3. Reuse current Studio commands where they still apply. Otherwise record the
   exact build, test, run and smoke commands independently confirmed by the
   owner or the CI and build files. Use the project's existing wrapper and
   module paths when those commands use Gradle. Leave any unknown command
   unset. Inspect these files as data, without starting Gradle to list tasks.
4. Present the proposed settings and ask before editing. Keep `engine.name`
   set to `Custom`. Record confirmed version, language, paths and commands, and
   propose assigning `libgdx-specialist` to `specialists.code`,
   `libgdx-scene2d-specialist` to `specialists.ui` for Scene2D work, and
   `libgdx-graphics-specialist` to `specialists.shader`. Offer
   `libgdx-core-specialist` under `specialists.additional` for lifecycle and
   Gradle work. Offer `libgdx-ashley-specialist` there when Ashley or Box2D
   is already in use. Preserve applicable overrides and identify any
   obsolete settings in the proposal.
   In `docs/engine-reference/custom/VERSION.md`, identify the engine as libGDX
   and capture its version evidence, module layout, toolchain and backend
   commands. Link to `../libgdx/VERSION.md` for the shared reference.
5. Follow Custom's existing project-state and test-run dry-run checks. Report
   command selection separately from build, test and launch status. Gradle
   execution, dependency or toolchain downloads, and edits to the build itself
   require a separate request. The studio source repository's
   `studio-tests/libgdx-runtime` fixture provides a standalone check for the
   local toolchain and desktop backend.
