# Lua gameplay scripting

Each scripted entity owns an isolated Lua VM and receives Godot-style lifecycle
callbacks. Structural ECS changes are deferred and cross-entity signals are
queued until the next safe scripting tick.

Scripts may register systems on the `shutdown` schedule and define an
`exit(entity)` callback. Shutdown systems run first. Explicit scheduler
detach, hot replacement, and clear operations wait for any in-flight fixed
or frame tick before invoking this lifecycle, so save data and script-owned
effects are not abandoned midway through a callback.

`DefaultPlugins` installs `LuaBehaviorPlugin`, which owns the shared scheduler
resource and drives both standard clocks. A custom game can replace that
member to declare ordering against native systems while retaining a scheduler
used by its loader:

```dart
final scripts = LuaBehaviorScheduler();
final app = GameApp()
  ..addPlugin(
    DefaultPlugins().set(
      LuaBehaviorPlugin(
        scheduler: scripts,
        fixedAfter: const {'physics.step'},
        frameBefore: const {'camera.follow'},
      ),
    ),
  );
```

Disposing the app clears every attached VM through its shutdown lifecycle.
Fixed requests retain individual deltas and input snapshots in FIFO order even
when a callback awaits. Three queued 1/60-second requests still invoke three
1/60-second callbacks. Native input transitions cleared at the end of a frame
remain available to that frame's queued Lua dispatch. Behaviors complete in
attachment order; only adjacent pending frame requests coalesce, taking the
latest input snapshot. Input binding and injection writes still update the
live host input as well as the current dispatch snapshot.

This does not make asynchronous Lua a synchronous barrier inside native
`GameApp.update`. A native system after the Lua driver can still run before
Lua completes. Hosts needing a settled simulation step should await
`LuaBehaviorScheduler.idle` before advancing another frame or extracting results.
Scrapwake's host demonstrates that pattern with fixed 1/60-second steps and a
bounded wall-time accumulator. Cross-platform physics, randomness, and external
I/O require their own determinism contracts.

Games therefore do not need scheduler driver or cleanup systems of their own.
Callback failures become entity-targeted `LuaBehaviorFailure` events. By
default the scheduler invokes `exit`, flushes cleanup commands, and detaches
the faulty VM. Tools can retain a broken behavior with
`LuaBehaviorErrorHandlers.continueBehavior`, while tests and strict development
hosts can restore fail-fast Futures with `LuaBehaviorErrorHandlers.propagate`:

```dart
final scripts = LuaBehaviorScheduler(
  onError: LuaBehaviorErrorHandlers.propagate,
);
```

Scripts are ordinary reflected ECS data. Add `lua_behavior` from Lua, a
prefab, or a scene archive and `LuaBehaviorPlugin` loads and attaches it during
the next `first` schedule. Exactly one of `asset` or inline `source` is
required:

```lua
local enemy = Commands.spawn({
  lua_behavior = {
    asset = 'scripts/enemies/wisp.lua',
    enabled = true,
  },
})
```

Replacing the component hot-replaces the VM after the new source loads;
disabling or removing it runs shutdown and detaches the behavior. Asset-load
and `ready` failures emit `lua_behavior_failure` with phase `load`. Dart hosts
can await `LuaBehaviorAttachments.synchronize(context)` when deterministic
recursive loading is needed by tests, loading screens, or scene transitions;
it also settles behaviors spawned by another script's `ready` hook. Inline source is useful for
generated behaviors and tests, while asset paths keep authored scenes compact.
An attached asset-backed behavior retains its source and dependency closure;
the retention is released when the component is removed, disabled, replaced
with inline source, or detached after a runtime failure. A successful
`AssetServer.reload` emits a modified event and hot-replaces every behavior
using that path. If the new Lua source fails to load, the previous VM remains
attached and receives subsequent frame/fixed ticks.

Because `lua_behavior` is a reflected native component, `SceneArchive`
captures its inline source or asset path like any other registered component.
Instances restored through `SceneArchiveSpawner` are observed by the same
incremental attachment system and start their VMs at the next reconciliation
or explicit `LuaBehaviorAttachments.synchronize(context)` loading boundary.

## Lua plugins

Reusable Lua features can install through the same composition boundary as
native `GamePlugin` implementations:

```lua
local function install_health()
  Component.define('health', { current = 100, maximum = 100 })
  App.add_system('apply_damage', 'update', {
    events = 'damage', write = 'health',
  }, function(entity, delta, events)
    -- apply buffered damage here
  end)
end

App.add_plugin('combat.health', {
  name = 'combat.health',
  build = install_health,
  finish = function()
    -- Runs after every nested plugin has built, before startup systems.
  end,
  cleanup = function()
    -- Runs during behavior teardown after shutdown systems and exit().
  end,
})

App.add_plugin('game.player', function()
  App.add_plugin('combat.health', install_health) -- dependency
  -- install player-specific systems
end)

local movement = {
  name = 'game.movement',
  build = install_movement,
}
App.add_plugin('game.hero', {
  name = 'game.hero',
  dependencies = { movement }, -- declarative dependency
  build = install_hero,
})
```

`App.add_plugin(name, build)` executes a builder once and returns false for a
duplicate installation. Nested installation therefore provides dependency
composition without duplicate components or systems. `LuaPlugin.dependencies`
provides the declarative equivalent: dependency definitions build first,
shared definitions install once, and duplicate dependency edges are rejected.
Cycles fail with the complete plugin chain. `App.has_plugin(name)` tests one identity and
`App.plugins()` returns successful installations in deterministic completion
order. Like native plugin building, Lua installation is a composition boundary,
and a failing builder rolls back the systems, sets, schedules, runtime
components, and module-cache ownership registered by that builder.

A function remains the compact build-only form. A `LuaPlugin` table adds
optional `finish` and `cleanup` hooks. Finish hooks run in successful
installation-completion order after the complete graph has built and before
startup. After startup, `App.load_plugin` installs a plugin dynamically and
runs its finish hook immediately. `App.unload_plugin(name, cascade)` rejects
live component storage, active schedules, external ordering references, and
dependents unless cascading was requested; successful unload removes owned
systems, sets, schedules, runtime component schemas, and unshared required
modules. `App.reload_plugin` replaces the same identity. Cleanup hooks run
exactly once in reverse order after shutdown systems and the script's `exit`
callback; cleanup continues through every hook and then reports the first
failure. This matches native finalization and cleanup without forcing reusable
plugins to coordinate through global lifecycle callbacks.

## Application hot reload

`DefaultPlugins` includes `HotReloadPlugin`, so Lua can route asset-backed
changes through the same coordinator as Dart tooling:

```lua
local result = HotReload.path('script', 'scripts/enemies.lua')
print(result.revision, result.microseconds)

HotReload.path('prefab', 'prefabs/castle.prefab.lua')
HotReload.path('scene', 'levels/moon_gate.scene.json')
```

Accepted path kinds are `asset`, `script`, `scene`, `prefab`, `material`, and
`shader`. The returned targets are in dependency order. Lua-specific module,
prefab-propagation, and plugin replacement remain available through
`Module.reload`, `Prefab.reload`, and `App.reload_plugin`; host tooling can
combine those operations with Dart targets and state migrations in one
`HotReloadCoordinator` plan. `HotReload.revision()` and
`HotReload.is_reloading()` expose coordinator state to HUDs and editor tools.

## Replicated Lua components

When `NetworkingPlugin` is installed, a Lua-defined component opts into the
shared replication registry by setting `replicate = true` in its schema:

```lua
Component.define('combat_state', {
  health = 100,
  shield = 0,
}, {
  replicate = true,
  fields = {
    health = { type = 'integer', min = 0 },
    shield = { type = 'integer', min = 0 },
  },
})

local actor = World.spawn({
  Component.new('network_identity', {
    id = 'actor:42',
    authority = 'server',
    owner = 'player:7',
  }),
  Component.new('combat_state'),
})
```

The engine discovers opted-in runtime components automatically and transfers
their portable table values as component deltas. Keep renderer caches, editor
selection, and other local-only data unmarked. Native performance-critical
components use a Dart `ReplicatedComponentCodec` instead.

Games can package a conventional feature suite and derive configurations
without mutating the original group:

```lua
local defaults = PluginGroup.new('game.defaults', {
  { name = 'game.render', build = install_rendering },
  { name = 'game.audio', build = install_audio },
  { name = 'game.debug', build = install_debug_tools },
})

local release = PluginGroup.disable(defaults, 'game.debug')
release = PluginGroup.set(release, {
  name = 'game.audio', build = install_mobile_audio,
})
release = PluginGroup.add_after(release, 'game.render', {
  name = 'game.post_fx', build = install_post_fx,
})
App.add_plugin_group(release)
```

`enable`, `disable`, `set`, `add`, `add_before`, and `add_after` all return a
validated copy. Member identities are unique, replacement preserves enabled
state and position, and unknown targets fail immediately. `PluginGroup.members`
provides ordered `{name, enabled}` records for launchers and editor tooling.

