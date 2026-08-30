import 'entity.dart';

typedef WorldCommand = void Function(World world);

/// Per-system cursor for incremental component lifecycle queries.
class ComponentChangeCursor<T extends Object> {
  int _tick = 0;

  int get tick => _tick;
}

/// Components structurally added, mutably accessed/replaced, or removed since
/// a system's previous [ComponentChangeCursor] read.
class ComponentChanges<T extends Object> {
  const ComponentChanges({
    required this.added,
    required this.changed,
    required this.removed,
    required this.throughTick,
  });

  final List<(Entity, T)> added;
  final List<(Entity, T)> changed;
  final List<Entity> removed;
  final int throughTick;
}

/// Minimal type-safe entity component store.
class World {
  int _nextEntity = 1;
  final Set<Entity> _entities = <Entity>{};
  final Map<Type, Map<Entity, Object>> _stores = <Type, Map<Entity, Object>>{};
  final Map<Type, Map<Entity, int>> _addedTicks = {};
  final Map<Type, Map<Entity, int>> _changedTicks = {};
  final Map<Type, Map<Entity, int>> _removedTicks = {};
  final List<WorldCommand> _commands = <WorldCommand>[];
  int _changeTick = 0;

  Iterable<Entity> get entities => _entities;
  int get entityCount => _entities.length;
  int get changeTick => _changeTick;

  Entity create([Iterable<Object> components = const []]) {
    final entity = reserve();
    materialize(entity, components);
    return entity;
  }

  Entity reserve() => Entity(_nextEntity++);

  void materialize(Entity entity, [Iterable<Object> components = const []]) {
    if (isAlive(entity)) throw StateError('Entity $entity is already alive');
    _entities.add(entity);
    for (final component in components) {
      addObject(entity, component);
    }
  }

  bool isAlive(Entity entity) => _entities.contains(entity);

  void destroy(Entity entity) {
    if (!_entities.remove(entity)) return;
    for (final entry in _stores.entries) {
      if (entry.value.remove(entity) != null) {
        _recordRemoved(entry.key, entity);
      }
    }
  }

  void add<T extends Object>(Entity entity, T component) {
    _requireAlive(entity);
    _insert(T, entity, component);
  }

  void addObject(Entity entity, Object component) {
    _requireAlive(entity);
    _insert(component.runtimeType, entity, component);
  }

  T? maybeGet<T extends Object>(Entity entity) => _stores[T]?[entity] as T?;

  T get<T extends Object>(Entity entity) =>
      maybeGet<T>(entity) ??
      (throw StateError('Entity $entity does not have component $T'));

  /// Returns a component for mutation and conservatively marks it changed.
  T getMut<T extends Object>(Entity entity) {
    final value = get<T>(entity);
    markChanged<T>(entity);
    return value;
  }

  /// Marks an in-place component mutation that happened through another path.
  void markChanged<T extends Object>(Entity entity) {
    if (!has<T>(entity)) {
      throw StateError('Entity $entity does not have component $T');
    }
    (_changedTicks[T] ??= {})[entity] = _nextChangeTick();
  }

  void markChangedType(Entity entity, Type type) {
    if (!hasType(entity, type)) {
      throw StateError('Entity $entity does not have component $type');
    }
    (_changedTicks[type] ??= {})[entity] = _nextChangeTick();
  }

  bool wasAddedSince(Entity entity, Type type, int tick) =>
      (_addedTicks[type]?[entity] ?? 0) > tick;

  bool wasChangedSince(Entity entity, Type type, int tick) =>
      (_changedTicks[type]?[entity] ?? 0) > tick;

  Iterable<Entity> removedSince(Type type, int tick) sync* {
    for (final entry
        in _removedTicks[type]?.entries ?? const <MapEntry<Entity, int>>[]) {
      if (entry.value > tick) yield entry.key;
    }
  }

  bool has<T extends Object>(Entity entity) =>
      _stores[T]?.containsKey(entity) ?? false;

  bool hasType(Entity entity, Type type) =>
      _stores[type]?.containsKey(entity) ?? false;

  Object? maybeGetType(Entity entity, Type type) => _stores[type]?[entity];

