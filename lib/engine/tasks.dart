import 'dart:async';
import 'dart:collection';

import 'app.dart';
import 'entity.dart';
import 'plugin.dart';
import 'resources.dart';
import 'schedule.dart';
import 'system.dart';
import 'task_executor.dart';

enum EcsTaskStatus {
  queued,
  running,
  awaitingApply,
  succeeded,
  failed,
  cancelled,
}

class EcsTaskCancelledException implements Exception {
  const EcsTaskCancelledException(this.id, this.label, this.reason);

  final int id;
  final String label;
  final String reason;

  @override
  String toString() => 'ECS task $id ($label) cancelled: $reason';
}

class EcsTaskCompleted {
  const EcsTaskCompleted(this.id, this.label);

  final int id;
  final String label;
}

class EcsTaskFailed {
  const EcsTaskFailed(this.id, this.label, this.error, this.stackTrace);

  final int id;
  final String label;
  final Object error;
  final StackTrace stackTrace;
}

class EcsTaskCancelled {
  const EcsTaskCancelled(this.id, this.label, this.reason);

  final int id;
  final String label;
  final String reason;
}

class EcsTaskCancellationToken {
  bool _cancelled = false;
  String? _reason;

  bool get isCancelled => _cancelled;
  String? get reason => _reason;

  void throwIfCancelled() {
    if (_cancelled) throw StateError('Task cancelled: $_reason');
  }

  void _cancel(String reason) {
    _cancelled = true;
    _reason = reason;
  }
}

class EcsTaskHandle<T> {
  const EcsTaskHandle._(this._pool, this._entry);

  final EcsTaskPool _pool;
  final _EcsTaskEntry _entry;

  int get id => _entry.id;
  String get label => _entry.label;
  EcsTaskStatus get status => _entry.status;
  bool get isTerminal => _entry.isTerminal;
  Future<T> get result => _entry.completer.future.then((value) => value as T);

  bool cancel([String reason = 'cancelled by owner']) =>
      _pool.cancel(id, reason: reason);
}

class EcsTaskScope implements DisposableResource {
  EcsTaskScope._(this._pool, this.id, this.label, this.entity);

  final EcsTaskPool _pool;
  final int id;
  final String label;
  final Entity? entity;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  int cancel([String reason = 'scope cancelled']) {
    if (_cancelled) return 0;
    _cancelled = true;
    return _pool._cancelScope(this, reason);
  }

  @override
  void dispose() => cancel('scope disposed');
}

class EcsTaskInfo {
  const EcsTaskInfo({
    required this.id,
    required this.label,
    required this.status,
    required this.scopeId,
    required this.entity,
    required this.isolate,
    required this.error,
  });

  final int id;
  final String label;
  final EcsTaskStatus status;
  final int? scopeId;
  final Entity? entity;
  final bool isolate;
  final Object? error;
}

class EcsTaskPoolDiagnostics {
  const EcsTaskPoolDiagnostics({
    required this.queued,
    required this.running,
    required this.awaitingApply,
    required this.succeeded,
    required this.failed,
    required this.cancelled,
  });

  final int queued;
  final int running;
  final int awaitingApply;
  final int succeeded;
  final int failed;
  final int cancelled;
}

typedef EcsTaskWork<T> = FutureOr<T> Function(EcsTaskCancellationToken token);
typedef EcsTaskApply<T> = void Function(EngineContext context, T result);

/// Bounded async work queue whose results cross into ECS state only in [poll].
class EcsTaskPool implements DisposableResource {
  EcsTaskPool(
    this.context, {
    this.maxConcurrent = 4,
    this.maxRetainedCompleted = 256,
  }) {
    if (maxConcurrent <= 0) {
      throw ArgumentError.value(maxConcurrent, 'maxConcurrent');
    }
    if (maxRetainedCompleted < 0) {
      throw ArgumentError.value(maxRetainedCompleted, 'maxRetainedCompleted');
    }
  }

  final EngineContext context;
  final int maxConcurrent;
  final int maxRetainedCompleted;
  final Queue<_EcsTaskEntry> _queued = Queue();
  final Queue<_TaskCompletion> _completions = Queue();
  final LinkedHashMap<int, _EcsTaskEntry> _tasks = LinkedHashMap();
  final Map<int, EcsTaskScope> _scopes = {};
  int _nextTaskId = 1;
  int _nextScopeId = 1;
  int _running = 0;
  bool _disposed = false;

  bool get isDisposed => _disposed;
  bool get supportsIsolates => supportsTaskIsolates;

  List<EcsTaskInfo> get tasks => List.unmodifiable(
    _tasks.values.map(
      (entry) => EcsTaskInfo(
        id: entry.id,
        label: entry.label,
        status: entry.status,
        scopeId: entry.scope?.id,
        entity: entry.scope?.entity,
        isolate: entry.isolate,
        error: entry.error,
      ),
    ),
  );

