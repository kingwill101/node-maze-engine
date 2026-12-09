import 'dart:async';
import 'dart:collection';

import '../assets/assets.dart';
import 'app.dart';
import 'context.dart';
import 'plugin.dart';
import 'world.dart';

typedef HotReloadRollback = FutureOr<void> Function();
typedef HotReloadAction = FutureOr<HotReloadRollback?> Function(
  HotReloadContext context,
  Object? payload,
);
typedef HotReloadMigration = FutureOr<HotReloadRollback?> Function(
  HotReloadContext context,
  List<HotReloadTarget> targets,
);

final class CallbackHotReload {
  const CallbackHotReload(this.action);

  final FutureOr<HotReloadRollback?> Function(HotReloadContext context) action;
}

/// Extensible reload categories understood by tooling and diagnostics.
abstract final class HotReloadKind {
  static const asset = 'asset';
  static const scene = 'scene';
  static const prefab = 'prefab';
  static const script = 'script';
  static const material = 'material';
  static const shader = 'shader';
  static const plugin = 'plugin';
  static const systemGraph = 'system_graph';
  static const stateMigration = 'state_migration';
}

/// One node in a dependency-ordered hot-reload plan.
final class HotReloadTarget {
  HotReloadTarget({
    required this.id,
    required this.kind,
    this.payload,
    Iterable<String> after = const <String>[],
  }) : after = Set<String>.unmodifiable(after) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'must not be empty');
    }
    if (kind.trim().isEmpty) {
      throw ArgumentError.value(kind, 'kind', 'must not be empty');
    }
  }

  factory HotReloadTarget.asset(
    String path, {
    String kind = HotReloadKind.asset,
    Iterable<String> after = const <String>[],
  }) => HotReloadTarget(
    id: '$kind:$path',
    kind: kind,
    payload: path,
    after: after,
  );

  factory HotReloadTarget.plugin(
    GamePlugin plugin, {
    PluginUnloadPolicy policy = PluginUnloadPolicy.rejectDependents,
    Iterable<String> after = const <String>[],
  }) => HotReloadTarget(
    id: '${HotReloadKind.plugin}:${plugin.name}',
    kind: HotReloadKind.plugin,
    payload: PluginHotReload(plugin, policy: policy),
    after: after,
  );

  factory HotReloadTarget.callback({
    required String id,
    required String kind,
    required FutureOr<HotReloadRollback?> Function(HotReloadContext context)
    action,
    Iterable<String> after = const <String>[],
  }) => HotReloadTarget(
    id: id,
    kind: kind,
    payload: CallbackHotReload(action),
    after: after,
  );

  final String id;
  final String kind;
  final Object? payload;
  final Set<String> after;
}

final class PluginHotReload {
  const PluginHotReload(
    this.replacement, {
    this.policy = PluginUnloadPolicy.rejectDependents,
  });

  final GamePlugin replacement;
  final PluginUnloadPolicy policy;
}

final class HotReloadContext {
  const HotReloadContext(this.app, this.revision);

  final GameApp app;
  final int revision;

  EngineContext get engine => app.context;
}

enum HotReloadPhase {
  started,
  applying,
  migrating,
  completed,
  rollingBack,
  failed,
}

final class HotReloadEvent {
  const HotReloadEvent({
    required this.revision,
    required this.phase,
    this.target,
    this.error,
  });

  final int revision;
  final HotReloadPhase phase;
  final HotReloadTarget? target;
  final Object? error;
}

final class HotReloadReport {
  const HotReloadReport({
    required this.revision,
    required this.targets,
    required this.elapsed,
  });

  final int revision;
  final List<HotReloadTarget> targets;
  final Duration elapsed;
}

final class HotReloadFailure implements Exception {
  const HotReloadFailure({
    required this.revision,
    required this.cause,
    required this.stackTrace,
    this.rollbackErrors = const <Object>[],
  });

  final int revision;
  final Object cause;
  final StackTrace stackTrace;
  final List<Object> rollbackErrors;

  @override
  String toString() =>
      'Hot reload $revision failed: $cause'
      '${rollbackErrors.isEmpty ? '' : ' (${rollbackErrors.length} rollback errors)'}';
}

