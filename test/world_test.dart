import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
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
