import 'entity.dart';
import 'component_registry.dart';

export 'component_registry.dart'
    show
        RuntimeComponentKey,
        RuntimeComponentDescriptor,
        RuntimeComponentRegistry;

typedef WorldCommand = void Function(World world);

enum CommandErrorDirective { propagate, continueFlushing }

class CommandFailure {
  const CommandFailure({
    required this.world,
    required this.name,
    required this.error,
    required this.stackTrace,
  });

  final World world;
  final String name;
  final Object error;
  final StackTrace stackTrace;
}

typedef CommandErrorHandler = CommandErrorDirective Function(
  CommandFailure failure,
);

class _QueuedWorldCommand {
  const _QueuedWorldCommand(this.command, this.name, this.onError);

  final WorldCommand command;
  final String name;
  final CommandErrorHandler? onError;
}

typedef _PreparedComponentPatch = ({
  Entity entity,
  Map<Object, Object?> values,
  List<(Object, Object?)> removed,
  List<(Object, Object?, Object?, bool)> updated,
});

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

  final void Function(World, Entity, Object?)? onAdd;
  final void Function(World, Entity, Object?, Object?)? onReplace;
  final void Function(World, Entity, Object?)? onRemove;
}

class _EntityObservers {
  _EntityObservers({this.onSpawn, this.onDespawn});

  final EntityObserver? onSpawn;
  final EntityObserver? onDespawn;
}

/// Per-system cursor for incremental component lifecycle queries.
class ComponentChangeCursor<T extends Object> {
  int _tick = 0;
  int _removalSequence = 0;
  int _missedRemovals = 0;

  int get tick => _tick;
  int get missedRemovals => _missedRemovals;

  void reset() {
    _tick = 0;
    _removalSequence = 0;
    _missedRemovals = 0;
  }
}

/// Independent lifecycle cursor for a runtime-defined component identity.
class RuntimeComponentChangeCursor {
  int _tick = 0;
  int _removalSequence = 0;
  int _missedRemovals = 0;

  int get tick => _tick;
  int get missedRemovals => _missedRemovals;

  void reset() {
    _tick = 0;
    _removalSequence = 0;
    _missedRemovals = 0;
  }
}

/// Independent lifecycle cursor for a reflected component identity.
class ComponentKeyChangeCursor {
  int _tick = 0;
  int _removalSequence = 0;
  int _missedRemovals = 0;

  int get tick => _tick;
  int get missedRemovals => _missedRemovals;

  void reset() {
    _tick = 0;
    _removalSequence = 0;
    _missedRemovals = 0;
  }
}

/// Components structurally added, mutably accessed/replaced, or removed since
/// a system's previous [ComponentChangeCursor] read.
class ComponentChanges<T extends Object> {
  const ComponentChanges({
    required this.added,
    required this.changed,
    required this.removed,
    this.missedRemovals = 0,
    required this.throughTick,
  });

  final List<(Entity, T)> added;
  final List<(Entity, T)> changed;
  final List<Entity> removed;
  final int missedRemovals;
  final int throughTick;
}

/// Runtime component values added, changed, or removed since a cursor read.
class RuntimeComponentChanges {
  const RuntimeComponentChanges({
    required this.added,
    required this.changed,
    required this.removed,
    this.missedRemovals = 0,
    required this.throughTick,
  });

  final List<(Entity, Object?)> added;
  final List<(Entity, Object?)> changed;
  final List<Entity> removed;
  final int missedRemovals;
  final int throughTick;
}

/// Lifecycle values for a native or runtime component key.
class ComponentKeyChanges {
  const ComponentKeyChanges({
    required this.key,
    required this.added,
    required this.changed,
    required this.removed,
    this.missedRemovals = 0,
    required this.throughTick,
  });

  final Object key;
  final List<(Entity, Object?)> added;
  final List<(Entity, Object?)> changed;
  final List<Entity> removed;
  final int missedRemovals;
  final int throughTick;
}

final class _ComponentRemoval {
  const _ComponentRemoval(this.entity, this.tick, this.sequence);

  final Entity entity;
  final int tick;
  final int sequence;
}

/// Current memory footprint and truncation totals for component tracking.
final class WorldChangeTrackingStats {
  const WorldChangeTrackingStats({
    required this.liveAddedEntries,
    required this.liveChangedEntries,
    required this.retainedRemovals,
    required this.prunedRemovals,
  });

  final int liveAddedEntries;
  final int liveChangedEntries;
  final int retainedRemovals;
  final int prunedRemovals;
}

/// Validated storage-shape snapshot for profiling and editor diagnostics.
final class WorldStorageDiagnostics {
  const WorldStorageDiagnostics({
    required this.entities,
    required this.reservedEntities,
    required this.archetypes,
    required this.activeArchetypes,
    required this.packedRows,
    required this.packedColumns,
    required this.packedValues,
    required this.componentKeys,
    required this.cachedTransitions,
    required this.pendingCommands,
    required this.changeTick,
  });

  final int entities;
  final int reservedEntities;
  final int archetypes;
  final int activeArchetypes;
  final int packedRows;
  final int packedColumns;
  final int packedValues;
  final int componentKeys;
  final int cachedTransitions;
  final int pendingCommands;
  final int changeTick;
}

/// One entity and its requested component values read from packed storage.
///
/// Keys are the same native [Type] or [RuntimeComponentKey] identities passed
/// to [World.queryRows]. The values map is immutable, while mutable component
/// objects remain live references just like values returned by [World.get].
final class WorldComponentRow {
  WorldComponentRow({
    required this.entity,
    required Map<Object, Object?> values,
    Iterable<Object>? present,
  }) : values = Map<Object, Object?>.unmodifiable(values),
       present = Set<Object>.unmodifiable(present ?? values.keys);

  final Entity entity;
  final Map<Object, Object?> values;
  final Set<Object> present;

  Object? operator [](Object componentKey) => values[componentKey];

  /// Whether this entity has [componentKey], even when its value was not read.
  bool contains(Object componentKey) => present.contains(componentKey);

  T component<T extends Object>() => values[T] as T;
}

/// One reusable structural branch in an OR-composed component query.
final class ComponentQueryClause {
  ComponentQueryClause({
    Iterable<Object> all = const <Object>[],
    Iterable<Object> any = const <Object>[],
    Iterable<Object> none = const <Object>[],
  }) : all = Set<Object>.unmodifiable(all),
       any = Set<Object>.unmodifiable(any),
       none = Set<Object>.unmodifiable(none) {
    final impossible = this.all.intersection(this.none);
    if (impossible.isNotEmpty) {
      throw ArgumentError(
        'Query clause requires and excludes the same component keys: '
        '$impossible',
      );
    }
  }

  final Set<Object> all;
  final Set<Object> any;
  final Set<Object> none;

  bool matches(Iterable<Object> keys) =>
      all.every(keys.contains) &&
      (any.isEmpty || any.any(keys.contains)) &&
      !none.any(keys.contains);
}

/// Cached structural query that incrementally discovers matching archetypes.
///
/// A plan belongs to the [World] that created it. Existing archetypes are
/// evaluated once; later refreshes inspect only layouts created since the
/// previous query.
final class ComponentQueryPlan {
  ComponentQueryPlan._({
    required this.world,
    required this.all,
    required this.any,
    required this.none,
    required this.anyOf,
  });

  final World world;
  final Set<Object> all;
  final Set<Object> any;
  final Set<Object> none;
  final List<ComponentQueryClause> anyOf;
  final List<_WorldArchetype> _matches = [];
  int _scanned = 0;
  int _refreshes = 0;
  int _archetypeChecks = 0;
  int _lastRefreshChecks = 0;

  int get scannedArchetypes => _scanned;
  int get matchedArchetypes => _matches.length;
  int get refreshes => _refreshes;
  int get archetypeChecks => _archetypeChecks;
  int get lastRefreshChecks => _lastRefreshChecks;
}

/// One structural component layout known to a [World].
///
/// Archetype identifiers remain stable for the lifetime of the world, even
/// when the archetype temporarily has no entities. Component values live in
/// packed columns aligned with the archetype's dense entity rows.
final class WorldArchetypeInfo {
  const WorldArchetypeInfo({
    required this.id,
    required this.componentKeys,
    required this.entityCount,
    required this.cachedAddTransitions,
    required this.cachedRemoveTransitions,
  });

  final int id;
  final Set<Object> componentKeys;
  Set<Type> get componentTypes =>
      Set<Type>.unmodifiable(componentKeys.whereType<Type>());
  final int entityCount;
  final int cachedAddTransitions;
  final int cachedRemoveTransitions;
  int get cachedTransitionCount =>
      cachedAddTransitions + cachedRemoveTransitions;
}

/// Ephemeral dense location of an entity inside its current archetype.
///
/// Structural mutations may change [row], including when another entity is
/// removed from the same archetype through swap removal. [archetypeId] remains
/// stable for the lifetime of the world.
final class WorldEntityLocation {
  const WorldEntityLocation({required this.archetypeId, required this.row});

  final int archetypeId;
  final int row;

  @override
  bool operator ==(Object other) =>
      other is WorldEntityLocation &&
      other.archetypeId == archetypeId &&
      other.row == row;

  @override
  int get hashCode => Object.hash(archetypeId, row);

  @override
  String toString() => 'WorldEntityLocation($archetypeId, $row)';
}

final class _ArchetypeKey {
  _ArchetypeKey(Iterable<Object> keys)
    : keys = List<Object>.unmodifiable(keys),
      _hashCode = Object.hashAll(keys);

  final List<Object> keys;
  final int _hashCode;

  @override
  int get hashCode => _hashCode;

  @override
  bool operator ==(Object other) {
    if (other is! _ArchetypeKey || keys.length != other.keys.length) {
      return false;
    }
    for (var index = 0; index < keys.length; index++) {
      if (keys[index] != other.keys[index]) return false;
    }
    return true;
  }
}