`Observer.add(name, component, lifecycle, schedule, handler)` is the compact
form for Lua component reactions. Lifecycles are `added`, `changed`, and
`removed`; each observer has its own cursor, so one system never consumes
another observer's changes. These reactions run at the selected deterministic
schedule boundary and therefore remain safe for structural commands.

Lua and Dart schedules share system-set semantics. Systems use `in_sets` to
join one or more phases; every set-wide `run_if` must pass, and set ordering can
target other sets or individual systems. `in_set` remains a compatibility
alias. Empty-set cycles are still diagnosed, which keeps plugin ordering errors
visible before content happens to populate those sets.

System failures propagate by default. A registration may opt into recovery
with `on_error = "continue"`, or provide a callback receiving
`(error, system, schedule)` and return `true`. This is not a rollback boundary:
direct mutations and commands already queued before the error remain applied.
Copied writable query rows are committed only when their handler succeeds.
`App.set_error_handler(handler)` installs the fallback for systems without an
override; pass `nil` to return the VM to fail-fast behavior.

Schedule measurements are available from Lua without host-specific Dart:

```lua
local profile = App.schedule_diagnostics('update')
for _, system in ipairs(profile.systems) do
  print(system.name, system.runs, system.skips, system.failures,
        system.max_microseconds)
end
App.clear_schedule_diagnostics('update') -- nil clears every schedule
```

The monotonic timings include Lua handler execution. Together with the run,
skip, and failure counters they identify scripted systems worth promoting to
reflected native Dart systems without changing their components or labels.

Deferred structural commands also fail fast by default. Calling
`Commands.set_error_handler("continue")` installs a world-level recovery
policy and emits a buffered `command_error` event for each handled failure.
Its payload contains the stable command name and error text, so gameplay,
editor tooling, or telemetry can consume failures through ordinary independent
event cursors. Passing `nil` restores fail-fast command flushing.

Commands normally become visible at the end of a schedule. Multi-phase
pipelines can insert an explicit Bevy-style synchronization point:

```lua
App.add_system('spawn_wave', 'update', {
  before = 'apply_wave_commands',
}, function(entity)
  Commands.spawn({ enemy = { health = 25 } })
end)

App.add_apply_deferred('apply_wave_commands', 'update', {
  before = 'target_new_enemies',
})
```

The synchronization system has exclusive world access, participates in normal
ordering, sets, conditions, ambiguity checks, and profiling, and makes all
previously queued commands visible to later systems. `Commands.apply_deferred`
is also available for deliberate immediate synchronization inside Lua code.

Named `Resource` values live in `EngineContext.resources`, not in an individual
Lua VM. Enemy behaviors, autoloads, and independently scheduled scripts on the
same world therefore see one Bevy-style resource value:

```lua
local campaign = Resource.init('campaign', {
  chapter = 1,
  difficulty = 'normal',
})

Resource.insert('weather', { kind = 'storm', intensity = 0.8 })
local weather = Resource.get('weather')
local names = Resource.names()
Resource.remove('weather')
```

Named resources expose independent, serializable lifecycle cursors:

```lua
local weather_cursor = nil

App.add_system('weather_changed', 'update', function(entity, delta)
  local change = Resource.changes('weather', weather_cursor)
  weather_cursor = change.cursor
  if change.changed then
    -- Rebuild only the systems affected by the new weather resource.
  end
end)
```

The result reports `exists`, `added`, `changed`, `removed`, and the next
cursor. A newly added resource is also changed. Each caller retains its own
cursor, so inspectors and gameplay systems never consume one another's state.

Resource tables are copied into VM-neutral Dart data when inserted. This keeps
isolated LuaLike runtimes from sharing interpreter-owned values; call
`Resource.insert` after changing a retrieved table to publish the replacement.
Plugins may bind a name to a native Dart singleton with
`ReflectedNativeResource<T>`. The same calls then read and replace the real
typed resource. `Resource.schema(name)` returns its editor metadata, while
`Resource.registered()` lists every available native resource name.

Plugins can similarly expose typed Dart events with
`ReflectedNativeEvent<T>`. `Event.send`, `Event.read`, and `Event.read_all`
continue to use names and serializable cursors, but bound names carry real Dart
events through the shared bus. `Event.schema(name)` provides their payload
schema and `Event.registered()` lists the native event names. Mixed native and
Lua event reads retain global send order.

Entity routing is bus metadata and works for both native and script events:

```lua
Event.send_to('damage', enemy, { amount = 12 }, player)

App.add_system('receive_damage', 'update', {
  events = 'damage',
  event_target = 'self',
}, function(entity, delta, events)
  for _, event in ipairs(events) do
    -- event.target is entity; event.source is player.
  end
end)
```

`event_target` accepts `'self'` or an entity id. Set
`event_include_broadcast = true` to merge untargeted broadcasts into that
reader. Direct `Event.read` and `Event.read_all` accept the same optional target
and broadcast arguments. Global readers continue to see targeted events; each
target-filtered system retains its own cursor.

Editors, inspectors, and generic Lua tooling can inspect the complete native
ECS vocabulary without game-specific Dart callbacks:

```lua
local types = Reflect.catalog()
local components = Reflect.names('component')
local resources = Reflect.names('resource')
local events = Reflect.names('event')
local transform_schema = Reflect.schema('component', 'transform')
```

Every catalog record contains `kind`, `name`, `dart_type`, and `schema`.
`Reflect.names()` without a kind returns all registered names in catalog order.
Names are scoped by kind and may therefore repeat across the combined list.
The generated `docs/lua/node_engine.lua` and `node_engine.json` files document
this API for Lua language servers and other editor integrations.

The world also exposes its native structural layouts for profilers and editor
inspectors:

```lua
for _, archetype in ipairs(World.archetypes()) do
  print(archetype.id, archetype.entities, archetype.active)
  print(archetype.cached_add_transitions, archetype.cached_remove_transitions)
  for _, component in ipairs(archetype.components) do
    print('  ' .. component)
  end
end
```

`World.diagnostics()` performs a complete packed-storage validation and returns
row, column, value, archetype, transition-cache, reserved-entity, pending-command,
and change-tick counts. Use it in editor inspectors and debug checks rather than
every gameplay frame.

Archetype IDs remain stable for the lifetime of the world. Empty layouts are
retained with `active = false`, which lets tooling correlate structural churn
across frames. Every Lua-defined component has its own runtime component key,
so `Component.define('enemy', ...)` and `Component.define('flying', ...)`
produce distinct layouts and mixed native/Lua filters use the same archetype
index. Reflected native types and runtime keys use their Lua names;
engine-internal types use their Dart names.

## Required components

Reusable components can own their structural prerequisites rather than making
every prefab repeat the same bundle:

```lua
Component.define('velocity', { x = 0, y = 0 }, {
  requires = {
    transform = { x = 0, y = 0, z = 0 },
  },
})

Component.define('player_controller', { speed = 8 }, {
  requires = { velocity = true },
})

local player = Commands.spawn({
  player_controller = { speed = 12 },
})
```

`true` means “use that component's own defaults.” Requirement defaults are
used only when the component is absent from the explicit bundle. Requirements
are recursive, may target reflected native components, and are checked for
cycles and unknown names. `Commands.add` performs the same expansion.
`Commands.remove` rejects removal while another component on the entity still
requires the target, including when both operations were queued in one frame.

## Lua modules

Hosts register source modules before attaching a behavior. Scripts load them
with standard Lua `require`, including dotted names and `package.loaded`
caching:

```dart
runtime.registerModule(
  'game.combat.damage',
  damageSource,
  path: 'assets/games/my_game/combat/damage.lua',
);
```

```lua
local damage = require('game.combat.damage')

local available = Module.available()
local source_path = Module.path('game.combat.damage')
local cached = Module.is_loaded('game.combat.damage')
Module.unload('game.combat.damage') -- next require executes it again
```

Modules are private to each behavior VM while ECS resources remain world-wide.
The engine reports circular dependency chains such as
`combat.damage -> items.sword -> combat.damage` rather than recursively loading
until the interpreter fails. The game-center demo now loads its prefab catalog
as `node.prefabs` instead of having Dart concatenate that file into the autoload.

## Scene tree and autoload

`assets/lua/autoload.lua` is attached to `/root` before enemy scripts for every
level. It is the default scene coordinator and receives the same lifecycle,
timer, and signal callbacks as entity behaviors.

```lua
local player = get_node('/root/player')
local ruby = get_node('/root/enemies/Ruby')
local first_portal = get_node('/root/portals/1')

if has_node('/root/player') then
  entity_set_property(player, 'scene_ready', true)
end

local path = get_node_path(player)
local paths = get_scene_paths()
```

Lua can define and instantiate prefabs at runtime and immediately address them
through the scene tree. The demo definitions live in `assets/lua/prefabs.lua`;
they are ordinary scripts rather than hard-coded Dart recipes:

