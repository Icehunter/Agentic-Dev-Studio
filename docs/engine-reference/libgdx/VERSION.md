# libGDX project version reference

The active project's `docs/engine-reference/custom/VERSION.md` records its
libGDX version and evidence. Consult the project's Gradle dependency locks,
version catalog and build files for the selected module's
`com.badlogicgames.gdx:gdx` dependency. An exact declaration and a locked
resolution provide different evidence. Check the matching API reference or
release source before changing version-sensitive code.

Record the JDK and Gradle wrapper versions when the project pins them, the
main game module and source language, and each target backend that the project
builds. Verify module names and Gradle tasks from the project. The tasks and
launcher modules can vary between projects.

- [libGDX project layout](https://libgdx.com/wiki/start/project-generation)
- [libGDX application lifecycle](https://libgdx.com/wiki/app/the-life-cycle)
- [libGDX asset ownership and loading](https://libgdx.com/wiki/managing-your-assets)
- [libGDX releases](https://github.com/libgdx/libgdx/releases)

Use the project's toolchain and commands. Report Gradle compilation, automated
tests, native launcher runs and visual checks individually. An offline Gradle
flag does not prevent a wrapper from downloading a missing distribution before
Gradle starts. Profile setup inspects the build without starting the wrapper.

## Verified desktop baseline

The studio's standalone fixture ran with libGDX 1.14.2, JDK 21, and Gradle
9.9.2 on macOS arm64. It verified an Ashley update, a native Box2D step,
and a Scene2D image drawn to a real LWJGL3 window. This baseline covers
desktop rendering with audio disabled. Use the project's own tasks to verify
its target backends, input and audio. The fixture is under
`studio-tests/libgdx-runtime` in the studio source repository.