final class _WorldArchetype {
  _WorldArchetype(this.id, this.key)
    : columns = <Object, List<Object?>>{
        for (final componentKey in key.keys) componentKey: <Object?>[],
      };

  final int id;
  final _ArchetypeKey key;
  final List<Entity> entities = <Entity>[];
  final Map<Object, List<Object?>> columns;
  final Map<Object, _WorldArchetype> addTransitions = {};
  final Map<Object, _WorldArchetype> removeTransitions = {};
}

final class _EntityArchetypeLocation {
  const _EntityArchetypeLocation(this.archetype, this.row);

  final _WorldArchetype archetype;
  final int row;
}

bool _sameComponentKeys(Set<Object> expected, Iterable<Object> actual) {
  final values = actual.toSet();
  return values.length == expected.length && values.every(expected.contains);
}

/// Minimal type-safe entity component store.
class World {
  World({
    this.maxRetainedRemovalsPerType = 1024,
    this.maxEntityIndex = Entity.maxSafeIndex,
    this.maxEntityGeneration = Entity.maxSafeGeneration,
    ComponentRegistry? componentRegistry,
    RuntimeComponentRegistry? runtimeComponentRegistry,
  }) : componentRegistry = componentRegistry ?? ComponentRegistry(),
       runtimeComponentRegistry =
           runtimeComponentRegistry ?? RuntimeComponentRegistry() {
    if (maxRetainedRemovalsPerType < 1) {
      throw ArgumentError.value(
        maxRetainedRemovalsPerType,
        'maxRetainedRemovalsPerType',
        'must be positive',
      );
    }
    if (maxEntityIndex < 1 || maxEntityIndex > Entity.maxSafeIndex) {
      throw ArgumentError.value(
        maxEntityIndex,
        'maxEntityIndex',
        'must be between 1 and ${Entity.maxSafeIndex}',
      );
    }
    if (maxEntityGeneration < 0 ||
        maxEntityGeneration > Entity.maxSafeGeneration) {
      throw ArgumentError.value(
        maxEntityGeneration,
        'maxEntityGeneration',
        'must be between 0 and ${Entity.maxSafeGeneration}',
      );
    }
  }

  final int maxRetainedRemovalsPerType;
  final int maxEntityIndex;
  final int maxEntityGeneration;
  final ComponentRegistry componentRegistry;
  final RuntimeComponentRegistry runtimeComponentRegistry;
  int _nextEntityIndex = 1;
  final List<int> _freeEntityIndices = <int>[];
  final Map<int, int> _entityGenerations = <int, int>{};
  final Set<Entity> _reservedEntities = <Entity>{};
  final Set<Entity> _entities = <Entity>{};
  final Map<Object, int> _componentKeyIds = <Object, int>{};
  final Map<_ArchetypeKey, _WorldArchetype> _archetypes = {};
  final List<_WorldArchetype> _archetypeIndex = <_WorldArchetype>[];
  final Map<Entity, _EntityArchetypeLocation> _entityLocations = {};
  int _nextComponentKeyId = 0;
  int _nextArchetypeId = 0;
  final Map<Object, Map<Entity, int>> _addedTicks = {};
  final Map<Object, Map<Entity, int>> _changedTicks = {};
  final Map<Object, List<_ComponentRemoval>> _removed = {};
  final Map<Object, int> _prunedRemovals = {};
  final Map<Object, int> _removalSequences = {};
  final Map<Object, int> _prunedRemovalThroughTicks = {};
  final List<_QueuedWorldCommand> _commands = <_QueuedWorldCommand>[];
  CommandErrorHandler? _commandErrorHandler;
  final Map<Object, List<_ComponentObservers>> _componentObservers = {};
  final List<_EntityObservers> _entityObservers = [];
  int _changeTick = 0;
  int _observerDepth = 0;

  Iterable<Entity> get entities => _entities;
  int get entityCount => _entities.length;
  int get changeTick => _changeTick;

  /// Stable structural layouts encountered by this world.
  List<WorldArchetypeInfo> get archetypes =>
      List<WorldArchetypeInfo>.unmodifiable(
        _archetypeIndex.map(
          (archetype) => WorldArchetypeInfo(
            id: archetype.id,
            componentKeys: Set<Object>.unmodifiable(archetype.key.keys),
            entityCount: archetype.entities.length,
            cachedAddTransitions: archetype.addTransitions.length,
            cachedRemoveTransitions: archetype.removeTransitions.length,
          ),
        ),
      );

  int get activeArchetypeCount =>
      _archetypeIndex.where((value) => value.entities.isNotEmpty).length;

  /// Current dense archetype location, or `null` for a non-live entity.
  WorldEntityLocation? locationOf(Entity entity) {
    final location = _entityLocations[entity];
    return location == null
        ? null
        : WorldEntityLocation(
            archetypeId: location.archetype.id,
            row: location.row,
          );
  }

  WorldChangeTrackingStats get changeTrackingStats => WorldChangeTrackingStats(
    liveAddedEntries: _addedTicks.values.fold(
      0,
      (total, entries) => total + entries.length,
    ),
    liveChangedEntries: _changedTicks.values.fold(
      0,
      (total, entries) => total + entries.length,
    ),
    retainedRemovals: _removed.values.fold(
      0,
      (total, entries) => total + entries.length,
    ),
    prunedRemovals: _prunedRemovals.values.fold(
      0,
      (total, count) => total + count,
    ),
  );

  /// Validates every packed-table invariant and returns its current shape.
  ///
  /// This intentionally performs a complete scan and belongs in tests,
  /// inspectors, diagnostics screens, and explicit debug checks rather than a
  /// per-frame gameplay system.
  WorldStorageDiagnostics validateStorage() {
    if (_reservedEntities.any(_entities.contains)) {
      throw StateError('Reserved and live entity sets overlap');
    }
    if (_entityLocations.length != _entities.length) {
      throw StateError(
        'Location count ${_entityLocations.length} does not match live entity '
        'count ${_entities.length}',
      );
    }
    if (_archetypeIndex.length != _archetypes.length) {
      throw StateError('Archetype map and index lengths do not match');
    }
    for (var index = 0; index < _archetypeIndex.length; index++) {
      final archetype = _archetypeIndex[index];
      if (archetype.id != index ||
          !identical(_archetypes[archetype.key], archetype)) {
        throw StateError('Archetype index $index is inconsistent');
      }
    }
    final seen = <Entity>{};
    var packedRows = 0;
    var packedColumns = 0;
    var packedValues = 0;
    var cachedTransitions = 0;
    for (final archetype in _archetypeIndex) {
      final keys = archetype.key.keys.toSet();
      if (archetype.columns.length != keys.length ||
          !archetype.columns.keys.every(keys.contains)) {
        throw StateError('Archetype ${archetype.id} column keys do not match');
      }
      packedRows += archetype.entities.length;
      packedColumns += archetype.columns.length;
      cachedTransitions +=
          archetype.addTransitions.length + archetype.removeTransitions.length;
      for (final column in archetype.columns.entries) {
        if (column.value.length != archetype.entities.length) {
          throw StateError(
            'Archetype ${archetype.id} column ${column.key} has '
            '${column.value.length} values for '
            '${archetype.entities.length} rows',
          );
        }
        packedValues += column.value.length;
      }
      for (var row = 0; row < archetype.entities.length; row++) {
        final entity = archetype.entities[row];
        if (!_entities.contains(entity)) {
          throw StateError('Archetype ${archetype.id} contains dead $entity');
        }
        if (!seen.add(entity)) {
          throw StateError('Entity $entity occupies multiple packed rows');
        }
        final location = _entityLocations[entity];
        if (location == null ||
            !identical(location.archetype, archetype) ||
            location.row != row) {
          throw StateError('Entity $entity has an invalid packed location');
        }
      }
      for (final edge in archetype.addTransitions.entries) {
        final expected = <Object>{...keys, edge.key};
        if (keys.contains(edge.key) ||
            !_sameComponentKeys(expected, edge.value.key.keys) ||
            !identical(edge.value.removeTransitions[edge.key], archetype)) {
          throw StateError(
            'Archetype ${archetype.id} has an invalid add edge ${edge.key}',
          );
        }
      }
      for (final edge in archetype.removeTransitions.entries) {
        final expected = <Object>{...keys}..remove(edge.key);
        if (!keys.contains(edge.key) ||
            !_sameComponentKeys(expected, edge.value.key.keys) ||
            !identical(edge.value.addTransitions[edge.key], archetype)) {
          throw StateError(
            'Archetype ${archetype.id} has an invalid remove edge ${edge.key}',
          );
        }
      }
    }
    if (packedRows != _entities.length || seen.length != _entities.length) {
      throw StateError(
        'Packed row count $packedRows does not match live entity count '
        '${_entities.length}',
      );
    }
    return WorldStorageDiagnostics(
      entities: _entities.length,
      reservedEntities: _reservedEntities.length,
      archetypes: _archetypes.length,
      activeArchetypes: activeArchetypeCount,
      packedRows: packedRows,
      packedColumns: packedColumns,
      packedValues: packedValues,
      componentKeys: _componentKeyIds.length,
      cachedTransitions: cachedTransitions,
      pendingCommands: _commands.length,
      changeTick: _changeTick,
    );
  }

  Entity create([Iterable<Object> components = const []]) {
    final entity = reserve();
    materialize(entity, components);
    return entity;
  }

  /// Creates several entities in input order and returns their stable ids.
  ///
  /// Component bundles are snapshotted before the first structural mutation,
  /// so a lazy caller cannot observe or alter a partially-created batch.
  List<Entity> createBatch(Iterable<Iterable<Object>> bundles) {
    final snapshots = [
      for (final bundle in bundles)
        List<Object>.unmodifiable(
          componentRegistry.expand(bundle).map((entry) => entry.$2),
        ),
    ];
    final entities = [for (final _ in snapshots) reserve()];
    materializeBatch(entities, snapshots);
    return List<Entity>.unmodifiable(entities);
  }

