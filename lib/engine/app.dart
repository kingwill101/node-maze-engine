import 'dart:async';
import 'dart:collection';

import 'component_binding.dart';
import 'component_registry.dart';
import 'world.dart';
import 'event_binding.dart';
import 'plugin.dart';
import 'resource_binding.dart';
import 'resources.dart';
import 'system.dart';
import 'system_params.dart';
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

final class _OwnedSystemRegistration {
  const _OwnedSystemRegistration(this.schedule, this.config);
  final ScheduleKey schedule;
  final SystemConfig config;
}

final class _OwnedSetRegistration {
  const _OwnedSetRegistration(this.schedule, this.name);
  final ScheduleKey schedule;
  final String name;
}

final class _OwnedResourceRegistration {
  _OwnedResourceRegistration(this.previous, this.current);
  final Object? previous;
  Object current;
}

final class _OwnedComponentBinding {
  const _OwnedComponentBinding(this.binding, this.previousDescriptor);
  final NativeComponentBinding binding;
  final ComponentDescriptor? previousDescriptor;
}

final class _PluginContribution {
  final List<_OwnedSystemRegistration> systems = [];
  final List<_OwnedSetRegistration> sets = [];
  final List<ScheduleKey> schedules = [];
  final Map<Type, _OwnedResourceRegistration> resources = {};
  final List<_OwnedComponentBinding> components = [];
  final List<NativeResourceBinding> resourceBindings = [];
  final List<NativeEventBinding> eventBindings = [];
  final List<String> subApps = [];
}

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
  final List<String> _dynamicLoadStack = <String>[];
  final Map<String, Set<String>> _pluginDependencies = <String, Set<String>>{};
  final Map<String, _PluginContribution> _pluginContributions = {};
  final Map<String, GameSubApp> _subApps = <String, GameSubApp>{};
  GameApp? _parentApp;
  bool _started = false;
  bool _pluginsFinished = false;
  bool _pluginFinalizationStarted = false;
  int _pluginsFinishCursor = 0;
  bool _disposed = false;
  double _accumulator = 0;
  int _dynamicPluginBuildDepth = 0;

  String? get _buildingPlugin =>
      _pluginStack.isEmpty ? null : _pluginStack.last;

  _PluginContribution? get _activeContribution {
    final name = _buildingPlugin;
    return name == null ? null : _pluginContributions[name];
  }

  double get interpolationAlpha => _accumulator / fixedDelta;
  Set<String> get plugins => Set.unmodifiable(_plugins);
  List<String> get pluginOrder =>
      List.unmodifiable(_pluginOrder.map((plugin) => plugin.name));
  Map<String, Set<String>> get pluginDependencies => Map.unmodifiable({
    for (final entry in _pluginDependencies.entries)
      entry.key: Set.unmodifiable(entry.value),
  });
  GamePlugin? plugin(String name) {
    for (final plugin in _pluginOrder) {
      if (plugin.name == name) return plugin;
    }
    return null;
  }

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
    if (subApp._started ||
        subApp._pluginFinalizationStarted ||
        subApp._disposed) {
      throw StateError('Sub-app $name must be attached before it starts');
    }
    subApp._parentApp = this;
    _subApps[name] = GameSubApp(subApp, extract: extract);
    _activeContribution?.subApps.add(name);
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
      _pluginContributions.putIfAbsent(name, _PluginContribution.new);
      plugin.build(this);
      if (_started) {
        if (plugin is FinalizableGamePlugin) plugin.finish(this);
        context.resources
            .get<NativeComponentBindingRegistry>()
            .validateRequirements();
      }
      _plugins.add(name);
      _pluginOrder.add(plugin);
      _pluginDependencies[name] = dependencyNames.toSet();
      if (_started) _pluginsFinishCursor = _pluginOrder.length;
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
    final registered = schedules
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
    _activeContribution?.systems.add(
      _OwnedSystemRegistration(schedule, registered),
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

  /// Adds a declarative system and derives scheduler access from its params.
  GameApp addParameterizedSystem(
    ScheduleKey schedule,
    ParameterizedSystem system, {
    String? label,
    Set<String> before = const <String>{},
    Set<String> after = const <String>{},
    Set<String> inSets = const <String>{},
    RunCondition? runIf,
    Set<String> allowAmbiguousWith = const <String>{},
    SystemErrorHandler? onError,
  }) => addSystem(
    schedule,
    system,
    label: label,
    before: before,
    after: after,
    inSets: inSets,
    runIf: runIf,
    access: system.declaredAccess,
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
    _activeContribution?.sets.add(_OwnedSetRegistration(schedule, name));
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
    _activeContribution?.schedules.add(label);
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

  /// Runs any built-in or custom schedule with worker-safe systems in parallel.
  Future<void> runScheduleParallel(
    ScheduleKey label,
    double deltaSeconds,
  ) async {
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
    await schedules.runParallel(label, context, deltaSeconds);
    context.world.flush();
  }

  GameApp insertResource<T extends Object>(T resource) {
    final contribution = _activeContribution;
    if (contribution != null) {
      final existing = contribution.resources[T];
      if (existing == null) {
        contribution.resources[T] = _OwnedResourceRegistration(
          context.resources.maybeGetType(T),
          resource,
        );
      } else {
        existing.current = resource;
      }
    }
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
    final previous = context.world.componentRegistry.descriptor(
      binding.componentType,
    );
    context.resources.get<NativeComponentBindingRegistry>().register(
      binding,
      archive: archive,
    );
    _activeContribution?.components.add(
      _OwnedComponentBinding(binding, previous),
    );
    return this;
  }

  GameApp registerResource(NativeResourceBinding binding) {
    _ensureConfigurable('register resource ${binding.name}');
    context.resources.get<NativeResourceBindingRegistry>().register(binding);
    _activeContribution?.resourceBindings.add(binding);
    return this;
  }

  GameApp registerEvent(NativeEventBinding binding) {
    _ensureConfigurable('register event ${binding.name}');
    context.resources.get<NativeEventBindingRegistry>().register(binding);
    _activeContribution?.eventBindings.add(binding);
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

  /// Advances a frame while dispatching explicit [ParallelEngineSystem]s to
  /// workers. State transitions and startup remain synchronous lifecycle
  /// boundaries; all frame and fixed-step schedules use parallel execution.
  Future<void> updateParallel(double frameDelta) async {
    if (_disposed) {
      throw StateError('Cannot update a disposed GameApp');
    }
    start();
    final realDelta = frameDelta.clamp(0.0, maxFrameDelta).toDouble();
    final delta = context.resources.get<TimeControl>().advance(realDelta);
    _applyStates(delta);
    await _runParallel(ScheduleLabel.first, delta);
    await _runParallel(ScheduleLabel.preUpdate, delta);
    _accumulator += delta;
    while (_accumulator + 1e-12 >= fixedDelta) {
      await _runParallel(ScheduleLabel.fixedFirst, fixedDelta);
      await _runParallel(ScheduleLabel.fixedPreUpdate, fixedDelta);
      await _runParallel(ScheduleLabel.fixedUpdate, fixedDelta);
      await _runParallel(ScheduleLabel.fixedPostUpdate, fixedDelta);
      await _runParallel(ScheduleLabel.fixedLast, fixedDelta);
      _accumulator -= fixedDelta;
      if (_accumulator.abs() < 1e-12) _accumulator = 0;
    }
    context.resources.get<FixedInterpolation>().alpha = interpolationAlpha;
    await _runParallel(ScheduleLabel.update, delta);
    await _runParallel(ScheduleLabel.postUpdate, delta);
    await _runParallel(ScheduleLabel.last, delta);
    for (final subApp in _subApps.values) {
      subApp.extract?.call(context, subApp.context);
      await subApp.app.updateParallel(realDelta);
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

  /// Installs a plugin after startup and immediately runs its finish phase.
  Future<GameApp> loadPlugin(GamePlugin plugin) async {
    if (_disposed) {
      throw StateError('Cannot load a plugin into a disposed GameApp');
    }
    if (!_started) return addPlugin(plugin);
    if (_plugins.contains(plugin.name)) return this;
    final cycleStart = _dynamicLoadStack.indexOf(plugin.name);
    if (cycleStart >= 0) {
      final cycle = [..._dynamicLoadStack.sublist(cycleStart), plugin.name];
      throw StateError('Plugin dependency cycle: ${cycle.join(' -> ')}');
    }
    _dynamicLoadStack.add(plugin.name);
    try {
      if (plugin is DependentGamePlugin) {
        final dependencies = plugin.dependencies.toList(growable: false);
        final names = dependencies.map((value) => value.name).toList();
        if (names.toSet().length != names.length) {
          throw StateError(
            'Plugin ${plugin.name} declares duplicate dependencies',
          );
        }
        for (final dependency in dependencies) {
          await loadPlugin(dependency);
        }
      }
    } catch (_) {
      _dynamicLoadStack.removeLast();
      rethrow;
    }
    _dynamicPluginBuildDepth++;
    try {
      addPlugin(plugin);
    } catch (error, stackTrace) {
      if (plugin is CleanableGamePlugin) {
        try {
          await plugin.cleanup(this);
        } catch (_) {
          // Preserve the installation failure as the primary error.
        }
      }
      final contribution = _pluginContributions[plugin.name];
      if (contribution != null) {
        try {
          await _removeContribution(contribution);
        } catch (_) {
          // Preserve the installation failure as the primary error.
        }
        _pluginContributions.remove(plugin.name);
      }
      Error.throwWithStackTrace(error, stackTrace);
    } finally {
      _dynamicPluginBuildDepth--;
      _dynamicLoadStack.removeLast();
    }
    return this;
  }

  /// Unloads one plugin, optionally removing its dependent plugins first.
  Future<PluginUnloadResult> unloadPlugin(
    String name, {
    PluginUnloadPolicy policy = PluginUnloadPolicy.rejectDependents,
  }) async {
    if (_disposed) {
      throw StateError('Cannot unload a plugin from a disposed GameApp');
    }
    if (!_plugins.contains(name)) {
      throw StateError('Plugin $name is not installed');
    }
    final removed = <String>[];
    Future<void> unload(String target) async {
      final dependents = <String>[
        for (final plugin in _pluginOrder.reversed)
          if (_pluginDependencies[plugin.name]?.contains(target) ?? false)
            plugin.name,
      ];
      if (dependents.isNotEmpty &&
          policy == PluginUnloadPolicy.rejectDependents) {
        throw StateError(
          'Cannot unload plugin $target; required by ${dependents.join(', ')}',
        );
      }
      for (final dependent in dependents) {
        if (_plugins.contains(dependent)) await unload(dependent);
      }
      await _unloadOne(target);
      removed.add(target);
    }

    await unload(name);
    return PluginUnloadResult(List<String>.unmodifiable(removed));
  }

  /// Replaces a plugin after unloading its previous owned registrations.
  Future<GameApp> reloadPlugin(
    GamePlugin replacement, {
    PluginUnloadPolicy policy = PluginUnloadPolicy.rejectDependents,
  }) async {
    final previous = <String, GamePlugin>{
      for (final plugin in _pluginOrder) plugin.name: plugin,
    };
    PluginUnloadResult? unloaded;
    if (_plugins.contains(replacement.name)) {
      unloaded = await unloadPlugin(replacement.name, policy: policy);
    }
    await loadPlugin(replacement);
    if (unloaded != null && policy == PluginUnloadPolicy.cascade) {
      for (final name in unloaded.plugins.reversed) {
        if (name == replacement.name) continue;
        final plugin = previous[name];
        if (plugin != null) await loadPlugin(plugin);
      }
    }
    return this;
  }

  Future<void> _unloadOne(String name) async {
    final plugin = _pluginOrder.firstWhere((value) => value.name == name);
    final contribution = _pluginContributions[name] ?? _PluginContribution();
    _preflightContributionRemoval(name, contribution);
    if (plugin is CleanableGamePlugin) await plugin.cleanup(this);
    await _removeContribution(contribution);
    _plugins.remove(name);
    _pluginOrder.remove(plugin);
    _pluginDependencies.remove(name);
    _pluginContributions.remove(name);
    _pluginsFinishCursor = _pluginOrder.length;
  }

  void _preflightContributionRemoval(
    String plugin,
    _PluginContribution contribution,
  ) {
    final systemsBySchedule = <ScheduleKey, Set<SystemConfig>>{};
    final namesBySchedule = <ScheduleKey, Set<String>>{};
    for (final registration in contribution.systems) {
      (systemsBySchedule[registration.schedule] ??= {}).add(
        registration.config,
      );
      final label = registration.config.label;
      if (label != null) {
        (namesBySchedule[registration.schedule] ??= {}).add(label);
      }
    }
    for (final set in contribution.sets) {
      (namesBySchedule[set.schedule] ??= {}).add(set.name);
    }
    for (final entry in systemsBySchedule.entries) {
      if (schedules.isActive(entry.key)) {
        throw StateError(
          'Cannot unload plugin $plugin while schedule ${entry.key.name} runs',
        );
      }
      final ownedNames = namesBySchedule[entry.key] ?? const <String>{};
      for (final config in schedules.get(entry.key).systems) {
        if (entry.value.contains(config)) continue;
        final references = <String>{
          ...config.before,
          ...config.after,
          ...config.inSets,
        }.intersection(ownedNames);
        if (references.isNotEmpty) {
          throw StateError(
            'Cannot unload plugin $plugin; system '
            '${config.label ?? config.system.runtimeType} references '
            '${references.join(', ')}',
          );
        }
      }
    }
    final removedNames = contribution.components
        .map((value) => value.binding.name)
        .toSet();
    final componentBindings = context.resources
        .get<NativeComponentBindingRegistry>();
    for (final candidate in componentBindings.bindings) {
      if (removedNames.contains(candidate.name)) continue;
      final requirements = candidate.schema['requires'] as Map?;
      final blocked = requirements?.keys.where(removedNames.contains).toList();
      if (blocked?.isNotEmpty ?? false) {
        throw StateError(
          'Cannot unload plugin $plugin; component ${candidate.name} requires '
          '${blocked!.join(', ')}',
        );
      }
    }
    for (final owned in contribution.components) {
      if (context.world
          .queryTypes(withTypes: [owned.binding.componentType])
          .isNotEmpty) {
        throw StateError(
          'Cannot unload plugin $plugin while live entities contain '
          '${owned.binding.name}',
        );
      }
    }
    for (final entry in contribution.resources.entries) {
      final current = context.resources.maybeGetType(entry.key);
      if (current != null && !identical(current, entry.value.current)) {
        throw StateError(
          'Cannot unload plugin $plugin; resource ${entry.key} was replaced',
        );
      }
    }
  }

  Future<void> _removeContribution(_PluginContribution contribution) async {
    for (final registration in contribution.systems.reversed) {
      await schedules.get(registration.schedule).remove(registration.config);
    }
    for (final set in contribution.sets.reversed) {
      if (!schedules.get(set.schedule).removeSet(set.name)) {
        throw StateError('System set ${set.name} is still in use');
      }
    }
    for (final label in contribution.schedules.reversed) {
      await schedules.remove(label);
    }
    for (final name in contribution.subApps.reversed) {
      final subApp = _subApps.remove(name);
      if (subApp != null) {
        subApp.app._parentApp = null;
        await subApp.app.dispose();
      }
    }
    final components = context.resources.get<NativeComponentBindingRegistry>();
    final pendingComponents = contribution.components.toList();
    while (pendingComponents.isNotEmpty) {
      final index = pendingComponents.indexWhere(
        (candidate) => !pendingComponents.any(
          (other) =>
              !identical(candidate, other) &&
              ((other.binding.schema['requires'] as Map?)?.containsKey(
                    candidate.binding.name,
                  ) ??
                  false),
        ),
      );
      if (index < 0) {
        throw StateError('Plugin component requirements contain a cycle');
      }
      components.unregister(pendingComponents.removeAt(index).binding);
    }
    for (final owned in contribution.components) {
      final previous = owned.previousDescriptor;
      if (previous == null) continue;
      context.world.componentRegistry.registerType(
        previous.type,
        requires: previous.requires,
      );
    }
    final resources = context.resources.get<NativeResourceBindingRegistry>();
    for (final binding in contribution.resourceBindings.reversed) {
      resources.unregister(binding);
    }
    final events = context.resources.get<NativeEventBindingRegistry>();
    for (final binding in contribution.eventBindings.reversed) {
      events.unregister(binding);
    }
    final disposed = HashSet<Object>.identity();
    for (final entry in contribution.resources.entries.toList().reversed) {
      final current = context.resources.maybeGetType(entry.key);
      if (identical(current, entry.value.current)) {
        final value = context.resources.removeType(entry.key);
        if (value is DisposableResource && disposed.add(value)) {
          await value.dispose();
        }
        final previous = entry.value.previous;
        if (previous != null) context.resources.insertType(entry.key, previous);
      }
    }
  }

  /// Releases resources owned by plugins. Safe to call more than once.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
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

    await attempt(_finishPlugins);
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
    _pluginFinalizationStarted = true;
    while (_pluginsFinishCursor < _pluginOrder.length) {
      final plugin = _pluginOrder[_pluginsFinishCursor];
      if (plugin is FinalizableGamePlugin) plugin.finish(this);
      _pluginsFinishCursor++;
    }
    context.resources
        .get<NativeComponentBindingRegistry>()
        .validateRequirements();
    _pluginsFinished = true;
  }

  void _ensureConfigurable(String operation) {
    if ((_pluginFinalizationStarted && _dynamicPluginBuildDepth == 0) ||
        _disposed) {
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

  Future<void> _runParallel(ScheduleLabel label, double delta) async {
    await schedules.runParallel(label, context, delta);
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
