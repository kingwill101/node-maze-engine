# Node Game Center

A Flutter-native 3D game engine and game center containing Node Maze, the 2.5D
action-platformer Moonfall Courier, the independently packaged Lua game Signal
Garden, and the bright classic-style 2.5D platformer Brasscap Run.

Play the web build at **https://kingwill101.github.io/node-maze-engine/**.

## Stack

- Flutter Scene for realtime 3D rendering, assets, materials, and animation.
- A small renderer-independent ECS in `lib/engine`.
- LuaLike for isolated, data-driven Godot-style behavior scripts.
- A deterministic 60 Hz gameplay simulation with render interpolation support.
- ImageGen character direction with checked-in modeling references and HUD art.

## Run

```sh
fvm flutter pub get
fvm flutter run -d macos --enable-flutter-gpu
```

Move with arrow keys or WASD. Press F to fire, Q to cast Star Pulse, V/Tab to
switch camera, I for the live scene inspector, M for map select, and P/Escape
to pause.

**Moonfall Courier** is a three-chapter Lua-authored platformer campaign. Move
with A/D or Left/Right, jump with Space/W/Up, and fire a Star Bolt with F.
Collect every crystal, activate checkpoint lanterns, avoid moon thorns, defeat
patrolling Thorn Runners, and reach each gate. Chapters advance with Enter.
Its chapters span 76, 106, and 136 world units; Lua expands compact height
patterns into 14, 20, and 26 reachable platform sections with paced encounters.
Completed chapters unlock the next destination and are saved across launches on
web and native. The Game Center accessibility menu persists reduced-motion and
high-contrast preferences in the same versioned save.

Moonfall includes an original procedural soundscape: a looping lunar ambience
and synthesized cues for jumps, Star Bolts, crystals, damage, checkpoint
lanterns, and the ending. Run `fvm dart tool/generate_audio.dart` to regenerate
the deterministic PCM assets. Audio can be disabled from the accessibility
menu and the choice persists with campaign progress.

**Brasscap Run** is an original genre homage rather than a copy of Nintendo
assets or layouts. Its three Lua-authored chapters use a manifest-selected
bright 3D environment and scripted player renderer. The package generates
grass-and-brick routes, brass gear pickups, stompable tick-beetles, springs,
moving lifts, checkpoints, and finish bells without a game-ID branch in Dart.
Its source lives under `assets/games/brasscap_run/`.

Flutter Scene uses Flutter GPU on native platforms, so native `flutter run`
commands may include `--enable-flutter-gpu`. The app manifests also enable it
for macOS, iOS, and Android, so debug/profile/release builds work when launched
without the flag. The web backend uses WebGL2 and does not need it.

For a small reference application without the game-center code, see
[`example/`](example/README.md). Orbital Garden demonstrates the recommended
plugin, schedule, query, event, resource, Lua behavior, render-extraction, and
Flutter host boundaries using only the public engine package.
External games should import `package:node/node_engine.dart`; the umbrella
library includes the ECS kernel plus every reusable rendering, diagnostics,
environment-asset, custom-effect, and procedural-character contract covered by
the Flutter Scene capability matrix.
`createNodeApp` removes repeated standard-plugin setup, while
`FlutterBundleAssetSource` and `FlutterKeyboardInput` provide the Flutter host
boundary for bundled data and focus-safe physical keyboard state.
`NodeSceneView` provides the matching render host, advancing the ECS and
realizing its extracted render world without per-game adapter boilerplate.
Input plugins expose both `ButtonInput` and normalized `AxisInput` resources;
named actions can combine scaled analog sources with keyboard-style digital
bindings from Dart or the documented Lua `Input` library.
`FlutterVirtualStick` supplies a ready-made touch/pointer source for any pair
of those axes while keeping gameplay systems device-independent.

## Architecture

The engine kernel owns storage, deterministic simulation, collision, input,
Flutter Scene rendering, and GPU resources. Lua is the game-authoring layer:
scripts define prefabs, attach arbitrary named components, coordinate scenes,
draw procedural objects and HUDs, and implement behavior. The public Lua API
uses familiar `Node`, `SceneTree`, and `Prefab` concepts while the ECS remains
an internal, renderer-independent implementation detail. Structural changes
are command-buffered until the end of a system tick, making queries safe for
Dart and Lua behaviors.

