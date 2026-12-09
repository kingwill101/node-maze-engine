import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/game/components.dart';
import 'package:node/node_engine.dart';

void main() {
  test('archive deltas upsert and remove entities deterministically', () {
    const before = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'properties': {'value': 1},
        },
        {
          'id': 2,
          'properties': {'value': 2},
        },
      ],
    };
    const after = {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'properties': {'value': 3},
        },
        {
          'id': 3,
          'properties': {'value': 4},
        },
      ],
    };

    final delta = SceneArchiveDelta.between(before, after);
    final restoredDelta = SceneArchiveDelta.fromMap(
      jsonDecode(jsonEncode(delta.toMap())) as Map<Object?, Object?>,
    );

    expect(delta.changedEntityCount, 2);
    expect(delta.removed, {2});
    expect(restoredDelta.apply(before), after);
  });

  test('save slots retain incremental revisions and compact checkpoints', () {
    final store = SceneSaveSlotStore(
      const SceneArchive(),
      checkpointInterval: 2,
    );
    Map<String, Object?> value(int revision) => {
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'properties': {'revision': revision},
        },
      ],
    };

    expect(store.saveArchive('campaign', value(1)).incrementCount, 0);
    expect(store.saveArchive('campaign', value(2)).incrementCount, 1);
    final compacted = store.saveArchive('campaign', value(3));

    expect(compacted.revision, 3);
    expect(compacted.incrementCount, 0);
    expect(store.load('campaign'), value(3));
  });

  test('save slots export, import, migrate, and restore into a world', () {
    final source = World();
    final tree = SceneTree();
    final entity = source.create([
      Transform3(1, 2, 3),
      ScriptProperties({'chapter': 1}),
    ]);
    tree.register('/root/player', entity);
    final store = SceneSaveSlotStore(const SceneArchive());
    store.save('autosave', source, tree);
    source.get<ScriptProperties>(entity).values['chapter'] = 2;
    source.markChanged<ScriptProperties>(entity);
    store.save('autosave', source, tree);

    final encoded = jsonEncode(store.exportSlot('autosave'));
    final imported = SceneSaveSlotStore(const SceneArchive());
    final info = imported.importSlot(
      'copy',
      jsonDecode(encoded) as Map<Object?, Object?>,
    );
    final destination = World();
    final destinationTree = SceneTree();
    final restored = imported.restore(
      'copy',
      destination,
      destinationTree,
      pathPrefix: '/root/loaded',
    );

    expect(info.revision, 2);
    expect(info.incrementCount, 1);
    expect(
      destination
          .get<ScriptProperties>(restored.entities.single)
          .values['chapter'],
      2,
    );
    expect(
      destinationTree.getNode('/root/loaded/player'),
      restored.entities.single,
    );
  });

  test('import validates the entire delta chain before replacing a slot', () {
    final store = SceneSaveSlotStore(const SceneArchive())
      ..saveArchive('safe', {
        'format': SceneArchive.format,
        'version': SceneArchive.version,
        'entities': const [],
      });
    final corrupt = jsonDecode(
      jsonEncode(store.exportSlot('safe')),
    ) as Map<String, Object?>;
    corrupt['deltas'] = [
      {
        'version': SceneArchive.version + 1,
        'header': {
          'format': SceneArchive.format,
          'version': SceneArchive.version,
        },
        'upserts': const [],
        'removed': const [],
      },
    ];

    expect(
      () => store.importSlot('safe', corrupt),
      throwsA(isA<FormatException>()),
    );
    expect(store.info('safe')?.revision, 1);
  });
}
