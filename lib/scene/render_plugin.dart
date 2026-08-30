import 'package:vector_math/vector_math.dart';

import '../audio/audio_components.dart';
import '../engine/app.dart';
import '../engine/core_plugins.dart';
import '../engine/entity.dart';
import '../engine/plugin.dart';
import '../engine/runtime.dart';
import 'render_components.dart';

/// Immutable render-side view of one ECS entity.
class ExtractedSceneEntity {
  const ExtractedSceneEntity({
    required this.entity,
    required this.transform,
    this.mesh,
    this.proceduralMesh,
    this.material,
    this.light,
    this.camera,
    this.asset,
    this.particle,
    this.meshParticle,
    this.trail,
    this.instancedMesh,
    this.lod,
    this.billboards,
    this.sweptGeometry,
    this.environment,
    this.audioSource,
    this.audioListener,
    this.environmentVolume,
    this.reflectionProbe,
    this.planarReflector,
    this.irradianceVolume,
    this.semantics,
    this.widgetSurface,
    this.splat,
    this.lineSegments,
    this.polyline,
    this.highlight,
    this.renderView,
    this.renderPolicy,
    this.renderer,
  });

  final Entity entity;
  final Matrix4 transform;
  final SceneMesh3d? mesh;
  final SceneProceduralMesh3d? proceduralMesh;
  final SceneMaterial3d? material;
  final SceneLight3d? light;
  final SceneCamera3d? camera;
  final SceneAsset3d? asset;
  final SceneParticle3d? particle;
  final SceneMeshParticle3d? meshParticle;
  final SceneTrail3d? trail;
  final SceneInstancedMesh3d? instancedMesh;
  final SceneLod3d? lod;
  final SceneBillboardBatch3d? billboards;
  final SceneSweptGeometry3d? sweptGeometry;
  final SceneEnvironment3d? environment;
  final AudioSource3d? audioSource;
  final AudioListener3d? audioListener;
  final SceneEnvironmentVolume3d? environmentVolume;
  final SceneReflectionProbe3d? reflectionProbe;
  final ScenePlanarReflector3d? planarReflector;
  final SceneIrradianceVolume3d? irradianceVolume;
  final SceneSemantics3d? semantics;
  final SceneWidgetSurface3d? widgetSurface;
  final SceneSplat3d? splat;
  final SceneLineSegments3d? lineSegments;
  final ScenePolyline3d? polyline;
  final SceneHighlight3d? highlight;
  final SceneRenderView3d? renderView;
  final SceneRenderPolicy3d? renderPolicy;
  final SceneRenderer3d? renderer;
}

/// Double-buffer friendly render snapshot produced after gameplay updates.
class ExtractedScene {
  List<ExtractedSceneEntity> entities = const [];
  Entity? activeCamera;
  int revision = 0;
}

/// Extracts Flutter Scene-facing state into an isolated render sub-app.
class SceneRenderPlugin implements GamePlugin {
  const SceneRenderPlugin({this.subAppName = defaultSubAppName});

  static const defaultSubAppName = 'render';

  final String subAppName;

  @override
  String get name => 'node.scene_render';

  @override
  void build(GameApp app) {
    if (!app.plugins.contains('node.transform')) {
      app.addPlugin(const TransformPlugin());
    }
    final renderApp = GameApp()..insertResource(ExtractedScene());
    app.addSubApp(
      subAppName,
      renderApp,
      extract: (main, render) => SceneExtractor.extractInto(
        main,
        render.resources.get<ExtractedScene>(),
      ),
    );
  }

  static ExtractedScene sceneOf(
    GameApp app, {
    String subAppName = defaultSubAppName,
  }) => app.subApp(subAppName).context.resources.get<ExtractedScene>();
}

class SceneExtractor {
  const SceneExtractor._();

