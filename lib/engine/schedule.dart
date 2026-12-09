import 'dart:async';

import 'system.dart';
import 'resources.dart';
import 'task_executor.dart';

abstract interface class ScheduleKey {
  String get name;
}

enum ScheduleLabel implements ScheduleKey {
  startup,
  first,
  preUpdate,
  fixedFirst,
  fixedPreUpdate,
  fixedUpdate,
  fixedPostUpdate,
  fixedLast,
  update,
  postUpdate,
  last,
  shutdown;

  @override
  String get name => switch (this) {
    ScheduleLabel.startup => 'startup',
    ScheduleLabel.first => 'first',
    ScheduleLabel.preUpdate => 'preUpdate',
    ScheduleLabel.fixedFirst => 'fixedFirst',
    ScheduleLabel.fixedPreUpdate => 'fixedPreUpdate',
    ScheduleLabel.fixedUpdate => 'fixedUpdate',
    ScheduleLabel.fixedPostUpdate => 'fixedPostUpdate',
    ScheduleLabel.fixedLast => 'fixedLast',
    ScheduleLabel.update => 'update',
    ScheduleLabel.postUpdate => 'postUpdate',
    ScheduleLabel.last => 'last',
    ScheduleLabel.shutdown => 'shutdown',
  };
}

/// User-defined schedule identity. Equal names identify the same schedule.
final class CustomScheduleLabel implements ScheduleKey {
  const CustomScheduleLabel(this.name) : assert(name != '');

  @override
  final String name;

  @override
  bool operator ==(Object other) =>
      other is CustomScheduleLabel && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'CustomScheduleLabel($name)';
}

typedef RunCondition = bool Function(EngineContext context);

/// Reusable boolean and stateful composition for schedule run conditions.
abstract final class RunConditions {
  static RunCondition all(Iterable<RunCondition> conditions) {
    final values = List<RunCondition>.unmodifiable(conditions);
    return (context) => values.every((condition) => condition(context));
  }

  static RunCondition any(Iterable<RunCondition> conditions) {
    final values = List<RunCondition>.unmodifiable(conditions);
    return (context) => values.any((condition) => condition(context));
  }

  static RunCondition not(RunCondition condition) =>
      (context) => !condition(context);

  /// Returns true once for this condition instance, then permanently false.
  static RunCondition once() {
    var pending = true;
    return (_) {
      if (!pending) return false;
      pending = false;
      return true;
    };
  }

  /// Returns true every [interval] evaluations, starting at [offset].
  static RunCondition every(int interval, {int offset = 0}) {
    if (interval < 1) {
      throw ArgumentError.value(interval, 'interval', 'must be positive');
    }
    if (offset < 0 || offset >= interval) {
      throw ArgumentError.value(
        offset,
        'offset',
        'must be between 0 and interval - 1',
      );
    }
    var evaluation = 0;
    return (_) {
      final result = evaluation % interval == offset;
      evaluation++;
      return result;
    };
  }
}

/// Declared ECS data access used to detect unordered system ambiguities.
class SystemAccess {
  const SystemAccess({
    this.reads = const <String>{},
    this.writes = const <String>{},
    this.resourceReads = const <String>{},
    this.resourceWrites = const <String>{},
    this.exclusive = false,
  });

  final Set<String> reads;
  final Set<String> writes;
  final Set<String> resourceReads;
  final Set<String> resourceWrites;
  final bool exclusive;

  SystemAccess _snapshot() => SystemAccess(
    reads: Set.unmodifiable(reads),
    writes: Set.unmodifiable(writes),
    resourceReads: Set.unmodifiable(resourceReads),
    resourceWrites: Set.unmodifiable(resourceWrites),
    exclusive: exclusive,
  );

  String? conflictWith(SystemAccess other) {
    if (exclusive || other.exclusive) return 'exclusive world access';
    final componentConflict = <String>{
      ...writes.intersection(other.reads),
      ...writes.intersection(other.writes),
      ...reads.intersection(other.writes),
    }.toList()..sort();
    if (componentConflict.isNotEmpty) {
      return 'components ${componentConflict.join(', ')}';
    }
    final resourceConflict = <String>{
      ...resourceWrites.intersection(other.resourceReads),
      ...resourceWrites.intersection(other.resourceWrites),
      ...resourceReads.intersection(other.resourceWrites),
    }.toList()..sort();
    if (resourceConflict.isNotEmpty) {
      return 'resources ${resourceConflict.join(', ')}';
    }
    return null;
  }
}

