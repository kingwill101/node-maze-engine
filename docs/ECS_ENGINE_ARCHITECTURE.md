# Node ECS engine architecture

Node is a Lua-first, Bevy-inspired ECS application framework hosted by Dart.
Dart owns deterministic scheduling, data storage and performance-critical
plugins. Lua owns game composition, components, prefabs, systems and rules.

`package:node/node_engine.dart` is the supported external boundary. It exports
the ECS, assets, physics, audio, Lua authoring, Flutter Scene adapter, portable
custom-effect and environment contracts, render and memory diagnostics, and
procedural-character surface. A public-import contract test prevents those
capabilities from being documented while remaining reachable only through an
internal `lib/...` path.

## Core application

`GameApp` owns one `EngineContext` and the standard lifecycle schedules:

1. `startup` (once)
2. `first`
3. `preUpdate`
4. `fixedFirst`
5. `fixedPreUpdate`
6. `fixedUpdate`
7. `fixedPostUpdate`
8. `fixedLast`
9. `update`
10. `postUpdate`
11. `last`
12. `shutdown` (once, during disposal)

Fixed schedules consume accumulated time deterministically. Systems can carry a
stable label, declare `before` and `after` constraints, and have a run
condition. Invalid dependencies and cycles fail before gameplay proceeds.
`GameApp.start()` explicitly seals plugin configuration, runs `startup`, enters
initial states, and starts extracted sub-apps without executing an ordinary
frame. It is idempotent; `update()` calls it automatically for concise hosts.
Public `runSchedule()` and `applyState()` also establish this boundary before
manual execution. Calling `runSchedule(startup)` is therefore idempotent, while
direct shutdown execution is rejected because `dispose()` owns teardown.
`AppLifecycle` carries a deterministic first-writer-wins `AppExit` request from
native or Lua systems to the embedding host. `NodeSceneView` stops advancing a
requested app and delivers the request once through `onExitRequested`; a game
center may consume it, switch games, and dispose the old app on its own terms.
Native `configureSet` groups systems into reusable phases with shared run
conditions and ordering constraints. A system may belong to several sets; all
set conditions and its own condition must pass. Dependencies may name either a
system or a whole set, and label/set namespace collisions fail explicitly.

Typed `StateMachine<T>` resources advance automatically once per frame after
startup and before `first`. `OnEnter(value)`, `OnExit(value)`, and
`OnTransition(from, to)` are ordinary schedules, so their systems retain the
same ordering, access validation, command flushing, and execution-plan tooling
as every other phase. Initial states receive one `OnEnter` pass. Later changes
queued with `setNext` run exit, emit `StateTransition<T>`, run the exact
transition schedule, and finally enter. `inState(value)` is the native run
condition for state-scoped update systems; Lua's `in_state`, `on_enter`, and
`on_exit` options provide the equivalent authoring surface.
`Commands.spawnScoped(value, components)` attaches `StateScoped<T>` ownership;
owned entities remain visible to `OnExit` systems and their complete hierarchy
is then despawned child-first before transition and next-entry schedules. The
core `hierarchyPostOrder`, `despawnHierarchy`, and deferred
`Commands.despawnRecursive` APIs use `Parent` as their source of truth, even
before cached `Children` data is rebuilt. Lua's `State.spawn`, `State.scope`,
and `Commands.despawn_recursive` share this exact ownership behavior.

`GameApp` is the only application runtime. Games, plugins, and tests register
their systems directly into named schedules. Hosts may use synchronous
`update()` or asynchronous `updateParallel()`; both execute the same compiled
schedule graph and preserve the same deterministic fixed-step boundaries.

Systems may declare component and resource access with `SystemAccess`. An
`EngineSchedule` can report every write/read, write/write, resource, or
exclusive-world ambiguity that lacks a transitive ordering path. Strict
schedules use `ScheduleAmbiguityDetection.error` to reject these graphs before
any system executes; deliberate overlaps can name `allowAmbiguousWith`
exceptions. This metadata is the safety contract used by the parallel
executor.
`EngineSchedule.executionBatches` and `GameApp.executionPlan` expose the
deterministic conflict-free layers. Lua provides the same diagnostic through
`App.schedule_plan`, returning arrays of system names for editor tooling.
Native ordering, batches, and ambiguity results are produced together as an
immutable `CompiledSchedulePlan`. The schedule reuses that plan for execution
and per-frame diagnostics, invalidating it only when a system is added or a set
is configured.

Worker-safe systems implement `ParallelEngineSystem`, or use the typed
`WorkerSystem<I, O>` adapter. Its three phases enforce the world boundary:
`prepare` snapshots ECS input on the main isolate, `execute` receives only
sendable data and runs in a Dart isolate on native platforms, and `apply`
merges its sendable result on the main isolate. Independent systems in one
compiled batch overlap; results are always applied in stable schedule order.
Conflicting component/resource access and explicit ordering split work into
later batches, so a later `prepare` observes every earlier `apply`. Ordinary
systems stay on the main isolate but may run while a conflict-free worker batch
is in flight. Web uses the same API with cooperative futures because browser
Dart does not expose `dart:isolate`. Structural world access is never shared
with a worker; deferred commands and `ApplyDeferredSystem` remain deterministic
main-world synchronization points. `runScheduleParallel()` exposes the same
mode for manually driven schedules.
Every schedule also retains measured execution diagnostics. `GameApp`
exposes completed schedule runs and last/total/maximum elapsed time, while each
registered system reports runs, condition skips, failures, and the same timing
values. Measurements use a monotonic clock, survive across frames, and can be
cleared independently from the compiled plan. This makes the Lua-to-Dart
optimization boundary evidence-driven rather than speculative.
Registration snapshots every ordering set, membership, access declaration,
and ambiguity exception into unmodifiable collections. Mutating a caller-owned
set later therefore cannot corrupt or silently stale the compiled plan.

`GameApp.addLocalSystem<T>` creates typed state lazily for each individual
schedule registration. Reusing one system definition in multiple schedules
does not share its query cursor, event reader, timer, or cache. Initialized
locals are disposed in reverse registration and schedule order during app
shutdown, before resources are released.

Native `addSystem` and `addLocalSystem` registrations may install an `onError`
boundary. It receives a `SystemFailure` containing the system name, engine
context, frame delta, error, and original stack trace, and must explicitly
return `continueSchedule` to run later systems. Without a handler—or for any
other directive—the original error and stack are propagated.
`GameApp.setErrorHandler` installs a world-level fallback; a registration's
`onError` always takes precedence. `SystemErrorHandlers.propagate` and
`continueSchedule` provide standard policies. This boundary is recovery
control, not a transaction: immediate mutations and commands already queued by
the failed system are not rolled back.

`GameApp.addSubApp` attaches independently scheduled ECS applications for
rendering, editor tooling, telemetry, networking, or other isolated workloads.
After the parent `last` schedule, an optional extractor copies a deliberately
small snapshot from the parent `EngineContext`; the sub-app then advances with
its own world, resources, plugins, clocks, fixed timestep, and nested sub-apps.
Sub-apps shut down in reverse attachment order before parent plugin cleanup.
Mutable parent components must never be retained across this boundary.

