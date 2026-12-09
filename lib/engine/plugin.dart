import 'dart:async';

import 'app.dart';

abstract interface class GamePlugin {
  String get name;

  void build(GameApp app);
}

/// A plugin whose prerequisites are installed before its own build phase.
///
/// Dependencies are ordinary plugin values, so they remain configurable and
/// idempotent. [GameApp] validates cycles and records the resolved graph.
abstract interface class DependentGamePlugin implements GamePlugin {
  Iterable<GamePlugin> get dependencies;
}

/// Optional plugin phase called after every plugin has built, before startup.
abstract interface class FinalizableGamePlugin implements GamePlugin {
  void finish(GameApp app);
}

/// Optional plugin phase called in reverse order during application shutdown.
abstract interface class CleanableGamePlugin implements GamePlugin {
  FutureOr<void> cleanup(GameApp app);
}

enum PluginUnloadPolicy { rejectDependents, cascade }

final class PluginUnloadResult {
  const PluginUnloadResult(this.plugins);

  /// Plugins removed in cleanup order, dependents before dependencies.
  final List<String> plugins;
}

class PluginGroup implements GamePlugin {
  PluginGroup(
    this.name,
    Iterable<GamePlugin> plugins, {
    Iterable<String> disabled = const <String>{},
  }) : plugins = List<GamePlugin>.unmodifiable(plugins),
       disabled = Set<String>.unmodifiable(disabled);

  @override
  final String name;
  final List<GamePlugin> plugins;
  final Set<String> disabled;

  Iterable<GamePlugin> get enabledPlugins =>
      plugins.where((plugin) => !disabled.contains(plugin.name));

  /// Replaces one member while preserving its position and enabled state.
  PluginGroup set(GamePlugin plugin) {
    final index = _memberIndex(plugin.name);
    final values = List<GamePlugin>.of(plugins)..[index] = plugin;
    return _copy(plugins: values);
  }

  /// Excludes a member from installation without discarding its configuration.
  PluginGroup disable(String pluginName) {
    _memberIndex(pluginName);
    return _copy(disabled: {...disabled, pluginName});
  }

  /// Re-enables a previously disabled member.
  PluginGroup enable(String pluginName) {
    _memberIndex(pluginName);
    return _copy(disabled: {...disabled}..remove(pluginName));
  }

  /// Appends a new uniquely named member.
  PluginGroup add(GamePlugin plugin) {
    _requireNew(plugin.name);
    return _copy(plugins: [...plugins, plugin]);
  }

  /// Inserts a new member before an existing member.
  PluginGroup addBefore(String targetName, GamePlugin plugin) {
    _requireNew(plugin.name);
    final index = _memberIndex(targetName);
    final values = List<GamePlugin>.of(plugins)..insert(index, plugin);
    return _copy(plugins: values);
  }

  /// Inserts a new member after an existing member.
  PluginGroup addAfter(String targetName, GamePlugin plugin) {
    _requireNew(plugin.name);
    final index = _memberIndex(targetName);
    final values = List<GamePlugin>.of(plugins)..insert(index + 1, plugin);
    return _copy(plugins: values);
  }

  @override
  void build(GameApp app) {
    _validate();
    for (final plugin in enabledPlugins) {
      app.addPlugin(plugin);
    }
  }

  PluginGroup _copy({List<GamePlugin>? plugins, Set<String>? disabled}) =>
      PluginGroup(
        name,
        plugins ?? this.plugins,
        disabled: disabled ?? this.disabled,
      );

  int _memberIndex(String pluginName) {
    final index = plugins.indexWhere((plugin) => plugin.name == pluginName);
    if (index < 0) {
      throw StateError('Plugin group $name has no member $pluginName');
    }
    return index;
  }

  void _requireNew(String pluginName) {
    if (plugins.any((plugin) => plugin.name == pluginName)) {
      throw StateError('Plugin group $name already contains $pluginName');
    }
  }

  void _validate() {
    if (name.trim().isEmpty) throw StateError('Plugin group name is empty');
    final names = <String>{};
    for (final plugin in plugins) {
      if (plugin.name.trim().isEmpty) {
        throw StateError('Plugin group $name contains an unnamed plugin');
      }
      if (plugin.name == name) {
        throw StateError('Plugin group $name cannot contain itself');
      }
      if (!names.add(plugin.name)) {
        throw StateError('Plugin group $name contains ${plugin.name} twice');
      }
    }
    final unknownDisabled = disabled.difference(names);
    if (unknownDisabled.isNotEmpty) {
      throw StateError(
        'Plugin group $name disables unknown members $unknownDisabled',
      );
    }
  }
}
