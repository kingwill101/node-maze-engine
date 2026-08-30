import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test('native query filters compose arbitrary component constraints', () {
    final world = World();
    final first = world.create([_Position(1), const _Flying()]);
    final second = world.create([_Position(2), const _Swimming()]);
    world.create([_Position(3), const _Flying(), const _Disabled()]);
    world.create([const _Flying()]);
    final state = QueryState(
      QueryFilter(
        all: const [_Position],
        any: const [_Flying, _Swimming],
        none: const [_Disabled],
      ),
    );

    expect(state.read(world).entities, [first, second]);
    expect(state.read(world).entities, [first, second]);
  });

  test('native query filters compose structural OR clauses', () {
    final world = World();
    const flying = RuntimeComponentKey('game', 'flying');
    final groundedMover = world.create([_Position(1), _Velocity(1)]);
    final flyingMover = world.create([_Position(2)]);
    world.addRuntime(flyingMover, flying, true);
    world.create([_Position(3)]);

    final query = QueryState(
      QueryFilter(
        all: const [_Position],
        anyOf: [
          ComponentQueryClause(all: const [_Velocity]),
          ComponentQueryClause(all: const [flying]),
        ],
      ),
    );

    expect(query.read(world).entities, [groundedMover, flyingMover]);
  });

  test('prepared queries cache layouts and discover only new archetypes', () {
    final world = World();
    final first = world.create([_Position(1)]);
    world.create([const _Flying()]);
    final plan = world.prepareComponentQuery(withKeys: const [_Position]);

    expect(world.queryPrepared(plan), [first]);
    final initiallyScanned = plan.scannedArchetypes;
    final initialChecks = plan.archetypeChecks;
    expect(plan.refreshes, 1);
    expect(plan.lastRefreshChecks, initiallyScanned);
    expect(plan.matchedArchetypes, 1);

    final second = world.create([_Position(2)]);
    expect(world.queryPrepared(plan), [first, second]);
    expect(plan.scannedArchetypes, initiallyScanned);
    expect(plan.archetypeChecks, initialChecks);
    expect(plan.refreshes, 1);

    final third = world.create([_Position(3), const _Swimming()]);
    expect(world.queryPrepared(plan), [first, second, third]);
    expect(plan.scannedArchetypes, greaterThan(initiallyScanned));
    expect(plan.refreshes, 2);
    expect(plan.archetypeChecks, initialChecks + 1);
    expect(plan.lastRefreshChecks, 1);
    expect(plan.matchedArchetypes, 2);

    final other = World();
    expect(() => other.queryPrepared(plan).toList(), throwsArgumentError);
  });

  test('prepared queries target entity lists without scanning the world', () {
    final world = World();
    final first = world.create([_Position(1), const _Flying()]);
    final second = world.create([_Position(2)]);
    final excluded = world.create([const _Flying()]);
    final dead = world.create([_Position(4)]);
    world.destroy(dead);
    final plan = world.prepareComponentQuery(withKeys: const [_Position]);

    expect(world.matchesPrepared(plan, first), isTrue);
    expect(world.matchesPrepared(plan, excluded), isFalse);
    expect(world.matchesPrepared(plan, dead), isFalse);
    expect(
      world.queryManyPrepared(plan, [second, excluded, first, first, dead]),
      [second, first, first],
    );
    expect(plan.archetypeChecks, 0, reason: 'targeted lookup does not scan');

    final rows = world
        .queryRowsManyPrepared(
          plan,
          [second, excluded, first],
          select: const [_Position],
          optional: const [_Flying],
          presence: const [_Flying],
        )
        .toList();
    expect(rows.map((row) => row.entity), [second, first]);
    expect(rows.first.component<_Position>().x, 2);
    expect(rows.first.contains(_Flying), isFalse);
    expect(rows.last.contains(_Flying), isTrue);

    final other = World();
    expect(() => other.matchesPrepared(plan, first), throwsArgumentError);
  });

  test('query states retain and refresh their prepared plan', () {
    final world = World();
    final first = world.create([_Position(1)]);
    final state = QueryState(QueryFilter(all: const [_Position]));

    expect(state.read(world).entities, [first]);
    final plan = state.preparedPlan!;
    expect(state.read(world).entities, [first]);
    expect(identical(state.preparedPlan, plan), isTrue);

    final second = world.create([_Position(2), const _Flying()]);
    expect(state.read(world).entities, [first, second]);
    expect(identical(state.preparedPlan, plan), isTrue);
    expect(plan.refreshes, 2);
  });

  test('query states apply lifecycle filters to targeted entity lists', () {
    final world = World();
    final first = world.create([_Position(1)]);
    final second = world.create([_Position(2)]);
    final excluded = world.create([const _Flying()]);
    final state = QueryState(QueryFilter(changed: const [_Position]));

    expect(state.peekMany(world, [second, excluded, first, second]).entities, [
      second,
      first,
      second,
    ]);
    expect(state.tick, 0);
    expect(state.readMany(world, [second, excluded, first]).entities, [
      second,
      first,
    ]);
    expect(state.preparedPlan!.archetypeChecks, 0);
    expect(state.readMany(world, [first, second]), isEmpty);

    world.get<_Position>(second).x = 7;
    world.markChanged<_Position>(second);
    expect(state.readMany(world, [first, second]).entities, [second]);
  });

  test('targeted row state preserves optional data and write tracking', () {
    final world = World();
    final first = world.create([_Position(1), const _Flying()]);
    final second = world.create([_Position(2)]);
    final rows = QueryRowState(
      QueryFilter(),
      write: const [_Position],
      optionalRead: const [_Flying],
      presence: const [_Flying],
    );
    final changes = QueryState(QueryFilter(changed: const [_Position]));
    changes.read(world);

    final peeked = rows.peekRowsMany(world, [second, first]);
    expect(peeked.map((row) => row.entity), [second, first]);
    expect(peeked.first.contains(_Flying), isFalse);
    expect(peeked.last.contains(_Flying), isTrue);
    expect(changes.read(world), isEmpty);

    final written = rows.readRowsMany(world, [second]);
    expect(written.single.entity, second);
    expect(changes.read(world).entities, [second]);
    expect(rows.preparedPlan!.archetypeChecks, 0);
  });

  test(
    'targeted mutable rows reject aliases but read rows retain duplicates',
    () {
      final world = World();
      final entity = world.create([_Position(1)]);
      final mutable = QueryRowState(QueryFilter(), write: const [_Position]);
      final readOnly = QueryRowState(QueryFilter(), read: const [_Position]);

      expect(
        () => mutable.readRowsMany(world, [entity, entity]),
        throwsA(
          isA<DuplicateQueryEntityException>().having(
            (error) => error.entity,
            'entity',
            entity,
          ),
        ),
      );
      expect(
        mutable.tick,
        0,
        reason: 'a rejected borrow cannot consume changes',
      );
      expect(
        readOnly.readRowsMany(world, [entity, entity]).map((row) => row.entity),
        [entity, entity],
      );
      expect(
        mutable.peekRowsMany(world, [entity, entity]).map((row) => row.entity),
        [entity, entity],
        reason: 'peek rows are explicitly read-only',
      );
    },
  );

  test('query snapshots enforce explicit single-result cardinality', () {
    final world = World();
    final state = QueryState(QueryFilter(all: const [_Position]));
    final rows = QueryRowState(QueryFilter(), read: const [_Position]);

    expect(state.read(world).getSingleOrNull(), isNull);
    expect(rows.readRows(world).getSingleOrNull(), isNull);
    expect(
      () => state.read(world).getSingle(),
      throwsA(isA<QueryCardinalityException>()),
    );

    final only = world.create([_Position(1)]);
    expect(state.read(world).getSingle(), only);
    expect(rows.readRows(world).getSingle().entity, only);

    world.create([_Position(2)]);
    expect(
      () => state.read(world).getSingleOrNull(),
      throwsA(isA<QueryCardinalityException>()),
    );
    expect(
      () => rows.readRows(world).getSingle(),
      throwsA(isA<QueryCardinalityException>()),
    );
  });

  test('query snapshots lazily produce unique unordered pairs', () {
    final world = World();
    final first = world.create([_Position(1)]);
    final second = world.create([_Position(2)]);
    final third = world.create([_Position(3)]);
    final entities = QueryState(QueryFilter(all: const [_Position]))
        .read(world);
    final rows = QueryRowState(
      QueryFilter(),
      read: const [_Position],
    ).readRows(world);

    expect(entities.pairCount, 3);
    expect(entities.pairs(), [
      (first, second),
      (first, third),
      (second, third),
    ]);
    expect(rows.pairCount, 3);
    expect(rows.pairs().map((pair) => (pair.$1.entity, pair.$2.entity)), [
      (first, second),
      (first, third),
      (second, third),
    ]);
  });

  test('query states retain independent added and changed cursors', () {
    final world = World();
    final first = world.create([_Position(1), const _Flying()]);
    final second = world.create([_Position(2)]);
    final added = QueryState(QueryFilter(added: const [_Flying]));
    final changedA = QueryState(QueryFilter(changed: const [_Position]));
    final changedB = QueryState(QueryFilter(changed: const [_Position]));

    expect(added.read(world).entities, [first]);
    expect(added.read(world).isEmpty, isTrue);
    expect(changedA.read(world).entities, [first, second]);
    expect(changedB.read(world).entities, [first, second]);

    world.getMut<_Position>(second).x = 7;
    expect(changedA.peek(world).entities, [second]);
    expect(changedA.peek(world).entities, [second]);
    expect(changedA.read(world).entities, [second]);
    expect(changedA.read(world).isEmpty, isTrue);
    expect(changedB.read(world).entities, [second]);

    world.add(second, const _Flying());
    expect(added.read(world).entities, [second]);
    added.reset();
    expect(added.read(world).entities, [first, second]);
  });

  test('query state composes native and runtime component keys', () {
    final world = World();
    const behavior = RuntimeComponentKey('game', 'behavior');
    const sleeping = RuntimeComponentKey('game', 'sleeping');
    final first = world.create([_Position(1)]);
    final second = world.create([_Position(2)]);
    world.addRuntime(first, behavior, {'state': 'patrol'});
    world.addRuntime(second, behavior, {'state': 'idle'});
    world.addRuntime(second, sleeping, true);

    final active = QueryState(
      QueryFilter(
        all: const [_Position, behavior],
        none: const [sleeping],
        changed: const [behavior],
      ),
    );
    expect(active.read(world).entities, [first]);
    expect(active.read(world), isEmpty);

    final value = world.getRuntime(first, behavior)! as Map<String, Object?>;
    value['state'] = 'chase';
    world.markRuntimeChanged(first, behavior);
    expect(active.peek(world).entities, [first]);
    expect(active.read(world).entities, [first]);
    expect(active.read(world), isEmpty);
  });

  test('query state opts into direct archetype order', () {
    final world = World();
    final first = world.create([
      _Position(1),
      const _Flying(),
      const _Disabled(),
    ]);
    final second = world.create([_Position(2), const _Flying()]);
    final third = world.create([
      _Position(3),
      const _Flying(),
      const _Disabled(),
    ]);
    final filter = QueryFilter(all: const [_Position, _Flying]);

    expect(QueryState(filter).read(world).entities, [first, second, third]);
    expect(QueryState(filter, unordered: true).read(world).entities, [
      first,
      third,
      second,
    ]);
  });

  test('packed row queries fetch mixed native and runtime columns', () {
    final world = World();
    const mood = RuntimeComponentKey('game', 'mood');
    const target = RuntimeComponentKey('game', 'target');
    final first = world.create([_Position(1), const _Flying()]);
    final second = world.create([_Position(2), const _Flying()]);
    final excluded = world.create([_Position(3), const _Disabled()]);
    world.addRuntime(first, mood, 'curious');
    world.addRuntime(first, target, null);
    world.addRuntime(second, mood, 'sleepy');
    world.addRuntime(second, target, second.id);
    world.addRuntime(excluded, mood, 'hidden');
    world.addRuntime(excluded, target, excluded.id);

    final rows = world
        .queryRows(
          select: const [_Position, mood, target, mood],
          withKeys: const [_Flying],
          withoutKeys: const [_Disabled],
        )
        .toList();

    expect(rows.map((row) => row.entity), [first, second]);
    expect(rows.first.component<_Position>().x, 1);
    expect(rows.first[mood], 'curious');
    expect(rows.first.values.containsKey(target), isTrue);
    expect(rows.first[target], isNull);
    expect(rows.first.values.keys, [_Position, mood, target]);
    expect(() => rows.first.values[mood] = 'changed', throwsUnsupportedError);
  });

  test('packed row queries can preserve direct archetype order', () {
    final world = World();
    final first = world.create([
      _Position(1),
      const _Flying(),
      const _Disabled(),
    ]);
    final second = world.create([_Position(2), const _Flying()]);
    final third = world.create([
      _Position(3),
      const _Flying(),
      const _Disabled(),
    ]);

    expect(
      world
          .queryRows(select: const [_Position, _Flying])
          .map((row) => row.entity),
      [first, second, third],
    );
    expect(
      world
          .queryRowsUnordered(select: const [_Position, _Flying])
          .map((row) => row.entity),
      [first, third, second],
    );
  });

  test(
    'packed row queries distinguish absent and nullable optional columns',
    () {
      final world = World();
      const target = RuntimeComponentKey('game', 'target');
      final absent = world.create([_Position(1)]);
      final nullable = world.create([_Position(2)]);
      final present = world.create([_Position(3)]);
      world.addRuntime(nullable, target, null);
      world.addRuntime(present, target, 42);

      final rows = world
          .queryRows(select: const [_Position], optional: const [target])
          .toList();

      expect(rows.map((row) => row.entity), [absent, nullable, present]);
      expect(rows[0].contains(target), isFalse);
      expect(rows[1].contains(target), isTrue);
      expect(rows[1][target], isNull);
      expect(rows[2][target], 42);
    },
  );

  test(
    'packed row queries expose component presence without fetching values',
    () {
      final world = World();
      const target = RuntimeComponentKey('game', 'target');
      final absent = world.create([_Position(1)]);
      final present = world.create([_Position(2)]);
      world.addRuntime(present, target, 42);

      final rows = world
          .queryRows(select: const [_Position], presence: const [target])
          .toList();

      expect(rows.map((row) => row.entity), [absent, present]);
      expect(rows[0].contains(target), isFalse);
      expect(rows[1].contains(target), isTrue);
      expect(rows[1].values.containsKey(target), isFalse);
    },
  );

  test('mutable rows mark only declared write columns when consumed', () {
    final world = World();
    const mood = RuntimeComponentKey('game', 'mood');
    final first = world.create([_Position(1), const _Flying()]);
    final second = world.create([_Position(2), const _Flying()]);
    world.addRuntime(first, mood, <String, Object?>{'value': 'idle'});
    world.addRuntime(second, mood, <String, Object?>{'value': 'idle'});
    final positions = QueryState(QueryFilter(changed: const [_Position]));
    final moods = QueryState(QueryFilter(changed: const [mood]));
    positions.read(world);
    moods.read(world);

    final lazy = world.queryRowsMut(
      read: const [_Position],
      write: const [mood],
    );
    expect(positions.peek(world), isEmpty);
    expect(moods.peek(world), isEmpty);

    final row = lazy.first;
    (row[mood] as Map<String, Object?>)['value'] = 'alert';
    expect(row.entity, first);
    expect(positions.read(world), isEmpty);
    expect(moods.read(world).entities, [first]);
    expect(
      (world.getRuntime(first, mood)! as Map<String, Object?>)['value'],
      'alert',
    );
    expect(
      (world.getRuntime(second, mood)! as Map<String, Object?>)['value'],
      'idle',
    );
  });

  test('typed mutable queries participate in change detection', () {
    final world = World();
    final first = world.create([_Position(1)]);
    final second = world.create([_Position(2)]);
    final changes = QueryState(QueryFilter(changed: const [_Position]));
    changes.read(world);

    for (final (_, position) in world.queryMut<_Position>()) {
      position.x += 10;
    }

    expect(world.get<_Position>(first).x, 11);
    expect(world.get<_Position>(second).x, 12);
    expect(changes.read(world).entities, [first, second]);
    expect(
      () => world.queryRowsMut(write: const <Object>[]).toList(),
      throwsArgumentError,
    );
  });

  test('row query state combines change filters and mutable packed data', () {
    final world = World();
    const mood = RuntimeComponentKey('game', 'mood');
    final first = world.create([_Position(1), _Velocity(2)]);
    final second = world.create([_Position(3), _Velocity(4)]);
    world.addRuntime(first, mood, <String, Object?>{'value': 'idle'});
    world.addRuntime(second, mood, <String, Object?>{'value': 'idle'});
    final positionChanges = QueryState(QueryFilter(changed: const [_Position]));
    final moodChanges = QueryState(QueryFilter(changed: const [mood]));
    positionChanges.read(world);
    moodChanges.read(world);
    final state = QueryRowState(
      QueryFilter(changed: const [_Velocity]),
      read: const [_Velocity],
      write: const [_Position, mood],
    );

    expect(state.peekRows(world).map((row) => row.entity), [first, second]);
    final rowPlan = state.preparedPlan!;
    expect(rowPlan.refreshes, 1);
    expect(state.tick, 0);
    expect(positionChanges.peek(world), isEmpty);
    expect(moodChanges.peek(world), isEmpty);

    final initial = state.readRows(world);
    expect(identical(state.preparedPlan, rowPlan), isTrue);
    expect(rowPlan.refreshes, 1);
    expect(initial.map((row) => row.entity), [first, second]);
    initial.first.component<_Position>().x += 10;
    (initial.first[mood] as Map<String, Object?>)['value'] = 'moving';
    expect(positionChanges.read(world).entities, [first, second]);
    expect(moodChanges.read(world).entities, [first, second]);
    expect(state.readRows(world), isEmpty);

    world.getMut<_Velocity>(second).x = 9;
    final changed = state.readRows(world);
    expect(changed.map((row) => row.entity), [second]);
    expect(changed.single.component<_Velocity>().x, 9);
    expect(changed.single.component<_Position>().x, 3);
    state.reset();
    expect(state.readRows(world).map((row) => row.entity), [first, second]);
  });

  test('row query state validates its fetched component contract', () {
    expect(() => QueryRowState(QueryFilter()), throwsArgumentError);
    expect(
      QueryRowState(
        QueryFilter(),
        optionalRead: const [_Position],
      ).readRows(World()),
      isEmpty,
    );
    expect(
      QueryRowState(
        QueryFilter(),
        presence: const [_Position],
      ).readRows(World()),
      isEmpty,
    );
    expect(
      () => QueryRowState(
        QueryFilter(none: const [_Position]),
        read: const [_Position],
      ),
      throwsArgumentError,
    );
  });

  test('query filters reject contradictory structural constraints', () {
    expect(
      () => QueryFilter(all: const [_Position], none: const [_Position]),
      throwsArgumentError,
    );
    expect(
      () => QueryFilter(added: const [_Flying], none: const [_Flying]),
      throwsArgumentError,
    );
  });
}

class _Position {
  _Position(this.x);
  int x;
}

class _Flying {
  const _Flying();
}

class _Velocity {
  _Velocity(this.x);
  int x;
}

class _Swimming {
  const _Swimming();
}

class _Disabled {
  const _Disabled();
}
