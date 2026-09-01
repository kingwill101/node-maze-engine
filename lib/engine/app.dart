import 'dart:async';
import 'dart:collection';

import 'component_binding.dart';
import 'world.dart';
import 'event_binding.dart';
import 'plugin.dart';
import 'resource_binding.dart';
import 'resources.dart';
import 'system.dart';
import 'schedule.dart';
import 'state.dart';
import 'time.dart';

/// Copies selected state from a main application into an isolated sub-app.
///
/// Extraction runs after the main app's `last` schedule and before the sub-app
/// advances. Implementations should copy data rather than retain mutable
/// references to main-world components.
typedef SubAppExtractor = void Function(
  EngineContext mainContext,
  EngineContext subContext,
);

/// Immutable request for the application host to end the current game.
class AppExit {
  const AppExit({this.code = 0, this.reason});

  final int code;
  final String? reason;
  bool get isSuccess => code == 0;
}

/// Shared application-lifecycle resource writable by native and Lua systems.
///
/// The first exit request wins until a host clears or consumes it. This keeps
/// competing systems deterministic and lets an embedding game center decide
/// whether exit means closing a window, changing games, or returning to a hub.
class AppLifecycle {
  AppExit? _exit;

  AppExit? get exit => _exit;
  bool get exitRequested => _exit != null;

  bool requestExit([AppExit request = const AppExit()]) {
    if (_exit != null) return false;
    _exit = request;
    return true;
  }

  void clearExit() => _exit = null;

  AppExit? takeExit() {
    final request = _exit;
    _exit = null;
    return request;
  }
}

/// One independently scheduled ECS application attached to a parent app.
class GameSubApp {
  const GameSubApp(this.app, {this.extract});

  final GameApp app;
  final SubAppExtractor? extract;

  EngineContext get context => app.context;
}

/// Bevy-inspired application host over the Dart ECS world.
class GameApp {
  GameApp({
    this.fixedDelta = 1 / 60,
    this.maxFrameDelta = .25,
    EngineContext? context,
  }) : context = context ?? EngineContext() {
    this.context.resources
      ..insert(FixedInterpolation())
      ..insert(TimeControl());
    if (!this.context.resources.contains<AppLifecycle>()) {
      this.context.resources.insert(AppLifecycle());
    }
    if (!this.context.resources.contains<StateRegistry>()) {
      this.context.resources.insert(StateRegistry());
    }
    final schedules = this.context.resources.maybeGet<Schedules>();
    if (schedules == null) {
      this.context.resources.insert(Schedules());
    } else {
      for (final label in ScheduleLabel.values) {
        if (!schedules.contains(label)) schedules.insert(label);
      }
    }
  }

  final double fixedDelta;
  final double maxFrameDelta;
  final EngineContext context;
  final Set<String> _plugins = <String>{};
  final List<GamePlugin> _pluginOrder = <GamePlugin>[];
  final List<String> _pluginStack = <String>[];
  final Map<String, Set<String>> _pluginDependencies = <String, Set<String>>{};
  final Map<String, GameSubApp> _subApps = <String, GameSubApp>{};
  GameApp? _parentApp;
  bool _started = false;
  bool _pluginsFinished = false;
  bool _disposed = false;
  double _accumulator = 0;

  double get interpolationAlpha => _accumulator / fixedDelta;
  Set<String> get plugins => Set.unmodifiable(_plugins);
  List<String> get pluginOrder =>
      List.unmodifiable(_pluginOrder.map((plugin) => plugin.name));
  Map<String, Set<String>> get pluginDependencies => Map.unmodifiable({
    for (final entry in _pluginDependencies.entries)
      entry.key: Set.unmodifiable(entry.value),
  });
  Schedules get schedules => context.resources.get<Schedules>();
  Map<String, GameSubApp> get subApps => Map.unmodifiable(_subApps);
  bool get isStarted => _started;
  bool get isDisposed => _disposed;
  AppLifecycle get lifecycle => context.resources.get<AppLifecycle>();

  /// Requests that the embedding host end this game after the current frame.
  bool requestExit({int code = 0, String? reason}) =>
      lifecycle.requestExit(AppExit(code: code, reason: reason));

  GameSubApp subApp(String name) =>
      _subApps[name] ?? (throw StateError('Sub-app $name is not installed'));

