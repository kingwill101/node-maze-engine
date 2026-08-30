import 'entity.dart';
import 'world.dart';

/// Deferred structural mutations safe to issue while systems are querying.
class Commands {
  Commands(this.world);

  final World world;

  /// Reserves an entity immediately so later commands may refer to it.
  Entity spawn([Iterable<Object> components = const []]) {
    final entity = world.reserve();
    final bundle = List<Object>.unmodifiable(components);
    world.defer((world) => world.materialize(entity, bundle));
    return entity;
  }

  /// Reserves an entity and returns a fluent deferred mutation handle.
  EntityCommands spawnEntity([Iterable<Object> components = const []]) =>
      EntityCommands._(this, spawn(components));

  /// Returns a fluent deferred mutation handle for an existing or reserved id.
  EntityCommands entity(Entity entity) => EntityCommands._(this, entity);

  void despawn(Entity entity) => world.defer((world) => world.destroy(entity));

  void add<T extends Object>(Entity entity, T component) =>
      world.defer((world) => world.add(entity, component));

  void addObject(Entity entity, Object component) =>
      world.defer((world) => world.addObject(entity, component));

  /// Defers one atomic native bundle insertion.
  void addAll(Entity entity, Iterable<Object> components) {
    final bundle = List<Object>.unmodifiable(components);
    world.defer((world) => world.addAll(entity, bundle));
  }

  void addRuntime(Entity entity, RuntimeComponentKey key, Object? component) =>
      world.defer((world) => world.addRuntime(entity, key, component));

  void remove<T extends Object>(Entity entity) =>
      world.defer((world) => world.remove<T>(entity));

  void removeType(Entity entity, Type type) =>
      world.defer((world) => world.removeType(entity, type));

  void removeRuntime(Entity entity, RuntimeComponentKey key) =>
      world.defer((world) => world.removeRuntime(entity, key));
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

  EntityCommands despawn() {
    _commands.despawn(id);
    return this;
  }
}
