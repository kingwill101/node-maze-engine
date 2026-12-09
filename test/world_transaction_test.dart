import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/commands.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/world.dart';

final class Position {
  Position(this.x);
  double x;
}

final class Velocity {
  Velocity(this.x);
  final double x;
}

Object? cloneComponent(Object key, Object? value) =>
    value is Position ? Position(value.x) : value;

void main() {
  test('failed transaction restores storage and suppresses notifications', () {
    final world = World();
    final entity = world.create([Position(1)]);
    final before = world.validateStorage();
    final notifications = <String>[];
    world.observe<Velocity>(
      onAdd: (_, _, value) => notifications.add('velocity:${value.x}'),
    );

    expect(
      () => world.transaction<void>((world) {
        world.get<Position>(entity).x = 8;
        world.markChanged<Position>(entity);
        world.add(entity, Velocity(3));
        world.create([Position(4)]);
        throw StateError('abort');
      }, cloneComponent: cloneComponent),
      throwsStateError,
    );

    expect(world.entityCount, 1);
    expect(world.get<Position>(entity).x, 1);
    expect(world.has<Velocity>(entity), isFalse);
    expect(world.changeTick, before.changeTick);
    expect(notifications, isEmpty);
    world.validateStorage();
  });

  test('commit delivers observers after leaving transactional state', () {
    final world = World();
    final entity = world.create();
    final states = <bool>[];
    world.observe<Position>(
      onAdd: (world, _, _) => states.add(world.isInTransaction),
    );

    final result = world.transaction((world) {
      expect(world.isInTransaction, isTrue);
      world.add(entity, Position(2));
      expect(states, isEmpty);
      return 'committed';
    });

    expect(result, 'committed');
    expect(states, [false]);
    expect(world.has<Position>(entity), isTrue);
  });

  test('observer failure during commit rolls world storage back', () {
    final world = World();
    final entity = world.create();
    final delivered = <String>[];
    world.observe<Velocity>(
      options: const ObserverOptions(priority: 2),
      onAdd: (_, _, _) {
        delivered.add('failure');
        throw StateError('observer rejected commit');
      },
    );
    world.observe<Velocity>(onAdd: (_, _, _) => delivered.add('sibling'));

    expect(
      () => world.transaction<void>((world) => world.add(entity, Velocity(5))),
      throwsStateError,
    );

    expect(delivered, ['failure', 'sibling']);
    expect(world.has<Velocity>(entity), isFalse);
    world.validateStorage();
  });

  test('nested transactions provide independently recoverable savepoints', () {
    final world = World();
    final entity = world.create([Position(1)]);

    world.transaction<void>((world) {
      world.add(entity, Velocity(2));
      try {
        world.transaction<void>((world) {
          world.get<Position>(entity).x = 99;
          world.markChanged<Position>(entity);
          world.remove<Velocity>(entity);
          throw StateError('inner abort');
        }, cloneComponent: cloneComponent);
      } on StateError {
        // The outer transaction intentionally recovers from this savepoint.
      }
      expect(world.get<Position>(entity).x, 1);
      expect(world.has<Velocity>(entity), isTrue);
      world.create();
    }, cloneComponent: cloneComponent);

    expect(world.entityCount, 2);
    expect(world.has<Velocity>(entity), isTrue);
  });

  test(
    'transactional command flush rolls back and discards the whole group',
    () {
      final world = World();
      final entity = world.create();
      world.defer(
        (world) => world.add(entity, Position(3)),
        name: 'valid first',
      );
      world.defer(
        (world) => world.add(const Entity(999), Velocity(1)),
        name: 'invalid second',
      );

      expect(world.flushTransactional, throwsStateError);

      expect(world.has<Position>(entity), isFalse);
      expect(world.validateStorage().pendingCommands, 0);
      world.flush();
      expect(world.has<Position>(entity), isFalse);
    },
  );

  test('preexisting deferred commands survive an unrelated transaction', () {
    final world = World();
    final entity = world.create();
    world.defer((world) => world.add(entity, Velocity(7)));

    world.transaction<void>((world) {
      world.add(entity, Position(2));
    });

    expect(world.has<Velocity>(entity), isFalse);
    world.flush();
    expect(world.get<Velocity>(entity).x, 7);
  });

  test('failed transactional spawn group releases its owned reservations', () {
    final world = World(maxEntityIndex: 2);
    final commands = Commands(world);
    final reserved = commands.spawn([Position(1)]);
    commands.add(const Entity(999), Velocity(2));

    expect(world.flushTransactional, throwsStateError);

    expect(world.isAlive(reserved), isFalse);
    expect(world.validateStorage().reservedEntities, 0);
    expect(world.create().index, 1);
    expect(world.create().index, 2);
  });
}