  EcsTaskPoolDiagnostics get diagnostics {
    int count(EcsTaskStatus status) =>
        _tasks.values.where((entry) => entry.status == status).length;
    return EcsTaskPoolDiagnostics(
      queued: count(EcsTaskStatus.queued),
      running: count(EcsTaskStatus.running),
      awaitingApply: count(EcsTaskStatus.awaitingApply),
      succeeded: count(EcsTaskStatus.succeeded),
      failed: count(EcsTaskStatus.failed),
      cancelled: count(EcsTaskStatus.cancelled),
    );
  }

  EcsTaskScope createScope(String label, {Entity? entity}) {
    _ensureAlive();
    if (label.trim().isEmpty) throw ArgumentError.value(label, 'label');
    if (entity != null && !context.world.isAlive(entity)) {
      throw StateError('Cannot scope tasks to dead entity $entity');
    }
    final scope = EcsTaskScope._(this, _nextScopeId++, label, entity);
    _scopes[scope.id] = scope;
    return scope;
  }

  EcsTaskHandle<T> spawn<T>(
    String label,
    EcsTaskWork<T> work, {
    EcsTaskScope? scope,
    EcsTaskApply<T>? apply,
  }) => _spawn(
    label,
    (token) => work(token),
    scope: scope,
    apply: apply == null
        ? null
        : (context, value) => apply(context, value as T),
    isolate: false,
  );

  /// Runs sendable work in a Dart isolate where supported, and cooperatively
  /// on platforms such as web which do not provide isolates.
  EcsTaskHandle<T> spawnIsolate<T>(
    String label,
    FutureOr<T> Function() work, {
    EcsTaskScope? scope,
    EcsTaskApply<T>? apply,
  }) => _spawn(
    label,
    (_) => runTaskIsolated(work),
    scope: scope,
    apply: apply == null
        ? null
        : (context, value) => apply(context, value as T),
    isolate: true,
  );

  /// Tracks an existing future, including typed AssetServer wait operations.
  EcsTaskHandle<T> track<T>(
    String label,
    Future<T> future, {
    EcsTaskScope? scope,
    EcsTaskApply<T>? apply,
  }) => spawn(label, (_) => future, scope: scope, apply: apply);

  EcsTaskHandle<T> _spawn<T>(
    String label,
    FutureOr<Object?> Function(EcsTaskCancellationToken) work, {
    required EcsTaskScope? scope,
    required void Function(EngineContext, Object?)? apply,
    required bool isolate,
  }) {
    _ensureAlive();
    if (label.trim().isEmpty) throw ArgumentError.value(label, 'label');
    if (scope != null) {
      if (!identical(scope._pool, this)) {
        throw StateError('Task scope belongs to another pool');
      }
      if (scope.isCancelled) throw StateError('Task scope is cancelled');
    }
    final entry = _EcsTaskEntry(
      id: _nextTaskId++,
      label: label,
      work: work,
      apply: apply,
      scope: scope,
      isolate: isolate,
    );
    _tasks[entry.id] = entry;
    _queued.add(entry);
    _pump();
    return EcsTaskHandle<T>._(this, entry);
  }

  bool cancel(int id, {String reason = 'cancelled by owner'}) {
    final entry = _tasks[id];
    if (entry == null || entry.isTerminal || entry.cancelRequested) {
      return false;
    }
    entry
      ..cancelRequested = true
      ..token._cancel(reason);
    if (entry.status == EcsTaskStatus.queued) {
      _queued.remove(entry);
      _cancelEntry(entry, reason);
      _pump();
    }
    return true;
  }

  int _cancelScope(EcsTaskScope scope, String reason) {
    var count = 0;
    for (final entry in _tasks.values.toList(growable: false)) {
      if (identical(entry.scope, scope) && cancel(entry.id, reason: reason)) {
        count++;
      }
    }
    return count;
  }

  /// Applies ready results at a deterministic main-world synchronization point.
  int poll({int? maxCompletions}) {
    _ensureAlive();
    if (maxCompletions != null && maxCompletions < 0) {
      throw ArgumentError.value(maxCompletions, 'maxCompletions');
    }
    var applied = 0;
    while (_completions.isNotEmpty &&
        (maxCompletions == null || applied < maxCompletions)) {
      final completion = _completions.removeFirst();
      final entry = completion.entry;
      if (entry.isTerminal) continue;
      final scope = entry.scope;
      final invalidScope =
          scope != null &&
          (scope.isCancelled ||
              (scope.entity != null && !context.world.isAlive(scope.entity!)));
      if (entry.cancelRequested || invalidScope) {
        _cancelEntry(
          entry,
          entry.token.reason ?? 'owning scope is no longer active',
        );
        applied++;
        continue;
      }
      if (completion.error case final error?) {
        entry
          ..status = EcsTaskStatus.failed
          ..error = error
          ..stackTrace = completion.stackTrace;
        entry.completer.completeError(error, completion.stackTrace);
        context.events.emit(
          EcsTaskFailed(
            entry.id,
            entry.label,
            error,
            completion.stackTrace ?? StackTrace.empty,
          ),
        );
      } else {
        try {
          if (entry.apply case final apply?) {
            context.world.transaction((_) => apply(context, completion.value));
          }
          entry.status = EcsTaskStatus.succeeded;
          entry.completer.complete(completion.value);
          context.events.emit(EcsTaskCompleted(entry.id, entry.label));
        } catch (error, stackTrace) {
          entry
            ..status = EcsTaskStatus.failed
            ..error = error
            ..stackTrace = stackTrace;
          entry.completer.completeError(error, stackTrace);
          context.events.emit(
            EcsTaskFailed(entry.id, entry.label, error, stackTrace),
          );
        }
      }
      applied++;
    }
    _trimCompleted();
    return applied;
  }

