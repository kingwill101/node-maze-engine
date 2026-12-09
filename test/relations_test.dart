import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/commands.dart';
import 'package:node/engine/world.dart';

void main() {
  const targets = RelationKey<String>('targets');
  const allied = RelationKey<bool>('allied');

  test(
    'relations support typed payloads and deterministic reverse queries',
    () {
      final world = World();
      final first = world.create();
      final second = world.create();
      final third = world.create();

      expect(world.setRelation(targets, third, second, 'heal'), isNull);
      expect(world.setRelation(targets, first, second, 'attack'), isNull);
      expect(world.setRelation(targets, first, third, 'guard'), isNull);
      expect(world.setRelation(targets, first, second, 'stun'), 'attack');

      expect(world.getRelation(targets, first, second), 'stun');
      expect(world.hasRelation(targets, first, third), isTrue);
      expect(world.relationTargets(targets, first), [second, third]);
      expect(world.relationSources(targets, second), [first, third]);
      expect(
        world
            .relationEdges(targets)
            .map((edge) => (edge.source, edge.target, edge.value)),
        [
          (first, second, 'stun'),
          (first, third, 'guard'),
          (third, second, 'heal'),
        ],
      );
      expect(world.relationCount, 3);
      expect(world.relationTypeCount, 1);
      world.validateStorage();
    },
  );

  test('many-to-many traversal is cycle-safe and finds shortest paths', () {
    final world = World();
    final a = world.create();
    final b = world.create();
    final c = world.create();
    final d = world.create();
    world.setRelation(allied, a, b, true);
    world.setRelation(allied, a, c, true);
    world.setRelation(allied, b, d, true);
    world.setRelation(allied, c, d, true);
    world.setRelation(allied, d, a, true);

    expect(world.relationReachable(allied, a), [b, c, d]);
    expect(world.relationReachable(allied, a, maxDepth: 1), [b, c]);
    expect(world.relationPath(allied, a, d), [a, b, d]);
    expect(world.relationPath(allied, b, c), [b, d, a, c]);
    expect(world.relationPath(allied, a, a), [a]);
  });

  test('despawn removes incoming and outgoing edges before index reuse', () {
    final world = World();
    final source = world.create();
    final removed = world.create();
    final survivor = world.create();
    world.setRelation(targets, source, removed, 'incoming');
    world.setRelation(targets, removed, survivor, 'outgoing');

    world.destroy(removed);
    final replacement = world.create();

    expect(replacement.index, removed.index);
    expect(world.relationEdges(targets), isEmpty);
    expect(world.hasRelation(targets, source, replacement), isFalse);
    expect(world.validateStorage().entities, 3);
  });

  test(
    'snapshots restore relation graphs and independently cloned payloads',
    () {
      final world = World();
      final source = world.create();
      final target = world.create();
      const state = RelationKey<Map<String, int>>('state');
      world.setRelation(state, source, target, <String, int>{'weight': 3});
      final snapshot = world.captureSnapshot(
        cloneComponent: (key, value) => key == state
            ? Map<String, int>.of(value! as Map<String, int>)
            : value,
      );

      world.getRelation(state, source, target)!['weight'] = 9;
      world.removeRelation(state, source, target);
      world.restoreSnapshot(snapshot);
      world.getRelation(state, source, target)!['weight'] = 4;
      world.restoreSnapshot(snapshot);

      expect(world.getRelation(state, source, target), {'weight': 3});
    },
  );

  test('relation writes reject dead endpoints and observer re-entry', () {
    final world = World();
    final live = world.create();
    const dead = Entity(999);
    expect(
      () => world.setRelation(targets, live, dead, 'invalid'),
      throwsStateError,
    );
    final observer = world.observeEntities(
      onSpawn: (_, entity) {
        world.setRelation(targets, live, entity, 'new');
      },
    );
    expect(world.create, throwsStateError);
    observer.cancel();
  });

  test('commands relate reserved entities safely at the flush boundary', () {
    final world = World();
    final commands = Commands(world);
    final source = commands.spawnEntity();
    final target = commands.spawnEntity();
    source.relate(targets, target.id, 'follow');

    expect(world.entityCount, 0);
    world.flush();

    expect(world.getRelation(targets, source.id, target.id), 'follow');
    commands.entity(source.id).unrelate(targets, target.id);
    expect(world.hasRelation(targets, source.id, target.id), isTrue);
    world.flush();
    expect(world.hasRelation(targets, source.id, target.id), isFalse);
  });
}
