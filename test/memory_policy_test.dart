import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/memory.dart';
import 'package:node/engine/world.dart';

final class Position {
  Position(this.x);
  double x;
}

final class Velocity {
  Velocity(this.x);
  double x;
}

final class Health {
  Health(this.value);
  int value;
}

void main() {
  test('entity budget includes reservations and failed batches roll back', () {
    final world = World(memoryPolicy: const WorldMemoryPolicy(maxEntities: 2));

    expect(
      () => world.reserveBatch(3),
      throwsA(
        isA<WorldMemoryBudgetExceeded>().having(
          (error) => error.budget,
          'budget',
          WorldMemoryBudget.entities,
        ),
      ),
    );
    expect(world.validateStorage().reservedEntities, 0);
    expect(world.createBatch([const [], const []]), hasLength(2));
  });

  test('component-slot budget rejects growth before storage changes', () {
    final world = World(
      memoryPolicy: const WorldMemoryPolicy(maxComponentSlots: 2),
    );
    final entity = world.create([Position(1), Velocity(2)]);

    expect(
      () => world.add(entity, Health(3)),
      throwsA(isA<WorldMemoryBudgetExceeded>()),
    );
    expect(world.has<Health>(entity), isFalse);
    expect(world.componentSlotCount, 2);
    world.validateStorage();
  });

  test('batch creation rolls back entities and layouts on budget failure', () {
    final world = World(
      memoryPolicy: const WorldMemoryPolicy(maxComponentSlots: 2),
    );

    expect(
      () => world.createBatch([
        [Position(1), Velocity(1)],
        [Position(2)],
      ]),
      throwsA(isA<WorldMemoryBudgetExceeded>()),
    );
    final diagnostics = world.validateStorage();
    expect(diagnostics.entities, 0);
    expect(diagnostics.reservedEntities, 0);
    expect(diagnostics.archetypes, 0);
  });

  test('archetype budget can be recovered through explicit reclamation', () {
    final world = World(
      memoryPolicy: const WorldMemoryPolicy(maxArchetypes: 2),
    );
    final entity = world.create([Position(1)]);
    world.add(entity, Velocity(2));

    expect(
      () => world.add(entity, Health(3)),
      throwsA(isA<WorldMemoryBudgetExceeded>()),
    );
    expect(world.reclaimEmptyArchetypes(), 1);
    world.add(entity, Health(3));
    expect(world.has<Health>(entity), isTrue);
    world.validateStorage();
  });

  test('reclamation compacts layouts and refreshes prepared queries', () {
    final world = World();
    final entity = world.create([Position(1)]);
    final positions = world.prepareComponentQuery(withKeys: [Position]);
    expect(world.queryPrepared(positions), [entity]);

    world.add(entity, Velocity(2));
    expect(world.emptyArchetypeCount, 1);
    expect(world.reclaimEmptyArchetypes(), 1);
    expect(world.queryPrepared(positions), [entity]);

    world.remove<Velocity>(entity);
    expect(world.queryPrepared(positions), [entity]);
    expect(world.validateStorage().archetypes, 2);
  });

  test('automatic cleanup runs before allocating another layout', () {
    final world = World(
      memoryPolicy: const WorldMemoryPolicy(reclaimWhenEmptyArchetypesReach: 1),
    );
    final entity = world.create([Position(1)]);
    world.add(entity, Velocity(2));
    world.remove<Velocity>(entity);
    world.add(entity, Health(3));

    expect(world.validateStorage().archetypes, 2);
    expect(world.emptyArchetypeCount, 1);
  });

  test('logical owner accounting follows mutations and snapshots', () {
    final world = World();
    const gameplay = WorldMemoryOwner('gameplay.plugin');
    final entity = world.create([Position(1), Velocity(2)]);
    world.setMemoryOwner(entity, gameplay);
    final snapshot = world.captureSnapshot();

    expect(world.memoryUsageByOwner[gameplay]?.entities, 1);
    expect(world.memoryUsageByOwner[gameplay]?.componentSlots, 2);
    world.setMemoryOwner(entity, null);
    world.restoreSnapshot(snapshot);
    expect(world.memoryOwnerOf(entity), gameplay);
    world.destroy(entity);
    expect(world.memoryUsageByOwner, isEmpty);
  });

  test('component pool resets values and remains bounded', () {
    final pool = ComponentPool<Health>(
      maxRetained: 1,
      reset: (health) => health.value = 0,
    );
    final first = Health(10);

    expect(pool.release(first), isTrue);
    expect(pool.release(Health(20)), isFalse);
    expect(pool.acquire(() => Health(99)), same(first));
    expect(first.value, 0);
    expect(pool.retained, 0);
  });
}