```lua
Prefab.define('wisp', function(entity)
  draw_sphere(entity, 'core', 0, 0.28, 0, 0.16, '#31e7ff')
  Node.add_component(entity, 'guide', { role = 'pathfinder' })
end)

local wisp = Prefab.instantiate('wisp', '/root/effects/guide', 4, 0.2, 7)
local spawned = SceneTree.get_nodes_in_group('script_spawned')
Node.queue_free(wisp)
```

For reusable game content, prefer inspectable data prefabs. Definitions can
inherit component fields, add child prefab instances, and retain a small
imperative `setup` hook for presentation APIs that are not components. The
resolved reflected bundle is validated before insertion, positional arguments
remain authoritative for the root transform, and per-instance overrides merge
last. `Prefab.names()` and `Prefab.inspect(name)` give editors and debug tools a
stable catalog without exposing mutable definitions:

```lua
Prefab.define('flying_enemy', {
  components = {
    health = { current = 20, maximum = 20 },
    groups = { values = { 'enemy', 'flying' } },
  },
})
Prefab.define('armored_scout', {
  extends = 'flying_enemy',
  components = { health = { current = 45, maximum = 45 } },
  children = {
    { prefab = 'shield', name = 'shield', x = 0.4 },
  },
})

local scout = Prefab.instantiate(
  'armored_scout', '/root/enemies/scout', 4, 1, 7,
  { health = { current = 60, maximum = 60 } }
)
```

Prefab instances retain provenance for editor inspection and live iteration.
`Prefab.define_variant` creates an explicit inherited variant, while
`Prefab.variants(base)` discovers direct and transitive descendants.
`Prefab.instance(entity)` reports the source, explicit overrides, composed
children, and whether a relevant definition changed. `Prefab.diff(entity)`
returns previous, live, and newly resolved values per changed component.

`Prefab.propagate(name)` updates instances of that prefab and every descendant
variant. It uses a three-way merge: unchanged prefab-authored fields receive
new defaults, while explicit instance overrides and fields changed by gameplay
remain intact. Nested child entities are tracked as their own prefab instances,
so changes to a child prefab can be propagated independently.

```lua
Prefab.define_variant('armored_scout', 'flying_enemy', {
  components = { health = { current = 45 } },
})

local scout = Prefab.instantiate('armored_scout', '/root/scout', 4, 1, 7, {
  health = { current = 60 }, -- retained during propagation
})

Prefab.define('flying_enemy', {
  components = { health = { current = 25, maximum = 30 } },
})

local preview = Prefab.diff(scout)
local updated = Prefab.propagate('flying_enemy')
assert(not Prefab.instance(scout).stale)
```

Data prefabs can live outside behavior source in a versioned JSON catalog. This
is the preferred boundary for editor-authored actors, pickups, effects, and
level pieces because it uses the normal typed asset cache and can be reloaded
without recreating the behavior VM. Registration is transactional: the engine
stages the complete catalog, validates inheritance and child references, then
publishes every definition together. A malformed reload leaves the previous
catalog active.

```json
{
  "version": 1,
  "prefabs": {
    "scout": {
      "components": {
        "health": { "current": 20, "maximum": 20 }
      }
    }
  }
}
```

```lua
local catalog = Prefab.load('actors.prefabs.json')
local scout = Prefab.instantiate('scout', '/root/scout', 4, 0, 7)

-- Development/editor refresh through the same retained text-asset handle.
local refreshed = Prefab.reload(catalog.handle)
```

Pass `true` as the second argument to `Prefab.reload` to propagate the
successfully validated catalog revision to tracked live instances immediately.

`Json.encode(value)` and `Json.decode(source)` are also available for other
portable data pipelines. Values crossing this API must be JSON-compatible.

Use `Prefab.spawn` or `Prefab.spawn_batch` inside scheduled systems. They
resolve and validate the
complete data-prefab hierarchy first, reserve stable entity identifiers, and
queues component materialization, path registration, and parent relationships
in deterministic order. `spawn_batch` flattens every requested hierarchy and
crosses one ECS batch-materialization boundary, making it the preferred API for
procedural chunks, encounter waves, and large-world streaming. Returned root
identifiers are intentionally not live
until the next `ApplyDeferred` boundary. Because arbitrary setup functions
would execute against reserved entities, `Prefab.spawn` rejects any inherited
setup hook; use reflected components or a component observer for deferred
initialization. `Prefab.instantiate` remains the immediate startup/editor API
and supports setup hooks.

```lua
App.add_system('spawn_wave', 'update', function(root, delta)
  local enemies = Prefab.spawn_batch({
    { name = 'scout', path = '/root/enemies/left', x = -4, z = 7 },
    { name = 'scout', path = '/root/enemies/right', x = 4, z = 7 },
  })
  assert(not World.exists(enemies[1])) -- reserved until commands apply
end)
```

Built-in visual recipes are `wisp`, `rune`, `orb`, `bolt`, `boss`, and `empty`. The demo
autoload creates two guide wisps and a rotating spawn rune on every map.
`entity_set_velocity(entity, vx, vy, vz, lifetime)` turns a spawned entity into
a simulated moving object. The `bolt` recipe attaches a Lua `projectile`
component whose damage settings are consumed by the native collision kernel.
Dreamseed 7331 uses these APIs for a three-phase Dream Warden boss that aims and
fires entirely from the Lua autoload.

Node paths are stable aliases over flat ECS entities; they do not introduce a
second ownership model. Current default paths include `/root`, `/root/player`,
`/root/enemies/<name>`, and `/root/portals/<index>`.

Player portal traversal is implemented in the autoload itself: `fixed_update`
resolves the paired portal NodePaths, checks proximity, teleports through the
transform API, maintains a Lua cooldown, and emits `portal_entered`. The Dart
portal system is now only a native fallback for unscripted moving actors.

## Lifecycle

```lua
function ready(entity) end
function update(entity, delta) end
function fixed_update(entity, delta) end
function timeout(entity, timer_name) end
function signal_received(entity, signal_name, source, payload) end
```

The shared `LuaBehaviorScheduler` drives `update` and `fixed_update` on
independent clocks without allowing callbacks to overlap. If a VM is still
busy, fixed requests queue individually with their captured input. Adjacent
pending frame requests may accumulate time into one callback; fixed requests
separate those frame batches.
Use `update` for presentation, camera, and HUD reactions; use `fixed_update`
for deterministic simulation.

Native hosts inspect `LuaBehaviorScheduler.diagnostics` to see whether the frame
clock is coalescing requests, how much simulation time has been submitted and
dispatched, and the last/total/maximum wall time of completed VM batches. This
complements per-VM `App.schedule_diagnostics`: the scheduler snapshot measures
cross-VM dispatch pressure, while the Lua API identifies the expensive system
inside a VM.

## Node, SceneTree, and component API

The preferred surface resembles Godot scripting while keeping entity ids as
lightweight node handles:

```lua
local player = Node.get('/root/player')
Node.add_to_group(player, 'heroes')
Node.add_component(player, 'inventory', { keys = 0, spell = 'none' })
Node.set_value(player, 'inventory', 'keys', 1)

if Node.has_component(player, 'inventory') then
  local inventory = Node.get_component(player, 'inventory')
end

local inventories = SceneTree.get_nodes_with_component('inventory')
local enemies = SceneTree.get_nodes_in_group('enemies')
```

Named Lua components can contain tables, lists, strings, booleans, and numbers.
Native plugins may register reflected Dart components under the same namespaced
component API. Their schemas appear in `Component.names`, `Component.schema`,
and the runtime reflection snapshot, while `World`, `Commands`, queries, and
lifecycle filters work identically. This lets a game retain its Lua API when a
component moves to a performance-critical Dart representation.

`Commands.add`, `Commands.remove`, and both despawn operations are structural
commands: they become visible together at the host schedule boundary. This
keeps a query's entity/component shape stable while its system is running.
`Commands.spawn` immediately returns a reserved entity id, queues a mixed
script/native component bundle, and supports further FIFO `Commands.add` calls
against that id before it becomes visible to queries.
`Commands.spawn_batch` accepts an ordered array of those bundles, reserves every
id immediately, and crosses into Dart once to queue one materialization command:

```lua
local enemies = Commands.spawn_batch({
  { transform = { x = 2 }, enemy = { health = 25 } },
  { transform = { x = 4 }, enemy = { health = 40 } },
})
-- enemies can be referenced by later commands before the batch is flushed.
```

This is the preferred primitive for procedural levels, tile fields, crowds,
and loot waves. Input order, returned-id order, component lifecycle observers,
and entity-spawn observers remain deterministic.

The same content can be patched and unloaded without one Lua-to-Dart call or
command entry per entity:

```lua
Commands.add_batch({
  { entity = enemies[1], components = { enemy = { health = 60 } } },
  { entity = enemies[2], components = { enemy = { health = 80 } } },
})

Commands.remove_batch({
  { entity = enemies[1], components = { 'enemy', 'ground_actor' } },
  { entity = enemies[2], components = { 'enemy', 'ground_actor' } },
})

Commands.despawn_recursive_batch(enemies)
```