  /// Attaches an isolated ECS world that advances after this app every frame.
  ///
  /// Sub-apps own plugins, schedules, time, resources, and nested sub-apps.
  /// [extract] is the only standard data path from the parent world, matching
  /// Bevy's extraction boundary between gameplay and rendering worlds.
  GameApp addSubApp(String name, GameApp subApp, {SubAppExtractor? extract}) {
    _ensureConfigurable('add sub-app $name');
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    if (_subApps.containsKey(name)) {
      throw StateError('Sub-app $name is already installed');
    }
    if (identical(this, subApp) || subApp._containsApp(this)) {
      throw StateError('Sub-app $name would create an application cycle');
    }
    if (subApp._parentApp != null) {
      throw StateError('Sub-app $name is already attached to another app');
    }
    if (subApp._started || subApp._pluginsFinished || subApp._disposed) {
      throw StateError('Sub-app $name must be attached before it starts');
    }
    subApp._parentApp = this;
    _subApps[name] = GameSubApp(subApp, extract: extract);
    return this;
  }

  GameApp addPlugin(GamePlugin plugin) {
    _ensureConfigurable('add plugin ${plugin.name}');
    final name = plugin.name;
    if (name.trim().isEmpty) throw StateError('Plugin name is empty');
    if (name != name.trim()) {
      throw StateError('Plugin name has surrounding whitespace: `$name`');
    }
    if (_plugins.contains(name)) return this;
    final cycleStart = _pluginStack.indexOf(name);
    if (cycleStart >= 0) {
      final cycle = [..._pluginStack.sublist(cycleStart), name];
      throw StateError('Plugin dependency cycle: ${cycle.join(' -> ')}');
    }
    _pluginStack.add(name);
    try {
      final dependencies = plugin is DependentGamePlugin
          ? plugin.dependencies.toList(growable: false)
          : const <GamePlugin>[];
      final dependencyNames = dependencies.map((value) => value.name).toList();
      if (dependencyNames.toSet().length != dependencyNames.length) {
        throw StateError('Plugin $name declares duplicate dependencies');
      }
      for (final dependency in dependencies) {
        addPlugin(dependency);
      }
      plugin.build(this);
      _plugins.add(name);
      _pluginOrder.add(plugin);
      _pluginDependencies[name] = dependencyNames.toSet();
    } finally {
      _pluginStack.removeLast();
    }
    return this;
  }

  /// Installs a sequence of plugins in order.
  GameApp addPlugins(Iterable<GamePlugin> plugins) {
    for (final plugin in plugins) {
      addPlugin(plugin);
    }
    return this;
  }

  GameApp addSystem(
    ScheduleKey schedule,
    EngineSystem system, {
    String? label,
    Set<String> before = const <String>{},
    Set<String> after = const <String>{},
    Set<String> inSets = const <String>{},
    RunCondition? runIf,
    SystemAccess access = const SystemAccess(),
    Set<String> allowAmbiguousWith = const <String>{},
    SystemErrorHandler? onError,
  }) {
    if (schedule is StateSchedule || schedule is OnTransition) {
      if (!schedules.contains(schedule)) schedules.insert(schedule);
    }
    schedules
        .get(schedule)
        .add(
          SystemConfig(
            system: system,
            label: label,
            before: before,
            after: after,
            inSets: inSets,
            runIf: runIf,
            access: access,
            allowAmbiguousWith: allowAmbiguousWith,
            onError: onError,
          ),
        );
    return this;
  }

  /// Adds a system whose typed local value is isolated per registration.
  GameApp addLocalSystem<T>(
    ScheduleKey schedule, {
    required T Function() create,
    required void Function(EngineContext, double, T) update,
    FutureOr<void> Function(T)? dispose,
    String? label,
    Set<String> before = const <String>{},
    Set<String> after = const <String>{},
    Set<String> inSets = const <String>{},
    RunCondition? runIf,
    SystemAccess access = const SystemAccess(),
    Set<String> allowAmbiguousWith = const <String>{},
    SystemErrorHandler? onError,
  }) => addSystem(
    schedule,
    LocalSystem<T>(create: create, update: update, dispose: dispose),
    label: label,
    before: before,
    after: after,
    inSets: inSets,
    runIf: runIf,
    access: access,
    allowAmbiguousWith: allowAmbiguousWith,
    onError: onError,
  );

