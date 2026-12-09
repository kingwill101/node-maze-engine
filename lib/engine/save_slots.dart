import 'entity.dart';
import 'scene_archive.dart';
import 'scene_tree.dart';
import 'world.dart';

/// Serializable entity-level difference between two current-schema archives.
class SceneArchiveDelta {
  SceneArchiveDelta._({
    required this.version,
    required Map<String, Object?> header,
    required Map<int, Map<String, Object?>> upserts,
    required Set<int> removed,
  }) : header = _freezeMap(header),
       upserts = Map.unmodifiable({
         for (final entry in upserts.entries)
           entry.key: _freezeMap(entry.value),
       }),
       removed = Set.unmodifiable(removed);

  final int version;
  final Map<String, Object?> header;
  final Map<int, Map<String, Object?>> upserts;
  final Set<int> removed;

  int get changedEntityCount => upserts.length;
  int get removedEntityCount => removed.length;
  bool get isEmpty => upserts.isEmpty && removed.isEmpty;

  factory SceneArchiveDelta.between(
    Map<Object?, Object?> previous,
    Map<Object?, Object?> next,
  ) {
    final before = _archive(previous);
    final after = _archive(next);
    final beforeVersion = _version(before);
    final afterVersion = _version(after);
    if (beforeVersion != afterVersion) {
      throw const FormatException(
        'Scene archive deltas require matching schema versions',
      );
    }
    final beforeEntities = _entities(before);
    final afterEntities = _entities(after);
    final upserts = <int, Map<String, Object?>>{};
    for (final entry in afterEntities.entries) {
      if (!_deepEquals(beforeEntities[entry.key], entry.value)) {
        upserts[entry.key] = entry.value;
      }
    }
    return SceneArchiveDelta._(
      version: afterVersion,
      header: {
        for (final entry in after.entries)
          if (entry.key != 'entities') entry.key: entry.value,
      },
      upserts: upserts,
      removed: beforeEntities.keys.toSet().difference(
        afterEntities.keys.toSet(),
      ),
    );
  }

  factory SceneArchiveDelta.fromMap(Map<Object?, Object?> value) {
    final map = _archive(value);
    final rawUpserts = map['upserts'];
    final rawRemoved = map['removed'];
    final upserts = <int, Map<String, Object?>>{};
    for (final raw in _array(rawUpserts, 'delta upserts')) {
      final record = _archive(raw as Map);
      final id = _entityId(record);
      if (upserts.putIfAbsent(id, () => record) != record) {
        throw FormatException('Duplicate delta entity id $id');
      }
    }
    final removed = <int>{};
    for (final raw in _array(rawRemoved, 'delta removals')) {
      final id = _positiveInteger(raw, 'removed entity id');
      if (!removed.add(id)) {
        throw FormatException('Duplicate removed entity id $id');
      }
      if (upserts.containsKey(id)) {
        throw FormatException('Delta both removes and upserts entity $id');
      }
    }
    final rawHeader = map['header'];
    if (rawHeader is! Map) {
      throw const FormatException('Invalid scene archive delta header');
    }
    return SceneArchiveDelta._(
      version: _positiveInteger(map['version'], 'delta version'),
      header: _archive(rawHeader),
      upserts: upserts,
      removed: removed,
    );
  }

  Map<String, Object?> apply(Map<Object?, Object?> base) {
    final source = _archive(base);
    if (_version(source) != version) {
      throw const FormatException('Scene archive delta schema mismatch');
    }
    final entities = _entities(source);
    for (final id in removed) {
      entities.remove(id);
    }
    entities.addAll(upserts);
    final ordered = entities.values.toList(growable: false)
      ..sort((a, b) => _entityId(a).compareTo(_entityId(b)));
    return _freezeMap({...header, 'entities': ordered});
  }