enum ScheduleAmbiguityDetection { ignore, error }

class SystemAmbiguity {
  const SystemAmbiguity(this.first, this.second, this.reason);

  final SystemConfig first;
  final SystemConfig second;
  final String reason;
}

/// Immutable graph product shared by schedule execution and diagnostics.
class CompiledSchedulePlan {
  const CompiledSchedulePlan({
    required this.ordered,
    required this.batches,
    required this.ambiguities,
  });

  final List<SystemConfig> ordered;
  final List<List<SystemConfig>> batches;
  final List<SystemAmbiguity> ambiguities;
}

/// Retained execution measurements for one registered system.
class SystemExecutionDiagnostic {
  const SystemExecutionDiagnostic({
    required this.name,
    required this.runs,
    required this.skips,
    required this.failures,
    required this.lastElapsed,
    required this.totalElapsed,
    required this.maxElapsed,
  });

  final String name;
  final int runs;
  final int skips;
  final int failures;
  final Duration lastElapsed;
  final Duration totalElapsed;
  final Duration maxElapsed;
}

/// Retained execution measurements for one schedule.
class ScheduleExecutionDiagnostic {
  const ScheduleExecutionDiagnostic({
    required this.name,
    required this.runs,
    required this.lastElapsed,
    required this.totalElapsed,
    required this.maxElapsed,
    required this.systems,
  });

  final String name;
  final int runs;
  final Duration lastElapsed;
  final Duration totalElapsed;
  final Duration maxElapsed;
  final List<SystemExecutionDiagnostic> systems;
}

class _MutableSystemDiagnostic {
  _MutableSystemDiagnostic(this.name);

  final String name;
  int runs = 0;
  int skips = 0;
  int failures = 0;
  Duration lastElapsed = Duration.zero;
  Duration totalElapsed = Duration.zero;
  Duration maxElapsed = Duration.zero;

  SystemExecutionDiagnostic snapshot() => SystemExecutionDiagnostic(
    name: name,
    runs: runs,
    skips: skips,
    failures: failures,
    lastElapsed: lastElapsed,
    totalElapsed: totalElapsed,
    maxElapsed: maxElapsed,
  );
}

typedef _ScheduleGraph = ({
  Map<SystemConfig, Set<SystemConfig>> outgoing,
  Map<SystemConfig, int> indegree,
});

final class _ParallelWork {
  const _ParallelWork(this.config, this.system, this.input, this.watch);
  final SystemConfig config;
  final ParallelEngineSystem system;
  final Object? input;
  final Stopwatch watch;
}

final class _ParallelOutcome {
  const _ParallelOutcome.success(this.work, this.output)
    : error = null,
      stackTrace = null;
  const _ParallelOutcome.failure(this.work, this.error, this.stackTrace)
    : output = null;

  final _ParallelWork work;
  final Object? output;
  final Object? error;
  final StackTrace? stackTrace;
}

RunCondition resourceExists<T extends Object>() =>
    (context) => context.resources.contains<T>();

RunCondition resourceAdded<T extends Object>() {
  final cursor = ResourceChangeCursor<T>();
  return (context) => context.resources.readChanges(cursor).added;
}

RunCondition resourceChanged<T extends Object>() {
  final cursor = ResourceChangeCursor<T>();
  return (context) => context.resources.readChanges(cursor).changed;
}

RunCondition resourceRemoved<T extends Object>() {
  final cursor = ResourceChangeCursor<T>();
  return (context) => context.resources.readChanges(cursor).removed;
}

class SystemConfig {
  const SystemConfig({
    required this.system,
    this.label,
    this.before = const <String>{},
    this.after = const <String>{},
    this.inSets = const <String>{},
    this.runIf,
    this.access = const SystemAccess(),
    this.allowAmbiguousWith = const <String>{},
    this.onError,
  });

  final EngineSystem system;
  final String? label;
  final Set<String> before;
  final Set<String> after;
  final Set<String> inSets;
  final RunCondition? runIf;
  final SystemAccess access;
  final Set<String> allowAmbiguousWith;
  final SystemErrorHandler? onError;