  /// Adds an explicit synchronization point for deferred world commands.
  GameApp addApplyDeferred(
    ScheduleKey schedule, {
    required String label,
    Set<String> before = const <String>{},
    Set<String> after = const <String>{},
    Set<String> inSets = const <String>{},
    RunCondition? runIf,
  }) => addSystem(
    schedule,
    const ApplyDeferredSystem(),
    label: label,
    before: before,
    after: after,
    inSets: inSets,
    runIf: runIf,
    access: const SystemAccess(exclusive: true),
  );

  GameApp configureSet(
    ScheduleKey schedule,
    String name, {
    Set<String> before = const <String>{},
    Set<String> after = const <String>{},
    RunCondition? runIf,
  }) {
    schedules
        .get(schedule)
        .configureSet(
          SystemSetConfig(
            name: name,
            before: before,
            after: after,
            runIf: runIf,
          ),
        );
    return this;
  }

  /// Returns the conflict-free execution batches for a registered schedule.
  List<List<SystemConfig>> executionPlan(ScheduleKey schedule) =>
      schedules.get(schedule).executionBatches();

  /// Returns retained timing and run-count diagnostics for [schedule].
  ScheduleExecutionDiagnostic scheduleDiagnostics(ScheduleKey schedule) =>
      schedules.diagnostics(schedule);

  /// Clears one schedule's measurements, or every schedule when omitted.
  GameApp clearScheduleDiagnostics([ScheduleKey? schedule]) {
    schedules.clearDiagnostics(schedule);
    return this;
  }

  /// Registers a schedule that is run explicitly rather than by [update].
  GameApp addSchedule(ScheduleKey label, [EngineSchedule? schedule]) {
    _ensureConfigurable('add schedule ${label.name}');
    schedules.insert(label, schedule);
    return this;
  }

  /// Runs any built-in or custom schedule and flushes deferred commands.
  void runSchedule(ScheduleKey label, double deltaSeconds) {
    if (_disposed) {
      throw StateError('Cannot run a schedule on a disposed GameApp');
    }
    if (label == ScheduleLabel.shutdown) {
      throw StateError('The shutdown schedule is owned by GameApp.dispose()');
    }
    if (label == ScheduleLabel.startup) {
      start();
      return;
    }
    start();
    schedules.run(label, context, deltaSeconds);
    context.world.flush();
  }

  GameApp insertResource<T extends Object>(T resource) {
    context.resources.insert<T>(resource);
    return this;
  }

  /// Sets the fallback for systems without an `onError` override.
  GameApp setErrorHandler(SystemErrorHandler handler) =>
      insertResource(FallbackSystemErrorHandler(handler));

  /// Sets the fallback for deferred commands without an error override.
  GameApp setCommandErrorHandler(CommandErrorHandler? handler) {
    context.commands.setErrorHandler(handler);
    return this;
  }

  GameApp registerComponent(
    NativeComponentBinding binding, {
    bool archive = true,
  }) {
    _ensureConfigurable('register component ${binding.name}');
    context.resources.get<NativeComponentBindingRegistry>().register(
      binding,
      archive: archive,
    );
    return this;
  }

  GameApp registerResource(NativeResourceBinding binding) {
    _ensureConfigurable('register resource ${binding.name}');
    context.resources.get<NativeResourceBindingRegistry>().register(binding);
    return this;
  }

  GameApp registerEvent(NativeEventBinding binding) {
    _ensureConfigurable('register event ${binding.name}');
    context.resources.get<NativeEventBindingRegistry>().register(binding);
    return this;
  }

  GameApp initState<T extends Object>(T initial) {
    _ensureConfigurable('initialize state $T');
    if (context.resources.contains<StateMachine<T>>()) {
      throw StateError('State $T is already initialized');
    }
    final machine = StateMachine<T>(initial);
    context.resources.insert<StateMachine<T>>(machine);
    context.resources.get<StateRegistry>().register<T>(machine);
    return this;
  }

