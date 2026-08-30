import '../engine/entity.dart';

/// Shared lifecycle ticks for Lua-defined named components.
///
/// A game may run many isolated Lua VMs, so this tracker lives in engine
/// resources rather than inside one interpreter.
class ScriptComponentChangeTracker {
  ScriptComponentChangeTracker({this.maxRetainedRemovalsPerComponent = 1024}) {
    if (maxRetainedRemovalsPerComponent < 1) {
      throw ArgumentError.value(
        maxRetainedRemovalsPerComponent,
        'maxRetainedRemovalsPerComponent',
        'must be positive',
      );
    }
  }

  final int maxRetainedRemovalsPerComponent;
  // Tick zero is reserved for a new query cursor. Starting at one lets a
  // system consume components seeded by a Dart scene exactly once even though
  // their individual Lua lifecycle was not observed by this tracker.
  int _tick = 1;
  final Map<String, Map<Entity, int>> _added = {};
  final Map<String, Map<Entity, int>> _changed = {};
  final Map<String, List<(Entity, int)>> _removed = {};
  final Map<String, int> _prunedRemovalThroughTicks = {};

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
    final removals = _removed[component] ??= <(Entity, int)>[];
    removals.add((entity, ++_tick));
    if (removals.length > maxRetainedRemovalsPerComponent) {
      final overflow = removals.length - maxRetainedRemovalsPerComponent;
      _prunedRemovalThroughTicks[component] = removals[overflow - 1].$2;
      removals.removeRange(0, overflow);
    }
    final added = _added[component]?..remove(entity);
    final changed = _changed[component]?..remove(entity);
    if (added?.isEmpty ?? false) _added.remove(component);
    if (changed?.isEmpty ?? false) _changed.remove(component);
  }

  bool wasAddedSince(Entity entity, String component, int tick) =>
      (_added[component]?[entity] ?? 0) > tick;

  bool wasChangedSince(Entity entity, String component, int tick) =>
      (_changed[component]?[entity] ?? 0) > tick;

  Iterable<Entity> removedSince(String component, int tick) sync* {
    for (final entry in _removed[component] ?? const <(Entity, int)>[]) {
      if (entry.$2 > tick) yield entry.$1;
    }
  }

  bool removalHistoryTruncatedSince(String component, int tick) =>
      tick < (_prunedRemovalThroughTicks[component] ?? 0);

  int get retainedRemovals =>
      _removed.values.fold(0, (total, entries) => total + entries.length);
}
