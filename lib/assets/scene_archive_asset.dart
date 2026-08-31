import 'dart:convert';

import '../engine/app.dart';
import '../engine/plugin.dart';
import '../engine/scene_archive.dart';
import 'assets.dart';

/// Immutable, JSON-backed portable ECS scene ready for repeated instantiation.
class SceneArchiveAsset {
  SceneArchiveAsset(Map<String, Object?> archive)
    : archive = _freezeMap(archive) {
    if (archive['format'] != SceneArchive.format ||
        archive['version'] != SceneArchive.version ||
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
  }
}