`add_batch` validates and expands all component bundles before queuing one
ordered deferred patch. `remove_batch` preflights requirement blockers for the
complete request, then removes requiring components before their dependencies;
components that require one another may therefore leave in the same bundle.
`despawn_batch` removes only the listed entities;
`despawn_recursive_batch` snapshots each root hierarchy at execution time,
deduplicates overlapping roots, unregisters scene paths, and destroys children
before parents. Together with `spawn_batch`, these are the primary primitives
for streamed Lua-authored chunks and encounter lifecycles.

Native reflected and Lua-defined names may be freely mixed inside each bundle.
The bridge decodes them into one `World.patchComponentKeys` operation, updates
the portable scene-archive mirror, and moves each entity directly to its final
archetype. The same one-transition path backs ordinary `Node.add_component`
and deferred `Commands.add`, so choosing a batch API changes command/bridge
amortization rather than component semantics.
The complete batch is preflighted before any entity changes. Invalid
requirements, protected removals, dead targets, or duplicate entity entries
fail without partially applying earlier patches.

State-owned scene content can be created without a cleanup system:

```lua
State.define('flow', 'menu')
local panel = State.spawn('flow', 'menu', {
  transform = { x = 0, y = 1, z = 0 },
  scene_mesh = { primitive = 'plane', width = 4, height = 2 },
})
State.scope(existing_entity, 'flow', 'menu')
```

When `flow` leaves `menu`, both entities are recursively despawned after exit
systems have observed the transition. `State.scope` also accepts an entity
created by a prefab or another API.

Systems can declare their direct data access alongside query and ordering
options:

```lua
App.add_system('movement', 'fixed_update', {
  query = { with = { 'transform', 'velocity' } },
  reads = { 'velocity' },
  writes = { 'transform' },
  resource_reads = { 'movement_settings' },
  before = { 'camera_follow' },
}, move_entities)
```

Queries are sorted by entity ID by default. An order-independent hot system can
set `unordered = true` inside its query to stream packed archetype rows without
building and sorting a result list:

```lua
query = { with = { 'transform', 'velocity' }, unordered = true }
```

Run conditions are ordinary functions and can be composed without rebuilding
boolean state in every script:

```lua
local gameplay_ready = Condition.all({
  function() return Resource.has('game') end,
  Condition.negate(function() return Resource.get('game').paused end),
})

App.add_system('announce_once', 'update', {
  run_if = Condition.all({ gameplay_ready, Condition.once() }),
}, announce)

App.add_system('cheap_poll', 'update', {
  run_if = Condition.every(4, 1),
}, poll)
```

`Condition.all` and `Condition.any` snapshot and short-circuit their arrays.
Each `once` or `every` call owns an independent evaluation counter.

Removal history is bounded so projectile, particle, and procedural-level churn
does not grow the world forever. When a saved `World.query_changes` cursor is
older than the retained history for any requested `removed` component, the
result sets `removals_truncated = true`. Systems can then rebuild derived state
from a full query instead of silently assuming the removal list was complete.
Lua-defined values use the ECS world's unified runtime-key change tracker.
Native plugins observe the same lifecycle through `World.observeRuntime` or
consume it independently through `World.readRuntimeChanges`.

The Lua scheduler rejects declared write/read, write/write, resource, and
exclusive-world conflicts unless an ordering path makes them deterministic.
`allow_ambiguous_with` documents deliberate exceptions. Systems that require
unrestricted direct world access can set `exclusive = true`; command-buffered
structural changes do not need to claim exclusive access.
`App.schedule_plan(schedule)` returns the resulting conflict-free batches of
system names for editor diagnostics and executor visualization.
The built-in reflected names `transform` (`TransformComponent`) and
`local_transform` (`LocalTransformComponent`) create real native components;
they do not create shadow entries inside `ScriptComponents`.
`properties` accepts arbitrary portable fields, while `groups` accepts a
`GroupsComponent` table containing a `values` string array.
Gameplay hot-path components are reflected too: `mover` uses
`MoverComponent`, `door` uses `DoorComponent`, `trap` uses `TrapComponent`, and
`player`, `ghost`, and `key` are empty marker tables. These values
round-trip through portable scene archives without game-specific callbacks.
Components declared with `Component.define` round-trip as independent runtime
component records as well. Archives preserve their structural namespace and
name, nested portable values, and explicit `nil`; restoring or cloning rebuilds
the same runtime archetype columns instead of flattening them into one table.
JSON archives can also be reused as typed assets rather than decoded in every
script instance:

```lua
local scene = SceneArchive.load('scenes/moon_gate.scene.json')
local preload = Assets.group({scene})
Assets.group_wait(preload)
local instance = SceneArchive.instantiate(scene, {
  path_prefix = '/root/chapter_2/moon_gate',
})
print(SceneArchive.state(scene), instance.id, instance.entities[1])
local live = SceneArchive.instance(instance.id)
-- Later, at a streaming boundary:
SceneArchive.despawn(instance.id)
```

`SceneArchive.data` returns a detached Lua table for editor inspection.
Instantiation waits for recursive readiness, applies the normal all-or-nothing
archive validation, and returns entities in archive-local ID order. Text and
scene handles can share preload groups and retention scopes. `EngineContext`
owns a default `SceneTree`, while hosts may inject or explicitly pass another
tree when they need an external path domain.
Every instantiation is registered with `SceneArchiveSpawner`. Its stable ID can
be inspected with `SceneArchive.instance` and removed with
`SceneArchive.despawn`. Despawn removes tracked entities child-first, clears
their scene paths, and detaches children attached later by outside systems
instead of assuming ownership of them. Remaining instances are released when
the application disposes the spawner resource.
`Component.define` also publishes Lua-to-Lua requirement metadata into the
world-owned runtime registry. The dependency invariant therefore remains true
for archive restoration, Dart plugins, command buffers, and other Lua VMs—not
only for calls made through the VM that declared the component.
Definitions are staged during script loading. The engine accepts the same
schema from multiple isolated VMs, rejects conflicting definitions, validates
the complete dependency graph, and publishes the batch atomically. A malformed
or cyclic script therefore cannot leave half-registered component metadata in
the shared world.
`Node.add_component` and `Node.set_value` are immediate operations intended for
prefab construction, startup scripts, and deliberate in-place updates.
They let games introduce dialogue, quests, health, loot, or AI state without
declaring matching Dart types. Native names such as `transform`, `mover`, and
`ghost` remain introspectable through `Node.has_component`.

Lua tools and gameplay systems can discover an entity without knowing its
component set in advance:

```lua
if World.exists(entity) then
  for _, name in ipairs(World.components(entity)) do
    print(name)
  end

  local snapshot = World.inspect(entity)
  if snapshot.health then
    print(snapshot.health.current)
  end
end
```

`World.location(entity)` returns the entity's current dense archetype ID and
row for profilers and editor inspectors. The row is intentionally ephemeral:
any structural change may move the entity or swap another entity into its old
row, so gameplay code should retain entity IDs rather than locations.

`World.components` returns a stable sorted list containing both Lua-defined
and reflected native components. `World.inspect` returns a portable snapshot
keyed by those names, suitable for inspectors, debug overlays, save tools, and
data-driven behaviors. Dead or merely reserved entities return an empty
component list and no inspection snapshot.

The lower-level compatibility functions remain available:

```lua
entity_is_alive(entity)
entity_has_component(entity, 'transform')
entity_get_x(entity)
entity_get_y(entity)
entity_get_z(entity)
entity_set_position(entity, x, y, z)
entity_request_move(entity, 'left')
entity_can_move(entity, 'up')
entity_destroy(entity) -- deferred
door_set_open(door, true)
door_is_open(door)
trap_set_active(trap, false)
game_add_score(250)
game_complete_level('THE GATE IS RESTORED')
```

Native component names include `transform`, `mover`, `player`, `ghost`,
`properties`, `groups`, and `drawings`. Scripts may dynamically add or remove
the `properties`, `groups`, and `drawings` bridge components:

```lua
entity_add_component(entity, 'drawings')
entity_remove_component(entity, 'drawings')
```

Native operations remain the capability boundary; game-defined named
components are deliberately open-ended data.

## Editor metadata

The native globals and namespaced engine APIs use LuaLike's public
`package:lualike/library_builder.dart` extension surface. Each namespace is a
real `Library`; its runtime registration and its `FunctionDoc`,
`TableDoc`, and `AliasDoc` definitions are therefore the source of truth for
Lua Language Server completion, hover text, signatures, and option-table
schemas. Runtime values are registered with `BuiltinFunctionBuilder` and
`context.define`; editor-only schemas are registered separately with
`context.describe`, `context.describeTable`, and `context.describeAlias`.
Schema names such as `SceneMeshOptions` are types for editors, not accidental
Lua globals. Registration rejects duplicate schema names and undocumented
public functions rather than publishing ambiguous editor metadata.

