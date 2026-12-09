# 00 — Baseline and capability audit

## Goal

Establish what the current engine actually provides before extending it. The
previous roadmap added broad support for these areas, so this phase verifies
public API reachability, documented semantics, tests, and known limits.

## Work

- Review `docs/ECS_ENGINE_ARCHITECTURE.md`, `docs/LUA_SCRIPTING.md`, and the
  public exports in `lib/node_engine.dart`.
- Build a feature matrix for storage, queries, scheduling, observers, events,
  relations, prefabs, reflection, scripting, persistence, networking, memory,
  async work, tooling, and tests.
- For every claimed feature, record its public entry point, focused test file,
  supported platforms, and deliberate limitations.
- Separate ECS-core features from engine packages, game-specific code, and
  optional integrations.
- Check that the standalone `example/` uses documented public APIs and that
  Lua editor metadata matches the runtime library.

## Exit criteria

- Every row in the comparison matrix has evidence or is marked as a gap.
- No roadmap item is marked complete based only on a type or a documentation
  paragraph; at least one behavior test demonstrates it.
- A short list of the highest-impact remaining gaps is ordered by dependency
  and impact on the Lua-first game-center use case.

## Deliverable

Update the capability matrix in this file or link a concise audit table from
here. Do not start later plans until the gaps are distinguished from existing
behavior.
