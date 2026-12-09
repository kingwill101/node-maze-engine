import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/world.dart';

final class Position {
  Position(this.x);
  double x;
}

void main() {
  test('snapshot restores exact storage, generations, values, and ticks', () {
    final world = World();
    const stats = RuntimeComponentKey('test', 'stats');
    final first = world.create([Position(1)]);
    world.addRuntime(first, stats, <String, Object?>{
      'score': 7,
      'trail': <int>[1, 2],
    });
    final discarded = world.create([Position(2)]);
    world.destroy(discarded);
    final before = world.validateStorage();
    final snapshot = world.captureSnapshot(
      cloneComponent: (key, value) => value is Position
          ? Position(value.x)
          : value is Map
          ? <Object?, Object?>{
              for (final entry in value.entries)
                entry.key: entry.value is List
                    ? List<Object?>.of(entry.value as List)
                    : entry.value,
            }
          : value,
    );

    world.get<Position>(first).x = 99;
    world.markChanged<Position>(first);
    (world.getRuntime(first, stats) as Map)['score'] = 100;
    world.destroy(first);
    final replacement = world.create([Position(3)]);
    expect(replacement.index, first.index);

    world.restoreSnapshot(snapshot);

    expect(world.isAlive(first), isTrue);
    expect(world.isAlive(replacement), isFalse);
    expect(world.get<Position>(first).x, 1);
    expect((world.getRuntime(first, stats) as Map)['score'], 7);
    expect(world.changeTick, before.changeTick);
    expect(world.validateStorage().toString(), before.toString());
    final reused = world.create([Position(4)]);
    expect(reused.index, discarded.index);
    expect(reused.generation, discarded.generation + 1);
  });

  test('runtime collections do not alias a reusable snapshot', () {
    final world = World();
    const data = RuntimeComponentKey('test', 'data');
    final entity = world.create();
    world.addRuntime(entity, data, <String, Object?>{
      'items': <int>[1],
    });
    final snapshot = world.captureSnapshot();

    (world.getRuntime(entity, data) as Map)['items'] = <int>[2];
    world.restoreSnapshot(snapshot);
    ((world.getRuntime(entity, data) as Map)['items'] as List).add(3);
    world.restoreSnapshot(snapshot);

    expect((world.getRuntime(entity, data) as Map)['items'], <int>[1]);
  });

  test('history is bounded and truncates the future after rollback', () {
    final world = World();
    final entity = world.create([Position(0)]);
    final history = WorldSnapshotHistory(world, capacity: 2);
    Position clone(Object? value) => Position((value as Position).x);

    history.capture(0, cloneComponent: (_, value) => clone(value));
    world.get<Position>(entity).x = 1;
    history.capture(1, cloneComponent: (_, value) => clone(value));
    world.get<Position>(entity).x = 2;
    history.capture(2, cloneComponent: (_, value) => clone(value));

    expect(history.frames, <int>[1, 2]);
    history.rollbackTo(1);
    expect(world.get<Position>(entity).x, 1);
    expect(history.frames, <int>[1]);
  });

  test('snapshot operations require a flushed command boundary', () {
    final world = World()..defer((_) {});
    expect(world.captureSnapshot, throwsStateError);
    world.flush();
    final snapshot = world.captureSnapshot();
    world.defer((_) {});
    expect(() => world.restoreSnapshot(snapshot), throwsStateError);
  });

  test('snapshot cannot be restored into another world', () {
    final source = World()..create([Position(1)]);
    final snapshot = source.captureSnapshot();
    expect(() => World().restoreSnapshot(snapshot), throwsArgumentError);
  });
}
