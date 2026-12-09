import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/assets/assets.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/hot_reload.dart';
import 'package:node/engine/plugin.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/system.dart';

final class _Counter {
  _Counter(this.value);
  int value;
}

final class _PluginVersion {
  const _PluginVersion(this.value);
  final int value;
}

final class _VersionSystem implements EngineSystem {
  const _VersionSystem();
  @override
  void update(EngineContext context, double deltaSeconds) {}
}

final class _ReloadablePlugin implements GamePlugin {
  const _ReloadablePlugin(this.version, {this.invalid = false});
  final int version;
  final bool invalid;

  @override
  String get name => 'test.reloadable';

  @override
  void build(GameApp app) {
    app
      ..insertResource(_PluginVersion(version))
      ..addSystem(
        ScheduleLabel.update,
        const _VersionSystem(),
        label: 'version.$version',
        before: invalid ? {'missing.system'} : const {},
      );
  }
}

void main() {
  test('reload plans dependencies and reports successful revisions', () async {
    final app = GameApp()
      ..addPlugin(const AssetPlugin())
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final coordinator = app.context.resources.get<HotReloadCoordinator>();
    final order = <String>[];
    coordinator.registerDriver('test', (context, payload) {
      order.add(payload! as String);
      return null;
    });

    final report = await coordinator.reload([
      HotReloadTarget(
        id: 'render',
        kind: 'test',
        payload: 'render',
        after: ['logic'],
      ),
      HotReloadTarget(id: 'logic', kind: 'test', payload: 'logic'),
    ]);

    expect(order, ['logic', 'render']);
    expect(report.revision, 1);
    expect(report.targets.map((target) => target.id), ['logic', 'render']);
    expect(coordinator.history, [report]);
    await app.dispose();
  });

  test('failed reload reverses actions and restores the world', () async {
    final app = GameApp()
      ..addPlugin(const AssetPlugin())
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final entity = app.context.world.create([_Counter(1)]);
    final coordinator = app.context.resources.get<HotReloadCoordinator>();
    final external = <String>[];
    coordinator.registerDriver('test', (context, payload) {
      if (payload == 'fail') throw StateError('reload failed');
      context.engine.world.get<_Counter>(entity).value = 99;
      external.add('applied');
      return () => external.add('rolled-back');
    });

    await expectLater(
      coordinator.reload(
        [
          HotReloadTarget(id: 'first', kind: 'test'),
          HotReloadTarget(
            id: 'second',
            kind: 'test',
            payload: 'fail',
            after: ['first'],
          ),
        ],
        cloneComponent: (key, value) =>
            value is _Counter ? _Counter(value.value) : value,
      ),
      throwsA(isA<HotReloadFailure>()),
    );

    expect(app.context.world.get<_Counter>(entity).value, 1);
    expect(external, ['applied', 'rolled-back']);
    expect(coordinator.isReloading, isFalse);
    await app.dispose();
  });

  test('asset targets reload paths through the shared pipeline', () async {
    final source = MemoryAssetSource({'story.lua': utf8.encode('return 1')});
    final app = GameApp()
      ..addPlugin(AssetPlugin(source: source))
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final assets = app.context.resources.get<AssetServer>();
    final handle = assets.load<TextAsset>('story.lua');
    expect((await assets.wait(handle)).text, 'return 1');
    source.assets['story.lua'] = utf8.encode('return 2');

    await app.context.resources.get<HotReloadCoordinator>().reload([
      HotReloadTarget.asset('story.lua', kind: HotReloadKind.script),
    ]);

    expect(assets.get(handle)?.text, 'return 2');
    await app.dispose();
  });

  test('multi-asset plans roll back earlier successful replacements', () async {
    final values = <String, String>{'first.txt': 'one', 'second.txt': 'two'};
    final source = CallbackAssetSource((path) {
      final value = values[path]!;
      if (value == 'invalid') throw StateError('invalid asset');
      return utf8.encode(value);
    });
    final app = GameApp()
      ..addPlugin(AssetPlugin(source: source))
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final assets = app.context.resources.get<AssetServer>();
    final first = assets.load<TextAsset>('first.txt');
    final second = assets.load<TextAsset>('second.txt');
    await Future.wait([assets.wait(first), assets.wait(second)]);
    values
      ..['first.txt'] = 'changed'
      ..['second.txt'] = 'invalid';

    await expectLater(
      app.context.resources.get<HotReloadCoordinator>().reload([
        HotReloadTarget.asset('first.txt'),
        HotReloadTarget.asset('second.txt', after: ['asset:first.txt']),
      ]),
      throwsA(isA<HotReloadFailure>()),
    );

    expect(assets.get(first)?.text, 'one');
    expect(assets.get(second)?.text, 'two');
    expect(assets.state(first), AssetLoadState.loaded);
    expect(assets.state(second), AssetLoadState.loaded);
    await app.dispose();
  });

  test('invalid plans fail before executing drivers', () async {
    final app = GameApp()
      ..addPlugin(const AssetPlugin())
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final coordinator = app.context.resources.get<HotReloadCoordinator>();
    var calls = 0;
    coordinator.registerDriver('test', (_, _) {
      calls++;
      return null;
    });

    expect(
      () => coordinator.reload([
        HotReloadTarget(id: 'a', kind: 'test', after: ['b']),
        HotReloadTarget(id: 'b', kind: 'test', after: ['a']),
      ]),
      throwsStateError,
    );
    expect(calls, 0);
    await app.dispose();
  });

  test(
    'invalid replacement system graph restores the previous plugin',
    () async {
      final app = GameApp()
        ..addPlugin(const AssetPlugin())
        ..addPlugin(const HotReloadPlugin())
        ..addPlugin(const _ReloadablePlugin(1))
        ..start();
      final coordinator = app.context.resources.get<HotReloadCoordinator>();

      await expectLater(
        coordinator.reload([
          HotReloadTarget.plugin(const _ReloadablePlugin(2, invalid: true)),
        ]),
        throwsA(isA<HotReloadFailure>()),
      );

      expect(app.context.resources.get<_PluginVersion>().value, 1);
      expect(app.plugin('test.reloadable'), isA<_ReloadablePlugin>());
      expect(
        app.schedules.get(ScheduleLabel.update).compile().ordered,
        hasLength(1),
      );
      await app.dispose();
    },
  );

  test('failed migrations compensate earlier migrations in reverse', () async {
    final app = GameApp()
      ..addPlugin(const AssetPlugin())
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final coordinator = app.context.resources.get<HotReloadCoordinator>();
    final effects = <String>[];
    final phases = <HotReloadPhase>[];
    app.context.events.on<HotReloadEvent>((event) => phases.add(event.phase));
    coordinator.registerMigration('first', (_, _) {
      effects.add('first');
      return () => effects.add('undo-first');
    });
    coordinator.registerMigration('second', (_, _) {
      effects.add('second');
      throw StateError('migration failed');
    });

    await expectLater(
      coordinator.reload(const []),
      throwsA(isA<HotReloadFailure>()),
    );

    expect(effects, ['first', 'second', 'undo-first']);
    expect(phases, [
      HotReloadPhase.started,
      HotReloadPhase.migrating,
      HotReloadPhase.migrating,
      HotReloadPhase.rollingBack,
      HotReloadPhase.failed,
    ]);
    expect(coordinator.diagnostics.failures, 1);
    expect(coordinator.lastFailure?.cause, isA<StateError>());
    await app.dispose();
  });

  test('successful report history is bounded', () async {
    final app = GameApp()
      ..addPlugin(const AssetPlugin())
      ..start();
    final coordinator = HotReloadCoordinator(app, maxHistory: 2);

    await coordinator.reload(const []);
    await coordinator.reload(const []);
    await coordinator.reload(const []);

    expect(coordinator.history.map((report) => report.revision), [2, 3]);
    expect(coordinator.diagnostics.completed, 2);
    expect(coordinator.diagnostics.revision, 3);
    expect(coordinator.diagnostics.failures, 0);
    await app.dispose();
  });
}
