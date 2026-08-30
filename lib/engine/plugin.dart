import 'dart:async';

import 'app.dart';

abstract interface class GamePlugin {
  String get name;

  void build(GameApp app);
}

/// Optional plugin phase called after every plugin has built, before startup.
abstract interface class FinalizableGamePlugin implements GamePlugin {
  void finish(GameApp app);
}

/// Optional plugin phase called in reverse order during application shutdown.
abstract interface class CleanableGamePlugin implements GamePlugin {
  FutureOr<void> cleanup(GameApp app);
}

class PluginGroup implements GamePlugin {
  const PluginGroup(this.name, this.plugins);

  @override
  final String name;
  final List<GamePlugin> plugins;

  @override
  void build(GameApp app) {
    for (final plugin in plugins) {
      app.addPlugin(plugin);
    }
  }
}
