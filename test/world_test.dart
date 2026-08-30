import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/commands.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/system.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/world.dart';

class Position {
  Position(this.x);
  double x;
}

class Velocity {
  Velocity(this.x);
  double x;
}

class MovementSystem implements EngineSystem {
  @override
  void update(EngineContext context, double deltaSeconds) {
    for (final (_, position, velocity)
        in context.world.query2<Position, Velocity>()) {
      position.x += velocity.x * deltaSeconds;
    }
  }
}

void main() {
  test('entity views expose live component introspection and mutation', () {
    final world = World();
    final changes = ComponentChangeCursor<Position>();
    final entity = world.create([Position(1), Velocity(2)]);
    world.readChanges(changes);
    final view = world.entity(entity);

    expect(view.id, entity);
    expect(view.isAlive, isTrue);
    expect(view.componentTypes, {Position, Velocity});
    expect(view.components[Position], same(view.get<Position>()));
    expect(view.maybeGetType(Velocity), isA<Velocity>());
    expect(() => view.components.clear(), throwsUnsupportedError);
    expect(() => view.componentTypes.clear(), throwsUnsupportedError);

    final mutable = world.entityMut(entity)
      ..insert(Position(4))
      ..insertObject(Velocity(8));
    expect(mutable.get<Position>().x, 4);
    mutable.getMut<Position>().x = 5;
    expect(world.readChanges(changes).changed.single.$2.x, 5);
    expect(mutable.remove<Velocity>()?.x, 8);
    mutable.despawn();
    expect(view.isAlive, isFalse);
    expect(world.getEntity(entity), isNull);
    expect(() => view.components, throwsStateError);
    expect(() => world.entityMut(entity), throwsStateError);
  });

  test('fluent entity commands preserve deferred operation order', () {
    final world = World();
    final commands = Commands(world);
    final spawned = commands
        .spawnEntity([Position(1)])
        .insert(Velocity(2))
        .insert(Position(3));

    expect(world.isAlive(spawned.id), isFalse);
    world.flush();
    expect(world.entity(spawned.id).get<Position>().x, 3);
    expect(world.entity(spawned.id).get<Velocity>().x, 2);

    commands.entity(spawned.id).remove<Velocity>().despawn();
    expect(world.isAlive(spawned.id), isTrue);
    world.flush();
    expect(world.isAlive(spawned.id), isFalse);
  });

  test('stores and queries typed components', () {
    final world = World();
    final moving = world.create([Position(1), Velocity(2)]);
    world.create([Position(10)]);
    expect(world.get<Position>(moving).x, 1);
    expect(world.query2<Position, Velocity>().length, 1);
  });

  test('defers structural changes until flush', () {
    final world = World();
    final entity = world.create([Position(1)]);
    world.defer((world) => world.destroy(entity));
    expect(world.isAlive(entity), isTrue);
    world.flush();
    expect(world.isAlive(entity), isFalse);
  });

  test('tracks added changed and removed components per system cursor', () {
    final world = World();
    final cursor = ComponentChangeCursor<Position>();
    final first = world.create([Position(1)]);
    final second = world.create([Position(2)]);

    final initial = world.readChanges(cursor);
    expect(initial.added.map((entry) => entry.$1), [first, second]);
    expect(initial.changed.map((entry) => entry.$1), [first, second]);
    expect(initial.removed, isEmpty);

    world.getMut<Position>(first).x = 5;
    world.add(second, Position(8));
    final updated = world.readChanges(cursor);
    expect(updated.added, isEmpty);
    expect(updated.changed.map((entry) => entry.$1), [first, second]);
    expect(updated.changed.map((entry) => entry.$2.x), [5, 8]);

    world.remove<Position>(first);
    world.destroy(second);
    final removed = world.readChanges(cursor);
    expect(removed.added, isEmpty);
    expect(removed.changed, isEmpty);
    expect(removed.removed, [first, second]);
    expect(world.readChanges(cursor).removed, isEmpty);
  });

  test('independent component cursors do not consume each other', () {
    final world = World();
    final firstCursor = ComponentChangeCursor<Velocity>();
    final secondCursor = ComponentChangeCursor<Velocity>();
    final entity = world.create([Velocity(2)]);

    expect(world.readChanges(firstCursor).added.single.$1, entity);
    expect(world.readChanges(secondCursor).added.single.$1, entity);
    expect(world.readChanges(firstCursor).added, isEmpty);
  });

  test(
    'component lifecycle tracking stays bounded and reports missed removals',
    () {
      final world = World(maxRetainedRemovalsPerType: 3);
      final cursor = ComponentChangeCursor<Position>();
      final removed = <Entity>[];
      for (var index = 0; index < 5; index++) {
        final entity = world.create([Position(index.toDouble())]);
        removed.add(entity);
        world.destroy(entity);
      }

      final stats = world.changeTrackingStats;
      expect(stats.liveAddedEntries, 0);
      expect(stats.liveChangedEntries, 0);
      expect(stats.retainedRemovals, 3);
      expect(stats.prunedRemovals, 2);
      expect(world.removalHistoryTruncatedSince(Position, 0), isTrue);

      final changes = world.readChanges(cursor);
      expect(changes.removed, removed.skip(2));
      expect(changes.missedRemovals, 2);
      expect(cursor.missedRemovals, 2);

      final latest = world.create([Position(9)]);
      world.destroy(latest);
      final next = world.readChanges(cursor);
      expect(next.removed, [latest]);
      expect(
        next.missedRemovals,
        0,
        reason: 'already-read pruning is not missed',
      );
      expect(cursor.missedRemovals, 2);
      expect(() => World(maxRetainedRemovalsPerType: 0), throwsArgumentError);
    },
  );

  test('typed observers retain values and see complete entity lifecycles', () {
    final world = World();
    final log = <String>[];
    world.observe<Position>(
      onAdd: (world, observed, component) {
        expect(world.has<Velocity>(observed), isTrue);
        log.add('add:${component.x}');
      },
      onReplace: (world, observed, previous, component) {
        log.add('replace:${previous.x}:${component.x}');
      },
      onRemove: (world, observed, component) {
        expect(world.isAlive(observed), isTrue);
        log.add('remove:${component.x}');
      },
    );
    world.observeEntities(
      onSpawn: (world, observed) {
        expect(world.has<Position>(observed), isTrue);
        log.add('spawn');
      },
      onDespawn: (world, observed) {
        expect(world.isAlive(observed), isFalse);
        log.add('despawn');
      },
    );

    final entity = world.create([Position(1), Velocity(2)]);
    world.add(entity, Position(3));
    world.destroy(entity);

    expect(log, [
      'add:1.0',
      'spawn',
      'replace:1.0:3.0',
      'remove:3.0',
      'despawn',
    ]);
  });

  test('observers cancel and defer structural reactions safely', () {
    final world = World();
    late final WorldObserver observer;
    observer = world.observe<Position>(
      onAdd: (world, entity, component) {
        expect(() => world.add(entity, Velocity(1)), throwsStateError);
        world.defer((world) => world.add(entity, Velocity(2)));
      },
    );

    final first = world.create([Position(1)]);
    world.flush();
    expect(world.get<Velocity>(first).x, 2);

    observer.cancel();
    observer.cancel();
    expect(observer.isActive, isFalse);
    final second = world.create([Position(2)]);
    world.flush();
    expect(world.has<Velocity>(second), isFalse);
  });

  test('fixed timestep is deterministic', () {
    final app = GameApp(fixedDelta: .1, maxFrameDelta: .5)
      ..addSystem(ScheduleLabel.fixedUpdate, MovementSystem());
    final entity = app.context.world.create([Position(0), Velocity(10)]);
    app.update(.35);
    expect(app.context.world.get<Position>(entity).x, closeTo(3, 1e-9));
    expect(app.interpolationAlpha, closeTo(.5, 1e-9));
  });
}