## ECS concepts

- `World`: flat entities, typed Dart components, and a per-world
  `ComponentRegistry` for structural invariants.
- `Entity`: a compact index/generation pair packed into a JavaScript-safe
  integer. Destroyed slots may be reused without allowing stale Dart, Lua,
  event, scene-tree, or deferred-command handles to alias the replacement.
- `EntityRef` / `EntityMut`: live entity views with runtime component
  introspection and immediate structural mutation outside active queries.
- `Resources`: type-indexed singleton data.
- `Commands`: structural changes deferred to schedule boundaries, including
  fluent `EntityCommands` handles for reserved or existing entities. Queue
  entries carry stable operation names and optional error handlers;
  `GameApp.setCommandErrorHandler` configures the world fallback while
  `Commands.queue` can override it for one command. Failures propagate by
  default with their original stack trace. `GameApp.addApplyDeferred` inserts
  an exclusive synchronization point so later systems in the same schedule
  can deterministically observe commands emitted by earlier systems.
  Creation, bundle patching, requirement-safe component removal, flat
  destruction, and recursive hierarchy destruction all have ordered batch
  forms so procedural worlds can express a complete streaming lifecycle with
  one command entry per phase.
- `EventBus`: typed immediate listeners plus bounded retained streams.
  `EventReader<T>` cursors are independent, so one system never consumes
  another system's events; slow readers receive an explicit missed-event
  count when they exceed retention. Events may carry an `Entity` routing
  target without leaving their typed stream: global readers still observe
  them, while target listeners and readers isolate one generational entity id.
- `GamePlugin`: idempotent installation of systems, resources and other
  plugins. Optional `FinalizableGamePlugin` hooks run in installation order
  after the full plugin graph is built; `CleanableGamePlugin` hooks run in
  reverse order after the shutdown schedule and before resource disposal.
- `PluginGroup`: an immutable ordered plugin bundle. Games can replace,
  disable, re-enable, append, or position members before installation without
  copying a default bundle into application code.
- `createNodeApp`: the optional standard bootstrap for configuring clocks,
  assets, input, Lua ordering, rendering, and game plugins without obscuring
  their normal installation order. Flutter hosts can pair it with
  `FlutterBundleAssetSource` and `FlutterKeyboardInput`; the latter translates
  physical keys into stable `ButtonInput<String>` identifiers and releases
  held keys whenever focus or application ownership changes.
- `ButtonInput<T>` and `AxisInput<T>`: host-fed digital and normalized analog
  device state. `ActionInput` maps named gameplay actions to either surface,
  combines scaled analog bindings from gamepads, pointer deltas, sensors, or
  virtual controls, and preserves the existing two-action digital-axis API.
  Lua exposes the same binding, raw-axis, action-value, and virtual-injection
  operations through its generated `Input` library.
- `FlutterVirtualStick`: a reusable circular pointer/touch adapter for any two
  named axes, with dead-zone correction, multi-pointer ownership, and automatic
  release on cancellation, app replacement, axis remapping, or unmount.
- `FlutterCameraInput`: a reusable pointer/trackpad adapter that resolves an
  explicit controller or the active ECS camera and accumulates look, pan, and
  dolly intent without making Flutter widgets part of simulation state.
- `SceneCameraActionMap3d`: portable action names and response rates consumed
  before camera controllers, allowing keyboard, gamepad, virtual, and Lua-bound
  inputs to share the same fly/orbit/follow movement path.
  Both it and `SceneCameraController3d` are reflected native components with
  archive codecs, so `Node.add_component`, data prefabs, editor schemas, and
  scene serialization use the same configuration rather than special glue.
- Core `SceneMesh3d`, `SceneMaterial3d`, `SceneCamera3d`, and `SceneLight3d`
  components use that same reflected-component path. Lua data prefabs and scene
  archives can therefore create rendered entities without a parallel Dart
  construction step.
- `SceneRenderPolicy3d`, `SceneHighlight3d`, `SceneRenderer3d`, and
  `SceneRenderView3d` are reflected and archive-portable as well, including
  manual-target revisions and custom culling planes. Render extraction retains
  policy-only entities so renderer policy is not contingent on another visual
  component being present.
- `AudioSource3d` and `AudioListener3d` are reflected, archive-portable spatial
  components, while `AudioBusSettings` is a reflected native resource. Generic
  Lua prefabs can therefore carry transport, attenuation, rolloff, Doppler,
  listener, and mixer configuration without audio-specific Dart glue.
- `SceneSemantics3d` and `SceneWidgetSurface3d` provide reflected projected
  accessibility and host-widget surfaces. Their codecs retain semantic actions,
  optional occlusion bounds, text direction, widget input mode, and timed/manual
  update policy, allowing accessible 3D UI to live in Lua prefabs and archives.
- `SceneSplat3d`, `SceneLineSegments3d`, and `ScenePolyline3d` are reflected
  geometry components. Their archive codecs preserve arbitrary crop matrices,
  normals, per-vertex widths/colors, dashed-line controls, partial draw ranges,
  and live revision counters; generic Lua prefabs use the same option names as
  the specialized `Scene` library.
- `SceneReflectionProbe3d`, `ScenePlanarReflector3d`, and
  `SceneIrradianceVolume3d` expose reflected local-lighting capture and bake
  controls. Archive codecs retain probe capture and irradiance invalidation
  revisions, so restored scenes preserve pending renderer work rather than
  silently reverting to initial activation behavior.
- `SceneLod3d` and `SceneSweptGeometry3d` are reflected geometry-orchestration
  components. Their codecs retain LOD thresholds, bias, hysteresis, blending,
  curve/profile settings, and live geometry revisions while preserving the
  native constructors' ordering and path-shape validation.
- `SceneTrail3d`, `SceneInstancedMesh3d`, and `SceneBillboardBatch3d` use the
  same reflected path for renderer-owned dynamic geometry. Archives and Lua
  prefabs preserve trail resets, arbitrary per-instance matrices and custom
  attributes, billboard flipbooks and velocity stretching, batch capacities,
  and renderer synchronization revisions.
- `SceneProceduralMesh3d` is reflected without reducing it to primitive meshes:
  Lua prefabs and archives retain every standard vertex stream, topology,
  indices, arbitrary named attributes, morph targets and weights, dynamic
  upload policy, picking/layer state, and geometry revisions. Decoding uses the
  native mesh constructor so vertex-count and index-range invariants remain
  identical across Dart, Lua, and serialized scenes.
- `SceneParticle3d` and `SceneMeshParticle3d` share one reflected simulation
  vocabulary. Generic Lua prefabs and archives retain constant, uniform, curve,
  and uniform-curve distributions; bursts; shape controls; acceleration, drag,
  gravity, turbulence, color/size evolution, flipbooks, deterministic seeds;
  and mesh geometry/facing/pause state. Both decoders reuse native timing,
  capacity, flipbook, and non-empty-geometry validation.
