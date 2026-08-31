import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/scene.dart';
// MaterialParameters exposes a public test constructor whose layout enum is
// not re-exported by scene.dart in flutter_scene 0.23.0.
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat_ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/entity.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/render_components.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('named render texture views are absent until target realization', () {
    expect(sceneRenderTextureView(null), isNull);
  });

  test('mesh transform uses either a matrix or decomposed fields', () {
    final mesh = SceneMesh3d(
      primitive: ScenePrimitive.box,
      width: 2,
      height: 3,
      depth: 4,
    );
    final positioned = sceneMeshNodeTransform(
      mesh: mesh,
      position: Vector3(5, 6, 7),
    );
    expect(positioned.position, isNull);
    expect(positioned.scale, isNull);
    expect(positioned.transform!.getTranslation(), Vector3(5, 6, 7));
    expect(positioned.transform!.getMaxScaleOnAxis(), 4);

    final matrix = Matrix4.translationValues(5, 6, 7);
    final transformed = sceneMeshNodeTransform(mesh: mesh, transform: matrix);
    expect(transformed.position, isNull);
    expect(transformed.scale, isNull);
    expect(transformed.transform!.getTranslation(), Vector3(5, 6, 7));
    expect(transformed.transform!.getMaxScaleOnAxis(), 4);
    expect(matrix.getMaxScaleOnAxis(), 1, reason: 'input is not mutated');

    final translatedMatrix = Matrix4.translationValues(1, 2, 3);
    final offset = sceneMeshNodeTransform(
      mesh: mesh,
      position: Vector3(4, 4, 4),
      transform: translatedMatrix,
    );
    expect(offset.position, isNull);
    expect(offset.scale, isNull);
    expect(offset.transform!.getTranslation(), Vector3(5, 6, 7));

    expect(
      () => SceneNode(
        position: transformed.position,
        transform: transformed.transform,
        scale: transformed.scale,
      ),
      returnsNormally,
      reason: 'the adapter must satisfy Flutter Scene transform exclusivity',
    );
  });

  test('portable FMAT values honor reflected scalar and aggregate types', () {
    final parameters = MaterialParameters.withLayout(
      blockName: 'MaterialParams',
      blockSizeBytes: 112,
      parameters: {
        'pulse': (type: FmatType.float_, offset: 0, sourceColor: false),
        'mode': (type: FmatType.int_, offset: 4, sourceColor: false),
        'uv': (type: FmatType.vec2, offset: 8, sourceColor: false),
        'wind': (type: FmatType.vec3, offset: 16, sourceColor: false),
        'tint': (type: FmatType.vec4, offset: 32, sourceColor: true),
        'model': (type: FmatType.mat4, offset: 48, sourceColor: false),
      },
    );
    applyPortableFmatParameters(parameters, {
      'pulse': 1.25,
      'mode': 3,
      'uv': [2, 4],
      'wind': {'x': 1, 'y': 2, 'z': 3},
      'tint': '#8040ff20',
      'model': [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 5, 6, 7, 1],
    });

    expect(parameters.getFloat('pulse'), closeTo(1.25, 1e-6));
    expect(parameters.getInt('mode'), 3);
    expect(parameters.getVec2('uv'), Vector2(2, 4));
    expect(parameters.getVec3('wind'), Vector3(1, 2, 3));
    expect(parameters.getColor('tint').a, closeTo(128 / 255, 1e-3));
    expect(parameters.getMat4('model').getTranslation(), Vector3(5, 6, 7));
    expect(
      () => applyPortableFmatParameters(parameters, {'missing': 1}),
      throwsArgumentError,
    );
    expect(
      () => applyPortableFmatParameters(parameters, {
        'wind': [1, 2],
      }),
      throwsArgumentError,
    );
  });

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

  test('portable PBR transforms cover every Flutter Scene extension slot', () {
    const slots = [
      'specular',
      'specular_color',
      'clearcoat',
      'clearcoat_roughness',
      'clearcoat_normal',
      'sheen_color',
      'sheen_roughness',
      'transmission',
      'diffuse_transmission',
      'diffuse_transmission_color',
      'thickness',
      'iridescence',
      'iridescence_thickness',
      'anisotropy',
    ];
    final spec = SceneMaterial3d(
      kind: SceneMaterialKind.physicallyBased,
      textures: {
        for (var index = 0; index < slots.length; index++)
          slots[index]: SceneTexture3d(
            asset: 'slot.png',
            texCoord: index.isEven ? 0 : 1,
            offset: Vector2(index / 100, index / 50),
            scale: Vector2(1 + index / 10, 2 + index / 10),
            rotation: index / 20,
          ),
      },
    );
    final material = PhysicallyBasedMaterial();

    FlutterSceneAdapter.applyPbrTextureTransforms(material, spec);

    final realized = [
      (material.specularTextureTransform, material.specularTextureTexCoord),
      (
        material.specularColorTextureTransform,
        material.specularColorTextureTexCoord,
      ),
      (material.clearcoatTextureTransform, material.clearcoatTextureTexCoord),
      (
        material.clearcoatRoughnessTextureTransform,
        material.clearcoatRoughnessTextureTexCoord,
      ),
      (
        material.clearcoatNormalTextureTransform,
        material.clearcoatNormalTextureTexCoord,
      ),
      (material.sheenColorTextureTransform, material.sheenColorTextureTexCoord),
      (
        material.sheenRoughnessTextureTransform,
        material.sheenRoughnessTextureTexCoord,
      ),
      (
        material.transmissionTextureTransform,
        material.transmissionTextureTexCoord,
      ),
      (
        material.diffuseTransmissionTextureTransform,
        material.diffuseTransmissionTextureTexCoord,
      ),
      (
        material.diffuseTransmissionColorTextureTransform,
        material.diffuseTransmissionColorTextureTexCoord,
      ),
      (material.thicknessTextureTransform, material.thicknessTextureTexCoord),
      (
        material.iridescenceTextureTransform,
        material.iridescenceTextureTexCoord,
      ),
      (
        material.iridescenceThicknessTextureTransform,
        material.iridescenceThicknessTextureTexCoord,
      ),
      (material.anisotropyTextureTransform, material.anisotropyTextureTexCoord),
    ];
    for (var index = 0; index < realized.length; index++) {
      expect(realized[index].$1.offset, Vector2(index / 100, index / 50));
      expect(realized[index].$1.scale, Vector2(1 + index / 10, 2 + index / 10));
      expect(realized[index].$1.rotation, index / 20);
      expect(realized[index].$2, index.isEven ? 0 : 1);
    }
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

  test('authored animation timelines interpolate and hot reload', () {
    final imported = Animation(name: 'dash');
    final root = Node(name: 'hero')..addParsedAnimation(imported);
    final controller = SceneModelAnimationController()..bind(root);
    SceneAuthoredAnimation3d authored(double end, int revision) =>
        SceneAuthoredAnimation3d(
          'dash',
          revision: revision,
          channels: [
            SceneAnimationChannel3d(
              node: '',
              property: SceneAnimationProperty3d.translation,
              times: const [0, 1],
              values: [
                const [0, 0, 0],
                [end, 0, 0],
              ],
            ),
          ],
        );
    final playback = SceneAnimation3d('dash', loop: false);

    controller.apply([playback], authored: [authored(10, 0)]);
    root.scenePrePass(.5);
    expect(root.position.x, closeTo(5, 1e-6));
    expect(root.findAnimationByName('dash')?.endTime, 1);

    playback.replay();
    controller.apply([playback], authored: [authored(20, 1)]);
    root.scenePrePass(.5);
    expect(root.position.x, closeTo(10, 1e-6));
    expect(
      root.parsedAnimations.where((item) => item.name == 'dash'),
      hasLength(1),
    );
    final authoredClip = controller.clip('dash');

    controller.apply([playback]);
    expect(root.findAnimationByName('dash'), same(imported));
    expect(controller.clip('dash'), isNotNull);
    expect(controller.clip('dash'), isNot(same(authoredClip)));
  });

  test('authored animation data rejects unsafe timelines', () {
    expect(
      () => SceneAnimationChannel3d(
        node: '',
        property: SceneAnimationProperty3d.translation,
        times: const [1, 0],
        values: const [
          [0, 0, 0],
          [1, 0, 0],
        ],
      ),
      throwsArgumentError,
    );
    expect(
      () => SceneAnimationChannel3d(
        node: '',
        property: SceneAnimationProperty3d.rotation,
        times: const [0],
        values: const [
          [0, 0, 0, 0],
        ],
      ),
      throwsArgumentError,
    );
  });

  test('model node controller resolves paths, inventories, and restores', () {
    final root = Node(name: 'Hero');
    final armature = Node(name: 'Armature');
    final leftHand = Node(name: 'Hand')..position = Vector3(1, 0, 0);
    final rightHand = Node(name: 'Hand')..position = Vector3(-1, 0, 0);
    armature
      ..add(leftHand)
      ..add(rightHand);
    root.add(armature);
    final registry = SceneModelNodeRegistry();
    const entity = Entity(42);
    final controller = SceneModelNodeController(entity, registry)..bind(root);

    expect(selectSceneModelNode(root, 'Armature/Hand'), same(leftHand));
    expect(selectSceneModelNode(root, '0/1'), same(rightHand));
    controller.apply({
      '0/1': SceneModelNodeOverride3d(
        visible: false,
        position: Vector3(3, 2, 1),
        scale: Vector3.all(2),
      ),
    });
    expect(rightHand.visible, isFalse);
    expect(rightHand.position, Vector3(3, 2, 1));
    expect(registry.nodes(entity.id), hasLength(4));
    expect(registry.find(entity.id, '0/1')?.name, 'Hand');
    expect(registry.find(entity.id, 'Hero/Armature/Hand'), isNotNull);

    controller.apply(const {});
    expect(rightHand.visible, isTrue);
    expect(rightHand.position, Vector3(-1, 0, 0));
    expect(rightHand.scale, Vector3.all(1));
  });

  test('model material variant controller reports unavailable selections', () {
    final root = Node(name: 'plain-model');
    final registry = SceneModelVariantRegistry();
    const entity = Entity(43);
    final controller = SceneModelVariantController(entity, registry)
      ..requested = 'damaged'
      ..bind(root)
      ..apply();

    expect(registry.state(entity.id)?.available, isEmpty);
    expect(registry.state(entity.id)?.selected, isNull);
    expect(registry.state(entity.id)?.error, contains('damaged'));

    controller
      ..requested = null
      ..apply()
      ..bind(null);
    expect(registry.state(entity.id), isNull);
  });
}
