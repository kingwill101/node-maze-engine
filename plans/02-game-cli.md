# 02 — Lua-first game CLI

## Goal

Make creating and running a game feel close to a small LÖVE2D project: install
the engine tooling, create a directory, write Lua for scenes and gameplay, and
run it. Dart remains an escape hatch for native plugins and performance-critical
engine extensions.

## Proposed first experience

```sh
node game create star-courier
cd star-courier
node game run
```

The generated project should present a Lua entry point and familiar callbacks
such as `load`, `update(dt)`, and `draw()` while mapping those callbacks onto the
engine's ECS, scene, input, and render APIs. The precise callback contract must
be prototyped before it is frozen.

## Work

- Inspect LuaLike's workspace `love2d` package as a nearby reference for the
  user's desired loop and project feel. Reuse the familiar authoring concepts
  where they fit, while keeping Node's ECS scenes, components, and renderer
  available behind Lua APIs.
- Decide packaging: Dart executable (`dart pub global activate`), Flutter/Dart
  project-local tool, or both. Verify the chosen method works on supported
  developer platforms.
- Implement `create`, `run`, `build`, `test`, and `doctor` commands. Start with
  `create` and `run`; keep command behavior scriptable for CI.
- Generate a minimal app with a manifest, `main.lua`, assets directory,
  `README.md`, and a small example scene. Avoid copying the full game-center
  application into each new game.
- Add game callbacks and a documented Lua API for lifecycle, input, timing,
  entity/component creation, scene loading, drawing/HUD, assets, and logging.
- Support hot reload of Lua source with clear error reporting and state policy.
- Route optional Dart extensions through a small plugin package/interface; a
  default game must not require users to author Dart files.
- Integrate `lualike_hooks` for Lua bytecode compilation and asset bundling.
  The CLI should surface hook/build errors and support a source/debug mode.
- Make `file_lualike` and `process_lualike` capabilities work through platform
  backends including web; document browser sandbox limits and provide browser
  implementations rather than assuming `dart:io`.
- Produce web and native builds from the same Lua-authored project, including
  Flutter GPU setup for native Flutter Scene builds.
- Add template variants: empty game, 2D/top-down, 2.5D platformer, and 3D scene.
  Keep the first template intentionally tiny and teach by showing conventions.

## Exit criteria

- A new user can create and run the Lua-only starter without editing Dart.
- The starter can load a Lua scene, read input, update ECS state, and draw a HUD.
- Errors show script path and line information in terminal and game window.
- The same project template has documented web and native run/build commands.
- At least one example demonstrates adding an optional Dart engine extension
  without making it part of the default workflow.
