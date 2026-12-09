# 06 — Editor, diagnostics, and testing

## Comparison cues

Flecs exposes runtime queries, metrics, stats, and a REST explorer. Bevy and
Unity pair ECS data with broader editor and profiler workflows. EnTT provides
reflection and execution utilities but expects host tooling choices.

## Work

- Verify inspector, query preview, schedule graph, live edit, command history,
  snapshot stepping, and rollback against the same public contracts.
- Add an example overlay that demonstrates the editor APIs while keeping the
  engine example readable as a reference project.
- Expand the test harness with deterministic input, clocks, fixtures, schedule
  stepping, snapshot assertions, and Lua helpers where audit finds gaps.
- Add runtime counters for archetypes, queries, allocations, task queues,
  systems, network traffic, and renderer extraction; avoid per-frame allocations
  in diagnostics collection.
- Define a lightweight remote inspection protocol suitable for a local editor
  and web builds, with explicit permissions for mutation.

## Exit criteria

- A bug can be reproduced with a small harness and inspected without custom
  debug code in the game.
- Editor reads are safe during simulation; live writes use validated mutation
  boundaries.
- Diagnostic overhead can be measured and disabled or bounded.