  SystemConfig _snapshot() => SystemConfig(
    system: system,
    label: label,
    before: Set.unmodifiable(before),
    after: Set.unmodifiable(after),
    inSets: Set.unmodifiable(inSets),
    runIf: runIf,
    access: access._snapshot(),
    allowAmbiguousWith: Set.unmodifiable(allowAmbiguousWith),
    onError: onError,
  );
}

class SystemSetConfig {
  const SystemSetConfig({
    required this.name,
    this.before = const <String>{},
    this.after = const <String>{},
    this.runIf,
  });

  final String name;
  final Set<String> before;
  final Set<String> after;
  final RunCondition? runIf;

  SystemSetConfig _snapshot() => SystemSetConfig(
    name: name,
    before: Set.unmodifiable(before),
    after: Set.unmodifiable(after),
    runIf: runIf,
  );
}

/// Ordered collection of systems with stable before/after constraints.
class EngineSchedule {
  EngineSchedule({this.ambiguityDetection = ScheduleAmbiguityDetection.ignore});

  final ScheduleAmbiguityDetection ambiguityDetection;
  final List<SystemConfig> _systems = <SystemConfig>[];
  final Map<String, SystemSetConfig> _sets = <String, SystemSetConfig>{};
  final Set<String> _configuredSets = <String>{};
  final Map<SystemConfig, Object?> _localStates = <SystemConfig, Object?>{};
  final Set<SystemConfig> _initializedLocals = <SystemConfig>{};
  final Map<SystemConfig, _MutableSystemDiagnostic> _diagnostics = {};
  String _diagnosticName = 'schedule';
  int _runs = 0;
  Duration _lastElapsed = Duration.zero;
  Duration _totalElapsed = Duration.zero;
  Duration _maxElapsed = Duration.zero;
  CompiledSchedulePlan? _compiled;

  Iterable<SystemConfig> get systems => List.unmodifiable(_systems);
  Iterable<SystemSetConfig> get sets => List.unmodifiable(_sets.values);

  SystemConfig add(SystemConfig config) {
    final snapshot = config._snapshot();
    if (snapshot.label != null &&
        _systems.any((system) => system.label == snapshot.label)) {
      throw StateError('System label ${snapshot.label} is already registered');
    }
    _systems.add(snapshot);
    for (final set in snapshot.inSets) {
      _sets.putIfAbsent(set, () => SystemSetConfig(name: set));
    }
    _compiled = null;
    return snapshot;
  }

  /// Removes one exact registration and disposes its initialized local state.
  Future<bool> remove(SystemConfig config) async {
    if (!_systems.remove(config)) return false;
    if (_initializedLocals.remove(config) && config.system is LocalSystem) {
      await (config.system as LocalSystem).disposeLocal(_localStates[config]);
    }
    _localStates.remove(config);
    _diagnostics.remove(config);
    for (final set in config.inSets) {
      if (!_configuredSets.contains(set) &&
          !_systems.any((candidate) => candidate.inSets.contains(set))) {
        _sets.remove(set);
      }
    }
    _compiled = null;
    return true;
  }

  bool removeUninitialized(SystemConfig config) {
    if (_initializedLocals.contains(config)) {
      throw StateError('System ${_systemName(config)} has initialized state');
    }
    final removed = _systems.remove(config);
    if (removed) {
      _localStates.remove(config);
      _diagnostics.remove(config);
      for (final set in config.inSets) {
        if (!_configuredSets.contains(set) &&
            !_systems.any((candidate) => candidate.inSets.contains(set))) {
          _sets.remove(set);
        }
      }
      _compiled = null;
    }
    return removed;
  }

  void configureSet(SystemSetConfig config) {
    final snapshot = config._snapshot();
    if (snapshot.name.isEmpty) throw ArgumentError('System set name is empty');
    if (!_configuredSets.add(snapshot.name)) {
      throw StateError('System set ${snapshot.name} is already configured');
    }
    _sets[snapshot.name] = snapshot;
    _compiled = null;
  }