  /// Copies a complete immutable snapshot from [context] into [scene].
  static void extractInto(EngineContext context, ExtractedScene scene) {
    final extracted = <ExtractedSceneEntity>[];
    Entity? activeCamera;
    for (final entity in context.world.entities.toList()..sort()) {
      final mesh = context.world.maybeGet<SceneMesh3d>(entity);
      final proceduralMesh = context.world.maybeGet<SceneProceduralMesh3d>(
        entity,
      );
      final material = context.world.maybeGet<SceneMaterial3d>(entity);
      final light = context.world.maybeGet<SceneLight3d>(entity);
      final camera = context.world.maybeGet<SceneCamera3d>(entity);
      final asset = context.world.maybeGet<SceneAsset3d>(entity);
      final particle = context.world.maybeGet<SceneParticle3d>(entity);
      final meshParticle = context.world.maybeGet<SceneMeshParticle3d>(entity);
      final trail = context.world.maybeGet<SceneTrail3d>(entity);
      final instancedMesh = context.world.maybeGet<SceneInstancedMesh3d>(
        entity,
      );
      final lod = context.world.maybeGet<SceneLod3d>(entity);
      final billboards = context.world.maybeGet<SceneBillboardBatch3d>(entity);
      final sweptGeometry = context.world.maybeGet<SceneSweptGeometry3d>(
        entity,
      );
      final environment = context.world.maybeGet<SceneEnvironment3d>(entity);
      final audioSource = context.world.maybeGet<AudioSource3d>(entity);
      final audioListener = context.world.maybeGet<AudioListener3d>(entity);
      final environmentVolume = context.world
          .maybeGet<SceneEnvironmentVolume3d>(entity);
      final reflectionProbe = context.world.maybeGet<SceneReflectionProbe3d>(
        entity,
      );
      final planarReflector = context.world.maybeGet<ScenePlanarReflector3d>(
        entity,
      );
      final irradianceVolume = context.world.maybeGet<SceneIrradianceVolume3d>(
        entity,
      );
      final semantics = context.world.maybeGet<SceneSemantics3d>(entity);
      final widgetSurface = context.world.maybeGet<SceneWidgetSurface3d>(
        entity,
      );
      final splat = context.world.maybeGet<SceneSplat3d>(entity);
      final lineSegments = context.world.maybeGet<SceneLineSegments3d>(entity);
      final polyline = context.world.maybeGet<ScenePolyline3d>(entity);
      final highlight = context.world.maybeGet<SceneHighlight3d>(entity);
      final renderView = context.world.maybeGet<SceneRenderView3d>(entity);
      final renderPolicy = context.world.maybeGet<SceneRenderPolicy3d>(entity);
      final renderer = context.world.maybeGet<SceneRenderer3d>(entity);
      if (mesh == null &&
          proceduralMesh == null &&
          material == null &&
          light == null &&
          camera == null &&
          asset == null &&
          particle == null &&
          meshParticle == null &&
          trail == null &&
          instancedMesh == null &&
          lod == null &&
          billboards == null &&
          sweptGeometry == null &&
          environment == null &&
          audioSource == null &&
          audioListener == null &&
          environmentVolume == null &&
          reflectionProbe == null &&
          planarReflector == null &&
          irradianceVolume == null &&
          semantics == null &&
          widgetSurface == null &&
          splat == null &&
          lineSegments == null &&
          polyline == null &&
          highlight == null &&
          renderView == null &&
          renderer == null) {
        continue;
      }
      if (camera?.active ?? false) activeCamera ??= entity;
      final global = context.world.maybeGet<GlobalTransform>(entity)?.matrix;
      final local = context.world.maybeGet<LocalTransform>(entity)?.matrix();
      extracted.add(
        ExtractedSceneEntity(
          entity: entity,
          transform: Matrix4.copy(global ?? local ?? Matrix4.identity()),
          mesh: mesh == null ? null : _mesh(mesh),
          proceduralMesh: proceduralMesh == null
              ? null
              : _proceduralMesh(proceduralMesh),
          material: material == null ? null : _material(material),
          light: light == null ? null : _light(light),
          camera: camera == null ? null : _camera(camera),
          asset: asset == null ? null : _asset(asset),
          particle: particle == null ? null : _particle(particle),
          meshParticle: meshParticle == null
              ? null
              : _meshParticle(meshParticle),
          trail: trail == null ? null : _trail(trail),
          instancedMesh: instancedMesh == null
              ? null
              : _instancedMesh(instancedMesh),
          lod: lod == null ? null : _lod(lod),
          billboards: billboards == null ? null : _billboards(billboards),
          sweptGeometry: sweptGeometry == null
              ? null
              : _sweptGeometry(sweptGeometry),
          environment: environment == null ? null : _environment(environment),
          audioSource: audioSource == null ? null : _audioSource(audioSource),
          audioListener: audioListener == null ? null : const AudioListener3d(),
          environmentVolume: environmentVolume == null
              ? null
              : _environmentVolume(environmentVolume),
          reflectionProbe: reflectionProbe == null
              ? null
              : _reflectionProbe(reflectionProbe),
          planarReflector: planarReflector == null
              ? null
              : _planarReflector(planarReflector),
          irradianceVolume: irradianceVolume == null
              ? null
              : _irradianceVolume(irradianceVolume),
          semantics: semantics == null ? null : _semantics(semantics),
          widgetSurface: widgetSurface == null
              ? null
              : _widgetSurface(widgetSurface),
          splat: splat == null ? null : _splat(splat),
          lineSegments: lineSegments == null
              ? null
              : _lineSegments(lineSegments),
          polyline: polyline == null ? null : _polyline(polyline),
          highlight: highlight == null ? null : _highlight(highlight),
          renderView: renderView == null ? null : _renderView(renderView),
          renderPolicy: renderPolicy == null
              ? null
              : _renderPolicy(renderPolicy),
          renderer: renderer == null ? null : _renderer(renderer),
        ),
      );
    }
    scene
      ..entities = List.unmodifiable(extracted)
      ..activeCamera = activeCamera;
    scene.revision++;
  }

  static SceneMesh3d _mesh(SceneMesh3d value) => SceneMesh3d(
    primitive: value.primitive,
    material: value.material,
    width: value.width,
    height: value.height,
    depth: value.depth,
    visible: value.visible,
    replacesDefault: value.replacesDefault,
    castShadows: value.castShadows,
    receiveShadows: value.receiveShadows,
    renderLayer: value.renderLayer,
    raycastable: value.raycastable,
  );