  Entity reserve() {
    final int index;
    if (_freeEntityIndices.isNotEmpty) {
      index = _freeEntityIndices.removeLast();
    } else {
      if (_nextEntityIndex > maxEntityIndex) {
        throw StateError('Entity allocator exhausted $maxEntityIndex slots');
      }
      index = _nextEntityIndex++;
      _entityGenerations[index] = 0;
    }
    final entity = Entity.fromParts(index, _entityGenerations[index]!);
    _reservedEntities.add(entity);
    return entity;
  }

  void materialize(Entity entity, [Iterable<Object> components = const []]) {
    _requireStructuralMutationAllowed();
    if (isAlive(entity)) throw StateError('Entity $entity is already alive');
    final expanded = componentRegistry.expand(components);
    final values = <Object, Object?>{
      for (final (type, component) in expanded) type: component,
    };
    if (!_reservedEntities.remove(entity)) {
      throw StateError('Entity $entity was not reserved by this world');
    }
    _entities.add(entity);
    _enterArchetype(entity, values.keys, values: values);
    for (final (type, component) in expanded) {
      final tick = _nextChangeTick();
      (_addedTicks[type] ??= {})[entity] = tick;
      (_changedTicks[type] ??= {})[entity] = tick;
      _notifyAdded(type, entity, component);
    }
    _notifyEntity(entity, spawned: true);
  }

  /// Materializes reserved entities and their bundles in matching input order.
  ///
  /// All iterables and component requirements are expanded before any entity
  /// becomes live. This gives loaders and deferred command buffers one
  /// validation boundary while preserving normal component/entity observers.
  void materializeBatch(
    Iterable<Entity> entities,
    Iterable<Iterable<Object>> bundles,
  ) {
    _requireStructuralMutationAllowed();
    final ids = entities.toList(growable: false);
    final inputs = bundles.toList(growable: false);
    if (ids.length != inputs.length) {
      throw ArgumentError(
        'Batch has ${ids.length} entities but ${inputs.length} bundles',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Batch contains duplicate entity ids');
    }
    final expanded = <List<(Type, Object)>>[
      for (final bundle in inputs)
        componentRegistry.expand(bundle).toList(growable: false),
    ];
    for (final entity in ids) {
      if (isAlive(entity)) {
        throw StateError('Entity $entity is already alive');
      }
      if (!_reservedEntities.contains(entity)) {
        throw StateError('Entity $entity was not reserved by this world');
      }
    }
    for (var index = 0; index < ids.length; index++) {
      materialize(ids[index], expanded[index].map((entry) => entry.$2));
    }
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
    final location = _entityLocations[entity]!;
    final removedComponents = <(Object, Object?)>[
      for (final key in location.archetype.key.keys)
        (key, location.archetype.columns[key]![location.row]),
    ];
    _leaveArchetype(entity);
    for (final (key, component) in removedComponents) {
      _recordRemoved(key, entity);
      _notifyRemoved(key, entity, component);
    }
    _entities.remove(entity);
    _notifyEntity(entity, spawned: false);
    final nextGeneration = entity.generation + 1;
    if (nextGeneration <= maxEntityGeneration) {
      _entityGenerations[entity.index] = nextGeneration;
      _freeEntityIndices.add(entity.index);
    } else {
      _entityGenerations.remove(entity.index);
    }
  }

  /// Destroys a validated entity batch in input order.
  ///
  /// Dead entities retain normal [destroy] no-op semantics. Duplicate ids are
  /// rejected because processing the same generational id twice is almost
  /// always a chunk-lifecycle authoring error.
  void destroyBatch(Iterable<Entity> entities) {
    _requireStructuralMutationAllowed();
    final ids = entities.toList(growable: false);
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Destroy batch contains duplicate entity ids');
    }
    for (final entity in ids) {
      destroy(entity);
    }
  }

  void add<T extends Object>(Entity entity, T component) {
    _requireStructuralMutationAllowed();
    _requireAlive(entity);
    _insertExpanded(entity, component, rootType: T);
  }

  void addObject(Entity entity, Object component) {
    _requireStructuralMutationAllowed();
    _requireAlive(entity);
    _insertExpanded(entity, component, rootType: component.runtimeType);
  }

  /// Inserts one native component bundle with at most one archetype move.
  ///
  /// Explicit values replace existing components. Required-component defaults
  /// are installed only when that component is absent from the entity and the
  /// explicit bundle, matching repeated [add] calls without intermediate
  /// layouts.
  void addAll(Entity entity, Iterable<Object> components) {
    _requireStructuralMutationAllowed();
    _requireAlive(entity);
    final bundle = components.toList(growable: false);
    if (bundle.isEmpty) return;
    final explicitTypes = <Type>{
      for (final component in bundle) component.runtimeType,
    };
    final expanded = componentRegistry.expand(bundle).toList(growable: false);
    _addAllExpanded(entity, expanded, explicitTypes);
  }

  void _addAllExpanded(
    Entity entity,
    List<(Type, Object)> expanded,
    Set<Type> explicitTypes,
  ) {
    final location = _entityLocations[entity]!;
    final values = <Object, Object?>{
      for (final key in location.archetype.key.keys)
        key: location.archetype.columns[key]![location.row],
    };
    final updates = <(Type, Object?, Object, bool)>[];
    for (final (type, component) in expanded) {
      final added = !values.containsKey(type);
      if (!added && !explicitTypes.contains(type)) continue;
      updates.add((type, values[type], component, added));
      values[type] = component;
    }
    if (updates.isEmpty) return;
    if (updates.any((update) => update.$4)) {
      _replaceArchetype(entity, values);
    } else {
      for (final (type, _, component, _) in updates) {
        _writeArchetypeValue(entity, type, component);
      }
    }
    for (final (type, previous, component, added) in updates) {
      final tick = _nextChangeTick();
      if (added) (_addedTicks[type] ??= {})[entity] = tick;
      (_changedTicks[type] ??= {})[entity] = tick;
      if (added) {
        _notifyAdded(type, entity, component);
      } else {
        _notifyReplaced(type, entity, previous, component);
      }
    }
  }

  /// Inserts matching native bundles through one validated batch boundary.
  ///
  /// Entity liveness and component requirement expansion are checked for the
  /// complete input before the first entity changes. Each entity still emits
  /// the same component observers and change ticks as [addAll].
  void addAllBatch(
    Iterable<Entity> entities,
    Iterable<Iterable<Object>> bundles,
  ) {
    _requireStructuralMutationAllowed();
    final ids = entities.toList(growable: false);
    final inputs = [
      for (final bundle in bundles) bundle.toList(growable: false),
    ];
    if (ids.length != inputs.length) {
      throw ArgumentError(
        'Batch has ${ids.length} entities but ${inputs.length} bundles',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Batch contains duplicate entity ids');
    }
    for (final entity in ids) {
      _requireAlive(entity);
    }
    final expanded = [
      for (final bundle in inputs)
        componentRegistry.expand(bundle).toList(growable: false),
    ];
    final explicitTypes = [
      for (final bundle in inputs)
        <Type>{for (final component in bundle) component.runtimeType},
    ];
    for (var index = 0; index < ids.length; index++) {
      _addAllExpanded(ids[index], expanded[index], explicitTypes[index]);
    }
  }

  T? maybeGet<T extends Object>(Entity entity) =>
      _archetypeValue(entity, T) as T?;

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
    markComponentKeyChanged(entity, type);
  }

  /// Marks a native or runtime-defined component as mutably accessed.
  void markComponentKeyChanged(Entity entity, Object key) {
    if (!hasComponentKey(entity, key)) {
      throw StateError('Entity $entity does not have component $key');
    }
    (_changedTicks[key] ??= {})[entity] = _nextChangeTick();
  }

  bool wasAddedSince(Entity entity, Type type, int tick) =>
      wasComponentKeyAddedSince(entity, type, tick);

  bool wasChangedSince(Entity entity, Type type, int tick) =>
      wasComponentKeyChangedSince(entity, type, tick);

  /// Whether [key] was structurally added after [tick].
  bool wasComponentKeyAddedSince(Entity entity, Object key, int tick) =>
      (_addedTicks[key]?[entity] ?? 0) > tick;

  /// Whether [key] was added or mutably updated after [tick].
  bool wasComponentKeyChangedSince(Entity entity, Object key, int tick) =>
      (_changedTicks[key]?[entity] ?? 0) > tick;

  Iterable<Entity> removedSince(Type type, int tick) sync* {
    for (final entry in _removed[type] ?? const <_ComponentRemoval>[]) {
      if (entry.tick > tick) yield entry.entity;
    }
  }

  /// Whether removals newer than [tick] were evicted from bounded history.
  bool removalHistoryTruncatedSince(Type type, int tick) =>
      tick < (_prunedRemovalThroughTicks[type] ?? 0);

  bool wasRuntimeAddedSince(Entity entity, RuntimeComponentKey key, int tick) =>
      wasComponentKeyAddedSince(entity, key, tick);

  bool wasRuntimeChangedSince(
    Entity entity,
    RuntimeComponentKey key,
    int tick,
  ) => wasComponentKeyChangedSince(entity, key, tick);

  Iterable<Entity> runtimeRemovedSince(
    RuntimeComponentKey key,
    int tick,
  ) sync* {
    for (final entry in _removed[key] ?? const <_ComponentRemoval>[]) {
      if (entry.tick > tick) yield entry.entity;
    }
  }

  bool runtimeRemovalHistoryTruncatedSince(RuntimeComponentKey key, int tick) =>
      tick < (_prunedRemovalThroughTicks[key] ?? 0);

