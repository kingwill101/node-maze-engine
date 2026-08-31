import '../engine/app.dart';
import '../engine/plugin.dart';
import '../engine/schedule.dart';
import '../engine/system.dart';
import 'lua_behavior_scheduler.dart';

/// Installs entity-bound Lua behaviors into the standard application clocks.
///
/// The scheduler is an ECS resource so hosts and native plugins can attach,
/// detach, hot-patch, and signal behaviors without retaining this plugin.
class LuaBehaviorPlugin implements GamePlugin, CleanableGamePlugin {
  LuaBehaviorPlugin({
    this.scheduler,
    Iterable<String> frameBefore = const <String>{},
    Iterable<String> frameAfter = const <String>{},
    Iterable<String> fixedBefore = const <String>{},
    Iterable<String> fixedAfter = const <String>{},
  }) : frameBefore = Set.unmodifiable(frameBefore),
       frameAfter = Set.unmodifiable(frameAfter),
       fixedBefore = Set.unmodifiable(fixedBefore),
       fixedAfter = Set.unmodifiable(fixedAfter);

  @override
  String get name => 'node.lua_behavior';

  final LuaBehaviorScheduler? scheduler;
  final Set<String> frameBefore;
  final Set<String> frameAfter;
  final Set<String> fixedBefore;
  final Set<String> fixedAfter;

  @override
  void build(GameApp app) {
    final installed = app.context.resources.maybeGet<LuaBehaviorScheduler>();
    if (installed != null &&
        scheduler != null &&
        !identical(installed, scheduler)) {
      throw StateError(
        'LuaBehaviorPlugin received a scheduler different from the installed '
        'LuaBehaviorScheduler resource',
      );
    }
    if (installed == null) {
      app.insertResource(scheduler ?? LuaBehaviorScheduler());
    }
    app
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const _LuaFixedBehaviorSystem(),
        label: 'lua_behavior.fixed',
        before: fixedBefore,
        after: fixedAfter,
        access: const SystemAccess(exclusive: true),
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LuaFrameBehaviorSystem(),
        label: 'lua_behavior.frame',
        before: frameBefore,
        after: frameAfter,
        access: const SystemAccess(exclusive: true),
      );
  }

  @override
  Future<void> cleanup(GameApp app) =>
      app.context.resources.get<LuaBehaviorScheduler>().clear();
}

class _LuaFrameBehaviorSystem implements EngineSystem {
  const _LuaFrameBehaviorSystem();

  @override
  void update(EngineContext context, double deltaSeconds) =>
      context.resources.get<LuaBehaviorScheduler>().update(deltaSeconds);
}

class _LuaFixedBehaviorSystem implements EngineSystem {
  const _LuaFixedBehaviorSystem();

  @override
  void update(EngineContext context, double deltaSeconds) =>
      context.resources.get<LuaBehaviorScheduler>().fixedUpdate(deltaSeconds);
}