- `SceneAsset3d` is reflected as the complete portable import request rather
  than only an asset path. Lua prefabs and archives retain model versus
  `.fscene` loading, package/stage options, lazy subtree streaming, model source
  and subtree selection, material variants, imported clip transport and seek
  revisions, validated authored animation channels, and normalized named-node
  transform, visibility, and morph overrides.
- `SceneEnvironment3d` exposes the complete renderer environment graph through
  the same reflection path. Lua prefabs and archives retain environment and
  sky assets, post-processing, color grading, TAA, fog, AO, SSR, GI, god rays,
  depth of field, auto exposure, physical-sky lighting and shadows, plus the
  reset and invalidation revisions used to synchronize live renderer state.
- `SceneEnvironmentVolume3d` embeds that same reflected graph for box or sphere
  volumes, so localized blends can also be authored, archived, and instantiated
  entirely from Lua.
- `NodeSceneView`: the standard Flutter Scene presentation host. It advances
  `GameApp`, reads the configured render sub-app, applies extracted renderer
  and environment state, realizes ECS entities through `FlutterSceneAdapter`,
  and preserves fixed-camera, animated-camera, multi-view, loading, warm-up,
  pixel-ratio, widget-input-debugging, and custom-child hooks from `SceneView`.
  When no host camera or view builder is supplied, it realizes the active
  extracted `SceneCamera3d`, keeping ordinary games entirely ECS-authored.
- Lua plugins: `App.add_plugin` provides an idempotent composition boundary for
  script-defined components, resources, schedules, systems, and nested plugin
  dependencies. Immutable `PluginGroup` configurations provide replace,
  enable/disable, append, and before/after insertion semantics matching the
  native plugin-group surface. Installation order is inspectable and dependency
  cycles report their complete chain. Optional finish hooks run after the graph
  is sealed and before startup; cleanup hooks run once in reverse order after
  scripted shutdown. Games can therefore stay modular without Dart glue.
- `StateMachine<T>`: deferred typed state changes with automatic enter, exit,
  and exact-transition schedules plus transition events.
- `SceneTree`: optional stable paths over flat ECS entities for Lua and tools.

`Resources` tracks typed add, change, and removal ticks. Mutable native access
is explicit through `getMut<T>()`, while replacement through `insert` also
marks the resource changed. `ResourceChangeCursor<T>` readers are independent.
The `resourceExists`, `resourceAdded`, `resourceChanged`, and `resourceRemoved`
helpers create stateful schedule run conditions with private cursors. System-set
conditions are evaluated exactly once per schedule run, so every member sees
the same stateful-condition result.
Generic plugins and inspectors use `getType`/`getMutType` without a compile-time
type argument. `TypeErasedResourceChangeCursor` and `readTypeChanges` retain the
same independent added/changed/removed semantics for reflected resource types;
failed access does not advance the resource clock.
`RunConditions.all`, `any`, and `not` compose reusable predicates with normal
short-circuit semantics. `once` and `every` provide independent stateful
condition instances for initialization and evaluation-rate control. Composite
conditions snapshot their input iterable, preventing later caller mutation
from changing a registered system's behavior. Lua exposes the same primitives
through the documented `Condition` namespace.

Applications can register a `CustomScheduleLabel` with `addSchedule` and run it
explicitly with `GameApp.runSchedule`. `Schedules` is also an ECS resource, so
a system can invoke a custom phase without retaining its parent `GameApp`.
Custom schedules use the same ordering, sets, conditions, and deferred-command
rules as built-in stages, but are never advanced automatically. A schedule may
invoke a different schedule; direct or indirect recursion into an active
schedule fails explicitly.

`World.observe<T>` provides immediate typed add, replace, and remove hooks.
Replacement hooks retain both values, while removal hooks receive the removed
component before a despawn completes. `observeEntities` runs spawn hooks after
the complete component bundle is installed and despawn hooks after the entity
is dead. Observer callbacks may inspect data and enqueue `World.defer`
commands; direct structural re-entry is rejected to keep store iteration and
lifecycle ordering deterministic. Cancel handles make plugin-owned observers
explicitly removable.
`observeComponentKey` extends the same guarded lifecycle hooks to a native
`Type` or `RuntimeComponentKey` discovered through reflection, including
nullable runtime values. Typed `observe<T>` and `observeRuntime` are adapters
over this one implementation, so observer ordering and cancellation cannot
diverge between authoring surfaces.

Each archetype owns dense entity rows and a packed value column for every
native or Lua-defined component in its layout. Typed `query`, `query2`, and
`query3` traversals read those columns and preserve stable entity-id ordering
for deterministic gameplay and tools. Their `queryUnordered`,
`query2Unordered`, and `query3Unordered` counterparts stream packed rows
directly without a result list or global sort; order-independent hot systems
such as physics synchronization use this path. Systems performing immediate
structural mutation must use a snapshotting query or defer those mutations.
`queryComponentKeysUnordered` provides the same option for filters mixing
native and runtime keys. Structural
add/remove/despawn operations move an entity and its values between layouts
using constant-time swap removal, repairing the swapped entity's row location.
Every single-component insertion/removal also records reciprocal archetype
transition edges. Repeating the same structural change resolves its destination
without rebuilding, sorting, and hashing a component set. Bulk patches still
resolve their complete target layout once because they can alter several keys.
These packed columns are the sole component-value storage; change detection
retains only entity ticks and bounded removal records rather than duplicating
values in sparse maps. `World.locationOf` exposes an ephemeral `(archetypeId,
row)` snapshot for diagnostics; Lua provides the same data through
`World.location(entity)`. Arbitrary `QueryFilter`/Lua queries select matching
layouts before visiting their packed entity rows. `World.archetypes` and Lua's
`World.archetypes()` expose layout IDs, component sets, live row counts,
inactive layouts, and cached add/remove edge counts for diagnostics. IDs remain
stable until explicit or policy-driven empty-archetype reclamation; callers
should treat them as ephemeral diagnostic handles like row locations. Lua-defined component
names receive stable `RuntimeComponentKey` identities in the same index and
store their individual values through `World.addRuntime`; native and runtime
keys can therefore participate in one mixed structural query. Runtime keys use
the same world tick, bounded removal history, profiling statistics, and
synchronous observer guard as typed Dart components. Independent
`RuntimeComponentChangeCursor` readers expose those events to native plugins
without knowing a Lua component at compile time. The aggregate
`ScriptComponents` value remains a serialization mirror for existing scene
archives rather than being the query identity.
`ComponentKeyChangeCursor` and `readComponentKeyChanges` likewise observe
added, changed, removed, and truncated history for either a reflected native
`Type` or `RuntimeComponentKey`. Typed and runtime-specific cursors remain
convenience APIs; every cursor can be reset for deterministic replay in tools.