The repository's `.luarc.json` indexes the generated stub and declares every
public library namespace. A test derives that namespace list from LuaLike's
generated JSON metadata, so adding a `Library` without exposing it to LuaLS
fails the test suite instead of silently degrading completion.

Every native callback has the LuaLike callback shape
`Object? Function(List<Object?> arguments)`. Add the callback to the runtime,
add its `FunctionDoc` to `NodeEngineLuaLibrary`, and add its higher-level
namespaced façade when appropriate. Regenerate the committed stubs after
changing an API:

```sh
fvm dart run tool/generate_lua_api_docs.dart
```

Use `--check` to detect drift without modifying files. The Pages workflow runs
this check before building the web game.

## Entity hierarchy

`Parent` is the canonical ECS relationship. The engine rebuilds cached
`Children` components before transform propagation, so imported scenes, Lua,
and generic ECS tooling may author parent relationships without manually
maintaining both sides. Destroying a parent normally orphans surviving children;
use recursive destruction when the whole subtree is owned by the parent:

```lua
Node.set_parent(sword, player)

local owner = Node.parent(sword)
local attachments = Node.children(player)

Node.set_parent(sword, nil)          -- detach on the next world flush
Commands.despawn_recursive(player)   -- descendants are destroyed first
```

Hierarchy structural changes are deferred like other command operations. Child
queries use canonical `Parent` relationships and return stable entity-id order,
including before the cached `Children` component has been reconciled.

## Action input

Lua gameplay should bind semantic actions rather than inspect Flutter key
objects. The host feeds stable control names into `ButtonInput<String>` and all
keyboard, controller, touch, accessibility, replay, and test adapters share the
same action layer:

```lua
Input.bind('move_left', {'KeyA', 'ArrowLeft', 'GamepadDpadLeft'})
Input.bind('move_right', {'KeyD', 'ArrowRight', 'GamepadDpadRight'})
Input.bind('jump', {'Space', 'GamepadSouth', 'TouchJump'})

function update(entity, delta)
  local movement = Input.axis2d(
    'move_left', 'move_right', 'move_down', 'move_up'
  )
  if Input.just_pressed('jump') then Event.send('player_jump', nil, entity) end
end
```

`Input.axis` produces `-1`, `0`, or `1`; `Input.axis2d` normalizes diagonal
digital input. `Input.inject_press` and `Input.inject_release` let Flutter touch
controls, replays, and automated tests drive virtual buttons without adding
game-specific Dart callbacks. The engine clears transition flags in the
`Last` schedule, after gameplay systems have consumed them.

## Physics

When the host installs `PhysicsPlugin`, Lua can author bodies and colliders and
perform entity-resolved spatial queries without Dart glue. The definitions are
registered through LuaLike's library-builder API, so `PhysicsBodyOptions`,
`PhysicsColliderOptions`, `PhysicsQueryOptions`, `Vec3`, and `PhysicsRayHit`
are available to Lua Language Server:

```lua
Physics.body(entity, {
  kind = 'kinematic',
  gravity_scale = 0,
  ccd = true,
})
Physics.collider(entity, {
  shape = 'capsule',
  radius = 0.35,
  half_height = 0.6,
  friction = 0.8,
  layer = 2,
  mask = 5,
})

local hit = Physics.raycast(
  { x = 0, y = 2, z = 0 },
  { x = 0, y = -1, z = 0 },
  { max_distance = 10, layer_mask = 1 }
)
if hit then print('ground entity', hit.entity, hit.distance) end

local nearby = Physics.overlap_sphere(
  { x = 0, y = 0, z = 0 }, 4,
  { layer_mask = 4, include_triggers = true }
)
Physics.set_velocity(entity, { x = 5, y = 0, z = 0 })
Physics.apply_impulse(entity, { x = 0, y = 8, z = 0 })
```

All Flutter Scene collision shapes can be authored without Dart. Complex
geometry lives under `geometry`, while the flat primitive fields above remain
supported for concise scripts:

```lua
Physics.collider(terrain, {
  geometry = {
    shape = 'height_field',
    width = 64, depth = 64,
    heights = generated_row_major_heights,
    scale = { x = 1, y = 0.25, z = 1 },
  },
  friction = 0.9,
  friction_combine = 'max',
})

Physics.collider(machine, {
  geometry = {
    shape = 'compound',
    children = {
      { geometry = { shape = 'box', half_extents = { x = 2, y = .2, z = 1 } } },
      { geometry = { shape = 'cylinder', radius = .3, half_height = 1 },
        offset = { x = 1.5, y = 1, z = 0 },
        rotation = { x = 0, y = 0, z = 1.5708 } },
    },
  },
})
```

Additional `shape` values are `convex_hull`, `triangle_mesh`, and
`height_field`. Hull and mesh vertices accept `Vec3[]` or packed xyz numbers;
triangle indices are validated in groups of three. Height buffers must contain
exactly `width * depth` finite values. Compound shapes may nest to eight levels.
Material combine rules are `average`, `min`, `max`, and `multiply`.

`fixed` and `kinematic` bodies work with the default pure-Dart backend.
`dynamic` bodies use the same Lua API but require a solver implementation to
be injected into `PhysicsPlugin`.

## Assets

### Scene textures and color looks

Material texture slots accept exactly one of `asset`, `render_target`, or
`live_source`. A live source is a stable name registered by the Flutter host
in `SceneLiveTextureRegistry`; this is the boundary for camera/video plugins,
widget captures, and native texture producers whose concrete `TextureSource`
cannot be serialized into Lua:

```lua
Scene.material(screen, {
  kind = 'unlit',
  textures = {
    base_color = { live_source = 'camera.front' },
    emissive = {
      asset = 'assets/textures/spells.png',
      sampling = {
        mipmaps = true, max_anisotropy = 8,
        address_mode = 'clamp_to_edge',
      },
      atlas = { columns = 8, rows = 4, tile_size = 64, index = 11, padding = 2 },
    },
  },
})

Scene.environment(world, {
  color_grading = {
    lut_asset = 'assets/luts/moonfall.cube',
    lut_blend = 0.4,
  },
})
```

`.cube` lookup tables load asynchronously and trigger a render rebuild when
ready. Lua owns the portable asset reference and blend; the adapter owns the
Flutter GPU upload. Sampling options apply to cooked static assets; a live or
render-target source owns its sampler. Atlas bounds are inset by their gutter
and compose with `offset`, `scale`, and `rotation`.

Every PBR extension slot—specular, clearcoat, sheen, transmission, thickness,
iridescence, and anisotropy—uses the same independent `tex_coord`, atlas, and
UV-transform rules as the core base-color/normal slots. Scalar controls also
include `emissive_color` plus `emissive` strength, `specular_color`,
`diffuse_transmission_color`, `clearcoat_normal_scale`, `lightmap_intensity`,
and RGBM decoding through `lightmap_rgbm`.

### Runtime model sources

`Scene.model` normally imports an asset-bundle GLB at runtime. A host can also
register `MemoryModelSource` bytes—or any custom `SceneModelSource`, including
one overriding `createNode` for multi-file glTF—in
`SceneModelSourceRegistry`. Lua references only its stable name:

```lua
Scene.model(ship, {
  source = 'network.player_ship',
  material_variant = 'damaged',
  animations = { { name = 'Engines', loop = true } },
})
```

Replacing or removing a registered source notifies the adapter and rebuilds
the declarative scene binding. Concrete bytes, URI resolvers, credentials, and
network clients remain host-owned.

Imported animations are retained ECS state rather than one-shot widget calls.
Scripts can cross-fade clips, reverse them, seek, replay, and remove them while
Flutter Scene performs the skeletal and morph-target evaluation:

```lua
Scene.animation(hero, 'Run', {
  playing = true,
  loop = true,
  weight = 0.8,
  speed = 1.25,
  time = 0.4,
})

-- Blend an upper-body gesture over locomotion.
Scene.animation(hero, 'Wave', { playing = true, loop = false, weight = 0.35 })
Scene.animation(hero, 'Wave', { replay = true })

local requested = Scene.animation_state(hero, 'Run')
Scene.remove_animation(hero, 'Wave')
```

Seek operations carry a monotonic revision, so seeking to the same timestamp
twice still reaches the retained native clip. Model reloads bind fresh clips
and reapply the current ECS state.

Scripts may also create clips without changing Dart or rebuilding a GLB. Each
channel targets the model root (`node = ''`) or a named imported node and can
drive translation, quaternion rotation, scale, or all facial morph weights:

```lua
Scene.define_animation(hero, {
  name = 'surprised_wave',
  channels = {
    { node = 'Hand.R', property = 'rotation', keys = {
      { time = 0.0, value = { 0, 0, 0, 1 } },
      { time = 0.4, value = { 0, 0, 0.38, 0.92 } },
    }},
    { node = 'Face', property = 'weights', keys = {
      { time = 0.0, value = { 0, 0 } },
      { time = 0.4, value = { 1, 0.6 } },
    }},
  },
})
Scene.animation(hero, 'surprised_wave', { replay = true, loop = false })
```

