import 'package:flutter/services.dart';

import '../game/level.dart';
import 'lua_level_loader.dart';

class LuaGamePackageLoader {
  const LuaGamePackageLoader({this.levelLoader = const LuaLevelLoader()});

  final LuaLevelLoader levelLoader;

  Future<GameCatalog> load(
    AssetBundle assets, {
    String indexPath = 'assets/games/catalog.lua',
  }) async {
    final index = await levelLoader.loadPackageIndex(
      await assets.loadString(indexPath),
      scriptPath: indexPath,
    );
    final games = <GameDefinition>[];
    for (final manifestPath in index.manifests) {
      final catalog = await levelLoader.loadCatalog(
        await assets.loadString(manifestPath),
        scriptPath: manifestPath,
      );
      for (final game in catalog.games) {
        final modules = <LuaModuleDefinition>[
          LuaModuleDefinition(name: game.prefabModule, path: game.prefabPath),
          ...game.modules,
        ];
        final names = <String>{};
        for (final module in modules) {
          if (!names.add(module.name)) {
            throw FormatException(
              'Game `${game.id}` declares duplicate Lua module '
              '`${module.name}`',
            );
          }
        }
        final loadedModules = await Future.wait([
          for (final module in modules)
            assets.loadString(module.path).then(module.withSource),
        ]);
        games.add(
          game.withLoadedScripts(
            autoloadSource: await assets.loadString(game.autoloadPath),
            behaviorSource: game.behaviorPath == null
                ? null
                : await assets.loadString(game.behaviorPath!),
            modules: loadedModules,
          ),
        );
      }
    }
    if (games.isEmpty) {
      throw const FormatException('No playable game packages were loaded');
    }
    return GameCatalog(name: index.name, games: games);
  }
}