`World.validateStorage` performs an explicit full consistency scan for tests
and tooling. It verifies dense row uniqueness, entity/location agreement,
column/key alignment, column lengths, live membership, transition destinations,
and reciprocal add/remove edges. The returned `WorldStorageDiagnostics`
snapshot reports rows, columns, values, component identities, pending commands,
reserved entities, and transition-cache size. Lua exposes the same validated
snapshot through `World.diagnostics()`; it is intentionally not a per-frame
hot-path API.

Native systems that need more than the typed `query`, `query2`, and `query3`
helpers use a reusable `QueryState`. `QueryFilter` composes any number of
required (`all`), disjunctive (`any`), excluded (`none`), newly added, and
changed component keys. A key may be a native Dart `Type` or a
`RuntimeComponentKey`, so performance-critical systems can query Lua-defined
gameplay state without a parallel query API or a matching Dart class. Added
and changed keys implicitly become required. Each state owns its cursor,
matching Bevy's per-system change detection:

```dart
final movers = QueryState(QueryFilter(
  all: const [Transform3, Velocity],
  any: const [Player, Enemy],
  none: const [Paused],
  changed: const [Velocity],
));

for (final entity in movers.read(context.world)) {
  final velocity = context.world.get<Velocity>(entity);
  // Performance-critical native update.
}
```

Mixed filters use the same shape:

```dart
const aggro = RuntimeComponentKey('game', 'aggro');
final activeEnemies = QueryState(QueryFilter(
  all: const [Enemy, aggro],
  none: const [Paused],
  changed: const [aggro],
));
```

`peek` evaluates without consuming changes, `read` advances through the
captured world tick, and `reset` replays changes from the beginning. Query
snapshots are eager and immutable, so later structural command flushes cannot
change the entity list currently being processed.
`QueryState(filter, unordered: true)` skips entity-id sorting and preserves
direct archetype row order for order-independent native systems.
Both `QueryState` and `QueryRowState` retain a world-owned
`ComponentQueryPlan`. A plan evaluates each structural archetype at most once
and incrementally considers only layouts created after its previous run,
matching Bevy's cached-query behavior. `World.prepareComponentQuery` plus
`queryPrepared`/`queryRowsPrepared` exposes the same optimization to custom
native tooling; plan diagnostics report scanned layouts, matching layouts, and
refresh passes. Plans reject reuse with a different world.
Between reclamation passes the world maintains an append-only archetype-ID
index, so refresh starts by directly indexing the first unseen layout rather
than linearly skipping old map entries. Reclamation advances an internal epoch;
prepared plans rebuild their match list on first use instead of retaining
removed layouts or missing compacted ones. `archetypeChecks` and
`lastRefreshChecks` expose the predicate work independently of total layouts.

`WorldMemoryPolicy` applies deterministic limits to live-plus-reserved entities,
known archetypes, and packed component slots. `WorldMemoryBudgetExceeded`
reports the failed budget without partially mutating storage, and batch
creation runs transactionally. Empty layouts can be reclaimed explicitly or
at a configurable threshold. Logical `WorldMemoryOwner` labels provide
per-game, plugin, or streamed-chunk entity and component-slot accounting; labels
participate in snapshots and disappear on despawn. Hot component types may opt
into bounded `ComponentPool<T>` reuse with a reset callback. These metrics count
portable storage units instead of guessing Dart heap byte sizes.
Lua runtimes canonicalize named structural filters into the same prepared
plans, including `any_of` branches. Repeating `World.query_rows` or running a
system therefore reuses its archetype match cache while newly introduced Lua
component layouts are discovered incrementally. `World.query_cache()` reports
per-VM aggregate plan, scan, match, and refresh counts for profilers.
`QuerySnapshot` and `QueryRowSnapshot` provide `getSingle` and
`getSingleOrNull` cardinality contracts. Lua exposes the equivalent
`World.query_single`, `query_single_or_nil`, `query_row_single`, and
`query_row_single_or_nil` functions, preventing duplicated players, cameras,
or directors from being silently accepted as the first array element.
Snapshots also expose lazy `pairs()` traversal and an O(1) `pairCount` for
unique unordered combinations. Lua's `World.query_pairs` and
`World.query_row_pairs` return the equivalent pair records and accept an
optional maximum so scripts can reject accidental quadratic result growth.
`World.matchesPrepared`, `queryManyPrepared`, and `queryRowsManyPrepared`
resolve application-owned entity lists through their current packed locations,
without visiting unrelated archetypes or rows. Lua's `World.query_many` and
`World.query_rows_many` provide the same ordered, duplicate-preserving path for
selections, hierarchy members, relationship targets, and network-interest sets.
Native `QueryState.readMany`/`peekMany` and
`QueryRowState.readRowsMany`/`peekRowsMany` layer independent lifecycle cursors,
optional/presence columns, and conservative write tracking over that targeted
lookup, so hot systems do not need a separate filtering implementation.
Read-only targeted queries preserve duplicate ids. A writable `readRowsMany`
requires a disjoint target list and throws `DuplicateQueryEntityException`
before advancing its cursor when an entity repeats; `peekRowsMany` remains
duplicate-safe because its returned rows are contractually read-only.

Component removal history is bounded per component type (1024 entries by
default), and added/changed indexes retain only live component instances.
`ComponentChanges.missedRemovals` and the cursor's cumulative
`missedRemovals` make slow-reader truncation explicit, following the retained
event-stream contract. `World.changeTrackingStats` exposes live, retained, and
pruned entry counts for profiling long-running worlds. Lua-defined component
history is recorded by this unified world tracker and has the same bound;
`World.query_changes` reports
`removals_truncated = true` when its serialized cursor falls behind.

## Lua-first authoring

LuaLike hosts receive all Dart functions as `List<Object?>`; the bridge never
registers scalar-argument Dart closures.

`World.exists`, `World.components`, and `World.inspect` expose live entity
identity and reflected component snapshots to Lua. Enumeration merges dynamic
script components with plugin-registered native bindings, so inspectors and
generic gameplay code do not depend on Dart storage types.

Lua currently supports:

```lua
Component.define("velocity", { x = 0, y = 0, z = 0 })
Resource.insert("difficulty", { multiplier = 1.5 })

App.add_system("movement", "fixed_update", {
  query = {
    fetch = { "velocity" },
    write = { "transform" },
    without = { "paused" },
  },
}, function(rows, delta)
  for _, row in ipairs(rows) do
    local velocity = row.components.velocity
    local transform = row.components.transform
    transform.x = transform.x + velocity.x * delta
    transform.y = transform.y + velocity.y * delta
    transform.z = transform.z + velocity.z * delta
  end
end)
```

