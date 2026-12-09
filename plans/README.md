# ECS engine roadmap

This directory turns the ECS engine comparison into an ordered work plan. Read
the numbered files in order; later work assumes the contracts and evidence from
earlier plans. Each plan is a proposal until its acceptance checks are met.

## Order

1. [x] [00 — Baseline and capability audit](00-baseline-audit.md)
2. [~] [01 — Opt-in LuaLike Zig runtime](01-lualike-zig-runtime.md)
3. [02 — Lua-first game CLI](02-game-cli.md)
4. [03 — Scheduler and parallel execution](03-scheduling-and-parallelism.md)
5. [04 — Query, data access, and storage](04-query-and-storage.md)
6. [05 — Entity graphs, prefabs, and world data](05-entity-graphs-and-world-data.md)
7. [06 — Runtime authoring and module lifecycle](06-runtime-authoring-and-modules.md)
8. [07 — Simulation services and networking](07-simulation-and-networking.md)
9. [08 — Editor, diagnostics, and testing](08-tooling-and-testing.md)
10. [09 — Production readiness and performance](09-production-readiness.md)

## Comparison set

The normalized comparison uses Bevy ECS, Flecs, Unity Entities, and EnTT.
They represent different scopes: Bevy and Unity provide broader game-engine
workflows; Flecs and EnTT are ECS libraries with different choices about
reflection, runtime authoring, storage, and surrounding services. A capability
in one product does not imply that the same capability belongs in this
engine's core.

## Research references

- [Bevy systems and parameters](https://docs.rs/bevy/latest/bevy/ecs/system/)
- [Bevy scheduling](https://docs.rs/bevy/latest/bevy/ecs/schedule/trait.IntoScheduleConfigs.html)
- [Bevy observers](https://docs.rs/bevy/latest/bevy/ecs/prelude/struct.Observer.html)
- [Flecs queries](https://www.flecs.dev/flecs/Queries.html)
- [Flecs observers](https://www.flecs.dev/flecs/ObserversManual.html)
- [Flecs prefabs](https://www.flecs.dev/flecs/PrefabsManual.html)
- [Flecs Script](https://www.flecs.dev/flecs/FlecsScript.html)
- [Unity Entities jobs](https://docs.unity.cn/Packages/com.unity.entities@1.4/manual/systems-scheduling-jobs.html)
- [Unity baking phases](https://docs.unity.cn/Packages/com.unity.entities@1.4/manual/baking-phases.html)
- [Unity enableable components](https://docs.unity.cn/Packages/com.unity.entities%401.3/manual/components-enableable-use.html)
- [EnTT overview](https://skypjack.github.io/entt/)
- [EnTT views and groups](https://skypjack.github.io/entt/md_docs_2md_2entity.html)
- [LuaLike 0.5.5 package overview and workspace packages](https://pub.dev/packages/lualike/versions/0.5.5)
- [LuaLike Zig/LLVM lowering API](https://pub.dev/documentation/lualike/latest/lualike/LualikeIrToLlvm-class.html)
- [LuaLike engine selection API](https://pub.dev/documentation/lualike/latest/lualike/LuaLike-class.html)
- [LuaLike workspace repository](https://github.com/kingwill101/lualike)

The comparison is about documented capability categories, not a claim that the
engines implement those capabilities at equal depth or with interchangeable
semantics. Recheck upstream documentation before using this roadmap to make a
long-term compatibility promise.
