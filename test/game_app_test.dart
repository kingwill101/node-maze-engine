import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/component_binding.dart';
import 'package:node/engine/event_binding.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/hierarchy.dart';
import 'package:node/engine/plugin.dart';
import 'package:node/engine/resource_binding.dart';
import 'package:node/engine/resources.dart';
import 'package:node/engine/system.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/state.dart';
import 'package:node/engine/time.dart';

class _Log {
  final List<String> values = <String>[];
}

class _LogSystem implements EngineSystem {
  const _LogSystem(this.value);

  final String value;

  @override
  void update(EngineContext context, double deltaSeconds) {
    context.resources.get<_Log>().values.add(value);
  }
}

class _TestPlugin implements GamePlugin {
  const _TestPlugin();

  @override
  String get name => 'test';

  @override
  void build(GameApp app) {
    app
      ..insertResource(_Log())
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('plugin'),
        label: 'plugin',
      );
  }
}

class _NamedPlugin implements GamePlugin {
  const _NamedPlugin(this.name, this.value, this.log);

  @override
  final String name;
  final String value;
  final List<String> log;

  @override
  void build(GameApp app) => log.add(value);
}

class _DependencyPlugin implements DependentGamePlugin {
  _DependencyPlugin(this.name, this.log, [this.resolve = _noDependencies]);

  @override
  final String name;
  final List<String> log;
  final Iterable<GamePlugin> Function() resolve;

  static Iterable<GamePlugin> _noDependencies() => const [];

  @override
  Iterable<GamePlugin> get dependencies => resolve();

  @override
  void build(GameApp app) => log.add(name);
}

class _LifecyclePlugin
    implements GamePlugin, FinalizableGamePlugin, CleanableGamePlugin {
  const _LifecyclePlugin(this.name, this.log);

  @override
  final String name;
  final List<String> log;

  @override
  void build(GameApp app) {
    log.add('build:$name');
    app.addSystem(
      ScheduleLabel.shutdown,
      _ClosureSystem((_) => log.add('shutdown:$name')),
    );
  }

  @override
  void finish(GameApp app) => log.add('finish:$name');

  @override
  void cleanup(GameApp app) => log.add('cleanup:$name');
}

class _FailingFinishPlugin
    implements GamePlugin, FinalizableGamePlugin, CleanableGamePlugin {
  _FailingFinishPlugin({required this.failuresRemaining, this.log});

  int failuresRemaining;
  final List<String>? log;

  @override
  String get name => 'failing_finish';

  @override
  void build(GameApp app) => log?.add('build');

  @override
  void finish(GameApp app) {
    log?.add('finish');
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw StateError('finish failed');
    }
  }

  @override
  void cleanup(GameApp app) => log?.add('cleanup');
}

class _TrackedResource implements DisposableResource {
  int disposals = 0;

  @override
  void dispose() => disposals++;
}

class _Enabled {
  bool value = false;
}

class _MainCounter {
  int value = 0;
}

class _LocalCounter {
  _LocalCounter(this.id);

  final int id;
  int runs = 0;
}

class _ExtractedCounter {
  _ExtractedCounter(this.value);
  final int value;
}

enum _Mode { menu, playing }

class _ReflectedMarker {
  const _ReflectedMarker();
}

class _ReflectedSettings {
  const _ReflectedSettings(this.enabled);
  final bool enabled;
}

class _ReflectedSignal {
  const _ReflectedSignal(this.value);
  final int value;
}

class _StateOwned {
  const _StateOwned();
}

class _ReflectionPlugin implements GamePlugin {
  const _ReflectionPlugin();

  @override
  String get name => 'reflection-test';

  @override
  void build(GameApp app) {
    app
      ..registerComponent(
        ReflectedNativeMarker<_ReflectedMarker>(
          name: 'reflected_marker',
          create: _ReflectedMarker.new,
        ),
      )
      ..registerResource(
        ReflectedNativeResource<_ReflectedSettings>(
          name: 'reflected_settings',
          encoder: (value) => {'enabled': value.enabled},
          decoder: (value) =>
              _ReflectedSettings((value as Map)['enabled'] as bool),
        ),
      )
      ..registerEvent(
        ReflectedNativeEvent<_ReflectedSignal>(
          name: 'reflected_signal',
          encoder: (value) =>
              ReflectedEventValue(payload: {'value': value.value}),
          decoder: (payload, _) =>
              _ReflectedSignal((payload as Map)['value'] as int),
        ),
      );
  }
}