  bool removeSet(String name) {
    if (_systems.any((system) => system.inSets.contains(name))) return false;
    final removed = _sets.remove(name) != null;
    _configuredSets.remove(name);
    if (removed) _compiled = null;
    return removed;
  }

  void run(
    EngineContext context,
    double deltaSeconds, {
    String diagnosticName = 'schedule',
  }) {
    _diagnosticName = diagnosticName;
    final scheduleWatch = Stopwatch()..start();
    try {
      _run(context, deltaSeconds);
    } finally {
      scheduleWatch.stop();
      _runs++;
      _lastElapsed = scheduleWatch.elapsed;
      _totalElapsed += scheduleWatch.elapsed;
      if (scheduleWatch.elapsed > _maxElapsed) {
        _maxElapsed = scheduleWatch.elapsed;
      }
    }
  }

  /// Runs conflict-free schedule layers concurrently where systems explicitly
  /// implement [ParallelEngineSystem]. Ordinary systems remain on the main
  /// isolate but overlap worker phases when their declared accesses permit it.
  Future<void> runParallel(
    EngineContext context,
    double deltaSeconds, {
    String diagnosticName = 'schedule',
  }) async {
    _diagnosticName = diagnosticName;
    final scheduleWatch = Stopwatch()..start();
    try {
      await _runParallel(context, deltaSeconds);
    } finally {
      scheduleWatch.stop();
      _runs++;
      _lastElapsed = scheduleWatch.elapsed;
      _totalElapsed += scheduleWatch.elapsed;
      if (scheduleWatch.elapsed > _maxElapsed) {
        _maxElapsed = scheduleWatch.elapsed;
      }
    }
  }

  Future<void> _runParallel(EngineContext context, double deltaSeconds) async {
    final plan = compile();
    if (ambiguityDetection == ScheduleAmbiguityDetection.error &&
        plan.ambiguities.isNotEmpty) {
      final conflict = plan.ambiguities.first;
      throw StateError(
        'Unordered system ambiguity between '
        '${_systemName(conflict.first)} and ${_systemName(conflict.second)}: '
        '${conflict.reason}',
      );
    }
    final setConditions = <String, bool>{
      for (final entry in _sets.entries)
        entry.key: entry.value.runIf?.call(context) ?? true,
    };
    for (final batch in plan.batches) {
      final workers = <_ParallelWork>[];
      final main = <SystemConfig>[];
      for (final config in batch) {
        final diagnostic = _diagnostics.putIfAbsent(
          config,
          () => _MutableSystemDiagnostic(_systemName(config)),
        );
        final enabled =
            config.inSets.every((set) => setConditions[set] ?? true) &&
            (config.runIf?.call(context) ?? true);
        if (!enabled) {
          diagnostic.skips++;
          continue;
        }
        final system = config.system;
        if (system is ParallelEngineSystem) {
          final watch = Stopwatch()..start();
          try {
            workers.add(
              _ParallelWork(
                config,
                system,
                system.prepare(context, deltaSeconds),
                watch,
              ),
            );
          } catch (error, stackTrace) {
            watch.stop();
            _completeDiagnostic(diagnostic, watch.elapsed, failed: true);
            if (!_continueAfterFailure(
              context,
              config,
              deltaSeconds,
              error,
              stackTrace,
            )) {
              Error.throwWithStackTrace(error, stackTrace);
            }
          }
        } else {
          main.add(config);
        }
      }

      final pending = <Future<_ParallelOutcome>>[
        for (final work in workers) _executeWorker(work),
      ];
      Object? mainError;
      StackTrace? mainStackTrace;
      for (final config in main) {
        try {
          _runMainSystem(context, deltaSeconds, config);
        } catch (error, stackTrace) {
          mainError ??= error;
          mainStackTrace ??= stackTrace;
          break;
        }
      }
      final outcomes = await Future.wait(pending);
      if (mainError != null) {
        for (final outcome in outcomes) {
          final work = outcome.work;
          work.watch.stop();
          _completeDiagnostic(
            _diagnostics[work.config]!,
            work.watch.elapsed,
            failed: outcome.error != null,
          );
        }
        Error.throwWithStackTrace(mainError, mainStackTrace!);
      }
      Object? workerError;
      StackTrace? workerStackTrace;
      for (final outcome in outcomes) {
        final work = outcome.work;
        final diagnostic = _diagnostics[work.config]!;
        var failed = outcome.error != null;
        if (workerError != null) {
          work.watch.stop();
          _completeDiagnostic(diagnostic, work.watch.elapsed, failed: failed);
          continue;
        }
        if (outcome.error != null) {
          if (!_continueAfterFailure(
            context,
            work.config,
            deltaSeconds,
            outcome.error!,
            outcome.stackTrace!,
          )) {
            workerError = outcome.error;
            workerStackTrace = outcome.stackTrace;
          }
        } else {
          try {
            work.system.apply(context, outcome.output);
          } catch (error, stackTrace) {
            failed = true;
            if (!_continueAfterFailure(
              context,
              work.config,
              deltaSeconds,
              error,
              stackTrace,
            )) {
              workerError = error;
              workerStackTrace = stackTrace;
            }
          }
        }
        work.watch.stop();
        _completeDiagnostic(diagnostic, work.watch.elapsed, failed: failed);
      }
      if (workerError != null) {
        Error.throwWithStackTrace(workerError, workerStackTrace!);
      }
    }
  }