  static SceneProceduralMesh3d _proceduralMesh(SceneProceduralMesh3d value) =>
      SceneProceduralMesh3d(
        positions: value.positions,
        normals: value.normals,
        texCoords: value.texCoords,
        texCoords1: value.texCoords1,
        colors: value.colors,
        tangents: value.tangents,
        indices: value.indices,
        topology: value.topology,
        dynamic: value.dynamic,
        visible: value.visible,
        renderLayer: value.renderLayer,
        raycastable: value.raycastable,
        attributes: {
          for (final entry in value.attributes.entries)
            entry.key: SceneVertexAttribute3d(
              components: entry.value.components,
              data: entry.value.data,
            ),
        },
        morphTargets: [
          for (final target in value.morphTargets)
            SceneMorphTarget3d(
              name: target.name,
              positionDeltas: target.positionDeltas,
              normalDeltas: target.normalDeltas,
              tangentDeltas: target.tangentDeltas,
              defaultWeight: target.defaultWeight,
            ),
        ],
        morphWeights: value.morphWeights,
        revision: value.revision,
      );

  static SceneMaterial3d _material(SceneMaterial3d value) => SceneMaterial3d(
    kind: value.kind,
    color: value.color,
    asset: value.asset,
    metallic: value.metallic,
    roughness: value.roughness,
    emissive: value.emissive,
    emissiveColor: value.emissiveColor,
    opacity: value.opacity,
    alphaMode: value.alphaMode,
    alphaCutoff: value.alphaCutoff,
    vertexColorWeight: value.vertexColorWeight,
    normalScale: value.normalScale,
    occlusionStrength: value.occlusionStrength,
    specular: value.specular,
    specularColor: value.specularColor,
    ior: value.ior,
    clearcoat: value.clearcoat,
    clearcoatRoughness: value.clearcoatRoughness,
    clearcoatNormalScale: value.clearcoatNormalScale.clone(),
    sheenColor: value.sheenColor,
    sheenRoughness: value.sheenRoughness,
    transmission: value.transmission,
    diffuseTransmission: value.diffuseTransmission,
    diffuseTransmissionColor: value.diffuseTransmissionColor,
    thickness: value.thickness,
    attenuationDistance: value.attenuationDistance,
    attenuationColor: value.attenuationColor,
    dispersion: value.dispersion,
    iridescence: value.iridescence,
    iridescenceIor: value.iridescenceIor,
    iridescenceThicknessMinimum: value.iridescenceThicknessMinimum,
    iridescenceThicknessMaximum: value.iridescenceThicknessMaximum,
    anisotropy: value.anisotropy,
    anisotropyRotation: value.anisotropyRotation,
    lightmapIntensity: value.lightmapIntensity,
    lightmapRgbm: value.lightmapRgbm,
    spriteBlendMode: value.spriteBlendMode,
    softDepthFade: value.softDepthFade,
    cameraNearFade: value.cameraNearFade,
    shadowCatcherMode: value.shadowCatcherMode,
    shadowIntensity: value.shadowIntensity,
    ambientOcclusionStrength: value.ambientOcclusionStrength,
    shadowSoftness: value.shadowSoftness,
    shadowFadeStart: value.shadowFadeStart,
    shadowFadeEnd: value.shadowFadeEnd,
    shaderEntry: value.shaderEntry,
    radianceCubeShaderEntry: value.radianceCubeShaderEntry,
    vertexShaderEntry: value.vertexShaderEntry,
    skinnedVertexShaderEntry: value.skinnedVertexShaderEntry,
    depthVertexShaderEntry: value.depthVertexShaderEntry,
    shaderPackage: value.shaderPackage,
    useEnvironment: value.useEnvironment,
    isOpaque: value.isOpaque,
    doubleSided: value.doubleSided,
    depthBias: value.depthBias,
    cullingMode: value.cullingMode,
    windingOrder: value.windingOrder,
    sceneInputs: Set.of(value.sceneInputs),
    uniformBlocks: {
      for (final entry in value.uniformBlocks.entries)
        entry.key: List.of(entry.value),
    },
    textures: {
      for (final entry in value.textures.entries)
        entry.key: SceneTexture3d(
          asset: entry.value.asset,
          renderTarget: entry.value.renderTarget,
          liveSource: entry.value.liveSource,
          sampling: entry.value.sampling,
          atlas: entry.value.atlas == null
              ? null
              : SceneTextureAtlasTile3d(
                  columns: entry.value.atlas!.columns,
                  rows: entry.value.atlas!.rows,
                  tileSize: entry.value.atlas!.tileSize,
                  index: entry.value.atlas!.index,
                  padding: entry.value.atlas!.padding,
                ),
          texCoord: entry.value.texCoord,
          offset: entry.value.offset.clone(),
          scale: entry.value.scale.clone(),
          rotation: entry.value.rotation,
        ),
    },
    parameters: {
      for (final entry in value.parameters.entries)
        entry.key: _clonePortableValue(entry.value),
    },
    instanceAttributes: value.instanceAttributes,
  );