/// Coordinates heterogeneous reload work at one flushed ECS boundary.
///
/// Drivers return compensating actions. If any target or migration fails,
/// completed actions unwind in reverse order and the world snapshot is restored.
class HotReloadCoordinator {
  HotReloadCoordinator(this.app, {this.maxHistory = 64}) {
    if (maxHistory < 1) {
      throw ArgumentError.value(maxHistory, 'maxHistory', 'must be positive');
    }
    registerDriver(HotReloadKind.asset, _reloadAsset);
    registerDriver(HotReloadKind.scene, _reloadAsset);
    registerDriver(HotReloadKind.prefab, _reloadAsset);
    registerDriver(HotReloadKind.script, _reloadAsset);
    registerDriver(HotReloadKind.material, _reloadAsset);
    registerDriver(HotReloadKind.shader, _reloadAsset);
    registerDriver(HotReloadKind.plugin, _reloadPlugin);
    registerDriver(HotReloadKind.systemGraph, _reloadCallback);
    registerDriver(HotReloadKind.stateMigration, _reloadCallback);
  }

  final GameApp app;
  final int maxHistory;
  final Map<String, HotReloadAction> _drivers = {};
  final LinkedHashMap<String, HotReloadMigration> _migrations = LinkedHashMap();
  final List<HotReloadReport> _history = [];
  bool _reloading = false;
  int _revision = 0;
  int _failures = 0;
  HotReloadFailure? _lastFailure;

  bool get isReloading => _reloading;
  int get revision => _revision;
  List<HotReloadReport> get history => List.unmodifiable(_history);
  HotReloadFailure? get lastFailure => _lastFailure;
  HotReloadDiagnostics get diagnostics => HotReloadDiagnostics(
    revision: _revision,
    reloading: _reloading,
    completed: _history.length,
    failures: _failures,
    lastFailure: _lastFailure,
  );
  Set<String> get supportedKinds => Set.unmodifiable(_drivers.keys);

  void registerDriver(String kind, HotReloadAction driver) {
    if (kind.trim().isEmpty) {
      throw ArgumentError.value(kind, 'kind', 'must not be empty');
    }
    _drivers[kind] = driver;
  }

  bool unregisterDriver(String kind) => _drivers.remove(kind) != null;

