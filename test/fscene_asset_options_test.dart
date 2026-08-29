import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/render_components.dart';

void main() {
  test('portable shader raster state maps to Flutter Scene GPU state', () {
    expect(realizeSceneCullMode(SceneCullMode3d.none).name, 'none');
    expect(realizeSceneCullMode(SceneCullMode3d.frontFace).name, 'frontFace');
    expect(realizeSceneCullMode(SceneCullMode3d.backFace).name, 'backFace');
    expect(
      realizeSceneWindingOrder(SceneWindingOrder3d.clockwise).name,
      'clockwise',
    );
    expect(
      realizeSceneWindingOrder(SceneWindingOrder3d.counterClockwise).name,
      'counterClockwise',
    );
  });

  test('portable fscene streaming selects named or all lazy placeholders', () {
    final document = SceneDocument();
    for (final name in ['village', 'castle', 'eager']) {
      final node = document.createNode(name: name, root: true);
      if (name != 'eager') {
        node.instance = PrefabInstanceSpec(
          source: AssetRef('$name.fscene'),
          load: LoadPolicy.lazy,
        );
      }
    }
    final root = realizeScene(document);

    final named = selectFsceneLazySubtrees(
      root,
      names: const ['castle'],
      all: false,
    );
    expect(named.map((node) => node.name), ['castle']);

    final all = selectFsceneLazySubtrees(root, names: const [], all: true);
    expect(all.map((node) => node.name), containsAll(['village', 'castle']));
    expect(all.map((node) => node.name), isNot(contains('eager')));
  });

  test('model animation controller retains playback and command state', () {
    final root = Node()..addParsedAnimation(Animation(name: 'run'));
    final controller = SceneModelAnimationController()..bind(root);
    final run = SceneAnimation3d(
      'run',
      playing: true,
      loop: false,
      weight: .4,
      speed: -2,
    )..seek(1.25);

    controller.apply([run]);
    final clip = controller.clip('run')!;
    expect(clip.playing, isTrue);
    expect(clip.loop, isFalse);
    expect(clip.weight, .4);
    expect(clip.playbackTimeScale, -2);

    run
      ..playing = false
      ..weight = .75;
    controller.apply([run]);
    expect(clip.playing, isFalse);
    expect(clip.weight, .75);

    controller.apply(const []);
    expect(controller.clip('run'), isNull);
  });
}