`fetch` and `write` are implicit structural requirements and automatically
declare scheduler read/write access. Writable Lua rows are schema-validated as
a complete batch after the handler succeeds, then committed and marked changed.
Native Dart hot systems use `World.queryRowsMut` or
`World.queryRowsMutUnordered`; these read packed columns directly and
conservatively mark only declared write keys as each lazy row is consumed.
`World.queryMut<T>` is the concise single-component equivalent. Ordinary
`query`, `query2`, `query3`, and `queryRows` remain read-only for change-tracking
purposes even though Dart component objects may themselves be mutable.
`World.queryRows(optional: ...)`, `QueryRowState.optionalRead`, and Lua
`fetch_optional` provide Bevy-style optional columns: they never restrict the
matching archetypes, and absent keys are omitted from the row. Native rows use
`row.contains(key)` to distinguish an absent runtime component from one whose
stored value is explicitly `null`.
`World.queryRows(presence: ...)`, `QueryRowState.presence`, and Lua's `has`
provide Bevy-style `Has<T>` data without fetching the component value. Lua
rows expose the requested booleans through `row.has`; presence reads are also
included in inferred scheduler access so they cannot race an unordered writer.
Single-entity mutation follows the same explicit contract. Typed `getMut<T>`,
reflected `getMutType`, runtime `getRuntimeMut`, and mixed-key
`getMutComponentKey` conservatively mark change ticks before returning the live
value. Missing keys throw without advancing time, while a stored nullable
runtime value remains a valid mutable access. `EntityMut` mirrors every path.
Native `ComponentQueryClause` values and Lua `any_of` clauses compose complete
structural alternatives. This expresses filters such as `(player + grounded)
OR (enemy + flying)` while the outer query still supplies shared requirements,
exclusions, lifecycle filters, and fetched columns.

Native systems that need both lifecycle filters and packed data retain a
`QueryRowState`. It combines `QueryFilter` with explicit read/write columns,
owns an independent change cursor, and supports deterministic or direct
archetype order. `readRows` advances the cursor and marks matched write columns;
`peekRows` does neither and its live component references must be treated as
read-only:

```dart
final movers = QueryRowState(
  QueryFilter(changed: const [Velocity]),
  read: const [Velocity],
  write: const [Transform],
  unordered: true,
);

for (final row in movers.readRows(context.world)) {
  row.component<Transform>().x +=
      row.component<Velocity>().x * deltaSeconds;
}
```

Structural creation is command-buffered. `Commands.spawn` reserves a stable id
immediately, accepts a name-to-fields component bundle, and may be chained with
more commands while the entity remains invisible to the running query. Script
components and plugin-reflected native Dart components can share one bundle.
Native bundles are expanded before storage mutation and materialize directly
into their final packed archetype row; a spawn never walks through one
temporary layout per component. `World.addAll`, `EntityMut.insertAll`, and
deferred `EntityCommands.insertAll` likewise apply a complete native bundle
with at most one archetype transition while preserving add/replace observers.
`World.createBatch` snapshots and validates every input bundle before creating
the first entity. `Commands.spawnBatch` reserves the matching ids immediately
but queues one deferred materialization operation for the complete batch. Lua's
`Commands.spawn_batch` expands component requirements before crossing the host
boundary and returns ids in input order, making generated levels efficient
without weakening normal lifecycle hooks or deterministic ordering.
`World.addAllBatch` validates liveness and expands every native requirement
before its first patch; deferred `Commands.addAllBatch` carries matching
entity/bundle arrays through one command entry. Lua's `Commands.add_batch`
performs the equivalent named reflected-component update in one host call and
one deferred operation. `World.removeTypes` removes a native component bundle
with one archetype transition, allowing a requiring component and its
requirement to leave together. Its world/command batch forms preflight every
entity against its final type set before the first mutation; Lua
`Commands.remove_batch` provides the same dependency-ordered named surface.
Flat and hierarchy-aware batch despawn APIs complete the symmetry needed by
chunk streaming and encounter cleanup, deduplicating overlapping recursive
roots while preserving deterministic child-first order.
`World.patchRuntime` provides the equivalent addition/replacement/removal batch
for dynamic component keys. The Lua bridge uses it when mirroring a script
bundle, so any number of Lua-defined component keys are synchronized with one
packed-row transition instead of one transition per key.
`World.patchComponentKeys` generalizes that operation across native `Type` and
`RuntimeComponentKey` identities. It expands native and runtime requirements,
checks removals against the final mixed layout, preserves deterministic
observer order, and performs no more than one archetype transition. Immediate
`Node.add_component`, deferred `Commands.add`, writable query commits, and Lua
batch patches therefore do not create temporary layouts when one authored
bundle mixes plugin-native and game-defined data.
`World.patchComponentKeysBatch`, `Commands.patchComponentKeys`, the matching
command batch, and fluent `EntityCommands.patch` expose the same operation to
native editor tools and systems without falling back to repeated type-erased
insertion calls. Deferred methods snapshot caller-owned maps and lists before
they enter the command buffer.
Mixed patch batches prepare requirement expansion, final-layout removal
validation, destination rows, and observer payloads for every entity before
applying the first mutation. A later invalid entity therefore cannot leave an
editor transaction or streamed chunk partially updated. Lua `add_batch` and
`remove_batch` use this same native transaction and reject duplicate targets.
Only identifiers reserved by a world may be materialized. Reused indices carry
an incremented generation in the packed integer, while initial allocations
remain the familiar `1, 2, 3...` sequence. Exhausted generations retire their
slot instead of wrapping into an old identity.

Portable scene archives enumerate independent `RuntimeComponentKey` columns
directly, preserving each namespace, name, JSON-compatible value, and explicit
null value. Capture order is deterministic and restore batches all runtime
values into the entity's final archetype. Consequently `SceneArchive.capture`,
JSON encode/decode, restore, and clone retain components created with
`Component.define` as true structural ECS components rather than flattening
them into an aggregate container.
`SceneArchiveAsset` makes the same versioned data a typed, immutable asset.
`SceneArchiveAssetPlugin` is installed immediately after `AssetPlugin` in the
default group and loads `.scene.json` or `.node-scene` templates. Lua can load,
inspect, preload, retain, and repeatedly instantiate those handles through
`SceneArchive.load`, `state`, `data`, and `instantiate`; restoration still uses
the world-owned codec and runtime-component registries. Every `EngineContext`
also owns a default `SceneTree`, so standalone packages get path remapping
without host-specific setup while an injected tree remains authoritative.
`SceneArchiveSpawner` assigns stable instance IDs and records each restored
entity set. Instance teardown is deterministic and child-first, unregisters
paths, tolerates entities already removed by gameplay, and detaches externally
attached children rather than destroying them. Lua exposes lookup and teardown
through `SceneArchive.instance` and `SceneArchive.despawn`; resource disposal
cleans up every remaining instance.

Lua data prefabs cover the lighter-weight authoring case between raw bundles
and serialized scene archives. A `PrefabDefinition` is an inspectable component
bundle with optional single inheritance, recursively composed children, and
setup hooks. Base and derived component fields merge deterministically,
instance overrides win last, inherited definitions are copied rather than
mutated, and cycles fail before an entity is created. Factory-function prefabs
remain supported for fully procedural construction.
Versioned JSON prefab catalogs move those definitions into the typed asset
pipeline. Lua's `Prefab.load` and `Prefab.reload` retain the text handle, decode
portable data, validate the complete inheritance/composition graph, and commit
all names transactionally. Failed loads or reloads preserve the previously
usable registry, allowing editor refresh without leaving half-updated content.
Scheduled gameplay uses `Prefab.spawn` and `Prefab.spawn_batch`, which preflight
resolved hierarchies and then reserve every entity through `Commands`. The
batch form flattens multiple hierarchy roots into one world batch operation for
procedural chunks and encounter waves. Component materialization,
scene-path registration, and canonical parent relationships share the normal
FIFO deferred boundary. Setup-bearing prefabs are rejected on this path because
imperative hooks cannot safely target reserved entities; immediate
`Prefab.instantiate` remains available for startup and editor construction.

