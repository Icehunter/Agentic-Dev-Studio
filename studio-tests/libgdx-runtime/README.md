# libGDX runtime smoke fixture

Use a JDK supported by your Gradle version. This fixture uses libGDX 1.14.2,
Ashley 1.7.4, Box2D, and the LWJGL3 desktop backend. For baseline verification
use JDK 21 and Gradle 9.9.2.

```bash
gradle -p studio-tests/libgdx-runtime check
gradle -p studio-tests/libgdx-runtime run
```

`check` compiles the fixture and checks Ashley and native Box2D without a
window. `run` opens a small desktop window, renders a red image through
Scene2D, reads the center pixel, and exits. Audio is disabled. Successful runs
print `LIBGDX CORE OK` and `LIBGDX DESKTOP OK`, respectively. The desktop test
requires a graphical session with OpenGL available.

Use `--offline` with a populated Gradle cache. For an existing local Maven
mirror, also pass `-PsmokeMavenRepository=/path/to/mirror`. An environment that
blocks every socket must allow Gradle's loopback cache-lock and daemon traffic.
The desktop fixture uses the first-thread JVM option on macOS.
[libGDX Desktop launch guide](https://libgdx.com/wiki/start/import-and-running)