  Future<_ParallelOutcome> _executeWorker(_ParallelWork work) async {
    try {
      final system = work.system;
      final input = work.input;
      final output = system.useIsolate
          ? await runTaskIsolated(() => system.execute(input))
          : await Future<Object?>.sync(() => system.execute(input));
      return _ParallelOutcome.success(work, output);
    } catch (error, stackTrace) {
      return _ParallelOutcome.failure(work, error, stackTrace);
    }
  }

  void _runMainSystem(
    EngineContext context,
    double deltaSeconds,
    SystemConfig config,
  ) {
    final diagnostic = _diagnostics[config]!;
    final watch = Stopwatch()..start();
    var failed = false;
    try {
      final system = config.system;
      if (system is LocalSystem) {
        if (_initializedLocals.add(config)) {
          _localStates[config] = system.createLocalState();
        }
        system.updateWithLocal(context, deltaSeconds, _localStates[config]);
      } else {
        system.update(context, deltaSeconds);
      }
    } catch (error, stackTrace) {
      failed = true;
      if (!_continueAfterFailure(
        context,
        config,
        deltaSeconds,
        error,
        stackTrace,
      )) {
        Error.throwWithStackTrace(error, stackTrace);
      }
    } finally {
      watch.stop();
      _completeDiagnostic(diagnostic, watch.elapsed, failed: failed);
    }
  }

  bool _continueAfterFailure(
    EngineContext context,
    SystemConfig config,
    double deltaSeconds,
    Object error,
    StackTrace stackTrace,
  ) {
    final handler =
        config.onError ??
        context.resources.maybeGet<FallbackSystemErrorHandler>()?.handler;
    return handler?.call(
          SystemFailure(
            context: context,
            system: config.system,
            name: _systemName(config),
            deltaSeconds: deltaSeconds,
            error: error,
            stackTrace: stackTrace,
          ),
        ) ==
        SystemErrorDirective.continueSchedule;
  }

  void _completeDiagnostic(
    _MutableSystemDiagnostic diagnostic,
    Duration elapsed, {
    required bool failed,
  }) {
    diagnostic.runs++;
    if (failed) diagnostic.failures++;
    diagnostic.lastElapsed = elapsed;
    diagnostic.totalElapsed += elapsed;
    if (elapsed > diagnostic.maxElapsed) diagnostic.maxElapsed = elapsed;
  }