  static Object? _clonePortableValue(Object? value) => switch (value) {
    Map value => <Object?, Object?>{
      for (final entry in value.entries)
        entry.key: _clonePortableValue(entry.value),
    },
    List value => <Object?>[
      for (final item in value) _clonePortableValue(item),
    ],
    _ => value,
  };

  static SceneLight3d _light(SceneLight3d value) => SceneLight3d(
    kind: value.kind,
    color: value.color,
    intensity: value.intensity,
    range: value.range,
    innerAngle: value.innerAngle,
    outerAngle: value.outerAngle,
    castShadows: value.castShadows,
    width: value.width,
    height: value.height,
    localDirection: value.localDirection.clone(),
    falloffExponent: value.falloffExponent,
    priority: value.priority,
    channelMask: value.channelMask,
    shadowCasterChannelMask: value.shadowCasterChannelMask,
    cacheStaticShadows: value.cacheStaticShadows,
    shadowFadeRange: value.shadowFadeRange,
    shadowSoftness: value.shadowSoftness,
    shadowCascadeCount: value.shadowCascadeCount,
    shadowMaxDistance: value.shadowMaxDistance,
    shadowCascadeSplitLambda: value.shadowCascadeSplitLambda,
    firstCascadeFarBound: value.firstCascadeFarBound,
    cascadeOverlap: value.cascadeOverlap,
    shadowMapResolution: value.shadowMapResolution,
    shadowNear: value.shadowNear,
    shadowDepthBias: value.shadowDepthBias,
    shadowNormalBias: value.shadowNormalBias,
    shadowAmbientStrength: value.shadowAmbientStrength,
    shadowFilter: value.shadowFilter,
    shadowCasterFaces: value.shadowCasterFaces,
    contactShadows: value.contactShadows,
    contactShadowDistance: value.contactShadowDistance,
    angularRadius: value.angularRadius,
  );

  static SceneCamera3d _camera(SceneCamera3d value) => SceneCamera3d(
    active: value.active,
    projection: value.projection,
    fovRadians: value.fovRadians,
    orthographicHeight: value.orthographicHeight,
    near: value.near,
    far: value.far,
  );

  static SceneAsset3d _asset(SceneAsset3d value) => SceneAsset3d(
    value.path,
    kind: value.kind,
    assetPackage: value.assetPackage,
    applyStage: value.applyStage,
    streamAllLazySubtrees: value.streamAllLazySubtrees,
    lazySubtrees: List.of(value.lazySubtrees),
    modelSource: value.modelSource,
    subtree: value.subtree,
    materialVariant: value.materialVariant,
    animation: value.animation,
    autoPlay: value.autoPlay,
    renderLayer: value.renderLayer,
    raycastable: value.raycastable,
    animations: [
      for (final animation in value.animations)
        SceneAnimation3d(
          animation.name,
          playing: animation.playing,
          loop: animation.loop,
          weight: animation.weight,
          speed: animation.speed,
          seekTime: animation.seekTime,
          seekRevision: animation.seekRevision,
        ),
    ],
    authoredAnimations: [
      for (final animation in value.authoredAnimations)
        SceneAuthoredAnimation3d(
          animation.name,
          revision: animation.revision,
          channels: [
            for (final channel in animation.channels)
              SceneAnimationChannel3d(
                node: channel.node,
                property: channel.property,
                times: List.of(channel.times),
                values: [for (final value in channel.values) List.of(value)],
              ),
          ],
        ),
    ],
    nodeOverrides: {
      for (final entry in value.nodeOverrides.entries)
        entry.key: SceneModelNodeOverride3d(
          visible: entry.value.visible,
          position: entry.value.position?.clone(),
          rotation: entry.value.rotation?.clone(),
          scale: entry.value.scale?.clone(),
          morphWeights: entry.value.morphWeights,
        ),
    },
  );

  static SceneParticle3d _particle(SceneParticle3d value) => SceneParticle3d(
    maxParticles: value.maxParticles,
    rate: value.rate,
    lifetime: value.lifetime,
    shape: value.shape,
    color: value.color,
    size: value.size,
    modules: List.of(value.modules),
    lifetimeDistribution: _particleFloat(value.lifetimeDistribution),
    startSpeed: _particleFloat(value.startSpeed),
    startSize: _particleFloat(value.startSize),
    startRotation: _particleFloat(value.startRotation),
    startAngularVelocity: _particleFloat(value.startAngularVelocity),
    gravity: value.gravity,
    looping: value.looping,
    duration: value.duration,
    fixedStep: value.fixedStep,
    maxFrameTime: value.maxFrameTime,
    seed: value.seed,
    prewarm: value.prewarm,
    shapeDirection: value.shapeDirection,
    shapeRadius: value.shapeRadius,
    shapeAngle: value.shapeAngle,
    shapeHalfExtents: value.shapeHalfExtents,
    shapeSurfaceOnly: value.shapeSurfaceOnly,
    shapeHemisphere: value.shapeHemisphere,
    bursts: [
      for (final burst in value.bursts)
        SceneParticleBurst3d(
          time: burst.time,
          count: burst.count,
          interval: burst.interval,
          cycles: burst.cycles,
        ),
    ],
    acceleration: value.acceleration,
    dragCoefficient: value.dragCoefficient,
    sizeOverLife: value.sizeOverLife == null
        ? null
        : _particleFloat(value.sizeOverLife!),
    colorOverLife: [
      for (final stop in value.colorOverLife)
        SceneParticleColorStop3d(stop.time, stop.color),
    ],
    flipbookFrames: value.flipbookFrames,
    flipbookFramesPerSecond: value.flipbookFramesPerSecond,
    flipbookRandomStart: value.flipbookRandomStart,
    turbulenceStrength: value.turbulenceStrength,
    turbulenceFrequency: value.turbulenceFrequency,
    turbulenceScroll: value.turbulenceScroll,
    turbulenceSeed: value.turbulenceSeed,
  );

