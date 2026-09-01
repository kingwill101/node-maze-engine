# Node ECS reference example

Orbital Garden is the smallest complete example of the intended engine
architecture. It is deliberately separate from the game center and only uses
the public `package:node/node_engine.dart` API.

That single import includes the reusable ECS, Lua, Flutter Scene adapter,
custom effects, environment assets, render-graph and memory diagnostics, and
procedural-character APIs; a game should not import files under `lib/engine`,
`lib/scene`, or `lib/scripting` directly.

It demonstrates:

- a reusable `GamePlugin` that registers a reflected native component,
  resource, and event;
- native and Lua declarative plugin dependencies, with the renderer and Lua
  runtime prerequisite installed automatically before their owning features;
- the reusable `createNodeApp` bootstrap, configured to replace the asset
  source, order Lua relative to game systems, and let the
  game plugin's declared dependency install rendering;
- `FlutterKeyboardInput` translating physical keys into named `ActionInput`
  bindings, plus gamepad-axis action bindings feeding the same fixed-step ECS
  system that moves the pink garden pilot;
- `FlutterVirtualStick` feeding normalized touch/pointer axes into those same
  gameplay actions without a second movement path;
- `NodeSceneView` owning the frame-to-frame ECS update, render-sub-app
  extraction, Flutter Scene realization, and scene-wide renderer setup;
- an active ECS `SceneCamera3d` and follow controller consumed automatically by
  `NodeSceneView`, with no host-owned Flutter Scene camera construction;
- `FlutterCameraInput` routing mouse and trackpad look, pan, and dolly gestures
  into that active ECS camera controller;
- `SceneCameraActionMap3d` translating keyboard/gamepad `ActionInput` values
  into the same controller intent, authorable from Lua with
  `Camera.action_map`;
- reflected camera-controller and action-map codecs, allowing the same camera
  configuration to live in generic Lua bundles, prefabs, inspectors, and scene
  archives;
- explicit `GameApp.start()` initialization, separating one-time startup and
  initial state entry from ordinary frame advancement;
- native/Lua `AppLifecycle` exit requests handed to the Flutter host through
  `NodeSceneView.onExitRequested`, suitable for returning to a game-center hub;
- startup, fixed-update, update, transform-propagation, and render-extraction
  schedules;
- a typed `GardenPhase` with automatic `OnEnter` world seeding and an
  `inState`-gated simulation system, composed run conditions, and state-scoped
  scene ownership;
- declared component/resource access, ambiguity validation, and visible
  conflict-free execution plans for native and Lua systems;
- cached compiled schedule plans, allowing the HUD to inspect batches every
  frame without rebuilding the dependency graph;
- fluent deferred `EntityCommands` used to seed the startup world;
- immediate and deferred mixed-key component bundles that move entities
  directly to their final archetype; the interactive **Spawn Scene** action is
  the smallest visible example of `World.patchComponentKeys`;
- `QueryState` for performance-critical native and mixed native/Lua systems;
- independent `EventReader` state and explicitly mutable resources;
- native and Lua entity-targeted events, including a Lua system scoped to its
  behavior entity with `event_target = 'self'`;
- reflected spatial-audio source/listener components and mixer resources,
  available to generic Lua bundles, prefabs, inspectors, and scene archives;
- an isolated telemetry sub-app with an explicit parent-world extraction step;
- Bevy-style render extraction into a separate Flutter Scene sub-app world;
- retained Lua schedule diagnostics used to profile the custom garden ritual;
- an explicit Lua `ApplyDeferred` phase between ritual mutation and observation;
- command-buffered batch spawning of three data-prefab hierarchies from one
  scheduled Lua system, with reserved identifiers becoming live and
  path-addressable together after `ApplyDeferred`, then receiving visible
  Flutter Scene mesh and emissive-material components plus a second batched ECS
  patch from Lua; marker components are later removed as a batch before the
  complete group unloads recursively and regenerates, demonstrating the full
  streamed lifecycle;
- typed text-asset loading and retained lifecycle events consumed from Lua;
- Lua inspection of the typed asset dependency graph;
- recursive asset readiness before Lua consumes compound content;
- a Lua-owned preload group with recursive, deduplicated progress reporting;
- explicit Lua asset ownership and dependency-aware unused-asset collection;
- a typed reusable scene archive instantiated entirely from Lua by handle;
- reflected mesh, material, camera, light, highlight, render-policy, renderer,
  and render-view codecs, so archived entities and generic Lua data prefabs
  carry presentation and render-control state without Dart-side reconstruction;
- reflected projected semantics and world-space widget-surface components,
  including accessibility actions, occlusion bounds, input routing, and update
  policy; the archived seed supplies its accessible label directly as data;
- reflected Gaussian-splat, disconnected-line, and continuous-polyline
  components for generic Lua prefabs and lossless scene archives, including
  dynamic revision state and arbitrary splat crop matrices;
- reflected local reflection probes, planar reflectors, and irradiance volumes,
  including capture/invalidation revisions and optional pre-baked atlas names;