  void _run(EngineContext context, double deltaSeconds) {
    final plan = compile();
    if (ambiguityDetection == ScheduleAmbiguityDetection.error) {
      final conflicts = plan.ambiguities;
      if (conflicts.isNotEmpty) {
        final conflict = conflicts.first;
        throw StateError(
          'Unordered system ambiguity between '
          '${_systemName(conflict.first)} and ${_systemName(conflict.second)}: '
          '${conflict.reason}',
        );
      }
    }
    final setConditions = <String, bool>{
      for (final entry in _sets.entries)
        entry.key: entry.value.runIf?.call(context) ?? true,
    };
    for (final config in plan.ordered) {
      final diagnostic = _diagnostics.putIfAbsent(
        config,
        () => _MutableSystemDiagnostic(_systemName(config)),
      );
      final setsRun = config.inSets.every((set) => setConditions[set] ?? true);
      if (setsRun && (config.runIf?.call(context) ?? true)) {
        final system = config.system;
        final watch = Stopwatch()..start();
        try {
          if (system is LocalSystem) {
            if (_initializedLocals.add(config)) {
              _localStates[config] = system.createLocalState();
            }
            system.updateWithLocal(context, deltaSeconds, _localStates[config]);
          } else {
            system.update(context, deltaSeconds);
          }
        } catch (error, stackTrace) {
          diagnostic.failures++;
          final handler =
              config.onError ??
              context.resources.maybeGet<FallbackSystemErrorHandler>()?.handler;
          final directive = handler?.call(
            SystemFailure(
              context: context,
              system: system,
              name: _systemName(config),
              deltaSeconds: deltaSeconds,
              error: error,
              stackTrace: stackTrace,
            ),
          );
          if (directive != SystemErrorDirective.continueSchedule) {
            Error.throwWithStackTrace(error, stackTrace);
          }
        } finally {
          watch.stop();
          diagnostic.runs++;
          diagnostic.lastElapsed = watch.elapsed;
          diagnostic.totalElapsed += watch.elapsed;
          if (watch.elapsed > diagnostic.maxElapsed) {
            diagnostic.maxElapsed = watch.elapsed;
          }
        }
      } else {
        diagnostic.skips++;
      }
    }
  }

  /// Returns a stable snapshot of retained schedule and per-system timings.
  ScheduleExecutionDiagnostic diagnostics() => ScheduleExecutionDiagnostic(
    name: _diagnosticName,
    runs: _runs,
    lastElapsed: _lastElapsed,
    totalElapsed: _totalElapsed,
    maxElapsed: _maxElapsed,
    systems: List.unmodifiable(
      _systems.map(
        (config) =>
            (_diagnostics[config] ??
                    _MutableSystemDiagnostic(_systemName(config)))
                .snapshot(),
      ),
    ),
  );

  /// Clears measurements without changing systems or the compiled plan.
  void clearDiagnostics() {
    _diagnostics.clear();
    _runs = 0;
    _lastElapsed = Duration.zero;
    _totalElapsed = Duration.zero;
    _maxElapsed = Duration.zero;
  }

  /// Releases initialized local values in reverse registration order.
  Future<void> dispose() async {
    for (final config in _systems.reversed) {
      if (_initializedLocals.contains(config) && config.system is LocalSystem) {
        await (config.system as LocalSystem).disposeLocal(_localStates[config]);
      }
    }
    _initializedLocals.clear();
    _localStates.clear();
  }

  /// Compiles and caches ordering, execution batches, and ambiguity results.
  CompiledSchedulePlan compile() => _compiled ??= _compile();

  /// Returns declared data conflicts that have no ordering path between them.
  List<SystemAmbiguity> ambiguities() => compile().ambiguities;

  List<SystemAmbiguity> _findAmbiguities(_ScheduleGraph graph) {
    bool reaches(SystemConfig from, SystemConfig target) {
      final pending = <SystemConfig>[from];
      final visited = <SystemConfig>{};
      while (pending.isNotEmpty) {
        final current = pending.removeLast();
        if (!visited.add(current)) continue;
        if (identical(current, target)) return true;
        pending.addAll(graph.outgoing[current]!);
      }
      return false;
    }

    final result = <SystemAmbiguity>[];
    for (var firstIndex = 0; firstIndex < _systems.length; firstIndex++) {
      final first = _systems[firstIndex];
      for (
        var secondIndex = firstIndex + 1;
        secondIndex < _systems.length;
        secondIndex++
      ) {
        final second = _systems[secondIndex];
        final firstName = first.label;
        final secondName = second.label;
        if ((secondName != null &&
                first.allowAmbiguousWith.contains(secondName)) ||
            (firstName != null &&
                second.allowAmbiguousWith.contains(firstName))) {
          continue;
        }
        final reason = first.access.conflictWith(second.access);
        if (reason != null &&
            !reaches(first, second) &&
            !reaches(second, first)) {
          result.add(SystemAmbiguity(first, second, reason));
        }
      }
    }
    return List.unmodifiable(result);
  }

