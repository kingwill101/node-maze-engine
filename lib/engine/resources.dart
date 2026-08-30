import 'dart:async';

/// Implemented by resources that own subscriptions, native handles, or files.
abstract interface class DisposableResource {
  FutureOr<void> dispose();
}

/// Independent cursor for typed resource lifecycle detection.
class ResourceChangeCursor<T extends Object> {
  int _tick = 0;

  int get tick => _tick;

  void reset() => _tick = 0;
}

/// Independent lifecycle cursor for reflected resource types.
class TypeErasedResourceChangeCursor {
  int _tick = 0;

  int get tick => _tick;

  void reset() => _tick = 0;
}

/// Resource lifecycle observed since one cursor's previous read.
class ResourceChanges<T extends Object> {
  const ResourceChanges({
    required this.value,
    required this.added,
    required this.changed,
    required this.removed,
    required this.throughTick,
  });

  final T? value;
  final bool added;
  final bool changed;
  final bool removed;
  final int throughTick;
}

/// Resource lifecycle result when the concrete Dart type is known at runtime.
class TypeErasedResourceChanges {
  const TypeErasedResourceChanges({
    required this.type,
    required this.value,
    required this.added,
    required this.changed,
    required this.removed,
    required this.throughTick,
  });

  final Type type;
  final Object? value;
  final bool added;
  final bool changed;
  final bool removed;
  final int throughTick;
}

/// Type-indexed singleton storage, equivalent to Bevy resources.
class Resources {
  final Map<Type, Object> _values = <Type, Object>{};
  final Map<Type, int> _addedTicks = <Type, int>{};
  final Map<Type, int> _changedTicks = <Type, int>{};
  final Map<Type, int> _removedTicks = <Type, int>{};
  int _changeTick = 0;

  int get changeTick => _changeTick;

  void insert<T extends Object>(T value) => insertType(T, value);

  void insertObject(Object value) => insertType(value.runtimeType, value);

  void insertType(Type type, Object value) {
    final added = !_values.containsKey(type);
    _values[type] = value;
    final tick = ++_changeTick;
    if (added) _addedTicks[type] = tick;
    _changedTicks[type] = tick;
  }

  bool contains<T extends Object>() => _values.containsKey(T);

  bool containsType(Type type) => _values.containsKey(type);

  T? maybeGet<T extends Object>() => _values[T] as T?;

  Object? maybeGetType(Type type) => _values[type];

  Object getType(Type type) =>
      maybeGetType(type) ??
      (throw StateError('Resource $type is not installed'));

  T get<T extends Object>() =>
      maybeGet<T>() ?? (throw StateError('Resource $T is not installed'));

  /// Returns a resource for mutation and conservatively marks it changed.
  T getMut<T extends Object>() {
    final value = get<T>();
    markChanged<T>();
    return value;
  }

  /// Returns a reflected resource for mutation and marks it changed.
  Object getMutType(Type type) {
    final value = getType(type);
    markTypeChanged(type);
    return value;
  }

  void markChanged<T extends Object>() => markTypeChanged(T);

  void markTypeChanged(Type type) {
    if (!_values.containsKey(type)) {
      throw StateError('Resource $type is not installed');
    }
    _changedTicks[type] = ++_changeTick;
  }

  T? remove<T extends Object>() => removeType(T) as T?;

  Object? removeType(Type type) {
    final value = _values.remove(type);
    if (value != null) {
      _removedTicks[type] = ++_changeTick;
      _addedTicks.remove(type);
      _changedTicks.remove(type);
    }
    return value;
  }

  bool wasAddedSince(Type type, int tick) => (_addedTicks[type] ?? 0) > tick;

  bool wasChangedSince(Type type, int tick) =>
      (_changedTicks[type] ?? 0) > tick;

  bool wasRemovedSince(Type type, int tick) =>
      (_removedTicks[type] ?? 0) > tick;

  ResourceChanges<T> readChanges<T extends Object>(
    ResourceChangeCursor<T> cursor,
  ) {
    final since = cursor._tick;
    final through = _changeTick;
    final changes = ResourceChanges<T>(
      value: maybeGet<T>(),
      added: wasAddedSince(T, since),
      changed: wasChangedSince(T, since),
      removed: wasRemovedSince(T, since),
      throughTick: through,
    );
    cursor._tick = through;
    return changes;
  }

  /// Reads lifecycle state for a resource whose type is discovered at runtime.
  TypeErasedResourceChanges readTypeChanges(
    Type type,
    TypeErasedResourceChangeCursor cursor,
  ) {
    final since = cursor._tick;
    final through = _changeTick;
    final changes = TypeErasedResourceChanges(
      type: type,
      value: maybeGetType(type),
      added: wasAddedSince(type, since),
      changed: wasChangedSince(type, since),
      removed: wasRemovedSince(type, since),
      throughTick: through,
    );
    cursor._tick = through;
    return changes;
  }

  Iterable<Type> get types => _values.keys;

  Iterable<Object> get values => _values.values;
}