`AssetPlugin` provides typed, stable `AssetHandle<T>` values, asynchronous
loaders, path/type deduplication, dependency loading, load/error state,
in-memory assets, reload-by-path, lifecycle events, and disposal. Asset bytes
come through an `AssetSource`, so the same server works with Flutter bundles,
files, HTTP, tests, or an editor asset database. Renderer plugins register
Flutter Scene loaders for models, textures, materials, shaders, skies, and
other GPU resources without coupling the ECS kernel to `dart:ui`.
`SceneArchiveAssetPlugin` adds immutable `.scene.json` and `.node-scene`
templates to the same cache. Lua can preload, retain, inspect, and repeatedly
instantiate these portable ECS scenes under remapped `SceneTree` paths without
adding Dart glue for each scene. The scene spawner assigns stable instance IDs
for inspection and deterministic one-call teardown during world streaming.

`HotReloadPlugin` coordinates dependency-ordered reload plans across assets,
Lua scripts, scenes, prefab catalogs, plugins, system graphs, materials, and
shaders. It validates schedules and component graphs before commit, supports
state-migration hooks, emits lifecycle diagnostics, and restores the world plus
driver checkpoints when a reload fails. Lua uses the documented `HotReload`
namespace while editor hosts use `HotReloadCoordinator` directly.

For tooling, opt into `EditorPlugin`. Its widget-independent `EditorSession`
provides entity/resource inspectors, mixed component query previews, atomic
live editing, schedule graph data, bounded command history, and snapshot-based
single-frame stepping/rewind for Flutter overlays or remote web editors.

`NetworkingPlugin` adds transport-neutral authoritative replication, per-peer
interest/delta tracking, targeted RPCs, interpolation buffers, and rollback
prediction/reconciliation. Lua components opt in with `replicate = true`;
native hot-path components register explicit codecs.

The ECS core includes typed components, generational entities, archetype-indexed
structural queries, change detection, fixed and frame schedules, an event bus,
Godot-style behavior lifecycle contracts, and a Lua-first authoring bridge.
`GameApp.updateParallel()` executes explicitly worker-safe systems through
conflict-free schedule batches: ECS input is snapshotted on the main isolate,
pure work runs in Dart isolates on native platforms (cooperative futures on
web), and results merge back in deterministic order. Ordinary systems continue
to run on the main world, so games opt into parallelism only where data transfer
and CPU cost justify it.
Typed and reflected events can be broadcast or routed to one entity while
remaining in the same independently-cursored retained stream; Lua systems use
`event_target = 'self'` for entity-local reactions without bespoke Dart glue.
`World.archetypes()` exposes layout diagnostics to Lua editors and profilers
without leaking storage implementation details. IDs remain stable between
optional empty-archetype reclamation passes. Lua-defined
components have independent runtime keys and values in those layouts, rather
than collapsing every script component into one structural blob. They share
the native world's change ticks, bounded removal history, observers, and
profiling statistics, so performance-critical Dart plugins can react to
game-defined Lua data without introducing matching Dart component classes.
The same `QueryState` and `QueryFilter` compose Dart `Type` identities and
runtime keys, including `added` and `changed` filters.
Archetypes store native and Lua component values in packed columns aligned
with dense entity rows. Deterministic queries sort by entity ID, while explicit
unordered query variants stream packed rows without a result-list allocation
or sorting.
Typed queries traverse those columns directly, while
structural changes use constant-time swap removal;
`World.locationOf` and Lua's `World.location` expose ephemeral row diagnostics.
Component bundles materialize directly into their final archetype and bulk
insertion performs at most one structural transition.
`World.createBatch`, deferred `Commands.spawnBatch`, and Lua
`Commands.spawn_batch` reserve ordered entity sets and materialize a whole
procedural wave through one command-buffer entry and one host call.
`World.addAllBatch`/`Commands.addAllBatch` and requirement-aware batch removals
provide the matching native update boundary, while Lua `Commands.add_batch`,
`remove_batch`, `despawn_batch`, and `despawn_recursive_batch` let streamed
chunks cross the bridge once for creation, mutation, component shedding, and
hierarchy-aware unloading.
Mixed reflected-native and Lua-defined bundles use `World.patchComponentKeys`,
which expands both registries, validates the final layout, updates the
`ScriptComponents` archive mirror, and reaches the destination archetype with
at most one structural transition per entity.
Native systems and tools can defer the same operation through
`Commands.patchComponentKeys`, `patchComponentKeysBatch`, or fluent
`EntityCommands.patch`; queued inputs are snapshotted at submission time.
Repeated single-component moves reuse cached reciprocal archetype edges; their
counts are visible through Dart and Lua archetype diagnostics.
`World.validateStorage()` and Lua `World.diagnostics()` verify the complete
packed table and return a profiling snapshot for tests and editor tooling.
`WorldMemoryPolicy` bounds entities, archetypes, and packed component slots;
empty layouts can be reclaimed automatically, logical owners expose per-plugin
usage, and `ComponentPool<T>` provides explicit bounded reuse for hot types.
Lua data prefabs support named inherited variants, tracked nested-instance
provenance, editor-facing three-way diffs, and live propagation that updates
unchanged authored fields without erasing explicit or gameplay overrides.

