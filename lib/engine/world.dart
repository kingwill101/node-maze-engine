import 'entity.dart';

typedef WorldCommand = void Function(World world);

typedef ComponentAddedObserver<T extends Object> = void Function(
  World world,
  Entity entity,
  T component,
);
typedef ComponentReplacedObserver<T extends Object> = void Function(
  World world,
  Entity entity,
  T previous,
  T component,
);
typedef ComponentRemovedObserver<T extends Object> = void Function(
  World world,
  Entity entity,
  T component,
);
typedef EntityObserver = void Function(World world, Entity entity);

/// Cancel handle for a synchronous world lifecycle observer.
class WorldObserver {
  WorldObserver(this._cancel);

  final void Function() _cancel;
  bool _active = true;

  bool get isActive => _active;

  void cancel() {
    if (!_active) return;
    _active = false;
    _cancel();
  }
}

class _ComponentObservers {
  _ComponentObservers({this.onAdd, this.onReplace, this.onRemove});

  final void Function(World, Entity, Object)? onAdd;
  final void Function(World, Entity, Object, Object)? onReplace;
  final void Function(World, Entity, Object)? onRemove;
}

class _EntityObservers {
  _EntityObservers({this.onSpawn, this.onDespawn});

  final EntityObserver? onSpawn;
  final EntityObserver? onDespawn;
}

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
  final Map<Type, List<_ComponentObservers>> _componentObservers = {};
  final List<_EntityObservers> _entityObservers = [];
  int _changeTick = 0;
  int _observerDepth = 0;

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
    _requireStructuralMutationAllowed();
    if (isAlive(entity)) throw StateError('Entity $entity is already alive');
    _entities.add(entity);
    final added = <Type, Object>{};
    for (final component in components) {
      _insert(component.runtimeType, entity, component, notify: false);
      added[component.runtimeType] = component;
    }
    for (final entry in added.entries) {
      _notifyAdded(entry.key, entity, entry.value);
    }
    _notifyEntity(entity, spawned: true);
  }

  bool isAlive(Entity entity) => _entities.contains(entity);

  /// Returns a read-oriented view over one live entity.
  EntityRef entity(Entity entity) {
    _requireAlive(entity);
    return EntityRef._(this, entity);
  }

  /// Returns a read-oriented view, or `null` when the entity is not alive.
  EntityRef? getEntity(Entity entity) =>
      isAlive(entity) ? EntityRef._(this, entity) : null;

  /// Returns a structural mutation view over one live entity.
  EntityMut entityMut(Entity entity) {
    _requireAlive(entity);
    return EntityMut._(this, entity);
  }

  void destroy(Entity entity) {
    _requireStructuralMutationAllowed();
    if (!isAlive(entity)) return;
    for (final entry in _stores.entries.toList(growable: false)) {
      final removed = entry.value.remove(entity);
      if (removed != null) {
        _recordRemoved(entry.key, entity);
        _notifyRemoved(entry.key, entity, removed);
      }
    }
    _entities.remove(entity);
    _notifyEntity(entity, spawned: false);
  }

  void add<T extends Object>(Entity entity, T component) {
    _requireStructuralMutationAllowed();
    _requireAlive(entity);
    _insert(T, entity, component);
  }

  void addObject(Entity entity, Object component) {
    _requireStructuralMutationAllowed();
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

  /// Runtime component types currently attached to [entity].
  Set<Type> componentTypes(Entity entity) {
    _requireAlive(entity);
    return Set<Type>.unmodifiable({
      for (final entry in _stores.entries)
        if (entry.value.containsKey(entity)) entry.key,
    });
  }

  /// Immutable type-to-value snapshot of the entity's current components.
  Map<Type, Object> components(Entity entity) {
    _requireAlive(entity);
    return Map<Type, Object>.unmodifiable({
      for (final entry in _stores.entries)
        if (entry.value[entity] case final Object component)
          entry.key: component,
    });
  }

  T? remove<T extends Object>(Entity entity) {
    _requireStructuralMutationAllowed();
    final removed = _stores[T]?.remove(entity) as T?;
    if (removed != null) {
      _recordRemoved(T, entity);
      _notifyRemoved(T, entity, removed);
    }
    return removed;
  }

  Object? removeType(Entity entity, Type type) {
    _requireStructuralMutationAllowed();
    final removed = _stores[type]?.remove(entity);
    if (removed != null) {
      _recordRemoved(type, entity);
      _notifyRemoved(type, entity, removed);
    }
    return removed;
  }

  /// Observes immediate lifecycle changes for one typed component.
  ///
  /// Observer callbacks may inspect the world and queue [defer] commands, but
  /// direct structural mutation is rejected until the notification completes.
  WorldObserver observe<T extends Object>({
    ComponentAddedObserver<T>? onAdd,
    ComponentReplacedObserver<T>? onReplace,
    ComponentRemovedObserver<T>? onRemove,
  }) {
    if (onAdd == null && onReplace == null && onRemove == null) {
      throw ArgumentError('At least one component observer is required');
    }
    final observer = _ComponentObservers(
      onAdd: onAdd == null
          ? null
          : (world, entity, component) => onAdd(world, entity, component as T),
      onReplace: onReplace == null
          ? null
          : (world, entity, previous, component) =>
                onReplace(world, entity, previous as T, component as T),
      onRemove: onRemove == null
          ? null
          : (world, entity, component) =>
                onRemove(world, entity, component as T),
    );
    final observers = _componentObservers[T] ??= <_ComponentObservers>[];
    observers.add(observer);
    return WorldObserver(() {
      observers.remove(observer);
      if (observers.isEmpty) _componentObservers.remove(T);
    });
  }

  /// Observes fully materialized spawns and completed despawns.
  WorldObserver observeEntities({
    EntityObserver? onSpawn,
    EntityObserver? onDespawn,
  }) {
    if (onSpawn == null && onDespawn == null) {
      throw ArgumentError('At least one entity observer is required');
    }
    final observer = _EntityObservers(onSpawn: onSpawn, onDespawn: onDespawn);
    _entityObservers.add(observer);
    return WorldObserver(() => _entityObservers.remove(observer));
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
    Iterable<Type> anyTypes = const <Type>[],
    Iterable<Type> withoutTypes = const <Type>[],
  }) sync* {
    final required = withTypes.toList(growable: false);
    final any = anyTypes.toList(growable: false);
    final excluded = withoutTypes.toList(growable: false);
    Iterable<Entity> candidates;
    if (required.isNotEmpty) {
      Map<Entity, Object>? smallest;
      for (final type in required) {
        final store = _stores[type];
        if (store == null) return;
        if (smallest == null || store.length < smallest.length) {
          smallest = store;
        }
      }
      candidates = smallest!.keys;
    } else if (any.isNotEmpty) {
      candidates = <Entity>{for (final type in any) ...?_stores[type]?.keys};
    } else {
      candidates = _entities;
    }
    final ordered = candidates.toList(growable: false)
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final entity in ordered) {
      if (required.every((type) => hasType(entity, type)) &&
          (any.isEmpty || any.any((type) => hasType(entity, type))) &&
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

  void _insert(
    Type type,
    Entity entity,
    Object component, {
    bool notify = true,
  }) {
    final store = _stores[type] ??= <Entity, Object>{};
    final added = !store.containsKey(entity);
    final previous = store[entity];
    store[entity] = component;
    final tick = _nextChangeTick();
    if (added) (_addedTicks[type] ??= {})[entity] = tick;
    (_changedTicks[type] ??= {})[entity] = tick;
    if (notify) {
      if (added) {
        _notifyAdded(type, entity, component);
      } else {
        _notifyReplaced(type, entity, previous!, component);
      }
    }
  }

  void _recordRemoved(Type type, Entity entity) {
    (_removedTicks[type] ??= {})[entity] = _nextChangeTick();
    _addedTicks[type]?.remove(entity);
    _changedTicks[type]?.remove(entity);
  }

  int _nextChangeTick() => ++_changeTick;

  void _notifyAdded(Type type, Entity entity, Object component) {
    _withObserverGuard(() {
      for (final observer in List<_ComponentObservers>.of(
        _componentObservers[type] ?? const [],
      )) {
        observer.onAdd?.call(this, entity, component);
      }
    });
  }

  void _notifyReplaced(
    Type type,
    Entity entity,
    Object previous,
    Object component,
  ) {
    _withObserverGuard(() {
      for (final observer in List<_ComponentObservers>.of(
        _componentObservers[type] ?? const [],
      )) {
        observer.onReplace?.call(this, entity, previous, component);
      }
    });
  }

  void _notifyRemoved(Type type, Entity entity, Object component) {
    _withObserverGuard(() {
      for (final observer in List<_ComponentObservers>.of(
        _componentObservers[type] ?? const [],
      )) {
        observer.onRemove?.call(this, entity, component);
      }
    });
  }

  void _notifyEntity(Entity entity, {required bool spawned}) {
    _withObserverGuard(() {
      for (final observer in List<_EntityObservers>.of(_entityObservers)) {
        (spawned ? observer.onSpawn : observer.onDespawn)?.call(this, entity);
      }
    });
  }

  void _withObserverGuard(void Function() callback) {
    _observerDepth++;
    try {
      callback();
    } finally {
      _observerDepth--;
    }
  }

  void _requireStructuralMutationAllowed() {
    if (_observerDepth > 0) {
      throw StateError(
        'World structure cannot change inside an observer; use World.defer',
      );
    }
  }
}

/// Stable read-oriented access to one entity in a [World].
class EntityRef {
  EntityRef._(this.world, this.id);

  final World world;
  final Entity id;

  bool get isAlive => world.isAlive(id);
  Set<Type> get componentTypes => world.componentTypes(id);
  Map<Type, Object> get components => world.components(id);

  bool has<T extends Object>() => world.has<T>(id);
  bool hasType(Type type) => world.hasType(id, type);
  T? maybeGet<T extends Object>() => world.maybeGet<T>(id);
  T get<T extends Object>() => world.get<T>(id);
  Object? maybeGetType(Type type) => world.maybeGetType(id, type);
}

/// Immediate structural access to one entity outside active queries.
class EntityMut extends EntityRef {
  EntityMut._(super.world, super.id) : super._();

  T getMut<T extends Object>() => world.getMut<T>(id);

  void markChanged<T extends Object>() => world.markChanged<T>(id);

  EntityMut insert<T extends Object>(T component) {
    world.add(id, component);
    return this;
  }

  EntityMut insertObject(Object component) {
    world.addObject(id, component);
    return this;
  }

  EntityMut insertAll(Iterable<Object> components) {
    for (final component in components) {
      insertObject(component);
    }
    return this;
  }

  T? remove<T extends Object>() => world.remove<T>(id);

  Object? removeType(Type type) => world.removeType(id, type);

  void despawn() => world.destroy(id);
}