Components may declare Bevy-style requirements. Spawning or adding the root
component recursively installs missing dependencies with their declared
defaults; explicit bundle values win. Native reflected bindings promote every
fully native `requires` edge into the world's typed `ComponentRegistry`, so
`World.create`, immediate insertion, deferred `Commands`, Lua bundles, and
scene archive restoration enforce the same dependency graph. Names that do not
yet resolve to native bindings remain available for Lua-defined targets.
Dependency cycles fail before application startup or bundle mutation. Removing
a component while a present component requires it fails, so the invariant also
holds when additions and removals share a frame:

Lua declarations additionally register their defaults and Lua-to-Lua
requirement edges in the world's `RuntimeComponentRegistry`. Consequently
direct `World.addRuntime`, batched `patchRuntime`, deferred runtime commands,
scene archive restore, and every Lua VM use one dependency graph. Expansion is
dependency-first, snapshots default data for each entity, preserves existing
implicit dependencies, permits atomic removal of a dependent and its
requirements, and rejects unknown targets or cycles before changing an
archetype. Cross-boundary Lua/native edges continue through the reflected
binding expansion described above.

Runtime descriptors are recursively immutable snapshots. Identical
declarations from isolated Lua VMs are idempotent, while divergent declarations
for the same namespaced key fail instead of silently changing another game's
type universe. Each script load stages all of its declarations, validates the
combined world graph for missing targets and cycles, and commits atomically;
a failed load leaves the previously valid registry untouched.

```lua
Component.define('velocity', { x = 0, y = 0 }, {
  requires = { transform = { x = 0, y = 0, z = 0 } },
})
Component.define('player_controller', { speed = 8 }, {
  requires = { velocity = true },
})
```

For concise lifecycle reactions, `Observer.add` builds a change-filtered system
without repeating the query envelope:

```lua
Observer.add('velocity_cleanup', 'velocity', 'removed', 'post_update',
  function(entities, delta)
    for _, entity in ipairs(entities) do
      Event.send('velocity_removed', nil, entity)
    end
  end)
```

Lua schedules have the same deterministic dependency model as native Dart
schedules. An options table can separate the query from scheduling metadata:

```lua
App.configure_set("simulation", "fixed_update", {
  before = "animation",
  run_if = function(entity, delta)
    return not Resource.get("game").paused
  end,
})

App.add_system("movement", "fixed_update", {
  in_sets = {"simulation", "gameplay"},
  query = { with = { "transform", "velocity" }, changed = "velocity" },
  local_state = { distance = 0 },
}, move_entities)

App.add_system("animation", "fixed_update", animate_entities)
```

Scripts may define explicit phases with `App.add_schedule(name)`, inspect them
with `App.schedules()`, and invoke them using
`App.run_schedule(name, entity, delta)`. Recursive execution of the same phase
is rejected, while nested execution of a different phase is permitted.

`before` and `after` accept a system label, set name, or an array of either.
Unknown dependencies, duplicate labels/sets, and cycles are errors. Stable
insertion order resolves systems that have no explicit relationship. A skipped
change-filtered system retains its cursor and observes accumulated changes when
its `run_if` condition becomes true again.

`in_sets` accepts one name or an array. The older singular `in_set` remains an
alias for existing games. Sets referenced by membership are created
implicitly, so a plugin or script may configure them before or after adding
their systems.

Lua can send and manually read retained events through `Event.send`,
`Event.read`, and `Event.read_all`. Systems may instead declare
`events = "damage"` (or an array of names) in `SystemOptions`; their handler
receives a sequence-ordered `ScriptEvent[]` as its third argument. Every
system owns independent event cursors, including systems in separate Lua VMs.
`local_state` is deep-copied when a system is registered and passed to its
handler as the fourth argument. It persists between runs without becoming a
global resource, and nested tables cannot alias the initial state or another
system registration.
`on_error = "continue"` provides explicit best-effort recovery. A function may
instead receive `(error, system, schedule)` and return `true` to continue; any
other return propagates the original failure. Failed writable query handlers
do not commit their copied rows, but direct mutations and queued commands are
not transactional and remain the script author's responsibility.
`App.set_error_handler` sets the VM-wide fallback for registrations without an
`on_error` value, and `nil` restores fail-fast behavior.

Lua state machines use the same deferred-transition rule as Dart states:

```lua
State.define("flow", "menu")

App.add_system("gameplay", "update", {
  in_state = { name = "flow", value = "playing" },
}, update_gameplay)

App.add_system("open_level", "update", {
  on_enter = { name = "flow", value = "playing" },
}, build_level)

State.set("flow", "playing")
```

`State.set` queues rather than immediately applies a value, preventing systems
later in the same schedule from observing a partially transitioned world.
`in_state` runs continuously, while `on_enter` and `on_exit` run once for the
committed transition. Each transition also emits `state_changed` and
`state_changed:<name>` buffered events with `name`, `from`, and `to` fields.

The Lua surface includes `App`, `System`, `World`, `Commands`, `Component`,
`Resource`, `State`, `Event`, `Node`, `SceneTree` and `Prefab`. Existing `ready`, `update` and
`fixed_update` callbacks remain compatible and run alongside registered
systems.
`LuaBehaviorScheduler.update` and `fixedUpdate` drive those schedules through
one serialized dispatcher. Every fixed request retains its own delta and
submission-time input snapshot while a VM is busy. Only adjacent pending frame
requests coalesce; they cannot cross a fixed request. Behaviors complete in
attachment order, signals are delivered at the next safe dispatch, and deferred commands
flush after every completed behavior batch. Frame-driven presentation logic
therefore does not need to masquerade as deterministic simulation.
`LuaBehaviorScheduler.diagnostics` snapshots request and coalescing counts,
submitted versus dispatched time, behavior failures, and last/total/maximum wall
time separately for each clock. It also reports live behavior, busy, and
pending-batch state. These measurements can be cleared without detaching VMs.
Every callback failure emits a targeted `LuaBehaviorFailure` ECS event with
the entity, frame/fixed/shutdown phase, original error, and stack trace. The
default scheduler policy runs the VM's shutdown lifecycle and detaches it,
preventing the same broken script from producing an unhandled error every
frame. Hosts may instead select continue or propagate policies globally.

## Plugin boundary