`PhysicsPlugin` binds ECS entities to Flutter Scene's pluggable
`PhysicsSimulation` contract. `PhysicsBody3d` and `PhysicsCollider3d` support
fixed, kinematic, and solver-backed dynamic bodies; every Flutter Scene shape
(including compound, convex-hull, triangle-mesh, and height-field shapes) can
be supplied directly. The ECS-facing runtime maps ray casts, shape casts,
overlaps, collision/trigger events, filters, forces, and impulses back to
entities. The pure-Dart `BasicSimulation` is the deterministic default for
queries and triggers; inject a solver implementation into `PhysicsPlugin` for
dynamic rigid bodies. Plugin resources implement `DisposableResource`, so
`await app.dispose()` releases subscriptions and backend/native state.

`AudioPlugin` extracts positional or flat `AudioSource3d` emitters and
`AudioListener3d` markers into Flutter Scene clip sources and listeners. It
supports transport, looping, pitch, hierarchical named buses, all four Flutter
Scene attenuation curves, and doppler. A concrete Flutter Scene `AudioEngine`
backend is configured at the presentation boundary; Lua owns source and bus
authoring through its documented `Audio` library.

`SceneRenderPlugin` also extracts local environment volumes, reflection probes,
planar reflectors, and irradiance volumes. Lua authors all four through typed,
LibraryBuilder-documented `Scene` calls and explicitly requests expensive
reflection captures or irradiance invalidation. The Flutter Scene adapter
caches these stateful GPU components per entity so unchanged frames do not
recapture lighting.

World-space ribbon trails use the same pattern: Lua authors typed `Scene.trail`
components, toggles emission, and clears history through revision commands,
while Flutter Scene retains the sampled path across render frames.

`SceneInstancedMesh3d` maps repeated ECS-authored transforms and linear color
multipliers to one retained Flutter Scene `InstancedMesh`. Its documented Lua
surface supports initial batches and live replacement, optional per-instance
frustum culling, and transparent-instance sorting without creating a scene
node for every copy.

`SceneLod3d` exposes Flutter Scene's projected-screen-size `LodComponent` with
validated descending thresholds, bias, hysteresis, distance culling, and
dithered cross-fades. Lua can define levels and tune mutable selection policy
at runtime; the Lua authoring calls replace any previous mesh, instancing, LOD,
or billboard primary geometry mode on that entity.

`SceneBillboardBatch3d` retains Flutter Scene `BillboardGeometry` for batched
sprites and impostors. It supports spherical, axis-locked, and
velocity-stretched facing, flipbook atlases with fractional-frame blending,
and per-instance center, size, rotation, linear color, frame, and velocity.

`SceneSweptGeometry3d` exposes Flutter Scene ribbons, tubes, and arbitrary
closed-profile extrusions over polyline, Catmull–Rom, and cubic Bézier paths.
Path revisions update existing GPU buffers; topology and tessellation changes
rebuild the retained geometry. Lua supplies paths, profiles, caps, alignment,
and sampling density through its generated `SceneSweptGeometryOptions` schema.

