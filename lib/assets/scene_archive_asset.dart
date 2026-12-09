import 'dart:convert';

import '../engine/app.dart';
import '../engine/context.dart';
import '../engine/entity.dart';
import '../engine/hierarchy.dart';
import '../engine/plugin.dart';
import '../engine/resources.dart';
import '../engine/scene_archive.dart';
import '../engine/scene_tree.dart';
import 'assets.dart';

/// Immutable, JSON-backed portable ECS scene ready for repeated instantiation.
class SceneArchiveAsset {
  SceneArchiveAsset(Map<String, Object?> archive)
    : archive = _freezeMap(archive) {
    final archiveVersion = archive['version'];
    if (archive['format'] != SceneArchive.format ||
        archiveVersion is! num ||
        archiveVersion.toInt() != archiveVersion ||
        archiveVersion <= 0 ||
        archiveVersion > SceneArchive.version ||
        archive['entities'] is! List) {
      throw const FormatException('Unsupported Node scene archive asset');
    }
  }

  final Map<String, Object?> archive;

  static Map<String, Object?> _freezeMap(Map<String, Object?> value) =>
      Map.unmodifiable({
        for (final entry in value.entries) entry.key: _freeze(entry.value),
      });

  static Object? _freeze(Object? value) {
    if (value is Map) {
      return _freezeMap({
        for (final entry in value.entries) entry.key.toString(): entry.value,
      });
    }
    if (value is List) {
      return List.unmodifiable([for (final item in value) _freeze(item)]);
    }
    return value;
  }
}

class SceneArchiveAssetLoader implements AssetLoader<SceneArchiveAsset> {
  const SceneArchiveAssetLoader();

  @override
  bool canLoad(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.scene.json') || lower.endsWith('.node-scene');
  }

  @override
  Future<SceneArchiveAsset> load(String path, AssetLoadContext context) async {
    final decoded = jsonDecode(utf8.decode(await context.read(path)));
    if (decoded is! Map) {
      throw const FormatException('Scene archive asset root must be an object');
    }
    return SceneArchiveAsset({
      for (final entry in decoded.entries) entry.key.toString(): entry.value,
    });
  }
}

class SceneArchiveInstanceId {
  const SceneArchiveInstanceId(this.value);

  final int value;

  @override
  bool operator ==(Object other) =>
      other is SceneArchiveInstanceId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'SceneArchiveInstanceId($value)';
}

/// Stable record for one set of entities restored from a scene asset.
class SceneArchiveInstanceRecord {
  const SceneArchiveInstanceRecord({
    required this.id,
    required this.entities,
    required this.pathPrefix,
    required this.tree,
  });

  final SceneArchiveInstanceId id;
  final List<Entity> entities;
  final String? pathPrefix;
  final SceneTree tree;
}

/// Tracks reusable scene instances and owns deterministic teardown.
class SceneArchiveSpawner implements DisposableResource {
  SceneArchiveSpawner(this.context);

  final EngineContext context;
  final Map<SceneArchiveInstanceId, SceneArchiveInstanceRecord> _instances = {};
  int _nextId = 1;

  Iterable<SceneArchiveInstanceRecord> get instances {
    final values = _instances.values.toList(growable: false)
      ..sort((first, second) => first.id.value.compareTo(second.id.value));
    return values;
  }

  SceneArchiveInstanceRecord? instance(SceneArchiveInstanceId id) =>
      _instances[id];

  SceneArchiveInstanceRecord spawn(
    SceneArchiveAsset asset, {
    String? pathPrefix,
    SceneTree? tree,
  }) {
    final targetTree = tree ?? context.resources.get<SceneTree>();
    final archive = SceneArchive(
      context.resources.get<SceneArchiveCodecRegistry>(),
      context.resources.get<SceneArchiveMigrationRegistry>(),
    );
    final restored = archive.restore(
      context.world,
      targetTree,
      asset.archive,
      pathPrefix: pathPrefix,
    );
    final id = SceneArchiveInstanceId(_nextId++);
    final record = SceneArchiveInstanceRecord(
      id: id,
      entities: List.unmodifiable(restored.entities),
      pathPrefix: pathPrefix == null ? null : SceneTree.normalize(pathPrefix),
      tree: targetTree,
    );
    _instances[id] = record;
    return record;
  }

  bool despawn(SceneArchiveInstanceId id) {
    final record = _instances.remove(id);
    if (record == null) return false;
    final world = context.world;
    final tree = record.tree;
    final tracked = {for (final entity in record.entities) entity};

    // Children attached after instantiation are not owned by this instance.
    for (final (child, parent) in world.query<Parent>()) {
      if (tracked.contains(parent.entity) && !tracked.contains(child)) {
        setParentInWorld(world, child, null);
      }
    }

    final live = record.entities.where(world.isAlive).toList(growable: false);
    final depths = <Entity, int>{};
    int depth(Entity entity, Set<Entity> visiting) {
      final cached = depths[entity];
      if (cached != null) return cached;
      if (!visiting.add(entity)) {
        throw StateError(
          'Scene instance hierarchy contains a cycle at $entity',
        );
      }
      final parent = world.maybeGet<Parent>(entity)?.entity;
      final value = parent != null && tracked.contains(parent)
          ? depth(parent, visiting) + 1
          : 0;
      visiting.remove(entity);
      depths[entity] = value;
      return value;
    }

    live.sort((first, second) {
      final byDepth = depth(second, {}).compareTo(depth(first, {}));
      return byDepth != 0 ? byDepth : first.id.compareTo(second.id);
    });
    for (final entity in live) {
      final parent = world.maybeGet<Parent>(entity)?.entity;
      if (parent != null && world.isAlive(parent)) {
        setParentInWorld(world, entity, null);
      }
      tree.unregister(entity);
      world.destroy(entity);
    }
    return true;
  }

  int despawnAll() {
    final ids = _instances.keys.toList()
      ..sort((first, second) => first.value.compareTo(second.value));
    for (final id in ids) {
      despawn(id);
    }
    return ids.length;
  }

  @override
  Future<void> dispose() async {
    despawnAll();
  }
}

/// Registers portable scene archives with the typed asset server.
class SceneArchiveAssetPlugin implements GamePlugin {
  const SceneArchiveAssetPlugin();

  @override
  String get name => 'node.scene_archive_assets';

  @override
  void build(GameApp app) {
    final assets = app.context.resources.maybeGet<AssetServer>();
    if (assets == null) {
      throw StateError('SceneArchiveAssetPlugin requires AssetPlugin');
    }
    assets.registerLoader(const SceneArchiveAssetLoader());
    if (!app.context.resources.contains<SceneArchiveSpawner>()) {
      app.insertResource(SceneArchiveSpawner(app.context));
    }
  }
}
