# 01 — Scheduler and parallel execution

## Why this comes first

Bevy and Unity make data access and scheduling contracts central to safe
parallel work. Our scheduler has explicit read/write declarations and a worker
prepare/execute/apply path; this plan checks that the execution contract remains
predictable as the API evolves.

## Work

- Document `EngineSystem`, `ParallelEngineSystem`, `WorkerSystem`, schedule
  batches, apply boundaries, and web fallback with a minimal public example.
- Specify which input/output values are safe to send to an isolate and produce
  a clear diagnostic for unsupported payloads.
- Define whether read-only prepared data is copied, immutable, or user-owned;
  enforce or clearly document that boundary.
- Exercise cancellation/disposal behavior when a host stops while workers are
  active.
- Add benchmark cases for small jobs, large jobs, data-copy cost, contention,
  and one-versus-many workers before changing defaults.
- Decide whether access declarations should be generated from system
  parameters and how undeclared access is handled.

## Exit criteria

- Main-world storage is never accessed from worker execution.
- A deterministic batch has deterministic merge order and failure behavior.
- Native isolate and web fallback behavior are documented separately.
- Benchmarks identify when parallel dispatch helps instead of assuming it
  always improves frame time.
