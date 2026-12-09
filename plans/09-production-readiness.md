# 07 — Production readiness and performance

## Work

- Define supported Flutter, Dart, LuaLike, Flutter Scene, and platform version
  ranges; keep package and lockfile policy clear.
- Maintain a public-package example that builds on macOS and web, including the
  Flutter GPU manifest/flag path for native execution.
- Add CI coverage for formatting, static analysis, tests, Lua bytecode hooks,
  web compilation, and example package consumption.
- Profile representative game-center scenes on web and native release/profile
  builds, including large worlds, rendering extraction, Lua update cost, and
  data transfer for worker systems.
- Set regression budgets for frame time, memory, startup, asset loading, and
  archive compatibility based on measured baselines.
- Publish upgrade notes for public API or serialized format changes.

## Exit criteria

- CI exercises the supported targets and the public example.
- Performance thresholds are derived from repeatable baselines.
- Save and network compatibility policies are documented for releases.
