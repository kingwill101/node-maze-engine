# Scrapwake

A standalone Lua-first coastal combat game. Operation Breakwater sends an
armed salvage craft into a blockaded shipbreaking yard. Fight attack boats and
gun launches, recover wreckage, refit, and defeat the armored patrol leader.
The setting is grounded industrial fiction; combat is deliberately arcade-like.

## Play

```sh
cd games/scrapwake
flutter pub get
flutter run -d macos --enable-flutter-gpu
# Web: flutter run -d chrome
```

- WASD / arrow keys: move relative to the screen.
- Hold Space: fire paired cannon rounds at the nearest enemy vessel.
- E: fire a limited heavy rocket; hits damage enemies within a 3-unit radius.
  Each contact resupplies one rocket, up to five. Rockets have a 0.5s cooldown.
- Shift: dash; grants brief protection and recharges in 2.2 seconds.
- Enter: assemble your rig, then launch the next wave from the dock.
- Dock upgrades: 1 buys cannon damage (6 scrap), 2 repairs 3 hull (4 scrap),
  3 extends the pickup magnet (5 scrap).
- Escape: pause. R: restart the contract.

Rust-colored attack boats close aggressively; sand-colored gun launches fire
three-round fans. The fifth contact brings an armored patrol leader with
seven-round volleys and a faster second phase below half armor. Recover gold
scrap before launching another contact. Clear contact five to win; lose all
hull to fail. Boat destruction earns 100 points; the leader earns 5,000.

This is a developing vertical slice, not a finished release. Water, freight
quays, cranes and articulated boat silhouettes use procedural blockout meshes.
Impact flashes, expanding explosions and a boss armor HUD are implemented.
Audio, gamepad/touch support, persistent unlocks, authored multi-mission
campaign content, production art and release-performance validation remain.

## Lua owns the game

`assets/scrapwake.lua` declares four feature plugins and a root game plugin:
input, arena, progression, and combat are composed through `App.add_plugin`
dependencies. The script declares its ECS component, builds the scene and
camera, and registers ordered startup/fixed-update systems. It owns movement,
auto-aim, twin cannon, area-damage rockets, enemy firing patterns, boss phases,
collisions, salvage, upgrades, waves,
victory, defeat, and restart. No Dart gameplay systems are registered.

`lib/session.dart` is the platform simulation host: load Lua, supply input,
advance the app, await `LuaBehaviorScheduler.idle`, propagate transforms, and
extract the settled scene. Fixed steps are 1/60 second. Wall-time debt is capped
at 250ms after stalls, so overload slows simulation instead of creating an
unbounded queue or merging simulation steps.

`lib/main.dart` draws the Flutter HUD from the Lua-owned `scrapwake` resource
and sends button input. Upgrade buttons inject the same physical key bindings
as keyboard input; Dart never applies the upgrade itself.

## Validate

```sh
flutter analyze
flutter test
flutter build web
```

The engine scheduler's delayed-callback tests are in the repository root at
`test/lua_behavior_scheduler_test.dart`.

Game tests exercise plugin installation, movement, firing, dash, scheduled enemy
spawning, rocket splash/ammunition, boss spawning/volleys, and controlled combat fixtures for salvage, upgrades, defeat, restart,
and the wave-five victory transition. They do not constitute a full five-wave
playthrough or a live rendering/performance check.