  /// Finalizes configuration and initializes this application graph once.
  ///
  /// Startup systems and initial state-entry schedules run without advancing a
  /// gameplay frame. Each sub-app receives one extraction pass before its own
  /// startup. Calling [start] again is safe and has no effect.
  GameApp start() {
    if (_disposed) {
      throw StateError('Cannot start a disposed GameApp');
    }
    if (_started) return this;
    _finishPlugins();
    _started = true;
    _run(ScheduleLabel.startup, 0);
    _applyStates(0);
    for (final subApp in _subApps.values) {
      subApp.extract?.call(context, subApp.context);
      subApp.app.start();
    }
    return this;
  }

  /// Advances one frame, starting the application automatically if needed.
  void update(double frameDelta) {
    if (_disposed) {
      throw StateError('Cannot update a disposed GameApp');
    }
    start();
    final realDelta = frameDelta.clamp(0.0, maxFrameDelta).toDouble();
    final delta = context.resources.get<TimeControl>().advance(realDelta);
    _applyStates(delta);
    _run(ScheduleLabel.first, delta);
    _run(ScheduleLabel.preUpdate, delta);
    _accumulator += delta;
    while (_accumulator + 1e-12 >= fixedDelta) {
      _run(ScheduleLabel.fixedFirst, fixedDelta);
      _run(ScheduleLabel.fixedPreUpdate, fixedDelta);
      _run(ScheduleLabel.fixedUpdate, fixedDelta);
      _run(ScheduleLabel.fixedPostUpdate, fixedDelta);
      _run(ScheduleLabel.fixedLast, fixedDelta);
      _accumulator -= fixedDelta;
      if (_accumulator.abs() < 1e-12) _accumulator = 0;
    }
    context.resources.get<FixedInterpolation>().alpha = interpolationAlpha;
    _run(ScheduleLabel.update, delta);
    _run(ScheduleLabel.postUpdate, delta);
    _run(ScheduleLabel.last, delta);
    for (final subApp in _subApps.values) {
      subApp.extract?.call(context, subApp.context);
      subApp.app.update(realDelta);
    }
  }

  void applyState<T extends Object>() {
    start();
    context.resources.get<StateRegistry>().applyState<T>(
      context,
      0,
      _runStateSchedule,
    );
  }

  /// Releases resources owned by plugins. Safe to call more than once.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _finishPlugins();
    Object? firstError;
    StackTrace? firstStackTrace;
    Future<void> attempt(FutureOr<void> Function() operation) async {
      try {
        await operation();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    await attempt(() => _run(ScheduleLabel.shutdown, 0));
    for (final subApp in _subApps.values.toList(growable: false).reversed) {
      await attempt(subApp.app.dispose);
    }
    for (final plugin in _pluginOrder.reversed) {
      if (plugin is CleanableGamePlugin) {
        await attempt(() => plugin.cleanup(this));
      }
    }
    await attempt(schedules.dispose);
    final disposedResources = HashSet<Object>.identity();
    for (final resource in List<Object>.of(context.resources.values).reversed) {
      if (resource is DisposableResource && disposedResources.add(resource)) {
        await attempt(resource.dispose);
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
  }

  void _finishPlugins() {
    if (_pluginsFinished) return;
    _pluginsFinished = true;
    for (final plugin in _pluginOrder) {
      if (plugin is FinalizableGamePlugin) plugin.finish(this);
    }
    context.resources
        .get<NativeComponentBindingRegistry>()
        .validateRequirements();
  }

  void _ensureConfigurable(String operation) {
    if (_pluginsFinished || _disposed) {
      throw StateError('Cannot $operation after application startup');
    }
  }

  bool _containsApp(GameApp candidate) {
    if (identical(this, candidate)) return true;
    return _subApps.values.any((entry) => entry.app._containsApp(candidate));
  }

  void _run(ScheduleLabel label, double delta) {
    schedules.run(label, context, delta);
    context.world.flush();
  }

  void _applyStates(double delta) {
    context.resources.get<StateRegistry>().apply(
      context,
      delta,
      _runStateSchedule,
    );
  }

  void _runStateSchedule(
    ScheduleKey label,
    EngineContext stateContext,
    double delta,
  ) {
    if (!schedules.contains(label)) return;
    schedules.run(label, stateContext, delta);
    stateContext.world.flush();
  }
}

/// Fraction between the previous and current fixed simulation snapshots.
class FixedInterpolation {
  double alpha = 0;
}