`SceneMeshParticle3d` reuses the deterministic particle specification but
renders live particles as Flutter Scene instanced primitive meshes. Multiple
geometry variants, tumble/velocity-aligned facing, simulation pause, emitter
shapes, gravity, turbulence, rotation, and drag are Lua-authored through the
generated `SceneMeshParticleOptions` schema.

The current game loop also includes ECS-owned session state, power pellets,
frightened ghost scoring, lives and respawning, win/game-over phases, restart
controls, a Lua-driven ghost, and a composed 3D heroine based on the checked-in
ImageGen character direction.

Four ghosts now run independent Lua VMs. Their ECS `GhostProfile` components
select chaser, ambusher, shy, and patrol targeting strategies; the scripting
surface exposes player sensing, power mode, and safe maze-target requests. Each
profile also has a distinct composed 3D character and frightened-state visual.

A timed 3D bonus fruit appears when half the pellets remain, awards 1,000
points, and expires after ten seconds. Consecutive frightened-ghost captures
escalate through 200, 400, 800, and 1,600 points until power mode ends.

## Authoring

`assets/lua/level.lua` owns the level name, maze layout, and gameplay tuning.

The native Lua surface is registered with LuaLike's `LibraryBuilder`, so the
runtime definitions also produce editor metadata. Regenerate the committed
LuaLS annotations and JSON API manifest after changing the bridge:

```sh
fvm dart run tool/generate_lua_api_docs.dart
```

CI verifies that these files match the registered `Library` definitions. You
can run the same non-mutating check locally:

```sh
fvm dart run tool/generate_lua_api_docs.dart --check
```

Flutter Scene API coverage is audited in the same way. The committed manifest
contains a coverage ledger for every public symbol exported by its rendering,
physics, and audio barrels, including the coverage boundary chosen by the
engine. Portable and host-extension exports must each name distinct engine,
Lua/editor-schema, and regression-test evidence. A separate explicit
symbol-review lock prevents a newly exported symbol from inheriting an existing
file's classification unnoticed:

```sh
fvm dart run tool/audit_flutter_scene_api.dart --check
```

After upgrading Flutter Scene, review every reported symbol addition or
removal, update `tool/flutter_scene_reviewed_symbols.txt`, run the command
without `--check`, then review the per-symbol ledger against
`docs/FLUTTER_SCENE_CAPABILITIES.md` and commit both files.

The included `.luarc.json` makes Lua Language Server index `docs/lua`.
Edit the ASCII maze to build another level: `#` is a wall, `.` a pellet, `o` a
power pellet, `P` the player spawn, `A` through `D` are ghost spawns, `K` is a
Star Key, `|` a locked door, and `^` a rift trap. The
loader validates row widths, tiles, and required spawns before creating the ECS
world.

The same script returns a multi-game catalog and separate campaigns. Chapters author
story text, objectives, timed/progress-triggered events, render distance, and
camera mode. The final large-world chapter uses a close first-person camera;
future Lua chapters can opt into it with `camera = 'first_person'`.

`assets/lua/ghost.lua` demonstrates entity behavior scripts with `ready` and
`fixed_update` callbacks. `LuaBehaviorScheduler` serializes independent frame
and fixed clocks, preserving individual fixed requests while a VM is busy, and
can attach the same lifecycle to other entity types without adding
script-specific logic to the game loop. Failed callbacks emit typed, targeted
ECS events and detach safely by default instead of repeating as unhandled
asynchronous exceptions.
The expanded API includes exported properties, groups, component introspection,
simulation timers, and queued cross-VM signals. See
`docs/LUA_SCRIPTING.md` for the complete callable surface and examples.
The default `assets/lua/autoload.lua` behavior is attached at `/root` before
enemy scripts and can resolve stable scene paths with `get_node`, mirroring a
small Godot SceneTree/autoload surface over the ECS.

`assets/lua/prefabs.lua` defines the demo's wisps, runes, orbs, hostile bolts,
and Dream Warden entirely in Lua. A new game can replace these recipes without
adding Dart component classes or editing the engine. Generic gameplay data is
attached with `Node.add_component`, changed with `Node.set_value`, and queried
through `SceneTree.get_nodes_with_component`.