  bool has<T extends Object>(Entity entity) => hasComponentKey(entity, T);

  bool hasType(Entity entity, Type type) => hasComponentKey(entity, type);

  Object? maybeGetType(Entity entity, Type type) =>
      _archetypeValue(entity, type);

  /// Returns a reflected native component for mutation and marks it changed.
  Object getMutType(Entity entity, Type type) {
    if (!hasType(entity, type)) {
      throw StateError('Entity $entity does not have component $type');
    }
    final value = _archetypeValue(entity, type)!;
    markChangedType(entity, type);
    return value;
  }

  bool hasRuntime(Entity entity, RuntimeComponentKey key) =>
      hasComponentKey(entity, key);

  bool knowsRuntimeComponent(RuntimeComponentKey key) =>
      _componentKeyIds.containsKey(key);

  Object? getRuntime(Entity entity, RuntimeComponentKey key) =>
      _archetypeValue(entity, key);

  /// Returns a runtime-defined value for mutation and marks it changed.
  ///
  /// Stored null is valid and still counts as mutable access. Missing keys
  /// throw before advancing the world's change tick.
  Object? getRuntimeMut(Entity entity, RuntimeComponentKey key) =>
      getMutComponentKey(entity, key);

  /// Whether the entity's current archetype contains [key].
  bool hasComponentKey(Entity entity, Object key) =>
      _entityLocations[entity]?.archetype.columns.containsKey(key) ?? false;

  /// Reads a native or runtime-defined component through its structural key.
  ///
  /// Runtime component values may themselves be `null`; use [hasComponentKey]
  /// when absence must be distinguished from a stored null value.
  Object? maybeGetComponentKey(Entity entity, Object key) =>
      _archetypeValue(entity, key);

  /// Returns any native/runtime component for mutation and marks it changed.
  Object? getMutComponentKey(Entity entity, Object key) {
    if (!hasComponentKey(entity, key)) {
      throw StateError('Entity $entity does not have component $key');
    }
    final value = _archetypeValue(entity, key);
    markComponentKeyChanged(entity, key);
    return value;
  }

  Set<RuntimeComponentKey> runtimeComponentKeys(Entity entity) {
    _requireAlive(entity);
    return Set<RuntimeComponentKey>.unmodifiable({
      for (final key
          in _entityLocations[entity]?.archetype.key.keys ?? const <Object>[])
        if (key is RuntimeComponentKey) key,
    });
  }

  /// Adds or replaces a runtime-defined component value.
  void addRuntime(Entity entity, RuntimeComponentKey key, Object? component) {
    patchRuntime(entity, upsert: {key: component});
  }

  /// Marks an in-place runtime component mutation as changed.
  void markRuntimeChanged(Entity entity, RuntimeComponentKey key) {
    if (!hasRuntime(entity, key)) {
      throw StateError('Entity $entity does not have runtime component $key');
    }
    (_changedTicks[key] ??= {})[entity] = _nextChangeTick();
  }

  Object? removeRuntime(Entity entity, RuntimeComponentKey key) {
    _requireStructuralMutationAllowed();
    if (!hasRuntime(entity, key)) return null;
    _requireRuntimeRemovalAllowed(entity, key);
    final removed = getRuntime(entity, key);
    _moveArchetype(entity, remove: key);
    _recordRemoved(key, entity);
    _notifyRemoved(key, entity, removed);
    return removed;
  }

  /// Applies a runtime-component patch with at most one archetype transition.
  ///
  /// This is the packed-storage path for Lua bundles and other dynamic
  /// component schemas. Replacement, addition, and removal observers retain
  /// the same ordering as the supplied collections.
  void patchRuntime(
    Entity entity, {
    Map<RuntimeComponentKey, Object?> upsert = const {},
    Iterable<RuntimeComponentKey> remove = const [],
  }) => patchComponentKeys(entity, upsert: upsert, remove: remove);

  /// Atomically patches reflected native and runtime component keys.
  ///
  /// Requirements are expanded per registry, removals are checked against the
  /// final mixed layout, and all structural changes use at most one archetype
  /// transition. This is the storage primitive used by Lua bundles containing
  /// both plugin-native and game-defined components.
  void patchComponentKeys(
    Entity entity, {
    Map<Object, Object?> upsert = const {},
    Iterable<Object> remove = const [],
  }) {
    _requireStructuralMutationAllowed();
    _applyPreparedComponentPatch(
      _prepareComponentPatch(entity, upsert: upsert, remove: remove),
    );
  }

  _PreparedComponentPatch _prepareComponentPatch(
    Entity entity, {
    required Map<Object, Object?> upsert,
    required Iterable<Object> remove,
  }) {
    _requireAlive(entity);
    final removals = remove.toList(growable: false);
    if (removals.toSet().length != removals.length) {
      throw ArgumentError('Component patch contains duplicate removals');
    }
    for (final key in [...upsert.keys, ...removals]) {
      if (key is! Type && key is! RuntimeComponentKey) {
        throw ArgumentError.value(
          key,
          'key',
          'Expected a native Type or RuntimeComponentKey',
        );
      }
    }
    final conflicts = upsert.keys.toSet().intersection(removals.toSet());
    if (conflicts.isNotEmpty) {
      throw ArgumentError(
        'Component patch both upserts and removes $conflicts',
      );
    }
    final nativeInputs = <(Type, Object)>[];
    final runtimeInputs = <RuntimeComponentKey, Object?>{};
    for (final entry in upsert.entries) {
      final key = entry.key;
      if (key is Type) {
        final value = entry.value;
        if (value == null) {
          throw ArgumentError('Native component $key cannot store null');
        }
        nativeInputs.add((key, value));
      } else {
        runtimeInputs[key as RuntimeComponentKey] = entry.value;
      }
    }
    final expandedNative = <(Type, Object)>[];
    for (final (type, value) in nativeInputs) {
      expandedNative.addAll(componentRegistry.expandTyped(type, value));
    }
    final expandedRuntime = runtimeComponentRegistry
        .expand(runtimeInputs)
        .toList(growable: false);
    final location = _entityLocations[entity]!;
    final values = <Object, Object?>{
      for (final key in location.archetype.key.keys)
        key: location.archetype.columns[key]![location.row],
    };
    final removalSet = removals.toSet();
    final remainingNative = <Type>{...componentTypes(entity)}
      ..removeAll(removalSet.whereType<Type>())
      ..addAll(expandedNative.map((entry) => entry.$1));
    final remainingRuntime =
        <RuntimeComponentKey>{...runtimeComponentKeys(entity)}
          ..removeAll(removalSet.whereType<RuntimeComponentKey>())
          ..addAll(expandedRuntime.map((entry) => entry.$1));
    for (final key in removals) {
      final blockers = key is Type
          ? componentRegistry.removalBlockers(remainingNative, key)
          : runtimeComponentRegistry.removalBlockers(
              remainingRuntime,
              key as RuntimeComponentKey,
            );
      if (blockers.isNotEmpty) {
        throw StateError(
          'Cannot remove component $key; required by ${blockers.join(', ')}',
        );
      }
    }
    final removed = <(Object, Object?)>[];
    for (final key in removals) {
      if (!values.containsKey(key)) continue;
      removed.add((key, values.remove(key)));
    }
    final updated = <(Object, Object?, Object?, bool)>[];
    for (final (key, value) in [...expandedNative, ...expandedRuntime]) {
      final explicit = upsert.containsKey(key);
      if (!explicit && values.containsKey(key)) continue;
      final added = !values.containsKey(key);
      updated.add((key, values[key], value, added));
      values[key] = value;
    }
    return (entity: entity, values: values, removed: removed, updated: updated);
  }

  void _applyPreparedComponentPatch(_PreparedComponentPatch patch) {
    if (patch.removed.isEmpty && patch.updated.isEmpty) return;
    final entity = patch.entity;
    final removed = patch.removed;
    final updated = patch.updated;
    final structural = removed.isNotEmpty || updated.any((value) => value.$4);
    if (structural) {
      _replaceArchetype(entity, patch.values);
    } else {
      for (final (key, _, value, _) in updated) {
        _writeArchetypeValue(entity, key, value);
      }
    }
    for (final (key, previous) in removed) {
      _recordRemoved(key, entity);
      _notifyRemoved(key, entity, previous);
    }
    for (final (key, previous, value, added) in updated) {
      final tick = _nextChangeTick();
      if (added) (_addedTicks[key] ??= {})[entity] = tick;
      (_changedTicks[key] ??= {})[entity] = tick;
      if (added) {
        _notifyAdded(key, entity, value);
      } else {
        _notifyReplaced(key, entity, previous, value);
      }
    }
  }