Defining the same name again hot-reloads the clip and preserves its playback
API. `Scene.remove_defined_animation(hero, name)` removes the authored
definition and restores an imported clip it temporarily overrode.

Loaded model nodes are also available without leaking Flutter Scene objects
into gameplay code. Once loading completes, `Scene.model_nodes` returns both a
readable name path and a stable child-index path; the latter disambiguates
repeated bone or mesh names:

The inventory is refreshed when a model loads or its ECS description is
reconciled. It is structural inspection, not frame-by-frame animation telemetry.
Avoid overriding a transform or morph property that an active animation clip also
drives; animation evaluation owns that property while the clip is playing.

```lua
for _, node in ipairs(Scene.model_nodes(hero)) do
  print(node.path, node.name_path, node.world_position.y)
end

Scene.model_node(hero, 'Armature/Hand.R', {
  visible = true,
  position = { x = 0.02, y = 0, z = 0 },
  rotation_euler = { x = 0, y = 0, z = 0.4 },
})

-- Facial targets use the order reported by morph_target_names.
local face = Scene.model_node_state(hero, 'Face')
if face ~= nil then
  Scene.model_node(hero, face.path, { morph_weights = { 1, 0.35, 0 } })
end
```

Selectors accept `.`, a simple depth-first name, a slash-separated name path,
or the inventory's numeric index path. Removing an override restores the
node's original imported transform, visibility, and morph state.

Generated Flutter Scene documents are also first-class. They use Flutter
Scene's manifest-backed `SceneRegistry`, share realized templates across
instances, patch live node graphs during debug hot reload, and release their
template claim when the ECS widget disappears:

```lua
Scene.model(level_art, {
  path = 'assets/levels/forest.fscene',
  kind = 'fscene',
  package = 'adventure_pack', -- only needed to disambiguate packages
  apply_stage = true,
  lazy_subtrees = { 'village_detail', 'castle_interior' },
})
```

This is distinct from `kind = 'model'`: a model imports GLB content and exposes
animation/material-variant controls, while an fscene preserves the authored
Flutter Scene document, composed prefabs, stage-authored nodes, and debug
reload lifecycle. `apply_stage` copies the document's environment, exposure,
tone mapping, skybox, and sky lighting into the active renderer. Named
`lazy_subtrees` stream only selected authored prefab placeholders;
`stream_all_lazy_subtrees = true` expands all of them. Requested subtrees are
re-streamed after a source hot reload without exposing renderer nodes to Lua.

Rendering policy is a separate ECS component, so the same optimization surface
works for primitive meshes, procedural geometry, GLB models, and fscene trees:

```lua
Scene.render_policy(level_art, {
  frustum_culled = true,
  light_channel_mask = 0x03,
  shadow_static = true,
  casts_shadows = true,
  recursive = true,
})
```

`shadow_static` is a performance promise: use it only for geometry, materials,
and transforms that stay fixed while mounted. `recursive` applies the policy to
every imported descendant and reapplies it after fscene hot reload.

`Assets` uses the engine's typed asynchronous `AssetServer`. Handles remain
stable across reloads and duplicate paths share one cached load:

```lua
local dialogue = Assets.load_text('assets/dialogue/moon_gate.txt')
local preload = Assets.group({dialogue})
Assets.group_wait(preload)
local progress = Assets.group_progress(preload)
print(progress.state, progress.loaded, progress.total, progress.fraction)
Assets.group_release(preload)
local ownership = Assets.scope('moon-gate-scene')
Assets.retain(ownership, dialogue)
local collection = Assets.collect_unused()
print(collection.retained, #collection.removed)
Assets.scope_release(ownership)
print(Assets.state(dialogue)) -- loading, loaded, failed, or not_loaded
print(Assets.recursive_state(dialogue)) -- includes every dependency
local text = Assets.text_recursive(dialogue) -- waits for the complete graph
local updated = Assets.reload(dialogue)
for _, event in ipairs(Assets.events()) do
  print(event.kind, event.handle, event.path, event.error)
end
for _, dependency in ipairs(Assets.dependencies(dialogue)) do
  print(dependency.type, dependency.path)
end
Assets.remove(dialogue)
```

The host chooses the asset source, so the same scripts work with Flutter asset
bundles, web delivery, native files, or editor-managed sources. Lifecycle
events are retained independently per Lua VM and report added, loaded,
modified, failed, and removed transitions. Removing an in-flight asset cancels
its waiters and suppresses late completion; overlapping reload requests share
one generation rather than orphaning either caller. Loaders also form a typed,
cycle-checked dependency graph. Reloading a path rebuilds transitive dependents
in dependency order; `Assets.dependencies` and `Assets.dependents` expose the
direct graph around a text handle for diagnostics and editor tooling.
Use `Assets.state`/`Assets.text` when only the root value matters, and
`Assets.recursive_state`/`Assets.text_recursive` before instantiating compound
content that requires every included shader, texture, or scene.
Preload groups deduplicate shared dependencies across all members and report a
single failure-first state and loaded fraction. `Assets.group_add` may extend a
group while `Assets.group_wait` is suspended; that wait includes the new member
before it completes. Releasing a group drops only the VM-local tracker, not the
stable cached asset handles.

Retention scopes are the lifetime half of scene streaming. A retained root
protects its entire current dependency graph from `Assets.collect_unused`, and
several scopes may independently retain the same root. Collection disposes
unprotected dependents before their dependencies and reports the exact assets
removed. `Assets.scope_release` only drops ownership; collection remains an
explicit safe-point operation. Any scopes still owned by a Lua VM are released
automatically when that behavior exits.

## Spatial audio

`Audio` authors backend-neutral source and listener components that the Flutter
Scene adapter realizes using `ClipAudioSource`, `AudioListener`, mix buses, and
distance attenuation. The host supplies a concrete `AudioEngine` backend.

```lua
Audio.source(entity, {
  asset = 'assets/audio/portal.ogg',
  autoplay = true,
  looping = true,
  positional = true,
  bus = 'ambience',
  volume = 0.7,
  min_distance = 2,
  max_distance = 80,
  rolloff = 'exponential',
  doppler_factor = 0.5,
})
Audio.listener(player)
Audio.bus_volume('ambience', 0.4)
Audio.play(entity)
Audio.pause(entity)
Audio.stop(entity)
```

Supported rolloff modes match Flutter Scene: `none`, `inverse`, `linear`, and
`exponential`.

## Platformer example

`Moonfall Causeway` demonstrates genre-specific gameplay authored on the same
API. Its `platform`, `crystal`, `exit_gate`, and `platformer_player` components
exist only in Lua. Each fixed update applies gravity and horizontal input,
queries platform nodes, resolves downward landings, collects crystals, and
opens the goal:

```lua
for _, platform in ipairs(SceneTree.get_nodes_with_component('platform')) do
  local width = Node.get_value(platform, 'platform', 'width')
  local top = entity_get_y(platform) + 0.35
  -- Resolve the player's feet against the platform top.
end

if crystals_remaining == 0 then
  game_complete_level('MOONFALL CAUSEWAY RESTORED')
end
```

`game_add_score` and `game_complete_level` are narrow privileged capabilities:
Lua decides when gameplay earns them, while the engine kernel safely updates
session state and emits the corresponding native events.

## Dungeon interactions and combat

Level tables accept `K` for Star Keys, `|` for locked doors, and `^` for rift
traps. They are registered in the `keys`, `doors`, and `traps` groups. Native
collision emits `key_collected` and `trap_triggered`; the production autoload
responds to `key_collected` by opening door entities with `door_set_open`.
Pressing F creates a player projectile and emits `player_fired`. Player bolts
reset ghosts and award points, while hostile Lua `bolt` prefabs damage the
player.

## Runtime inspector

Press I during play to open the live scene/ECS inspector. It shows every stable
NodePath, entity id, attached gameplay components, Lua groups, and exported
properties. Nodes created with `instantiate` appear immediately, making it
possible to debug autoloads, boss phases, projectiles, doors, and signals while
the Flutter Scene simulation continues running.

## Flutter HUD drawing

Lua can compose named Flutter HUD labels and progress bars. Reusing a name
updates the element on the next frame.

```lua
entity_add_component(root, 'hud')
hud_label(root, 'score', 'SCORE 00100', 'top_right', 20, 20, '#ffffff', 14)
hud_bar(root, 'power', 3, 7, 'top_right', 20, 62, '#b35cff', 220, 8)
hud_remove(root, 'power')
hud_clear(root)
```

Anchors currently support `top_left`, `top_right`, `bottom_left`, and
`bottom_right`. Lua owns composition and live values; Flutter renders accessible
text and native progress indicators rather than exposing widget or GPU objects
to the VM. The production score/lives/spell panel and power meter are authored
by `autoload.lua`.

## Procedural drawing

Lua can author named Flutter Scene primitives attached to its entity in real
time. Reusing a name updates that primitive.