  Map<String, Object?> toMap() => _freezeMap({
    'version': version,
    'header': header,
    'upserts': [
      for (final entry
          in (upserts.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
        entry.value,
    ],
    'removed': removed.toList()..sort(),
  });
}

class SceneSaveSlotInfo {
  const SceneSaveSlotInfo({
    required this.name,
    required this.revision,
    required this.incrementCount,
    required this.storedEntityRecords,
  });

  final String name;
  final int revision;
  final int incrementCount;
  final int storedEntityRecords;
}

/// Backend-neutral save slots stored as periodic checkpoints plus deltas.
///
/// [exportSlot] and [importSlot] provide portable data for file, IndexedDB,
/// cloud, or platform-specific persistence adapters.
class SceneSaveSlotStore {
  SceneSaveSlotStore(this.archive, {this.checkpointInterval = 8}) {
    if (checkpointInterval <= 0) {
      throw ArgumentError.value(
        checkpointInterval,
        'checkpointInterval',
        'Must be positive',
      );
    }
  }

  final SceneArchive archive;
  final int checkpointInterval;
  final Map<String, _SceneSaveSlot> _slots = {};

  List<SceneSaveSlotInfo> get slots {
    final result = [
      for (final entry in _slots.entries) _info(entry.key, entry.value),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return List.unmodifiable(result);
  }

  SceneSaveSlotInfo? info(String name) {
    final slot = _slots[name];
    return slot == null ? null : _info(name, slot);
  }

  SceneSaveSlotInfo save(
    String name,
    World world,
    SceneTree tree, {
    Iterable<Entity>? entities,
  }) => saveArchive(name, archive.capture(world, tree, entities: entities));

  SceneSaveSlotInfo saveArchive(String name, Map<Object?, Object?> value) {
    _validateName(name);
    final current = archive.migrate(value);
    final existing = _slots[name];
    if (existing == null) {
      final slot = _SceneSaveSlot(_freezeMap(current), 1);
      _slots[name] = slot;
      return _info(name, slot);
    }
    final previous = _materialize(existing);
    final delta = SceneArchiveDelta.between(previous, current);
    existing.revision++;
    existing.deltas.add(delta);
    if (existing.deltas.length >= checkpointInterval) {
      existing
        ..checkpoint = _freezeMap(current)
        ..deltas.clear();
    }
    return _info(name, existing);
  }

  Map<String, Object?> load(String name) {
    final slot = _slots[name];
    if (slot == null) throw StateError('Save slot `$name` does not exist');
    return _materialize(slot);
  }

  SceneArchiveRestoreResult restore(
    String name,
    World world,
    SceneTree tree, {
    String? pathPrefix,
  }) => archive.restore(world, tree, load(name), pathPrefix: pathPrefix);

  bool remove(String name) => _slots.remove(name) != null;

  void clear() => _slots.clear();

  Map<String, Object?> exportSlot(String name) {
    final slot = _slots[name];
    if (slot == null) throw StateError('Save slot `$name` does not exist');
    return _freezeMap({
      'format': 'node.save-slot',
      'version': 1,
      'revision': slot.revision,
      'checkpoint': slot.checkpoint,
      'deltas': [for (final delta in slot.deltas) delta.toMap()],
    });
  }

  SceneSaveSlotInfo importSlot(String name, Map<Object?, Object?> value) {
    _validateName(name);
    final data = _archive(value);
    if (data['format'] != 'node.save-slot' || data['version'] != 1) {
      throw const FormatException('Unsupported scene save slot');
    }
    final checkpoint = data['checkpoint'];
    final rawDeltas = data['deltas'];
    if (checkpoint is! Map) {
      throw const FormatException('Invalid scene save slot');
    }
    final slot = _SceneSaveSlot(
      _freezeMap(archive.migrate(checkpoint)),
      _positiveInteger(data['revision'], 'save revision'),
    );
    slot.deltas.addAll([
      for (final raw in _array(rawDeltas, 'save deltas'))
        SceneArchiveDelta.fromMap(raw as Map<Object?, Object?>),
    ]);
    archive.migrate(_materialize(slot));
    _slots[name] = slot;
    return _info(name, slot);
  }

  static SceneSaveSlotInfo _info(String name, _SceneSaveSlot slot) =>
      SceneSaveSlotInfo(
        name: name,
        revision: slot.revision,
        incrementCount: slot.deltas.length,
        storedEntityRecords:
            _entities(slot.checkpoint).length +
            slot.deltas.fold(0, (sum, delta) => sum + delta.upserts.length),
      );

  static Map<String, Object?> _materialize(_SceneSaveSlot slot) {
    var result = slot.checkpoint;
    for (final delta in slot.deltas) {
      result = delta.apply(result);
    }
    return _freezeMap(result);
  }

  static void _validateName(String name) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'Invalid save slot name');
    }
  }
}

