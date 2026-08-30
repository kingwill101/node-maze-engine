import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:node/game/components.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('portable scene archives round-trip hierarchy and script data', () {
    final source = World();
    final sourceTree = SceneTree();
    final parent = source.create([
      Transform3(1, 2, 3),
      ScriptProperties({
        'title': 'Moon gate',
        'nested': {'open': false},
      }),
      ScriptGroups(['saveable', 'door']),
      ScriptComponents({
        'health': {'current': 8, 'maximum': 10},
      }),
    ]);
    final child = source.create([
      LocalTransform(
        translation: Vector3(4, 5, 6),
        rotation: Quaternion.axisAngle(Vector3(0, 1, 0), .5),
        scale: Vector3(2, 2, 2),
      ),
      ScriptComponents({
        'loot': {'kind': 'star', 'count': 3},
      }),
    ]);
    sourceTree
      ..register('/root/gate', parent)
      ..register('/root/gate/reward', child);
    setParentInWorld(source, child, parent);

    const codec = SceneArchive();
    final snapshot = codec.capture(source, sourceTree);
    expect(jsonDecode(jsonEncode(snapshot)), snapshot);

    final destination = World();
    final destinationTree = SceneTree();
    final restored = codec.restore(
      destination,
      destinationTree,
      snapshot,
      pathPrefix: '/root/checkpoint',
    );
    final restoredParent = restored.entitiesByLocalId[1]!;
    final restoredChild = restored.entitiesByLocalId[2]!;

    expect(destinationTree.getNode('/root/checkpoint/gate'), restoredParent);
    expect(
      destinationTree.getNode('/root/checkpoint/gate/reward'),
      restoredChild,
    );
    expect(destination.get<Parent>(restoredChild).entity, restoredParent);
    expect(destination.get<Children>(restoredParent).values, [restoredChild]);
    expect(destination.get<Transform3>(restoredParent).x, 1);
    expect(
      destination.get<LocalTransform>(restoredChild).translation,
      Vector3(4, 5, 6),
    );
    expect(
      destination.get<ScriptComponents>(restoredChild).values['loot']?['kind'],
      'star',
    );
    expect(destination.get<ScriptGroups>(restoredParent).values, {
      'saveable',
      'door',
    });
  });

  test('scene restore rejects path collisions before creating entities', () {
    final world = World();
    final tree = SceneTree()..register('/root/existing', world.create());
    const snapshot = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {'id': 1, 'path': '/root/existing'},
      ],
    };

    expect(
      () => const SceneArchive().restore(world, tree, snapshot),
      throwsStateError,
    );
    expect(world.entityCount, 1);
  });

  test('scene restore validates the complete archive before mutation', () {
    final world = World();
    final tree = SceneTree();
    const snapshot = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {'id': 1, 'path': '/root/a'},
        {'id': 2, 'path': '/root/b', 'parent': 99},
      ],
    };

    expect(
      () => const SceneArchive().restore(world, tree, snapshot),
      throwsA(isA<FormatException>()),
    );
    expect(world.entityCount, 0);
    expect(tree.paths, isEmpty);
  });
}
