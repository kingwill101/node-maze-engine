import 'assets/assets.dart';
import 'engine/app.dart';
import 'engine/context.dart';
import 'engine/core_plugins.dart';
import 'engine/plugin.dart';
import 'scene/render_plugin.dart';
import 'scripting/lua_behavior_plugin.dart';
import 'scripting/lua_behavior_scheduler.dart';

/// Creates a ready-to-extend Node application with the standard ECS services.
///
/// Games remain plugin-driven: [plugins] are ordinary [GamePlugin] instances,
/// and every installed plugin remains visible through [GameApp.plugins] and
/// [GameApp.pluginOrder]. The options here only remove repetitive host wiring.
GameApp createNodeApp({
  double fixedDelta = 1 / 60,
  double maxFrameDelta = .25,
  EngineContext? context,
  AssetSource assetSource = const MissingAssetSource(),
  LuaBehaviorScheduler? luaScheduler,
  LuaBehaviorErrorHandler? onLuaError,
  Iterable<String> luaFrameBefore = const <String>{},
  Iterable<String> luaFrameAfter = const <String>{},
  Iterable<String> luaFixedBefore = const <String>{},
  Iterable<String> luaFixedAfter = const <String>{},
  bool input = true,
  bool renderer = true,
  Iterable<GamePlugin> plugins = const <GamePlugin>[],
}) {
  if (luaScheduler != null && onLuaError != null) {
    throw ArgumentError(
      'Configure errors on luaScheduler when supplying both options.',
    );
  }

  var defaults = DefaultPlugins()
      .set(AssetPlugin(source: assetSource))
      .set(
        LuaBehaviorPlugin(
          scheduler: luaScheduler,
          onError: onLuaError,
          frameBefore: luaFrameBefore,
          frameAfter: luaFrameAfter,
          fixedBefore: luaFixedBefore,
          fixedAfter: luaFixedAfter,
        ),
      );
  if (!input) defaults = defaults.disable('node.input');

  final app = GameApp(
    fixedDelta: fixedDelta,
    maxFrameDelta: maxFrameDelta,
    context: context,
  )..addPlugin(defaults);
  if (renderer) app.addPlugin(const SceneRenderPlugin());
  return app..addPlugins(plugins);
}