  /// Applies matching mixed-component patches with one transition per entity.
  ///
  /// Inputs are snapshotted before mutation, duplicate entities are rejected,
  /// and each patch retains the validation and lifecycle semantics of
  /// [patchComponentKeys]. This is useful for editor operations, streamed
  /// chunks, and other type-erased plugin boundaries.
  void patchComponentKeysBatch(
    Iterable<Entity> entities, {
    required Iterable<Map<Object, Object?>> upsert,
    Iterable<Iterable<Object>>? remove,
  }) {
    _requireStructuralMutationAllowed();
    final ids = List<Entity>.unmodifiable(entities);
    final updates = [
      for (final values in upsert) Map<Object, Object?>.unmodifiable(values),
    ];
    final removals = remove == null
        ? List<List<Object>>.generate(ids.length, (_) => const <Object>[])
        : [for (final keys in remove) List<Object>.unmodifiable(keys)];
    if (ids.length != updates.length || ids.length != removals.length) {
      throw ArgumentError(
        'Batch has ${ids.length} entities, ${updates.length} updates, and '
        '${removals.length} removal lists',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Component patch batch contains duplicate entities');
    }
    final patches = <_PreparedComponentPatch>[
      for (var index = 0; index < ids.length; index++)
        _prepareComponentPatch(
          ids[index],
          upsert: updates[index],
          remove: removals[index],
        ),
    ];
    for (final patch in patches) {
      _applyPreparedComponentPatch(patch);
    }
  }

  /// Observes immediate lifecycle changes for one runtime component key.
  WorldObserver observeRuntime(
    RuntimeComponentKey key, {
    void Function(World, Entity, Object?)? onAdd,
    void Function(World, Entity, Object?, Object?)? onReplace,
    void Function(World, Entity, Object?)? onRemove,
  }) => observeComponentKey(
    key,
    onAdd: onAdd,
    onReplace: onReplace,
    onRemove: onRemove,
  );

  /// Observes a native [Type] or runtime component key discovered at runtime.
  WorldObserver observeComponentKey(
    Object key, {
    void Function(World, Entity, Object?)? onAdd,
    void Function(World, Entity, Object?, Object?)? onReplace,
    void Function(World, Entity, Object?)? onRemove,
  }) {
    if (key is! Type && key is! RuntimeComponentKey) {
      throw ArgumentError.value(
        key,
        'key',
        'Expected a native Type or RuntimeComponentKey',
      );
    }
    if (onAdd == null && onReplace == null && onRemove == null) {
      throw ArgumentError('At least one component observer is required');
    }
    final observer = _ComponentObservers(
      onAdd: onAdd,
      onReplace: onReplace,
      onRemove: onRemove,
    );
    final observers = _componentObservers[key] ??= <_ComponentObservers>[];
    observers.add(observer);
    return WorldObserver(() {
      observers.remove(observer);
      if (observers.isEmpty) _componentObservers.remove(key);
    });
  }

  /// Runtime component types currently attached to [entity].
  Set<Type> componentTypes(Entity entity) {
    _requireAlive(entity);
    return Set<Type>.unmodifiable({
      for (final key in _entityLocations[entity]!.archetype.key.keys)
        if (key is Type) key,
    });
  }

  /// Immutable type-to-value snapshot of the entity's current components.
  Map<Type, Object> components(Entity entity) {
    _requireAlive(entity);
    final location = _entityLocations[entity]!;
    return Map<Type, Object>.unmodifiable({
      for (final key in location.archetype.key.keys)
        if (key is Type)
          key: location.archetype.columns[key]![location.row] as Object,
    });
  }

  T? remove<T extends Object>(Entity entity) {
    _requireStructuralMutationAllowed();
    _requireRemovalAllowed(entity, T);
    final removed = maybeGet<T>(entity);
    if (removed == null) return null;
    _moveArchetype(entity, remove: T);
    _recordRemoved(T, entity);
    _notifyRemoved(T, entity, removed);
    return removed;
  }

  Object? removeType(Entity entity, Type type) {
    _requireStructuralMutationAllowed();
    _requireRemovalAllowed(entity, type);
    if (!hasType(entity, type)) return null;
    final removed = maybeGetType(entity, type)!;
    _moveArchetype(entity, remove: type);
    _recordRemoved(type, entity);
    _notifyRemoved(type, entity, removed);
    return removed;
  }

  /// Removes several native component types with one archetype transition.
  ///
  /// Requirement blockers are evaluated against the final component set, so a
  /// requiring component and its requirement may be removed together.
  void removeTypes(Entity entity, Iterable<Type> types) {
    _requireStructuralMutationAllowed();
    _requireAlive(entity);
    final requested = types.toList(growable: false);
    if (requested.toSet().length != requested.length) {
      throw ArgumentError('Removal bundle contains duplicate component types');
    }
    final present = [
      for (final type in requested)
        if (hasType(entity, type)) type,
    ];
    if (present.isEmpty) return;
    final remaining = <Type>{...componentTypes(entity)}..removeAll(present);
    for (final type in present) {
      final blockers = componentRegistry.removalBlockers(remaining, type);
      if (blockers.isNotEmpty) {
        throw StateError(
          'Cannot remove component $type; required by ${blockers.join(', ')}',
        );
      }
    }
    final location = _entityLocations[entity]!;
    final values = <Object, Object?>{
      for (final key in location.archetype.key.keys)
        key: location.archetype.columns[key]![location.row],
    };
    final removed = <(Type, Object)>[
      for (final type in present) (type, values.remove(type)!),
    ];
    _replaceArchetype(entity, values);
    for (final (type, value) in removed) {
      _recordRemoved(type, entity);
      _notifyRemoved(type, entity, value);
    }
  }

  /// Removes matching component bundles after preflighting the complete batch.
  void removeTypesBatch(
    Iterable<Entity> entities,
    Iterable<Iterable<Type>> removals,
  ) {
    _requireStructuralMutationAllowed();
    final ids = entities.toList(growable: false);
    final inputs = [
      for (final types in removals) types.toList(growable: false),
    ];
    if (ids.length != inputs.length) {
      throw ArgumentError(
        'Batch has ${ids.length} entities but ${inputs.length} removals',
      );
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Batch contains duplicate entity ids');
    }
    for (var index = 0; index < ids.length; index++) {
      final entity = ids[index];
      _requireAlive(entity);
      final requested = inputs[index];
      if (requested.toSet().length != requested.length) {
        throw ArgumentError(
          'Removal batch entry $index contains duplicate component types',
        );
      }
      final present = requested.where((type) => hasType(entity, type)).toSet();
      final remaining = <Type>{...componentTypes(entity)}..removeAll(present);
      for (final type in present) {
        final blockers = componentRegistry.removalBlockers(remaining, type);
        if (blockers.isNotEmpty) {
          throw StateError(
            'Cannot remove component $type; required by ${blockers.join(', ')}',
          );
        }
      }
    }
    for (var index = 0; index < ids.length; index++) {
      removeTypes(ids[index], inputs[index]);
    }
  }

  /// Observes immediate lifecycle changes for one typed component.
  ///
  /// Observer callbacks may inspect the world and queue [defer] commands, but
  /// direct structural mutation is rejected until the notification completes.
  WorldObserver observe<T extends Object>({
    ComponentAddedObserver<T>? onAdd,
    ComponentReplacedObserver<T>? onReplace,
    ComponentRemovedObserver<T>? onRemove,
  }) => observeComponentKey(
    T,
    onAdd: onAdd == null
        ? null
        : (world, entity, component) => onAdd(world, entity, component as T),
    onReplace: onReplace == null
        ? null
        : (world, entity, previous, component) =>
              onReplace(world, entity, previous as T, component as T),
    onRemove: onRemove == null
        ? null
        : (world, entity, component) => onRemove(world, entity, component as T),
  );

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
    final addedTicks = _addedTicks[T] ?? const <Entity, int>{};
    final changedTicks = _changedTicks[T] ?? const <Entity, int>{};
    final removals = _removed[T] ?? const <_ComponentRemoval>[];
    final added = <(Entity, T)>[];
    final changed = <(Entity, T)>[];
    for (final entry in addedTicks.entries) {
      if (entry.value <= since || !has<T>(entry.key)) continue;
      added.add((entry.key, get<T>(entry.key)));
    }
    for (final entry in changedTicks.entries) {
      if (entry.value <= since || !has<T>(entry.key)) continue;
      changed.add((entry.key, get<T>(entry.key)));
    }
    added.sort((a, b) => a.$1.id.compareTo(b.$1.id));
    changed.sort((a, b) => a.$1.id.compareTo(b.$1.id));
    final removalSequence = _removalSequences[T] ?? 0;
    final firstAvailableSequence = removals.isEmpty
        ? removalSequence + 1
        : removals.first.sequence;
    final missedRemovals = firstAvailableSequence > cursor._removalSequence + 1
        ? firstAvailableSequence - cursor._removalSequence - 1
        : 0;
    final removed = <Entity>[
      for (final entry in removals)
        if (entry.sequence > cursor._removalSequence) entry.entity,
    ];
    cursor._tick = through;
    cursor
      .._removalSequence = removalSequence
      .._missedRemovals += missedRemovals;
    return ComponentChanges(
      added: added,
      changed: changed,
      removed: removed,
      missedRemovals: missedRemovals,
      throughTick: through,
    );
  }

  /// Reads lifecycle changes for [key] and advances an independent cursor.
  RuntimeComponentChanges readRuntimeChanges(
    RuntimeComponentKey key,
    RuntimeComponentChangeCursor cursor,
  ) {
    final since = cursor._tick;
    final through = _changeTick;
    final addedTicks = _addedTicks[key] ?? const <Entity, int>{};
    final changedTicks = _changedTicks[key] ?? const <Entity, int>{};
    final removals = _removed[key] ?? const <_ComponentRemoval>[];
    final added = <(Entity, Object?)>[];
    final changed = <(Entity, Object?)>[];
    for (final entry in addedTicks.entries) {
      if (entry.value <= since || !hasRuntime(entry.key, key)) continue;
      added.add((entry.key, getRuntime(entry.key, key)));
    }
    for (final entry in changedTicks.entries) {
      if (entry.value <= since || !hasRuntime(entry.key, key)) continue;
      changed.add((entry.key, getRuntime(entry.key, key)));
    }
    added.sort((a, b) => a.$1.id.compareTo(b.$1.id));
    changed.sort((a, b) => a.$1.id.compareTo(b.$1.id));
    final removalSequence = _removalSequences[key] ?? 0;
    final firstAvailableSequence = removals.isEmpty
        ? removalSequence + 1
        : removals.first.sequence;
    final missedRemovals = firstAvailableSequence > cursor._removalSequence + 1
        ? firstAvailableSequence - cursor._removalSequence - 1
        : 0;
    final removed = <Entity>[
      for (final entry in removals)
        if (entry.sequence > cursor._removalSequence) entry.entity,
    ];
    cursor._tick = through;
    cursor
      .._removalSequence = removalSequence
      .._missedRemovals += missedRemovals;
    return RuntimeComponentChanges(
      added: added,
      changed: changed,
      removed: removed,
      missedRemovals: missedRemovals,
      throughTick: through,
    );
  }