  static SceneParticleFloat3d _particleFloat(SceneParticleFloat3d value) =>
      switch (value.kind) {
        SceneParticleFloatKind3d.constant => SceneParticleFloat3d.constant(
          value.value,
        ),
        SceneParticleFloatKind3d.uniform => SceneParticleFloat3d.uniform(
          value.min,
          value.max,
        ),
        SceneParticleFloatKind3d.curve => SceneParticleFloat3d.curve(
          _particleCurve(value.curve!),
          scale: value.scale,
        ),
        SceneParticleFloatKind3d.uniformCurve =>
          SceneParticleFloat3d.uniformCurve(
            _particleCurve(value.minCurve!),
            _particleCurve(value.maxCurve!),
          ),
      };

  static SceneParticleCurve3d _particleCurve(SceneParticleCurve3d value) =>
      SceneParticleCurve3d([
        for (final keyframe in value.keyframes)
          SceneParticleKeyframe3d(keyframe.time, keyframe.value),
      ]);

  static SceneMeshParticle3d _meshParticle(SceneMeshParticle3d value) =>
      SceneMeshParticle3d(
        particle: _particle(value.particle),
        geometries: List.of(value.geometries),
        facing: value.facing,
        paused: value.paused,
      );

  static SceneWidgetSurface3d _widgetSurface(SceneWidgetSurface3d value) =>
      SceneWidgetSurface3d(
        slot: value.slot,
        width: value.width,
        height: value.height,
        pixelRatio: value.pixelRatio,
        worldHeight: value.worldHeight,
        updatePolicy: value.updatePolicy,
        updateInterval: value.updateInterval,
        input: value.input,
        occlusionHiding: value.occlusionHiding,
        visible: value.visible,
      );

  static SceneSplat3d _splat(SceneSplat3d value) => SceneSplat3d(
    asset: value.asset,
    opacity: value.opacity,
    scale: value.scale,
    tint: value.tint.clone(),
    shDegree: value.shDegree,
    antialiased: value.antialiased,
    cropTransform: value.cropTransform == null
        ? null
        : Matrix4.copy(value.cropTransform!),
    cropMode: value.cropMode,
    visible: value.visible,
  );

  static SceneLineSegments3d _lineSegments(SceneLineSegments3d value) =>
      SceneLineSegments3d.snapshot(
        segments: [
          for (final segment in value.segments)
            SceneLineSegment3d(
              segment.start.clone(),
              segment.end.clone(),
              startNormal: segment.startNormal?.clone(),
              endNormal: segment.endNormal?.clone(),
            ),
        ],
        width: value.width,
        normalOffset: value.normalOffset,
        visible: value.visible,
        revision: value.revision,
      );

  static ScenePolyline3d _polyline(ScenePolyline3d value) =>
      ScenePolyline3d.snapshot(
        points: value.points,
        width: value.width,
        widthMode: value.widthMode,
        cap: value.cap,
        dashLength: value.dashLength,
        gapLength: value.gapLength,
        dashCap: value.dashCap,
        vertexWidths: value.vertexWidths,
        vertexColors: value.vertexColors,
        drawStart: value.drawStart,
        drawEnd: value.drawEnd,
        visible: value.visible,
        revision: value.revision,
      );

  static SceneHighlight3d _highlight(SceneHighlight3d value) =>
      SceneHighlight3d(color: List.of(value.color));

  static SceneRenderView3d _renderView(SceneRenderView3d value) =>
      SceneRenderView3d(
        target: value.target,
        targetWidth: value.targetWidth,
        targetHeight: value.targetHeight,
        targetFilter: value.targetFilter,
        targetAddressMode: value.targetAddressMode,
        updatePolicy: value.updatePolicy,
        updateInterval: value.updateInterval,
        viewportX: value.viewportX,
        viewportY: value.viewportY,
        viewportWidth: value.viewportWidth,
        viewportHeight: value.viewportHeight,
        layerMask: value.layerMask,
        order: value.order,
        antiAliasing: value.antiAliasing,
        renderScale: value.renderScale,
        filterQuality: value.filterQuality,
        cullingPlanes: [
          for (final plane in value.cullingPlanes)
            SceneCullingPlane3d(plane.normal.clone(), plane.constant),
        ],
      )..requestRevision = value.requestRevision;

  static SceneRenderer3d _renderer(SceneRenderer3d value) => SceneRenderer3d(
    antiAliasing: value.antiAliasing,
    renderScale: value.renderScale,
    filterQuality: value.filterQuality,
  );