```lua
draw_sphere(entity, 'aura', 0, 0.2, 0, 0.5, '#31e7ff')
draw_box(entity, 'rune', 0, 0.8, 0, 0.1, 0.3, 0.1, '#b35cff')
drawing_set_animation(entity, 'aura', 'pulse', 4, 0.2)
drawing_remove(entity, 'rune')
drawing_clear(entity)
```

Animations are `none`, `pulse`, `orbit`, `float`, and `spin`. Drawing data is
stored as an ECS component; Flutter Scene remains responsible for geometry and
materials, so Lua never receives unsafe GPU objects.

## Advanced lighting and reflections

Lua can author Flutter Scene environment volumes and reflection systems as ECS
components. The generated Lua Language Server definitions document every
options table, including `SceneEnvironmentVolumeOptions`,
`SceneReflectionProbeOptions`, `ScenePlanarReflectorOptions`, and
`SceneIrradianceVolumeOptions`:

Lights use the same portable path. Flutter Scene's light channels and advanced
directional shadow controls are available without a Dart adapter per game:

```lua
Scene.light(sun, {
  kind = 'directional', direction = { 0.2, -1, 0.1 }, intensity = 4,
  channel_mask = 0x03, shadow_caster_channel_mask = 0x01,
  cast_shadows = true, cache_static_shadows = true,
  shadow_cascade_count = 4, shadow_max_distance = 120,
  shadow_filter = 'pcss', shadow_caster_faces = 'front',
  contact_shadows = true, contact_shadow_distance = 0.35,
})
```

Point and spot lights accept `falloff_exponent`; spot lights also accept their
aim direction and shadow-map settings. Area lights accept `width` and `height`.
Channel masks are eight-bit values and match `Scene.render_policy` on meshes.

```lua
Scene.environment_volume(entity, {
  shape = 'sphere', radius = 8, blend_distance = 2,
  settings = { fog = true, bloom = true, bloom_intensity = 0.7 },
})
Scene.reflection_probe(entity, {
  extents = { x = 6, y = 3, z = 6 }, face_resolution = 256,
})
Scene.request_reflection_capture(entity)
Scene.planar_reflector(water, {
  resolution_scale = 0.5, local_normal = { x = 0, y = 1, z = 0 },
})
Scene.irradiance_volume(entity, {
  extents = { x = 12, y = 6, z = 12 },
  resolution = { x = 16, y = 8, z = 16 },
  bake_source = 'moonfall.courtyard',
})
Scene.invalidate_irradiance(entity)
```

Capture and invalidation calls increment revisions in ECS. The renderer caches
the corresponding stateful Flutter Scene components and performs the expensive
GPU operation only when a revision changes. Hosts register completed
`IrradianceFieldBake` objects under stable names; portable scenes and Lua only
store those names. Flutter Scene's progressive bake stepper stays renderer-owned
because it requires the active render scene, transient pools, environment, and
light frame.

Imported GLB and generated fscene models expose their
`KHR_materials_variants` inventory after realization. Selection changes only
the affected primitive materials and does not reload the model:

```lua
local state = Scene.material_variant_state(hero)
if state.loaded and #state.available > 0 then
  Scene.material_variant(hero, state.available[1])
end
Scene.reset_material_variant(hero) -- restore source materials
```

`requested` records ECS intent immediately, while `selected`, `available`, and
`error` report the most recent renderer realization. This keeps asynchronous
asset state explicit to Lua tools and editors.

FMAT materials use their reflected parameter metadata rather than manual byte
offsets. Scalars, vectors, matrices, source-color values, and sampler textures
can be authored independently per entity:

```lua
Scene.material(portal, {
  kind = 'fmat', asset = 'assets/materials/portal.fmat',
  parameters = {
    pulse = 1.4,
    mode = 2,
    wind = { x = 0.2, y = 0.0, z = 1.0 },
    tint = '#ff66ccff',
    model_adjustment = {
      1, 0, 0, 0,  0, 1, 0, 0,
      0, 0, 1, 0,  0, 0.1, 0, 1,
    },
  },
  textures = { noise_map = { asset = 'assets/textures/noise.png' } },
})
```

Flutter Scene reflection validates every name and type. Distinct parameter or
sampler sets receive distinct retained FMAT instances, preventing one entity's
runtime values from leaking into another entity that uses the same asset.

Lua can also validate nine-coefficient diffuse SH data against the exact
polynomial used by Flutter Scene's standard shader:

```lua
local rgb = Scene.evaluate_diffuse_sh(coefficients, normal)
local quality = Scene.describe_diffuse_sh(coefficients, 512)
if quality.negative_fraction > 0.01 then
  print('warning: diffuse SH ringing')
end
```

## Offscreen views and render textures

Camera lenses can be perspective or orthographic. Orthographic height is the
vertical world-space span and automatically adapts its horizontal span to the
render-view aspect ratio:

```lua
Scene.camera(camera, {
  active = true, projection = 'orthographic',
  orthographic_height = 18, near = 0.1, far = 500,
})
```

For physically reasoned lighting, Lua can calculate the same linear exposure
multiplier as Flutter Scene:

```lua
local daylight = Scene.physical_camera_exposure({
  aperture = 16, shutter_speed = 1 / 125, iso = 100,
})
Scene.environment(world, { exposure = daylight })
```

Root rendering quality is independent from lighting and post-processing. Put a
single renderer component on a settings or autoload entity; the first one in
stable entity order controls the Flutter Scene root:

```lua
Scene.renderer(settings, {
  anti_aliasing = 'smaa', render_scale = 0.8,
  filter_quality = 'medium',
})
```

Antialiasing accepts `none`, `msaa`, `fxaa`, `smaa`, `taa`, or `auto`.
`auto` lets Flutter Scene select a supported technique for the active GPU.
Render scale is a positive display-relative multiplier and can be reduced for
performance or raised for supersampling. Without this component, the
environment TAA setting chooses the root antialiasing mode.

An ECS camera can render into a named Flutter Scene texture for mirrors,
portals, minimaps, or in-world screens. The target's sampling policy travels
with the portable component, so consumers see the intended pixel or smooth
filtering without host-specific Dart:

```lua
Scene.camera(camera, { active = false, fov = 0.9 })
Scene.render_view(camera, {
  target = 'portal_a', target_width = 1024, target_height = 512,
  update = 'manual', target_filter = 'nearest', target_wrap = 'repeat',
  layer_mask = 0x04,
})
Scene.request_render_target(camera)

Scene.material(screen, {
  kind = 'unlit', textures = {
    base_color = { render_target = 'portal_a' },
  },
})
```

`target_filter` accepts `linear` or `nearest`; `target_wrap` accepts
`clamp_to_edge`, `repeat`, or `mirror`. Screen views retain their independent
composition `filter_quality` setting.

When a named target belongs in Flutter UI rather than on an in-world material,
the thin host can request `adapter.renderTextureView('portal_a')`. It returns
null until render extraction realizes the target, then returns Flutter Scene's
live `RenderTextureView` backed by the adapter-owned retained texture. Lua still
owns the camera, sizing, update policy, layers, and sampling configuration.

## Particle emitters

Lua can attach deterministic, renderer-side particle fields without owning GPU
resources. Emitters update by name and are safe to create during signals:

Flutter Scene's structured particle simulation is also exposed directly for
billboard or instanced-mesh effects. Scalar fields accept numbers for constants
or documented `SceneParticleFloat` tables for ranges and curves:

```lua
Scene.particles(entity, {
  max_particles = 512, rate = 24, shape = 'cone',
  shape_radius = 0.2, shape_angle = 0.45,
  lifetime_distribution = { kind = 'uniform', min = 1.2, max = 2.4 },
  start_speed = { kind = 'uniform', min = 2, max = 5 },
  start_size = { kind = 'curve', keys = {
    { time = 0, value = 0.05 }, { time = 1, value = 0.4 },
  } },
  gravity = { 0, -1.5, 0 }, seed = 42, prewarm = 0.5,
  bursts = { { time = 0, count = 40 } },
  modules = { 'turbulence', 'rotation' },
  turbulence_strength = 2, turbulence_scroll = { 0, 1, 0 },
  color_over_life = {
    { time = 0, color = '#ffffcc' },
    { time = 1, color = '#00ff4400' },
  },
})
```

The same simulation fields work with `Scene.mesh_particles`. Fixed steps,
explicit seeds, and prewarming make an effect reproducible across frame rates;
the renderer keeps the live particle storage and GPU instances outside Lua.

```lua
particle_emitter(entity, 'aura', 24, 1.2, 2.0, 0.05, '#31e7ff', 'orbit')
particle_emitter(entity, 'impact', 32, 1.5, 4.0, 0.06, '#ff3970', 'burst')
particle_remove(entity, 'impact')
particle_clear(entity)
```

Patterns are `orbit`, `fountain`, `burst`, and velocity-aware `trail`. Counts
are capped at 64 per emitter. The production Lua scripts use them for ghost
ectoplasm, spawn fountains, spell shards, boss rage, and projectile trails.
Arcane meshes use the compiled `arcane_energy.fmat` heartbeat/interference
shader; its phase and power intensity are updated every Flutter Scene frame.

