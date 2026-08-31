import 'dart:async';

import '../engine/entity.dart';
import '../game/components.dart';
import 'lua_behavior_runtime.dart';

enum LuaBehaviorFailurePhase { load, frame, fixed, shutdown }

enum LuaBehaviorErrorDirective { detachBehavior, continueBehavior, propagate }

/// One failed asynchronous Lua behavior dispatch.
class LuaBehaviorFailure {
  const LuaBehaviorFailure({
    required this.entity,
    required this.phase,
    required this.error,
    required this.stackTrace,
  });

  final Entity entity;
  final LuaBehaviorFailurePhase phase;
  final Object error;
  final StackTrace stackTrace;
}

typedef LuaBehaviorErrorHandler = LuaBehaviorErrorDirective Function(
  LuaBehaviorFailure failure,
);

abstract final class LuaBehaviorErrorHandlers {
  static LuaBehaviorErrorDirective detach(LuaBehaviorFailure failure) =>
      LuaBehaviorErrorDirective.detachBehavior;

  static LuaBehaviorErrorDirective continueBehavior(
    LuaBehaviorFailure failure,
  ) => LuaBehaviorErrorDirective.continueBehavior;

  static LuaBehaviorErrorDirective propagate(LuaBehaviorFailure failure) =>
      LuaBehaviorErrorDirective.propagate;
}

/// Immutable measurements for one Lua behavior clock.
class LuaBehaviorClockDiagnostics {
  const LuaBehaviorClockDiagnostics({
    required this.requests,
    required this.coalescedRequests,
    required this.batches,
    required this.failures,
    required this.submittedSeconds,
    required this.dispatchedSeconds,
    required this.lastBatch,
    required this.totalBatch,
    required this.maxBatch,
  });

  final int requests;
  final int coalescedRequests;
  final int batches;
  final int failures;
  final double submittedSeconds;
  final double dispatchedSeconds;
  final Duration lastBatch;
  final Duration totalBatch;
  final Duration maxBatch;
}

/// Point-in-time state of the shared Lua behavior dispatcher.
class LuaBehaviorSchedulerDiagnostics {
  const LuaBehaviorSchedulerDiagnostics({
    required this.behaviors,
    required this.busy,
    required this.pendingBatches,
    required this.frame,
    required this.fixed,
  });

  final int behaviors;
  final bool busy;
  final int pendingBatches;
  final LuaBehaviorClockDiagnostics frame;
  final LuaBehaviorClockDiagnostics fixed;
}

/// Reusable scheduler for entity-bound Lua behavior VMs.
///
/// Calls are serialized so an asynchronous Lua callback never overlaps its
/// next tick. Time accumulated while a callback runs is delivered on the next
/// dispatch instead of being dropped.
class LuaBehaviorScheduler {
  LuaBehaviorScheduler({LuaBehaviorErrorHandler? onError})
    : _onError = onError ?? LuaBehaviorErrorHandlers.detach;

  final LuaBehaviorErrorHandler _onError;
  final Map<Entity, LuaBehaviorRuntime> _behaviors = {};
  bool _busy = false;
  Future<void>? _drainTask;
  final List<_LuaTickKind> _pendingTicks = [];
  final Set<_LuaTickKind> _queuedTicks = {};
  double _frameAccumulator = 0;
  double _fixedAccumulator = 0;
  final List<LuaSignal> _pendingSignals = [];
  final _LuaClockMetrics _frameMetrics = _LuaClockMetrics();
  final _LuaClockMetrics _fixedMetrics = _LuaClockMetrics();

  int get length => _behaviors.length;

  bool contains(Entity entity) => _behaviors.containsKey(entity);

  /// Completes after every frame/fixed callback currently queued has flushed.
  Future<void> get idle => _drainTask ?? Future<void>.value();