class _SceneSaveSlot {
  _SceneSaveSlot(this.checkpoint, this.revision);

  Map<String, Object?> checkpoint;
  int revision;
  final List<SceneArchiveDelta> deltas = [];
}

Map<String, Object?> _archive(Map<Object?, Object?> value) => {
  for (final entry in value.entries) entry.key.toString(): _copy(entry.value),
};

int _version(Map<String, Object?> archive) {
  if (archive['format'] != SceneArchive.format) {
    throw const FormatException('Invalid scene archive format');
  }
  return _positiveInteger(archive['version'], 'archive version');
}

Map<int, Map<String, Object?>> _entities(Map<String, Object?> archive) {
  final raw = archive['entities'];
  final result = <int, Map<String, Object?>>{};
  for (final item in _array(raw, 'archive entities')) {
    if (item is! Map) throw const FormatException('Invalid archive entity');
    final record = _archive(item.cast<Object?, Object?>());
    final id = _entityId(record);
    if (result.containsKey(id)) {
      throw FormatException('Duplicate archive entity id $id');
    }
    result[id] = record;
  }
  return result;
}

List<Object?> _array(Object? value, String label) {
  if (value is List) return value;
  if (value is Map) {
    final indexed = <(int, Object?)>[];
    for (final entry in value.entries) {
      final index = switch (entry.key) {
        final int value => value,
        final num value when value.toInt() == value => value.toInt(),
        final String value => int.tryParse(value),
        _ => null,
      };
      if (index == null || index <= 0) {
        throw FormatException('Invalid $label');
      }
      indexed.add((index, entry.value));
    }
    indexed.sort((a, b) => a.$1.compareTo(b.$1));
    for (var offset = 0; offset < indexed.length; offset++) {
      if (indexed[offset].$1 != offset + 1) {
        throw FormatException('Sparse $label');
      }
    }
    return [for (final entry in indexed) entry.$2];
  }
  throw FormatException('Invalid $label');
}

int _entityId(Map<String, Object?> entity) =>
    _positiveInteger(entity['id'], 'entity id');

int _positiveInteger(Object? value, String label) {
  if (value is! num || value.toInt() != value || value <= 0) {
    throw FormatException('Invalid $label');
  }
  return value.toInt();
}

Map<String, Object?> _freezeMap(Map<String, Object?> value) => Map.unmodifiable(
  {for (final entry in value.entries) entry.key: _freeze(entry.value)},
);

Object? _freeze(Object? value) {
  if (value is Map) {
    return _freezeMap({
      for (final entry in value.entries) entry.key.toString(): entry.value,
    });
  }
  if (value is List) return List.unmodifiable(value.map(_freeze));
  return value;
}

Object? _copy(Object? value) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _copy(entry.value),
    };
  }
  if (value is List) return [for (final item in value) _copy(item)];
  return value;
}

bool _deepEquals(Object? first, Object? second) {
  if (identical(first, second) || first == second) return true;
  if (first is List && second is List) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (!_deepEquals(first[index], second[index])) return false;
    }
    return true;
  }
  if (first is Map && second is Map) {
    if (first.length != second.length) return false;
    for (final entry in first.entries) {
      if (!second.containsKey(entry.key) ||
          !_deepEquals(entry.value, second[entry.key])) {
        return false;
      }
    }
    return true;
  }
  return false;
}