### Instanced mesh particles

Particles can render actual 3D geometry instead of camera-facing sprites. Each
particle chooses one primitive variant for life using its deterministic random
value, and all live particles are packed into Flutter Scene instanced draws:

```lua
Scene.material(entity, { kind = 'unlit', color = '#ff8833' })
Scene.mesh_particles(entity, {
  max_particles = 128,
  rate = 24,
  lifetime = 2,
  shape = 'cone',
  size = 0.18,
  modules = { 'gravity', 'rotation', 'drag', 'turbulence' },
  geometries = { 'icosphere', 'box', 'wedge' },
  facing = 'velocity_aligned', -- or tumble
})

Scene.mesh_particles_paused(entity, true)
```

Pausing holds simulation while keeping existing particles visible. Flutter
Scene 0.23 does not apply the particle system's per-particle color to mesh
instances, so the entity's material supplies their visible color. Calling
`Scene.particles` and `Scene.mesh_particles` switches between the billboard
and mesh renderer without running both simulations.

## World-space trails

Moving entities can record renderer-owned Flutter Scene ribbon trails. Lua
controls their public ECS state without receiving the mutable path or material:

```lua
Scene.trail(entity, {
  width = 0.3,
  lifetime = 0.8,
  min_vertex_distance = 0.04,
  max_points = 64,
})
Scene.trail_emitting(entity, false) -- existing trail naturally ages out
Scene.clear_trail(entity)           -- immediately forget recorded points
```

The adapter preserves trail history between ECS extraction frames. Changing
`max_points` recreates the fixed-capacity backend component; ordinary setting
changes mutate it in place.

## GPU instancing

Large repeated sets—foliage, crowds, debris, columns, coins, or procedural
level dressing—can be authored as one Flutter Scene instanced render item:

```lua
Scene.material(entity, { kind = 'unlit', color = '#ffffff' })
Scene.instances(entity, {
  primitive = 'box', width = 0.2, height = 2.0, depth = 0.2,
  cull_instances = true,
  instances = {
    {
      position = { x = 1, y = 0, z = 2 },
      rotation = { x = 0, y = 0.4, z = 0 },
      scale = { x = 1, y = 1.5, z = 1 },
      color = { x = 0.3, y = 0.8, z = 0.4, w = 1 },
    },
  },
})

Scene.update_instances(entity, replacement_instances)
```

The batch shares the entity's `Scene.material`. Geometry/material or rendering
policy changes rebuild the retained Flutter Scene `InstancedMesh`; instance
updates reuse it and update its transform/color buffers. Lua tables are copied
into the extraction snapshot, so scripts cannot mutate an in-flight render
frame.

## Screen-size level of detail

Single objects can choose different geometry based on their projected size.
Levels are highest-detail first and `screen_size` values must strictly descend;
the last value can be zero to prevent distance culling:

```lua
Scene.material(entity, { kind = 'unlit', color = '#8ad8ff' })
Scene.lod(entity, {
  width = 2, height = 3, depth = 2,
  lod_bias = 1.0,
  hysteresis = 0.1,
  blend_range = 0.08,
  levels = {
    { primitive = 'icosphere', screen_size = 0.4 },
    { primitive = 'sphere', screen_size = 0.12 },
    { primitive = 'box', screen_size = 0.0 },
  },
})

Scene.lod_settings(entity, 1.4, 0.12)
```

`lod_bias` above one retains detail farther away. `hysteresis` prevents
oscillation at a hard boundary, while `blend_range` enables Flutter Scene's
dithered cross-fade. A render entity has one primary geometry mode: setting a
mesh, instance batch, LOD component, or billboard batch replaces the previous
mode.

## Billboards, impostors, and flipbooks

Camera-facing quads are batched into one Flutter Scene geometry. This supports
sprite characters, distant impostors, foliage cards, sparks, rain, speed lines,
and animated texture atlases without one ECS entity per quad:

```lua
Scene.material(entity, { kind = 'sprite', color = '#ffffff' })
Scene.billboards(entity, {
  max_instances = 256,
  facing = 'velocity_stretched',
  world_up = { x = 0, y = 1, z = 0 },
  flipbook_columns = 4,
  flipbook_rows = 2,
  flipbook_blend = true,
  velocity_stretch = 0.5,
  instances = {
    {
      center = { x = 0, y = 1, z = 0 },
      width = 0.5, height = 1,
      rotation = 0, frame = 2.5,
      color = { x = 1, y = 0.7, z = 0.2, w = 1 },
      velocity = { x = 3, y = 0, z = 0 },
    },
  },
})

Scene.update_billboards(entity, replacement_instances)
```

Facing modes are `spherical`, upright `axis_locked`, and
`velocity_stretched`. The backing buffer has a fixed `max_instances` capacity;
updating records reuses its Flutter GPU allocation and commits only when the
ECS revision changes.

## Swept path geometry

Lua can generate roads, painted routes, pipes, cables, tentacles, rails, and
custom beams by sweeping geometry along polyline, Catmull–Rom, or joined cubic
Bézier paths:

```lua
Scene.material(entity, { kind = 'unlit', color = '#33ddff' })
Scene.swept(entity, {
  kind = 'tube',                 -- ribbon, tube, or extrude
  path_kind = 'catmull_rom',     -- polyline, catmull_rom, or bezier
  radius = 0.25,
  stations = 48,
  radial_segments = 10,
  caps = true,
  points = {
    { x = 0, y = 0, z = 0 },
    { x = 2, y = 1, z = 0 },
    { x = 4, y = 0, z = 2 },
  },
})

Scene.update_swept_path(entity, replacement_points)
```

Ribbons additionally accept `width`, `alignment = 'ground'|'path'`, and `up`.
Extrusions accept a closed `profile` of at least three `Vec2` points. A Bézier
path requires `3 * segments + 1` control points. Path-only changes call
Flutter Scene's `updatePath` on updatable geometry buffers; topology, profile,
tessellation, or material changes rebuild the cached geometry.

The same Flutter Scene path types are available as named reusable resources,
independent of rendered geometry. This lets Lua drive patrols, moving
platforms, cameras, cinematics, or evenly spaced procedural placement from one
curve definition:

```lua
local route = Scene.define_path('courtyard_patrol', {
  kind = 'catmull_rom',
  points = {
    { x = 0, y = 0, z = 0 },
    { x = 4, y = 1, z = 1 },
    { x = 8, y = 0, z = -2 },
  },
})

-- Constant-speed movement uses distance instead of the curve parameter.
local distance = (elapsed_seconds * 2.5) % route.length
local frame = Scene.path_frame('courtyard_patrol', distance, true)
Node.set_position(enemy, frame.position.x, frame.position.y, frame.position.z)

local evenly_spaced_props = Scene.sample_path('courtyard_patrol', 16, true)
```

`Scene.path_position` evaluates only position, while `Scene.path_frame`
returns position, tangent, normal, and binormal. `Scene.paths` lists names,
`Scene.path_state` reports curve metadata, and redefining a name hot-reloads
it for every script VM sharing the ECS world resource.

## Exported properties

`ScriptProperties` is analogous to Godot exported script variables: Dart can
author defaults, Lua can mutate them, and rendering or systems can inspect them.

```lua
local aggression = entity_get_property(entity, 'aggression')
entity_set_property(entity, 'state', 'frightened')
```

Values crossing this bridge are deliberately limited to numbers, strings,
booleans, and nil.

## Groups

```lua
entity_add_to_group(entity, 'flying')
entity_remove_from_group(entity, 'flying')
entity_is_in_group(entity, 'enemies')
group_count('enemies')
local nearest = group_nearest('enemies', x, z)
```

## Signals and timers

```lua
set_timer('attack', 1.5, true)
cancel_timer('attack')
emit_signal(entity, 'attack_started', 'laser')

function timeout(entity, name)
  if name == 'attack' then
    emit_signal(entity, 'attack_started', 'laser')
  end
end

function signal_received(entity, name, source, payload)
  if name == 'attack_started' then
    entity_set_property(entity, 'alerted_by', source)
  end
end
```

Signals are broadcast to attached behaviors without sharing Lua globals. Timers
advance on fixed simulation time, so pausing the game pauses script timers too.

## Game-specific sensing

The current maze game additionally exposes `player_get_x`, `player_get_z`,
`player_get_dx`, `player_get_dz`, `power_active`, `ghost_personality`, and
`entity_request_target`. These are domain capabilities layered over the generic
entity scripting surface.

## Demo mechanics

Lua level tiles may include a paired `T` portal and `s` Star Pulse pickup. The
pickup grants a charge shown in the HUD; pressing Q broadcasts
`player_cast_spell` to isolated enemy VMs and briefly activates frightened
mode. The production ghost script responds by creating a spinning white shock
rune and removes it from a Lua timer callback.
