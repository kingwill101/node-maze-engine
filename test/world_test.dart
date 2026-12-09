import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/commands.dart';
import 'package:node/engine/component_registry.dart';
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

class Acceleration {
  Acceleration(this.x);
  double x;
}

class QueryMarker {}

class SpecialPosition extends Position {
  SpecialPosition(super.x);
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
  test('entity ids expose web-safe packed index and generation', () {
    final entity = Entity.fromParts(42, 7);

    expect(entity.index, 42);
    expect(entity.generation, 7);
    expect(entity.id, 7 * Entity.generationStride + 42);
    expect(
      Entity.fromParts(Entity.maxSafeIndex, Entity.maxSafeGeneration).id,
      0x1FFFFFFFFFFFFF,
    );
  });

  test('allocator reuses slots without reviving stale entity handles', () {
    final world = World();
    final stale = world.create([Position(1)]);
    world.destroy(stale);

    final replacement = world.create([Position(2)]);

    expect(replacement.index, stale.index);
    expect(replacement.generation, stale.generation + 1);
    expect(replacement, isNot(stale));
    expect(world.isAlive(stale), isFalse);
    expect(world.get<Position>(replacement).x, 2);
    expect(() => world.add(stale, Velocity(3)), throwsStateError);
    expect(world.has<Velocity>(replacement), isFalse);
  });

  test(
    'deferred commands captured with stale ids cannot mutate reused slots',
    () {
      final world = World();
      final commands = Commands(world);
      final stale = world.create([Position(1)]);
      world.destroy(stale);
      final replacement = world.create([Position(2)]);

      commands.add(stale, Velocity(3));

      expect(() => world.flush(), throwsStateError);
      expect(world.isAlive(replacement), isTrue);
      expect(world.get<Position>(replacement).x, 2);
      expect(world.has<Velocity>(replacement), isFalse);
    },
  );

  test('handled commands report context and continue flushing', () {
    final world = World();
    final commands = Commands(world);
    final entity = world.create([Position(1)]);
    late CommandFailure failure;

    commands.queue(
      (_) => throw StateError('expected command failure'),
      name: 'break-test',
      onError: (value) {
        failure = value;
        return CommandErrorDirective.continueFlushing;
      },
    );
    commands.add(entity, Velocity(3));

    world.flush();

    expect(failure.name, 'break-test');
    expect(failure.error, isA<StateError>());
    expect(failure.stackTrace, isNot(StackTrace.empty));
    expect(failure.world, same(world));
    expect(world.get<Velocity>(entity).x, 3);
  });

  test('world command fallback yields to command-specific overrides', () {
    final world = World();
    final commands = Commands(world)
      ..setErrorHandler((_) => CommandErrorDirective.continueFlushing);
    commands.queue((_) => throw StateError('fallback'));
    commands.queue((_) {}, name: 'survivor');
    world.flush();

    commands.queue(
      (_) => throw StateError('strict override'),
      onError: (_) => CommandErrorDirective.propagate,
    );
    expect(world.flush, throwsStateError);
  });

  test('only this world reserved entities can materialize', () {
    final world = World();
    final reserved = world.reserve();

    expect(() => world.materialize(const Entity(99)), throwsStateError);
    world.materialize(reserved, [Position(1)]);
    expect(world.isAlive(reserved), isTrue);
    expect(() => world.materialize(reserved), throwsStateError);
  });

  test('exhausted generations retire slots instead of aliasing stale ids', () {
    final world = World(maxEntityIndex: 1, maxEntityGeneration: 1);
    final first = world.create();
    world.destroy(first);
    final second = world.create();
    world.destroy(second);

    expect(first.index, second.index);
    expect(second.generation, 1);
    expect(() => world.reserve(), throwsStateError);
    expect(world.isAlive(first), isFalse);
    expect(world.isAlive(second), isFalse);
  });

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

  test('reflected and runtime mutable access automatically tracks changes', () {
    final world = World();
    const mood = RuntimeComponentKey('test', 'mood');
    const nullable = RuntimeComponentKey('test', 'nullable');
    final entity = world.create([Position(1)]);
    world.addRuntime(entity, mood, <String, Object?>{'value': 2});
    world.addRuntime(entity, nullable, null);
    final positionChanges = ComponentChangeCursor<Position>();
    final moodChanges = RuntimeComponentChangeCursor();
    final nullableChanges = RuntimeComponentChangeCursor();
    world.readChanges(positionChanges);
    world.readRuntimeChanges(mood, moodChanges);
    world.readRuntimeChanges(nullable, nullableChanges);

    (world.getMutType(entity, Position) as Position).x = 4;
    final mutableMood = world.entityMut(entity).getRuntimeMut(mood)! as Map;
    mutableMood['value'] = 5;
    expect(world.getMutComponentKey(entity, nullable), isNull);

    expect(world.readChanges(positionChanges).changed.single.$2.x, 4);
    expect(
      (world.readRuntimeChanges(mood, moodChanges).changed.single.$2
          as Map)['value'],
      5,
    );
    expect(
      world.readRuntimeChanges(nullable, nullableChanges).changed.single.$1,
      entity,
    );

    final beforeMissing = world.changeTick;
    expect(
      () => world.entityMut(entity).getMutType(Velocity),
      throwsStateError,
    );
    expect(
      () => world
          .entityMut(entity)
          .getMutComponentKey(const RuntimeComponentKey('test', 'missing')),
      throwsStateError,
    );
    expect(world.changeTick, beforeMissing);
  });