Plugins may implement `DependentGamePlugin` to declare configured plugin
values that must build first. `GameApp` installs the resulting graph once in
topological order, reports the resolved `pluginOrder` and
`pluginDependencies`, rejects duplicate edges and complete dependency cycles,
then runs finish hooks forward and cleanup hooks in reverse. A plugin is not
marked installed until its build succeeds.

Lua `LuaPlugin.dependencies` provides the same declarative composition model.
Dependencies install before the owning builder, remain idempotent when shared,
participate in cycle detection, and appear in `App.plugins()` completion order.
Both plugin layers support explicit runtime loading, dependency-aware unload,
and replacement. Native `GameApp.unloadPlugin` tracks Dart systems, system
sets, schedules, sub-apps, resources, and reflected bindings. Lua
`App.unload_plugin` tracks script systems, sets, schedules, runtime components,
and required modules. Unload preflights live storage, active schedules, and
cross-plugin graph references before invoking cleanup or mutating registries.

## Unified hot reload

`HotReloadPlugin` installs one `HotReloadCoordinator` shared by game code,
tools, and Lua. A reload is expressed as dependency-linked
`HotReloadTarget`s, allowing a script asset to reload before a prefab catalog,
a scene before its material cache, or a replacement plugin before state
migration. The coordinator topologically validates the complete plan before
running any target.

Every driver may return a compensating action. The coordinator captures a
world snapshot at the flushed boundary, applies targets in dependency order,
validates native and runtime component graphs, compiles every schedule, then
runs registered state migrations. A failure unwinds compensating actions in
reverse and restores the world snapshot. `HotReloadEvent` exposes started,
applying, migration, completion, rollback, and failure phases; retained
`HotReloadReport`s expose revision, target order, and elapsed time. Successful
report history is bounded, while `HotReloadDiagnostics` retains revision,
active state, completion/failure totals, and the last structured failure.

Built-in drivers cover dependency-aware asset paths (including scripts,
scenes, and prefab catalogs), dynamic plugin replacement, system-graph
callbacks, and state migration. `SceneShaderMaterialRegistry` adds atomic
shader/FMAT reload plus cache checkpoints and can register material and shader
drivers with the coordinator. Failed asset edits retain the last usable value
and dependency graph instead of poisoning the cache. Custom engine extensions
register another named driver without modifying the coordinator.

## Editor and debugging surface

`EditorPlugin` installs a backend-neutral `EditorSession`. It deliberately
contains no Flutter widgets, so an in-game overlay, DevTools extension, or
remote web editor can consume the same immutable inspection values. The
session inventories entities with native and runtime Lua components,
resources, memory owners, and archetype locations. `EditorQuery` previews
mixed component-key filters with explicit result limits, and `editEntity`
applies live component replacements/removals inside a world transaction.

`inspectSchedule` exposes stable system nodes, declared ordering edges,
conflict-free execution batches, access declarations, sets, and ambiguities
for graph visualization. The world retains a bounded `WorldCommandRecord`
history containing command names, outcomes, errors, and timings while also
exposing the pending queue. `stepFrame` temporarily advances a paused app by
one frame after capturing a `WorldSnapshot`; `rewind` restores that checkpoint
and discards newer timeline branches. Checkpoint and command histories are
bounded and can be cleared explicitly by editor hosts.

## Networking and replication

`NetworkingPlugin` installs a transport-neutral `NetworkRuntime`, reflects the
`network_identity` component for both Dart and Lua, and owns cleanup of an
attached transport. `NetworkTransport` carries typed replication/RPC messages;
the included synchronous `InMemoryNetworkHub` is suitable for tests, local
multiplayer, and authoritative simulations, while WebSocket or WebRTC adapters
can implement the same interface without changing gameplay code.

`NetworkReplicator` maintains an independent baseline per peer and emits stable
entity spawn, despawn, component update/removal, ownership, and authority
deltas. Capture accepts an interest filter for spatial/chunk visibility.
Application is transactional, enforces configurable authority policy, rejects
forged senders, and publishes typed lifecycle events only after the world
commit succeeds. Message sequences suppress duplicates, transport envelopes
cannot spoof their sender, failed sends reset the peer baseline for a complete
resynchronization, and packets may carry acknowledgement sequence numbers.

Native components opt in through `ReplicatedComponentCodec`; Lua/runtime
components opt in directly in their component schema with
`replicate = true`. The registry discovers these runtime components and uses
portable deep values, so ordinary Lua gameplay state needs no Dart codec.
`NetworkRpcRegistry` provides named reliable/unreliable RPC dispatch with
optional entity targets. `NetworkInterpolationBuffer` supplies bounded,
time-ordered render interpolation, while `NetworkPrediction` records world
checkpoints and inputs, restores authoritative state, replays unacknowledged
inputs, and restores both world and history if reconciliation fails.

`DefaultPlugins` is the reusable baseline and currently installs:

- `TimePlugin`: scaled and unscaled render-frame clocks plus deterministic
  fixed-step time; every `GameApp` has a `TimeControl` resource for pause and
  non-negative relative speed, and fixed schedules stop consuming time while
  paused;
- `InputPlugin`: platform-neutral button transitions and named action maps;
- `TransformPlugin`: local/global transforms plus parent/children propagation;
- `LuaBehaviorPlugin`: a shared behavior scheduler wired to both frame and
  fixed schedules, reflected `lua_behavior` component reconciliation, and
  automatic VM teardown during plugin cleanup. Component replacement hot-loads
  a new inline or asset-backed VM; disable/removal detaches it. Reconciliation
  consumes `ComponentChangeCursor<LuaBehaviorScript>` lifecycle deltas, so an
  idle frame performs no per-entity behavior scan. Bounded removal-history
  overflow falls back to one full consistency scan. Attachment diagnostics
  expose incremental reads, processed changes, asset reloads, and overflow
  scans for profilers and editor tooling. Each entity owns a serialized
  attachment chain, so rapid editor saves or component replacements cannot
  interleave VM startup, shutdown, and asset-retention ownership.

Platform adapters feed stable button codes into `ButtonInput<String>` before
`GameApp.update`. Game code consumes named actions through `ActionInput`, so
keyboard, controller and touch mappings do not leak into gameplay systems.

The application seals ordinary `addPlugin` composition before its first startup
schedule. This gives initial finalizers a complete plugin graph. Explicit
`loadPlugin`, `unloadPlugin`, and `reloadPlugin` calls provide the checked
runtime mutation boundary and run dynamic finish hooks immediately. Shutdown
remains exactly once even when widget owners call `dispose` repeatedly;
shutdown systems run while ECS resources are available, then plugin cleanup
unwinds dependencies before disposable native resources are released.

Each isolated Lua VM exposes matching `Time` clocks and named `Timer` values.
Timers select `frame` or `fixed` time, preserve repeating-timer overshoot, can
pause independently, support the `timeout` callback, and
also emit buffered `timer_finished` and `timer_finished:<name>` events. This
keeps pause screens, slow motion, cooldowns, animation cues, and deterministic
gameplay timers in Lua without adding host-specific Dart branches.