  void registerMigration(String id, HotReloadMigration migration) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'must not be empty');
    }
    if (_migrations.containsKey(id)) {
      throw StateError('Hot-reload migration $id is already registered');
    }
    _migrations[id] = migration;
  }

  bool unregisterMigration(String id) => _migrations.remove(id) != null;

  Future<HotReloadReport> reload(
    Iterable<HotReloadTarget> targets, {
    WorldSnapshotCloner? cloneComponent,
  }) async {
    if (_reloading) throw StateError('A hot reload is already running');
    if (app.isDisposed) {
      throw StateError('Cannot reload a disposed application');
    }
    final plan = _plan(targets);
    final handlers = <String, HotReloadAction>{
      for (final target in plan)
        target.id:
            _drivers[target.kind] ??
            (throw StateError('No hot-reload driver for ${target.kind}')),
    };
    final revision = ++_revision;
    final context = HotReloadContext(app, revision);
    final snapshot = app.context.world.captureSnapshot(
      cloneComponent: cloneComponent,
    );
    final usesAssets = plan.any(
      (target) => const {
        HotReloadKind.asset,
        HotReloadKind.scene,
        HotReloadKind.prefab,
        HotReloadKind.script,
        HotReloadKind.material,
        HotReloadKind.shader,
      }.contains(target.kind),
    );
    final assetTransaction = usesAssets
        ? app.context.resources
              .maybeGet<AssetServer>()
              ?.beginReloadTransaction()
        : null;
    final rollbacks = <HotReloadRollback>[];
    final stopwatch = Stopwatch()..start();
    _reloading = true;
    app.context.events.emit(
      HotReloadEvent(revision: revision, phase: HotReloadPhase.started),
    );
    try {
      for (final target in plan) {
        app.context.events.emit(
          HotReloadEvent(
            revision: revision,
            phase: HotReloadPhase.applying,
            target: target,
          ),
        );
        final rollback = await handlers[target.id]!(context, target.payload);
        if (rollback != null) rollbacks.add(rollback);
      }
      app.context.world.componentRegistry.validate();
      app.context.world.runtimeComponentRegistry.validate();
      for (final label in app.schedules.labels) {
        app.schedules.get(label).compile();
      }
      for (final migration in _migrations.values) {
        app.context.events.emit(
          HotReloadEvent(revision: revision, phase: HotReloadPhase.migrating),
        );
        final rollback = await migration(context, plan);
        if (rollback != null) rollbacks.add(rollback);
      }
      await assetTransaction?.commit();
      stopwatch.stop();
      final report = HotReloadReport(
        revision: revision,
        targets: List.unmodifiable(plan),
        elapsed: stopwatch.elapsed,
      );
      _history.add(report);
      if (_history.length > maxHistory) {
        _history.removeRange(0, _history.length - maxHistory);
      }
      app.context.events.emit(
        HotReloadEvent(revision: revision, phase: HotReloadPhase.completed),
      );
      return report;
    } catch (error, stackTrace) {
      app.context.events.emit(
        HotReloadEvent(
          revision: revision,
          phase: HotReloadPhase.rollingBack,
          error: error,
        ),
      );
      final rollbackErrors = <Object>[];
      if (assetTransaction != null && !assetTransaction.isFinished) {
        try {
          await assetTransaction.rollback();
        } catch (rollbackError) {
          rollbackErrors.add(rollbackError);
        }
      }
      try {
        app.context.world.restoreSnapshot(snapshot);
      } catch (rollbackError) {
        rollbackErrors.add(rollbackError);
      }
      for (final rollback in rollbacks.reversed) {
        try {
          await rollback();
        } catch (rollbackError) {
          rollbackErrors.add(rollbackError);
        }
      }
      final failure = HotReloadFailure(
        revision: revision,
        cause: error,
        stackTrace: stackTrace,
        rollbackErrors: List.unmodifiable(rollbackErrors),
      );
      _failures++;
      _lastFailure = failure;
      app.context.events.emit(
        HotReloadEvent(
          revision: revision,
          phase: HotReloadPhase.failed,
          error: failure,
        ),
      );
      throw failure;
    } finally {
      _reloading = false;
    }
  }

  List<HotReloadTarget> _plan(Iterable<HotReloadTarget> targets) {
    final byId = <String, HotReloadTarget>{};
    for (final target in targets) {
      if (byId.containsKey(target.id)) {
        throw StateError('Duplicate hot-reload target ${target.id}');
      }
      byId[target.id] = target;
    }
    for (final target in byId.values) {
      final missing = target.after.difference(byId.keys.toSet());
      if (missing.isNotEmpty) {
        throw StateError(
          'Hot-reload target ${target.id} depends on unknown ${missing.join(', ')}',
        );
      }
    }
    final result = <HotReloadTarget>[];
    final visiting = <String>{};
    final complete = <String>{};
    void visit(String id) {
      if (complete.contains(id)) return;
      if (!visiting.add(id)) {
        throw StateError('Hot-reload plan contains a cycle at $id');
      }
      final target = byId[id]!;
      final dependencies = target.after.toList()..sort();
      for (final dependency in dependencies) {
        visit(dependency);
      }
      visiting.remove(id);
      complete.add(id);
      result.add(target);
    }

    for (final id in byId.keys) {
      visit(id);
    }
    return result;
  }

  Future<HotReloadRollback?> _reloadAsset(
    HotReloadContext context,
    Object? payload,
  ) async {
    if (payload is CallbackHotReload) return payload.action(context);
    if (payload is! String) {
      throw ArgumentError('Asset reload payload must be a path');
    }
    await context.engine.resources.get<AssetServer>().reloadPath(payload);
    return null;
  }

  Future<HotReloadRollback?> _reloadCallback(
    HotReloadContext context,
    Object? payload,
  ) async {
    if (payload is! CallbackHotReload) {
      throw ArgumentError('Callback reload payload must be CallbackHotReload');
    }
    return payload.action(context);
  }

  Future<HotReloadRollback?> _reloadPlugin(
    HotReloadContext context,
    Object? payload,
  ) async {
    if (payload is! PluginHotReload) {
      throw ArgumentError('Plugin reload payload must be PluginHotReload');
    }
    final previous = app.plugin(payload.replacement.name);
    await app.reloadPlugin(payload.replacement, policy: payload.policy);
    return () async {
      if (previous == null) {
        if (app.plugins.contains(payload.replacement.name)) {
          await app.unloadPlugin(
            payload.replacement.name,
            policy: PluginUnloadPolicy.cascade,
          );
        }
      } else {
        await app.reloadPlugin(previous, policy: PluginUnloadPolicy.cascade);
      }
    };
  }
}

final class HotReloadDiagnostics {
  const HotReloadDiagnostics({
    required this.revision,
    required this.reloading,
    required this.completed,
    required this.failures,
    required this.lastFailure,
  });

  final int revision;
  final bool reloading;
  final int completed;
  final int failures;
  final HotReloadFailure? lastFailure;
}

/// Installs the shared hot-reload coordinator after the asset server.
class HotReloadPlugin implements DependentGamePlugin {
  const HotReloadPlugin();

  @override
  String get name => 'node.hot_reload';

  @override
  Iterable<GamePlugin> get dependencies => const [AssetPlugin()];

  @override
  void build(GameApp app) {
    app.insertResource(HotReloadCoordinator(app));
  }
}