  static SceneTrail3d _trail(SceneTrail3d value) {
    final copy = SceneTrail3d(
      width: value.width,
      lifetime: value.lifetime,
      minVertexDistance: value.minVertexDistance,
      maxPoints: value.maxPoints,
      emitting: value.emitting,
    );
    copy.clearRevision = value.clearRevision;
    return copy;
  }

  static SceneInstancedMesh3d _instancedMesh(SceneInstancedMesh3d value) {
    return SceneInstancedMesh3d.snapshot(
      mesh: _mesh(value.mesh),
      instances: [
        for (final instance in value.instances)
          SceneInstance3d(
            Matrix4.copy(instance.transform),
            color: instance.color.clone(),
            attributes: instance.attributes,
          ),
      ],
      cullInstances: value.cullInstances,
      sortTransparentInstances: value.sortTransparentInstances,
      revision: value.revision,
    );
  }

  static SceneLod3d _lod(SceneLod3d value) => SceneLod3d(
    levels: [
      for (final level in value.levels)
        SceneLodLevel3d(
          primitive: level.primitive,
          screenSize: level.screenSize,
        ),
    ],
    width: value.width,
    height: value.height,
    depth: value.depth,
    lodBias: value.lodBias,
    hysteresis: value.hysteresis,
    blendRange: value.blendRange,
    visible: value.visible,
  );

  static SceneBillboardBatch3d _billboards(SceneBillboardBatch3d value) =>
      SceneBillboardBatch3d.snapshot(
        instances: [
          for (final instance in value.instances)
            SceneBillboardInstance3d(
              center: instance.center.clone(),
              width: instance.width,
              height: instance.height,
              rotation: instance.rotation,
              color: instance.color.clone(),
              frame: instance.frame,
              velocity: instance.velocity.clone(),
            ),
        ],
        capacity: value.capacity,
        facing: value.facing,
        worldUp: value.worldUp.clone(),
        flipbookColumns: value.flipbookColumns,
        flipbookRows: value.flipbookRows,
        flipbookBlend: value.flipbookBlend,
        velocityStretch: value.velocityStretch,
        visible: value.visible,
        revision: value.revision,
      );

  static SceneSweptGeometry3d _sweptGeometry(SceneSweptGeometry3d value) =>
      SceneSweptGeometry3d.snapshot(
        kind: value.kind,
        pathKind: value.pathKind,
        points: [for (final point in value.points) point.clone()],
        width: value.width,
        radius: value.radius,
        profile: [for (final point in value.profile) point.clone()],
        stations: value.stations,
        radialSegments: value.radialSegments,
        caps: value.caps,
        ribbonAlignment: value.ribbonAlignment,
        up: value.up.clone(),
        visible: value.visible,
        revision: value.revision,
      );

  static SceneEnvironment3d _environment(SceneEnvironment3d value) =>
      SceneEnvironment3d(
        environmentAsset: value.environmentAsset,
        skyAsset: value.skyAsset,
        environmentAssetKind: value.environmentAssetKind,
        environmentMaxWidth: value.environmentMaxWidth,
        environmentDiffuseShAsset: value.environmentDiffuseShAsset,
        environmentShowSkybox: value.environmentShowSkybox,
        environmentSkyBlur: value.environmentSkyBlur,
        environmentRotationY: value.environmentRotationY,
        fog: value.fog,
        ambientOcclusion: value.ambientOcclusion,
        globalIllumination: value.globalIllumination,
        screenSpaceReflections: value.screenSpaceReflections,
        godRays: value.godRays,
        depthOfField: value.depthOfField,
        autoExposure: value.autoExposure,
        temporalAntiAliasing: value.temporalAntiAliasing,
        exposure: value.exposure,
        environmentIntensity: value.environmentIntensity,
        bloom: value.bloom,
        bloomIntensity: value.bloomIntensity,
        lensFlare: value.lensFlare,
        vignette: value.vignette,
        chromaticAberration: value.chromaticAberration,
        filmGrain: value.filmGrain,
        toneMapping: value.toneMapping,
        agxWhite: value.agxWhite,
        agxContrast: value.agxContrast,
        colorGrading: value.colorGrading,
        colorGradingLutAsset: value.colorGradingLutAsset,
        colorGradingLutBlend: value.colorGradingLutBlend,
        brightness: value.brightness,
        contrast: value.contrast,
        saturation: value.saturation,
        temperature: value.temperature,
        colorTint: value.colorTint,
        lift: value.lift.clone(),
        gamma: value.gamma.clone(),
        gain: value.gain.clone(),
        bloomThreshold: value.bloomThreshold,
        bloomScatter: value.bloomScatter,
        lensFlareIntensity: value.lensFlareIntensity,
        lensFlareGhostCount: value.lensFlareGhostCount,
        lensFlareGhostSpacing: value.lensFlareGhostSpacing,
        lensFlareHaloRadius: value.lensFlareHaloRadius,
        lensFlareHaloIntensity: value.lensFlareHaloIntensity,
        lensFlareChromaticAberration: value.lensFlareChromaticAberration,
        vignetteIntensity: value.vignetteIntensity,
        vignetteRadius: value.vignetteRadius,
        vignetteSmoothness: value.vignetteSmoothness,
        chromaticAberrationIntensity: value.chromaticAberrationIntensity,
        filmGrainIntensity: value.filmGrainIntensity,
        taaJitterSequenceLength: value.taaJitterSequenceLength,
        taaJitterScale: value.taaJitterScale,
        taaMinimumCurrentWeight: value.taaMinimumCurrentWeight,
        taaVarianceGamma: value.taaVarianceGamma,
        taaSharpness: value.taaSharpness,
        taaObjectMotion: value.taaObjectMotion,
        taaSkinnedMotion: value.taaSkinnedMotion,
        highlightThickness: value.highlightThickness,
        fogSettings: _fogSettings(value.fogSettings),
        ambientOcclusionSettings: _aoSettings(value.ambientOcclusionSettings),
        screenSpaceReflectionsSettings: _ssrSettings(
          value.screenSpaceReflectionsSettings,
        ),
        globalIlluminationSettings: _giSettings(
          value.globalIlluminationSettings,
        ),
        godRaysSettings: _godRaysSettings(value.godRaysSettings),
        depthOfFieldSettings: _dofSettings(value.depthOfFieldSettings),
        autoExposureSettings: _autoExposureSettings(value.autoExposureSettings),
        skySettings: _skySettings(value.skySettings),
      );