- reflected LOD groups and swept ribbon, tube, and extrusion geometry, including
  thresholds, transition controls, curve/profile data, and geometry revisions;
- reflected trails, instanced meshes, and billboard batches with reset/revision
  state, arbitrary transforms and custom instance attributes, flipbooks, and
  velocity stretching;
- reflected procedural meshes with complete vertex streams, indices, topology,
  arbitrary attributes, morph targets/weights, and live upload revisions;
- reflected sprite and mesh particle systems with distributions, curves, bursts,
  forces, turbulence, flipbooks, deterministic seeds, and mesh transport state;
- reflected model and `.fscene` asset requests with lazy streaming, variants,
  imported clip transport, authored animations, and named-node overrides;
- reflected environment graphs with Lua-authored sky, fog, AO, SSR, GI, god
  rays, depth of field, exposure, color grading, post effects, shadow controls,
  and renderer synchronization revisions, including localized box and sphere
  environment volumes;
- tracked scene-instance IDs with engine-owned inspection and teardown;
- an interactive lab HUD that pauses, single-steps, spawns visible archived
  scene instances, and deterministically despawns the newest instance;
- native and Lua-authored custom schedules that run only at explicit phase
  boundaries, plus an interactive **Run Schedule** control that invokes the
  public lifecycle-safe `GameApp.runSchedule` API;
- backend-neutral `SceneMesh3d`, `SceneMaterial3d`, `SceneLight3d`, and
  `SceneEnvironment3d` data realized by `FlutterSceneAdapter`;
- an asset-backed Lua behavior attached through the reflected
  `LuaBehaviorScript` ECS component rather than a host-owned runtime
  constructor or direct bundle read;
- recursive behavior composition: the director instantiates a scene archive
  whose reflected `lua_behavior` component loads a separate Lua asset and
  turns the restored entity into a visible probe;
- a Lua-authored Flutter Scene capability probe combining an emissive PBR
  icosphere, deterministic 3D mesh particles, a renderer-owned ribbon trail,
  and a dynamic point light on one ECS entity;
- asset-event-driven behavior hot reload, retaining the previous VM when a
  replacement script cannot load;
- `LuaBehaviorPlugin` replacing game-specific Dart scheduler systems with one
  configurable default-plugin member;
- serialized Lua frame and fixed schedules, with the frame clock sampled by a
  Lua system and the fixed clock driving deterministic orbit behavior;
- live Lua scheduler batch/coalescing diagnostics rendered in the host HUD;
- an immutable Lua default-plugin group that packages the director's
  components, custom schedule, system sets, observers, and systems while
  disabling optional verbose diagnostics without editing the plugin, plus
  finish/cleanup hooks around startup and teardown;
- inherited, inspectable Lua data prefabs that create two rendered orbiters
  from a versioned JSON catalog and reflected component bundles while retaining
  optional Lua visual setup hooks;
- a native component requirement that lets Lua add `orbit_motion` and receive
  `local_transform` automatically;
- a thin Flutter host that owns only the HUD and interaction adapters while the
  ECS owns the camera and `NodeSceneView` owns realization and frame advancement.

The running demo also includes a collapsible **Live Engine Map**. Each row maps
one visible runtime fact to the public engine concept and source location that
implements it. It is intended to be read alongside the code: start with the
plugin/world row, follow execution into the schedule and Lua behavior, then
finish at render extraction and the Flutter Scene adapter.

Run on macOS:

```sh
cd example
fvm flutter run --enable-flutter-gpu -d macos
```

The example's macOS manifest also enables Flutter GPU, so
`fvm flutter run -d macos` works. Keep the flag in scripts and CI because it
makes the requirement explicit and is still needed by some Flutter channels.

Use the controls at the lower left to inspect engine behavior directly. Pause
drives the engine's `TimeControl` while zero-delta frame schedules remain live,
Step advances exactly one 60 Hz simulation frame, and the 0.25×/1×/2× controls
change scaled time without affecting wall time. Spawn Scene creates a reusable
archive instance whose reflected mesh, material, highlight, render policy,
accessibility semantics, and Lua behavior are all declared in the archive;
Despawn removes the newest demo
instance. Reload Lua
asks `AssetServer` to reload the visible
probe's script and lets component reconciliation hot-replace its VM. The
upper-right HUD reports the live ECS, scheduler, Lua, hot-reload, sub-app, and
scene-spawner state. It also exposes behavior attachment change counts and
overflow fallbacks, making the incremental reconciliation path observable.
Move the pink pilot across the garden with WASD or the arrow keys; this is the
shortest complete example of Flutter input crossing into an ECS schedule.
The lower-right virtual stick drives the identical named actions on touch and
pointer devices.

Run on web:

```sh
cd example
fvm flutter run --enable-flutter-gpu -d chrome
```

The game/plugin boundary is in `lib/orbital_garden.dart`; Flutter presentation
is in `lib/main.dart`; Lua behavior is in `assets/orbital_garden.lua`. The host
uses `FlutterBundleAssetSource` while the game itself only refers to the Lua
asset path.