Moonfall demonstrates a different genre on the same kernel. Lua creates each
chapter's platforms, crystals, hazards, checkpoint lanterns, enemies, exit gate,
effects, HUD, scoring, damage, and victory rules. A reusable native platformer
system provides deterministic movement, gravity, one-way landing, jumping, and
checkpoint respawning; Lua consumes those states and authors the game rules.
Its Nix character is generated from `assets/characters/nix.character.json` as a
34-part procedural Dart hierarchy rendered directly by Flutter Scene. The Thorn
Runner and Star Eater use the same JSON-to-Dart rig pipeline, with Lua retaining
ownership of movement, health, particles, and boss rules while Dart poses the
generated named joints. See
`docs/GAME_CENTER_ARCHITECTURE.md` for the asset pipeline and regeneration
command.

Moonfall also replaces the maze floor with a procedural, multi-depth Flutter
Scene environment: fractured moon geometry, stars, floating observatories,
ruined arches, debris, translucent void fog, wind trails, and foreground
crystals all move at separate parallax rates. The checked-in environment image
is modeling direction only; the running game renders the background as live 3D
geometry.

Walls are merged into horizontal runs instead of rendered as one cube per tile.
Their neon rails use `assets/materials/neon_wall.fmat`, whose `pulse` parameter
is driven each frame. This is also the extension pattern for future animated
Flutter Scene materials.

Wall runs are capped to streamable segments and presentation entities outside
the current level's render distance are culled. The camera follows the player,
so maps can grow beyond a single screen without rendering the entire world.
Each wall is a layered Flutter Scene assembly: dark architectural mass, top and
side energy conduits, rotating runes, and floating pulse motes.

Characters are built as composed 3D meshes and animated on the render side:
the heroine turns, bobs, chomps, and swings her gloves; ghosts bob and wobble
with individual phase offsets; the bonus fruit spins and floats. Gameplay
positions remain deterministic in the ECS while presentation animation stays
independent of the fixed simulation.

## Verify

```sh
fvm flutter analyze
fvm flutter test
fvm flutter build macos --debug
```

The build command compiles Flutter Scene material sources. Launch the resulting
app—or use the run command above—with Flutter GPU enabled.

## GitHub Pages deployment

Pushes to `main` run `.github/workflows/deploy-pages.yml`. The workflow installs
Flutter master, runs the full test suite, builds with the repository-specific
`/node-maze-engine/` base path, uploads `build/web`, and deploys it through the
protected `github-pages` environment. It can also be started manually from the
Actions tab with **Run workflow**.

In first-person chapters, W/Up moves forward, S/Down moves backward, A/Left and
D/Right turn in 90-degree steps, and Space stops. The animated camera uses a
wider field of view and movement bob. The live map overlay reads walls,
remaining sparks, ghosts, player position, and facing directly from ECS state.
Lua levels can enable `auto_run`; the engine chooses an open spawn exit and
starts moving immediately, while turns steer the runner at maze intersections.
Power mode now throws the wall material into a rapid magenta reality storm, and
the floor uses a second compiled `.fmat` shader with slow rift surges and rare
energy flashes.

Levels may also generate their `maze` table algorithmically inside Lua. The
fourth chapter uses a seeded recursive-backtracker (`generate_maze`) to carve a
31×21 connected dream maze, place valid player/ghost spawns, and scatter power
objectives. A fixed seed makes runs reproducible; changing the seed produces a
different validated world without recompiling Dart.

Press V or Tab at any time to switch the same live ECS world between tactical
top-down and 3D corridor views. Corridor view raises the procedural wall
assemblies above eye level, widens the camera field of view, hides the external
heroine mesh, and enables first-person steering. Switching back restores the
overhead planning camera without resetting entities, score, or Lua behaviors.
Press P, Escape, or the hardware Pause key to suspend/resume the simulation.
Pause freezes ECS systems, Lua ticks, movement, encounters, and gameplay timers
while allowing low-level Flutter Scene shader ambience to continue rendering.