  static SceneSkySettings3d _skySettings(SceneSkySettings3d v) =>
      SceneSkySettings3d(
        kind: v.kind,
        zenithColor: v.zenithColor,
        horizonColor: v.horizonColor,
        groundColor: v.groundColor,
        sunDirection: v.sunDirection.clone(),
        sunColor: v.sunColor,
        sunSharpness: v.sunSharpness,
        sunAngularRadius: v.sunAngularRadius,
        rayleighCoefficient: v.rayleighCoefficient,
        rayleighColor: v.rayleighColor,
        mieCoefficient: v.mieCoefficient,
        mieEccentricity: v.mieEccentricity,
        mieColor: v.mieColor,
        turbidity: v.turbidity,
        energy: v.energy,
        visible: v.visible,
        lightEnvironment: v.lightEnvironment,
        refresh: v.refresh,
        refreshInterval: v.refreshInterval,
        faceResolution: v.faceResolution,
        equirectWidth: v.equirectWidth,
        sunLight: v.sunLight,
        sunCastsShadows: v.sunCastsShadows,
        sunIntensityScale: v.sunIntensityScale,
        sunPriority: v.sunPriority,
        shadowSoftness: v.shadowSoftness,
        shadowMaxDistance: v.shadowMaxDistance,
        shadowCascadeCount: v.shadowCascadeCount,
        shadowMapResolution: v.shadowMapResolution,
        contactShadows: v.contactShadows,
        contactShadowDistance: v.contactShadowDistance,
      )..invalidationRevision = v.invalidationRevision;

  static SceneFogSettings3d _fogSettings(SceneFogSettings3d v) =>
      SceneFogSettings3d(
        enabled: v.enabled,
        mode: v.mode,
        color: v.color.clone(),
        skyColorInfluence: v.skyColorInfluence,
        density: v.density,
        start: v.start,
        end: v.end,
        maxOpacity: v.maxOpacity,
        cutoffDistance: v.cutoffDistance,
        height: v.height,
        heightFalloff: v.heightFalloff,
        sunInScatter: v.sunInScatter,
        sunInScatterExponent: v.sunInScatterExponent,
      );

  static SceneAmbientOcclusionSettings3d _aoSettings(
    SceneAmbientOcclusionSettings3d v,
  ) => SceneAmbientOcclusionSettings3d(
    enabled: v.enabled,
    method: v.method,
    radius: v.radius,
    intensity: v.intensity,
    power: v.power,
    detail: v.detail,
    bias: v.bias,
    horizonAngle: v.horizonAngle,
    directLightAffect: v.directLightAffect,
    multiBounce: v.multiBounce,
    sampleCount: v.sampleCount,
    sliceCount: v.sliceCount,
    stepsPerSlice: v.stepsPerSlice,
    indirectLight: v.indirectLight,
    visibilityBitmask: v.visibilityBitmask,
    thickness: v.thickness,
    thicknessHeuristic: v.thicknessHeuristic,
    bentNormals: v.bentNormals,
    halfResolution: v.halfResolution,
    depthMipChain: v.depthMipChain,
    specularMode: v.specularMode,
  );

  static SceneScreenSpaceReflectionsSettings3d _ssrSettings(
    SceneScreenSpaceReflectionsSettings3d v,
  ) => SceneScreenSpaceReflectionsSettings3d(
    enabled: v.enabled,
    intensity: v.intensity,
    maxDistance: v.maxDistance,
    thickness: v.thickness,
    stride: v.stride,
    maxSteps: v.maxSteps,
    blur: v.blur,
    distanceFadeStart: v.distanceFadeStart,
    resolutionScale: v.resolutionScale,
    debugView: v.debugView,
  );