  test('fluent entity commands preserve deferred operation order', () {
    final world = World();
    final commands = Commands(world);
    final callerOwnedBundle = <Object>[Position(9)];
    final snapshotted = commands.spawn(callerOwnedBundle);
    callerOwnedBundle
      ..clear()
      ..add(Velocity(99));
    final spawned = commands
        .spawnEntity([Position(1)])
        .insert(Velocity(2))
        .insert(Position(3));

    expect(world.isAlive(spawned.id), isFalse);
    world.flush();
    expect(world.get<Position>(snapshotted).x, 9);
    expect(world.has<Velocity>(snapshotted), isFalse);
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

  test('unordered queries stream packed archetype rows directly', () {
    final world = World();
    final first = world.create([
      Position(1),
      Velocity(1),
      Acceleration(1),
      QueryMarker(),
    ]);
    final second = world.create([Position(2), Velocity(2), Acceleration(2)]);
    final third = world.create([
      Position(3),
      Velocity(3),
      Acceleration(3),
      QueryMarker(),
    ]);

    expect(world.query<Position>().map((row) => row.$1), [
      first,
      second,
      third,
    ]);
    expect(world.queryUnordered<Position>().map((row) => row.$1), [
      first,
      third,
      second,
    ]);
    expect(world.query2Unordered<Position, Velocity>().map((row) => row.$1), [
      first,
      third,
      second,
    ]);
    expect(
      world.query3Unordered<Position, Velocity, Acceleration>().map(
        (row) => row.$1,
      ),
      [first, third, second],
    );
    expect(world.queryComponentKeysUnordered(withKeys: [Position]), [
      first,
      third,
      second,
    ]);
  });

  test('archetype index follows structural changes and drives filters', () {
    final world = World();
    final stationary = world.create([Position(1)]);
    final moving = world.create([Position(2), Velocity(3)]);
    final empty = world.create();

    expect(world.activeArchetypeCount, 3);
    expect(world.queryTypes(withTypes: [Position], withoutTypes: [Velocity]), [
      stationary,
    ]);
    expect(world.queryTypes(anyTypes: [Velocity]), [moving]);

    world.add(stationary, Velocity(4));
    expect(world.queryTypes(withTypes: [Position, Velocity]), [
      stationary,
      moving,
    ]);
    expect(world.activeArchetypeCount, 2);

    world.remove<Velocity>(moving);
    expect(world.queryTypes(withTypes: [Position], withoutTypes: [Velocity]), [
      moving,
    ]);
    expect(world.activeArchetypeCount, 3);

    world.destroy(empty);
    expect(world.queryTypes(), [stationary, moving]);
    expect(world.activeArchetypeCount, 2);

    final layouts = world.archetypes;
    expect(layouts.map((layout) => layout.id), orderedEquals([0, 1, 2]));
    expect(layouts.map((layout) => layout.entityCount), [1, 1, 0]);
    expect(layouts[0].componentTypes, {Position});
    expect(layouts[1].componentTypes, {Position, Velocity});
    expect(() => layouts.add(layouts.first), throwsUnsupportedError);
    expect(() => layouts.last.componentTypes.clear(), throwsUnsupportedError);
  });

  test('archetypes keep dense rows and repair swapped entity locations', () {
    final world = World();
    final first = world.create([Position(1)]);
    final second = world.create([Position(2)]);
    final third = world.create([Position(3)]);

    final archetype = world.locationOf(first)!.archetypeId;
    expect(world.entity(first).location, world.locationOf(first));
    expect(
      world.locationOf(first),
      WorldEntityLocation(archetypeId: archetype, row: 0),
    );
    expect(
      world.locationOf(second),
      WorldEntityLocation(archetypeId: archetype, row: 1),
    );
    expect(
      world.locationOf(third),
      WorldEntityLocation(archetypeId: archetype, row: 2),
    );

    world.destroy(second);
    expect(world.locationOf(second), isNull);
    expect(
      world.locationOf(third),
      WorldEntityLocation(archetypeId: archetype, row: 1),
      reason: 'the last row fills the removed row',
    );
    expect(world.get<Position>(third).x, 3);
    expect(
      world.entity(third).maybeGetComponentKey(Position),
      same(world.get<Position>(third)),
    );

    world.add(first, Velocity(4));
    expect(world.locationOf(first)!.archetypeId, isNot(archetype));
    expect(world.locationOf(first)!.row, 0);
    expect(
      world.locationOf(third),
      WorldEntityLocation(archetypeId: archetype, row: 0),
    );
    expect(world.get<Position>(first).x, 1);
    expect(world.get<Velocity>(first).x, 4);
    world.add(first, Position(11));
    expect(world.get<Position>(first).x, 11);
    expect(world.queryTypes(withTypes: [Position]), [first, third]);
  });

  test('archetypes cache and reuse structural transition edges', () {
    final world = World();
    final first = world.create([Position(1)]);
    final positionArchetype = world.locationOf(first)!.archetypeId;

    world.add(first, Velocity(1));
    final movingArchetype = world.locationOf(first)!.archetypeId;
    var layouts = {for (final value in world.archetypes) value.id: value};
    expect(layouts[positionArchetype]!.cachedAddTransitions, 1);
    expect(layouts[movingArchetype]!.cachedRemoveTransitions, 1);

    world.remove<Velocity>(first);
    final second = world.create([Position(2)]);
    world.add(second, Velocity(2));
    world.remove<Velocity>(second);
    layouts = {for (final value in world.archetypes) value.id: value};
    expect(layouts, hasLength(2));
    expect(layouts[positionArchetype]!.cachedAddTransitions, 1);
    expect(layouts[positionArchetype]!.cachedRemoveTransitions, 0);
    expect(layouts[movingArchetype]!.cachedAddTransitions, 0);
    expect(layouts[movingArchetype]!.cachedRemoveTransitions, 1);
    expect(layouts[positionArchetype]!.cachedTransitionCount, 1);

    final diagnostics = world.validateStorage();
    expect(diagnostics.entities, 2);
    expect(diagnostics.reservedEntities, 0);
    expect(diagnostics.archetypes, 2);
    expect(diagnostics.activeArchetypes, 1);
    expect(diagnostics.packedRows, 2);
    expect(diagnostics.packedColumns, 3);
    expect(diagnostics.packedValues, 2);
    expect(diagnostics.componentKeys, 2);
    expect(diagnostics.cachedTransitions, 2);
    expect(diagnostics.pendingCommands, 0);
    expect(diagnostics.changeTick, world.changeTick);
  });

  test('storage diagnostics include reserved entities and commands', () {
    final world = World();
    final commands = Commands(world);
    commands.spawn([Position(1)]);

    final pending = world.validateStorage();
    expect(pending.entities, 0);
    expect(pending.reservedEntities, 1);
    expect(pending.pendingCommands, 1);

    world.flush();
    final materialized = world.validateStorage();
    expect(materialized.entities, 1);
    expect(materialized.reservedEntities, 0);
    expect(materialized.pendingCommands, 0);
    expect(materialized.packedRows, 1);
    expect(materialized.packedValues, 1);
  });

  test('world and commands spawn stable entity batches', () {
    final world = World();
    final spawned = <Entity>[];
    world.observeEntities(onSpawn: (_, entity) => spawned.add(entity));

    final immediate = world.createBatch([
      [Position(1), Velocity(10)],
      [Position(2), Velocity(20)],
    ]);
    expect(immediate, orderedEquals(spawned));
    expect(world.get<Position>(immediate[0]).x, 1);
    expect(world.get<Velocity>(immediate[1]).x, 20);
    expect(
      world.locationOf(immediate[0])!.archetypeId,
      world.locationOf(immediate[1])!.archetypeId,
    );

    final deferred = Commands(world).spawnBatch([
      [Position(3)],
      [Position(4)],
      [Position(5)],
    ]);
    expect(deferred.every((entity) => !world.isAlive(entity)), isTrue);
    expect(world.validateStorage().reservedEntities, 3);
    expect(world.validateStorage().pendingCommands, 1);

    world.flush();
    expect(deferred.every(world.isAlive), isTrue);
    expect(deferred.map((entity) => world.get<Position>(entity).x), [3, 4, 5]);
    expect(world.validateStorage().reservedEntities, 0);
  });

  test('failed immediate batch reservation returns every entity slot', () {
    final world = World(maxEntityIndex: 1);

    expect(() => world.createBatch([const [], const []]), throwsStateError);
    expect(world.validateStorage().entities, 0);
    expect(world.validateStorage().reservedEntities, 0);

    final entity = world.create();
    expect(entity.index, 1);
    expect(world.isAlive(entity), isTrue);
  });

  test('failed deferred batch reservation returns every entity slot', () {
    final world = World(maxEntityIndex: 1);

    expect(
      () => Commands(world).spawnBatch([const [], const []]),
      throwsStateError,
    );
    expect(world.validateStorage().entities, 0);
    expect(world.validateStorage().reservedEntities, 0);
    expect(world.validateStorage().pendingCommands, 0);

    expect(world.isAlive(Commands(world).spawn()), isFalse);
    world.flush();
    expect(world.validateStorage().entities, 1);
  });

  test('batch materialization validates its complete shape first', () {
    final world = World();
    final first = world.reserve();
    final second = world.reserve();

    expect(
      () => world.materializeBatch(
        [first, second],
        [
          [Position(1)],
        ],
      ),
      throwsArgumentError,
    );
    expect(world.isAlive(first), isFalse);
    expect(world.isAlive(second), isFalse);
    expect(world.validateStorage().reservedEntities, 2);

    final invalid = World(
      componentRegistry: (ComponentRegistry()
        ..register<Position>(
          requires: {
            Velocity: () => throw StateError('invalid batch requirement'),
          },
        )),
    );
    expect(
      () => Commands(invalid).spawnBatch([
        [Position(1)],
      ]),
      throwsStateError,
    );
    expect(invalid.validateStorage().reservedEntities, 0);
    expect(invalid.validateStorage().pendingCommands, 0);
  });

  test('commands batch-patch and batch-despawn through one boundary', () {
    final world = World();
    final entities = world.createBatch([
      [Position(1)],
      [Position(2)],
      [Position(3)],
    ]);
    final commands = Commands(world);

    commands.addAllBatch(entities, [
      [Velocity(10)],
      [Velocity(20)],
      [Velocity(30)],
    ]);
    expect(world.validateStorage().pendingCommands, 1);
    expect(entities.every((entity) => !world.has<Velocity>(entity)), isTrue);

    world.flush();
    expect(entities.map((entity) => world.get<Velocity>(entity).x), [
      10,
      20,
      30,
    ]);

    commands.removeTypesBatch(entities, const [
      [Velocity],
      [Velocity],
      [Velocity],
    ]);
    expect(world.validateStorage().pendingCommands, 1);
    world.flush();
    expect(entities.every((entity) => !world.has<Velocity>(entity)), isTrue);

    commands.despawnBatch(entities);
    expect(world.validateStorage().pendingCommands, 1);
    world.flush();
    expect(entities.every((entity) => !world.isAlive(entity)), isTrue);
    expect(world.validateStorage().entities, 0);
  });

  test('batch patch validation completes before the first entity changes', () {
    final world = World(
      componentRegistry: (ComponentRegistry()
        ..register<Position>(
          requires: {
            Velocity: () => throw StateError('invalid patch requirement'),
          },
        )),
    );
    final entities = world.createBatch([const [], const []]);

    expect(
      () => world.addAllBatch(entities, [
        [Acceleration(1)],
        [Position(2)],
      ]),
      throwsStateError,
    );
    expect(world.has<Acceleration>(entities[0]), isFalse);
    expect(world.has<Position>(entities[1]), isFalse);
  });

  test('batch removals preflight requirements against final bundles', () {
    final world = World(
      componentRegistry: (ComponentRegistry()
        ..register<Position>(requires: {Velocity: () => Velocity(0)})),
    );
    final entities = world.createBatch([
      [Position(1)],
      [Position(2)],
    ]);

    expect(
      () => world.removeTypesBatch(entities, const [
        [Position, Velocity],
        [Velocity],
      ]),
      throwsStateError,
    );
    expect(world.has<Position>(entities[0]), isTrue);
    expect(world.has<Velocity>(entities[0]), isTrue);

    world.removeTypesBatch(entities, const [
      [Position, Velocity],
      [Position, Velocity],
    ]);
    expect(
      entities.every((entity) => world.componentTypes(entity).isEmpty),
      isTrue,
    );
  });

  test('native bundles materialize and insert with one archetype move', () {
    final world = World();
    final lifecycle = <String>[];
    world.observe<Position>(onAdd: (_, _, _) => lifecycle.add('position'));
    world.observe<Velocity>(onAdd: (_, _, _) => lifecycle.add('velocity'));
    world.observeEntities(onSpawn: (_, _) => lifecycle.add('spawn'));

    final bundled = world.create([Velocity(2), Position(1)]);
    expect(world.archetypes, hasLength(1));
    expect(world.activeArchetypeCount, 1);
    expect(lifecycle.last, 'spawn');
    expect(lifecycle.take(2), containsAll(['position', 'velocity']));

    final empty = world.create();
    final layoutsBeforeInsert = world.archetypes.length;
    world.entityMut(empty).insertAll([Position(3), Velocity(4)]);
    expect(world.archetypes.length, layoutsBeforeInsert);
    expect(
      world.locationOf(empty)!.archetypeId,
      world.locationOf(bundled)!.archetypeId,
    );
    expect(world.get<Position>(empty).x, 3);
    expect(world.get<Velocity>(empty).x, 4);
  });

  test('runtime component keys share archetypes with native types', () {
    final world = World();
    const enemy = RuntimeComponentKey('lua', 'enemy');
    const flying = RuntimeComponentKey('lua', 'flying');
    final ground = world.create([Position(1)]);
    final air = world.create([Position(2)]);

    world.addRuntime(ground, enemy, {'health': 10});
    world.addRuntime(air, enemy, {'health': 20});
    world.addRuntime(air, flying, true);

    expect(world.hasRuntime(ground, enemy), isTrue);
    expect(world.getRuntime(ground, enemy), {'health': 10});
    expect(world.queryComponentKeys(withKeys: [Position, enemy]), [
      ground,
      air,
    ]);
    expect(world.queryComponentKeys(withKeys: [enemy], withoutKeys: [flying]), [
      ground,
    ]);
    expect(world.queryComponentKeys(anyKeys: [flying]), [air]);

    world.addRuntime(ground, enemy, {'health': 8});
    expect(world.getRuntime(ground, enemy), {'health': 8});
    expect(world.entity(ground).hasComponentKey(enemy), isTrue);
    expect(world.entity(ground).maybeGetComponentKey(enemy), {'health': 8});
    expect(world.removeRuntime(ground, enemy), {'health': 8});
    expect(world.hasRuntime(ground, enemy), isFalse);

    world.destroy(air);
    expect(world.hasRuntime(air, enemy), isFalse);
    expect(world.queryComponentKeys(withKeys: [enemy]), isEmpty);
    expect(
      world.archetypes.any((layout) => layout.componentKeys.contains(enemy)),
      isTrue,
      reason: 'historical runtime layouts retain stable identities',
    );

    final deferred = Commands(world)
        .spawnEntity([Position(4)])
        .insertRuntime(enemy, {'health': 30});
    world.flush();
    final deferredRef = world.entity(deferred.id);
    expect(deferredRef.hasRuntime(enemy), isTrue);
    expect(deferredRef.getRuntime(enemy), {'health': 30});
    expect(deferredRef.runtimeComponentKeys, {enemy});
    deferred.removeRuntime(enemy);
    world.flush();
    expect(deferredRef.hasRuntime(enemy), isFalse);
  });

  test('packed archetype columns preserve nullable runtime values', () {
    final world = World();
    const optionalTarget = RuntimeComponentKey('lua', 'optional_target');
    final first = world.create([Position(1)]);
    final second = world.create([Position(2)]);

    world.addRuntime(first, optionalTarget, null);
    world.addRuntime(second, optionalTarget, second.id);
    expect(world.hasRuntime(first, optionalTarget), isTrue);
    expect(world.getRuntime(first, optionalTarget), isNull);

    world.remove<Position>(first);
    world.destroy(second);
    expect(world.hasRuntime(first, optionalTarget), isTrue);
    expect(world.getRuntime(first, optionalTarget), isNull);
    expect(world.locationOf(first)!.row, 0);
  });

  test('runtime bundles patch packed rows with one structural move', () {
    final world = World();
    const health = RuntimeComponentKey('lua', 'health');
    const target = RuntimeComponentKey('lua', 'target');
    const mood = RuntimeComponentKey('lua', 'mood');
    final entity = world.create([Position(1)]);

    world.patchRuntime(
      entity,
      upsert: {health: 10, target: null, mood: 'calm'},
    );
    expect(world.archetypes, hasLength(2));
    expect(world.getRuntime(entity, health), 10);
    expect(world.hasRuntime(entity, target), isTrue);

    world.patchRuntime(
      entity,
      upsert: {health: 8},
      remove: const [target, mood],
    );
    expect(world.archetypes, hasLength(3));
    expect(world.getRuntime(entity, health), 8);
    expect(world.hasRuntime(entity, target), isFalse);
    expect(
      () => world.patchRuntime(
        entity,
        upsert: {health: 7},
        remove: const [health],
      ),
      throwsArgumentError,
    );
  });

  test('mixed native and runtime patches use one structural move', () {
    final world = World();
    const mood = RuntimeComponentKey('game', 'mood');
    const target = RuntimeComponentKey('game', 'target');
    final entity = world.create();

    world.patchComponentKeys(
      entity,
      upsert: {Position: Position(4), mood: 'alert', target: null},
    );

    expect(world.archetypes, hasLength(2));
    expect(world.get<Position>(entity).x, 4);
    expect(world.getRuntime(entity, mood), 'alert');
    expect(world.hasRuntime(entity, target), isTrue);

    world.patchComponentKeys(
      entity,
      upsert: {Position: Position(8), mood: 'calm'},
      remove: const [target],
    );
    expect(world.archetypes, hasLength(3));
    expect(world.get<Position>(entity).x, 8);
    expect(world.getRuntime(entity, mood), 'calm');
    expect(world.hasRuntime(entity, target), isFalse);
  });

  test('mixed patch batches and deferred fluent patches retain snapshots', () {
    final world = World();
    final commands = Commands(world);
    const mood = RuntimeComponentKey('game', 'mood');
    final first = world.create();
    final second = world.create();
    final mutablePatch = <Object, Object?>{
      Position: Position(1),
      mood: 'queued',
    };

    commands.entity(first).patch(upsert: mutablePatch);
    mutablePatch[mood] = 'mutated-after-queue';
    commands.patchComponentKeysBatch(
      [second],
      upsert: [
        {Position: Position(2), mood: 'batch'},
      ],
    );

    expect(world.has<Position>(first), isFalse);
    expect(world.validateStorage().pendingCommands, 2);
    world.flush();

    expect(world.get<Position>(first).x, 1);
    expect(world.getRuntime(first, mood), 'queued');
    expect(world.get<Position>(second).x, 2);
    expect(world.getRuntime(second, mood), 'batch');
    expect(world.archetypes, hasLength(2));
  });

  test('mixed patch batches reject mismatched and duplicate inputs', () {
    final world = World();
    final first = world.create();
    final second = world.create();

    expect(
      () => world.patchComponentKeysBatch(
        [first, second],
        upsert: [
          {Position: Position(1)},
        ],
      ),
      throwsArgumentError,
    );
    expect(
      () => world.patchComponentKeysBatch(
        [first, first],
        upsert: [
          {Position: Position(1)},
          {Position: Position(2)},
        ],
      ),
      throwsArgumentError,
    );
    expect(
      () => Commands(world).patchComponentKeysBatch(
        [first, second],
        upsert: [
          {Position: Position(1)},
        ],
      ),
      throwsArgumentError,
    );
    expect(world.validateStorage().pendingCommands, 0);
  });

  test('mixed patch batches preflight every entity before mutation', () {
    const base = RuntimeComponentKey('game', 'base');
    const dependent = RuntimeComponentKey('game', 'dependent');
    final registry = RuntimeComponentRegistry()
      ..register(base, defaults: const {'ready': true})
      ..register(
        dependent,
        requires: {
          base: const {'ready': true},
        },
      );
    final world = World(runtimeComponentRegistry: registry);
    final first = world.create();
    final second = world.create();
    world.addRuntime(second, dependent, const {});
    var notifications = 0;
    world.observe<Position>(onAdd: (_, _, _) => notifications++);

    expect(
      () => world.patchComponentKeysBatch(
        [first, second],
        upsert: [
          {Position: Position(7)},
          const {},
        ],
        remove: const [
          [],
          [base],
        ],
      ),
      throwsStateError,
    );

    expect(world.has<Position>(first), isFalse);
    expect(world.hasRuntime(second, base), isTrue);
    expect(notifications, 0);
  });

  test(
    'runtime component requirements are enforced by every world mutation',
    () {
      const transform = RuntimeComponentKey('game', 'transform');
      const velocity = RuntimeComponentKey('game', 'velocity');
      final registry = RuntimeComponentRegistry()
        ..register(transform, defaults: {'x': 0, 'y': 0})
        ..register(
          velocity,
          defaults: {'x': 0, 'y': 0},
          requires: {
            transform: {'x': 2},
          },
        );
      final world = World(runtimeComponentRegistry: registry);
      final entity = world.create();

      world.addRuntime(entity, velocity, {'x': 4, 'y': 1});

      expect(world.getRuntime(entity, velocity), {'x': 4, 'y': 1});
      expect(world.getRuntime(entity, transform), {'x': 2, 'y': 0});
      expect(() => world.removeRuntime(entity, transform), throwsStateError);

      world.patchRuntime(entity, remove: [velocity, transform]);
      expect(world.runtimeComponentKeys(entity), isEmpty);

      world.addRuntime(entity, transform, {'x': 9, 'y': 8});
      world.addRuntime(entity, velocity, {'x': 1, 'y': 2});
      expect(world.getRuntime(entity, transform), {
        'x': 9,
        'y': 8,
      }, reason: 'implicit requirements never replace an existing value');

      final another = world.create();
      world.addRuntime(another, velocity, {'x': 5, 'y': 5});
      expect(world.getRuntime(another, transform), {
        'x': 2,
        'y': 0,
      }, reason: 'requirement defaults are copied for every insertion');
      final third = world.create();
      world.addRuntime(third, velocity, {'x': 6, 'y': 6});
      (world.getRuntime(another, transform)! as Map<Object?, Object?>)['x'] =
          77;
      expect(world.getRuntime(third, transform), {'x': 2, 'y': 0});
    },
  );

  test('runtime requirement errors leave archetypes unchanged', () {
    const root = RuntimeComponentKey('game', 'root');
    const missing = RuntimeComponentKey('game', 'missing');
    final registry = RuntimeComponentRegistry()
      ..register(root, requires: {missing: const {}});
    final world = World(runtimeComponentRegistry: registry);
    final entity = world.create();

    expect(() => world.addRuntime(entity, root, const {}), throwsStateError);
    expect(world.runtimeComponentKeys(entity), isEmpty);
  });

  test(
    'runtime descriptors are immutable and reject divergent registration',
    () {
      const health = RuntimeComponentKey('game', 'health');
      final defaults = <String, Object?>{
        'current': 10,
        'effects': <Object?>['shield'],
      };
      final registry = RuntimeComponentRegistry()
        ..register(health, defaults: defaults, metadata: {'version': 1});
      defaults['current'] = 99;
      (defaults['effects']! as List<Object?>).add('poison');

      expect(registry.descriptor(health)?.defaults, {
        'current': 10,
        'effects': ['shield'],
      });
      expect(
        () => registry.register(
          health,
          defaults: {
            'current': 10,
            'effects': ['shield'],
          },
          metadata: {'version': 1},
        ),
        returnsNormally,
        reason: 'identical declarations from isolated VMs are idempotent',
      );
      expect(
        () => registry.register(
          health,
          defaults: {'current': 20},
          metadata: {'version': 2},
        ),
        throwsStateError,
      );
      expect(
        () => (registry.descriptor(health)!.defaults! as Map)['current'] = 5,
        throwsUnsupportedError,
      );
      const broken = RuntimeComponentKey('game', 'broken');
      const missing = RuntimeComponentKey('game', 'missing');
      expect(
        () => registry.registerAll([
          RuntimeComponentDescriptor(broken, requires: {missing: const {}}),
        ]),
        throwsStateError,
      );
      expect(registry.descriptor(health), isNotNull);
      expect(registry.descriptor(broken), isNull);
    },
  );

  test('runtime components share world change tracking and observers', () {
    final world = World(maxRetainedRemovalsPerType: 1);
    const status = RuntimeComponentKey('lua', 'status');
    final cursor = RuntimeComponentChangeCursor();
    final log = <String>[];
    world.observeRuntime(
      status,
      onAdd: (_, entity, value) => log.add('add:${entity.id}:$value'),
      onReplace: (_, entity, previous, value) =>
          log.add('replace:${entity.id}:$previous:$value'),
      onRemove: (_, entity, value) => log.add('remove:${entity.id}:$value'),
    );

    final first = world.create();
    world.addRuntime(first, status, 'idle');
    var changes = world.readRuntimeChanges(status, cursor);
    expect(changes.added, [(first, 'idle')]);
    expect(changes.changed, [(first, 'idle')]);

    world.addRuntime(first, status, 'running');
    changes = world.readRuntimeChanges(status, cursor);
    expect(changes.added, isEmpty);
    expect(changes.changed, [(first, 'running')]);

    world.markRuntimeChanged(first, status);
    expect(world.wasRuntimeChangedSince(first, status, cursor.tick), isTrue);
    changes = world.readRuntimeChanges(status, cursor);
    expect(changes.changed, [(first, 'running')]);

    world.removeRuntime(first, status);
    changes = world.readRuntimeChanges(status, cursor);
    expect(changes.removed, [first]);

    final second = world.create();
    world.addRuntime(second, status, 'temporary');
    world.destroy(second);
    final third = world.create();
    world.addRuntime(third, status, 'temporary');
    world.destroy(third);
    expect(world.runtimeRemovalHistoryTruncatedSince(status, 0), isTrue);
    final stale = world.readRuntimeChanges(
      status,
      RuntimeComponentChangeCursor(),
    );
    expect(stale.removed, [third]);
    expect(stale.missedRemovals, 2);
    expect(world.changeTrackingStats.retainedRemovals, 1);
    expect(world.changeTrackingStats.prunedRemovals, 2);
    expect(log, [
      'add:${first.id}:idle',
      'replace:${first.id}:idle:running',
      'remove:${first.id}:running',
      'add:${second.id}:temporary',
      'remove:${second.id}:temporary',
      'add:${third.id}:temporary',
      'remove:${third.id}:temporary',
    ]);
  });

  test('typed insertion preserves an explicit supertype storage key', () {
    final world = World();
    final entity = world.create();

    world.add<Position>(entity, SpecialPosition(3));

    expect(world.has<Position>(entity), isTrue);
    expect(world.has<SpecialPosition>(entity), isFalse);
    expect(world.get<Position>(entity), isA<SpecialPosition>());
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

  test('reflected lifecycle cursors read native and nullable runtime keys', () {
    final world = World();
    const state = RuntimeComponentKey('test', 'state');
    final nativeCursor = ComponentKeyChangeCursor();
    final runtimeCursor = ComponentKeyChangeCursor();
    final entity = world.create([Position(1)]);
    world.addRuntime(entity, state, null);

    final nativeAdded = world.readComponentKeyChanges(Position, nativeCursor);
    expect(nativeAdded.key, Position);
    expect((nativeAdded.added.single.$2 as Position).x, 1);
    expect(
      world.readComponentKeyChanges(Position, nativeCursor).added,
      isEmpty,
    );
    final runtimeAdded = world.readComponentKeyChanges(state, runtimeCursor);
    expect(runtimeAdded.added.single, (entity, null));

    world.getMutComponentKey(entity, Position);
    world.getRuntimeMut(entity, state);
    expect(
      world.readComponentKeyChanges(Position, nativeCursor).changed.single.$1,
      entity,
    );
    expect(world.readComponentKeyChanges(state, runtimeCursor).changed.single, (
      entity,
      null,
    ));

    world.removeType(entity, Position);
    world.removeRuntime(entity, state);
    expect(world.readComponentKeyChanges(Position, nativeCursor).removed, [
      entity,
    ]);
    expect(world.readComponentKeyChanges(state, runtimeCursor).removed, [
      entity,
    ]);
    nativeCursor.reset();
    expect(nativeCursor.tick, 0);
    expect(nativeCursor.missedRemovals, 0);
    expect(
      () =>
          world.readComponentKeyChanges('position', ComponentKeyChangeCursor()),
      throwsArgumentError,
    );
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
        log.add('add:${component.x.toStringAsFixed(1)}');
      },
      onReplace: (world, observed, previous, component) {
        log.add(
          'replace:${previous.x.toStringAsFixed(1)}:'
          '${component.x.toStringAsFixed(1)}',
        );
      },
      onRemove: (world, observed, component) {
        expect(world.isAlive(observed), isTrue);
        log.add('remove:${component.x.toStringAsFixed(1)}');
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

  test('throwing removal observers cannot corrupt entity storage', () {
    final world = World();
    final entity = world.create([Position(1), Velocity(2)]);
    world.observe<Position>(
      onRemove: (_, _, _) => throw StateError('observer failed'),
    );

    expect(() => world.destroy(entity), throwsStateError);

    expect(world.isAlive(entity), isFalse);
    final diagnostics = world.validateStorage();
    expect(diagnostics.entities, 0);
    expect(diagnostics.packedRows, 0);
    final replacement = world.create();
    expect(replacement.index, entity.index);
    expect(replacement.generation, entity.generation + 1);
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

  test('reflected observers cover native and nullable runtime components', () {
    final world = World();
    const state = RuntimeComponentKey('test', 'state');
    final events = <String>[];
    final nativeObserver = world.observeComponentKey(
      Position,
      onAdd: (_, _, value) =>
          events.add('native-add:${(value as Position).x.toStringAsFixed(1)}'),
      onReplace: (_, _, previous, value) => events.add(
        'native-replace:${(previous as Position).x.toStringAsFixed(1)}:'
        '${(value as Position).x.toStringAsFixed(1)}',
      ),
      onRemove: (_, _, value) => events.add(
        'native-remove:${(value as Position).x.toStringAsFixed(1)}',
      ),
    );
    final runtimeObserver = world.observeComponentKey(
      state,
      onAdd: (_, _, value) => events.add('runtime-add:$value'),
      onReplace: (_, _, previous, value) =>
          events.add('runtime-replace:$previous:$value'),
      onRemove: (_, _, value) => events.add('runtime-remove:$value'),
    );

    final entity = world.create([Position(1)]);
    world.add(entity, Position(2));
    world.addRuntime(entity, state, null);
    world.addRuntime(entity, state, 'ready');
    world.removeRuntime(entity, state);
    world.removeType(entity, Position);

    expect(events, [
      'native-add:1.0',
      'native-replace:1.0:2.0',
      'runtime-add:null',
      'runtime-replace:null:ready',
      'runtime-remove:ready',
      'native-remove:2.0',
    ]);
    nativeObserver.cancel();
    runtimeObserver.cancel();
    expect(
      () => world.observeComponentKey('position', onAdd: (_, _, _) {}),
      throwsArgumentError,
    );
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
