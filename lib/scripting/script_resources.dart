/// Name-indexed, dynamically typed resources shared by every Lua VM attached
/// to one engine context.
///
/// Values are plain Dart scalars, lists, and maps so they can safely cross
/// isolated LuaLike runtimes without retaining VM-owned wrapper objects.
class ScriptResources {
  final Map<String, Object?> _values = <String, Object?>{};

  bool contains(String name) => _values.containsKey(name);

  Object? get(String name) => _values[name];

  void insert(String name, Object? value) => _values[name] = value;

  Object? init(String name, Object? defaultValue) =>
      _values.putIfAbsent(name, () => defaultValue);

  Object? remove(String name) => _values.remove(name);

  List<String> get names => _values.keys.toList(growable: false)..sort();

  void clear() => _values.clear();
}