Hierarchy is represented by `Parent` and `Children`, while
`TransformPropagationSystem` computes `GlobalTransform` from `LocalTransform`.
Cycles and references to dead parents fail loudly rather than producing corrupt
render transforms.

`SceneRenderPlugin` owns the renderer boundary. After the gameplay `last`
schedule it copies mesh, material, light, camera, asset,
particle and environment components into an immutable `ExtractedScene`. The
snapshot lives in an isolated `render` sub-app rather than the gameplay world.
`FlutterSceneAdapter` realizes that snapshot with cached Flutter Scene geometry
and light components. It also maps active ECS cameras to `PerspectiveCamera`,
loads cached `SceneModel` GLB assets and animation specs, keeps stable
`ParticleEmitterComponent` instances across rebuilds, and applies Flutter
Scene environment/post-processing settings. This separation keeps GPU objects
out of the ECS world and makes an alternate renderer or headless server
possible.

Game-specific rules must move out of the host application. The intended plugin
layers are:

- core: time, schedules, state, events and hierarchy;
- platform: input, persistence, window and lifecycle;
- scene: render extraction and Flutter Scene realization;
- assets: handles, loading, caching and hot reload;
- physics: generic colliders plus optional optimized backends;
- audio: buses, spatial sources and music;
- scripting: Lua VMs, schemas, systems and script reload;
- UI: Lua-authored HUD and menus;
- game packages: Pac-Man, Moonfall and Brasscap rules only.

Native Dart systems and Lua systems share component data. A game can replace a
Lua system with an identically-labelled native plugin after profiling without
rewriting its scenes or entities.

The typed `AssetServer` deduplicates normalized paths, preserves handles across
hot reloads, and emits retained `AssetEvent<T>` values for add, load, modify,
failure, and removal. Concurrent reload callers share the active generation.
Removal or server shutdown invalidates that generation, completes waiters with
`AssetLoadCancelledException`, disposes any late result, and cannot emit a
stale loaded event after removal.
Loader calls through `AssetLoadContext.load` form a typed dependency graph.
Cycles fail explicitly instead of deadlocking two `wait` calls, dependencies
and dependents are inspectable through type-erased `AssetReference` values,
and `reloadPath` rebuilds transitive dependents in deterministic dependency
order after the changed asset succeeds.
`recursiveState` distinguishes a locally decoded asset from one whose complete
transitive graph is ready, and `waitRecursive` follows the live graph until
every descendant is loaded or propagates the first deterministic failure.
`AssetLoadGroup` collects heterogeneous handles for scene/package preloading.
Its progress snapshot counts the union of every dependency closure, so shared
textures or shaders are not double-counted, failures take precedence, and an
empty group is immediately complete. A wait observes members added while it is
suspended, allowing streaming directors to extend a load gate safely. Lua owns
VM-local group identifiers through `Assets.group`, `group_add`,
`group_progress`, `group_wait`, and `group_release`.
`AssetRetentionScope` supplies explicit cache ownership independently of load
groups. Each retained root protects its live transitive dependency closure;
overlapping scopes use reference counts. `collectUnused` deterministically
disposes every unprotected asset dependent-first, preserving resources required
by retained scenes and returning an inspection report. Manual removal detaches
stale scope claims, and Lua behavior exit releases every VM-owned scope. Lua
exposes this lifecycle through `Assets.scope`, `retain`, `unretain`,
`scope_members`, `scope_release`, and `collect_unused`.

Fieldless native tags use `ReflectedNativeMarker<T>`, which supplies the empty
schema and portable codec automatically. Core gameplay components such as
`mover`, `player`, `ghost`, `door`, `key`, and `trap` are installed this
way or as ordinary reflected bindings, so they are authored through the same
Lua APIs as plugin-defined components rather than through a query-only switch.
The native `BossTag` deliberately retains its compatibility bridge because the
Dreamseed package owns `boss` as a richer script component.

Plugins expose performance-critical Dart components to the same generic Lua
surface through `NativeComponentBindingRegistry`. A binding supplies a stable
name, encoder, decoder, and the same reflected field schema used by
`Component.schema`. Lua can then use `Component.new`, `World.get`, queries,
change filters, `Commands.add`, and `Commands.remove` without another bespoke
host callback:

```dart
app.registerComponent(
  ReflectedNativeComponent<Health>(
    name: 'health',
    schema: const {
      'defaults': {'current': 100},
      'fields': {
        'current': {'type': 'integer', 'min': 0},
      },
      'allow_extra': false,
    },
    encoder: (value) => {'current': value.current},
    decoder: (data) => Health((data as Map)['current'] as int),
  ),
).registerResource(
  ReflectedNativeResource<GameRules>(
    name: 'game_rules',
    encoder: (value) => {'difficulty': value.difficulty},
    decoder: (data) => GameRules((data as Map)['difficulty'] as int),
  ),
).registerEvent(
  ReflectedNativeEvent<DamageEvent>(
    name: 'damage',
    encoder: (event) => ReflectedEventValue(payload: {'amount': event.amount}),
    decoder: (data, source) =>
        DamageEvent((data as Map)['amount'] as int, source: source),
  ),
);
```

These fluent methods are intended for `GamePlugin.build`. Registration closes
when the app starts, keeping the reflected type universe deterministic. The
lower-level registries remain available for engine integrations that do not
own a `GameApp`.

Native Bevy-style resources use the parallel `NativeResourceBindingRegistry`
and `ReflectedNativeResource<T>` contract. Once registered, the existing Lua
`Resource.insert/get/has/init/remove/names` API operates on the actual typed
Dart singleton. `Resource.schema(name)` exposes its reflected fields and
`Resource.registered()` lists available native resource types for tools and
editors. Names without a native binding remain Lua-owned resources.

Typed event plugins use `NativeEventBindingRegistry` and
`ReflectedNativeEvent<T>`. Lua's existing `Event.send/read/read_all` methods
then decode and retain the actual Dart event type, while `Event.schema` and
`Event.registered` expose tool metadata. `EventBus` assigns both a per-type
cursor sequence and a global send order, so a system can merge native and
script event streams deterministically without making readers consume one
another's events.
Reflection-driven plugins use `TypeErasedEventReader` and `readType` with the
same bounded retention and cumulative missed-event accounting. `onType`
returns an idempotent `EventSubscription`, allowing plugin cleanup to remove
immediate listeners without clearing unrelated streams or listeners.
`emitTo`/`emitTypeTo` retain an entity target as bus metadata instead of
requiring each payload type to reinvent a target field. `onTarget`,
`readTarget`, and their type-erased equivalents provide entity-local reactions;
global listeners run first and still receive every targeted event. A filtered
reader advances through the shared type stream, so its target should remain
stable for that cursor's lifetime.

Lua tooling can discover all three native registries through one namespace:
`Reflect.catalog()` returns records containing `kind`, `name`, `dart_type`, and
`schema`; `Reflect.names(kind)` returns stable sorted names; and
`Reflect.schema(kind, name)` returns one type's metadata. Component, resource,
and event names are scoped by kind, so the same name may intentionally appear
in more than one registry.
