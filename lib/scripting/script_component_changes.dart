import '../engine/entity.dart';

/// Shared lifecycle ticks for Lua-defined named components.
///
/// A game may run many isolated Lua VMs, so this tracker lives in engine
/// resources rather than inside one interpreter.
class ScriptComponentChangeTracker {
  // Tick zero is reserved for a new query cursor. Starting at one lets a
  // system consume components seeded by a Dart scene exactly once even though
  // their individual Lua lifecycle was not observed by this tracker.
  int _tick = 1;
  final Map<String, Map<Entity, int>> _added = {};
  final Map<String, Map<Entity, int>> _changed = {};
  final Map<String, Map<Entity, int>> _removed = {};

  int get tick => _tick;

  void added(Entity entity, String component) {
    final tick = ++_tick;
    (_added[component] ??= {})[entity] = tick;
    (_changed[component] ??= {})[entity] = tick;
  }

  void changed(Entity entity, String component) {
    (_changed[component] ??= {})[entity] = ++_tick;
  }

  void removed(Entity entity, String component) {
    (_removed[component] ??= {})[entity] = ++_tick;
    _added[component]?.remove(entity);
    _changed[component]?.remove(entity);
  }

  bool wasAddedSince(Entity entity, String component, int tick) =>
      (_added[component]?[entity] ?? 0) > tick;

  bool wasChangedSince(Entity entity, String component, int tick) =>
      (_changed[component]?[entity] ?? 0) > tick;

  Iterable<Entity> removedSince(String component, int tick) sync* {
    for (final entry
        in _removed[component]?.entries ?? const <MapEntry<Entity, int>>[]) {
      if (entry.value > tick) yield entry.key;
    }
  }
}
