import 'entity.dart';
import 'world.dart';

/// Deferred structural mutations safe to issue while systems are querying.
class Commands {
  Commands(this.world);

  final World world;

  /// Queues an arbitrary named world mutation with an optional error override.
  void queue(
    WorldCommand command, {
    String name = 'custom command',
    CommandErrorHandler? onError,
  }) => world.defer(command, name: name, onError: onError);

  void setErrorHandler(CommandErrorHandler? handler) {
    world.setCommandErrorHandler(handler);
  }

  /// Reserves an entity immediately so later commands may refer to it.
  Entity spawn([Iterable<Object> components = const []]) {
    final entity = world.reserve();
    final bundle = List<Object>.unmodifiable(components);
    world.defer(
      (world) => world.materialize(entity, bundle),
      name: 'spawn $entity',
      reservations: <Entity>[entity],
    );
    return entity;
  }

  /// Reserves a complete entity batch and queues one materialization command.
  ///
  /// The returned ids are immediately usable by later deferred commands,
  /// including relationships between members of the same batch.
  List<Entity> spawnBatch(Iterable<Iterable<Object>> bundles) {
    final snapshots = [
      for (final bundle in bundles)
        List<Object>.unmodifiable(
          world.componentRegistry.expand(bundle).map((entry) => entry.$2),
        ),
    ];
    final result = world.reserveBatch(snapshots.length);
    world.defer(
      (world) => world.materializeBatch(result, snapshots),
      name: 'spawn batch (${result.length} entities)',
      reservations: result,
    );
    return result;
  }

  /// Reserves an entity and returns a fluent deferred mutation handle.
  EntityCommands spawnEntity([Iterable<Object> components = const []]) =>
      EntityCommands._(this, spawn(components));

  /// Returns a fluent deferred mutation handle for an existing or reserved id.
  EntityCommands entity(Entity entity) => EntityCommands._(this, entity);

  void despawn(Entity entity) =>
      world.defer((world) => world.destroy(entity), name: 'despawn $entity');