  /// Builds deterministic dependency layers whose members can run in parallel.
  ///
  /// A batch never contains an explicit ordering edge, an exclusive system, or
  /// a declared component/resource access conflict. The synchronous executor
  /// currently consumes the equivalent flattened order; alternate executors
  /// and tooling can use these batches without rebuilding the schedule graph.
  List<List<SystemConfig>> executionBatches() => compile().batches;

  List<List<SystemConfig>> _buildBatches(_ScheduleGraph graph) {
    final indegree = Map<SystemConfig, int>.of(graph.indegree);
    final remaining = _systems.toSet();
    final batches = <List<SystemConfig>>[];
    while (remaining.isNotEmpty) {
      final ready = <SystemConfig>[
        for (final system in _systems)
          if (remaining.contains(system) && indegree[system] == 0) system,
      ];
      if (ready.isEmpty) {
        throw StateError('System ordering contains a dependency cycle');
      }
      final batch = <SystemConfig>[];
      for (final candidate in ready) {
        if (batch.every(
          (member) => member.access.conflictWith(candidate.access) == null,
        )) {
          batch.add(candidate);
        }
      }
      batches.add(List.unmodifiable(batch));
      for (final system in batch) {
        remaining.remove(system);
        for (final target in graph.outgoing[system]!) {
          indegree[target] = indegree[target]! - 1;
        }
      }
    }
    return List.unmodifiable(batches);
  }

  String _systemName(SystemConfig config) =>
      config.label ?? config.system.runtimeType.toString();

  CompiledSchedulePlan _compile() {
    final graph = _buildGraph();
    return CompiledSchedulePlan(
      ordered: _sort(graph),
      batches: _buildBatches(graph),
      ambiguities: _findAmbiguities(graph),
    );
  }

  List<SystemConfig> _sort(_ScheduleGraph graph) {
    final outgoing = graph.outgoing;
    final indegree = Map<SystemConfig, int>.of(graph.indegree);
    final ready = <SystemConfig>[
      for (final system in _systems)
        if (indegree[system] == 0) system,
    ];
    final result = <SystemConfig>[];
    while (ready.isNotEmpty) {
      final system = ready.removeAt(0);
      result.add(system);
      for (final target in outgoing[system]!) {
        indegree[target] = indegree[target]! - 1;
        if (indegree[target] == 0) ready.add(target);
      }
    }
    if (result.length != _systems.length) {
      throw StateError('System ordering contains a dependency cycle');
    }
    return List.unmodifiable(result);
  }

  _ScheduleGraph _buildGraph() {
    _validateSetCycles();
    final labels = <String, SystemConfig>{};
    for (final system in _systems) {
      final label = system.label;
      if (label != null) labels[label] = system;
    }
    for (final set in _sets.keys) {
      if (labels.containsKey(set)) {
        throw StateError('System label and set share the name "$set"');
      }
    }
    final outgoing = <SystemConfig, Set<SystemConfig>>{
      for (final system in _systems) system: <SystemConfig>{},
    };
    final indegree = <SystemConfig, int>{
      for (final system in _systems) system: 0,
    };
    void edge(SystemConfig from, SystemConfig to) {
      if (outgoing[from]!.add(to)) indegree[to] = indegree[to]! + 1;
    }

    List<SystemConfig> targets(String name) {
      final system = labels[name];
      if (system != null) return [system];
      if (_sets.containsKey(name)) {
        return [
          for (final candidate in _systems)
            if (candidate.inSets.contains(name)) candidate,
        ];
      }
      throw StateError('Unknown system or set dependency "$name"');
    }

    void edges(Iterable<SystemConfig> from, Iterable<SystemConfig> to) {
      for (final source in from) {
        for (final target in to) {
          if (!identical(source, target)) edge(source, target);
        }
      }
    }

    for (final system in _systems) {
      for (final label in system.after) {
        edges(targets(label), [system]);
      }
      for (final label in system.before) {
        edges([system], targets(label));
      }
    }
    for (final config in _sets.values) {
      final members = targets(config.name);
      for (final name in config.after) {
        if (name == config.name) {
          throw StateError('System set ${config.name} depends on itself');
        }
        edges(targets(name), members);
      }
      for (final name in config.before) {
        if (name == config.name) {
          throw StateError('System set ${config.name} depends on itself');
        }
        edges(members, targets(name));
      }
    }

    return (outgoing: outgoing, indegree: indegree);
  }

