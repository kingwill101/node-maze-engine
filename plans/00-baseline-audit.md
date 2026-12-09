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

## Audit result

The repository exports its reusable engine through `package:node/node_engine.dart`.
`test/public_api_test.dart` imports that surface and constructs representative
rendering/tooling contracts. The standalone Orbital Garden example documents
that it uses this public import. Generated LuaLS/JSON metadata has an explicit
`--check` mode in `tool/generate_lua_api_docs.dart`; `test/lua_editor_config_test.dart`
and Lua runtime tests cover the generated API surface.

| Capability area | Public entry points | Behavior evidence | Audit status / boundary |
|---|---|---|---|
| Entities, archetypes, queries, change tracking | `World`, `QueryState`, typed and runtime-key query APIs | `test/world_test.dart`, `test/query_test.dart` | Implemented; native storage/query contract is engine-owned. |
| Schedule graph, system parameters, worker systems | `EngineSchedule`, `System1`–`System4`, `ParallelEngineSystem`, `GameApp.updateParallel` | `test/game_app_test.dart`, `test/system_params_test.dart`, `test/parallel_schedule_test.dart` | Implemented; isolate work requires sendable snapshots/results. Web uses a cooperative fallback, so it does not provide CPU parallelism. |
| Transactions and observers | `World.transaction`, `ObserverOptions`, typed/reflected observers | `test/world_transaction_test.dart`, `test/advanced_observer_test.dart`, `test/world_test.dart` | Implemented; observer-triggered effects and transaction boundaries have explicit limits in the API. |
| Relations, hierarchy, prefab variants | `RelationKey`, hierarchy APIs, Lua `Relation` and `Prefab` libraries | `test/relations_test.dart`, `test/world_test.dart`, `test/lua_behavior_runtime_test.dart` | Implemented across Dart/Lua; prefab inheritance/variants are Lua runtime features, not a general reflected Dart prefab authoring layer. |
| Reflection and Lua scripting | component/resource/event registries, `LuaBehaviorRuntime`, Lua library builder integration | `test/component_binding_test.dart`, `test/resource_binding_test.dart`, `test/event_binding_test.dart`, `test/lua_behavior_runtime_test.dart` | Implemented; Lua is the game-authoring layer, while renderer/platform integrations remain engine plugins. |
| Lua bytecode/build integration | `lualike_hooks`, Flutter build hook, bytecode asset loading | `test/lua_bytecode_asset_test.dart`, build hook in `hook/build.dart` | Source-to-bytecode asset path exists. This is distinct from the optional Zig runtime experiment; the root currently constrains `lualike` to `^0.5.3` and `lualike_hooks` to `^0.2.1`. |
| Snapshots, rollback, saves | `WorldSnapshot`, `WorldSnapshotHistory`, `SceneSaveSlotStore`, archive migrations | `test/world_snapshot_test.dart`, `test/save_slots_test.dart`, `test/scene_archive_test.dart` | Implemented; arbitrary mutable Dart component values need a clone strategy for faithful snapshots. |
| Networking and spatial queries | `NetworkReplicator`, codecs/transport contracts, `SpatialHashGrid` | `test/networking_test.dart`, `test/spatial_index_test.dart` | Implemented as transport-neutral engine services; production transport, hosting, and platform deployment are outside the core. |
| Memory and asynchronous tasks | `WorldMemoryPolicy`, `EcsTaskPool`, task scopes and apply boundary | `test/memory_policy_test.dart`, `test/tasks_test.dart` | Implemented; isolate/sendability and resource ownership still constrain task payloads. |
| Dynamic plugins and hot reload | `GameApp.loadPlugin/unloadPlugin`, `HotReloadCoordinator` | `test/dynamic_plugin_test.dart`, `test/hot_reload_test.dart` | Implemented for tracked engine contributions and registered reload participants; arbitrary external side effects cannot be automatically reversed. |
| Editor/debug/testing support | `EditorSession`, `EngineTestHarness`, diagnostics | `test/editor_test.dart`, `test/engine_test_harness_test.dart` | Widget-independent foundations exist; there is no complete standalone visual editor application in this package. |
| Asset, rendering, physics, audio, scene workflows | asset server, Flutter Scene adapter, physics/audio plugins, archives | `test/assets_test.dart`, `test/render_plugin_test.dart`, `test/physics_plugin_test.dart`, `test/scene_archive_test.dart` | Engine/plugin capabilities, not ECS-kernel responsibilities; renderer requires Flutter Scene/GPU platform configuration. |
| Lua-first bootstrap CLI | No game-creation CLI or LÖVE-style project template is exported | No CLI integration tests found | Missing; this is the next author-facing initiative after the Zig runtime experiment. |
| Zig `lualike_rt` runtime adapter | No Zig runtime selection/adapter is present in Node | No dual-runtime conformance tests found | Missing; evaluate behind an explicit flag and preserve Dart runtime as default. |

This is a source/test inventory, not a platform certification. Native isolate
execution is explicit; browser execution is cooperative. The audit has not
verified every Flutter target, release packaging path, real multiplayer
transport, or performance claim. Those remain acceptance work in plans 01 and
09.

## Ordered findings

1. Evaluate and gate the Zig runtime while preserving current Lua behavior
   (plan 01).
2. Deliver the Lua-only create/run workflow and optional Dart extension seam
   (plan 02).
3. Benchmark and harden parallel dispatch, including transfer overhead and
   worker cancellation (plan 03).
4. Establish platform/build/compatibility evidence before advertising support
   beyond tested targets (plan 09).

The comparison categories already have public implementations and focused test
files for most of the prior ECS roadmap. The two direct user-facing gaps are
the selectable Zig runtime and the game bootstrap CLI; broader editor app,
production networking, and platform certification are explicitly outside the
current implemented scope.

## Exit criteria

- Every row in the comparison matrix has evidence or is marked as a gap.
- No roadmap item is marked complete based only on a type or a documentation
  paragraph; at least one behavior test demonstrates it.
- A short list of the highest-impact remaining gaps is ordered by dependency
  and impact on the Lua-first game-center use case.

Audit complete: the evidence table and ordered findings above satisfy this
phase. The next phase is plan 01.

## Deliverable

Update the capability matrix in this file or link a concise audit table from
here. Do not start later plans until the gaps are distinguished from existing
behavior.
