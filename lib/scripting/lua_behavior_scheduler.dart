import 'dart:async';

import '../engine/entity.dart';
import '../game/components.dart';
import 'lua_behavior_runtime.dart';

/// Reusable scheduler for entity-bound Lua behavior VMs.
///
/// Calls are serialized so an asynchronous Lua callback never overlaps its
/// next tick. Time accumulated while a callback runs is delivered on the next
/// dispatch instead of being dropped.
class LuaBehaviorScheduler {
  final Map<Entity, LuaBehaviorRuntime> _behaviors = {};
  bool _fixedBusy = false;
  Future<void>? _fixedTask;
  double _fixedAccumulator = 0;
  final List<LuaSignal> _pendingSignals = [];

  int get length => _behaviors.length;

  Future<void> attach({
    required Entity entity,
    required LuaBehaviorRuntime runtime,
    required String source,
    String? scriptPath,
  }) async {
    await runtime.load(source, scriptPath: scriptPath);
    final previous = _behaviors.remove(entity);
    if (previous != null) {
      await _fixedTask;
      await previous.exit(entity);
    }
    await runtime.ready(entity);
    runtime.engine.world.flush();
    _behaviors[entity] = runtime;
  }

  /// Detaches one behavior after any in-flight tick and invokes its exit hook.
  Future<bool> detach(Entity entity) async {
    final runtime = _behaviors.remove(entity);
    if (runtime == null) return false;
    await _fixedTask;
    await runtime.exit(entity);
    runtime.engine.world.flush();
    return true;
  }

  /// Shuts down every attached behavior. Safe to call repeatedly.
  Future<void> clear() async {
    final behaviors = _behaviors.entries.toList(growable: false);
    _behaviors.clear();
    _fixedAccumulator = 0;
    _pendingSignals.clear();
    await _fixedTask;
    for (final entry in behaviors) {
      await entry.value.exit(entry.key);
    }
    for (final world in {
      for (final entry in behaviors) entry.value.engine.world,
    }) {
      world.flush();
    }
  }

  void emitSignal(LuaSignal signal) => _pendingSignals.add(signal);

  /// Hot-patches a named module in every attached VM that registered it.
  Future<int> replaceModuleSource(String name, String source) async {
    await _fixedTask;
    final runtimes = _behaviors.values
        .where((runtime) => runtime.modulePath(name) != null)
        .toList(growable: false);
    await Future.wait([
      for (final runtime in runtimes) runtime.replaceModuleSource(name, source),
    ]);
    return runtimes.length;
  }

  void fixedUpdate(double deltaSeconds) {
    _fixedAccumulator += deltaSeconds;
    _behaviors.removeWhere((entity, runtime) => !runtime.isEntityAlive(entity));
    if (_fixedBusy || _behaviors.isEmpty) return;
    final delta = _fixedAccumulator;
    _fixedAccumulator = 0;
    final snapshot = _behaviors.entries.toList();
    final worlds = {for (final entry in snapshot) entry.value.engine.world};
    final signals = List<LuaSignal>.of(_pendingSignals);
    _pendingSignals.clear();
    _fixedBusy = true;
    _fixedTask =
        Future.wait([
              for (final entry in snapshot)
                _runBehavior(entry.key, entry.value, signals, delta),
            ])
            .then((_) {
              for (final world in worlds) {
                world.flush();
              }
            })
            .whenComplete(() {
              _fixedBusy = false;
              _fixedTask = null;
            });
    unawaited(_fixedTask);
  }

  Future<void> _runBehavior(
    Entity entity,
    LuaBehaviorRuntime runtime,
    List<LuaSignal> signals,
    double delta,
  ) async {
    for (final signal in signals) {
      await runtime.signalReceived(entity, signal);
    }
    await runtime.fixedUpdate(entity, delta);
  }
}
