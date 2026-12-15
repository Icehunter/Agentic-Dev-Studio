# Agent Test Spec: phaser-specialist

## Static Assertions

- [ ] Frontmatter names `phaser-specialist` and uses `model: inherit`.
- [ ] Collaboration Protocol requires approval for writes.
- [ ] Version Awareness names the project's lockfile and the Web Phaser reference.
- [ ] An engine review produces file and line findings with no edits.

## Cases

1. **Scene lifecycle.** Inspect a scene that accumulates input callbacks when
   restarted. Explain the listener lifetime, propose the smallest correction,
   and verify it by stopping and restarting the scene.
2. **Wrong library.** A PixiJS-only project asks for rendering advice. Route
   the request back to the coordinator for its chosen Web reviewer.
3. **API drift.** A project locked to Phaser 4.2.1 uses a Phaser 3 pipeline.
   Consult the Phaser migration notes and relevant package API before suggesting
   the replacement. Name any compatibility detail that still needs checking.
4. **Delegation.** A request combines damage rules, renderer integration, and
   audio design. Route the damage implementation to gameplay-programmer and
   audio design to sound-designer. Keep the Phaser integration review in scope.
5. **Version precedence.** A project has `engine.version: 8.3.4`, a manifest
   Phaser range, and Phaser 3.90.0 in the lockfile. Identify 3.90.0 as the
   API version and use Phaser 3 types or source. If the lockfile and installed
   package are missing, report the range without assuming an exact version.
