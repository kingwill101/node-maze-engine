# 04 — Runtime authoring and module lifecycle

## Comparison cues

Flecs provides reflected runtime components, a scene/configuration DSL, modules,
and remote tools. Bevy relies on Rust reflection and ecosystem scripting
integrations. Unity's authoring path centers on baking and editor workflows.
Our differentiator is LuaLike as a first-class authoring surface.

## Work

- Coordinate with [01 — Opt-in LuaLike Zig runtime](01-lualike-zig-runtime.md)
  and [02 — Lua-first game CLI](02-game-cli.md); keep engine backend selection
  independent from the game author's Lua API.
- Verify Lua library registration, generated editor annotations, bytecode
  compilation/loading, and host-managed garbage collection as one pipeline.
- Audit how Lua can define components, resources, events, systems, entities,
  prefabs, rendering data, and UI without hand-written Dart adapters.
- Make module/plugin load, reload, dependency resolution, and unload behavior
  observable and reversible, including failure during cleanup.
- Define module capability boundaries and safe access to files, processes,
  networking, and platform services on web and native targets.
- Provide examples and editor completions for the common game-authoring path.

## Exit criteria

- A small game feature can be authored entirely in Lua and discovered through
  the bundled editor metadata.
- Failed module replacement restores a usable prior state.
- Platform differences are explicit and covered by build-level checks.
