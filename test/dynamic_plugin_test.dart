import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/component_binding.dart';
import 'package:node/engine/event_binding.dart';
import 'package:node/engine/plugin.dart';
import 'package:node/engine/resource_binding.dart';
import 'package:node/engine/resources.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/system.dart';

final class _DynamicMarker {}

final class _DynamicEvent {
  const _DynamicEvent(this.value);
  final int value;
}

final class _DynamicResource implements DisposableResource {
  _DynamicResource(this.log, this.version);
  final List<String> log;
  final int version;
  int updates = 0;

  @override
  void dispose() => log.add('resource.dispose:$version');
}

final class _DynamicPlugin
    implements GamePlugin, FinalizableGamePlugin, CleanableGamePlugin {
  _DynamicPlugin(this.log, {this.version = 1});

  final List<String> log;
  final int version;

  @override
  String get name => 'dynamic.feature';

  @override
  void build(GameApp app) {
    log.add('build:$version');
    app
      ..insertResource(_DynamicResource(log, version))
      ..registerResource(
        ReflectedNativeResource<_DynamicResource>(
          name: 'dynamic_resource',
          encoder: (value) => {'updates': value.updates},
          decoder: (_) => _DynamicResource(log, version),
        ),
      )
      ..registerEvent(
        ReflectedNativeEvent<_DynamicEvent>(
          name: 'dynamic_event',
          encoder: (event) => ReflectedEventValue(payload: event.value),
          decoder: (payload, _) => _DynamicEvent((payload as num).toInt()),
        ),
      )
      ..registerComponent(
        ReflectedNativeMarker<_DynamicMarker>(
          name: 'dynamic_marker',
          create: _DynamicMarker.new,
        ),
      )
      ..addLocalSystem<int>(
        ScheduleLabel.update,
        create: () {
          log.add('local.create:$version');
          return version;
        },
        update: (context, _, local) {
          context.resources.get<_DynamicResource>().updates += local;
        },
        dispose: (local) => log.add('local.dispose:$local'),
        label: 'dynamic.update',
      );
  }

  @override
  void finish(GameApp app) => log.add('finish:$version');

  @override
  void cleanup(GameApp app) => log.add('cleanup:$version');
}

final class _NamedDependency implements GamePlugin {
  const _NamedDependency(this.name);
  @override
  final String name;
  @override
  void build(GameApp app) {}
}

final class _DependentPlugin implements DependentGamePlugin {
  const _DependentPlugin(this.name, this.dependency);
  @override
  final String name;
  final GamePlugin dependency;
  @override
  Iterable<GamePlugin> get dependencies => [dependency];
  @override
  void build(GameApp app) {}
}

final class _FailedResource {}

final class _NoopSystem implements EngineSystem {
  const _NoopSystem();
  @override
  void update(EngineContext context, double deltaSeconds) {}
}

final class _FailingDynamicPlugin implements GamePlugin, CleanableGamePlugin {
  _FailingDynamicPlugin(this.log);
  final List<String> log;
  @override
  String get name => 'dynamic.failure';
  @override
  void build(GameApp app) {
    app
      ..insertResource(_FailedResource())
      ..addSystem(
        ScheduleLabel.update,
        const _NoopSystem(),
        label: 'dynamic.failure.system',
      );
    throw StateError('expected build failure');
  }

  @override
  void cleanup(GameApp app) => log.add('failed.cleanup');
}

void main() {
  test('runtime plugin load finishes and unload removes owned state', () async {
    final log = <String>[];
    final app = GameApp()..start();
    await app.loadPlugin(_DynamicPlugin(log));

    expect(app.plugins, contains('dynamic.feature'));
    expect(log, ['build:1', 'finish:1']);
    app.update(1 / 60);
    expect(app.context.resources.get<_DynamicResource>().updates, 1);
    expect(log, contains('local.create:1'));

    final entity = app.context.world.create([_DynamicMarker()]);
    await expectLater(
      app.unloadPlugin('dynamic.feature'),
      throwsA(isA<StateError>()),
    );
    expect(app.plugins, contains('dynamic.feature'));

    app.context.world.destroy(entity);
    final result = await app.unloadPlugin('dynamic.feature');
    expect(result.plugins, ['dynamic.feature']);
    expect(app.plugins, isNot(contains('dynamic.feature')));
    expect(app.context.resources.contains<_DynamicResource>(), isFalse);
    expect(
      app.context.resources.get<NativeComponentBindingRegistry>().byName(
        'dynamic_marker',
      ),
      isNull,
    );
    expect(
      app.context.resources.get<NativeResourceBindingRegistry>().byName(
        'dynamic_resource',
      ),
      isNull,
    );
    expect(
      app.context.resources.get<NativeEventBindingRegistry>().byName(
        'dynamic_event',
      ),
      isNull,
    );
    expect(
      log,
      containsAllInOrder([
        'cleanup:1',
        'local.dispose:1',
        'resource.dispose:1',
      ]),
    );
    await app.dispose();
    expect(log.where((value) => value == 'cleanup:1'), hasLength(1));
  });

  test(
    'dependency unload rejects or cascades in dependent-first order',
    () async {
      const dependency = _NamedDependency('dependency');
      final app = GameApp()..start();
      await app.loadPlugin(const _DependentPlugin('dependent', dependency));

      await expectLater(
        app.unloadPlugin('dependency'),
        throwsA(isA<StateError>()),
      );
      final result = await app.unloadPlugin(
        'dependency',
        policy: PluginUnloadPolicy.cascade,
      );
      expect(result.plugins, ['dependent', 'dependency']);
      expect(app.plugins, isEmpty);
      await app.dispose();
    },
  );

  test(
    'runtime plugin replacement removes old systems before rebuilding',
    () async {
      final log = <String>[];
      final app = GameApp()..start();
      await app.loadPlugin(_DynamicPlugin(log));
      app.update(1 / 60);

      await app.reloadPlugin(_DynamicPlugin(log, version: 2));
      app.update(1 / 60);

      expect(app.context.resources.get<_DynamicResource>().version, 2);
      expect(app.context.resources.get<_DynamicResource>().updates, 2);
      expect(log.where((value) => value == 'cleanup:1'), hasLength(1));
      expect(log.where((value) => value == 'local.dispose:1'), hasLength(1));
      expect(
        log,
        containsAllInOrder(['build:2', 'finish:2', 'local.create:2']),
      );
      await app.dispose();
    },
  );

  test('failed runtime plugin installation rolls back contributions', () async {
    final log = <String>[];
    final app = GameApp()..start();

    await expectLater(
      app.loadPlugin(_FailingDynamicPlugin(log)),
      throwsA(isA<StateError>()),
    );

    expect(app.plugins, isNot(contains('dynamic.failure')));
    expect(app.context.resources.contains<_FailedResource>(), isFalse);
    expect(
      app.schedules
          .get(ScheduleLabel.update)
          .systems
          .where((system) => system.label == 'dynamic.failure.system'),
      isEmpty,
    );
    expect(log, ['failed.cleanup']);
    await app.dispose();
  });
}