  /// Reads lifecycle changes for a native or runtime key discovered at runtime.
  ComponentKeyChanges readComponentKeyChanges(
    Object key,
    ComponentKeyChangeCursor cursor,
  ) {
    if (key is! Type && key is! RuntimeComponentKey) {
      throw ArgumentError.value(
        key,
        'key',
        'Expected a native Type or RuntimeComponentKey',
      );
    }
    final since = cursor._tick;
    final through = _changeTick;
    final addedTicks = _addedTicks[key] ?? const <Entity, int>{};
    final changedTicks = _changedTicks[key] ?? const <Entity, int>{};
    final removals = _removed[key] ?? const <_ComponentRemoval>[];
    final added = <(Entity, Object?)>[];
    final changed = <(Entity, Object?)>[];
    for (final entry in addedTicks.entries) {
      if (entry.value <= since || !hasComponentKey(entry.key, key)) continue;
      added.add((entry.key, maybeGetComponentKey(entry.key, key)));
    }
    for (final entry in changedTicks.entries) {
      if (entry.value <= since || !hasComponentKey(entry.key, key)) continue;
      changed.add((entry.key, maybeGetComponentKey(entry.key, key)));
    }
    added.sort((a, b) => a.$1.id.compareTo(b.$1.id));
    changed.sort((a, b) => a.$1.id.compareTo(b.$1.id));
    final removalSequence = _removalSequences[key] ?? 0;
    final firstAvailableSequence = removals.isEmpty
        ? removalSequence + 1
        : removals.first.sequence;
    final missedRemovals = firstAvailableSequence > cursor._removalSequence + 1
        ? firstAvailableSequence - cursor._removalSequence - 1
        : 0;
    final removed = <Entity>[
      for (final entry in removals)
        if (entry.sequence > cursor._removalSequence) entry.entity,
    ];
    cursor
      .._tick = through
      .._removalSequence = removalSequence
      .._missedRemovals += missedRemovals;
    return ComponentKeyChanges(
      key: key,
      added: added,
      changed: changed,
      removed: removed,
      missedRemovals: missedRemovals,
      throughTick: through,
    );
  }

  Iterable<(Entity, T)> query<T extends Object>() sync* {
    final rows = queryUnordered<T>().toList(growable: false)
      ..sort((a, b) => a.$1.id.compareTo(b.$1.id));
    yield* rows;
  }

  /// Traverses packed rows directly in archetype order without sorting.
  ///
  /// Prefer this in order-independent hot systems. Structural changes can
  /// alter iteration order through swap removal; use [query] when stable
  /// entity-id order is part of gameplay or tooling behavior.
  Iterable<(Entity, T)> queryUnordered<T extends Object>() sync* {
    for (final archetype in _archetypeIndex) {
      final column = archetype.columns[T];
      if (column == null) continue;
      for (var row = 0; row < archetype.entities.length; row++) {
        yield (archetype.entities[row], column[row] as T);
      }
    }
  }

  /// Reads one typed column mutably and conservatively marks yielded rows.
  ///
  /// Like Bevy's `&mut T`, merely yielding a row counts as mutable access even
  /// when the caller ultimately leaves the component object unchanged.
  Iterable<(Entity, T)> queryMut<T extends Object>() sync* {
    for (final row in queryRowsMut(write: <Object>[T])) {
      yield (row.entity, row.component<T>());
    }
  }

  /// Mutable single-column traversal in direct packed archetype order.
  Iterable<(Entity, T)> queryMutUnordered<T extends Object>() sync* {
    for (final row in queryRowsMutUnordered(write: <Object>[T])) {
      yield (row.entity, row.component<T>());
    }
  }

  Iterable<(Entity, A, B)> query2<A extends Object, B extends Object>() sync* {
    final rows = query2Unordered<A, B>().toList(growable: false)
      ..sort((a, b) => a.$1.id.compareTo(b.$1.id));
    yield* rows;
  }

  /// Two-component packed traversal in unspecified archetype row order.
  Iterable<(Entity, A, B)>
  query2Unordered<A extends Object, B extends Object>() sync* {
    for (final archetype in _archetypeIndex) {
      final aColumn = archetype.columns[A];
      final bColumn = archetype.columns[B];
      if (aColumn == null || bColumn == null) continue;
      for (var row = 0; row < archetype.entities.length; row++) {
        yield (archetype.entities[row], aColumn[row] as A, bColumn[row] as B);
      }
    }
  }

  Iterable<(Entity, A, B, C)>
  query3<A extends Object, B extends Object, C extends Object>() sync* {
    final rows = query3Unordered<A, B, C>().toList(growable: false)
      ..sort((a, b) => a.$1.id.compareTo(b.$1.id));
    yield* rows;
  }

  /// Three-component packed traversal in unspecified archetype row order.
  Iterable<(Entity, A, B, C)> query3Unordered<
    A extends Object,
    B extends Object,
    C extends Object
  >() sync* {
    for (final archetype in _archetypeIndex) {
      final aColumn = archetype.columns[A];
      final bColumn = archetype.columns[B];
      final cColumn = archetype.columns[C];
      if (aColumn == null || bColumn == null || cColumn == null) continue;
      for (var row = 0; row < archetype.entities.length; row++) {
        yield (
          archetype.entities[row],
          aColumn[row] as A,
          bColumn[row] as B,
          cColumn[row] as C,
        );
      }
    }
  }

  Iterable<Entity> queryTypes({
    Iterable<Type> withTypes = const <Type>[],
    Iterable<Type> anyTypes = const <Type>[],
    Iterable<Type> withoutTypes = const <Type>[],
  }) => queryComponentKeys(
    withKeys: withTypes,
    anyKeys: anyTypes,
    withoutKeys: withoutTypes,
  );

