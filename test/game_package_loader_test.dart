import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/game/components.dart';
import 'package:node/game/maze_game.dart';
import 'package:node/platformer/platformer_components.dart';
import 'package:node/scripting/lua_game_package_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog discovers independently packaged Lua games', () async {
    final catalog = await const LuaGamePackageLoader().load(rootBundle);

    expect(catalog.games.map((game) => game.id), [
      'node_maze',
      'moonfall_courier',
      'signal_garden',
      'brasscap_run',
    ]);
    final garden = catalog.games[2];
    expect(garden.autoloadPath, 'assets/games/signal_garden/autoload.lua');
    expect(garden.behaviorPath, 'assets/games/signal_garden/sentinel.lua');
    expect(garden.prefabPath, 'assets/games/signal_garden/prefabs.lua');
    expect(garden.autoloadSource, contains("require('signal.rules')"));
    expect(garden.modules.map((module) => module.name), [
      'node.prefabs',
      'signal.rules',
    ]);
    expect(garden.modules.every((module) => module.source != null), isTrue);
  });

  test(
    'third game boots its own Lua package without engine branches',
    () async {
      final catalog = await const LuaGamePackageLoader().load(rootBundle);
      final garden = catalog.games[2];
      final game = MazeGame(level: garden.campaign.levels.single);
      await game.loadGameScripts(
        autoloadSource: garden.autoloadSource!,
        ghostSource: garden.behaviorSource!,
        modules: garden.modules,
        prefabModule: garden.prefabModule,
        autoloadPath: garden.autoloadPath,
        ghostPath: garden.behaviorPath!,
      );

      expect(
        game.runtime.context.world
            .get<ScriptProperties>(game.session)
            .values['package_id'],
        'signal_garden',
      );
      expect(
        game.runtime.context.world
            .get<ScriptHud>(game.session)
            .elements['package']
            ?.text,
        'SIGNAL GARDEN · LUA MODULE GRAPH',
      );
      expect(game.sceneTree.getNode('/root/signal_flower')?.id, greaterThan(0));
      expect(
        game.runtime.context.world
            .get<ScriptProperties>(game.ghosts.first)
            .values['state'],
        'module_listening',
      );

      final patched = await game.replaceLuaModule('signal.rules', '''
        return {
          package_label = 'HOT MODULE',
          pulse_seconds = 1,
          sentinel_state = 'hot_listening',
        }
      ''');
      expect(patched, game.ghosts.length + 1);
      game.advance(.02);
      await Future<void>.delayed(Duration.zero);
      expect(
        game.runtime.context.world
            .get<ScriptProperties>(game.session)
            .values['module_label'],
        'HOT MODULE',
      );
      expect(
        game.runtime.context.world
            .get<ScriptProperties>(game.ghosts.first)
            .values['module_state'],
        'hot_listening',
      );

      for (final path in [
        'lib/main.dart',
        'lib/game/maze_game.dart',
        'lib/scripting/lua_behavior_runtime.dart',
      ]) {
        expect(
          await File(path).readAsString(),
          isNot(contains('signal_garden')),
        );
      }
    },
  );

  test('independent 2.5D package builds gameplay entirely from Lua', () async {
    final catalog = await const LuaGamePackageLoader().load(rootBundle);
    final brasscap = catalog.games.singleWhere(
      (game) => game.id == 'brasscap_run',
    );
    final game = MazeGame(level: brasscap.campaign.levels.first);
    await game.loadGameScripts(
      autoloadSource: await rootBundle.loadString(brasscap.autoloadPath),
      ghostSource: '',
      prefabSource: await rootBundle.loadString(brasscap.prefabPath),
    );

    final world = game.runtime.context.world;
    expect(brasscap.playerRenderer, 'script');
    expect(brasscap.platformEnvironment, 'bright');
    expect(
      world.query<ScriptComponents>().where(
        (entry) => entry.$2.values.containsKey('platform'),
      ),
      hasLength(16),
    );
    expect(
      world.query<ScriptComponents>().where(
        (entry) => entry.$2.values.containsKey('gear_coin'),
      ),
      hasLength(14),
    );
    final playerDrawings = world.get<ScriptDrawings>(game.player).values;
    expect(playerDrawings.keys, contains('cap'));
    final boot = playerDrawings['boot_left']!;
    final body = world.get<PlatformerBody>(game.player);
    expect(boot.y - boot.scaleY / 2, closeTo(-body.halfHeight, .0001));

    final firstPlatform = world
        .query2<Transform3, ScriptComponents>()
        .firstWhere((entry) => entry.$3.values.containsKey('platform'));
    final platformTop =
        firstPlatform.$2.y +
        (firstPlatform.$3.values['platform']!['height'] as num).toDouble();
    final firstPlatformWidth =
        (firstPlatform.$3.values['platform']!['width'] as num).toDouble();
    final platformDrawing = world
        .get<ScriptDrawings>(firstPlatform.$1)
        .values['grass']!;
    expect(platformDrawing.scaleX, firstPlatformWidth);
    for (var frame = 0; frame < 12; frame++) {
      game.advance(.05);
      await Future<void>.delayed(Duration.zero);
    }
    final playerTransform = world.get<Transform3>(game.player);
    expect(playerTransform.y - body.halfHeight, closeTo(platformTop, .0001));

    final beetle = world.query2<Transform3, ScriptComponents>().firstWhere(
      (entry) => entry.$3.values.containsKey('walker'),
    );
    final beetleDrawings = world.get<ScriptDrawings>(beetle.$1).values;
    final beetleFoot = beetleDrawings['foot_a']!;
    final beetlePlatform = world
        .query2<Transform3, ScriptComponents>()
        .where((entry) => entry.$3.values.containsKey('platform'))
        .reduce(
          (closest, candidate) =>
              (candidate.$2.x - beetle.$2.x).abs() <
                  (closest.$2.x - beetle.$2.x).abs()
              ? candidate
              : closest,
        );
    expect(
      beetle.$2.y + beetleFoot.y - beetleFoot.scaleY / 2,
      closeTo(beetlePlatform.$2.y + .385, .0001),
    );
    final beetleWalker = beetle.$3.values['walker']!;
    final beetlePlatformWidth =
        (beetlePlatform.$3.values['platform']!['width'] as num).toDouble();
    expect(beetleWalker['origin'], beetlePlatform.$2.x);
    expect(beetleWalker['range'], closeTo(beetlePlatformWidth / 2 - .4, .0001));

    game.setPlatformerAxis(1);
    for (var frame = 0; frame < 12; frame++) {
      game.advance(.05);
      await Future<void>.delayed(Duration.zero);
    }
    expect(world.get<Transform3>(game.player).x, greaterThan(3));

    for (final path in [
      'lib/main.dart',
      'lib/game/maze_game.dart',
      'lib/scripting/lua_behavior_runtime.dart',
    ]) {
      expect(await File(path).readAsString(), isNot(contains('brasscap_run')));
    }
  });

  test('Brasscap Lua moving platforms preserve live rider offsets', () async {
    final catalog = await const LuaGamePackageLoader().load(rootBundle);
    final brasscap = catalog.games.singleWhere(
      (game) => game.id == 'brasscap_run',
    );
    final game = MazeGame(level: brasscap.campaign.levels[1]);
    await game.loadGameScripts(
      autoloadSource: await rootBundle.loadString(brasscap.autoloadPath),
      ghostSource: '',
      prefabSource: await rootBundle.loadString(brasscap.prefabPath),
    );
    final world = game.runtime.context.world;
    final platform = game.sceneTree.getNode('/root/platforms/12')!;
    final beetle = game.sceneTree.getNode('/root/beetles/12')!;
    final gear = game.sceneTree.getNode('/root/gears/12')!;
    final platformYBefore = world.get<Transform3>(platform).y;
    final beetleYBefore = world.get<Transform3>(beetle).y;
    final relativeY = beetleYBefore - platformYBefore;
    final gearOffset =
        world.get<Transform3>(gear).y - world.get<Transform3>(platform).y;

    game.advance(.1);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    final platformAfter = world.get<Transform3>(platform);
    final beetleAfter = world.get<Transform3>(beetle);
    expect(platformAfter.y, isNot(closeTo(platformYBefore, .0001)));
    expect(beetleAfter.y - platformAfter.y, closeTo(relativeY, .0001));
    expect(
      world.get<Transform3>(gear).y - platformAfter.y,
      closeTo(gearOffset, .0001),
    );

    final playerPlatform = game.sceneTree.getNode('/root/platforms/6')!;
    final playerPlatformTransform = world.get<Transform3>(playerPlatform);
    final playerTransform = world.get<Transform3>(game.player)
      ..x = playerPlatformTransform.x
      ..y = playerPlatformTransform.y + .385 + .45;
    final body = world.get<PlatformerBody>(game.player)
      ..velocityY = 0
      ..grounded = false
      ..groundedPlatform = null;
    game.advance(.02);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(body.groundedPlatform, playerPlatform);
    final playerOffset = playerTransform.y - playerPlatformTransform.y;

    game.advance(.1);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      playerTransform.y - playerPlatformTransform.y,
      closeTo(playerOffset, .0001),
    );
  });
}
