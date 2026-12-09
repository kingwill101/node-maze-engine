# 03 — Entity graphs, prefabs, and world data

## Comparison cues

Flecs has first-class relation pairs, traversal, prefab inheritance, per-instance
overrides, and child instantiation. Bevy and Unity commonly model references
through components and provide scene/authoring pipelines around them. EnTT
leaves graph and prefab policy largely to applications.

## Work

- Verify general relation indexing, traversal, edge data, cleanup policies, and
  queries under entity destruction and snapshot restore.
- Audit prefab composition, nested variants, override inspection, provenance,
  and propagation behavior for existing instances.
- Define how prefab edits interact with live gameplay mutations and hot reload.
- Review scene archives, unknown component preservation, migration, save slots,
  and incremental writes as one persistence story.
- Add representative Lua-authored scene examples that exercise relations,
  prefab variants, and versioned saves without per-game Dart glue.

## Exit criteria

- Relation and prefab semantics have explicit policies for deletion, ownership,
  and override conflicts.
- Archive changes remain backward compatible or provide tested migrations.
- Lua and Dart author the same supported graph operations.
