import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/render_components.dart';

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
}
