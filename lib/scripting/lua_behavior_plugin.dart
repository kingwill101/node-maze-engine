import '../engine/app.dart';
import '../engine/component_binding.dart';
import '../engine/entity.dart';
import '../engine/event_binding.dart';
import '../engine/hot_reload.dart';
import '../engine/plugin.dart';
import '../engine/schedule.dart';
import '../engine/system.dart';
import 'lua_behavior_scheduler.dart';
import 'lua_behavior_component.dart';

/// Installs entity-bound Lua behaviors into the standard application clocks.
///
/// The scheduler is an ECS resource so hosts and native plugins can attach,
/// detach, hot-patch, and signal behaviors without retaining this plugin.
class LuaBehaviorPlugin implements GamePlugin, CleanableGamePlugin {
  LuaBehaviorPlugin({
    this.scheduler,
    this.onError,
    Iterable<String> frameBefore = const <String>{},
    Iterable<String> frameAfter = const <String>{},
    Iterable<String> fixedBefore = const <String>{},
    Iterable<String> fixedAfter = const <String>{},
  }) : assert(
         scheduler == null || onError == null,
         'Configure errors on the supplied LuaBehaviorScheduler',
       ),
       frameBefore = Set.unmodifiable(frameBefore),
       frameAfter = Set.unmodifiable(frameAfter),
       fixedBefore = Set.unmodifiable(fixedBefore),
       fixedAfter = Set.unmodifiable(fixedAfter);

  @override
  String get name => 'node.lua_behavior';

  final LuaBehaviorScheduler? scheduler;
  final LuaBehaviorErrorHandler? onError;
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
      app.insertResource(scheduler ?? LuaBehaviorScheduler(onError: onError));
    }
    if (!app.context.resources.contains<LuaBehaviorAttachments>()) {
      app.insertResource(LuaBehaviorAttachments());
    }
    final hotReload = app.context.resources.maybeGet<HotReloadCoordinator>();
    hotReload?.registerMigration('lua.behaviors', (context, targets) async {
      final scriptPaths = <String>{
        for (final target in targets)
          if (target.kind == HotReloadKind.script && target.payload is String)
            target.payload! as String,
      };
      final prefabPaths = <String>{
        for (final target in targets)
          if (target.kind == HotReloadKind.prefab && target.payload is String)
            target.payload! as String,
      };
      final attachments = context.engine.resources
          .get<LuaBehaviorAttachments>();
      final scheduler = context.engine.resources.get<LuaBehaviorScheduler>();
      final prefabRollback = prefabPaths.isEmpty
          ? null
          : await scheduler.reloadPrefabCatalogs(prefabPaths);
      if (scriptPaths.isNotEmpty) {
        await attachments.reloadPaths(context.engine, scriptPaths);
      }
      return () async {
        if (prefabRollback != null) await prefabRollback();
        if (scriptPaths.isNotEmpty) {
          await attachments.reloadPaths(context.engine, scriptPaths);
        }
      };
    });
    app
      ..registerComponent(
        ReflectedNativeComponent<LuaBehaviorScript>(
          name: 'lua_behavior',
          schema: const {
            'fields': {
              'source': {'type': 'string'},
              'asset': {'type': 'string', 'editor': 'asset'},
              'script_path': {'type': 'string'},
              'enabled': {'type': 'boolean', 'default': true},
            },
            'allow_extra': false,
          },
          encoder: (script) => {
            if (script.source != null) 'source': script.source,
            if (script.assetPath != null) 'asset': script.assetPath,
            if (script.scriptPath != null) 'script_path': script.scriptPath,
            'enabled': script.enabled,
          },
          decoder: (raw) {
            final value = raw! as Map<Object?, Object?>;
            final source = value['source'] as String?;
            final asset = value['asset'] as String?;
            if ((source == null) == (asset == null)) {
              throw ArgumentError(
                'lua_behavior requires exactly one of source or asset',
              );
            }
            final scriptPath = value['script_path'] as String?;
            final enabled = value['enabled'] as bool? ?? true;
            return source != null
                ? LuaBehaviorScript.inline(
                    source,
                    scriptPath: scriptPath,
                    enabled: enabled,
                  )
                : LuaBehaviorScript.asset(
                    asset!,
                    scriptPath: scriptPath,
                    enabled: enabled,
                  );
          },
        ),
      )
      ..registerEvent(
        ReflectedNativeEvent<LuaBehaviorFailure>(
          name: 'lua_behavior_failure',
          schema: const {
            'fields': {
              'entity': {'type': 'entity', 'required': true},
              'phase': {
                'type': 'string',
                'one_of': ['load', 'frame', 'fixed', 'shutdown'],
                'required': true,
              },
              'error': {'type': 'string', 'required': true},
              'stack_trace': {'type': 'string', 'required': true},
            },
            'allow_extra': false,
          },
          encoder: (failure) => ReflectedEventValue(
            source: failure.entity.id,
            payload: {
              'entity': failure.entity.id,
              'phase': failure.phase.name,
              'error': failure.error.toString(),
              'stack_trace': failure.stackTrace.toString(),
            },
          ),
          decoder: (raw, source) {
            final value = raw! as Map<Object?, Object?>;
            return LuaBehaviorFailure(
              entity: Entity((value['entity'] as num?)?.toInt() ?? source!),
              phase: LuaBehaviorFailurePhase.values.byName(
                value['phase']! as String,
              ),
              error: StateError(value['error']! as String),
              stackTrace: StackTrace.fromString(
                value['stack_trace']! as String,
              ),
            );
          },
        ),
      )
      ..addSystem(
        ScheduleLabel.first,
        const LuaBehaviorAttachmentSystem(),
        label: 'lua_behavior.attach',
        access: const SystemAccess(exclusive: true),
      )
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
  Future<void> cleanup(GameApp app) async {
    app.context.resources.maybeGet<HotReloadCoordinator>()?.unregisterMigration(
      'lua.behaviors',
    );
    await app.context.resources.get<LuaBehaviorAttachments>().idle;
    await app.context.resources.get<LuaBehaviorScheduler>().clear();
  }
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