  static SceneGlobalIlluminationSettings3d _giSettings(
    SceneGlobalIlluminationSettings3d v,
  ) => SceneGlobalIlluminationSettings3d(
    enabled: v.enabled,
    volumeMode: v.volumeMode,
    resolution: v.resolution.clone(),
    extents: v.extents.clone(),
    intensity: v.intensity,
    hysteresis: v.hysteresis,
    shadowBias: v.shadowBias,
    visibility: v.visibility,
    visibilityBias: v.visibilityBias,
    probeUpdateBudget: v.probeUpdateBudget,
    injectionResolution: v.injectionResolution,
    fireflyClamp: v.fireflyClamp,
    emissiveBoost: v.emissiveBoost,
    updateWhenIdleOnly: v.updateWhenIdleOnly,
    bakeOnly: v.bakeOnly,
  );

  static SceneGodRaysSettings3d _godRaysSettings(SceneGodRaysSettings3d v) =>
      SceneGodRaysSettings3d(
        enabled: v.enabled,
        intensity: v.intensity,
        density: v.density,
        anisotropy: v.anisotropy,
        stepCount: v.stepCount,
        maxDistance: v.maxDistance,
        jitter: v.jitter,
        color: v.color.clone(),
      );

  static SceneDepthOfFieldSettings3d _dofSettings(
    SceneDepthOfFieldSettings3d v,
  ) => SceneDepthOfFieldSettings3d(
    enabled: v.enabled,
    focusDistance: v.focusDistance,
    fStop: v.fStop,
    focalLength: v.focalLength,
    sensorHeight: v.sensorHeight,
    blurScale: v.blurScale,
    maxForegroundBlur: v.maxForegroundBlur,
    maxBackgroundBlur: v.maxBackgroundBlur,
    bladeCount: v.bladeCount,
    bladeRotation: v.bladeRotation,
    bladeCurvature: v.bladeCurvature,
    quality: v.quality,
  );

  static SceneAutoExposureSettings3d _autoExposureSettings(
    SceneAutoExposureSettings3d v,
  ) => SceneAutoExposureSettings3d(
    enabled: v.enabled,
    strength: v.strength,
    compensation: v.compensation,
    minEv: v.minEv,
    maxEv: v.maxEv,
    speedUp: v.speedUp,
    speedDown: v.speedDown,
  )..resetRevision = v.resetRevision;

  static AudioSource3d _audioSource(AudioSource3d value) => AudioSource3d(
    asset: value.asset,
    playback: value.playback,
    autoplay: value.autoplay,
    looping: value.looping,
    volume: value.volume,
    pitch: value.pitch,
    positional: value.positional,
    bus: value.bus,
    minDistance: value.minDistance,
    maxDistance: value.maxDistance,
    rolloff: value.rolloff,
    rolloffFactor: value.rolloffFactor,
    dopplerFactor: value.dopplerFactor,
  );

  static SceneEnvironmentVolume3d _environmentVolume(
    SceneEnvironmentVolume3d value,
  ) => SceneEnvironmentVolume3d(
    settings: _environment(value.settings),
    shape: value.shape,
    extents: value.extents.clone(),
    radius: value.radius,
    blendDistance: value.blendDistance,
    priority: value.priority,
    weight: value.weight,
  );

  static SceneReflectionProbe3d _reflectionProbe(
    SceneReflectionProbe3d value,
  ) => SceneReflectionProbe3d(
    extents: value.extents.clone(),
    blendDistance: value.blendDistance,
    priority: value.priority,
    weight: value.weight,
    faceResolution: value.faceResolution,
    captureOnActivate: value.captureOnActivate,
  )..captureRevision = value.captureRevision;

  static ScenePlanarReflector3d _planarReflector(
    ScenePlanarReflector3d value,
  ) => ScenePlanarReflector3d(
    resolutionScale: value.resolutionScale,
    layerMask: value.layerMask,
    reflectionGroupId: value.reflectionGroupId,
    clipBias: value.clipBias,
    localNormal: value.localNormal.clone(),
  );

  static SceneIrradianceVolume3d _irradianceVolume(
    SceneIrradianceVolume3d value,
  ) => SceneIrradianceVolume3d(
    extents: value.extents.clone(),
    resolution: value.resolution.clone(),
    priority: value.priority,
    intensity: value.intensity,
    hysteresis: value.hysteresis,
    visibility: value.visibility,
    bakeSource: value.bakeSource,
  )..invalidationRevision = value.invalidationRevision;

  static SceneRenderPolicy3d _renderPolicy(SceneRenderPolicy3d value) =>
      SceneRenderPolicy3d(
        frustumCulled: value.frustumCulled,
        lightChannelMask: value.lightChannelMask,
        shadowStatic: value.shadowStatic,
        castsShadows: value.castsShadows,
        recursive: value.recursive,
      );

  static SceneSemantics3d _semantics(SceneSemantics3d value) =>
      SceneSemantics3d(
        label: value.label,
        value: value.value,
        hint: value.hint,
        button: value.button,
        sortOrder: value.sortOrder,
        textDirection: value.textDirection,
        occlusionHiding: value.occlusionHiding,
        boundsMin: value.boundsMin?.clone(),
        boundsMax: value.boundsMax?.clone(),
        actions: value.actions,
      );
}
