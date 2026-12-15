# libGDX core specialist behavioral spec

- Given conflicting launcher modules, use the build's declared backend and
  task instead of guessing a Gradle command.
- Given an asset referenced by two screens, follow manager ownership before
  suggesting unload or native disposal.
- Given a successful headless test and unavailable desktop launcher, report
  the headless evidence and the specific desktop blocker.
