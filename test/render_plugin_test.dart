import 'package:flutter_test/flutter_test.dart';
import 'package:node/audio/audio_components.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/component_binding.dart';
import 'package:node/engine/core_plugins.dart';
import 'package:node/engine/scene_archive.dart';
import 'package:node/engine/scene_tree.dart';
import 'package:node/engine/world.dart';
import 'package:node/scene/environment_assets.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/render_components.dart';
import 'package:node/scene/render_plugin.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('scene camera view matrices preserve Flutter Scene positive Z', () {
    final position = Vector3(0, 7.5, 13);
    final target = Vector3(0, .4, 0);
    final forward = (target - position)..normalize();
    final view = realizeSceneCameraViewMatrix(
      position: position,
      forward: forward,
      up: Vector3(0, 1, 0),
    );

    final targetInView = view.transform3(target.clone());
    expect(targetInView.x, closeTo(0, 1e-6));
    expect(targetInView.y, closeTo(0, 1e-6));
    expect(targetInView.z, greaterThan(0));
    expect(
      () => realizeSceneCameraViewMatrix(
        position: Vector3.zero(),
        forward: Vector3(0, 1, 0),
        up: Vector3(0, 1, 0),
      ),
      throwsArgumentError,
    );
  });

  test('core visual components are reflected and archive portable', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final entity = app.context.world.create([
      LocalTransform(translation: Vector3(1, 2, 3)),
      SceneMesh3d(
        primitive: ScenePrimitive.icosphere,
        material: 'moon',
        width: .5,
      ),
      SceneMaterial3d(
        kind: SceneMaterialKind.physicallyBased,
        color: '#ff78cf',
        emissive: 1.1,
      ),
      SceneCamera3d(active: true, fovRadians: .8),
      SceneLight3d(kind: SceneLightKind.point, color: '#7cf6dc', intensity: 4),
      SceneRenderPolicy3d(
        frustumCulled: false,
        lightChannelMask: 7,
        shadowStatic: true,
      ),
      SceneHighlight3d(color: const [.2, .4, .8, 1]),
      SceneRenderer3d(
        antiAliasing: SceneAntiAliasing.taa,
        renderScale: .75,
        filterQuality: SceneFilterQuality.high,
      ),
      SceneRenderView3d(
        target: 'moon-preview',
        targetWidth: 320,
        targetHeight: 180,
        updatePolicy: SceneRenderUpdatePolicy.manual,
        cullingPlanes: [SceneCullingPlane3d(Vector3(0, 1, 0), -2)],
      )..requestRevision = 3,
      SceneSemantics3d(
        label: 'Moon preview',
        hint: 'Opens the lunar map',
        button: true,
        sortOrder: 2.5,
        textDirection: SceneTextDirection.leftToRight,
        occlusionHiding: false,
        boundsMin: Vector3(-1, -.5, -.25),
        boundsMax: Vector3(1, .5, .25),
        actions: {SceneSemanticAction.tap, SceneSemanticAction.focusGained},
      ),
      SceneWidgetSurface3d(
        slot: 'moon-map',
        width: 640,
        height: 360,
        pixelRatio: 2,
        worldHeight: 1.5,
        updatePolicy: SceneWidgetUpdatePolicy.interval,
        updateInterval: const Duration(milliseconds: 250),
        input: SceneWidgetInput.manual,
        occlusionHiding: true,
        visible: false,
      ),
    ]);
    final bindings = app.context.resources
        .get<NativeComponentBindingRegistry>();
    expect(bindings.byName('scene_mesh')?.componentType, SceneMesh3d);
    expect(bindings.byName('scene_material')?.componentType, SceneMaterial3d);
    expect(bindings.byName('scene_camera')?.componentType, SceneCamera3d);
    expect(bindings.byName('scene_light')?.componentType, SceneLight3d);
    expect(
      bindings.byName('scene_render_policy')?.componentType,
      SceneRenderPolicy3d,
    );
    expect(bindings.byName('scene_highlight')?.componentType, SceneHighlight3d);
    expect(bindings.byName('scene_renderer')?.componentType, SceneRenderer3d);
    expect(
      bindings.byName('scene_render_view')?.componentType,
      SceneRenderView3d,
    );
    expect(bindings.byName('scene_semantics')?.componentType, SceneSemantics3d);
    expect(
      bindings.byName('scene_widget_surface')?.componentType,
      SceneWidgetSurface3d,
    );

    final archiveCodec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = archiveCodec.capture(
      app.context.world,
      SceneTree(),
      entities: [entity],
    );
    final restoredWorld = World();
    final restored = archiveCodec
        .restore(restoredWorld, SceneTree(), archive)
        .entities
        .single;

    expect(
      restoredWorld.get<SceneMesh3d>(restored).primitive,
      ScenePrimitive.icosphere,
    );
    expect(restoredWorld.get<SceneMesh3d>(restored).material, 'moon');
    expect(restoredWorld.get<SceneMaterial3d>(restored).color, '#ff78cf');
    expect(restoredWorld.get<SceneCamera3d>(restored).active, isTrue);
    expect(restoredWorld.get<SceneLight3d>(restored).intensity, 4);
    expect(
      restoredWorld.get<SceneRenderPolicy3d>(restored).lightChannelMask,
      7,
    );
    expect(restoredWorld.get<SceneHighlight3d>(restored).color, [
      .2,
      .4,
      .8,
      1,
    ]);
    expect(restoredWorld.get<SceneRenderer3d>(restored).renderScale, .75);
    final view = restoredWorld.get<SceneRenderView3d>(restored);
    expect(view.target, 'moon-preview');
    expect(view.updatePolicy, SceneRenderUpdatePolicy.manual);
    expect(view.requestRevision, 3);
    expect(view.cullingPlanes.single.normal, Vector3(0, 1, 0));
    expect(view.cullingPlanes.single.constant, -2);
    final semantics = restoredWorld.get<SceneSemantics3d>(restored);
    expect(semantics.label, 'Moon preview');
    expect(semantics.boundsMin, Vector3(-1, -.5, -.25));
    expect(semantics.actions, {
      SceneSemanticAction.tap,
      SceneSemanticAction.focusGained,
    });
    final surface = restoredWorld.get<SceneWidgetSurface3d>(restored);
    expect(surface.slot, 'moon-map');
    expect(surface.updatePolicy, SceneWidgetUpdatePolicy.interval);
    expect(surface.updateInterval, const Duration(milliseconds: 250));
    expect(surface.input, SceneWidgetInput.manual);
    expect(surface.visible, isFalse);
    await app.dispose();
  });

  test('reflected semantics preserve paired-bounds validation', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final binding = app.context.resources
        .get<NativeComponentBindingRegistry>()
        .byName('scene_semantics')!;

    expect(
      () => binding.decode({
        'label': 'Incomplete bounds',
        'bounds_min': {'x': 0, 'y': 0, 'z': 0},
      }),
      throwsArgumentError,
    );
  });

  test(
    'portable line and splat geometry round-trip without data loss',
    () async {
      final app = GameApp()..addPlugin(const SceneRenderPlugin());
      final crop = Matrix4.identity()
        ..setEntry(0, 1, .25)
        ..setTranslationRaw(2, 3, 4);
      final splatEntity = app.context.world.create([
        LocalTransform(),
        SceneSplat3d(
          asset: 'assets/scans/moon.splat',
          opacity: .7,
          scale: 1.4,
          tint: Vector4(.8, .7, 1, .9),
          shDegree: 3,
          antialiased: false,
          cropTransform: crop,
          cropMode: SceneSplatCropMode.exclude,
          visible: false,
        ),
      ]);
      final linesEntity = app.context.world.create([
        LocalTransform(),
        SceneLineSegments3d.snapshot(
          segments: [
            SceneLineSegment3d(
              Vector3(0, 0, 0),
              Vector3(1, 2, 3),
              startNormal: Vector3(0, 1, 0),
              endNormal: Vector3(1, 0, 0),
            ),
          ],
          width: .08,
          normalOffset: .02,
          visible: false,
          revision: 17,
        ),
      ]);
      final polylineEntity = app.context.world.create([
        LocalTransform(),
        ScenePolyline3d.snapshot(
          points: [Vector3.zero(), Vector3(1, 2, 0), Vector3(3, 2, 1)],
          width: .12,
          widthMode: ScenePolylineWidthMode.worldUnits,
          cap: ScenePolylineCap.round,
          dashLength: .4,
          gapLength: .2,
          dashCap: ScenePolylineCap.round,
          vertexWidths: const [.1, .2, .3],
          vertexColors: [
            Vector4(1, 0, 0, 1),
            Vector4(0, 1, 0, .8),
            Vector4(0, 0, 1, .6),
          ],
          drawStart: .15,
          drawEnd: .85,
          visible: true,
          revision: 23,
        ),
      ]);
      final codec = SceneArchive(
        app.context.resources.get<SceneArchiveCodecRegistry>(),
      );
      final archive = codec.capture(
        app.context.world,
        SceneTree(),
        entities: [splatEntity, linesEntity, polylineEntity],
      );
      final restoredWorld = World();
      codec.restore(restoredWorld, SceneTree(), archive);

      final splat = restoredWorld.query<SceneSplat3d>().single.$2;
      expect(splat.cropTransform?.storage, crop.storage);
      expect(splat.tint, Vector4(.8, .7, 1, .9));
      expect(splat.cropMode, SceneSplatCropMode.exclude);
      final lines = restoredWorld.query<SceneLineSegments3d>().single.$2;
      expect(lines.revision, 17);
      expect(lines.segments.single.end, Vector3(1, 2, 3));
      expect(lines.segments.single.startNormal, Vector3(0, 1, 0));
      final polyline = restoredWorld.query<ScenePolyline3d>().single.$2;
      expect(polyline.revision, 23);
      expect(polyline.widthMode, ScenePolylineWidthMode.worldUnits);
      expect(polyline.vertexWidths, [.1, .2, .3]);
      expect(polyline.vertexColors?[1], Vector4(0, 1, 0, .8));
      expect(polyline.drawStart, .15);
      expect(polyline.drawEnd, .85);
      await app.dispose();
    },
  );

  test('reflected polylines retain native geometry validation', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final binding = app.context.resources
        .get<NativeComponentBindingRegistry>()
        .byName('scene_polyline')!;

    expect(
      () => binding.decode({
        'points': [
          {'x': 0, 'y': 0, 'z': 0},
        ],
      }),
      throwsArgumentError,
    );
  });

  test(
    'lighting probes and reflectors round-trip live request state',
    () async {
      final app = GameApp()..addPlugin(const SceneRenderPlugin());
      final probe = SceneReflectionProbe3d(
        extents: Vector3(4, 3, 2),
        blendDistance: .75,
        priority: 12,
        weight: .8,
        faceResolution: 256,
        captureOnActivate: false,
      )..captureRevision = 5;
      final irradiance = SceneIrradianceVolume3d(
        extents: Vector3(8, 6, 4),
        resolution: Vector3(20, 10, 8),
        priority: 3,
        intensity: 1.4,
        hysteresis: .92,
        visibility: .7,
        bakeSource: 'garden.sunset',
      )..invalidationRevision = 9;
      final entity = app.context.world.create([
        LocalTransform(),
        probe,
        ScenePlanarReflector3d(
          resolutionScale: .65,
          layerMask: 0x0F,
          reflectionGroupId: 4,
          clipBias: .003,
          localNormal: Vector3(0, 0, 1),
        ),
        irradiance,
      ]);
      final codec = SceneArchive(
        app.context.resources.get<SceneArchiveCodecRegistry>(),
      );
      final archive = codec.capture(
        app.context.world,
        SceneTree(),
        entities: [entity],
      );
      final restoredWorld = World();
      final restored = codec
          .restore(restoredWorld, SceneTree(), archive)
          .entities
          .single;

      final restoredProbe = restoredWorld.get<SceneReflectionProbe3d>(restored);
      expect(restoredProbe.extents, Vector3(4, 3, 2));
      expect(restoredProbe.captureRevision, 5);
      expect(restoredProbe.captureOnActivate, isFalse);
      final reflector = restoredWorld.get<ScenePlanarReflector3d>(restored);
      expect(reflector.layerMask, 0x0F);
      expect(reflector.reflectionGroupId, 4);
      expect(reflector.localNormal, Vector3(0, 0, 1));
      final restoredIrradiance = restoredWorld.get<SceneIrradianceVolume3d>(
        restored,
      );
      expect(restoredIrradiance.resolution, Vector3(20, 10, 8));
      expect(restoredIrradiance.bakeSource, 'garden.sunset');
      expect(restoredIrradiance.invalidationRevision, 9);
      await app.dispose();
    },
  );

  test('LOD and swept geometry round-trip retained state', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final lodEntity = app.context.world.create([
      LocalTransform(),
      SceneLod3d(
        levels: const [
          SceneLodLevel3d(primitive: ScenePrimitive.icosphere, screenSize: .5),
          SceneLodLevel3d(primitive: ScenePrimitive.sphere, screenSize: .2),
          SceneLodLevel3d(primitive: ScenePrimitive.box, screenSize: .05),
        ],
        width: 2,
        height: 3,
        depth: 4,
        lodBias: 1.25,
        hysteresis: .08,
        blendRange: .04,
        visible: false,
      ),
    ]);
    final swept = SceneSweptGeometry3d(
      kind: SceneSweptGeometryKind.extrude,
      pathKind: ScenePathKind.bezier,
      points: [
        Vector3.zero(),
        Vector3(1, 0, 0),
        Vector3(1, 1, 0),
        Vector3(2, 1, 0),
      ],
      profile: [Vector2(-.2, 0), Vector2(.2, 0), Vector2(0, .4)],
      stations: 24,
      radialSegments: 8,
      caps: false,
      ribbonAlignment: SceneRibbonAlignment.path,
      up: Vector3(0, 0, 1),
    )..revision = 31;
    final sweptEntity = app.context.world.create([LocalTransform(), swept]);
    final codec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = codec.capture(
      app.context.world,
      SceneTree(),
      entities: [lodEntity, sweptEntity],
    );
    final restoredWorld = World();
    codec.restore(restoredWorld, SceneTree(), archive);

    final lod = restoredWorld.query<SceneLod3d>().single.$2;
    expect(lod.levels.map((level) => level.primitive), [
      ScenePrimitive.icosphere,
      ScenePrimitive.sphere,
      ScenePrimitive.box,
    ]);
    expect(lod.levels.map((level) => level.screenSize), [.5, .2, .05]);
    expect(lod.lodBias, 1.25);
    expect(lod.visible, isFalse);
    final restoredSwept = restoredWorld.query<SceneSweptGeometry3d>().single.$2;
    expect(restoredSwept.kind, SceneSweptGeometryKind.extrude);
    expect(restoredSwept.pathKind, ScenePathKind.bezier);
    expect(restoredSwept.profile, [
      Vector2(-.2, 0),
      Vector2(.2, 0),
      Vector2(0, .4),
    ]);
    expect(restoredSwept.ribbonAlignment, SceneRibbonAlignment.path);
    expect(restoredSwept.revision, 31);
    await app.dispose();
  });

  test('reflected LOD and swept geometry retain native invariants', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final bindings = app.context.resources
        .get<NativeComponentBindingRegistry>();
    expect(
      () => bindings.byName('scene_lod')!.decode({
        'levels': [
          {'primitive': 'sphere', 'screen_size': .2},
          {'primitive': 'box', 'screen_size': .3},
        ],
      }),
      throwsArgumentError,
    );
    expect(
      () => bindings.byName('scene_swept_geometry')!.decode({
        'kind': 'tube',
        'path_kind': 'bezier',
        'points': [
          {'x': 0, 'y': 0, 'z': 0},
          {'x': 1, 'y': 0, 'z': 0},
        ],
      }),
      throwsArgumentError,
    );
  });

  test('trail and batched geometry round-trip retained state', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final trail = SceneTrail3d(
      width: .4,
      lifetime: 1.5,
      minVertexDistance: .02,
      maxPoints: 96,
      emitting: false,
    )..clearRevision = 7;
    final trailEntity = app.context.world.create([LocalTransform(), trail]);
    final instances = SceneInstancedMesh3d(
      mesh: SceneMesh3d(
        primitive: ScenePrimitive.wedge,
        material: 'crystal',
        renderLayer: 3,
      ),
      instances: [
        SceneInstance3d(
          Matrix4.translationValues(2, 3, 4),
          color: Vector4(.1, .2, .3, .4),
          attributes: const {
            'wind': [1, 2, 3],
          },
        ),
      ],
      cullInstances: true,
      sortTransparentInstances: false,
    )..revision = 11;
    final instanceEntity = app.context.world.create([
      LocalTransform(),
      instances,
    ]);
    final billboards = SceneBillboardBatch3d(
      capacity: 12,
      facing: SceneBillboardFacing.velocityStretched,
      worldUp: Vector3(0, 0, 1),
      flipbookColumns: 4,
      flipbookRows: 2,
      flipbookBlend: true,
      velocityStretch: 1.5,
      visible: false,
      instances: [
        SceneBillboardInstance3d(
          center: Vector3(5, 6, 7),
          width: 2,
          height: 3,
          rotation: .25,
          color: Vector4(.5, .6, .7, .8),
          frame: 3.5,
          velocity: Vector3(1, 2, 3),
        ),
      ],
    )..revision = 13;
    final billboardEntity = app.context.world.create([
      LocalTransform(),
      billboards,
    ]);
    final codec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = codec.capture(
      app.context.world,
      SceneTree(),
      entities: [trailEntity, instanceEntity, billboardEntity],
    );
    final restoredWorld = World();
    codec.restore(restoredWorld, SceneTree(), archive);

    final restoredTrail = restoredWorld.query<SceneTrail3d>().single.$2;
    expect(restoredTrail.clearRevision, 7);
    expect(restoredTrail.emitting, isFalse);
    final restoredInstances = restoredWorld
        .query<SceneInstancedMesh3d>()
        .single
        .$2;
    expect(restoredInstances.mesh.primitive, ScenePrimitive.wedge);
    expect(
      restoredInstances.instances.single.transform.getTranslation(),
      Vector3(2, 3, 4),
    );
    expect(restoredInstances.instances.single.attributes['wind'], [1, 2, 3]);
    expect(restoredInstances.revision, 11);
    final restoredBillboards = restoredWorld
        .query<SceneBillboardBatch3d>()
        .single
        .$2;
    expect(restoredBillboards.capacity, 12);
    expect(restoredBillboards.facing, SceneBillboardFacing.velocityStretched);
    expect(restoredBillboards.instances.single.frame, 3.5);
    expect(restoredBillboards.revision, 13);
    await app.dispose();
  });

  test('reflected batched geometry retains capacity invariants', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final binding = app.context.resources
        .get<NativeComponentBindingRegistry>()
        .byName('scene_billboard_batch')!;
    expect(
      () => binding.decode({
        'max_instances': 1,
        'instances': [
          {
            'center': {'x': 0, 'y': 0, 'z': 0},
          },
          {
            'center': {'x': 1, 'y': 0, 'z': 0},
          },
        ],
      }),
      throwsArgumentError,
    );
  });

  test('procedural geometry round-trips every retained stream', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final mesh = SceneProceduralMesh3d(
      positions: const [0, 0, 0, 1, 0, 0, 0, 1, 0],
      normals: const [0, 0, 1, 0, 0, 1, 0, 0, 1],
      texCoords: const [0, 0, 1, 0, 0, 1],
      texCoords1: const [0, 1, 1, 1, 0, 0],
      colors: const [1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1],
      tangents: const [1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1],
      indices: const [0, 1, 2],
      topology: SceneMeshTopology.triangleStrip,
      dynamic: true,
      visible: false,
      renderLayer: 5,
      raycastable: false,
      attributes: {
        'wind': SceneVertexAttribute3d(
          components: 2,
          data: const [.1, .2, .3, .4, .5, .6],
        ),
      },
      morphTargets: [
        SceneMorphTarget3d(
          name: 'smile',
          positionDeltas: const [0, .1, 0, 0, .1, 0, 0, .1, 0],
          normalDeltas: const [0, 0, 0, 0, 0, 0, 0, 0, 0],
          tangentDeltas: const [0, 0, 0, 0, 0, 0, 0, 0, 0],
          defaultWeight: .25,
        ),
      ],
      morphWeights: const [.75],
      revision: 17,
    );
    final entity = app.context.world.create([LocalTransform(), mesh]);
    final codec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = codec.capture(
      app.context.world,
      SceneTree(),
      entities: [entity],
    );
    final restoredWorld = World();
    codec.restore(restoredWorld, SceneTree(), archive);

    final restored = restoredWorld.query<SceneProceduralMesh3d>().single.$2;
    expect(restored.positions, mesh.positions);
    expect(restored.normals, mesh.normals);
    expect(restored.texCoords1, mesh.texCoords1);
    expect(restored.colors, mesh.colors);
    expect(restored.tangents, mesh.tangents);
    expect(restored.indices, [0, 1, 2]);
    expect(restored.topology, SceneMeshTopology.triangleStrip);
    expect(restored.attributes['wind']?.data, [.1, .2, .3, .4, .5, .6]);
    expect(restored.morphTargets.single.name, 'smile');
    expect(restored.morphTargets.single.defaultWeight, .25);
    expect(restored.morphWeights, [.75]);
    expect(restored.revision, 17);
    await app.dispose();
  });

  test('reflected procedural geometry retains stream invariants', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final binding = app.context.resources
        .get<NativeComponentBindingRegistry>()
        .byName('scene_procedural_mesh')!;
    expect(
      () => binding.decode({
        'positions': [0, 0, 0, 1, 0, 0],
        'colors': [1, 1, 1, 1],
      }),
      throwsArgumentError,
    );
    expect(
      () => binding.decode({
        'positions': [0, 0, 0],
        'indices': [2],
      }),
      throwsRangeError,
    );
  });

  test('particle families round-trip advanced simulation state', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final particle = SceneParticle3d(
      maxParticles: 96,
      rate: 18,
      lifetime: 2.5,
      shape: 'cone',
      color: '#ff8833',
      size: .2,
      modules: const ['turbulence', 'rotation', 'drag'],
      lifetimeDistribution: const SceneParticleFloat3d.uniform(1.5, 3.5),
      startSpeed: const SceneParticleFloat3d.uniform(2, 5),
      startSize: SceneParticleFloat3d.curve(
        SceneParticleCurve3d(const [
          SceneParticleKeyframe3d(0, .1),
          SceneParticleKeyframe3d(1, .5),
        ]),
        scale: 2,
      ),
      startRotation: const SceneParticleFloat3d.constant(.3),
      startAngularVelocity: SceneParticleFloat3d.uniformCurve(
        SceneParticleCurve3d(const [SceneParticleKeyframe3d(0, -1)]),
        SceneParticleCurve3d(const [SceneParticleKeyframe3d(1, 1)]),
      ),
      gravity: Vector3(0, -4, 0),
      looping: false,
      duration: 4,
      fixedStep: .01,
      maxFrameTime: .1,
      seed: 42,
      prewarm: .2,
      shapeDirection: Vector3(0, 0, 1),
      shapeRadius: .4,
      shapeAngle: .7,
      shapeHalfExtents: Vector3(1, 2, 3),
      shapeSurfaceOnly: true,
      shapeHemisphere: true,
      bursts: const [
        SceneParticleBurst3d(time: .5, count: 12, interval: 1, cycles: 3),
      ],
      acceleration: Vector3(1, 2, 3),
      dragCoefficient: .4,
      sizeOverLife: const SceneParticleFloat3d.uniform(.5, 1),
      colorOverLife: const [
        SceneParticleColorStop3d(0, '#ffffff'),
        SceneParticleColorStop3d(1, '#ff000000'),
      ],
      flipbookFrames: 16,
      flipbookFramesPerSecond: 12,
      flipbookRandomStart: true,
      turbulenceStrength: 2.5,
      turbulenceFrequency: .75,
      turbulenceScroll: Vector3(0, 1, 0),
      turbulenceSeed: 99,
    );
    final spriteEntity = app.context.world.create([LocalTransform(), particle]);
    final meshEntity = app.context.world.create([
      LocalTransform(),
      SceneMeshParticle3d(
        particle: particle,
        geometries: const [
          ScenePrimitive.icosphere,
          ScenePrimitive.box,
          ScenePrimitive.wedge,
        ],
        facing: SceneMeshParticleFacing.velocityAligned,
        paused: true,
      ),
    ]);
    final codec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = codec.capture(
      app.context.world,
      SceneTree(),
      entities: [spriteEntity, meshEntity],
    );
    final restoredWorld = World();
    codec.restore(restoredWorld, SceneTree(), archive);

    final restoredParticle = restoredWorld.query<SceneParticle3d>().single.$2;
    expect(restoredParticle.lifetimeDistribution.min, 1.5);
    expect(restoredParticle.startSize.curve?.keyframes, hasLength(2));
    expect(
      restoredParticle.startAngularVelocity.kind,
      SceneParticleFloatKind3d.uniformCurve,
    );
    expect(restoredParticle.bursts.single.cycles, 3);
    expect(restoredParticle.colorOverLife.last.color, '#ff000000');
    expect(restoredParticle.turbulenceScroll, Vector3(0, 1, 0));
    final restoredMesh = restoredWorld.query<SceneMeshParticle3d>().single.$2;
    expect(restoredMesh.geometries, [
      ScenePrimitive.icosphere,
      ScenePrimitive.box,
      ScenePrimitive.wedge,
    ]);
    expect(restoredMesh.facing, SceneMeshParticleFacing.velocityAligned);
    expect(restoredMesh.paused, isTrue);
    expect(restoredMesh.particle.flipbookFrames, 16);
    await app.dispose();
  });

  test('reflected particles retain native timing and geometry invariants', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final bindings = app.context.resources
        .get<NativeComponentBindingRegistry>();
    expect(
      () => bindings.byName('scene_particle')!.decode({
        'fixed_step': .2,
        'max_frame_time': .1,
      }),
      throwsArgumentError,
    );
    expect(
      () => bindings.byName('scene_mesh_particle')!.decode({
        'geometries': <Object?>[],
      }),
      throwsArgumentError,
    );
  });

  test('scene assets round-trip streaming animation and node state', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final asset = SceneAsset3d(
      'assets/levels/forest.fscene',
      kind: SceneAssetKind3d.fscene,
      assetPackage: 'adventure_pack',
      applyStage: true,
      streamAllLazySubtrees: false,
      lazySubtrees: const ['north_chunk', 'boss_room'],
      modelSource: 'assets/models/forest.glb',
      subtree: 'village',
      materialVariant: 'moonlit',
      animation: 'idle',
      autoPlay: false,
      renderLayer: 6,
      raycastable: false,
      animations: [
        SceneAnimation3d(
          'walk',
          playing: false,
          loop: false,
          weight: .7,
          speed: 1.5,
          seekTime: 2.25,
          seekRevision: 4,
        ),
      ],
      authoredAnimations: [
        SceneAuthoredAnimation3d(
          'emote',
          revision: 3,
          channels: [
            SceneAnimationChannel3d(
              node: 'Face',
              property: SceneAnimationProperty3d.weights,
              times: const [0, .5],
              values: const [
                [0, 0],
                [1, .5],
              ],
            ),
            SceneAnimationChannel3d(
              node: '',
              property: SceneAnimationProperty3d.rotation,
              times: const [0, 1],
              values: const [
                [0, 0, 0, 1],
                [0, .382683, 0, .92388],
              ],
            ),
          ],
        ),
      ],
      nodeOverrides: {
        'Hero/Hand.R': SceneModelNodeOverride3d(
          visible: false,
          position: Vector3(1, 2, 3),
          rotation: Quaternion(0, .382683, 0, .92388),
          scale: Vector3.all(1.2),
          morphWeights: const [.25, .75],
        ),
      },
    );
    final entity = app.context.world.create([LocalTransform(), asset]);
    final codec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = codec.capture(
      app.context.world,
      SceneTree(),
      entities: [entity],
    );
    final restoredWorld = World();
    codec.restore(restoredWorld, SceneTree(), archive);

    final restored = restoredWorld.query<SceneAsset3d>().single.$2;
    expect(restored.kind, SceneAssetKind3d.fscene);
    expect(restored.lazySubtrees, ['north_chunk', 'boss_room']);
    expect(restored.modelSource, 'assets/models/forest.glb');
    expect(restored.materialVariant, 'moonlit');
    expect(restored.animations.single.seekRevision, 4);
    expect(restored.animations.single.seekTime, 2.25);
    expect(restored.authoredAnimations.single.revision, 3);
    expect(
      restored.authoredAnimations.single.channels.first.property,
      SceneAnimationProperty3d.weights,
    );
    expect(restored.authoredAnimations.single.channels.first.values.last, [
      1,
      .5,
    ]);
    final override = restored.nodeOverrides['Hero/Hand.R']!;
    expect(override.visible, isFalse);
    expect(override.position, Vector3(1, 2, 3));
    expect(override.morphWeights, [.25, .75]);
    await app.dispose();
  });

  test('reflected scene assets retain authored animation invariants', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final binding = app.context.resources
        .get<NativeComponentBindingRegistry>()
        .byName('scene_asset')!;
    expect(
      () => binding.decode({
        'path': 'assets/hero.glb',
        'authored_animations': [
          {
            'name': 'broken',
            'channels': [
              {
                'property': 'translation',
                'keys': [
                  {
                    'time': 1,
                    'value': [0, 0, 0],
                  },
                  {
                    'time': .5,
                    'value': [1, 0, 0],
                  },
                ],
              },
            ],
          },
        ],
      }),
      throwsArgumentError,
    );
  });

  test(
    'environment graph round-trips its complete reflected encoding',
    () async {
      final app = GameApp()..addPlugin(const SceneRenderPlugin());
      final autoExposure = SceneAutoExposureSettings3d(
        enabled: true,
        strength: .7,
        compensation: .4,
        minEv: -6,
        maxEv: 8,
        speedUp: 4,
        speedDown: 2,
      )..resetRevision = 5;
      final sky = SceneSkySettings3d(
        kind: SceneSkyKind.physical,
        zenithColor: '#112244',
        horizonColor: '#ffaa88',
        groundColor: '#221100',
        sunDirection: Vector3(.2, .8, .4),
        sunColor: '#ffeeaa',
        sunSharpness: 350,
        sunAngularRadius: .02,
        rayleighCoefficient: 3,
        rayleighColor: '#5577aa',
        mieCoefficient: .01,
        mieEccentricity: .85,
        mieColor: '#ccddee',
        turbidity: 7,
        energy: 1.4,
        visible: false,
        lightEnvironment: false,
        refresh: SceneSkyRefresh.interval,
        refreshInterval: const Duration(milliseconds: 750),
        faceResolution: 256,
        equirectWidth: 1024,
        sunLight: false,
        sunCastsShadows: false,
        sunIntensityScale: 1.3,
        sunPriority: 4,
        shadowSoftness: .12,
        shadowMaxDistance: 220,
        shadowCascadeCount: 3,
        shadowMapResolution: 2048,
        contactShadows: true,
        contactShadowDistance: .6,
      )..invalidationRevision = 9;
      final environment = SceneEnvironment3d(
        environmentAsset: 'assets/skies/dusk.ktx2',
        skyAsset: 'assets/skies/fallback.hdr',
        environmentAssetKind: SceneEnvironmentAssetKind.ktx2,
        environmentMaxWidth: 2048,
        environmentDiffuseShAsset: 'assets/skies/dusk.sh.json',
        environmentShowSkybox: false,
        environmentSkyBlur: .35,
        environmentRotationY: 1.2,
        fog: true,
        ambientOcclusion: true,
        globalIllumination: true,
        screenSpaceReflections: true,
        godRays: true,
        depthOfField: true,
        autoExposure: true,
        temporalAntiAliasing: true,
        exposure: 1.3,
        environmentIntensity: 1.7,
        bloom: true,
        bloomIntensity: .8,
        lensFlare: true,
        vignette: true,
        chromaticAberration: true,
        filmGrain: true,
        toneMapping: SceneToneMapping.agx,
        agxWhite: 12,
        agxContrast: 1.1,
        colorGrading: true,
        colorGradingLutAsset: 'assets/luts/dusk.cube',
        colorGradingLutBlend: .6,
        brightness: 1.1,
        contrast: 1.2,
        saturation: .9,
        temperature: .2,
        colorTint: -.1,
        lift: Vector3(.1, .2, .3),
        gamma: Vector3(.9, 1, 1.1),
        gain: Vector3(1.2, 1.1, 1),
        bloomThreshold: .7,
        bloomScatter: .8,
        lensFlareIntensity: 1.4,
        lensFlareGhostCount: 6,
        lensFlareGhostSpacing: .4,
        lensFlareHaloRadius: .5,
        lensFlareHaloIntensity: 1.2,
        lensFlareChromaticAberration: .01,
        vignetteIntensity: .6,
        vignetteRadius: .7,
        vignetteSmoothness: .4,
        chromaticAberrationIntensity: .3,
        filmGrainIntensity: .2,
        taaJitterSequenceLength: 16,
        taaJitterScale: .5,
        taaMinimumCurrentWeight: .2,
        taaVarianceGamma: 1.4,
        taaSharpness: .25,
        taaObjectMotion: true,
        taaSkinnedMotion: true,
        highlightThickness: 4,
        fogSettings: SceneFogSettings3d(
          enabled: true,
          mode: SceneFogMode.exponentialSquared,
          color: Vector3(.2, .3, .4),
          skyColorInfluence: .5,
          density: .04,
          start: 2,
          end: 150,
          maxOpacity: .8,
          cutoffDistance: 300,
          height: 5,
          heightFalloff: .2,
          sunInScatter: .6,
          sunInScatterExponent: 12,
        ),
        ambientOcclusionSettings: SceneAmbientOcclusionSettings3d(
          enabled: true,
          method: SceneAoMethod.groundTruth,
          radius: .5,
          intensity: 1.4,
          power: 2,
          detail: .7,
          bias: .05,
          horizonAngle: .1,
          directLightAffect: .2,
          multiBounce: .3,
          sampleCount: 24,
          sliceCount: 4,
          stepsPerSlice: 5,
          indirectLight: .4,
          visibilityBitmask: true,
          thickness: .7,
          thicknessHeuristic: .006,
          bentNormals: true,
          halfResolution: false,
          depthMipChain: true,
          specularMode: SceneSpecularAoMode.bentCone,
        ),
        screenSpaceReflectionsSettings: SceneScreenSpaceReflectionsSettings3d(
          enabled: true,
          intensity: 1.3,
          maxDistance: 40,
          thickness: .6,
          stride: 6,
          maxSteps: 120,
          blur: .4,
          distanceFadeStart: 10,
          resolutionScale: .75,
          debugView: SceneSsrDebugView.confidence,
        ),
        globalIlluminationSettings: SceneGlobalIlluminationSettings3d(
          enabled: true,
          volumeMode: SceneGiVolumeMode.component,
          resolution: Vector3(20, 10, 20),
          extents: Vector3(30, 15, 30),
          intensity: 1.5,
          hysteresis: .9,
          shadowBias: .2,
          visibility: .8,
          visibilityBias: .06,
          probeUpdateBudget: 32,
          injectionResolution: SceneGiInjectionResolution.quarter,
          fireflyClamp: 6,
          emissiveBoost: 2,
          updateWhenIdleOnly: true,
          bakeOnly: true,
        ),
        godRaysSettings: SceneGodRaysSettings3d(
          enabled: true,
          intensity: 1.5,
          density: .6,
          anisotropy: .8,
          stepCount: 32,
          maxDistance: 250,
          jitter: .8,
          color: Vector3(1, .8, .6),
        ),
        depthOfFieldSettings: SceneDepthOfFieldSettings3d(
          enabled: true,
          focusDistance: 8,
          fStop: 1.8,
          focalLength: .05,
          sensorHeight: .035,
          blurScale: 1.2,
          maxForegroundBlur: 20,
          maxBackgroundBlur: 40,
          bladeCount: 7,
          bladeRotation: .2,
          bladeCurvature: .5,
          quality: SceneDofQuality.high,
        ),
        autoExposureSettings: autoExposure,
        skySettings: sky,
      );
      final entity = app.context.world.create([LocalTransform(), environment]);
      final binding = app.context.resources
          .get<NativeComponentBindingRegistry>()
          .byName('scene_environment')!;
      final expected = binding.encode(environment);
      final archive = SceneArchive(
        app.context.resources.get<SceneArchiveCodecRegistry>(),
      ).capture(app.context.world, SceneTree(), entities: [entity]);
      final restoredWorld = World();
      SceneArchive(app.context.resources.get<SceneArchiveCodecRegistry>())
          .restore(restoredWorld, SceneTree(), archive);
      final restored = restoredWorld.query<SceneEnvironment3d>().single.$2;

      expect(binding.encode(restored), expected);
      expect(restored.autoExposureSettings.resetRevision, 5);
      expect(restored.skySettings.invalidationRevision, 9);
      await app.dispose();
    },
  );

  test('render-policy-only entities survive render extraction', () async {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final entity = app.context.world.create([
      SceneRenderPolicy3d(frustumCulled: false),
    ]);

    app.update(0);

    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == entity);
    expect(extracted.renderPolicy?.frustumCulled, isFalse);
    await app.dispose();
  });

  test('render sub-app isolates extracted scene from gameplay resources', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    final entity = app.context.world.create([
      LocalTransform(translation: Vector3(1, 2, 3)),
      SceneMesh3d(primitive: ScenePrimitive.icosphere),
    ]);

    app.update(0);

    final scene = SceneRenderPlugin.sceneOf(app);
    expect(app.context.resources.contains<ExtractedScene>(), isFalse);
    expect(app.subApp('render').context.world.entityCount, 0);
    expect(scene.entities.single.entity, entity);
    expect(scene.entities.single.transform.getTranslation(), Vector3(1, 2, 3));
    expect(
      scene.revision,
      2,
      reason: 'startup extraction precedes the first frame extraction',
    );
  });

  test('render sub-app supports a custom app name', () {
    final app = GameApp()
      ..addPlugin(const SceneRenderPlugin(subAppName: 'viewport'));
    app.context.world.create([SceneLight3d(kind: SceneLightKind.point)]);
    app.update(0);

    expect(
      SceneRenderPlugin.sceneOf(app, subAppName: 'viewport').entities,
      hasLength(1),
    );
  });

  test('portable particle settings reject invalid native configurations', () {
    expect(() => SceneParticle3d(maxParticles: 0), throwsArgumentError);
    expect(
      () => SceneParticle3d(fixedStep: .2, maxFrameTime: .1),
      throwsArgumentError,
    );
    expect(() => SceneParticle3d(flipbookFrames: 0), throwsArgumentError);
  });

  test('root renderer settings reject invalid render scales', () {
    expect(() => SceneRenderer3d(renderScale: 0), throwsArgumentError);
    expect(() => SceneRenderer3d(renderScale: double.nan), throwsArgumentError);
  });

  test('orthographic projection maps world spans and depth correctly', () {
    final projection = OrthographicProjection3d(height: 10, near: 1, far: 101);
    final matrix = projection.getProjectionMatrix(2);
    expect(matrix.entry(0, 0), closeTo(.1, 1e-7));
    expect(matrix.entry(1, 1), closeTo(.2, 1e-7));
    expect(matrix.entry(2, 2), closeTo(.01, 1e-7));
    expect(matrix.entry(2, 3), closeTo(-.01, 1e-7));
    final near = matrix.transform(Vector4(10, 5, 1, 1));
    final far = matrix.transform(Vector4(-10, -5, 101, 1));
    expect(near.x, closeTo(1, 1e-6));
    expect(near.y, closeTo(1, 1e-6));
    expect(near.z, closeTo(0, 1e-6));
    expect(far.x, closeTo(-1, 1e-6));
    expect(far.y, closeTo(-1, 1e-6));
    expect(far.z, closeTo(1, 1e-6));
  });

  test('physical camera exposure validates photographic inputs', () {
    expect(
      physicalCameraExposure3d(aperture: 16, shutterSpeed: 1 / 125, iso: 100),
      greaterThan(0),
    );
    expect(
      () => physicalCameraExposure3d(aperture: 0, shutterSpeed: 1, iso: 100),
      throwsArgumentError,
    );
  });

  test('procedural meshes reject mismatched vertex streams', () {
    expect(
      () => SceneProceduralMesh3d(
        positions: const [0, 0, 0, 1, 0, 0],
        colors: const [1, 1, 1, 1],
      ),
      throwsArgumentError,
    );
    expect(
      () =>
          SceneProceduralMesh3d(positions: const [0, 0, 0], indices: const [2]),
      throwsRangeError,
    );
  });

  test(
    'scene plugin extracts an immutable backend-neutral render snapshot',
    () {
      final app = GameApp()..addPlugin(const SceneRenderPlugin());
      final camera = app.context.world.create([
        LocalTransform(translation: Vector3(1, 2, 3)),
        SceneCamera3d(active: true, fovRadians: .9),
        SceneEnvironment3d(
          environmentAsset: 'assets/sky/studio.hdr',
          environmentAssetKind: SceneEnvironmentAssetKind.equirectangular,
          environmentMaxWidth: 2048,
          environmentShowSkybox: false,
          environmentSkyBlur: .4,
          environmentRotationY: 1.2,
          colorGradingLutAsset: 'assets/luts/studio.cube',
          colorGradingLutBlend: .4,
          fog: true,
          temporalAntiAliasing: true,
        ),
      ]);
      final actor = app.context.world.create([
        LocalTransform(translation: Vector3(4, 5, 6)),
        SceneMesh3d(
          primitive: ScenePrimitive.capsule,
          height: 2,
          renderLayer: 8,
          raycastable: false,
        ),
        SceneProceduralMesh3d(
          positions: const [0, 0, 0, 1, 0, 0, 0, 1, 0],
          indices: const [0, 1, 2],
          dynamic: true,
          attributes: {
            'seed': SceneVertexAttribute3d(
              components: 1,
              data: const [.2, .3, .4],
            ),
          },
          revision: 3,
        ),
        SceneMaterial3d(
          color: '#44ccff',
          metallic: .8,
          emissive: 2,
          emissiveColor: '#ff8800',
          clearcoat: .7,
          specularColor: '#88ccff',
          clearcoatNormalScale: Vector2(.4, .6),
          transmission: .25,
          diffuseTransmissionColor: '#ffeecc',
          lightmapIntensity: 1.5,
          lightmapRgbm: true,
          doubleSided: true,
          depthBias: .015,
          textures: {
            'base_color': SceneTexture3d(
              asset: 'assets/textures/test.png',
              texCoord: 1,
              offset: Vector2(.2, .3),
              scale: Vector2(2, 2),
              sampling: const SceneTextureSampling3d(
                mipmaps: false,
                maxAnisotropy: 1,
                addressMode: SceneTextureAddressMode3d.clampToEdge,
              ),
              atlas: SceneTextureAtlasTile3d(
                columns: 4,
                rows: 2,
                tileSize: 16,
                index: 6,
                padding: 1,
              ),
            ),
            'emissive': SceneTexture3d(liveSource: 'video.intro'),
          },
          parameters: {
            'pulse': 1.5,
            'wind': [1, 2, 3],
          },
        ),
        SceneLight3d(
          kind: SceneLightKind.directional,
          intensity: 3,
          localDirection: Vector3(0, -1, .25),
          priority: 7,
          channelMask: 3,
          shadowCasterChannelMask: 1,
          castShadows: true,
          cacheStaticShadows: false,
          shadowCascadeCount: 3,
          shadowFilter: SceneDirectionalShadowFilter.pcss,
          shadowCasterFaces: SceneShadowCasterFaces.back,
          contactShadows: true,
        ),
        SceneParticle3d(rate: 20, modules: ['gravity', 'trails']),
        SceneMeshParticle3d(
          particle: SceneParticle3d(maxParticles: 32, rate: 4),
          geometries: const [ScenePrimitive.box, ScenePrimitive.wedge],
          facing: SceneMeshParticleFacing.velocityAligned,
          paused: true,
        ),
        SceneTrail3d(width: .3, lifetime: 2, maxPoints: 64),
        SceneInstancedMesh3d(
          mesh: SceneMesh3d(primitive: ScenePrimitive.icosphere),
          instances: [SceneInstance3d(Matrix4.translationValues(2, 0, 1))],
        )..revision = 7,
        SceneLod3d(
          levels: const [
            SceneLodLevel3d(
              primitive: ScenePrimitive.icosphere,
              screenSize: .3,
            ),
            SceneLodLevel3d(primitive: ScenePrimitive.box, screenSize: 0),
          ],
          blendRange: .1,
        ),
        SceneBillboardBatch3d(
          capacity: 8,
          facing: SceneBillboardFacing.axisLocked,
          instances: [
            SceneBillboardInstance3d(center: Vector3(1, 2, 3), frame: 2),
          ],
        ),
        SceneSweptGeometry3d(
          kind: SceneSweptGeometryKind.ribbon,
          pathKind: ScenePathKind.bezier,
          points: [
            Vector3(0, 0, 0),
            Vector3(1, 1, 0),
            Vector3(2, 1, 0),
            Vector3(3, 0, 0),
          ],
          width: .4,
        ),
        AudioSource3d(
          asset: 'assets/audio/steps.ogg',
          playback: AudioPlayback.playing,
          looping: true,
          rolloff: AudioRolloff3d.linear,
        ),
        SceneEnvironmentVolume3d(
          settings: SceneEnvironment3d(fog: true, exposure: 1.4),
          shape: SceneVolumeShape.sphere,
          radius: 8,
        ),
        SceneReflectionProbe3d(extents: Vector3(4, 3, 2), faceResolution: 256)
          ..captureRevision = 2,
        ScenePlanarReflector3d(resolutionScale: .75, reflectionGroupId: 3),
        SceneIrradianceVolume3d(resolution: Vector3(8, 4, 8), intensity: 1.5)
          ..invalidationRevision = 4,
        SceneAsset3d(
          'assets/levels/forest.fscene',
          kind: SceneAssetKind3d.fscene,
          assetPackage: 'adventure_pack',
          applyStage: true,
          streamAllLazySubtrees: true,
          lazySubtrees: ['north_chunk'],
          authoredAnimations: [
            SceneAuthoredAnimation3d(
              'float',
              revision: 2,
              channels: [
                SceneAnimationChannel3d(
                  node: '',
                  property: SceneAnimationProperty3d.translation,
                  times: const [0, 1],
                  values: const [
                    [0, 0, 0],
                    [0, 1, 0],
                  ],
                ),
              ],
            ),
          ],
          nodeOverrides: {
            'Rig/Face': SceneModelNodeOverride3d(
              visible: false,
              position: Vector3(1, 2, 3),
              morphWeights: const [.8, .2],
            ),
          },
        ),
        SceneRenderPolicy3d(
          frustumCulled: false,
          lightChannelMask: 3,
          shadowStatic: true,
        ),
      ]);

      app.update(1 / 60);

      final scene = SceneRenderPlugin.sceneOf(app);
      expect(scene.activeCamera, camera);
      expect(
        scene.revision,
        2,
        reason: 'startup extraction precedes the first frame extraction',
      );
      expect(scene.entities, hasLength(2));
      final extractedCamera = scene.entities.singleWhere(
        (item) => item.entity == camera,
      );
      expect(
        extractedCamera.environment?.environmentAsset,
        'assets/sky/studio.hdr',
      );
      expect(
        extractedCamera.environment?.environmentAssetKind,
        SceneEnvironmentAssetKind.equirectangular,
      );
      expect(extractedCamera.environment?.environmentMaxWidth, 2048);
      expect(extractedCamera.environment?.environmentShowSkybox, isFalse);
      expect(extractedCamera.environment?.environmentSkyBlur, .4);
      expect(extractedCamera.environment?.environmentRotationY, 1.2);
      expect(
        extractedCamera.environment?.colorGradingLutAsset,
        'assets/luts/studio.cube',
      );
      expect(extractedCamera.environment?.colorGradingLutBlend, .4);
      final extracted = scene.entities.singleWhere(
        (item) => item.entity == actor,
      );
      expect(extracted.transform.getTranslation(), Vector3(4, 5, 6));
      expect(extracted.mesh?.primitive, ScenePrimitive.capsule);
      expect(extracted.mesh?.renderLayer, 8);
      expect(extracted.mesh?.raycastable, isFalse);
      expect(extracted.proceduralMesh?.dynamic, isTrue);
      expect(extracted.proceduralMesh?.indices, [0, 1, 2]);
      expect(extracted.proceduralMesh?.attributes['seed']?.data, [.2, .3, .4]);
      expect(extracted.material?.metallic, .8);
      expect(extracted.material?.emissive, 2);
      expect(extracted.material?.emissiveColor, '#ff8800');
      expect(extracted.material?.clearcoat, .7);
      expect(extracted.material?.specularColor, '#88ccff');
      expect(extracted.material?.clearcoatNormalScale, Vector2(.4, .6));
      expect(extracted.material?.transmission, .25);
      expect(extracted.material?.diffuseTransmissionColor, '#ffeecc');
      expect(extracted.material?.lightmapIntensity, 1.5);
      expect(extracted.material?.lightmapRgbm, isTrue);
      expect(extracted.material?.doubleSided, isTrue);
      expect(extracted.material?.depthBias, .015);
      expect(extracted.material?.textures['base_color']?.texCoord, 1);
      expect(
        extracted.material?.textures['base_color']?.sampling.mipmaps,
        isFalse,
      );
      expect(extracted.material?.textures['base_color']?.atlas?.index, 6);
      expect(
        extracted.material?.textures['emissive']?.liveSource,
        'video.intro',
      );
      expect(
        extracted.material?.textures['base_color']?.offset,
        Vector2(.2, .3),
      );
      expect(extracted.material?.parameters['pulse'], 1.5);
      expect(extracted.material?.parameters['wind'], [1, 2, 3]);
      expect(extracted.light?.intensity, 3);
      expect(extracted.light?.localDirection, Vector3(0, -1, .25));
      expect(extracted.light?.priority, 7);
      expect(extracted.light?.channelMask, 3);
      expect(extracted.light?.shadowCasterChannelMask, 1);
      expect(extracted.light?.cacheStaticShadows, isFalse);
      expect(extracted.light?.shadowCascadeCount, 3);
      expect(extracted.light?.shadowFilter, SceneDirectionalShadowFilter.pcss);
      expect(extracted.light?.shadowCasterFaces, SceneShadowCasterFaces.back);
      expect(extracted.light?.contactShadows, isTrue);
      expect(extracted.particle?.modules, ['gravity', 'trails']);
      expect(extracted.meshParticle?.geometries, [
        ScenePrimitive.box,
        ScenePrimitive.wedge,
      ]);
      expect(extracted.meshParticle?.paused, isTrue);
      expect(extracted.trail?.width, .3);
      expect(extracted.trail?.maxPoints, 64);
      expect(extracted.instancedMesh?.mesh.primitive, ScenePrimitive.icosphere);
      expect(extracted.instancedMesh?.revision, 7);
      expect(extracted.lod?.levels, hasLength(2));
      expect(extracted.lod?.blendRange, .1);
      expect(extracted.billboards?.facing, SceneBillboardFacing.axisLocked);
      expect(extracted.billboards?.instances.single.frame, 2);
      expect(extracted.sweptGeometry?.pathKind, ScenePathKind.bezier);
      expect(extracted.sweptGeometry?.width, .4);
      expect(extracted.audioSource?.asset, 'assets/audio/steps.ogg');
      expect(extracted.audioSource?.playback, AudioPlayback.playing);
      expect(extracted.audioSource?.rolloff, AudioRolloff3d.linear);
      expect(extracted.environmentVolume?.shape, SceneVolumeShape.sphere);
      expect(extracted.environmentVolume?.settings.exposure, 1.4);
      expect(extracted.reflectionProbe?.faceResolution, 256);
      expect(extracted.reflectionProbe?.captureRevision, 2);
      expect(extracted.planarReflector?.reflectionGroupId, 3);
      expect(extracted.irradianceVolume?.resolution, Vector3(8, 4, 8));
      expect(extracted.irradianceVolume?.invalidationRevision, 4);
      expect(extracted.asset?.kind, SceneAssetKind3d.fscene);
      expect(extracted.asset?.assetPackage, 'adventure_pack');
      expect(extracted.asset?.applyStage, isTrue);
      expect(extracted.asset?.streamAllLazySubtrees, isTrue);
      expect(extracted.asset?.lazySubtrees, ['north_chunk']);
      expect(extracted.asset?.authoredAnimations.single.name, 'float');
      expect(extracted.asset?.authoredAnimations.single.revision, 2);
      expect(
        extracted.asset?.authoredAnimations.single.channels.single.values.last,
        [0, 1, 0],
      );
      expect(extracted.asset?.nodeOverrides['Rig/Face']?.visible, isFalse);
      expect(
        extracted.asset?.nodeOverrides['Rig/Face']?.position,
        Vector3(1, 2, 3),
      );
      expect(extracted.asset?.nodeOverrides['Rig/Face']?.morphWeights, [
        .8,
        .2,
      ]);
      expect(extracted.renderPolicy?.frustumCulled, isFalse);
      expect(extracted.renderPolicy?.lightChannelMask, 3);
      expect(extracted.renderPolicy?.shadowStatic, isTrue);

      app.context.world.get<SceneMesh3d>(actor).height = 99;
      app.context.world
          .get<SceneMaterial3d>(actor)
          .clearcoatNormalScale
          .setValues(9, 9);
      (app.context.world.get<SceneMaterial3d>(actor).parameters['wind']
              as List)[0] =
          99;
      app.context.world.get<SceneParticle3d>(actor).modules.add('noise');
      app.context.world
          .get<SceneReflectionProbe3d>(actor)
          .extents
          .setValues(99, 99, 99);
      expect(extracted.mesh?.height, 2);
      expect(extracted.material?.clearcoatNormalScale, Vector2(.4, .6));
      expect(extracted.material?.parameters['wind'], [1, 2, 3]);
      expect(extracted.particle?.modules, ['gravity', 'trails']);
      expect(extracted.reflectionProbe?.extents, Vector3(4, 3, 2));
    },
  );

  test('scene plugin installs transform propagation dependency', () {
    final app = GameApp()..addPlugin(const SceneRenderPlugin());
    expect(app.plugins, contains('node.transform'));
    expect(app.context.resources.contains<ExtractedScene>(), isFalse);
    expect(app.subApps, contains('render'));
  });

  test('audio plugin installs extraction and transport helpers mutate ECS', () {
    final app = GameApp()..addPlugin(const AudioPlugin());
    final entity = app.context.world.create([
      LocalTransform(),
      AudioSource3d(asset: 'assets/audio/wind.ogg'),
      const AudioListener3d(),
    ]);

    playAudio(app.context, entity);
    app.update(1 / 60);
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.audioSource?.playback, AudioPlayback.playing);
    expect(extracted.audioListener, isNotNull);

    pauseAudio(app.context, entity);
    expect(
      app.context.world.get<AudioSource3d>(entity).playback,
      AudioPlayback.paused,
    );
    stopAudio(app.context, entity);
    expect(
      app.context.world.get<AudioSource3d>(entity).playback,
      AudioPlayback.stopped,
    );
  });

  test('spatial audio components round-trip through scene archives', () async {
    final app = GameApp()..addPlugin(const AudioPlugin());
    final bindings = app.context.resources
        .get<NativeComponentBindingRegistry>();
    expect(bindings.byName('audio_source')?.componentType, AudioSource3d);
    expect(bindings.byName('audio_listener')?.componentType, AudioListener3d);
    final source = app.context.world.create([
      LocalTransform(translation: Vector3(3, 2, 1)),
      AudioSource3d(
        asset: 'assets/audio/garden.ogg',
        playback: AudioPlayback.paused,
        autoplay: true,
        looping: true,
        volume: .65,
        pitch: 1.2,
        positional: true,
        bus: 'ambience',
        minDistance: 2,
        maxDistance: 90,
        rolloff: AudioRolloff3d.exponential,
        rolloffFactor: 1.5,
        dopplerFactor: .4,
      ),
      const AudioListener3d(),
    ]);
    final archiveCodec = SceneArchive(
      app.context.resources.get<SceneArchiveCodecRegistry>(),
    );
    final archive = archiveCodec.capture(
      app.context.world,
      SceneTree(),
      entities: [source],
    );
    final restoredWorld = World();
    final restored = archiveCodec
        .restore(restoredWorld, SceneTree(), archive)
        .entities
        .single;

    final audio = restoredWorld.get<AudioSource3d>(restored);
    expect(audio.asset, 'assets/audio/garden.ogg');
    expect(audio.playback, AudioPlayback.paused);
    expect(audio.looping, isTrue);
    expect(audio.bus, 'ambience');
    expect(audio.maxDistance, 90);
    expect(audio.rolloff, AudioRolloff3d.exponential);
    expect(audio.dopplerFactor, .4);
    expect(restoredWorld.has<AudioListener3d>(restored), isTrue);
    await app.dispose();
  });
}
