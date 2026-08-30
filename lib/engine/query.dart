import 'dart:collection';

import 'entity.dart';
import 'world.dart';

/// Indicates that a query expected one entity but observed another count.
final class QueryCardinalityException implements Exception {
  const QueryCardinalityException({
    required this.expected,
    required this.actual,
  });

  final String expected;
  final int actual;

  @override
  String toString() =>
      'QueryCardinalityException: expected $expected result, found $actual';
}

/// Indicates that one entity would be yielded through two mutable query rows.
final class DuplicateQueryEntityException implements Exception {
  const DuplicateQueryEntityException(this.entity);

  final Entity entity;

  @override
  String toString() =>
      'DuplicateQueryEntityException: mutable query target $entity appears more than once';
}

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
    Iterable<ComponentQueryClause> anyOf = const <ComponentQueryClause>[],
  }) : all = UnmodifiableSetView(<Object>{...all, ...added, ...changed}),
       any = UnmodifiableSetView(<Object>{...any}),
       none = UnmodifiableSetView(<Object>{...none}),
       added = UnmodifiableSetView(<Object>{...added}),
       changed = UnmodifiableSetView(<Object>{...changed}),
       anyOf = List<ComponentQueryClause>.unmodifiable(anyOf) {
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
  final List<ComponentQueryClause> anyOf;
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

  /// Returns the only entity or throws when the query is empty or ambiguous.
  Entity getSingle() {
    if (entities.length != 1) {
      throw QueryCardinalityException(expected: 'exactly one', actual: length);
    }
    return entities.single;
  }

  /// Returns null for no match, the entity for one match, and rejects many.
  Entity? getSingleOrNull() {
    if (entities.length > 1) {
      throw QueryCardinalityException(expected: 'at most one', actual: length);
    }
    return entities.isEmpty ? null : entities.first;
  }

  /// Number of unique unordered entity pairs in this snapshot.
  int get pairCount => entities.length * (entities.length - 1) ~/ 2;

  /// Lazily yields every unique unordered pair without self-pairs.
  Iterable<(Entity, Entity)> pairs() sync* {
    for (var first = 0; first < entities.length - 1; first++) {
      for (var second = first + 1; second < entities.length; second++) {
        yield (entities[first], entities[second]);
      }
    }
  }
}

/// Immutable packed component rows produced by a [QueryRowState].
class QueryRowSnapshot extends IterableBase<WorldComponentRow> {
  const QueryRowSnapshot({required this.rows, required this.throughTick});

  final List<WorldComponentRow> rows;
  final int throughTick;

  @override
  Iterator<WorldComponentRow> get iterator => rows.iterator;

  @override
  bool get isEmpty => rows.isEmpty;
  @override
  bool get isNotEmpty => rows.isNotEmpty;
  @override
  int get length => rows.length;

  /// Returns the only packed row or throws when empty or ambiguous.
  WorldComponentRow getSingle() {
    if (rows.length != 1) {
      throw QueryCardinalityException(expected: 'exactly one', actual: length);
    }
    return rows.single;
  }

  /// Returns null for no row, the row for one match, and rejects many.
  WorldComponentRow? getSingleOrNull() {
    if (rows.length > 1) {
      throw QueryCardinalityException(expected: 'at most one', actual: length);
    }
    return rows.isEmpty ? null : rows.first;
  }

  /// Number of unique unordered row pairs in this snapshot.
  int get pairCount => rows.length * (rows.length - 1) ~/ 2;

  /// Lazily yields every unique unordered row pair without self-pairs.
  Iterable<(WorldComponentRow, WorldComponentRow)> pairs() sync* {
    for (var first = 0; first < rows.length - 1; first++) {
      for (var second = first + 1; second < rows.length; second++) {
        yield (rows[first], rows[second]);
      }
    }
  }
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
  ComponentQueryPlan? _plan;

  int get tick => _tick;
  ComponentQueryPlan? get preparedPlan => _plan;

  QuerySnapshot read(World world) => _evaluate(world, advance: true);

  QuerySnapshot peek(World world) => _evaluate(world, advance: false);

  /// Reads matches from a caller-owned entity list without scanning the world.
  QuerySnapshot readMany(World world, Iterable<Entity> entities) =>
      _evaluate(world, advance: true, entities: entities);

  /// Peeks at a caller-owned entity list without advancing this query cursor.
  QuerySnapshot peekMany(World world, Iterable<Entity> entities) =>
      _evaluate(world, advance: false, entities: entities);

  void reset() => _tick = 0;