  void _validateSetCycles() {
    final outgoing = <String, Set<String>>{
      for (final name in _sets.keys) name: <String>{},
    };
    for (final config in _sets.values) {
      for (final target in config.before) {
        if (_sets.containsKey(target)) outgoing[config.name]!.add(target);
      }
      for (final dependency in config.after) {
        if (_sets.containsKey(dependency)) {
          outgoing[dependency]!.add(config.name);
        }
      }
    }
    final visiting = <String>{};
    final complete = <String>{};
    void visit(String name) {
      if (complete.contains(name)) return;
      if (!visiting.add(name)) {
        throw StateError('System set ordering contains a dependency cycle');
      }
      for (final target in outgoing[name]!) {
        visit(target);
      }
      visiting.remove(name);
      complete.add(name);
    }

    for (final name in outgoing.keys) {
      visit(name);
    }
  }
}

/// Schedule collection stored as an ECS resource.
///
/// Systems can use this resource to run a custom schedule inside another
/// schedule. `GameApp.runSchedule` additionally flushes deferred world commands
/// after execution when called by a host.
class Schedules {
  Schedules({bool installDefaults = true}) {
    if (installDefaults) {
      for (final label in ScheduleLabel.values) {
        insert(label);
      }
    }
  }

  final Map<ScheduleKey, EngineSchedule> _values = {};
  final Set<ScheduleKey> _active = {};

  bool isActive(ScheduleKey label) => _active.contains(label);

  Iterable<ScheduleKey> get labels => List.unmodifiable(_values.keys);

  bool contains(ScheduleKey label) => _values.containsKey(label);

  EngineSchedule? operator [](ScheduleKey label) => _values[label];

  EngineSchedule get(ScheduleKey label) =>
      _values[label] ??
      (throw StateError('Schedule ${label.name} is not installed'));

  EngineSchedule insert(ScheduleKey label, [EngineSchedule? schedule]) {
    if (label.name.trim().isEmpty) {
      throw ArgumentError.value(label.name, 'label', 'must not be empty');
    }
    final conflicting = _values.keys.where(
      (candidate) => candidate.name == label.name && candidate != label,
    );
    if (conflicting.isNotEmpty || _values.containsKey(label)) {
      throw StateError('Schedule ${label.name} is already installed');
    }
    final value = schedule ?? EngineSchedule();
    _values[label] = value;
    return value;
  }

  Future<EngineSchedule?> remove(ScheduleKey label) async {
    if (_active.contains(label)) {
      throw StateError('Cannot remove active schedule ${label.name}');
    }
    final removed = _values.remove(label);
    if (removed != null) await removed.dispose();
    return removed;
  }

  void run(ScheduleKey label, EngineContext context, double deltaSeconds) {
    final schedule = get(label);
    if (!_active.add(label)) {
      throw StateError('Recursive schedule execution: ${label.name}');
    }
    try {
      schedule.run(context, deltaSeconds, diagnosticName: label.name);
    } finally {
      _active.remove(label);
    }
  }

  /// Runs [label] using its conflict-free worker batches.
  Future<void> runParallel(
    ScheduleKey label,
    EngineContext context,
    double deltaSeconds,
  ) async {
    final schedule = get(label);
    if (!_active.add(label)) {
      throw StateError('Recursive schedule execution: ${label.name}');
    }
    try {
      await schedule.runParallel(
        context,
        deltaSeconds,
        diagnosticName: label.name,
      );
    } finally {
      _active.remove(label);
    }
  }

  ScheduleExecutionDiagnostic diagnostics(ScheduleKey label) =>
      get(label).diagnostics();

  void clearDiagnostics([ScheduleKey? label]) {
    if (label != null) {
      get(label).clearDiagnostics();
      return;
    }
    for (final schedule in _values.values) {
      schedule.clearDiagnostics();
    }
  }

  Future<void> dispose() async {
    for (final schedule in _values.values.toList(growable: false).reversed) {
      await schedule.dispose();
    }
  }
}
