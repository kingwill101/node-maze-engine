import 'dart:async';

import 'context.dart';

export 'context.dart';

/// A unit of native ECS work executed by an [EngineSchedule].
abstract interface class EngineSystem {
  void update(EngineContext context, double deltaSeconds);
}

/// A system whose pure worker phase may execute concurrently in an isolate.
///
/// [prepare] snapshots all ECS input on the main isolate. [execute] must only
/// use that sendable snapshot and return a sendable result. [apply] merges the
/// result into the live world at a deterministic schedule boundary.
abstract class ParallelEngineSystem implements EngineSystem {
  const ParallelEngineSystem();

  Object? prepare(EngineContext context, double deltaSeconds);
  FutureOr<Object?> execute(Object? input);
  void apply(EngineContext context, Object? output);

  /// Disable only for cooperative web work or deliberately async I/O work.
  bool get useIsolate => true;

  @override
  void update(EngineContext context, double deltaSeconds) {
    throw StateError(
      'ParallelEngineSystem requires runParallel/updateParallel execution',
    );
  }
}

typedef ParallelPrepare<I> = I Function(
  EngineContext context,
  double deltaSeconds,
);
typedef ParallelExecute<I, O> = FutureOr<O> Function(I input);
typedef ParallelApply<O> = void Function(EngineContext context, O output);

/// Typed functional adapter for worker-safe parallel systems.
final class WorkerSystem<I, O> extends ParallelEngineSystem {
  const WorkerSystem({
    required ParallelPrepare<I> prepare,
    required ParallelExecute<I, O> execute,
    required ParallelApply<O> apply,
    bool isolate = true,
  }) : this._(prepare, execute, apply, isolate);

  const WorkerSystem._(
    this._prepare,
    this._execute,
    this._apply,
    this._isolate,
  );

  final ParallelPrepare<I> _prepare;
  final ParallelExecute<I, O> _execute;
  final ParallelApply<O> _apply;
  final bool _isolate;

  @override
  bool get useIsolate => _isolate;

  @override
  I prepare(EngineContext context, double deltaSeconds) =>
      _prepare(context, deltaSeconds);

  @override
  FutureOr<O> execute(Object? input) => _execute(input as I);

  @override
  void apply(EngineContext context, Object? output) =>
      _apply(context, output as O);
}

/// Explicit schedule synchronization point for queued structural mutations.
///
/// Systems ordered after this marker observe commands emitted by systems
/// ordered before it. Register through `GameApp.addApplyDeferred` so schedule
/// access diagnostics treat the synchronization point as exclusive.
final class ApplyDeferredSystem implements EngineSystem {
  const ApplyDeferredSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    context.world.flush();
  }
}

enum SystemErrorDirective { propagate, continueSchedule }

/// Failure details supplied to a system-specific recovery boundary.
class SystemFailure {
  const SystemFailure({
    required this.context,
    required this.system,
    required this.name,
    required this.deltaSeconds,
    required this.error,
    required this.stackTrace,
  });

  final EngineContext context;
  final EngineSystem system;
  final String name;
  final double deltaSeconds;
  final Object error;
  final StackTrace stackTrace;
}

typedef SystemErrorHandler = SystemErrorDirective Function(
  SystemFailure failure,
);

/// World-level fallback used when a system has no registration-specific
/// [SystemErrorHandler].
class FallbackSystemErrorHandler {
  const FallbackSystemErrorHandler(this.handler);

  final SystemErrorHandler handler;
}

abstract final class SystemErrorHandlers {
  static SystemErrorDirective propagate(SystemFailure failure) =>
      SystemErrorDirective.propagate;

  static SystemErrorDirective continueSchedule(SystemFailure failure) =>
      SystemErrorDirective.continueSchedule;
}

typedef LocalSystemInitializer<T> = T Function();
typedef LocalSystemUpdater<T> = void Function(
  EngineContext context,
  double deltaSeconds,
  T local,
);
typedef LocalSystemDisposer<T> = FutureOr<void> Function(T local);

/// A native ECS system with state owned by each schedule registration.
///
/// Registering the same [LocalSystem] in two schedules creates two independent
/// local values. This is useful for caches, timers, readers, and incremental
/// cursors which belong to a system rather than to the world as a resource.
final class LocalSystem<T> implements EngineSystem {
  factory LocalSystem({
    required LocalSystemInitializer<T> create,
    required LocalSystemUpdater<T> update,
    LocalSystemDisposer<T>? dispose,
  }) => LocalSystem<T>._(create, update, dispose);

  const LocalSystem._(this._create, this._update, this._dispose);

  final LocalSystemInitializer<T> _create;
  final LocalSystemUpdater<T> _update;
  final LocalSystemDisposer<T>? _dispose;

  @override
  void update(EngineContext context, double deltaSeconds) {
    throw StateError('LocalSystem must be executed by an EngineSchedule');
  }

  Object? createLocalState() => _create();

  void updateWithLocal(
    EngineContext context,
    double deltaSeconds,
    Object? local,
  ) => _update(context, deltaSeconds, local as T);

  FutureOr<void> disposeLocal(Object? local) => _dispose?.call(local as T);
}
