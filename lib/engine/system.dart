import 'dart:async';

import 'context.dart';

export 'context.dart';

/// A unit of native ECS work executed by an [EngineSchedule].
abstract interface class EngineSystem {
  void update(EngineContext context, double deltaSeconds);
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