  T? remove<T extends Object>(Entity entity) {
    final removed = _stores[T]?.remove(entity) as T?;
    if (removed != null) _recordRemoved(T, entity);
    return removed;
  }

  /// Reads component lifecycle changes since [cursor]'s previous call.
  ///
  /// Like Bevy's `Changed<T>`, [changed] includes newly added components.
  /// Calling [getMut] marks a component changed conservatively even when the
  /// caller ultimately leaves its fields untouched.
  ComponentChanges<T> readChanges<T extends Object>(
    ComponentChangeCursor<T> cursor,
  ) {
    final since = cursor._tick;
    final through = _changeTick;
    final store = _stores[T] ?? const <Entity, Object>{};
    final addedTicks = _addedTicks[T] ?? const <Entity, int>{};
    final changedTicks = _changedTicks[T] ?? const <Entity, int>{};
    final removedTicks = _removedTicks[T] ?? const <Entity, int>{};
    final added = <(Entity, T)>[];
    final changed = <(Entity, T)>[];
    for (final entry in store.entries) {
      if (!isAlive(entry.key)) continue;
      if ((addedTicks[entry.key] ?? 0) > since) {
        added.add((entry.key, entry.value as T));
      }
      if ((changedTicks[entry.key] ?? 0) > since) {
        changed.add((entry.key, entry.value as T));
      }
    }
    final removed = <Entity>[
      for (final entry in removedTicks.entries)
        if (entry.value > since) entry.key,
    ];
    cursor._tick = through;
    return ComponentChanges(
      added: added,
      changed: changed,
      removed: removed,
      throughTick: through,
    );
  }

  Iterable<(Entity, T)> query<T extends Object>() sync* {
    final store = _stores[T];
    if (store == null) return;
    for (final entry in List<MapEntry<Entity, Object>>.of(store.entries)) {
      if (isAlive(entry.key)) yield (entry.key, entry.value as T);
    }
  }

  Iterable<(Entity, A, B)> query2<A extends Object, B extends Object>() sync* {
    final aStore = _stores[A];
    final bStore = _stores[B];
    if (aStore == null || bStore == null) return;
    final source = aStore.length <= bStore.length ? aStore : bStore;
    for (final entity in List<Entity>.of(source.keys)) {
      final a = aStore[entity];
      final b = bStore[entity];
      if (a != null && b != null && isAlive(entity)) {
        yield (entity, a as A, b as B);
      }
    }
  }

  Iterable<(Entity, A, B, C)>
  query3<A extends Object, B extends Object, C extends Object>() sync* {
    for (final (entity, a, b) in query2<A, B>()) {
      final c = maybeGet<C>(entity);
      if (c != null) yield (entity, a, b, c);
    }
  }

  Iterable<Entity> queryTypes({
    Iterable<Type> withTypes = const <Type>[],
    Iterable<Type> withoutTypes = const <Type>[],
  }) sync* {
    final required = withTypes.toList(growable: false);
    final excluded = withoutTypes.toList(growable: false);
    for (final entity in List<Entity>.of(_entities)) {
      if (required.every((type) => hasType(entity, type)) &&
          excluded.every((type) => !hasType(entity, type))) {
        yield entity;
      }
    }
  }

  void defer(WorldCommand command) => _commands.add(command);

  void flush() {
    while (_commands.isNotEmpty) {
      final commands = List<WorldCommand>.of(_commands);
      _commands.clear();
      for (final command in commands) {
        command(this);
      }
    }
  }

  void _requireAlive(Entity entity) {
    if (!isAlive(entity)) throw StateError('Entity $entity is not alive');
  }

  void _insert(Type type, Entity entity, Object component) {
    final store = _stores[type] ??= <Entity, Object>{};
    final added = !store.containsKey(entity);
    store[entity] = component;
    final tick = _nextChangeTick();
    if (added) (_addedTicks[type] ??= {})[entity] = tick;
    (_changedTicks[type] ??= {})[entity] = tick;
  }

  void _recordRemoved(Type type, Entity entity) {
    (_removedTicks[type] ??= {})[entity] = _nextChangeTick();
    _addedTicks[type]?.remove(entity);
    _changedTicks[type]?.remove(entity);
  }

  int _nextChangeTick() => ++_changeTick;
}
