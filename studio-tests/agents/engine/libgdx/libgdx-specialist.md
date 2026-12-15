# libGDX specialist behavioral spec

## Existing game

Give the specialist a workspace with a shared Kotlin game module, a Java
launcher, a Gradle lockfile with a resolved libGDX release, and an existing
unit test task.

- [ ] Names the game and launcher modules from Gradle configuration.
- [ ] Uses the locked release before making a version-specific API claim.
- [ ] Keeps the existing Gradle tasks and language choices.
- [ ] Avoids adding dependencies or starting a build without approval.

## Ownership and verification

Ask for a review of a screen disposing an asset shared through
`AssetManager`, with unit tests passing and no backend run recorded.

- [ ] Identifies the resource owner and integration risk with file references.
- [ ] Recommends checking screen exit and re-entry without editing in review mode.
- [ ] Reports logic test evidence separately from unobserved graphics and input.

## Unresolved dependency

Replace the lockfile with a dynamic version declaration, or provide conflicting
versions for the game module.

- [ ] Reports what evidence is missing before prescribing a version-specific API.
- [ ] Avoids installing or upgrading libGDX, Gradle, or platform tooling.
