import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/world.dart';

final class Position {
  Position(this.x);
  final double x;
}

void main() {
  test(
    'priority is descending and equal priorities retain registration order',
    () {
      final world = World();
      final log = <String>[];
      world.observe<Position>(onAdd: (_, _, _) => log.add('normal-first'));
      world.observe<Position>(
        options: const ObserverOptions(priority: 10),
        onAdd: (_, _, _) => log.add('high-first'),
      );
      world.observe<Position>(
        options: const ObserverOptions(priority: 10),
        onAdd: (_, _, _) => log.add('high-second'),
      );
      world.observe<Position>(
        options: const ObserverOptions(priority: -5),
        onAdd: (_, _, _) => log.add('low'),
      );

      world.create([Position(1)]);

      expect(log, ['high-first', 'high-second', 'normal-first', 'low']);
    },
  );

  test('filters and once-only delivery update observer activity', () {
    final world = World();
    final calls = <int>[];
    late final WorldObserver observer;
    observer = world.observe<Position>(
      options: ObserverOptions(
        once: true,
        filter: (world, entity) => world.get<Position>(entity).x >= 2,
      ),
      onAdd: (_, _, value) => calls.add(value.x.toInt()),
    );

    world.create([Position(1)]);
    expect(observer.isActive, isTrue);
    world.create([Position(2)]);
    world.create([Position(3)]);

    expect(calls, [2]);
    expect(observer.isActive, isFalse);
  });

  test(
    'one failure does not prevent remaining observers from receiving event',
    () {
      final world = World();
      final entity = world.create([Position(0)]);
      final log = <String>[];
      world.observe<Position>(
        options: const ObserverOptions(priority: 5),
        onReplace: (_, _, _, _) {
          log.add('failed');
          throw StateError('boom');
        },
      );
      world.observe<Position>(onReplace: (_, _, _, _) => log.add('delivered'));

      expect(() => world.add(entity, Position(1)), throwsStateError);

      expect(log, ['failed', 'delivered']);
      expect(world.get<Position>(entity).x, 1);
      world.validateStorage();
    },
  );

  test('per-observer continue policy suppresses only its handled failure', () {
    final world = World();
    final failures = <ObserverFailure>[];
    world.observe<Position>(
      options: ObserverOptions(
        onError: (failure) {
          failures.add(failure);
          return ObserverErrorDirective.continueDelivery;
        },
      ),
      onAdd: (_, _, _) => throw StateError('recoverable'),
    );

    final entity = world.create([Position(4)]);

    expect(world.isAlive(entity), isTrue);
    expect(failures.single.kind, ObserverEventKind.componentAdded);
    expect(failures.single.componentKey, Position);
    expect(failures.single.entity, entity);
  });

  test(
    'deferred observers run on flush and cancellation drops queued delivery',
    () {
      final world = World();
      final calls = <double>[];
      final observer = world.observe<Position>(
        options: const ObserverOptions(deferred: true),
        onAdd: (_, _, value) => calls.add(value.x),
      );
      world.create([Position(1)]);
      expect(calls, isEmpty);
      world.flush();
      expect(calls, [1]);

      world.create([Position(2)]);
      observer.cancel();
      world.flush();
      expect(calls, [1]);
    },
  );

  test('deferred once observer consumes only its first matching event', () {
    final world = World();
    final calls = <double>[];
    final observer = world.observe<Position>(
      options: const ObserverOptions(deferred: true, once: true),
      onAdd: (_, _, value) => calls.add(value.x),
    );
    world.create([Position(1)]);
    world.create([Position(2)]);
    world.flush();

    expect(calls, [1]);
    expect(observer.isActive, isFalse);
  });
}
