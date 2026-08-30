import 'dart:async';

import 'context.dart';

export 'context.dart';

/// A unit of native ECS work executed by an [EngineSchedule].
abstract interface class EngineSystem {
  void update(EngineContext context, double deltaSeconds);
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
