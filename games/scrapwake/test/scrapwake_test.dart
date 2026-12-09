import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:node/game/components.dart';
import 'package:scrapwake/session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScrapwakeSession session;
  setUp(() async {
    session = await ScrapwakeSession.load(
      File('assets/scrapwake.lua').readAsStringSync(),
    );
  });
  tearDown(() async => session.dispose());
  const bodyKey = RuntimeComponentKey('node.lua', 'scrap_body');
  void state(Map<String, Object> changes) {
    session.app.context.resources.get<ScriptResources>().insert('scrapwake', {
      ...session.status,
      ...changes,
    });
  }

  Entity fixture(String kind, {double x = 0, double z = 0, int value = 0}) {
    final world = session.app.context.world;
    final data = <String, Object?>{
      'kind': kind,
      'x': x,
      'z': z,
      'vx': 0.0,
      'vz': 0.0,
      'hp': 1,
      'life': 60.0,
      'cooldown': 10.0,
      'value': value,
    };
    final entity = world.create([
      LocalTransform(),
      ScriptComponents({'scrap_body': data}),
    ]);
    return entity;
  }

  test('Lua installs the complete game plugin graph and arena', () {
    expect(session.status['phase'], 'title');
    expect(session.app.context.world.entityCount, greaterThan(20));
    final plugins = session.app.context.resources.get<ScriptResources>().get(
      'scrapwake.plugins',
    ) as Map;
    expect(
      plugins.values,
      containsAll([
        'scrapwake.input',
        'scrapwake.arena',
        'scrapwake.progression',
        'scrapwake.combat',
        'scrapwake.game',
      ]),
    );
  });
  test('launch, movement, and firing are driven by Lua systems', () async {
    session.tap('Enter');
    await session.tick();
    expect(session.status['phase'], 'dock');
    session.tap('Enter');
    await session.tick();
    expect(session.status['phase'], 'combat');
    final player = Entity((session.status['player'] as num).toInt());
    final buttons = session.app.context.resources.get<ButtonInput<String>>();
    buttons.press('KeyD');
    buttons.press('Space');
    for (var i = 0; i < 10; i++) {
      await session.tick();
    }
    buttons.releaseAll();
    expect(
      session.app.context.world.get<LocalTransform>(player).translation.x,
      greaterThan(0),
    );
    expect(session.status['shot'], greaterThan(0));
    final beforeDash = session.app.context.world
        .get<LocalTransform>(player)
        .translation
        .x;
    session.tap('ShiftLeft');
    await session.tick();
    expect(
      session.app.context.world.get<LocalTransform>(player).translation.x,
      greaterThan(beforeDash + 2.9),
    );
    expect(session.status['shield'], greaterThan(0));
    state({'spawn_clock': 0, 'remaining': 4});
    await session.tick();
    expect(session.status['remaining'], 3);
    expect(
      session.app.context.world
          .queryComponentKeys(withKeys: [bodyKey])
          .map(
            (e) =>
                (session.app.context.world.getRuntime(e, bodyKey)
                    as Map)['kind'],
          ),
      contains('gunner'),
    );
    session.app.context.world.validateStorage();
  });
  test('heavy rockets consume ammunition and damage clustered boats', () async {
    session.tap('Enter');
    await session.tick();
    session.tap('Enter');
    await session.tick();
    final ammo = session.status['rockets'] as num;
    final first = fixture('rammer', x: .4);
    final second = fixture('gunner', x: 1.3);
    session.tap('KeyE');
    await session.tick();
    expect(session.status['rockets'], ammo - 1);
    await session.tick();
    expect(session.app.context.world.isAlive(first), isFalse);
    expect(session.app.context.world.isAlive(second), isFalse);
    expect(session.status['score'], 200);
    state({'rockets': 0, 'rocket_clock': 0});
    session.tap('KeyE');
    await session.tick();
    expect(session.status['rockets'], 0);
  });
  test('final contact spawns an armored leader and a seven-shot fan', () async {
    session.tap('Enter');
    await session.tick();
    state({'wave': 4});
    session.tap('Enter');
    await session.tick();
    state({'spawn_clock': 0});
    await session.tick();
    final world = session.app.context.world;
    final boss = world
        .queryComponentKeys(withKeys: [bodyKey])
        .singleWhere(
          (e) => (world.getRuntime(e, bodyKey) as Map)['kind'] == 'boss',
        );
    expect(session.status['boss_hull'], 80);
    world.get<ScriptComponents>(boss).values['scrap_body']!['cooldown'] = 0.0;
    await session.tick();
    expect(
      world
          .queryComponentKeys(withKeys: [bodyKey])
          .where(
            (e) => (world.getRuntime(e, bodyKey) as Map)['kind'] == 'hostile',
          ),
      hasLength(7),
    );
    expect(session.status['phase'], 'combat');
    state({'remaining': 0});
    final bossData = world.get<ScriptComponents>(boss).values['scrap_body']!;
    bossData['hp'] = 30;
    bossData['cooldown'] = 0.0;
    await session.tick();
    expect(
      session.status['phase'],
      'combat',
      reason: '${session.status}; ${world.getRuntime(boss, bodyKey)}',
    );
    expect(
      (world.getRuntime(boss, bodyKey) as Map)['cooldown'],
      closeTo(.7, .001),
    );
    final attachments = world
        .query<Parent>()
        .where((row) => row.$2.entity == boss)
        .map((row) => row.$1)
        .toList();
    expect(attachments, hasLength(3));
    final target = world.getRuntime(boss, bodyKey) as Map;
    fixture(
      'bolt',
      x: (target['x'] as num).toDouble(),
      z: (target['z'] as num).toDouble(),
      value: 100,
    );
    await session.tick();
    expect(session.status['phase'], 'won');
    expect(session.status['boss_hull'], 0);
    expect(session.status['score'], 5000);
    expect(world.isAlive(boss), isFalse);
    expect(attachments.any(world.isAlive), isFalse);
    world.validateStorage();
  });
  test(
    'Lua resolves salvage, upgrades, defeat, restart, and victory',
    () async {
      session.tap('Enter');
      await session.tick();
      session.tap('Enter');
      await session.tick();
      state({'remaining': 0});
      final enemy = fixture('rammer', x: 1);
      fixture('bolt', x: 1, value: 1);
      await session.tick();
      expect(session.app.context.world.isAlive(enemy), isFalse);
      expect(session.status['kills'], 1);
      expect(session.status['phase'], 'dock');
      for (var i = 0; i < 10; i++) {
        await session.tick();
      }
      expect(session.status['scrap'], 2);
      fixture('scrap', value: 13);
      await session.tick();
      session.tap('Digit1');
      await session.tick();
      expect(session.status['damage'], 2);
      expect(session.status['scrap'], 9);
      state({'hull': 2});
      session.tap('Digit2');
      await session.tick();
      expect(session.status['hull'], 5);
      session.tap('Digit3');
      await session.tick();
      expect(session.status['magnet'], closeTo(2, .001));
      expect(session.status['scrap'], 0);
      session.tap('Enter');
      await session.tick();
      expect(session.status['wave'], 2);
      state({'hull': 1, 'shield': 0});
      fixture('hostile');
      await session.tick();
      expect(session.status['phase'], 'lost');
      session.tap('KeyR');
      await session.tick();
      expect(session.status['phase'], 'dock');
      expect(session.status['hull'], 6);
      expect(session.status['damage'], 1);
      expect(
        session.app.context.world.queryComponentKeys(withKeys: [bodyKey]),
        hasLength(1),
      );
      state({'wave': 4});
      session.tap('Enter');
      await session.tick();
      expect(session.status['wave'], 5);
      state({'remaining': 0});
      await session.tick();
      expect(session.status['phase'], 'won');
      session.app.context.world.validateStorage();
    },
  );
}
