import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test('umbrella library exposes reusable renderer and tooling contracts', () {
    const shader = SceneShaderAsset(
      bundle: 'shaders/game.shaderbundle',
      entry: 'outline',
    );
    const postEffect = ScenePostEffectSpec(id: 'outline', shader: shader);
    const environment = SceneEnvironmentAssetRequest(
      asset: 'skies/stars.ktx2',
      kind: SceneEnvironmentAssetKind.ktx2,
    );
    const capture = SceneRenderGraphRequest(
      captureImages: true,
      onlyKeys: {'scene_color'},
    );
    const memory = SceneMemorySnapshot(
      totalBytes: 128,
      categories: [SceneMemoryCategory(name: 'textures', bytes: 128, count: 1)],
    );
    const character = CharacterSpec(
      name: 'hero',
      materials: [CharacterMaterialSpec(name: 'cloth', color: '#3366ff')],
      parts: [
        CharacterPartSpec(
          name: 'body',
          parent: null,
          primitive: CharacterPrimitive.sphere,
          material: 'cloth',
          position: [0, 0, 0],
          scale: [1, 1, 1],
        ),
      ],
    );
    const pose = CharacterPose({'body': CharacterPartPose(rotationY: .5)});

    expect(postEffect.insertion, ScenePostInsertion.beforeToneMapping);
    expect(environment.maxWidth, 4096);
    expect(capture.onlyKeys, {'scene_color'});
    expect(memory.categories.single.name, 'textures');
    expect(character.validate(), isEmpty);
    expect(pose['body'].rotationY, .5);
  });

  test('umbrella library exposes plugin dependency diagnostics', () {
    final app = GameApp()..addPlugin(const _PublicFeaturePlugin());

    expect(app.pluginOrder, ['public.dependency', 'public.feature']);
    expect(app.pluginDependencies['public.feature'], {'public.dependency'});
  });
}

class _PublicDependencyPlugin implements GamePlugin {
  const _PublicDependencyPlugin();

  @override
  String get name => 'public.dependency';

  @override
  void build(GameApp app) {}
}

class _PublicFeaturePlugin implements DependentGamePlugin {
  const _PublicFeaturePlugin();

  @override
  String get name => 'public.feature';

  @override
  Iterable<GamePlugin> get dependencies => const [_PublicDependencyPlugin()];

  @override
  void build(GameApp app) {}
}
