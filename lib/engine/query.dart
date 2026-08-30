import 'dart:collection';

import 'entity.dart';
import 'world.dart';

/// Runtime-composable component filter for native ECS systems.
///
/// Component identities may be Dart [Type] values or [RuntimeComponentKey]
/// values. [all] components must exist, at least one [any] component must
/// exist when supplied, and [none] components must be absent. [added] and
/// [changed] components are also implicit members of [all].
class QueryFilter {
  QueryFilter({
    Iterable<Object> all = const <Object>[],
    Iterable<Object> any = const <Object>[],
    Iterable<Object> none = const <Object>[],
    Iterable<Object> added = const <Object>[],
    Iterable<Object> changed = const <Object>[],
  }) : all = UnmodifiableSetView(<Object>{...all, ...added, ...changed}),
       any = UnmodifiableSetView(<Object>{...any}),
       none = UnmodifiableSetView(<Object>{...none}),
       added = UnmodifiableSetView(<Object>{...added}),
       changed = UnmodifiableSetView(<Object>{...changed}) {
    final impossible = this.all.intersection(this.none);
    if (impossible.isNotEmpty) {
      throw ArgumentError(
        'Query requires and excludes the same component keys: $impossible',
      );
    }
  }

  final Set<Object> all;
  final Set<Object> any;
  final Set<Object> none;
  final Set<Object> added;
  final Set<Object> changed;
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
  QueryState(this.filter, {this.unordered = false});

  final QueryFilter filter;

  /// Streams matching archetype rows without entity-id sorting.
  final bool unordered;
  int _tick = 0;

  int get tick => _tick;

  QuerySnapshot read(World world) => _evaluate(world, advance: true);

  QuerySnapshot peek(World world) => _evaluate(world, advance: false);

  void reset() => _tick = 0;

  QuerySnapshot _evaluate(World world, {required bool advance}) {
    final since = _tick;
    final through = world.changeTick;
    final entities = <Entity>[];
    final candidates = unordered
        ? world.queryComponentKeysUnordered(
            withKeys: filter.all,
            anyKeys: filter.any,
            withoutKeys: filter.none,
          )
        : world.queryComponentKeys(
            withKeys: filter.all,
            anyKeys: filter.any,
            withoutKeys: filter.none,
          );
    for (final entity in candidates) {
      if (!filter.added.every(
        (key) => world.wasComponentKeyAddedSince(entity, key, since),
      )) {
        continue;
      }
      if (!filter.changed.every(
        (key) => world.wasComponentKeyChangedSince(entity, key, since),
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