  /// Queues one validated destruction batch.
  void despawnBatch(Iterable<Entity> entities) {
    final ids = List<Entity>.unmodifiable(entities);
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Despawn batch contains duplicate entity ids');
    }
    world.defer(
      (world) => world.destroyBatch(ids),
      name: 'despawn batch (${ids.length} entities)',
    );
  }

  void add<T extends Object>(Entity entity, T component) => world.defer(
    (world) => world.add(entity, component),
    name: 'add $T to $entity',
  );

  void addObject(Entity entity, Object component) => world.defer(
    (world) => world.addObject(entity, component),
    name: 'add ${component.runtimeType} to $entity',
  );

  /// Defers one atomic native bundle insertion.
  void addAll(Entity entity, Iterable<Object> components) {
    final bundle = List<Object>.unmodifiable(components);
    world.defer(
      (world) => world.addAll(entity, bundle),
      name: 'add bundle to $entity',
    );
  }

  /// Defers matching native bundle patches through one command entry.
  void addAllBatch(
    Iterable<Entity> entities,
    Iterable<Iterable<Object>> bundles,
  ) {
    final ids = List<Entity>.unmodifiable(entities);
    final snapshots = [
      for (final bundle in bundles) List<Object>.unmodifiable(bundle),
    ];
    if (ids.length != snapshots.length) {
      throw ArgumentError(
        'Batch has ${ids.length} entities but ${snapshots.length} bundles',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Batch contains duplicate entity ids');
    }
    world.defer(
      (world) => world.addAllBatch(ids, snapshots),
      name: 'add bundle batch (${ids.length} entities)',
    );
  }

  void addRuntime(Entity entity, RuntimeComponentKey key, Object? component) =>
      world.defer(
        (world) => world.addRuntime(entity, key, component),
        name: 'add ${key.name} to $entity',
      );

  /// Defers one atomic patch containing native and runtime component keys.
  void patchComponentKeys(
    Entity entity, {
    Map<Object, Object?> upsert = const {},
    Iterable<Object> remove = const [],
  }) {
    final updates = Map<Object, Object?>.unmodifiable(upsert);
    final removals = List<Object>.unmodifiable(remove);
    world.defer(
      (world) =>
          world.patchComponentKeys(entity, upsert: updates, remove: removals),
      name: 'patch component keys on $entity',
    );
  }

  /// Defers a type-erased patch batch as one command-buffer entry.
  void patchComponentKeysBatch(
    Iterable<Entity> entities, {
    required Iterable<Map<Object, Object?>> upsert,
    Iterable<Iterable<Object>>? remove,
  }) {
    final ids = List<Entity>.unmodifiable(entities);
    final updates = [
      for (final values in upsert) Map<Object, Object?>.unmodifiable(values),
    ];
    final removals = remove == null
        ? null
        : [for (final keys in remove) List<Object>.unmodifiable(keys)];
    final removalCount = removals?.length ?? ids.length;
    if (ids.length != updates.length || ids.length != removalCount) {
      throw ArgumentError(
        'Batch has ${ids.length} entities, ${updates.length} updates, and '
        '$removalCount removal lists',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Component patch batch contains duplicate entities');
    }
    world.defer(
      (world) =>
          world.patchComponentKeysBatch(ids, upsert: updates, remove: removals),
      name: 'patch component batch (${ids.length} entities)',
    );
  }

  void remove<T extends Object>(Entity entity) => world.defer(
    (world) => world.remove<T>(entity),
    name: 'remove $T from $entity',
  );

  void removeType(Entity entity, Type type) => world.defer(
    (world) => world.removeType(entity, type),
    name: 'remove $type from $entity',
  );

  /// Defers matching native component-removal bundles as one command entry.
  void removeTypesBatch(
    Iterable<Entity> entities,
    Iterable<Iterable<Type>> removals,
  ) {
    final ids = List<Entity>.unmodifiable(entities);
    final snapshots = [
      for (final types in removals) List<Type>.unmodifiable(types),
    ];
    if (ids.length != snapshots.length) {
      throw ArgumentError(
        'Batch has ${ids.length} entities but ${snapshots.length} removals',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Batch contains duplicate entity ids');
    }
    world.defer(
      (world) => world.removeTypesBatch(ids, snapshots),
      name: 'remove component batch (${ids.length} entities)',
    );
  }

  void removeRuntime(Entity entity, RuntimeComponentKey key) => world.defer(
    (world) => world.removeRuntime(entity, key),
    name: 'remove ${key.name} from $entity',
  );

  /// Defers creation or replacement of a typed relation edge.
  void setRelation<T>(
    RelationKey<T> relation,
    Entity source,
    Entity target,
    T value,
  ) => world.defer((world) {
    world.setRelation(relation, source, target, value);
  }, name: 'set relation ${relation.name} $source -> $target');

  /// Defers removal of a typed relation edge.
  void removeRelation<T>(
    RelationKey<T> relation,
    Entity source,
    Entity target,
  ) => world.defer((world) {
    world.removeRelation(relation, source, target);
  }, name: 'remove relation ${relation.name} $source -> $target');
}

/// Fluent deferred operations for one existing or reserved entity.
class EntityCommands {
  EntityCommands._(this._commands, this.id);

  final Commands _commands;
  final Entity id;

  EntityCommands insert<T extends Object>(T component) {
    _commands.add(id, component);
    return this;
  }

  EntityCommands insertObject(Object component) {
    _commands.addObject(id, component);
    return this;
  }

  EntityCommands insertRuntime(RuntimeComponentKey key, Object? component) {
    _commands.addRuntime(id, key, component);
    return this;
  }

  EntityCommands insertAll(Iterable<Object> components) {
    _commands.addAll(id, components);
    return this;
  }

  EntityCommands patch({
    Map<Object, Object?> upsert = const {},
    Iterable<Object> remove = const [],
  }) {
    _commands.patchComponentKeys(id, upsert: upsert, remove: remove);
    return this;
  }

  EntityCommands remove<T extends Object>() {
    _commands.remove<T>(id);
    return this;
  }

  EntityCommands removeType(Type type) {
    _commands.removeType(id, type);
    return this;
  }

  EntityCommands removeRuntime(RuntimeComponentKey key) {
    _commands.removeRuntime(id, key);
    return this;
  }

  /// Adds an outgoing relation when deferred commands are flushed.
  EntityCommands relate<T>(RelationKey<T> relation, Entity target, T value) {
    _commands.setRelation(relation, id, target, value);
    return this;
  }

  /// Removes an outgoing relation when deferred commands are flushed.
  EntityCommands unrelate<T>(RelationKey<T> relation, Entity target) {
    _commands.removeRelation(relation, id, target);
    return this;
  }

  EntityCommands despawn() {
    _commands.despawn(id);
    return this;
  }
}
