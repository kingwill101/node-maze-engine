/// Name-indexed, dynamically typed resources shared by every Lua VM attached
/// to one engine context.
///
/// Values are plain Dart scalars, lists, and maps so they can safely cross
/// isolated LuaLike runtimes without retaining VM-owned wrapper objects.
class ScriptResources {
  final Map<String, Object?> _values = <String, Object?>{};
  final Map<String, int> _addedTicks = <String, int>{};
  final Map<String, int> _changedTicks = <String, int>{};
  final Map<String, int> _removedTicks = <String, int>{};
  int _changeTick = 0;

  int get changeTick => _changeTick;

  bool contains(String name) => _values.containsKey(name);

  Object? get(String name) => _values[name];

  void insert(String name, Object? value) {
    final added = !_values.containsKey(name);
    _values[name] = value;
    final tick = ++_changeTick;
    if (added) _addedTicks[name] = tick;
    _changedTicks[name] = tick;
  }

  Object? init(String name, Object? defaultValue) {
    if (!_values.containsKey(name)) insert(name, defaultValue);
    return _values[name];
  }

  Object? remove(String name) {
    if (!_values.containsKey(name)) return null;
    final value = _values.remove(name);
    _removedTicks[name] = ++_changeTick;
    _addedTicks.remove(name);
    _changedTicks.remove(name);
    return value;
  }

  bool wasAddedSince(String name, int tick) => (_addedTicks[name] ?? 0) > tick;

  bool wasChangedSince(String name, int tick) =>
      (_changedTicks[name] ?? 0) > tick;

  bool wasRemovedSince(String name, int tick) =>
      (_removedTicks[name] ?? 0) > tick;

  List<String> get names => _values.keys.toList(growable: false)..sort();

  void clear() {
    for (final name in _values.keys.toList(growable: false)) {
      remove(name);
    }
  }
}
