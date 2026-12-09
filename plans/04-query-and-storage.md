# 02 — Query, data access, and storage

## Comparison cues

Bevy emphasizes typed system parameters and change ticks. Flecs supports rich
runtime queries, including optional terms and relationship traversal. Unity
adds chunk-oriented jobs and enableable components. EnTT offers sparse-set
views and owning/non-owning groups. These are different solutions to query
ergonomics and iteration cost.

## Work

- Audit typed query arities, read/write intent, filters, optional data, runtime
  component queries, and change-detection guarantees.
- Measure archetype query costs and structural churn against the game-center
  workloads; use representative entities and component distributions.
- Identify whether common optional/tag access needs enableable components or
  whether structural add/remove remains the simpler contract.
- Review runtime query plan invalidation, cache lifetime, and diagnostics.
- Improve typed query generation or API ergonomics only where the audit finds
  repeated boilerplate or unsafe casts.
- Document storage tradeoffs and when a plugin should use an index or a
  specialized pool rather than a general ECS query.

## Exit criteria

- Query semantics and invalidation are covered by public API docs and tests.
- Performance-sensitive changes include benchmark evidence and allocation
  measurements.
- Typed Dart queries and runtime Lua queries have explicit, tested boundaries.