  LuaBehaviorSchedulerDiagnostics get diagnostics =>
      LuaBehaviorSchedulerDiagnostics(
        behaviors: _behaviors.length,
        busy: _busy,
        pendingBatches: _pendingTicks.length,
        frame: _frameMetrics.snapshot(),
        fixed: _fixedMetrics.snapshot(),
      );

  /// Clears retained measurements without disturbing attached behaviors.
  void clearDiagnostics() {
    _frameMetrics.clear();
    _fixedMetrics.clear();
  }

  Future<void> attach({
    required Entity entity,
    required LuaBehaviorRuntime runtime,
    required String source,
    String? scriptPath,
  }) async {
    await runtime.load(source, scriptPath: scriptPath);
    final previous = _behaviors.remove(entity);
    if (previous != null) {
      await idle;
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
    await idle;
    await runtime.exit(entity);
    runtime.engine.world.flush();
    return true;
  }

  /// Shuts down every attached behavior. Safe to call repeatedly.
  Future<void> clear() async {
    final behaviors = _behaviors.entries.toList(growable: false);
    _behaviors.clear();
    _frameAccumulator = 0;
    _fixedAccumulator = 0;
    _pendingTicks.clear();
    _queuedTicks.clear();
    _pendingSignals.clear();
    await idle;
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
    await idle;
    final runtimes = _behaviors.values
        .where((runtime) => runtime.modulePath(name) != null)
        .toList(growable: false);
    await Future.wait([
      for (final runtime in runtimes) runtime.replaceModuleSource(name, source),
    ]);
    return runtimes.length;
  }

  /// Queues a variable-rate frame callback for every attached behavior.
  void update(double deltaSeconds) =>
      _enqueue(_LuaTickKind.frame, deltaSeconds);

  /// Queues a deterministic fixed-rate callback for every attached behavior.
  void fixedUpdate(double deltaSeconds) =>
      _enqueue(_LuaTickKind.fixed, deltaSeconds);

  void _enqueue(_LuaTickKind kind, double deltaSeconds) {
    _behaviors.removeWhere((entity, runtime) => !runtime.isEntityAlive(entity));
    if (_behaviors.isEmpty) return;
    final metrics = _metrics(kind);
    metrics.requests++;
    metrics.submittedSeconds += deltaSeconds;
    if (kind == _LuaTickKind.frame) {
      _frameAccumulator += deltaSeconds;
    } else {
      _fixedAccumulator += deltaSeconds;
    }
    if (_queuedTicks.add(kind)) {
      _pendingTicks.add(kind);
    } else {
      metrics.coalescedRequests++;
    }
    _startDrain();
  }

  void _startDrain() {
    if (_busy || _pendingTicks.isEmpty) return;
    _busy = true;
    final task = _drain();
    _drainTask = task.whenComplete(() {
      _busy = false;
      _drainTask = null;
      if (_pendingTicks.isNotEmpty) _startDrain();
    });
    unawaited(_drainTask);
  }

  Future<void> _drain() async {
    while (_pendingTicks.isNotEmpty) {
      final kind = _pendingTicks.removeAt(0);
      _queuedTicks.remove(kind);
      final delta = switch (kind) {
        _LuaTickKind.frame => _takeFrameDelta(),
        _LuaTickKind.fixed => _takeFixedDelta(),
      };
      final metrics = _metrics(kind)..dispatchedSeconds += delta;
      final snapshot = _behaviors.entries.toList(growable: false);
      final worlds = {for (final entry in snapshot) entry.value.engine.world};
      final signals = List<LuaSignal>.of(_pendingSignals);
      _pendingSignals.clear();
      final stopwatch = Stopwatch()..start();
      try {
        await Future.wait([
          for (final entry in snapshot)
            _runBehaviorGuarded(
              entry.key,
              entry.value,
              signals,
              delta,
              kind,
              metrics,
            ),
        ]);
        for (final world in worlds) {
          world.flush();
        }
      } finally {
        stopwatch.stop();
        metrics.recordBatch(stopwatch.elapsed);
      }
    }
  }

  double _takeFrameDelta() {
    final delta = _frameAccumulator;
    _frameAccumulator = 0;
    return delta;
  }

  double _takeFixedDelta() {
    final delta = _fixedAccumulator;
    _fixedAccumulator = 0;
    return delta;
  }

  _LuaClockMetrics _metrics(_LuaTickKind kind) => switch (kind) {
    _LuaTickKind.frame => _frameMetrics,
    _LuaTickKind.fixed => _fixedMetrics,
  };

  Future<void> _runBehavior(
    Entity entity,
    LuaBehaviorRuntime runtime,
    List<LuaSignal> signals,
    double delta,
    _LuaTickKind kind,
  ) async {
    for (final signal in signals) {
      await runtime.signalReceived(entity, signal);
    }
    switch (kind) {
      case _LuaTickKind.frame:
        await runtime.update(entity, delta);
        return;
      case _LuaTickKind.fixed:
        await runtime.fixedUpdate(entity, delta);
        return;
    }
  }

  Future<void> _runBehaviorGuarded(
    Entity entity,
    LuaBehaviorRuntime runtime,
    List<LuaSignal> signals,
    double delta,
    _LuaTickKind kind,
    _LuaClockMetrics metrics,
  ) async {
    try {
      await _runBehavior(entity, runtime, signals, delta, kind);
    } catch (error, stackTrace) {
      metrics.failures++;
      final failure = LuaBehaviorFailure(
        entity: entity,
        phase: kind == _LuaTickKind.frame
            ? LuaBehaviorFailurePhase.frame
            : LuaBehaviorFailurePhase.fixed,
        error: error,
        stackTrace: stackTrace,
      );
      runtime.engine.events.emitTo(entity, failure);
      switch (_onError(failure)) {
        case LuaBehaviorErrorDirective.continueBehavior:
          return;
        case LuaBehaviorErrorDirective.propagate:
          Error.throwWithStackTrace(error, stackTrace);
        case LuaBehaviorErrorDirective.detachBehavior:
          if (identical(_behaviors[entity], runtime)) {
            _behaviors.remove(entity);
          }
          try {
            await runtime.exit(entity);
            runtime.engine.world.flush();
          } catch (shutdownError, shutdownStackTrace) {
            metrics.failures++;
            runtime.engine.events.emitTo(
              entity,
              LuaBehaviorFailure(
                entity: entity,
                phase: LuaBehaviorFailurePhase.shutdown,
                error: shutdownError,
                stackTrace: shutdownStackTrace,
              ),
            );
          }
      }
    }
  }
}

enum _LuaTickKind { frame, fixed }

class _LuaClockMetrics {
  int requests = 0;
  int coalescedRequests = 0;
  int batches = 0;
  int failures = 0;
  double submittedSeconds = 0;
  double dispatchedSeconds = 0;
  Duration lastBatch = Duration.zero;
  Duration totalBatch = Duration.zero;
  Duration maxBatch = Duration.zero;

  void recordBatch(Duration elapsed) {
    batches++;
    lastBatch = elapsed;
    totalBatch += elapsed;
    if (elapsed > maxBatch) maxBatch = elapsed;
  }

  LuaBehaviorClockDiagnostics snapshot() => LuaBehaviorClockDiagnostics(
    requests: requests,
    coalescedRequests: coalescedRequests,
    batches: batches,
    failures: failures,
    submittedSeconds: submittedSeconds,
    dispatchedSeconds: dispatchedSeconds,
    lastBatch: lastBatch,
    totalBatch: totalBatch,
    maxBatch: maxBatch,
  );

  void clear() {
    requests = 0;
    coalescedRequests = 0;
    batches = 0;
    failures = 0;
    submittedSeconds = 0;
    dispatchedSeconds = 0;
    lastBatch = Duration.zero;
    totalBatch = Duration.zero;
    maxBatch = Duration.zero;
  }
}