  void _pump() {
    while (!_disposed && _running < maxConcurrent && _queued.isNotEmpty) {
      final entry = _queued.removeFirst();
      if (entry.isTerminal || entry.cancelRequested) continue;
      final scope = entry.scope;
      if (scope != null &&
          (scope.isCancelled ||
              (scope.entity != null &&
                  !context.world.isAlive(scope.entity!)))) {
        _cancelEntry(entry, 'owning scope is no longer active');
        continue;
      }
      entry.status = EcsTaskStatus.running;
      _running++;
      Future<Object?>.sync(() => entry.work(entry.token)).then(
        (value) => _workerFinished(entry, value: value),
        onError: (Object error, StackTrace stackTrace) =>
            _workerFinished(entry, error: error, stackTrace: stackTrace),
      );
    }
  }

  void _workerFinished(
    _EcsTaskEntry entry, {
    Object? value,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _running--;
    if (!_disposed && !entry.isTerminal) {
      entry.status = EcsTaskStatus.awaitingApply;
      _completions.add(
        _TaskCompletion(
          entry,
          value: value,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
    _pump();
  }

  void _cancelEntry(_EcsTaskEntry entry, String reason) {
    if (entry.isTerminal) return;
    entry.status = EcsTaskStatus.cancelled;
    final error = EcsTaskCancelledException(entry.id, entry.label, reason);
    entry.error = error;
    entry.completer.completeError(error, StackTrace.current);
    context.events.emit(EcsTaskCancelled(entry.id, entry.label, reason));
    _trimCompleted();
  }

  void _trimCompleted() {
    var retained = _tasks.values.where((entry) => entry.isTerminal).length;
    if (retained <= maxRetainedCompleted) return;
    for (final entry in _tasks.values.toList(growable: false)) {
      if (retained <= maxRetainedCompleted) break;
      if (entry.isTerminal) {
        _tasks.remove(entry.id);
        retained--;
      }
    }
  }

  void _ensureAlive() {
    if (_disposed) throw StateError('ECS task pool is disposed');
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final entry in _tasks.values.toList(growable: false)) {
      if (!entry.isTerminal) {
        entry
          ..cancelRequested = true
          ..token._cancel('task pool disposed');
        _cancelEntry(entry, 'task pool disposed');
      }
    }
    _queued.clear();
    _completions.clear();
    _scopes.clear();
  }
}

class _EcsTaskEntry {
  _EcsTaskEntry({
    required this.id,
    required this.label,
    required this.work,
    required this.apply,
    required this.scope,
    required this.isolate,
  });

  final int id;
  final String label;
  final FutureOr<Object?> Function(EcsTaskCancellationToken) work;
  final void Function(EngineContext, Object?)? apply;
  final EcsTaskScope? scope;
  final bool isolate;
  final EcsTaskCancellationToken token = EcsTaskCancellationToken();
  final Completer<Object?> completer = Completer<Object?>();
  EcsTaskStatus status = EcsTaskStatus.queued;
  bool cancelRequested = false;
  Object? error;
  StackTrace? stackTrace;

  bool get isTerminal => switch (status) {
    EcsTaskStatus.succeeded ||
    EcsTaskStatus.failed ||
    EcsTaskStatus.cancelled => true,
    _ => false,
  };
}

class _TaskCompletion {
  const _TaskCompletion(this.entry, {this.value, this.error, this.stackTrace});

  final _EcsTaskEntry entry;
  final Object? value;
  final Object? error;
  final StackTrace? stackTrace;
}

class EcsTaskPollSystem implements EngineSystem {
  const EcsTaskPollSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    context.resources.get<EcsTaskPool>().poll();
  }
}

class AsyncTaskPlugin implements GamePlugin {
  const AsyncTaskPlugin({this.maxConcurrent = 4});

  final int maxConcurrent;

  @override
  String get name => 'node.async_tasks';

  @override
  void build(GameApp app) {
    if (!app.context.resources.contains<EcsTaskPool>()) {
      app.insertResource(
        EcsTaskPool(app.context, maxConcurrent: maxConcurrent),
      );
    }
    app.addSystem(
      ScheduleLabel.first,
      const EcsTaskPollSystem(),
      label: 'node.tasks.poll',
      access: const SystemAccess(
        resourceWrites: {'node.ecs_task_pool'},
        exclusive: true,
      ),
    );
  }
}