  QuerySnapshot _evaluate(
    World world, {
    required bool advance,
    Iterable<Entity>? entities,
  }) {
    final since = _tick;
    final through = world.changeTick;
    final matches = <Entity>[];
    final plan = _plan ??= world.prepareComponentQuery(
      withKeys: filter.all,
      anyKeys: filter.any,
      withoutKeys: filter.none,
      anyOf: filter.anyOf,
    );
    final candidates = entities != null
        ? world.queryManyPrepared(plan, entities)
        : unordered
        ? world.queryPreparedUnordered(plan)
        : world.queryPrepared(plan);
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
      matches.add(entity);
    }
    if (advance) _tick = through;
    return QuerySnapshot(
      entities: List<Entity>.unmodifiable(matches),
      throughTick: through,
    );
  }
}

/// Reusable change-filtered query that fetches packed component rows.
///
/// [read] and [write] component identities are implicit structural
/// requirements. [readRows] advances the state cursor and conservatively marks
/// every writable component in matching rows as changed. [peekRows] advances
/// nothing and marks nothing, so its returned live component references must
/// be treated as read-only.
class QueryRowState {
  QueryRowState(
    this.filter, {
    Iterable<Object> read = const <Object>[],
    Iterable<Object> optionalRead = const <Object>[],
    Iterable<Object> presence = const <Object>[],
    Iterable<Object> write = const <Object>[],
    this.unordered = false,
  }) : read = UnmodifiableSetView(<Object>{...read}),
       write = UnmodifiableSetView(<Object>{...write}),
       _selected = UnmodifiableSetView(<Object>{...read, ...write}),
       optionalRead = UnmodifiableSetView(
         <Object>{...optionalRead}..removeAll(<Object>{...read, ...write}),
       ),
       presence = UnmodifiableSetView(<Object>{...presence}) {
    if (_selected.isEmpty &&
        this.optionalRead.isEmpty &&
        this.presence.isEmpty) {
      throw ArgumentError('A row query must fetch or inspect a component');
    }
    final impossible = _selected.intersection(filter.none);
    if (impossible.isNotEmpty) {
      throw ArgumentError(
        'Query fetches and excludes the same component keys: $impossible',
      );
    }
  }

  final QueryFilter filter;
  final Set<Object> read;
  final Set<Object> optionalRead;
  final Set<Object> presence;
  final Set<Object> write;
  final Set<Object> _selected;
  final bool unordered;
  int _tick = 0;
  ComponentQueryPlan? _plan;

  int get tick => _tick;
  ComponentQueryPlan? get preparedPlan => _plan;

  QueryRowSnapshot readRows(World world) => _evaluate(world, advance: true);

  QueryRowSnapshot peekRows(World world) => _evaluate(world, advance: false);

  /// Reads packed matches from a caller-owned list without a world scan.
  QueryRowSnapshot readRowsMany(World world, Iterable<Entity> entities) {
    final targets = entities.toList(growable: false);
    if (write.isNotEmpty) {
      final seen = <Entity>{};
      for (final entity in targets) {
        if (!seen.add(entity)) throw DuplicateQueryEntityException(entity);
      }
    }
    return _evaluate(world, advance: true, entities: targets);
  }

  /// Peeks packed matches from a caller-owned list without advancing changes.
  QueryRowSnapshot peekRowsMany(World world, Iterable<Entity> entities) =>
      _evaluate(world, advance: false, entities: entities);

  void reset() => _tick = 0;

  QueryRowSnapshot _evaluate(
    World world, {
    required bool advance,
    Iterable<Entity>? entities,
  }) {
    final since = _tick;
    final through = world.changeTick;
    final rows = <WorldComponentRow>[];
    final plan = _plan ??= world.prepareComponentQuery(
      withKeys: <Object>{...filter.all, ..._selected},
      anyKeys: filter.any,
      withoutKeys: filter.none,
      anyOf: filter.anyOf,
    );
    final candidates = entities != null
        ? world.queryRowsManyPrepared(
            plan,
            entities,
            select: _selected,
            optional: optionalRead,
            presence: presence,
          )
        : unordered
        ? world.queryRowsPreparedUnordered(
            plan,
            select: _selected,
            optional: optionalRead,
            presence: presence,
          )
        : world.queryRowsPrepared(
            plan,
            select: _selected,
            optional: optionalRead,
            presence: presence,
          );
    for (final row in candidates) {
      if (!filter.added.every(
        (key) => world.wasComponentKeyAddedSince(row.entity, key, since),
      )) {
        continue;
      }
      if (!filter.changed.every(
        (key) => world.wasComponentKeyChangedSince(row.entity, key, since),
      )) {
        continue;
      }
      rows.add(row);
    }
    if (advance) {
      _tick = through;
      for (final row in rows) {
        for (final key in write) {
          world.markComponentKeyChanged(row.entity, key);
        }
      }
    }
    return QueryRowSnapshot(
      rows: List<WorldComponentRow>.unmodifiable(rows),
      throughTick: through,
    );
  }
}
