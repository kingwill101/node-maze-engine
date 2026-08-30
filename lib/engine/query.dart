import 'dart:collection';

import 'entity.dart';
import 'world.dart';

/// Runtime-composable component filter for native ECS systems.
///
/// [all] components must exist, at least one [any] component must exist when
/// supplied, and [none] components must be absent. [added] and [changed]
/// components are also implicit members of [all].
class QueryFilter {
  QueryFilter({
    Iterable<Type> all = const <Type>[],
    Iterable<Type> any = const <Type>[],
    Iterable<Type> none = const <Type>[],
    Iterable<Type> added = const <Type>[],
    Iterable<Type> changed = const <Type>[],
  }) : all = UnmodifiableSetView(<Type>{...all, ...added, ...changed}),
       any = UnmodifiableSetView(<Type>{...any}),
       none = UnmodifiableSetView(<Type>{...none}),
       added = UnmodifiableSetView(<Type>{...added}),
       changed = UnmodifiableSetView(<Type>{...changed}) {
    final impossible = this.all.intersection(this.none);
    if (impossible.isNotEmpty) {
      throw ArgumentError(
        'Query requires and excludes the same component types: $impossible',
      );
    }
  }

  final Set<Type> all;
  final Set<Type> any;
  final Set<Type> none;
  final Set<Type> added;
  final Set<Type> changed;
}

/// Immutable result of one [QueryState.read] or [QueryState.peek].
class QuerySnapshot extends IterableBase<Entity> {
  const QuerySnapshot({required this.entities, required this.throughTick});

  final List<Entity> entities;
  final int throughTick;

  @override
  Iterator<Entity> get iterator => entities.iterator;

  @override
  bool get isEmpty => entities.isEmpty;
  @override
  bool get isNotEmpty => entities.isNotEmpty;
  @override
  int get length => entities.length;
}

/// Reusable native query with a per-system change-detection cursor.
///
/// Create one state per system that consumes `added` or `changed` filters.
/// Independent states never consume each other's changes. A state advances
/// only when [read] is called; [peek] evaluates without advancing it.
class QueryState {
  QueryState(this.filter);

  final QueryFilter filter;
  int _tick = 0;

  int get tick => _tick;

  QuerySnapshot read(World world) => _evaluate(world, advance: true);

  QuerySnapshot peek(World world) => _evaluate(world, advance: false);

  void reset() => _tick = 0;

  QuerySnapshot _evaluate(World world, {required bool advance}) {
    final since = _tick;
    final through = world.changeTick;
    final entities = <Entity>[];
    for (final entity in world.queryTypes(
      withTypes: filter.all,
      anyTypes: filter.any,
      withoutTypes: filter.none,
    )) {
      if (!filter.added.every(
        (type) => world.wasAddedSince(entity, type, since),
      )) {
        continue;
      }
      if (!filter.changed.every(
        (type) => world.wasChangedSince(entity, type, since),
      )) {
        continue;
      }
      entities.add(entity);
    }
    if (advance) _tick = through;
    return QuerySnapshot(
      entities: List<Entity>.unmodifiable(entities),
      throughTick: through,
    );
  }
}
