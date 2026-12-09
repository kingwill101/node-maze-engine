import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:node/game/components.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('scene archive assets load once and instantiate repeatedly', () async {
    final source = MemoryAssetSource({
      'scenes/garden.scene.json': utf8.encode(
        jsonEncode({
          'format': SceneArchive.format,
          'version': SceneArchive.version,
          'entities': [
            {
              'id': 1,
              'path': '/root/flower',
              'transform': {'x': 2, 'y': 3, 'z': 4},
            },
          ],
        }),
      ),
    });
    final app = GameApp()
      ..addPlugin(AssetPlugin(source: source))
      ..addPlugin(const SceneArchiveAssetPlugin());
    final assets = app.context.resources.get<AssetServer>();
    final handle = assets.load<SceneArchiveAsset>('scenes/garden.scene.json');
    final asset = await assets.wait(handle);
    expect(
      () => asset.archive['version'] = 9,
      throwsUnsupportedError,
      reason: 'loaded scene data is an immutable reusable template',
    );

    final firstTree = SceneTree();
    final first = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    ).restore(app.context.world, firstTree, asset.archive);
    final secondTree = SceneTree();
    final secondWorld = World();
    final second = const SceneArchive().restore(
      secondWorld,
      secondTree,
      asset.archive,
    );

    expect(firstTree.getNode('/root/flower'), first.entities.single);
    expect(app.context.world.get<Transform3>(first.entities.single).y, 3);
    expect(secondTree.getNode('/root/flower'), second.entities.single);
    expect(secondWorld.get<Transform3>(second.entities.single).z, 4);
    await app.dispose();
  });

  test(
    'scene spawner tracks instances and preserves external children',
    () async {
      final app = GameApp()
        ..addPlugin(AssetPlugin())
        ..addPlugin(const SceneArchiveAssetPlugin());
      final asset = SceneArchiveAsset({
        'format': SceneArchive.format,
        'version': SceneArchive.version,
        'entities': [
          {'id': 1, 'path': '/root/parent'},
          {'id': 2, 'path': '/root/parent/child', 'parent': 1},
        ],
      });
      final spawner = app.context.resources.get<SceneArchiveSpawner>();
      final instance = spawner.spawn(asset, pathPrefix: '/root/zone');
      final parent = instance.entities[0];
      final child = instance.entities[1];
      final external = app.context.world.create([Parent(parent)]);
      app.context.world.add(parent, Children([child, external]));

      expect(spawner.instances.single.id, instance.id);
      expect(instance.pathPrefix, '/root/zone');
      expect(
        app.context.resources.get<SceneTree>().getNode(
          '/root/zone/parent/child',
        ),
        child,
      );

      expect(spawner.despawn(instance.id), isTrue);
      expect(app.context.world.isAlive(parent), isFalse);
      expect(app.context.world.isAlive(child), isFalse);
      expect(app.context.world.isAlive(external), isTrue);
      expect(app.context.world.has<Parent>(external), isFalse);
      expect(app.context.resources.get<SceneTree>().paths, isEmpty);
      expect(spawner.instances, isEmpty);
      expect(spawner.despawn(instance.id), isFalse);

      final shutdownInstance = spawner.spawn(
        asset,
        pathPrefix: '/root/shutdown',
      );
      await app.dispose();
      expect(
        shutdownInstance.entities.any(app.context.world.isAlive),
        isFalse,
        reason: 'resource disposal owns every remaining instance',
      );
    },
  );

  test('engine preserves a plugin-configured archive codec registry', () {
    final registry = SceneArchiveCodecRegistry();
    final resources = Resources()..insert(registry);

    final engine = EngineContext(resources: resources);

    expect(engine.resources.get<SceneArchiveCodecRegistry>(), same(registry));
  });

  test('engine preserves a plugin-configured archive migration registry', () {
    final migrations = SceneArchiveMigrationRegistry();
    final resources = Resources()..insert(migrations);

    final engine = EngineContext(resources: resources);

    expect(
      engine.resources.get<SceneArchiveMigrationRegistry>(),
      same(migrations),
    );
  });

  test('engine installs a save slot store using its archive registries', () {
    final engine = EngineContext();
    final store = engine.resources.get<SceneSaveSlotStore>();

    store.saveArchive('boot', {
      'format': SceneArchive.format,
      'version': 1,
      'entities': const [],
    });

    expect(store.load('boot')['version'], SceneArchive.version);
  });

  test(
    'scene archive assets retain older schemas until spawn migration',
    () async {
      final source = MemoryAssetSource({
        'scenes/old.node-scene': utf8.encode(
          jsonEncode({
            'format': SceneArchive.format,
            'version': 1,
            'entities': [
              {
                'id': 1,
                'properties': {'generation': 'old'},
              },
            ],
          }),
        ),
      });
      final app = GameApp()
        ..addPlugin(AssetPlugin(source: source))
        ..addPlugin(const SceneArchiveAssetPlugin());
      final assets = app.context.resources.get<AssetServer>();
      final asset = await assets.wait(
        assets.load<SceneArchiveAsset>('scenes/old.node-scene'),
      );

      expect(asset.archive['version'], 1);
      final instance = app.context.resources.get<SceneArchiveSpawner>().spawn(
        asset,
      );
      expect(
        app.context.world
            .get<ScriptProperties>(instance.entities.single)
            .values['generation'],
        'old',
      );
      await app.dispose();
    },
  );

  test('portable scene archives round-trip hierarchy and script data', () {
    final source = World();
    final sourceTree = SceneTree();
    const health = RuntimeComponentKey('lua:campaign', 'health');
    const target = RuntimeComponentKey('lua:campaign', 'target');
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
    source
      ..addRuntime(parent, health, {
        'current': 8,
        'effects': ['shielded'],
      })
      ..addRuntime(parent, target, null);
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
    expect(destination.getRuntime(restoredParent, health), {
      'current': 8,
      'effects': ['shielded'],
    });
    expect(destination.hasRuntime(restoredParent, target), isTrue);
    expect(destination.getRuntime(restoredParent, target), isNull);
    final parentRecord =
        (snapshot['entities']! as List<Object?>).first as Map<String, Object?>;
    expect(
      (parentRecord['runtime_components']! as List<Object?>).map(
        (value) => (value! as Map<String, Object?>)['name'],
      ),
      ['health', 'target'],
      reason: 'runtime components have deterministic archive ordering',
    );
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

  test('plugins round-trip native components through registered codecs', () {
    final registry = SceneArchiveCodecRegistry()
      ..register(
        PortableComponentCodec<_QuestMarker>(
          name: 'example.quest_marker',
          encoder: (component) => {
            'quest': component.quest,
            'stage': component.stage,
          },
          decoder: (data) {
            final values = data! as Map<Object?, Object?>;
            return _QuestMarker(
              values['quest']! as String,
              (values['stage']! as num).toInt(),
            );
          },
        ),
      );
    final source = World();
    source.create([const _QuestMarker('moon_gate', 3)]);
    final archive = SceneArchive(registry).capture(source, SceneTree());

    final destination = World();
    final restored = SceneArchive(registry)
        .restore(destination, SceneTree(), archive);
    final marker = destination.get<_QuestMarker>(restored.entities.single);

    expect(marker.quest, 'moon_gate');
    expect(marker.stage, 3);
    expect(
      ((archive['entities']! as List<Object?>).single
          as Map<String, Object?>)['native_components'],
      contains('example.quest_marker'),
    );
  });

  test(
    'restore can reject native data when its plugin codec is unavailable',
    () {
      const archive = {
        'format': SceneArchive.format,
        'version': SceneArchive.version,
        'entities': [
          {
            'id': 1,
            'native_components': {
              'missing.plugin': {'value': true},
            },
          },
        ],
      };
      final world = World();

      expect(
        () => const SceneArchive(
          null,
          null,
          UnknownSceneComponentPolicy.reject,
        ).restore(world, SceneTree(), archive),
        throwsA(isA<FormatException>()),
      );
      expect(world.entityCount, 0);
    },
  );

  test('unknown native components survive restore and recapture', () {
    const archive = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'native_components': {
            'missing.weather': {
              'kind': 'starfall',
              'bands': [1, 3, 5],
            },
          },
        },
      ],
    };
    final world = World();
    const codec = SceneArchive();

    final entity = codec.restore(world, SceneTree(), archive).entities.single;
    final preserved = world.get<PreservedSceneComponents>(entity);
    final recaptured = codec.capture(world, SceneTree());

    expect(preserved.values['missing.weather'], {
      'kind': 'starfall',
      'bands': [1, 3, 5],
    });
    expect(
      ((recaptured['entities']! as List).single as Map)['native_components'],
      ((archive['entities']! as List).single as Map)['native_components'],
    );
  });

  test('version one archives migrate without mutating source data', () {
    final archive = <Object?, Object?>{
      'format': SceneArchive.format,
      'version': 1,
      'entities': <Object?>[
        <Object?, Object?>{
          'id': 1,
          'properties': <Object?, Object?>{'name': 'old save'},
        },
      ],
    };

    final migrated = const SceneArchive().migrate(archive);

    expect(migrated['version'], SceneArchive.version);
    expect(archive['version'], 1);
    (migrated['entities']! as List).add({'id': 2});
    expect(archive['entities'], hasLength(1));
    final world = World();
    final restored = const SceneArchive()
        .restore(world, SceneTree(), archive)
        .entities
        .single;
    expect(world.get<ScriptProperties>(restored).values['name'], 'old save');
  });

  test('custom schema migrations run in order and validate their output', () {
    final migrations = SceneArchiveMigrationRegistry()
      ..register(1, (archive) {
        final entities = archive['entities']! as List<Object?>;
        final first = Map<String, Object?>.from(entities.single! as Map);
        first['properties'] = {'migrated': true};
        return {
          ...archive,
          'version': 2,
          'entities': [first],
        };
      });
    final codec = SceneArchive(null, migrations);
    const archive = {
      'format': SceneArchive.format,
      'version': 1,
      'entities': [
        {'id': 1},
      ],
    };

    final world = World();
    final entity = codec.restore(world, SceneTree(), archive).entities.single;

    expect(world.get<ScriptProperties>(entity).values['migrated'], true);
    expect(migrations.sourceVersions, [1]);
    expect(
      () => migrations.register(1, (archive) => archive),
      throwsStateError,
    );
  });

  test('restore validates runtime component identities before mutation', () {
    const archive = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'runtime_components': [
            {'namespace': 'lua:test', 'name': '', 'value': 1},
          ],
        },
      ],
    };
    final world = World();

    expect(
      () => const SceneArchive().restore(world, SceneTree(), archive),
      throwsA(isA<FormatException>()),
    );
    expect(world.entityCount, 0);
  });

  test('scene restore honors world-owned runtime requirements', () {
    const transform = RuntimeComponentKey('lua:scene', 'transform');
    const controller = RuntimeComponentKey('lua:scene', 'controller');
    final registry = RuntimeComponentRegistry()
      ..register(transform, defaults: {'x': 0, 'y': 0})
      ..register(
        controller,
        requires: {
          transform: {'x': 6},
        },
      );
    final world = World(runtimeComponentRegistry: registry);
    const archive = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'runtime_components': [
            {
              'namespace': 'lua:scene',
              'name': 'controller',
              'value': {'speed': 3},
            },
          ],
        },
      ],
    };

    final entity = const SceneArchive()
        .restore(world, SceneTree(), archive)
        .entities
        .single;

    expect(world.getRuntime(entity, controller), {'speed': 3});
    expect(world.getRuntime(entity, transform), {'x': 6, 'y': 0});
  });

  test('runtime requirement expansion fails before archive mutation', () {
    const controller = RuntimeComponentKey('lua:scene', 'controller');
    const missing = RuntimeComponentKey('lua:scene', 'missing');
    final registry = RuntimeComponentRegistry()
      ..register(controller, requires: {missing: const {}});
    final world = World(runtimeComponentRegistry: registry);
    const archive = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'runtime_components': [
            {'namespace': 'lua:scene', 'name': 'controller', 'value': {}},
          ],
        },
      ],
    };

    expect(
      () => const SceneArchive().restore(world, SceneTree(), archive),
      throwsStateError,
    );
    expect(world.entityCount, 0);
  });

  test(
    'observer rejection rolls back scene entities, paths, and reservations',
    () {
      final world = World();
      final tree = SceneTree();
      world.observe<Transform3>(
        onAdd: (_, _, _) => throw StateError('reject restored transform'),
      );
      const archive = {
        'format': SceneArchive.format,
        'version': SceneArchive.version,
        'entities': [
          {
            'id': 1,
            'path': '/root/rejected',
            'transform': {'x': 1, 'y': 2, 'z': 3},
          },
        ],
      };

      expect(
        () => const SceneArchive().restore(world, tree, archive),
        throwsStateError,
      );

      expect(world.entityCount, 0);
      expect(tree.paths, isEmpty);
      final next = world.create();
      expect(next.index, 1, reason: 'failed restore returns its reservation');
      world.validateStorage();
    },
  );
}

class _QuestMarker {
  const _QuestMarker(this.quest, this.stage);

  final String quest;
  final int stage;
}