  /// Prepares a reusable structural query bound to this world.
  ComponentQueryPlan prepareComponentQuery({
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) {
    final all = Set<Object>.unmodifiable(withKeys);
    final none = Set<Object>.unmodifiable(withoutKeys);
    final impossible = all.intersection(none);
    if (impossible.isNotEmpty) {
      throw ArgumentError(
        'Query requires and excludes the same component keys: $impossible',
      );
    }
    return ComponentQueryPlan._(
      world: this,
      all: all,
      any: Set<Object>.unmodifiable(anyKeys),
      none: none,
      anyOf: List<ComponentQueryClause>.unmodifiable(anyOf),
    );
  }

  Iterable<_WorldArchetype> _preparedArchetypes(ComponentQueryPlan plan) sync* {
    if (!identical(plan.world, this)) {
      throw ArgumentError('A component query plan belongs to another World');
    }
    if (plan._scanned < _archetypeIndex.length) {
      final start = plan._scanned;
      for (var index = plan._scanned; index < _archetypeIndex.length; index++) {
        final archetype = _archetypeIndex[index];
        if (_archetypeMatchesPlan(archetype, plan)) {
          plan._matches.add(archetype);
        }
      }
      plan._lastRefreshChecks = _archetypeIndex.length - start;
      plan._archetypeChecks += plan._lastRefreshChecks;
      plan._scanned = _archetypeIndex.length;
      plan._refreshes++;
    }
    yield* plan._matches;
  }

  bool _archetypeMatchesPlan(
    _WorldArchetype archetype,
    ComponentQueryPlan plan,
  ) {
    final keys = archetype.key.keys;
    return plan.all.every(keys.contains) &&
        (plan.any.isEmpty || plan.any.any(keys.contains)) &&
        !plan.none.any(keys.contains) &&
        (plan.anyOf.isEmpty ||
            plan.anyOf.any((clause) => clause.matches(keys)));
  }

  /// Tests one entity against a prepared structural query in constant time.
  bool matchesPrepared(ComponentQueryPlan plan, Entity entity) {
    if (!identical(plan.world, this)) {
      throw ArgumentError('A component query plan belongs to another World');
    }
    final location = _entityLocations[entity];
    return location != null && _archetypeMatchesPlan(location.archetype, plan);
  }

  /// Filters an application-owned entity list without scanning the world.
  ///
  /// Input order and duplicates are preserved; dead and non-matching entities
  /// are omitted. This is useful for selections, relationship targets, and
  /// network-interest sets that are already represented as entity ids.
  Iterable<Entity> queryManyPrepared(
    ComponentQueryPlan plan,
    Iterable<Entity> entities,
  ) sync* {
    for (final entity in entities) {
      if (matchesPrepared(plan, entity)) yield entity;
    }
  }

  /// Fetches packed rows for an application-owned entity list in input order.
  Iterable<WorldComponentRow> queryRowsManyPrepared(
    ComponentQueryPlan plan,
    Iterable<Entity> entities, {
    required Iterable<Object> select,
    Iterable<Object> optional = const <Object>[],
    Iterable<Object> presence = const <Object>[],
  }) sync* {
    final selected = <Object>{...select}.toList(growable: false);
    final optionalSelected = <Object>{...optional}
        .where((key) => !selected.contains(key))
        .toList(growable: false);
    final presenceSelected = <Object>{...presence}.toList(growable: false);
    for (final entity in entities) {
      if (!matchesPrepared(plan, entity)) continue;
      final location = _entityLocations[entity]!;
      final archetype = location.archetype;
      final keys = archetype.key.keys;
      if (!selected.every(keys.contains)) continue;
      final row = location.row;
      yield WorldComponentRow(
        entity: entity,
        present: <Object>{
          ...selected,
          for (final key in optionalSelected)
            if (keys.contains(key)) key,
          for (final key in presenceSelected)
            if (keys.contains(key)) key,
        },
        values: {
          for (final key in selected) key: archetype.columns[key]![row],
          for (final key in optionalSelected)
            if (archetype.columns[key] case final column?) key: column[row],
        },
      );
    }
  }

  /// Executes a prepared query in deterministic entity-id order.
  Iterable<Entity> queryPrepared(ComponentQueryPlan plan) sync* {
    final entities = queryPreparedUnordered(plan).toList(growable: false)
      ..sort((a, b) => a.id.compareTo(b.id));
    yield* entities;
  }

  /// Executes a prepared query directly in packed archetype order.
  Iterable<Entity> queryPreparedUnordered(ComponentQueryPlan plan) sync* {
    for (final archetype in _preparedArchetypes(plan)) {
      yield* archetype.entities;
    }
  }

  /// Fetches columns from a prepared query in deterministic entity-id order.
  Iterable<WorldComponentRow> queryRowsPrepared(
    ComponentQueryPlan plan, {
    required Iterable<Object> select,
    Iterable<Object> optional = const <Object>[],
    Iterable<Object> presence = const <Object>[],
  }) sync* {
    final rows =
        queryRowsPreparedUnordered(
            plan,
            select: select,
            optional: optional,
            presence: presence,
          ).toList(growable: false)
          ..sort((a, b) => a.entity.id.compareTo(b.entity.id));
    yield* rows;
  }

  /// Fetches columns from a prepared query in packed archetype order.
  Iterable<WorldComponentRow> queryRowsPreparedUnordered(
    ComponentQueryPlan plan, {
    required Iterable<Object> select,
    Iterable<Object> optional = const <Object>[],
    Iterable<Object> presence = const <Object>[],
  }) sync* {
    final selected = <Object>{...select}.toList(growable: false);
    final optionalSelected = <Object>{...optional}
        .where((key) => !selected.contains(key))
        .toList(growable: false);
    final presenceSelected = <Object>{...presence}.toList(growable: false);
    for (final archetype in _preparedArchetypes(plan)) {
      final keys = archetype.key.keys;
      if (!selected.every(keys.contains)) continue;
      for (var row = 0; row < archetype.entities.length; row++) {
        yield WorldComponentRow(
          entity: archetype.entities[row],
          present: <Object>{
            ...selected,
            for (final key in optionalSelected)
              if (keys.contains(key)) key,
            for (final key in presenceSelected)
              if (keys.contains(key)) key,
          },
          values: {
            for (final key in selected) key: archetype.columns[key]![row],
            for (final key in optionalSelected)
              if (archetype.columns[key] case final column?) key: column[row],
          },
        );
      }
    }
  }

  /// Queries native [Type] and [RuntimeComponentKey] identities together.
  Iterable<Entity> queryComponentKeys({
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) sync* {
    final required = withKeys.toList(growable: false);
    final any = anyKeys.toList(growable: false);
    final excluded = withoutKeys.toList(growable: false);
    final candidates = queryComponentKeysUnordered(
      withKeys: required,
      anyKeys: any,
      withoutKeys: excluded,
      anyOf: anyOf,
    ).toList(growable: false);
    candidates.sort((a, b) => a.id.compareTo(b.id));
    yield* candidates;
  }

  /// Mixed native/runtime structural query in direct packed-row order.
  Iterable<Entity> queryComponentKeysUnordered({
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) sync* {
    final required = withKeys.toList(growable: false);
    final any = anyKeys.toList(growable: false);
    final excluded = withoutKeys.toList(growable: false);
    final alternatives = anyOf.toList(growable: false);
    for (final archetype in _archetypeIndex) {
      if (archetype.entities.isEmpty) continue;
      final keys = archetype.key.keys;
      if (!required.every(keys.contains) ||
          (any.isNotEmpty && !any.any(keys.contains)) ||
          excluded.any(keys.contains) ||
          (alternatives.isNotEmpty &&
              !alternatives.any((clause) => clause.matches(keys)))) {
        continue;
      }
      yield* archetype.entities;
    }
  }

  /// Fetches arbitrary native and runtime component columns in entity-id order.
  ///
  /// Every key in [select] is an implicit required component. Use
  /// [queryRowsUnordered] in order-independent hot systems to avoid sorting.
  Iterable<WorldComponentRow> queryRows({
    required Iterable<Object> select,
    Iterable<Object> optional = const <Object>[],
    Iterable<Object> presence = const <Object>[],
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) sync* {
    final rows =
        queryRowsUnordered(
            select: select,
            optional: optional,
            presence: presence,
            withKeys: withKeys,
            anyKeys: anyKeys,
            withoutKeys: withoutKeys,
            anyOf: anyOf,
          ).toList(growable: false)
          ..sort((a, b) => a.entity.id.compareTo(b.entity.id));
    yield* rows;
  }

  /// Fetches arbitrary component columns directly in packed archetype order.
  ///
  /// Structural mutation during lazy iteration is unsupported because it can
  /// move rows between archetypes. Defer those changes until iteration ends.
  Iterable<WorldComponentRow> queryRowsUnordered({
    required Iterable<Object> select,
    Iterable<Object> optional = const <Object>[],
    Iterable<Object> presence = const <Object>[],
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) sync* {
    final selected = <Object>{...select}.toList(growable: false);
    final optionalSelected = <Object>{...optional}
        .where((key) => !selected.contains(key))
        .toList(growable: false);
    final presenceSelected = <Object>{...presence}.toList(growable: false);
    final required = <Object>{...withKeys, ...selected};
    final any = anyKeys.toList(growable: false);
    final excluded = withoutKeys.toList(growable: false);
    final alternatives = anyOf.toList(growable: false);
    final impossible = required.where(excluded.contains).toList();
    if (impossible.isNotEmpty) {
      throw ArgumentError(
        'Query requires and excludes the same component keys: $impossible',
      );
    }
    for (final archetype in _archetypeIndex) {
      if (archetype.entities.isEmpty) continue;
      final keys = archetype.key.keys;
      if (!required.every(keys.contains) ||
          (any.isNotEmpty && !any.any(keys.contains)) ||
          excluded.any(keys.contains) ||
          (alternatives.isNotEmpty &&
              !alternatives.any((clause) => clause.matches(keys)))) {
        continue;
      }
      for (var row = 0; row < archetype.entities.length; row++) {
        yield WorldComponentRow(
          entity: archetype.entities[row],
          present: <Object>{
            ...selected,
            for (final key in optionalSelected)
              if (keys.contains(key)) key,
            for (final key in presenceSelected)
              if (keys.contains(key)) key,
          },
          values: {
            for (final key in selected) key: archetype.columns[key]![row],
            for (final key in optionalSelected)
              if (archetype.columns[key] case final column?) key: column[row],
          },
        );
      }
    }
  }

  /// Fetches declared read/write columns and marks writable values changed.
  ///
  /// [read] and [write] keys are implicit structural requirements. Writable
  /// keys are marked only as rows are consumed, preserving lazy query behavior.
  Iterable<WorldComponentRow> queryRowsMut({
    Iterable<Object> read = const <Object>[],
    Iterable<Object> optionalRead = const <Object>[],
    Iterable<Object> presence = const <Object>[],
    required Iterable<Object> write,
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) sync* {
    final writable = <Object>{...write}.toList(growable: false);
    if (writable.isEmpty) {
      throw ArgumentError.value(write, 'write', 'must not be empty');
    }
    final selected = <Object>{...read, ...writable}.toList(growable: false);
    for (final row in queryRows(
      select: selected,
      optional: optionalRead,
      presence: presence,
      withKeys: withKeys,
      anyKeys: anyKeys,
      withoutKeys: withoutKeys,
      anyOf: anyOf,
    )) {
      for (final key in writable) {
        markComponentKeyChanged(row.entity, key);
      }
      yield row;
    }
  }

  /// Mutable mixed-column traversal in direct packed archetype order.
  Iterable<WorldComponentRow> queryRowsMutUnordered({
    Iterable<Object> read = const <Object>[],
    Iterable<Object> optionalRead = const <Object>[],
    Iterable<Object> presence = const <Object>[],
    required Iterable<Object> write,
    Iterable<Object> withKeys = const <Object>[],
    Iterable<Object> anyKeys = const <Object>[],
    Iterable<Object> withoutKeys = const <Object>[],
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) sync* {
    final writable = <Object>{...write}.toList(growable: false);
    if (writable.isEmpty) {
      throw ArgumentError.value(write, 'write', 'must not be empty');
    }
    final selected = <Object>{...read, ...writable}.toList(growable: false);
    for (final row in queryRowsUnordered(
      select: selected,
      optional: optionalRead,
      presence: presence,
      withKeys: withKeys,
      anyKeys: anyKeys,
      withoutKeys: withoutKeys,
      anyOf: anyOf,
    )) {
      for (final key in writable) {
        markComponentKeyChanged(row.entity, key);
      }
      yield row;
    }
  }

  CommandErrorHandler? get commandErrorHandler => _commandErrorHandler;

  void setCommandErrorHandler(CommandErrorHandler? handler) =>
      _commandErrorHandler = handler;

  void defer(
    WorldCommand command, {
    String name = 'deferred command',
    CommandErrorHandler? onError,
  }) => _commands.add(_QueuedWorldCommand(command, name, onError));

  void flush() {
    while (_commands.isNotEmpty) {
      final commands = List<_QueuedWorldCommand>.of(_commands);
      _commands.clear();
      for (final queued in commands) {
        try {
          queued.command(this);
        } catch (error, stackTrace) {
          final directive = (queued.onError ?? _commandErrorHandler)?.call(
            CommandFailure(
              world: this,
              name: queued.name,
              error: error,
              stackTrace: stackTrace,
            ),
          );
          if (directive != CommandErrorDirective.continueFlushing) {
            Error.throwWithStackTrace(error, stackTrace);
          }
        }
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
    final added = !hasType(entity, type);
    final previous = maybeGetType(entity, type);
    if (added) {
      _moveArchetype(entity, add: type, addedValue: component);
    } else {
      _writeArchetypeValue(entity, type, component);
    }
    final tick = _nextChangeTick();
    if (added) (_addedTicks[type] ??= {})[entity] = tick;
    (_changedTicks[type] ??= {})[entity] = tick;
    if (notify) {
      if (added) {
        _notifyAdded(type, entity, component);
      } else {
        _notifyReplaced(type, entity, previous, component);
      }
    }
  }

  void _insertExpanded(
    Entity entity,
    Object component, {
    required Type rootType,
  }) {
    for (final (type, value) in componentRegistry.expandTyped(
      rootType,
      component,
    )) {
      if (type == rootType || !hasType(entity, type)) {
        _insert(type, entity, value);
      }
    }
  }

  void _requireRemovalAllowed(Entity entity, Type type) {
    if (!hasType(entity, type)) return;
    final blockers = componentRegistry.removalBlockers(
      componentTypes(entity),
      type,
    );
    if (blockers.isNotEmpty) {
      throw StateError(
        'Cannot remove component $type; required by ${blockers.join(', ')}',
      );
    }
  }

  void _requireRuntimeRemovalAllowed(Entity entity, RuntimeComponentKey key) {
    final blockers = runtimeComponentRegistry.removalBlockers(
      runtimeComponentKeys(entity),
      key,
    );
    if (blockers.isNotEmpty) {
      throw StateError(
        'Cannot remove runtime component $key; required by ${blockers.join(', ')}',
      );
    }
  }

  void _recordRemoved(Object key, Entity entity) {
    final removals = _removed[key] ??= <_ComponentRemoval>[];
    final sequence = (_removalSequences[key] ?? 0) + 1;
    _removalSequences[key] = sequence;
    removals.add(_ComponentRemoval(entity, _nextChangeTick(), sequence));
    if (removals.length > maxRetainedRemovalsPerType) {
      final overflow = removals.length - maxRetainedRemovalsPerType;
      _prunedRemovalThroughTicks[key] = removals[overflow - 1].tick;
      removals.removeRange(0, overflow);
      _prunedRemovals[key] = (_prunedRemovals[key] ?? 0) + overflow;
    }
    final added = _addedTicks[key]?..remove(entity);
    final changed = _changedTicks[key]?..remove(entity);
    if (added?.isEmpty ?? false) _addedTicks.remove(key);
    if (changed?.isEmpty ?? false) _changedTicks.remove(key);
  }

  int _nextChangeTick() => ++_changeTick;

  _ArchetypeKey _archetypeKey(Iterable<Object> keys) {
    final ordered = keys.toList(growable: false);
    for (final key in ordered) {
      _componentKeyIds.putIfAbsent(key, () => _nextComponentKeyId++);
    }
    ordered.sort(
      (a, b) => _componentKeyIds[a]!.compareTo(_componentKeyIds[b]!),
    );
    return _ArchetypeKey(ordered);
  }

  void _enterArchetype(
    Entity entity,
    Iterable<Object> keys, {
    Map<Object, Object?> values = const <Object, Object?>{},
  }) => _enterResolvedArchetype(entity, _resolveArchetype(keys), values);

  _WorldArchetype _resolveArchetype(Iterable<Object> keys) {
    final key = _archetypeKey(keys);
    final existing = _archetypes[key];
    if (existing != null) return existing;
    final archetype = _WorldArchetype(_nextArchetypeId++, key);
    _archetypes[key] = archetype;
    _archetypeIndex.add(archetype);
    return archetype;
  }

  void _enterResolvedArchetype(
    Entity entity,
    _WorldArchetype archetype,
    Map<Object, Object?> values,
  ) {
    if (_entityLocations.containsKey(entity)) {
      throw StateError('Entity $entity already has an archetype location');
    }
    for (final componentKey in archetype.key.keys) {
      if (!values.containsKey(componentKey)) {
        throw StateError('Missing component value for $componentKey');
      }
    }
    final row = archetype.entities.length;
    archetype.entities.add(entity);
    for (final componentKey in archetype.key.keys) {
      archetype.columns[componentKey]!.add(values[componentKey]);
    }
    _entityLocations[entity] = _EntityArchetypeLocation(archetype, row);
  }

  void _leaveArchetype(Entity entity) {
    final location = _entityLocations.remove(entity);
    if (location == null) return;
    final rows = location.archetype.entities;
    final lastRow = rows.length - 1;
    if (location.row != lastRow) {
      final moved = rows[lastRow];
      rows[location.row] = moved;
      _entityLocations[moved] = _EntityArchetypeLocation(
        location.archetype,
        location.row,
      );
    }
    rows.removeLast();
    for (final column in location.archetype.columns.values) {
      if (location.row != lastRow) column[location.row] = column[lastRow];
      column.removeLast();
    }
  }

  void _moveArchetype(
    Entity entity, {
    Object? add,
    Object? addedValue,
    Object? remove,
  }) {
    final location = _entityLocations[entity];
    if (location == null) return;
    final current = location.archetype;
    final keys = <Object>{...current.key.keys};
    if (add != null && !keys.add(add)) return;
    if (remove != null && !keys.remove(remove)) return;
    final values = <Object, Object?>{
      for (final key in current.key.keys)
        key: current.columns[key]![location.row],
    };
    if (add != null) values[add] = addedValue;
    if (remove != null) values.remove(remove);
    final _WorldArchetype target;
    if (add != null && remove == null) {
      target = current.addTransitions[add] ?? _resolveArchetype(keys);
      current.addTransitions[add] = target;
      target.removeTransitions[add] = current;
    } else if (remove != null && add == null) {
      target = current.removeTransitions[remove] ?? _resolveArchetype(keys);
      current.removeTransitions[remove] = target;
      target.addTransitions[remove] = current;
    } else {
      target = _resolveArchetype(keys);
    }
    _leaveArchetype(entity);
    _enterResolvedArchetype(entity, target, values);
  }

  void _replaceArchetype(Entity entity, Map<Object, Object?> values) {
    _leaveArchetype(entity);
    _enterArchetype(entity, values.keys, values: values);
  }

  Object? _archetypeValue(Entity entity, Object key) {
    final location = _entityLocations[entity];
    final column = location?.archetype.columns[key];
    return column == null ? null : column[location!.row];
  }

  void _writeArchetypeValue(Entity entity, Object key, Object? value) {
    final location = _entityLocations[entity];
    final column = location?.archetype.columns[key];
    if (location == null || column == null) {
      throw StateError('Entity $entity does not have component $key');
    }
    column[location.row] = value;
  }

  void _notifyAdded(Object key, Entity entity, Object? component) {
    _withObserverGuard(() {
      for (final observer in List<_ComponentObservers>.of(
        _componentObservers[key] ?? const [],
      )) {
        observer.onAdd?.call(this, entity, component);
      }
    });
  }

  void _notifyReplaced(
    Object key,
    Entity entity,
    Object? previous,
    Object? component,
  ) {
    _withObserverGuard(() {
      for (final observer in List<_ComponentObservers>.of(
        _componentObservers[key] ?? const [],
      )) {
        observer.onReplace?.call(this, entity, previous, component);
      }
    });
  }

  void _notifyRemoved(Object key, Entity entity, Object? component) {
    _withObserverGuard(() {
      for (final observer in List<_ComponentObservers>.of(
        _componentObservers[key] ?? const [],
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
  Set<RuntimeComponentKey> get runtimeComponentKeys =>
      world.runtimeComponentKeys(id);
  WorldEntityLocation get location => world.locationOf(id)!;

  bool has<T extends Object>() => world.has<T>(id);
  bool hasType(Type type) => world.hasType(id, type);
  T? maybeGet<T extends Object>() => world.maybeGet<T>(id);
  T get<T extends Object>() => world.get<T>(id);
  Object? maybeGetType(Type type) => world.maybeGetType(id, type);
  bool hasComponentKey(Object key) => world.hasComponentKey(id, key);
  Object? maybeGetComponentKey(Object key) =>
      world.maybeGetComponentKey(id, key);
  bool hasRuntime(RuntimeComponentKey key) => world.hasRuntime(id, key);
  Object? getRuntime(RuntimeComponentKey key) => world.getRuntime(id, key);
}

/// Immediate structural access to one entity outside active queries.
class EntityMut extends EntityRef {
  EntityMut._(super.world, super.id) : super._();

  T getMut<T extends Object>() => world.getMut<T>(id);

  Object getMutType(Type type) => world.getMutType(id, type);

  Object? getMutComponentKey(Object key) => world.getMutComponentKey(id, key);

  Object? getRuntimeMut(RuntimeComponentKey key) =>
      world.getRuntimeMut(id, key);

  void markChanged<T extends Object>() => world.markChanged<T>(id);

  void markRuntimeChanged(RuntimeComponentKey key) =>
      world.markRuntimeChanged(id, key);

  EntityMut insert<T extends Object>(T component) {
    world.add(id, component);
    return this;
  }

  EntityMut insertObject(Object component) {
    world.addObject(id, component);
    return this;
  }

  EntityMut insertRuntime(RuntimeComponentKey key, Object? component) {
    world.addRuntime(id, key, component);
    return this;
  }

  EntityMut insertAll(Iterable<Object> components) {
    world.addAll(id, components);
    return this;
  }

  T? remove<T extends Object>() => world.remove<T>(id);

  Object? removeType(Type type) => world.removeType(id, type);

  Object? removeRuntime(RuntimeComponentKey key) =>
      world.removeRuntime(id, key);

  void despawn() => world.destroy(id);
}
