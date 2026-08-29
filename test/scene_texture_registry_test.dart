import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/render_components.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('live texture slots can be replaced and removed by stable name', () {
    final registry = SceneLiveTextureRegistry();
    var revisions = 0;
    registry.addListener(() => revisions++);
    final first = ExternalTexture(width: 64, height: 64);
    final second = ExternalTexture(width: 128, height: 72);

    registry.register('camera.front', first);
    expect(registry.resolve('camera.front'), same(first));
    expect(registry.names, contains('camera.front'));

    registry.register('camera.front', second);
    expect(registry.resolve('camera.front'), same(second));
    registry.unregister('camera.front');
    expect(registry.resolve('camera.front'), isNull);
    expect(revisions, 3);

    first.dispose();
    second.dispose();
    registry.dispose();
  });

  test('portable texture slots reject ambiguous sources', () {
    expect(
      () => SceneTexture3d(asset: 'hero', liveSource: 'camera.front'),
      throwsArgumentError,
    );
    expect(
      () => SceneTexture3d(renderTarget: 'portal', liveSource: 'video.intro'),
      throwsArgumentError,
    );
  });

  test('atlas tiles calculate padded content bounds', () {
    final tile = SceneTextureAtlasTile3d(
      columns: 2,
      rows: 2,
      tileSize: 8,
      padding: 1,
      index: 3,
    );
    expect(tile.bounds.x, closeTo(.55, 1e-6));
    expect(tile.bounds.y, closeTo(.55, 1e-6));
    expect(tile.bounds.z, closeTo(.95, 1e-6));
    expect(tile.bounds.w, closeTo(.95, 1e-6));
    expect(
      () => SceneTextureAtlasTile3d(columns: 2, rows: 2, tileSize: 8, index: 4),
      throwsRangeError,
    );
  });

  test('static texture cache distinguishes sampling policy', () {
    final registry = SceneTextureRegistry();
    final smooth = ExternalTexture(width: 32, height: 32);
    final pixelated = ExternalTexture(width: 32, height: 32);
    const nearest = SceneTextureSampling3d(
      mipmaps: false,
      minFilter: SceneTextureFilter3d.nearest,
      magFilter: SceneTextureFilter3d.nearest,
      maxAnisotropy: 1,
    );

    registry.register('tiles', smooth);
    registry.register('tiles', pixelated, sampling: nearest);
    expect(registry.resolve('tiles'), same(smooth));
    expect(registry.resolve('tiles', sampling: nearest), same(pixelated));

    smooth.dispose();
    pixelated.dispose();
    registry.dispose();
  });

  test('runtime model sources can be replaced by stable name', () {
    final registry = SceneModelSourceRegistry();
    var revisions = 0;
    registry.addListener(() => revisions++);
    final first = MemoryModelSource(Uint8List.fromList([1]), key: 'first');
    final second = MemoryModelSource(Uint8List.fromList([2]), key: 'second');

    registry.register('network.hero', first);
    expect(registry.resolve('network.hero'), same(first));
    registry.register('network.hero', second);
    expect(registry.resolve('network.hero'), same(second));
    registry.unregister('network.hero');
    expect(registry.resolve('network.hero'), isNull);
    expect(revisions, 3);
    registry.dispose();
  });

  test('irradiance bakes can be replaced by stable name', () {
    final registry = SceneIrradianceBakeRegistry();
    var revisions = 0;
    registry.addListener(() => revisions++);
    IrradianceFieldBake bake(double spacing) => IrradianceFieldBake(
      origin: Vector3.zero(),
      spacing: Vector3.all(spacing),
      resolution: Vector3.all(1),
      atlasBytes: Uint8List(8),
    );

    final first = bake(1);
    final second = bake(2);
    registry.register('courtyard.day', first);
    expect(registry.resolve('courtyard.day'), same(first));
    registry.register('courtyard.day', second);
    expect(registry.resolve('courtyard.day'), same(second));
    registry.unregister('courtyard.day');
    expect(registry.resolve('courtyard.day'), isNull);
    expect(revisions, 3);
    registry.dispose();
  });
}
