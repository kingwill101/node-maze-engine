# 05 — Simulation services and networking

## Comparison cues

The compared engines usually provide simulation primitives separately from
complete replication guarantees. Unity's jobs and content pipeline are engine
services; Bevy and Flecs have adjacent networking ecosystems/addons; EnTT leaves
most multiplayer architecture to the game.

## Work

- Verify deterministic clock, seeded random streams, snapshot/restore, replay,
  and rollback behavior compose correctly.
- Define authority, ownership, stable network identity, delta ordering,
  prediction, reconciliation, and interpolation contracts.
- Add adversarial cases for packet duplication/reordering, entity reuse,
  schema mismatch, stale authority, and interest changes.
- Ensure spatial indexes can drive interest management without becoming a
  hidden source of simulation truth.
- Specify transport/security boundaries and identify which pieces are core
  protocol versus optional transport adapters.

## Exit criteria

- Replay produces repeatable state for the documented deterministic subset.
- Network tests cover loss/reordering simulations and invalid peer data.
- A game can replace the transport without changing gameplay components.