void main() {
  test('plugin groups are immutably configurable and preserve order', () {
    final log = <String>[];
    final base = PluginGroup('suite', [
      _NamedPlugin('a', 'a', log),
      _NamedPlugin('b', 'old-b', log),
      _NamedPlugin('c', 'c', log),
    ]);
    final configured = base
        .set(_NamedPlugin('b', 'new-b', log))
        .disable('a')
        .enable('a')
        .disable('c')
        .addBefore('b', _NamedPlugin('before', 'before', log))
        .addAfter('b', _NamedPlugin('after', 'after', log))
        .add(_NamedPlugin('last', 'last', log));

    final app = GameApp()..addPlugin(configured);

    expect(log, ['a', 'before', 'new-b', 'after', 'last']);
    expect(
      app.plugins,
      containsAll(['suite', 'a', 'before', 'b', 'after', 'last']),
    );
    expect(app.plugins, isNot(contains('c')));
    expect(base.plugins.map((plugin) => plugin.name), ['a', 'b', 'c']);
    expect(base.disabled, isEmpty);
    expect(
      () => base.plugins.add(_NamedPlugin('x', 'x', log)),
      throwsUnsupportedError,
    );
    expect(() => base.disable('missing'), throwsStateError);
    expect(
      () => base.add(_NamedPlugin('a', 'duplicate', log)),
      throwsStateError,
    );
  });

  test(
    'plugin groups reject invalid declarations before installing members',
    () {
      final log = <String>[];
      final duplicate = PluginGroup('suite', [
        _NamedPlugin('same', 'first', log),
        _NamedPlugin('same', 'second', log),
      ]);
      expect(() => GameApp().addPlugin(duplicate), throwsStateError);
      expect(log, isEmpty);

      final unknownDisabled = PluginGroup(
        'suite',
        [_NamedPlugin('known', 'known', log)],
        disabled: const {'missing'},
      );
      expect(() => GameApp().addPlugin(unknownDisabled), throwsStateError);
      expect(log, isEmpty);
    },
  );

  test('addPlugins installs an ordered plugin sequence', () {
    final log = <String>[];
    GameApp().addPlugins([
      _NamedPlugin('first', 'first', log),
      _NamedPlugin('second', 'second', log),
    ]);
    expect(log, ['first', 'second']);
  });

  test('plugin dependencies install once in topological lifecycle order', () {
    final log = <String>[];
    final shared = _DependencyPlugin('shared', log);
    final feature = _DependencyPlugin('feature', log, () => [shared]);
    final game = _DependencyPlugin('game', log, () => [shared, feature]);
    final app = GameApp()..addPlugin(game);

    expect(log, ['shared', 'feature', 'game']);
    expect(app.pluginOrder, ['shared', 'feature', 'game']);
    expect(app.plugins, {'shared', 'feature', 'game'});
    expect(app.pluginDependencies, {
      'shared': <String>{},
      'feature': {'shared'},
      'game': {'shared', 'feature'},
    });
  });

  test('plugin dependency cycles and duplicate edges fail before build', () {
    final log = <String>[];
    late _DependencyPlugin first;
    late _DependencyPlugin second;
    first = _DependencyPlugin('first', log, () => [second]);
    second = _DependencyPlugin('second', log, () => [first]);
    final cyclicApp = GameApp();

    expect(() => cyclicApp.addPlugin(first), throwsStateError);
    expect(log, isEmpty);
    expect(cyclicApp.plugins, isEmpty);
    expect(cyclicApp.pluginOrder, isEmpty);
    expect(
      () => GameApp().addPlugin(
        _DependencyPlugin('duplicate', log, () => [first, first]),
      ),
      throwsStateError,
    );
  });

  test(
    'custom schedules are explicit, ordered, and available as a resource',
    () {
      const combat = CustomScheduleLabel('combat_resolution');
      final log = _Log();
      final app = GameApp()
        ..insertResource(log)
        ..addSchedule(combat)
        ..addSystem(combat, const _LogSystem('damage'), label: 'damage')
        ..addSystem(combat, const _LogSystem('cleanup'), after: {'damage'});

      app.update(.01);
      expect(log.values, isEmpty, reason: 'custom schedules are not automatic');

      app.runSchedule(combat, .25);
      expect(log.values, ['damage', 'cleanup']);
      expect(app.context.resources.get<Schedules>().contains(combat), isTrue);
      expect(
        () => app.runSchedule(const CustomScheduleLabel('missing'), 0),
        throwsStateError,
      );
    },
  );

  test('manual schedules initialize the app before executing', () {
    const manual = CustomScheduleLabel('manual');
    final log = _Log();
    final app = GameApp()
      ..insertResource(log)
      ..addSchedule(manual)
      ..addSystem(ScheduleLabel.startup, const _LogSystem('startup'))
      ..addSystem(manual, const _LogSystem('manual'));

    app.runSchedule(manual, 0);

    expect(app.isStarted, isTrue);
    expect(log.values, ['startup', 'manual']);
  });

  test('manual lifecycle schedules cannot run twice or bypass disposal', () {
    final log = _Log();
    final app = GameApp()
      ..insertResource(log)
      ..addSystem(ScheduleLabel.startup, const _LogSystem('startup'));

    app.runSchedule(ScheduleLabel.startup, 0);
    app.runSchedule(ScheduleLabel.startup, 0);

    expect(log.values, ['startup']);
    expect(() => app.runSchedule(ScheduleLabel.shutdown, 0), throwsStateError);
  });

  test('custom schedule names cannot shadow built-in schedules', () {
    final app = GameApp();
    expect(
      () => app.addSchedule(const CustomScheduleLabel('update')),
      throwsStateError,
    );
    app.addSchedule(const CustomScheduleLabel('editor'));
    expect(
      () => app.addSchedule(const CustomScheduleLabel('editor')),
      throwsStateError,
    );
  });

  test('schedules report unordered declared data conflicts', () {
    final schedule = EngineSchedule();
    schedule
      ..add(
        const SystemConfig(
          system: _LogSystem('move'),
          label: 'move',
          access: SystemAccess(reads: {'velocity'}, writes: {'transform'}),
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('camera'),
          label: 'camera',
          access: SystemAccess(reads: {'transform'}),
        ),
      );

    final conflicts = schedule.ambiguities();
    expect(conflicts, hasLength(1));
    expect(conflicts.single.reason, 'components transform');
  });

  test('ordering paths and explicit exceptions resolve ambiguities', () {
    final ordered = EngineSchedule()
      ..add(
        const SystemConfig(
          system: _LogSystem('writer'),
          label: 'writer',
          before: {'middle'},
          access: SystemAccess(resourceWrites: {'time'}),
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('middle'),
          label: 'middle',
          before: {'reader'},
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('reader'),
          label: 'reader',
          access: SystemAccess(resourceReads: {'time'}),
        ),
      );
    expect(ordered.ambiguities(), isEmpty, reason: 'transitive order is safe');

    final allowed = EngineSchedule()
      ..add(
        const SystemConfig(
          system: _LogSystem('first'),
          label: 'first',
          access: SystemAccess(exclusive: true),
          allowAmbiguousWith: {'second'},
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('second'),
          label: 'second',
          access: SystemAccess(writes: {'anything'}),
        ),
      );
    expect(allowed.ambiguities(), isEmpty);
  });

  test('strict schedules reject unordered access ambiguities', () {
    const strict = CustomScheduleLabel('strict');
    final app = GameApp()
      ..insertResource(_Log())
      ..addSchedule(
        strict,
        EngineSchedule(ambiguityDetection: ScheduleAmbiguityDetection.error),
      )
      ..addSystem(
        strict,
        const _LogSystem('write'),
        label: 'write',
        access: const SystemAccess(writes: {'position'}),
      )
      ..addSystem(
        strict,
        const _LogSystem('read'),
        label: 'read',
        access: const SystemAccess(reads: {'position'}),
      );

    expect(
      () => app.runSchedule(strict, 0),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('components position'),
        ),
      ),
    );
  });

  test('execution plans batch only dependency-independent safe systems', () {
    final app = GameApp()
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('move'),
        label: 'move',
        access: const SystemAccess(writes: {'transform'}),
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('audio'),
        label: 'audio',
        access: const SystemAccess(reads: {'audio_source'}),
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('camera'),
        label: 'camera',
        access: const SystemAccess(reads: {'transform'}),
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('present'),
        label: 'present',
        after: {'move', 'camera'},
      );

    final plan = app.executionPlan(ScheduleLabel.update);
    expect(plan.map((batch) => batch.map((system) => system.label).toList()), [
      ['move', 'audio'],
      ['camera'],
      ['present'],
    ]);
  });

  test('schedule diagnostics retain runs skips failures and timings', () {
    const profile = CustomScheduleLabel('profile');
    final app = GameApp()
      ..addSchedule(profile)
      ..addSystem(profile, _ClosureSystem((_) {}), label: 'run')
      ..addSystem(
        profile,
        const _LogSystem('skip'),
        label: 'skip',
        runIf: (_) => false,
      )
      ..addSystem(
        profile,
        _ClosureSystem((_) => throw StateError('measured failure')),
        label: 'fail',
        onError: SystemErrorHandlers.continueSchedule,
      );

    app.runSchedule(profile, .25);
    app.runSchedule(profile, .25);

    final diagnostic = app.scheduleDiagnostics(profile);
    expect(diagnostic.name, 'profile');
    expect(diagnostic.runs, 2);
    expect(diagnostic.lastElapsed.inMicroseconds, isNonNegative);
    expect(diagnostic.totalElapsed.inMicroseconds, isNonNegative);
    expect(diagnostic.maxElapsed.inMicroseconds, isNonNegative);
    expect(diagnostic.systems.map((system) => system.name), [
      'run',
      'skip',
      'fail',
    ]);
    expect(diagnostic.systems[0].runs, 2);
    expect(diagnostic.systems[0].skips, 0);
    expect(diagnostic.systems[1].runs, 0);
    expect(diagnostic.systems[1].skips, 2);
    expect(diagnostic.systems[2].runs, 2);
    expect(diagnostic.systems[2].failures, 2);

    app.clearScheduleDiagnostics(profile);
    final cleared = app.scheduleDiagnostics(profile);
    expect(cleared.runs, 0);
    expect(cleared.systems.every((system) => system.runs == 0), isTrue);
  });

  test('exclusive systems receive their own execution batch', () {
    final schedule = EngineSchedule()
      ..add(
        const SystemConfig(
          system: _LogSystem('read'),
          label: 'read',
          access: SystemAccess(reads: {'position'}),
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('exclusive'),
          label: 'exclusive',
          access: SystemAccess(exclusive: true),
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('sound'),
          label: 'sound',
          access: SystemAccess(reads: {'sound'}),
        ),
      );

    expect(
      schedule.executionBatches().map(
        (batch) => batch.map((system) => system.label).toList(),
      ),
      [
        ['read', 'sound'],
        ['exclusive'],
      ],
    );
  });

  test('compiled schedule plans are cached and structurally invalidated', () {
    final schedule = EngineSchedule()
      ..add(const SystemConfig(system: _LogSystem('first'), label: 'first'));

    final initial = schedule.compile();
    expect(schedule.compile(), same(initial));
    expect(schedule.executionBatches(), same(initial.batches));
    expect(schedule.ambiguities(), same(initial.ambiguities));

    schedule.add(
      const SystemConfig(system: _LogSystem('second'), label: 'second'),
    );
    final afterSystem = schedule.compile();
    expect(afterSystem, isNot(same(initial)));
    expect(afterSystem.ordered, hasLength(2));

    schedule.configureSet(const SystemSetConfig(name: 'gameplay'));
    final afterSet = schedule.compile();
    expect(afterSet, isNot(same(afterSystem)));
    expect(schedule.compile(), same(afterSet));
  });

  test('schedule registration snapshots externally mutable declarations', () {
    final before = <String>{'reader'};
    final writes = <String>{'position'};
    final memberships = <String>{'simulation'};
    final setBefore = <String>{'presentation'};
    final schedule = EngineSchedule()
      ..add(
        SystemConfig(
          system: const _LogSystem('writer'),
          label: 'writer',
          before: before,
          inSets: memberships,
          access: SystemAccess(writes: writes),
        ),
      )
      ..configureSet(SystemSetConfig(name: 'simulation', before: setBefore))
      ..add(
        const SystemConfig(
          system: _LogSystem('reader'),
          label: 'reader',
          access: SystemAccess(reads: {'position'}),
        ),
      )
      ..add(
        const SystemConfig(
          system: _LogSystem('presentation'),
          label: 'presentation',
        ),
      );

    before.clear();
    writes
      ..clear()
      ..add('velocity');
    memberships.clear();
    setBefore.clear();

    final registered = schedule.systems.first;
    expect(registered.before, {'reader'});
    expect(registered.inSets, {'simulation'});
    expect(registered.access.writes, {'position'});
    expect(schedule.sets.single.before, {'presentation'});
    expect(() => registered.before.add('other'), throwsUnsupportedError);
    expect(() => registered.access.writes.clear(), throwsUnsupportedError);
    expect(schedule.ambiguities(), isEmpty, reason: 'writer remains ordered');
    expect(schedule.compile().ordered.map((system) => system.label), [
      'writer',
      'reader',
      'presentation',
    ]);
  });

  test('custom schedules reject recursive execution', () {
    const recursive = CustomScheduleLabel('recursive');
    final app = GameApp()
      ..addSchedule(recursive)
      ..addSystem(
        recursive,
        _ClosureSystem((context) {
          context.resources.get<Schedules>().run(recursive, context, 0);
        }),
      );

    expect(() => app.runSchedule(recursive, 0), throwsStateError);
  });

  test(
    'system local state is lazy, isolated per registration, and disposed',
    () async {
      final created = <int>[];
      final disposed = <int>[];
      final observations = <String>[];
      var nextId = 0;
      final system = LocalSystem<_LocalCounter>(
        create: () {
          final value = _LocalCounter(++nextId);
          created.add(value.id);
          return value;
        },
        update: (_, _, local) {
          local.runs++;
          observations.add('${local.id}:${local.runs}');
        },
        dispose: (local) => disposed.add(local.id),
      );
      final app = GameApp()
        ..addSystem(ScheduleLabel.update, system, label: 'first')
        ..addSystem(ScheduleLabel.update, system, label: 'second');

      expect(created, isEmpty, reason: 'locals initialize on the first run');
      app.update(.016);
      app.update(.016);

      expect(created, [1, 2]);
      expect(observations, ['1:1', '2:1', '1:2', '2:2']);
      await app.dispose();
      expect(disposed, [2, 1], reason: 'locals dispose in reverse order');
    },
  );

  test('system error boundaries may continue a schedule', () {
    final log = <String>[];
    late SystemFailure failure;
    final app = GameApp()
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((_) => throw StateError('broken system')),
        label: 'fallible',
        onError: (value) {
          failure = value;
          log.add('handled');
          return SystemErrorDirective.continueSchedule;
        },
      )
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((_) => log.add('next')),
        label: 'next',
        after: {'fallible'},
      );

    app.update(.25);

    expect(log, ['handled', 'next']);
    expect(failure.name, 'fallible');
    expect(failure.deltaSeconds, .25);
    expect(failure.system, isA<_ClosureSystem>());
    expect(failure.error, isA<StateError>());
    expect(failure.stackTrace, isNot(StackTrace.empty));
    expect(failure.context, same(app.context));
  });

  test('fallback system error handlers yield to registration overrides', () {
    final log = <String>[];
    final app = GameApp()
      ..setErrorHandler(SystemErrorHandlers.continueSchedule)
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((_) => throw StateError('fallback failure')),
        label: 'fallback',
      )
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((_) => log.add('continued')),
        label: 'continued',
        after: {'fallback'},
      );

    app.update(.1);
    expect(log, ['continued']);

    final overridden = GameApp()
      ..setErrorHandler(SystemErrorHandlers.continueSchedule)
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((_) => throw StateError('override failure')),
        onError: SystemErrorHandlers.propagate,
      );
    expect(() => overridden.update(.1), throwsStateError);
  });

  test(
    'sub-apps extract into isolated worlds and advance after the parent',
    () {
      final order = <String>[];
      final child = GameApp()
        ..insertResource(order)
        ..addSystem(
          ScheduleLabel.update,
          _ClosureSystem((context) {
            order.add(
              'sub:${context.resources.get<_ExtractedCounter>().value}',
            );
          }),
        );
      final parent = GameApp()
        ..insertResource(_MainCounter())
        ..addSystem(
          ScheduleLabel.update,
          _ClosureSystem((context) {
            context.resources.getMut<_MainCounter>().value++;
            order.add('main');
          }),
        )
        ..addSubApp(
          'render',
          child,
          extract: (main, render) {
            final value = main.resources.get<_MainCounter>().value;
            render.resources.insert(_ExtractedCounter(value));
            order.add('extract:$value');
          },
        );

      parent.update(.01);
      parent.update(.01);

      expect(order, [
        'extract:0',
        'main',
        'extract:1',
        'sub:1',
        'main',
        'extract:2',
        'sub:2',
      ]);
      expect(parent.context.resources.contains<_ExtractedCounter>(), isFalse);
      expect(parent.subApp('render').context, same(child.context));
      expect(parent.subApps.keys, ['render']);
    },
  );

  test('sub-app topology rejects duplicates, started apps, and cycles', () {
    final parent = GameApp();
    final child = GameApp();
    parent.addSubApp('child', child);

    expect(() => parent.addSubApp('child', GameApp()), throwsStateError);
    expect(() => child.addSubApp('parent', parent), throwsStateError);
    expect(() => GameApp().addSubApp('shared', child), throwsStateError);
    expect(() => GameApp().addSubApp('', GameApp()), throwsArgumentError);

    final started = GameApp()..update(0);
    expect(() => GameApp().addSubApp('started', started), throwsStateError);
  });

  test('sub-apps shut down in reverse order before parent cleanup', () async {
    final log = <String>[];
    final parent = GameApp()
      ..addPlugin(_LifecyclePlugin('parent', log))
      ..addSubApp('first', GameApp()..addPlugin(_LifecyclePlugin('first', log)))
      ..addSubApp(
        'second',
        GameApp()..addPlugin(_LifecyclePlugin('second', log)),
      );

    parent.update(0);
    log.clear();
    await parent.dispose();

    expect(log, [
      'shutdown:parent',
      'shutdown:second',
      'cleanup:second',
      'shutdown:first',
      'cleanup:first',
      'cleanup:parent',
    ]);
  });

  test('plugins are idempotent and install systems and resources', () {
    final app = GameApp()..addPlugin(const _TestPlugin());
    app.addPlugin(const _TestPlugin()).update(.01);

    expect(app.plugins, {'test'});
    expect(app.context.resources.get<_Log>().values, ['plugin']);
  });

  test('plugins fluently register all reflected ECS type kinds', () {
    final app = GameApp()..addPlugin(const _ReflectionPlugin());

    expect(
      app.context.resources.get<NativeComponentBindingRegistry>().byName(
        'reflected_marker',
      ),
      isNotNull,
    );
    expect(
      app.context.resources.get<NativeResourceBindingRegistry>().byName(
        'reflected_settings',
      ),
      isNotNull,
    );
    expect(
      app.context.resources.get<NativeEventBindingRegistry>().byName(
        'reflected_signal',
      ),
      isNotNull,
    );

    app.update(0);
    expect(
      () => app.registerComponent(
        ReflectedNativeMarker<_ReflectedMarker>(
          name: 'late_marker',
          create: _ReflectedMarker.new,
        ),
      ),
      throwsStateError,
    );
  });

  test(
    'plugins finish forward and clean up after shutdown in reverse',
    () async {
      final log = <String>[];
      final app = GameApp()
        ..addPlugin(_LifecyclePlugin('first', log))
        ..addPlugin(_LifecyclePlugin('second', log));

      app.update(.01);
      await app.dispose();
      await app.dispose();

      expect(log, [
        'build:first',
        'build:second',
        'finish:first',
        'finish:second',
        'shutdown:first',
        'shutdown:second',
        'cleanup:second',
        'cleanup:first',
      ]);
      expect(() => app.update(.01), throwsStateError);
      expect(
        () => app.addPlugin(_LifecyclePlugin('late', log)),
        throwsStateError,
      );
    },
  );

  test('failed plugin finalization cannot be bypassed by retrying start', () {
    final plugin = _FailingFinishPlugin(failuresRemaining: 1);
    final app = GameApp()..addPlugin(plugin);

    expect(app.start, throwsStateError);
    expect(app.isStarted, isFalse);
    expect(() => app.addPlugin(const _TestPlugin()), throwsStateError);

    expect(app.start(), same(app));
    expect(app.isStarted, isTrue);
  });

  test('dispose still cleans up when plugin finalization fails', () async {
    final log = <String>[];
    final app = GameApp()
      ..addPlugin(_FailingFinishPlugin(failuresRemaining: 2, log: log));

    await expectLater(app.dispose(), throwsStateError);

    expect(app.isDisposed, isTrue);
    expect(log, ['build', 'finish', 'cleanup']);
    await app.dispose();
    expect(log, ['build', 'finish', 'cleanup']);
  });

  test(
    'shutdown releases every unique resource after a system error',
    () async {
      final resource = _TrackedResource();
      final app = GameApp()
        ..insertResource<_TrackedResource>(resource)
        ..insertResource<Object>(resource)
        ..addSystem(
          ScheduleLabel.shutdown,
          _ClosureSystem((_) => throw StateError('shutdown failed')),
        );

      await expectLater(app.dispose(), throwsStateError);

      expect(resource.disposals, 1);
      await app.dispose();
      expect(resource.disposals, 1);
    },
  );

  test('schedules respect lifecycle and explicit ordering', () {
    final log = _Log();
    final app = GameApp(fixedDelta: .1)
      ..insertResource(log)
      ..addSystem(ScheduleLabel.startup, const _LogSystem('startup'))
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const _LogSystem('physics'),
        label: 'physics',
        after: {'input'},
      )
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const _LogSystem('input'),
        label: 'input',
      )
      ..addSystem(ScheduleLabel.update, const _LogSystem('update'));

    app.update(.25);
    app.update(.01);

    expect(log.values, [
      'startup',
      'input',
      'physics',
      'input',
      'physics',
      'update',
      'update',
    ]);
  });

  test('start initializes startup and state without running a frame', () {
    final log = _Log();
    final app = GameApp()
      ..insertResource(log)
      ..initState(_Mode.menu)
      ..addSystem(ScheduleLabel.startup, const _LogSystem('startup'))
      ..addSystem(OnEnter(_Mode.menu), const _LogSystem('enter'))
      ..addSystem(ScheduleLabel.first, const _LogSystem('first'))
      ..addSystem(ScheduleLabel.update, const _LogSystem('update'));

    expect(app.isStarted, isFalse);
    expect(app.start(), same(app));
    expect(app.isStarted, isTrue);
    expect(log.values, ['startup', 'enter']);

    app.start();
    expect(log.values, ['startup', 'enter']);

    app.update(0);
    expect(log.values, ['startup', 'enter', 'first', 'update']);
  });

  test('start extracts and initializes each sub-app exactly once', () {
    final order = <String>[];
    final parent = GameApp()
      ..addSystem(
        ScheduleLabel.startup,
        _ClosureSystem((_) => order.add('parent:start')),
      )
      ..addSubApp(
        'render',
        GameApp()..addSystem(
          ScheduleLabel.startup,
          _ClosureSystem((_) => order.add('child:start')),
        ),
        extract: (_, _) => order.add('extract'),
      );

    parent.start().start();

    expect(order, ['parent:start', 'extract', 'child:start']);
    expect(parent.subApp('render').app.isStarted, isTrue);
  });

  test('start rejects disposed applications', () async {
    final app = GameApp();
    await app.dispose();

    expect(app.isDisposed, isTrue);
    expect(app.start, throwsStateError);
  });

  test('application exit requests are deterministic and host-consumable', () {
    final app = GameApp();

    expect(app.lifecycle.exitRequested, isFalse);
    expect(app.requestExit(reason: 'return to hub'), isTrue);
    expect(app.requestExit(code: 2, reason: 'late failure'), isFalse);
    expect(app.lifecycle.exit?.code, 0);
    expect(app.lifecycle.exit?.reason, 'return to hub');
    expect(app.lifecycle.takeExit()?.reason, 'return to hub');
    expect(app.lifecycle.exitRequested, isFalse);
    expect(app.requestExit(code: 2), isTrue);
    expect(app.lifecycle.exit?.isSuccess, isFalse);
  });

  test('system sets order phases and combine shared run conditions', () {
    final log = _Log();
    final enabled = _Enabled();
    final app = GameApp()
      ..insertResource(log)
      ..insertResource(enabled)
      ..configureSet(
        ScheduleLabel.update,
        'simulation',
        before: {'render'},
        runIf: (context) => context.resources.get<_Enabled>().value,
      )
      ..configureSet(ScheduleLabel.update, 'gameplay')
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('move'),
        label: 'move',
        inSets: {'simulation', 'gameplay'},
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('animate'),
        label: 'animate',
        inSets: {'simulation'},
        after: {'move'},
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('render'),
        label: 'render',
      );

    app.update(.01);
    expect(log.values, ['render']);
    enabled.value = true;
    app.update(.01);
    expect(log.values, ['render', 'move', 'animate', 'render']);
  });

  test('system set configuration rejects duplicates and empty-set cycles', () {
    final duplicate = GameApp()
      ..configureSet(ScheduleLabel.update, 'simulation');
    expect(
      () => duplicate.configureSet(ScheduleLabel.update, 'simulation'),
      throwsStateError,
    );

    final cyclic = GameApp()
      ..configureSet(ScheduleLabel.update, 'a', before: {'b'})
      ..configureSet(ScheduleLabel.update, 'b', before: {'a'});
    expect(() => cyclic.update(.01), throwsStateError);
  });

  test('run conditions compose and retain independent evaluation state', () {
    final context = EngineContext();
    var evaluations = 0;
    final mutable = <RunCondition>[
      (_) {
        evaluations++;
        return true;
      },
    ];
    final all = RunConditions.all(mutable);
    mutable.clear();

    expect(all(context), isTrue, reason: 'composition snapshots its inputs');
    expect(evaluations, 1);
    expect(RunConditions.all(const [])(context), isTrue);
    expect(RunConditions.any(const [])(context), isFalse);
    expect(RunConditions.not((_) => false)(context), isTrue);

    final once = RunConditions.once();
    expect([once(context), once(context)], [true, false]);

    final every = RunConditions.every(3, offset: 1);
    expect(
      [for (var index = 0; index < 5; index++) every(context)],
      [false, true, false, false, true],
    );
    expect(() => RunConditions.every(0), throwsArgumentError);
    expect(() => RunConditions.every(2, offset: 2), throwsArgumentError);
  });

  test('commands defer structural mutations until schedule boundaries', () {
    final app = GameApp();
    late final int reserved;
    app.addSystem(
      ScheduleLabel.update,
      _ClosureSystem((context) {
        final entity = context.commands.spawn([_Log()]);
        reserved = entity.id;
        expect(context.world.isAlive(entity), isFalse);
      }),
    );

    app.update(.01);

    expect(app.context.world.entityCount, 1);
    expect(app.context.world.entities.single.id, reserved);
  });

  test('apply deferred exposes earlier commands to later systems', () {
    const synchronize = 'apply_spawn_commands';
    var observed = 0;
    final app = GameApp()
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((context) => context.commands.spawn([_Log()])),
        label: 'spawn',
        before: {synchronize},
      )
      ..addApplyDeferred(
        ScheduleLabel.update,
        label: synchronize,
        before: {'observe'},
      )
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((context) {
          observed = context.world.query<_Log>().length;
        }),
        label: 'observe',
        access: const SystemAccess(reads: {'_Log'}),
      );

    app.update(.01);

    expect(observed, 1);
    expect(
      app.scheduleDiagnostics(ScheduleLabel.update).systems[1].name,
      synchronize,
    );
  });

  test('typed state transitions are deferred and emitted as events', () {
    final app = GameApp()..initState(_Mode.menu);
    StateTransition<_Mode>? observed;
    app.context.events.on<StateTransition<_Mode>>((event) => observed = event);
    app.context.resources.get<StateMachine<_Mode>>().setNext(_Mode.playing);

    app.applyState<_Mode>();

    expect(observed?.from, _Mode.menu);
    expect(observed?.to, _Mode.playing);
  });

  test('typed states run automatic enter exit and transition schedules', () {
    final log = _Log();
    final app = GameApp()
      ..insertResource(log)
      ..initState(_Mode.menu)
      ..addSystem(OnEnter(_Mode.menu), const _LogSystem('enter:menu'))
      ..addSystem(OnExit(_Mode.menu), const _LogSystem('exit:menu'))
      ..addSystem(
        const OnTransition(_Mode.menu, _Mode.playing),
        const _LogSystem('transition:menu->playing'),
      )
      ..addSystem(OnEnter(_Mode.playing), const _LogSystem('enter:playing'))
      ..addSystem(
        ScheduleLabel.update,
        _ClosureSystem((context) {
          context.resources.get<StateMachine<_Mode>>().setNext(_Mode.playing);
        }),
        label: 'request-playing',
        runIf: inState(_Mode.menu),
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('playing'),
        label: 'playing',
        runIf: inState(_Mode.playing),
      );

    app.update(.01);
    expect(log.values, ['enter:menu']);

    app.update(.01);
    expect(log.values, [
      'enter:menu',
      'exit:menu',
      'transition:menu->playing',
      'enter:playing',
      'playing',
    ]);
  });

  test('state initialization and schedule keys are type safe', () {
    final app = GameApp()..initState(_Mode.menu);

    expect(() => app.initState(_Mode.playing), throwsStateError);
    expect(OnEnter(_Mode.menu), OnEnter(_Mode.menu));
    expect(OnEnter(_Mode.menu), isNot(OnExit(_Mode.menu)));
    expect(
      const OnTransition(_Mode.menu, _Mode.playing),
      const OnTransition(_Mode.menu, _Mode.playing),
    );
  });

  test('state-scoped entities survive exit systems then despawn', () {
    final app = GameApp()
      ..initState(_Mode.menu)
      ..addSystem(
        OnEnter(_Mode.menu),
        _ClosureSystem((context) {
          context.commands.spawnScoped(_Mode.menu, const [_StateOwned()]);
        }),
      )
      ..addSystem(
        OnExit(_Mode.menu),
        _ClosureSystem((context) {
          expect(context.world.query<_StateOwned>(), hasLength(1));
        }),
      );

    app.update(0);
    expect(app.context.world.query<_StateOwned>(), hasLength(1));

    app.context.resources.get<StateMachine<_Mode>>().setNext(_Mode.playing);
    app.update(0);
    expect(app.context.world.query<_StateOwned>(), isEmpty);
  });

  test('state-scoped ownership recursively removes unscoped descendants', () {
    late Entity root;
    late Entity child;
    late Entity grandchild;
    final app = GameApp()
      ..initState(_Mode.menu)
      ..addSystem(
        OnEnter(_Mode.menu),
        _ClosureSystem((context) {
          root = context.commands.spawnScoped(_Mode.menu, const [
            _StateOwned(),
          ]).id;
          child = context.commands.spawn([Parent(root)]);
          grandchild = context.commands.spawn([Parent(child)]);
        }),
      );

    app.update(0);
    expect(app.context.world.isAlive(grandchild), isTrue);

    app.context.resources.get<StateMachine<_Mode>>().setNext(_Mode.playing);
    app.update(0);

    expect(app.context.world.isAlive(root), isFalse);
    expect(app.context.world.isAlive(child), isFalse);
    expect(app.context.world.isAlive(grandchild), isFalse);
  });

  test('time scaling and pause control fixed schedule consumption', () {
    final log = _Log();
    final app = GameApp(fixedDelta: .1)
      ..insertResource(log)
      ..addSystem(ScheduleLabel.fixedUpdate, const _LogSystem('fixed'));
    final time = app.context.resources.get<TimeControl>();
    time.relativeSpeed = .5;

    app.update(.2);
    expect(log.values, ['fixed']);
    expect(time.delta, .1);
    expect(time.elapsed, .1);
    expect(time.unscaledElapsed, .2);

    time.pause();
    app.update(.2);
    expect(log.values, ['fixed']);
    expect(time.delta, 0);
    expect(time.unscaledElapsed, .4);

    time
      ..relativeSpeed = 2
      ..resume();
    app.update(.1);
    expect(log.values, ['fixed', 'fixed', 'fixed']);
    expect(time.elapsed, closeTo(.3, 1e-10));
  });

  test('dependency cycles and missing labels fail loudly', () {
    final missing = GameApp()
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('a'),
        label: 'a',
        after: {'missing'},
      );
    expect(() => missing.update(.01), throwsStateError);

    final cycle = GameApp()
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('a'),
        label: 'a',
        after: {'b'},
      )
      ..addSystem(
        ScheduleLabel.update,
        const _LogSystem('b'),
        label: 'b',
        after: {'a'},
      );
    expect(() => cycle.update(.01), throwsStateError);
  });
}

class _ClosureSystem implements EngineSystem {
  const _ClosureSystem(this.callback);

  final void Function(EngineContext context) callback;

  @override
  void update(EngineContext context, double deltaSeconds) => callback(context);
}
