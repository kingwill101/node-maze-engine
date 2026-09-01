import 'package:vector_math/vector_math.dart';

import '../audio/audio_components.dart';
import '../engine/app.dart';
import '../engine/component_binding.dart';
import '../engine/core_plugins.dart';
import '../engine/entity.dart';
import '../engine/plugin.dart';
import '../engine/system.dart';
import 'environment_assets.dart';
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
    app
      ..registerComponent(_sceneMeshBinding())
      ..registerComponent(_sceneMaterialBinding())
      ..registerComponent(_sceneCameraBinding())
      ..registerComponent(_sceneLightBinding())
      ..registerComponent(_sceneRenderPolicyBinding())
      ..registerComponent(_sceneHighlightBinding())
      ..registerComponent(_sceneRendererBinding())
      ..registerComponent(_sceneRenderViewBinding())
      ..registerComponent(_sceneSemanticsBinding())
      ..registerComponent(_sceneWidgetSurfaceBinding())
      ..registerComponent(_sceneSplatBinding())
      ..registerComponent(_sceneLineSegmentsBinding())
      ..registerComponent(_scenePolylineBinding())
      ..registerComponent(_sceneEnvironmentVolumeBinding())
      ..registerComponent(_sceneReflectionProbeBinding())
      ..registerComponent(_scenePlanarReflectorBinding())
      ..registerComponent(_sceneIrradianceVolumeBinding())
      ..registerComponent(_sceneLodBinding())
      ..registerComponent(_sceneSweptGeometryBinding())
      ..registerComponent(_sceneTrailBinding())
      ..registerComponent(_sceneInstancedMeshBinding())
      ..registerComponent(_sceneBillboardBatchBinding())
      ..registerComponent(_sceneProceduralMeshBinding())
      ..registerComponent(_sceneParticleBinding())
      ..registerComponent(_sceneMeshParticleBinding())
      ..registerComponent(_sceneAssetBinding())
      ..registerComponent(_sceneEnvironmentBinding());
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

Map<String, Object?> _renderSchema(
  Map<String, Object?> defaults,
  Map<String, Object?> fields,
) => {
  'defaults': defaults,
  'fields': fields,
  'allow_extra': false,
  'requires': const {'local_transform': true},
};

ReflectedNativeComponent<SceneMesh3d> _sceneMeshBinding() =>
    ReflectedNativeComponent<SceneMesh3d>(
      name: 'scene_mesh',
      schema: _renderSchema(
        const {
          'primitive': 'box',
          'material': 'default',
          'width': 1.0,
          'height': 1.0,
          'depth': 1.0,
          'visible': true,
          'replaces_default': true,
          'cast_shadows': true,
          'receive_shadows': true,
          'render_layer': 1,
          'raycastable': true,
        },
        const {
          'primitive': {'type': 'string'},
          'material': {'type': 'string'},
          'width': {'type': 'number', 'min': 0.0},
          'height': {'type': 'number', 'min': 0.0},
          'depth': {'type': 'number', 'min': 0.0},
          'visible': {'type': 'boolean'},
          'replaces_default': {'type': 'boolean'},
          'cast_shadows': {'type': 'boolean'},
          'receive_shadows': {'type': 'boolean'},
          'render_layer': {'type': 'integer', 'min': 0},
          'raycastable': {'type': 'boolean'},
        },
      ),
      encoder: (v) => {
        'primitive': v.primitive.name,
        'material': v.material,
        'width': v.width,
        'height': v.height,
        'depth': v.depth,
        'visible': v.visible,
        'replaces_default': v.replacesDefault,
        'cast_shadows': v.castShadows,
        'receive_shadows': v.receiveShadows,
        'render_layer': v.renderLayer,
        'raycastable': v.raycastable,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'primitive': 'box',
          'material': 'default',
          'width': 1.0,
          'height': 1.0,
          'depth': 1.0,
          'visible': true,
          'replaces_default': true,
          'cast_shadows': true,
          'receive_shadows': true,
          'render_layer': 1,
          'raycastable': true,
          ...?(raw as Map?),
        };
        return SceneMesh3d(
          primitive: ScenePrimitive.values.byName(d['primitive']! as String),
          material: d['material']! as String,
          width: (d['width']! as num).toDouble(),
          height: (d['height']! as num).toDouble(),
          depth: (d['depth']! as num).toDouble(),
          visible: d['visible']! as bool,
          replacesDefault: d['replaces_default']! as bool,
          castShadows: d['cast_shadows']! as bool,
          receiveShadows: d['receive_shadows']! as bool,
          renderLayer: (d['render_layer']! as num).toInt(),
          raycastable: d['raycastable']! as bool,
        );
      },
    );

ReflectedNativeComponent<SceneMaterial3d> _sceneMaterialBinding() =>
    ReflectedNativeComponent<SceneMaterial3d>(
      name: 'scene_material',
      schema: _renderSchema(
        const {
          'kind': 'unlit',
          'color': '#ffffff',
          'metallic': 0.0,
          'roughness': 1.0,
          'emissive': 0.0,
          'emissive_color': '#ffffff',
          'opacity': 1.0,
          'alpha_mode': 'opaque',
          'alpha_cutoff': .5,
          'use_environment': false,
          'is_opaque': true,
          'double_sided': false,
          'depth_bias': 0.0,
        },
        const {
          'kind': {'type': 'string'},
          'color': {'type': 'string'},
          'asset': {'type': 'string'},
          'metallic': {'type': 'number'},
          'roughness': {'type': 'number'},
          'emissive': {'type': 'number'},
          'emissive_color': {'type': 'string'},
          'opacity': {'type': 'number'},
          'alpha_mode': {'type': 'string'},
          'alpha_cutoff': {'type': 'number'},
          'use_environment': {'type': 'boolean'},
          'is_opaque': {'type': 'boolean'},
          'double_sided': {'type': 'boolean'},
          'depth_bias': {'type': 'number'},
        },
      ),
      encoder: (v) => {
        'kind': _materialKindName(v.kind),
        'color': v.color,
        if (v.asset != null) 'asset': v.asset,
        'metallic': v.metallic,
        'roughness': v.roughness,
        'emissive': v.emissive,
        'emissive_color': v.emissiveColor,
        'opacity': v.opacity,
        'alpha_mode': v.alphaMode.name,
        'alpha_cutoff': v.alphaCutoff,
        'use_environment': v.useEnvironment,
        'is_opaque': v.isOpaque,
        'double_sided': v.doubleSided,
        'depth_bias': v.depthBias,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'kind': 'unlit',
          'color': '#ffffff',
          'metallic': 0.0,
          'roughness': 1.0,
          'emissive': 0.0,
          'emissive_color': '#ffffff',
          'opacity': 1.0,
          'alpha_mode': 'opaque',
          'alpha_cutoff': .5,
          'use_environment': false,
          'is_opaque': true,
          'double_sided': false,
          'depth_bias': 0.0,
          ...?(raw as Map?),
        };
        return SceneMaterial3d(
          kind: _materialKind(d['kind']! as String),
          color: d['color']! as String,
          asset: d['asset'] as String?,
          metallic: (d['metallic']! as num).toDouble(),
          roughness: (d['roughness']! as num).toDouble(),
          emissive: (d['emissive']! as num).toDouble(),
          emissiveColor: d['emissive_color']! as String,
          opacity: (d['opacity']! as num).toDouble(),
          alphaMode: SceneAlphaMode.values.byName(d['alpha_mode']! as String),
          alphaCutoff: (d['alpha_cutoff']! as num).toDouble(),
          useEnvironment: d['use_environment']! as bool,
          isOpaque: d['is_opaque']! as bool,
          doubleSided: d['double_sided']! as bool,
          depthBias: (d['depth_bias']! as num).toDouble(),
        );
      },
    );

ReflectedNativeComponent<SceneCamera3d> _sceneCameraBinding() =>
    ReflectedNativeComponent<SceneCamera3d>(
      name: 'scene_camera',
      schema: _renderSchema(
        const {
          'active': false,
          'projection': 'perspective',
          'fov_radians': 1.0,
          'orthographic_height': 10.0,
          'near': .05,
          'far': 500.0,
        },
        const {
          'active': {'type': 'boolean'},
          'projection': {'type': 'string'},
          'fov_radians': {'type': 'number'},
          'orthographic_height': {'type': 'number', 'min': 0.000001},
          'near': {'type': 'number', 'min': 0.000001},
          'far': {'type': 'number', 'min': 0.000001},
        },
      ),
      encoder: (v) => {
        'active': v.active,
        'projection': v.projection.name,
        'fov_radians': v.fovRadians,
        'orthographic_height': v.orthographicHeight,
        'near': v.near,
        'far': v.far,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'active': false,
          'projection': 'perspective',
          'fov_radians': 1.0,
          'orthographic_height': 10.0,
          'near': .05,
          'far': 500.0,
          ...?(raw as Map?),
        };
        return SceneCamera3d(
          active: d['active']! as bool,
          projection: SceneCameraProjection3d.values.byName(
            d['projection']! as String,
          ),
          fovRadians: (d['fov_radians']! as num).toDouble(),
          orthographicHeight: (d['orthographic_height']! as num).toDouble(),
          near: (d['near']! as num).toDouble(),
          far: (d['far']! as num).toDouble(),
        );
      },
    );

ReflectedNativeComponent<SceneLight3d> _sceneLightBinding() =>
    ReflectedNativeComponent<SceneLight3d>(
      name: 'scene_light',
      schema: _renderSchema(
        const {
          'kind': 'point',
          'color': '#ffffff',
          'intensity': 1.0,
          'range': 10.0,
          'inner_angle': .35,
          'outer_angle': .65,
          'cast_shadows': false,
          'width': 1.0,
          'height': 1.0,
        },
        const {
          'kind': {'type': 'string'},
          'color': {'type': 'string'},
          'intensity': {'type': 'number'},
          'range': {'type': 'number'},
          'inner_angle': {'type': 'number'},
          'outer_angle': {'type': 'number'},
          'cast_shadows': {'type': 'boolean'},
          'width': {'type': 'number'},
          'height': {'type': 'number'},
        },
      ),
      encoder: (v) => {
        'kind': v.kind.name,
        'color': v.color,
        'intensity': v.intensity,
        'range': v.range,
        'inner_angle': v.innerAngle,
        'outer_angle': v.outerAngle,
        'cast_shadows': v.castShadows,
        'width': v.width,
        'height': v.height,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'kind': 'point',
          'color': '#ffffff',
          'intensity': 1.0,
          'range': 10.0,
          'inner_angle': .35,
          'outer_angle': .65,
          'cast_shadows': false,
          'width': 1.0,
          'height': 1.0,
          ...?(raw as Map?),
        };
        return SceneLight3d(
          kind: SceneLightKind.values.byName(d['kind']! as String),
          color: d['color']! as String,
          intensity: (d['intensity']! as num).toDouble(),
          range: (d['range']! as num).toDouble(),
          innerAngle: (d['inner_angle']! as num).toDouble(),
          outerAngle: (d['outer_angle']! as num).toDouble(),
          castShadows: d['cast_shadows']! as bool,
          width: (d['width']! as num).toDouble(),
          height: (d['height']! as num).toDouble(),
        );
      },
    );

ReflectedNativeComponent<SceneRenderPolicy3d> _sceneRenderPolicyBinding() =>
    ReflectedNativeComponent<SceneRenderPolicy3d>(
      name: 'scene_render_policy',
      schema: _renderSchema(
        const {
          'frustum_culled': true,
          'light_channel_mask': 255,
          'shadow_static': false,
          'casts_shadows': true,
          'recursive': true,
        },
        const {
          'frustum_culled': {'type': 'boolean'},
          'light_channel_mask': {'type': 'integer', 'min': 0, 'max': 255},
          'shadow_static': {'type': 'boolean'},
          'casts_shadows': {'type': 'boolean'},
          'recursive': {'type': 'boolean'},
        },
      ),
      encoder: (v) => {
        'frustum_culled': v.frustumCulled,
        'light_channel_mask': v.lightChannelMask,
        'shadow_static': v.shadowStatic,
        'casts_shadows': v.castsShadows,
        'recursive': v.recursive,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'frustum_culled': true,
          'light_channel_mask': 255,
          'shadow_static': false,
          'casts_shadows': true,
          'recursive': true,
          ...?(raw as Map?),
        };
        return SceneRenderPolicy3d(
          frustumCulled: d['frustum_culled']! as bool,
          lightChannelMask: (d['light_channel_mask']! as num).toInt(),
          shadowStatic: d['shadow_static']! as bool,
          castsShadows: d['casts_shadows']! as bool,
          recursive: d['recursive']! as bool,
        );
      },
    );

ReflectedNativeComponent<SceneHighlight3d> _sceneHighlightBinding() =>
    ReflectedNativeComponent<SceneHighlight3d>(
      name: 'scene_highlight',
      schema: _renderSchema(
        const {
          'color': [0.0, 1.0, 1.0, 1.0],
        },
        const {
          'color': {'type': 'table'},
        },
      ),
      encoder: (v) => {'color': List<double>.from(v.color)},
      decoder: (raw) {
        final d = <Object?, Object?>{
          'color': const [0.0, 1.0, 1.0, 1.0],
          ...?(raw as Map?),
        };
        return SceneHighlight3d(
          color: [
            for (final value in d['color']! as List) (value as num).toDouble(),
          ],
        );
      },
    );

ReflectedNativeComponent<SceneRenderer3d> _sceneRendererBinding() =>
    ReflectedNativeComponent<SceneRenderer3d>(
      name: 'scene_renderer',
      schema: const {
        'defaults': {
          'anti_aliasing': 'auto',
          'render_scale': 1.0,
          'filter_quality': 'medium',
        },
        'fields': {
          'anti_aliasing': {'type': 'string'},
          'render_scale': {'type': 'number', 'min': 0.000001},
          'filter_quality': {'type': 'string'},
        },
        'allow_extra': false,
      },
      encoder: (v) => {
        'anti_aliasing': v.antiAliasing.name,
        'render_scale': v.renderScale,
        'filter_quality': v.filterQuality.name,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'anti_aliasing': 'auto',
          'render_scale': 1.0,
          'filter_quality': 'medium',
          ...?(raw as Map?),
        };
        return SceneRenderer3d(
          antiAliasing: SceneAntiAliasing.values.byName(
            d['anti_aliasing']! as String,
          ),
          renderScale: (d['render_scale']! as num).toDouble(),
          filterQuality: SceneFilterQuality.values.byName(
            d['filter_quality']! as String,
          ),
        );
      },
    );

ReflectedNativeComponent<SceneRenderView3d> _sceneRenderViewBinding() =>
    ReflectedNativeComponent<SceneRenderView3d>(
      name: 'scene_render_view',
      schema: _renderSchema(
        const {
          'target_width': 512,
          'target_height': 512,
          'target_filter': 'linear',
          'target_address_mode': 'clamp_to_edge',
          'update_policy': 'every_frame',
          'update_interval_micros': 100000,
          'viewport_x': 0.0,
          'viewport_y': 0.0,
          'viewport_width': 1.0,
          'viewport_height': 1.0,
          'layer_mask': -1,
          'order': 0,
          'anti_aliasing': 'inherit',
          'filter_quality': 'inherit',
          'culling_planes': <Object?>[],
          'request_revision': 0,
        },
        const {
          'target': {'type': 'string'},
          'target_width': {'type': 'integer', 'min': 1},
          'target_height': {'type': 'integer', 'min': 1},
          'target_filter': {'type': 'string'},
          'target_address_mode': {'type': 'string'},
          'update_policy': {'type': 'string'},
          'update_interval_micros': {'type': 'integer', 'min': 1},
          'viewport_x': {'type': 'number'},
          'viewport_y': {'type': 'number'},
          'viewport_width': {'type': 'number'},
          'viewport_height': {'type': 'number'},
          'layer_mask': {'type': 'integer'},
          'order': {'type': 'integer'},
          'anti_aliasing': {'type': 'string'},
          'render_scale': {'type': 'number', 'min': 0.000001},
          'filter_quality': {'type': 'string'},
          'culling_planes': {'type': 'table'},
          'request_revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (v) => {
        if (v.target != null) 'target': v.target,
        'target_width': v.targetWidth,
        'target_height': v.targetHeight,
        'target_filter': v.targetFilter.name,
        'target_address_mode': _textureAddressModeName(v.targetAddressMode),
        'update_policy': _renderUpdatePolicyName(v.updatePolicy),
        'update_interval_micros': v.updateInterval.inMicroseconds,
        'viewport_x': v.viewportX,
        'viewport_y': v.viewportY,
        'viewport_width': v.viewportWidth,
        'viewport_height': v.viewportHeight,
        'layer_mask': v.layerMask,
        'order': v.order,
        'anti_aliasing': v.antiAliasing.name,
        if (v.renderScale != null) 'render_scale': v.renderScale,
        'filter_quality': v.filterQuality.name,
        'culling_planes': [
          for (final plane in v.cullingPlanes)
            {
              'normal': {
                'x': plane.normal.x,
                'y': plane.normal.y,
                'z': plane.normal.z,
              },
              'constant': plane.constant,
            },
        ],
        'request_revision': v.requestRevision,
      },
      decoder: (raw) {
        final d = <Object?, Object?>{
          'target_width': 512,
          'target_height': 512,
          'target_filter': 'linear',
          'target_address_mode': 'clamp_to_edge',
          'update_policy': 'every_frame',
          'update_interval_micros': 100000,
          'viewport_x': 0.0,
          'viewport_y': 0.0,
          'viewport_width': 1.0,
          'viewport_height': 1.0,
          'layer_mask': -1,
          'order': 0,
          'anti_aliasing': 'inherit',
          'filter_quality': 'inherit',
          'culling_planes': const <Object?>[],
          'request_revision': 0,
          ...?(raw as Map?),
        };
        final view = SceneRenderView3d(
          target: d['target'] as String?,
          targetWidth: (d['target_width']! as num).toInt(),
          targetHeight: (d['target_height']! as num).toInt(),
          targetFilter: SceneTextureFilter3d.values.byName(
            d['target_filter']! as String,
          ),
          targetAddressMode: _textureAddressMode(
            d['target_address_mode']! as String,
          ),
          updatePolicy: _renderUpdatePolicy(d['update_policy']! as String),
          updateInterval: Duration(
            microseconds: (d['update_interval_micros']! as num).toInt(),
          ),
          viewportX: (d['viewport_x']! as num).toDouble(),
          viewportY: (d['viewport_y']! as num).toDouble(),
          viewportWidth: (d['viewport_width']! as num).toDouble(),
          viewportHeight: (d['viewport_height']! as num).toDouble(),
          layerMask: (d['layer_mask']! as num).toInt(),
          order: (d['order']! as num).toInt(),
          antiAliasing: SceneAntiAliasing.values.byName(
            d['anti_aliasing']! as String,
          ),
          renderScale: (d['render_scale'] as num?)?.toDouble(),
          filterQuality: SceneFilterQuality.values.byName(
            d['filter_quality']! as String,
          ),
          cullingPlanes: [
            for (final rawPlane in d['culling_planes']! as List)
              _decodeCullingPlane(rawPlane),
          ],
        );
        view.requestRevision = (d['request_revision']! as num).toInt();
        return view;
      },
    );

SceneCullingPlane3d _decodeCullingPlane(Object? raw) {
  final plane = (raw! as Map).cast<Object?, Object?>();
  final normal = (plane['normal']! as Map).cast<Object?, Object?>();
  return SceneCullingPlane3d(
    Vector3(
      (normal['x']! as num).toDouble(),
      (normal['y']! as num).toDouble(),
      (normal['z']! as num).toDouble(),
    ),
    (plane['constant']! as num).toDouble(),
  );
}

ReflectedNativeComponent<SceneSemantics3d> _sceneSemanticsBinding() =>
    ReflectedNativeComponent<SceneSemantics3d>(
      name: 'scene_semantics',
      schema: const {
        'defaults': {
          'button': false,
          'text_direction': 'ambient',
          'occlusion_hiding': true,
          'actions': <Object?>[],
        },
        'fields': {
          'label': {'type': 'string'},
          'value': {'type': 'string'},
          'hint': {'type': 'string'},
          'button': {'type': 'boolean'},
          'sort_order': {'type': 'number'},
          'text_direction': {'type': 'string'},
          'occlusion_hiding': {'type': 'boolean'},
          'bounds_min': {'type': 'table'},
          'bounds_max': {'type': 'table'},
          'actions': {'type': 'table'},
        },
        'allow_extra': false,
      },
      encoder: (value) => {
        if (value.label != null) 'label': value.label,
        if (value.value != null) 'value': value.value,
        if (value.hint != null) 'hint': value.hint,
        'button': value.button,
        if (value.sortOrder != null) 'sort_order': value.sortOrder,
        'text_direction': _textDirectionName(value.textDirection),
        'occlusion_hiding': value.occlusionHiding,
        if (value.boundsMin != null)
          'bounds_min': _vector3Map(value.boundsMin!),
        if (value.boundsMax != null)
          'bounds_max': _vector3Map(value.boundsMax!),
        'actions': [
          for (final action in SceneSemanticAction.values)
            if (value.actions.contains(action)) _semanticActionName(action),
        ],
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'button': false,
          'text_direction': 'ambient',
          'occlusion_hiding': true,
          'actions': const <Object?>[],
          ...?(raw as Map?),
        };
        return SceneSemantics3d(
          label: data['label'] as String?,
          value: data['value'] as String?,
          hint: data['hint'] as String?,
          button: data['button']! as bool,
          sortOrder: (data['sort_order'] as num?)?.toDouble(),
          textDirection: _textDirection(data['text_direction']! as String),
          occlusionHiding: data['occlusion_hiding']! as bool,
          boundsMin: data['bounds_min'] == null
              ? null
              : _decodeVector3(data['bounds_min']),
          boundsMax: data['bounds_max'] == null
              ? null
              : _decodeVector3(data['bounds_max']),
          actions: {
            for (final action in data['actions']! as List)
              _semanticAction(action.toString()),
          },
        );
      },
    );

ReflectedNativeComponent<SceneWidgetSurface3d> _sceneWidgetSurfaceBinding() =>
    ReflectedNativeComponent<SceneWidgetSurface3d>(
      name: 'scene_widget_surface',
      schema: _renderSchema(
        const {
          'slot': '',
          'width': 320.0,
          'height': 180.0,
          'pixel_ratio': 1.0,
          'world_height': 1.0,
          'update': 'every_frame',
          'interval_seconds': .1,
          'input': 'automatic',
          'occlusion_hiding': false,
          'visible': true,
        },
        const {
          'slot': {'type': 'string'},
          'width': {'type': 'number', 'min': 0.000001},
          'height': {'type': 'number', 'min': 0.000001},
          'pixel_ratio': {'type': 'number', 'min': 0.000001},
          'world_height': {'type': 'number', 'min': 0.000001},
          'update': {'type': 'string'},
          'interval_seconds': {'type': 'number', 'min': 0.000001},
          'input': {'type': 'string'},
          'occlusion_hiding': {'type': 'boolean'},
          'visible': {'type': 'boolean'},
        },
      ),
      encoder: (value) => {
        'slot': value.slot,
        'width': value.width,
        'height': value.height,
        'pixel_ratio': value.pixelRatio,
        'world_height': value.worldHeight,
        'update': _widgetUpdatePolicyName(value.updatePolicy),
        'interval_seconds': value.updateInterval.inMicroseconds / 1000000,
        'input': value.input.name,
        'occlusion_hiding': value.occlusionHiding,
        'visible': value.visible,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'slot': '',
          'width': 320.0,
          'height': 180.0,
          'pixel_ratio': 1.0,
          'world_height': 1.0,
          'update': 'every_frame',
          'interval_seconds': .1,
          'input': 'automatic',
          'occlusion_hiding': false,
          'visible': true,
          ...?(raw as Map?),
        };
        return SceneWidgetSurface3d(
          slot: data['slot']! as String,
          width: (data['width']! as num).toDouble(),
          height: (data['height']! as num).toDouble(),
          pixelRatio: (data['pixel_ratio']! as num).toDouble(),
          worldHeight: (data['world_height']! as num).toDouble(),
          updatePolicy: _widgetUpdatePolicy(data['update']! as String),
          updateInterval: Duration(
            microseconds: ((data['interval_seconds']! as num) * 1000000)
                .round(),
          ),
          input: SceneWidgetInput.values.byName(data['input']! as String),
          occlusionHiding: data['occlusion_hiding']! as bool,
          visible: data['visible']! as bool,
        );
      },
    );

Map<String, double> _vector3Map(Vector3 value) => {
  'x': value.x,
  'y': value.y,
  'z': value.z,
};

Vector3 _decodeVector3(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return Vector3(
    (data['x']! as num).toDouble(),
    (data['y']! as num).toDouble(),
    (data['z']! as num).toDouble(),
  );
}

String _textDirectionName(SceneTextDirection value) => switch (value) {
  SceneTextDirection.leftToRight => 'ltr',
  SceneTextDirection.rightToLeft => 'rtl',
  SceneTextDirection.ambient => 'ambient',
};

SceneTextDirection _textDirection(String value) => switch (value) {
  'ltr' || 'leftToRight' => SceneTextDirection.leftToRight,
  'rtl' || 'rightToLeft' => SceneTextDirection.rightToLeft,
  _ => SceneTextDirection.ambient,
};

String _semanticActionName(SceneSemanticAction value) => switch (value) {
  SceneSemanticAction.longPress => 'long_press',
  SceneSemanticAction.focusGained => 'focus_gained',
  SceneSemanticAction.focusLost => 'focus_lost',
  _ => value.name,
};

SceneSemanticAction _semanticAction(String value) => switch (value) {
  'long_press' || 'longPress' => SceneSemanticAction.longPress,
  'focus_gained' || 'focusGained' => SceneSemanticAction.focusGained,
  'focus_lost' || 'focusLost' => SceneSemanticAction.focusLost,
  _ => SceneSemanticAction.values.byName(value),
};

String _widgetUpdatePolicyName(SceneWidgetUpdatePolicy value) =>
    value == SceneWidgetUpdatePolicy.everyFrame ? 'every_frame' : value.name;

SceneWidgetUpdatePolicy _widgetUpdatePolicy(String value) => switch (value) {
  'every_frame' || 'everyFrame' => SceneWidgetUpdatePolicy.everyFrame,
  _ => SceneWidgetUpdatePolicy.values.byName(value),
};

ReflectedNativeComponent<SceneSplat3d> _sceneSplatBinding() =>
    ReflectedNativeComponent<SceneSplat3d>(
      name: 'scene_splat',
      schema: _renderSchema(
        const {
          'asset': '',
          'opacity': 1.0,
          'splat_scale': 1.0,
          'tint': [1.0, 1.0, 1.0, 1.0],
          'sh_degree': 2,
          'antialiased': true,
          'crop_mode': 'include',
          'visible': true,
        },
        const {
          'asset': {'type': 'string'},
          'opacity': {'type': 'number'},
          'splat_scale': {'type': 'number'},
          'tint': {'type': 'table'},
          'sh_degree': {'type': 'integer', 'min': 0, 'max': 3},
          'antialiased': {'type': 'boolean'},
          'crop': {'type': 'table'},
          'crop_mode': {'type': 'string'},
          'visible': {'type': 'boolean'},
        },
      ),
      encoder: (value) => {
        'asset': value.asset,
        'opacity': value.opacity,
        'splat_scale': value.scale,
        'tint': _vector4List(value.tint),
        'sh_degree': value.shDegree,
        'antialiased': value.antialiased,
        if (value.cropTransform != null)
          'crop': {'matrix': value.cropTransform!.storage.toList()},
        'crop_mode': value.cropMode.name,
        'visible': value.visible,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'asset': '',
          'opacity': 1.0,
          'splat_scale': 1.0,
          'tint': const [1.0, 1.0, 1.0, 1.0],
          'sh_degree': 2,
          'antialiased': true,
          'crop_mode': 'include',
          'visible': true,
          ...?(raw as Map?),
        };
        return SceneSplat3d(
          asset: data['asset']! as String,
          opacity: (data['opacity']! as num).toDouble(),
          scale: (data['splat_scale']! as num).toDouble(),
          tint: _decodeVector4(data['tint']),
          shDegree: (data['sh_degree']! as num).toInt(),
          antialiased: data['antialiased']! as bool,
          cropTransform: data['crop'] == null
              ? null
              : _decodeSceneTransform(data['crop']),
          cropMode: SceneSplatCropMode.values.byName(
            data['crop_mode']! as String,
          ),
          visible: data['visible']! as bool,
        );
      },
    );

ReflectedNativeComponent<SceneLineSegments3d> _sceneLineSegmentsBinding() =>
    ReflectedNativeComponent<SceneLineSegments3d>(
      name: 'scene_line_segments',
      schema: _renderSchema(
        const {
          'segments': <Object?>[],
          'width': .02,
          'normal_offset': 0.0,
          'visible': true,
          'revision': 0,
        },
        const {
          'segments': {'type': 'table'},
          'width': {'type': 'number', 'min': 0.000001},
          'normal_offset': {'type': 'number'},
          'visible': {'type': 'boolean'},
          'revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'segments': [
          for (final segment in value.segments) _lineSegmentMap(segment),
        ],
        'width': value.width,
        'normal_offset': value.normalOffset,
        'visible': value.visible,
        'revision': value.revision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'segments': const <Object?>[],
          'width': .02,
          'normal_offset': 0.0,
          'visible': true,
          'revision': 0,
          ...?(raw as Map?),
        };
        return SceneLineSegments3d.snapshot(
          segments: [
            for (final segment in data['segments']! as List)
              _decodeLineSegment(segment),
          ],
          width: (data['width']! as num).toDouble(),
          normalOffset: (data['normal_offset']! as num).toDouble(),
          visible: data['visible']! as bool,
          revision: (data['revision']! as num).toInt(),
        );
      },
    );

ReflectedNativeComponent<ScenePolyline3d> _scenePolylineBinding() =>
    ReflectedNativeComponent<ScenePolyline3d>(
      name: 'scene_polyline',
      schema: _renderSchema(
        const {
          'points': <Object?>[],
          'width': 8.0,
          'width_mode': 'screen_pixels',
          'cap': 'butt',
          'dash_cap': 'butt',
          'draw_start': 0.0,
          'draw_end': 1.0,
          'visible': true,
          'revision': 0,
        },
        const {
          'points': {'type': 'table'},
          'width': {'type': 'number', 'min': 0.000001},
          'width_mode': {'type': 'string'},
          'cap': {'type': 'string'},
          'dash_length': {'type': 'number', 'min': 0.000001},
          'gap_length': {'type': 'number', 'min': 0.000001},
          'dash_cap': {'type': 'string'},
          'vertex_widths': {'type': 'table'},
          'vertex_colors': {'type': 'table'},
          'draw_start': {'type': 'number'},
          'draw_end': {'type': 'number'},
          'visible': {'type': 'boolean'},
          'revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'points': [for (final point in value.points) _vector3Map(point)],
        'width': value.width,
        'width_mode': value.widthMode == ScenePolylineWidthMode.screenPixels
            ? 'screen_pixels'
            : 'world_units',
        'cap': value.cap.name,
        if (value.dashLength != null) 'dash_length': value.dashLength,
        if (value.gapLength != null) 'gap_length': value.gapLength,
        'dash_cap': value.dashCap.name,
        if (value.vertexWidths != null)
          'vertex_widths': List<double>.from(value.vertexWidths!),
        if (value.vertexColors != null)
          'vertex_colors': [
            for (final color in value.vertexColors!) _vector4List(color),
          ],
        'draw_start': value.drawStart,
        'draw_end': value.drawEnd,
        'visible': value.visible,
        'revision': value.revision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'points': const <Object?>[],
          'width': 8.0,
          'width_mode': 'screen_pixels',
          'cap': 'butt',
          'dash_cap': 'butt',
          'draw_start': 0.0,
          'draw_end': 1.0,
          'visible': true,
          'revision': 0,
          ...?(raw as Map?),
        };
        return ScenePolyline3d.snapshot(
          points: [
            for (final point in data['points']! as List) _decodeVector3(point),
          ],
          width: (data['width']! as num).toDouble(),
          widthMode: switch (data['width_mode']) {
            'world_units' || 'worldUnits' => ScenePolylineWidthMode.worldUnits,
            _ => ScenePolylineWidthMode.screenPixels,
          },
          cap: ScenePolylineCap.values.byName(data['cap']! as String),
          dashLength: (data['dash_length'] as num?)?.toDouble(),
          gapLength: (data['gap_length'] as num?)?.toDouble(),
          dashCap: ScenePolylineCap.values.byName(data['dash_cap']! as String),
          vertexWidths: data['vertex_widths'] == null
              ? null
              : [
                  for (final width in data['vertex_widths']! as List)
                    (width as num).toDouble(),
                ],
          vertexColors: data['vertex_colors'] == null
              ? null
              : [
                  for (final color in data['vertex_colors']! as List)
                    _decodeVector4(color),
                ],
          drawStart: (data['draw_start']! as num).toDouble(),
          drawEnd: (data['draw_end']! as num).toDouble(),
          visible: data['visible']! as bool,
          revision: (data['revision']! as num).toInt(),
        );
      },
    );

List<double> _vector4List(Vector4 value) => [
  value.x,
  value.y,
  value.z,
  value.w,
];

Vector4 _decodeVector4(Object? raw) {
  if (raw is List) {
    return Vector4(
      (raw[0] as num).toDouble(),
      (raw[1] as num).toDouble(),
      (raw[2] as num).toDouble(),
      (raw[3] as num).toDouble(),
    );
  }
  final data = (raw! as Map).cast<Object?, Object?>();
  return Vector4(
    (data['x']! as num).toDouble(),
    (data['y']! as num).toDouble(),
    (data['z']! as num).toDouble(),
    (data['w']! as num).toDouble(),
  );
}

Matrix4 _decodeSceneTransform(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  if (data['matrix'] case final List values) {
    if (values.length != 16) {
      throw ArgumentError.value(values, 'matrix', 'Expected 16 values');
    }
    return Matrix4.fromList([
      for (final value in values) (value as num).toDouble(),
    ]);
  }
  final position = data['position'] == null
      ? Vector3.zero()
      : _decodeVector3(data['position']);
  final rotation = data['rotation'] == null
      ? Vector3.zero()
      : _decodeVector3(data['rotation']);
  final scale = data['scale'] == null
      ? Vector3.all(1)
      : _decodeVector3(data['scale']);
  return Matrix4.compose(
    position,
    Quaternion.euler(rotation.y, rotation.x, rotation.z),
    scale,
  );
}

Map<String, Object?> _lineSegmentMap(SceneLineSegment3d value) => {
  'start': _vector3Map(value.start),
  'end': _vector3Map(value.end),
  if (value.startNormal != null)
    'start_normal': _vector3Map(value.startNormal!),
  if (value.endNormal != null) 'end_normal': _vector3Map(value.endNormal!),
};

SceneLineSegment3d _decodeLineSegment(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneLineSegment3d(
    _decodeVector3(data['start']),
    _decodeVector3(data['end']),
    startNormal: data['start_normal'] == null
        ? null
        : _decodeVector3(data['start_normal']),
    endNormal: data['end_normal'] == null
        ? null
        : _decodeVector3(data['end_normal']),
  );
}

ReflectedNativeComponent<SceneReflectionProbe3d>
_sceneReflectionProbeBinding() =>
    ReflectedNativeComponent<SceneReflectionProbe3d>(
      name: 'scene_reflection_probe',
      schema: _renderSchema(
        const {
          'extents': {'x': 5.0, 'y': 5.0, 'z': 5.0},
          'blend_distance': 1.0,
          'priority': 10.0,
          'weight': 1.0,
          'face_resolution': 128,
          'capture_on_activate': true,
          'capture_revision': 0,
        },
        const {
          'extents': {'type': 'table'},
          'blend_distance': {'type': 'number', 'min': 0.0},
          'priority': {'type': 'number'},
          'weight': {'type': 'number', 'min': 0.0},
          'face_resolution': {'type': 'integer', 'min': 1},
          'capture_on_activate': {'type': 'boolean'},
          'capture_revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'extents': _vector3Map(value.extents),
        'blend_distance': value.blendDistance,
        'priority': value.priority,
        'weight': value.weight,
        'face_resolution': value.faceResolution,
        'capture_on_activate': value.captureOnActivate,
        'capture_revision': value.captureRevision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'extents': const {'x': 5.0, 'y': 5.0, 'z': 5.0},
          'blend_distance': 1.0,
          'priority': 10.0,
          'weight': 1.0,
          'face_resolution': 128,
          'capture_on_activate': true,
          'capture_revision': 0,
          ...?(raw as Map?),
        };
        return SceneReflectionProbe3d(
          extents: _decodeVector3(data['extents']),
          blendDistance: (data['blend_distance']! as num).toDouble(),
          priority: (data['priority']! as num).toDouble(),
          weight: (data['weight']! as num).toDouble(),
          faceResolution: (data['face_resolution']! as num).toInt(),
          captureOnActivate: data['capture_on_activate']! as bool,
        )..captureRevision = (data['capture_revision']! as num).toInt();
      },
    );

ReflectedNativeComponent<SceneEnvironmentVolume3d>
_sceneEnvironmentVolumeBinding() =>
    ReflectedNativeComponent<SceneEnvironmentVolume3d>(
      name: 'scene_environment_volume',
      schema: _renderSchema(
        const {
          'settings': <Object?, Object?>{},
          'shape': 'box',
          'extents': {'x': 5.0, 'y': 5.0, 'z': 5.0},
          'radius': 5.0,
          'blend_distance': 1.0,
          'priority': 0.0,
          'weight': 1.0,
        },
        const {
          'settings': {'type': 'table'},
          'shape': {'type': 'string'},
          'extents': {'type': 'table'},
          'radius': {'type': 'number', 'min': 0.0},
          'blend_distance': {'type': 'number', 'min': 0.0},
          'priority': {'type': 'number'},
          'weight': {'type': 'number', 'min': 0.0},
        },
      ),
      encoder: (value) => {
        'settings': _sceneEnvironmentMap(value.settings),
        'shape': value.shape.name,
        'extents': _vector3Map(value.extents),
        'radius': value.radius,
        'blend_distance': value.blendDistance,
        'priority': value.priority,
        'weight': value.weight,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'settings': const <Object?, Object?>{},
          'shape': 'box',
          'extents': const {'x': 5.0, 'y': 5.0, 'z': 5.0},
          'radius': 5.0,
          'blend_distance': 1.0,
          'priority': 0.0,
          'weight': 1.0,
          ...?(raw as Map?),
        };
        return SceneEnvironmentVolume3d(
          settings: _decodeSceneEnvironment(data['settings']),
          shape: SceneVolumeShape.values.byName(data['shape']! as String),
          extents: _decodeVector3(data['extents']),
          radius: (data['radius']! as num).toDouble(),
          blendDistance: (data['blend_distance']! as num).toDouble(),
          priority: (data['priority']! as num).toDouble(),
          weight: (data['weight']! as num).toDouble(),
        );
      },
    );

ReflectedNativeComponent<ScenePlanarReflector3d>
_scenePlanarReflectorBinding() =>
    ReflectedNativeComponent<ScenePlanarReflector3d>(
      name: 'scene_planar_reflector',
      schema: _renderSchema(
        const {
          'resolution_scale': .5,
          'layer_mask': 4294967295,
          'reflection_group_id': -1,
          'clip_bias': .001,
          'local_normal': {'x': 0.0, 'y': 1.0, 'z': 0.0},
        },
        const {
          'resolution_scale': {'type': 'number', 'min': 0.000001},
          'layer_mask': {'type': 'integer'},
          'reflection_group_id': {'type': 'integer'},
          'clip_bias': {'type': 'number', 'min': 0.0},
          'local_normal': {'type': 'table'},
        },
      ),
      encoder: (value) => {
        'resolution_scale': value.resolutionScale,
        'layer_mask': value.layerMask,
        'reflection_group_id': value.reflectionGroupId,
        'clip_bias': value.clipBias,
        'local_normal': _vector3Map(value.localNormal),
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'resolution_scale': .5,
          'layer_mask': 4294967295,
          'reflection_group_id': -1,
          'clip_bias': .001,
          'local_normal': const {'x': 0.0, 'y': 1.0, 'z': 0.0},
          ...?(raw as Map?),
        };
        return ScenePlanarReflector3d(
          resolutionScale: (data['resolution_scale']! as num).toDouble(),
          layerMask: (data['layer_mask']! as num).toInt(),
          reflectionGroupId: (data['reflection_group_id']! as num).toInt(),
          clipBias: (data['clip_bias']! as num).toDouble(),
          localNormal: _decodeVector3(data['local_normal']),
        );
      },
    );

ReflectedNativeComponent<SceneIrradianceVolume3d>
_sceneIrradianceVolumeBinding() =>
    ReflectedNativeComponent<SceneIrradianceVolume3d>(
      name: 'scene_irradiance_volume',
      schema: _renderSchema(
        const {
          'extents': {'x': 10.0, 'y': 10.0, 'z': 10.0},
          'resolution': {'x': 16.0, 'y': 8.0, 'z': 16.0},
          'priority': 0.0,
          'invalidation_revision': 0,
        },
        const {
          'extents': {'type': 'table'},
          'resolution': {'type': 'table'},
          'priority': {'type': 'number'},
          'intensity': {'type': 'number'},
          'hysteresis': {'type': 'number'},
          'visibility': {'type': 'number'},
          'bake_source': {'type': 'string'},
          'invalidation_revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'extents': _vector3Map(value.extents),
        'resolution': _vector3Map(value.resolution),
        'priority': value.priority,
        if (value.intensity != null) 'intensity': value.intensity,
        if (value.hysteresis != null) 'hysteresis': value.hysteresis,
        if (value.visibility != null) 'visibility': value.visibility,
        if (value.bakeSource != null) 'bake_source': value.bakeSource,
        'invalidation_revision': value.invalidationRevision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'extents': const {'x': 10.0, 'y': 10.0, 'z': 10.0},
          'resolution': const {'x': 16.0, 'y': 8.0, 'z': 16.0},
          'priority': 0.0,
          'invalidation_revision': 0,
          ...?(raw as Map?),
        };
        return SceneIrradianceVolume3d(
            extents: _decodeVector3(data['extents']),
            resolution: _decodeVector3(data['resolution']),
            priority: (data['priority']! as num).toDouble(),
            intensity: (data['intensity'] as num?)?.toDouble(),
            hysteresis: (data['hysteresis'] as num?)?.toDouble(),
            visibility: (data['visibility'] as num?)?.toDouble(),
            bakeSource: data['bake_source'] as String?,
          )
          ..invalidationRevision = (data['invalidation_revision']! as num)
              .toInt();
      },
    );

ReflectedNativeComponent<SceneLod3d> _sceneLodBinding() =>
    ReflectedNativeComponent<SceneLod3d>(
      name: 'scene_lod',
      schema: _renderSchema(
        const {
          'levels': <Object?>[],
          'width': 1.0,
          'height': 1.0,
          'depth': 1.0,
          'lod_bias': 1.0,
          'hysteresis': .1,
          'blend_range': 0.0,
          'visible': true,
        },
        const {
          'levels': {'type': 'table'},
          'width': {'type': 'number', 'min': 0.0},
          'height': {'type': 'number', 'min': 0.0},
          'depth': {'type': 'number', 'min': 0.0},
          'lod_bias': {'type': 'number', 'min': 0.0},
          'hysteresis': {'type': 'number', 'min': 0.0},
          'blend_range': {'type': 'number', 'min': 0.0},
          'visible': {'type': 'boolean'},
        },
      ),
      encoder: (value) => {
        'levels': [
          for (final level in value.levels)
            {
              'primitive': level.primitive.name,
              'screen_size': level.screenSize,
            },
        ],
        'width': value.width,
        'height': value.height,
        'depth': value.depth,
        'lod_bias': value.lodBias,
        'hysteresis': value.hysteresis,
        'blend_range': value.blendRange,
        'visible': value.visible,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'levels': const <Object?>[],
          'width': 1.0,
          'height': 1.0,
          'depth': 1.0,
          'lod_bias': 1.0,
          'hysteresis': .1,
          'blend_range': 0.0,
          'visible': true,
          ...?(raw as Map?),
        };
        return SceneLod3d(
          levels: [
            for (final rawLevel in data['levels']! as List)
              _decodeLodLevel(rawLevel),
          ],
          width: (data['width']! as num).toDouble(),
          height: (data['height']! as num).toDouble(),
          depth: (data['depth']! as num).toDouble(),
          lodBias: (data['lod_bias']! as num).toDouble(),
          hysteresis: (data['hysteresis']! as num).toDouble(),
          blendRange: (data['blend_range']! as num).toDouble(),
          visible: data['visible']! as bool,
        );
      },
    );

SceneLodLevel3d _decodeLodLevel(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneLodLevel3d(
    primitive: ScenePrimitive.values.byName(data['primitive']! as String),
    screenSize: (data['screen_size']! as num).toDouble(),
  );
}

ReflectedNativeComponent<SceneSweptGeometry3d> _sceneSweptGeometryBinding() =>
    ReflectedNativeComponent<SceneSweptGeometry3d>(
      name: 'scene_swept_geometry',
      schema: _renderSchema(
        const {
          'kind': 'ribbon',
          'path_kind': 'polyline',
          'points': <Object?>[],
          'width': 1.0,
          'radius': .5,
          'profile': <Object?>[],
          'stations': 64,
          'radial_segments': 12,
          'caps': true,
          'alignment': 'ground',
          'up': {'x': 0.0, 'y': 1.0, 'z': 0.0},
          'visible': true,
          'revision': 0,
        },
        const {
          'kind': {'type': 'string'},
          'path_kind': {'type': 'string'},
          'points': {'type': 'table'},
          'width': {'type': 'number', 'min': 0.000001},
          'radius': {'type': 'number', 'min': 0.000001},
          'profile': {'type': 'table'},
          'stations': {'type': 'integer', 'min': 2},
          'radial_segments': {'type': 'integer', 'min': 3},
          'caps': {'type': 'boolean'},
          'alignment': {'type': 'string'},
          'up': {'type': 'table'},
          'visible': {'type': 'boolean'},
          'revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'kind': value.kind.name,
        'path_kind': value.pathKind == ScenePathKind.catmullRom
            ? 'catmull_rom'
            : value.pathKind.name,
        'points': [for (final point in value.points) _vector3Map(point)],
        'width': value.width,
        'radius': value.radius,
        'profile': [for (final point in value.profile) _vector2Map(point)],
        'stations': value.stations,
        'radial_segments': value.radialSegments,
        'caps': value.caps,
        'alignment': value.ribbonAlignment.name,
        'up': _vector3Map(value.up),
        'visible': value.visible,
        'revision': value.revision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'kind': 'ribbon',
          'path_kind': 'polyline',
          'points': const <Object?>[],
          'width': 1.0,
          'radius': .5,
          'profile': const <Object?>[],
          'stations': 64,
          'radial_segments': 12,
          'caps': true,
          'alignment': 'ground',
          'up': const {'x': 0.0, 'y': 1.0, 'z': 0.0},
          'visible': true,
          'revision': 0,
          ...?(raw as Map?),
        };
        return SceneSweptGeometry3d(
          kind: SceneSweptGeometryKind.values.byName(data['kind']! as String),
          pathKind: switch (data['path_kind']) {
            'catmull_rom' || 'catmullRom' => ScenePathKind.catmullRom,
            _ => ScenePathKind.values.byName(data['path_kind']! as String),
          },
          points: [
            for (final point in data['points']! as List) _decodeVector3(point),
          ],
          width: (data['width']! as num).toDouble(),
          radius: (data['radius']! as num).toDouble(),
          profile: [
            for (final point in data['profile']! as List) _decodeVector2(point),
          ],
          stations: (data['stations']! as num).toInt(),
          radialSegments: (data['radial_segments']! as num).toInt(),
          caps: data['caps']! as bool,
          ribbonAlignment: SceneRibbonAlignment.values.byName(
            data['alignment']! as String,
          ),
          up: _decodeVector3(data['up']),
          visible: data['visible']! as bool,
        )..revision = (data['revision']! as num).toInt();
      },
    );

Map<String, double> _vector2Map(Vector2 value) => {'x': value.x, 'y': value.y};

Vector2 _decodeVector2(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return Vector2(
    (data['x']! as num).toDouble(),
    (data['y']! as num).toDouble(),
  );
}

ReflectedNativeComponent<SceneTrail3d> _sceneTrailBinding() =>
    ReflectedNativeComponent<SceneTrail3d>(
      name: 'scene_trail',
      schema: _renderSchema(
        const {
          'width': .25,
          'lifetime': .6,
          'min_vertex_distance': .05,
          'max_points': 48,
          'emitting': true,
          'clear_revision': 0,
        },
        const {
          'width': {'type': 'number', 'min': 0.0},
          'lifetime': {'type': 'number', 'min': 0.0},
          'min_vertex_distance': {'type': 'number', 'min': 0.0},
          'max_points': {'type': 'integer', 'min': 2},
          'emitting': {'type': 'boolean'},
          'clear_revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'width': value.width,
        'lifetime': value.lifetime,
        'min_vertex_distance': value.minVertexDistance,
        'max_points': value.maxPoints,
        'emitting': value.emitting,
        'clear_revision': value.clearRevision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'width': .25,
          'lifetime': .6,
          'min_vertex_distance': .05,
          'max_points': 48,
          'emitting': true,
          'clear_revision': 0,
          ...?(raw as Map?),
        };
        return SceneTrail3d(
          width: (data['width']! as num).toDouble(),
          lifetime: (data['lifetime']! as num).toDouble(),
          minVertexDistance: (data['min_vertex_distance']! as num).toDouble(),
          maxPoints: (data['max_points']! as num).toInt(),
          emitting: data['emitting']! as bool,
        )..clearRevision = (data['clear_revision']! as num).toInt();
      },
    );

ReflectedNativeComponent<SceneInstancedMesh3d> _sceneInstancedMeshBinding() =>
    ReflectedNativeComponent<SceneInstancedMesh3d>(
      name: 'scene_instanced_mesh',
      schema: _renderSchema(
        const {
          'primitive': 'box',
          'material': 'default',
          'width': 1.0,
          'height': 1.0,
          'depth': 1.0,
          'visible': true,
          'replaces_default': true,
          'cast_shadows': true,
          'receive_shadows': true,
          'render_layer': 1,
          'raycastable': true,
          'instances': <Object?>[],
          'cull_instances': false,
          'sort_transparent_instances': true,
          'revision': 0,
        },
        const {
          'primitive': {'type': 'string'},
          'material': {'type': 'string'},
          'width': {'type': 'number', 'min': 0.0},
          'height': {'type': 'number', 'min': 0.0},
          'depth': {'type': 'number', 'min': 0.0},
          'visible': {'type': 'boolean'},
          'replaces_default': {'type': 'boolean'},
          'cast_shadows': {'type': 'boolean'},
          'receive_shadows': {'type': 'boolean'},
          'render_layer': {'type': 'integer', 'min': 0},
          'raycastable': {'type': 'boolean'},
          'instances': {'type': 'table'},
          'cull_instances': {'type': 'boolean'},
          'sort_transparent_instances': {'type': 'boolean'},
          'revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        ..._sceneMeshMap(value.mesh),
        'instances': [
          for (final instance in value.instances) _sceneInstanceMap(instance),
        ],
        'cull_instances': value.cullInstances,
        'sort_transparent_instances': value.sortTransparentInstances,
        'revision': value.revision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'primitive': 'box',
          'material': 'default',
          'width': 1.0,
          'height': 1.0,
          'depth': 1.0,
          'visible': true,
          'replaces_default': true,
          'cast_shadows': true,
          'receive_shadows': true,
          'render_layer': 1,
          'raycastable': true,
          'instances': const <Object?>[],
          'cull_instances': false,
          'sort_transparent_instances': true,
          'revision': 0,
          ...?(raw as Map?),
        };
        return SceneInstancedMesh3d(
          mesh: _decodeSceneMesh(data),
          instances: [
            for (final instance in data['instances']! as List)
              _decodeSceneInstance(instance),
          ],
          cullInstances: data['cull_instances']! as bool,
          sortTransparentInstances: data['sort_transparent_instances']! as bool,
        )..revision = (data['revision']! as num).toInt();
      },
    );

ReflectedNativeComponent<SceneBillboardBatch3d> _sceneBillboardBatchBinding() =>
    ReflectedNativeComponent<SceneBillboardBatch3d>(
      name: 'scene_billboard_batch',
      schema: _renderSchema(
        const {
          'instances': <Object?>[],
          'max_instances': 256,
          'facing': 'spherical',
          'world_up': {'x': 0.0, 'y': 1.0, 'z': 0.0},
          'flipbook_columns': 1,
          'flipbook_rows': 1,
          'flipbook_blend': false,
          'velocity_stretch': 0.0,
          'visible': true,
          'revision': 0,
        },
        const {
          'instances': {'type': 'table'},
          'max_instances': {'type': 'integer', 'min': 1},
          'facing': {'type': 'string'},
          'world_up': {'type': 'table'},
          'flipbook_columns': {'type': 'integer', 'min': 1},
          'flipbook_rows': {'type': 'integer', 'min': 1},
          'flipbook_blend': {'type': 'boolean'},
          'velocity_stretch': {'type': 'number', 'min': 0.0},
          'visible': {'type': 'boolean'},
          'revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'instances': [
          for (final instance in value.instances)
            _sceneBillboardInstanceMap(instance),
        ],
        'max_instances': value.capacity,
        'facing': _billboardFacingName(value.facing),
        'world_up': _vector3Map(value.worldUp),
        'flipbook_columns': value.flipbookColumns,
        'flipbook_rows': value.flipbookRows,
        'flipbook_blend': value.flipbookBlend,
        'velocity_stretch': value.velocityStretch,
        'visible': value.visible,
        'revision': value.revision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'instances': const <Object?>[],
          'max_instances': 256,
          'facing': 'spherical',
          'world_up': const {'x': 0.0, 'y': 1.0, 'z': 0.0},
          'flipbook_columns': 1,
          'flipbook_rows': 1,
          'flipbook_blend': false,
          'velocity_stretch': 0.0,
          'visible': true,
          'revision': 0,
          ...?(raw as Map?),
        };
        return SceneBillboardBatch3d(
          instances: [
            for (final instance in data['instances']! as List)
              _decodeSceneBillboardInstance(instance),
          ],
          capacity: (data['max_instances']! as num).toInt(),
          facing: _decodeBillboardFacing(data['facing']! as String),
          worldUp: _decodeVector3(data['world_up']),
          flipbookColumns: (data['flipbook_columns']! as num).toInt(),
          flipbookRows: (data['flipbook_rows']! as num).toInt(),
          flipbookBlend: data['flipbook_blend']! as bool,
          velocityStretch: (data['velocity_stretch']! as num).toDouble(),
          visible: data['visible']! as bool,
        )..revision = (data['revision']! as num).toInt();
      },
    );

Map<String, Object?> _sceneMeshMap(SceneMesh3d value) => {
  'primitive': value.primitive.name,
  'material': value.material,
  'width': value.width,
  'height': value.height,
  'depth': value.depth,
  'visible': value.visible,
  'replaces_default': value.replacesDefault,
  'cast_shadows': value.castShadows,
  'receive_shadows': value.receiveShadows,
  'render_layer': value.renderLayer,
  'raycastable': value.raycastable,
};

SceneMesh3d _decodeSceneMesh(Object? raw) {
  final data = <Object?, Object?>{
    'primitive': 'box',
    'material': 'default',
    'width': 1.0,
    'height': 1.0,
    'depth': 1.0,
    'visible': true,
    'replaces_default': true,
    'cast_shadows': true,
    'receive_shadows': true,
    'render_layer': 1,
    'raycastable': true,
    ...?(raw as Map?),
  };
  return SceneMesh3d(
    primitive: ScenePrimitive.values.byName(data['primitive']! as String),
    material: data['material']! as String,
    width: (data['width']! as num).toDouble(),
    height: (data['height']! as num).toDouble(),
    depth: (data['depth']! as num).toDouble(),
    visible: data['visible']! as bool,
    replacesDefault: data['replaces_default']! as bool,
    castShadows: data['cast_shadows']! as bool,
    receiveShadows: data['receive_shadows']! as bool,
    renderLayer: (data['render_layer']! as num).toInt(),
    raycastable: data['raycastable']! as bool,
  );
}

Map<String, Object?> _sceneInstanceMap(SceneInstance3d value) => {
  'matrix': value.transform.storage.toList(),
  'color': _vector4List(value.color),
  'attributes': {
    for (final entry in value.attributes.entries)
      entry.key: List<double>.of(entry.value),
  },
};

SceneInstance3d _decodeSceneInstance(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneInstance3d(
    _decodeSceneTransform(data),
    color: data['color'] == null
        ? Vector4.all(1)
        : _decodeVector4(data['color']),
    attributes: {
      for (final entry in ((data['attributes'] as Map?) ?? const {}).entries)
        entry.key.toString(): [
          for (final value in entry.value as List) (value as num).toDouble(),
        ],
    },
  );
}

Map<String, Object?> _sceneBillboardInstanceMap(
  SceneBillboardInstance3d value,
) => {
  'center': _vector3Map(value.center),
  'width': value.width,
  'height': value.height,
  'rotation': value.rotation,
  'color': _vector4List(value.color),
  'frame': value.frame,
  'velocity': _vector3Map(value.velocity),
};

SceneBillboardInstance3d _decodeSceneBillboardInstance(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneBillboardInstance3d(
    center: data['center'] == null
        ? (data['position'] == null
              ? Vector3.zero()
              : _decodeVector3(data['position']))
        : _decodeVector3(data['center']),
    width: (data['width'] as num? ?? 1).toDouble(),
    height: (data['height'] as num? ?? 1).toDouble(),
    rotation: (data['rotation'] as num? ?? 0).toDouble(),
    color: data['color'] == null
        ? Vector4.all(1)
        : _decodeVector4(data['color']),
    frame: (data['frame'] as num? ?? 0).toDouble(),
    velocity: data['velocity'] == null
        ? Vector3.zero()
        : _decodeVector3(data['velocity']),
  );
}

String _billboardFacingName(SceneBillboardFacing value) => switch (value) {
  SceneBillboardFacing.spherical => 'spherical',
  SceneBillboardFacing.axisLocked => 'axis_locked',
  SceneBillboardFacing.velocityStretched => 'velocity_stretched',
};

SceneBillboardFacing _decodeBillboardFacing(String value) => switch (value) {
  'axis_locked' || 'axisLocked' => SceneBillboardFacing.axisLocked,
  'velocity_stretched' ||
  'velocityStretched' => SceneBillboardFacing.velocityStretched,
  _ => SceneBillboardFacing.values.byName(value),
};

ReflectedNativeComponent<SceneProceduralMesh3d> _sceneProceduralMeshBinding() =>
    ReflectedNativeComponent<SceneProceduralMesh3d>(
      name: 'scene_procedural_mesh',
      schema: _renderSchema(
        const {
          'positions': <Object?>[],
          'topology': 'triangles',
          'dynamic': false,
          'visible': true,
          'render_layer': 1,
          'raycastable': true,
          'attributes': <Object?, Object?>{},
          'morph_targets': <Object?>[],
          'revision': 0,
        },
        const {
          'positions': {'type': 'table'},
          'normals': {'type': 'table'},
          'tex_coords': {'type': 'table'},
          'tex_coords_1': {'type': 'table'},
          'colors': {'type': 'table'},
          'tangents': {'type': 'table'},
          'indices': {'type': 'table'},
          'topology': {'type': 'string'},
          'dynamic': {'type': 'boolean'},
          'visible': {'type': 'boolean'},
          'render_layer': {'type': 'integer', 'min': 0},
          'raycastable': {'type': 'boolean'},
          'attributes': {'type': 'table'},
          'morph_targets': {'type': 'table'},
          'morph_weights': {'type': 'table'},
          'revision': {'type': 'integer', 'min': 0},
        },
      ),
      encoder: (value) => {
        'positions': List<double>.of(value.positions),
        if (value.normals != null) 'normals': List<double>.of(value.normals!),
        if (value.texCoords != null)
          'tex_coords': List<double>.of(value.texCoords!),
        if (value.texCoords1 != null)
          'tex_coords_1': List<double>.of(value.texCoords1!),
        if (value.colors != null) 'colors': List<double>.of(value.colors!),
        if (value.tangents != null)
          'tangents': List<double>.of(value.tangents!),
        if (value.indices != null) 'indices': List<int>.of(value.indices!),
        'topology': _meshTopologyName(value.topology),
        'dynamic': value.dynamic,
        'visible': value.visible,
        'render_layer': value.renderLayer,
        'raycastable': value.raycastable,
        'attributes': {
          for (final entry in value.attributes.entries)
            entry.key: {
              'components': entry.value.components,
              'data': List<double>.of(entry.value.data),
            },
        },
        'morph_targets': [
          for (final target in value.morphTargets) _sceneMorphTargetMap(target),
        ],
        if (value.morphWeights != null)
          'morph_weights': List<double>.of(value.morphWeights!),
        'revision': value.revision,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'positions': const <Object?>[],
          'topology': 'triangles',
          'dynamic': false,
          'visible': true,
          'render_layer': 1,
          'raycastable': true,
          'attributes': const <Object?, Object?>{},
          'morph_targets': const <Object?>[],
          'revision': 0,
          ...?(raw as Map?),
        };
        return SceneProceduralMesh3d(
          positions: _decodeNumberList(data['positions']),
          normals: data['normals'] == null
              ? null
              : _decodeNumberList(data['normals']),
          texCoords: data['tex_coords'] == null
              ? null
              : _decodeNumberList(data['tex_coords']),
          texCoords1: data['tex_coords_1'] == null
              ? null
              : _decodeNumberList(data['tex_coords_1']),
          colors: data['colors'] == null
              ? null
              : _decodeNumberList(data['colors']),
          tangents: data['tangents'] == null
              ? null
              : _decodeNumberList(data['tangents']),
          indices: data['indices'] == null
              ? null
              : [
                  for (final value in data['indices']! as List)
                    (value as num).round(),
                ],
          topology: _decodeMeshTopology(data['topology']! as String),
          dynamic: data['dynamic']! as bool,
          visible: data['visible']! as bool,
          renderLayer: (data['render_layer']! as num).toInt(),
          raycastable: data['raycastable']! as bool,
          attributes: _decodeVertexAttributes(data['attributes']),
          morphTargets: [
            for (final target in data['morph_targets']! as List)
              _decodeSceneMorphTarget(target),
          ],
          morphWeights: data['morph_weights'] == null
              ? null
              : _decodeNumberList(data['morph_weights']),
          revision: (data['revision']! as num).toInt(),
        );
      },
    );

List<double> _decodeNumberList(Object? raw) => [
  for (final value in raw! as List) (value as num).toDouble(),
];

Map<String, SceneVertexAttribute3d> _decodeVertexAttributes(Object? raw) => {
  for (final entry in (raw! as Map).entries)
    entry.key.toString(): _decodeVertexAttribute(entry.value),
};

SceneVertexAttribute3d _decodeVertexAttribute(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneVertexAttribute3d(
    components: (data['components'] as num? ?? 1).toInt(),
    data: _decodeNumberList(data['data'] ?? const <Object?>[]),
  );
}

Map<String, Object?> _sceneMorphTargetMap(SceneMorphTarget3d value) => {
  'name': value.name,
  'position_deltas': List<double>.of(value.positionDeltas),
  if (value.normalDeltas != null)
    'normal_deltas': List<double>.of(value.normalDeltas!),
  if (value.tangentDeltas != null)
    'tangent_deltas': List<double>.of(value.tangentDeltas!),
  'default_weight': value.defaultWeight,
};

SceneMorphTarget3d _decodeSceneMorphTarget(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneMorphTarget3d(
    name: data['name'] as String? ?? '',
    positionDeltas: _decodeNumberList(
      data['position_deltas'] ?? const <Object?>[],
    ),
    normalDeltas: data['normal_deltas'] == null
        ? null
        : _decodeNumberList(data['normal_deltas']),
    tangentDeltas: data['tangent_deltas'] == null
        ? null
        : _decodeNumberList(data['tangent_deltas']),
    defaultWeight: (data['default_weight'] as num? ?? 0).toDouble(),
  );
}

String _meshTopologyName(SceneMeshTopology value) => switch (value) {
  SceneMeshTopology.triangles => 'triangles',
  SceneMeshTopology.triangleStrip => 'triangle_strip',
  SceneMeshTopology.lines => 'lines',
  SceneMeshTopology.lineStrip => 'line_strip',
  SceneMeshTopology.points => 'points',
};

SceneMeshTopology _decodeMeshTopology(String value) => switch (value) {
  'triangle_strip' || 'triangleStrip' => SceneMeshTopology.triangleStrip,
  'line_strip' || 'lineStrip' => SceneMeshTopology.lineStrip,
  _ => SceneMeshTopology.values.byName(value),
};

ReflectedNativeComponent<SceneParticle3d> _sceneParticleBinding() =>
    ReflectedNativeComponent<SceneParticle3d>(
      name: 'scene_particle',
      schema: _particleSchema(),
      encoder: _sceneParticleMap,
      decoder: _decodeSceneParticle,
    );

ReflectedNativeComponent<SceneMeshParticle3d> _sceneMeshParticleBinding() =>
    ReflectedNativeComponent<SceneMeshParticle3d>(
      name: 'scene_mesh_particle',
      schema: _particleSchema(
        defaults: const {
          'geometries': <Object?>['icosphere'],
          'facing': 'tumble',
          'paused': false,
        },
        fields: const {
          'geometries': {'type': 'table'},
          'facing': {'type': 'string'},
          'paused': {'type': 'boolean'},
        },
      ),
      encoder: (value) => {
        ..._sceneParticleMap(value.particle),
        'geometries': [for (final geometry in value.geometries) geometry.name],
        'facing': value.facing == SceneMeshParticleFacing.velocityAligned
            ? 'velocity_aligned'
            : 'tumble',
        'paused': value.paused,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'geometries': const <Object?>['icosphere'],
          'facing': 'tumble',
          'paused': false,
          ...?(raw as Map?),
        };
        return SceneMeshParticle3d(
          particle: _decodeSceneParticle(data),
          geometries: [
            for (final geometry in _decodeObjectList(data['geometries']))
              ScenePrimitive.values.byName(geometry as String),
          ],
          facing: switch (data['facing']) {
            'velocity_aligned' ||
            'velocityAligned' => SceneMeshParticleFacing.velocityAligned,
            _ => SceneMeshParticleFacing.values.byName(
              data['facing']! as String,
            ),
          },
          paused: data['paused']! as bool,
        );
      },
    );

Map<String, Object?> _particleSchema({
  Map<String, Object?> defaults = const {},
  Map<String, Object?> fields = const {},
}) => _renderSchema(
  {
    'max_particles': 128,
    'rate': 10.0,
    'lifetime': 1.0,
    'shape': 'point',
    'color': '#ffffff',
    'size': .1,
    'modules': const <Object?>[],
    'looping': true,
    'duration': 5.0,
    'fixed_step': 1 / 60,
    'max_frame_time': .25,
    'prewarm': 0.0,
    'shape_direction': const {'x': 0.0, 'y': 1.0, 'z': 0.0},
    'shape_radius': .5,
    'shape_angle': .5,
    'shape_half_extents': const {'x': .5, 'y': .5, 'z': .5},
    'shape_surface_only': false,
    'shape_hemisphere': false,
    'bursts': const <Object?>[],
    'color_over_life': const <Object?>[],
    'flipbook_random_start': false,
    'turbulence_strength': 1.0,
    'turbulence_frequency': 1.0,
    'turbulence_scroll': const {'x': 0.0, 'y': 0.0, 'z': 0.0},
    'turbulence_seed': 1337,
    ...defaults,
  },
  {
    'max_particles': {'type': 'integer', 'min': 1},
    'rate': {'type': 'number', 'min': 0.0},
    'lifetime': {'type': 'number'},
    'shape': {'type': 'string'},
    'color': {'type': 'string'},
    'size': {'type': 'number'},
    'modules': {'type': 'table'},
    'lifetime_distribution': {'type': 'table'},
    'start_speed': {'type': 'table'},
    'start_size': {'type': 'table'},
    'start_rotation': {'type': 'table'},
    'start_angular_velocity': {'type': 'table'},
    'gravity': {'type': 'table'},
    'looping': {'type': 'boolean'},
    'duration': {'type': 'number', 'min': 0.000001},
    'fixed_step': {'type': 'number', 'min': 0.000001},
    'max_frame_time': {'type': 'number', 'min': 0.000001},
    'seed': {'type': 'integer'},
    'prewarm': {'type': 'number', 'min': 0.0},
    'shape_direction': {'type': 'table'},
    'shape_radius': {'type': 'number', 'min': 0.0},
    'shape_angle': {'type': 'number', 'min': 0.0},
    'shape_half_extents': {'type': 'table'},
    'shape_surface_only': {'type': 'boolean'},
    'shape_hemisphere': {'type': 'boolean'},
    'bursts': {'type': 'table'},
    'acceleration': {'type': 'table'},
    'drag_coefficient': {'type': 'number'},
    'size_over_life': {'type': 'table'},
    'color_over_life': {'type': 'table'},
    'flipbook_frames': {'type': 'integer', 'min': 1},
    'flipbook_frames_per_second': {'type': 'number', 'min': 0.000001},
    'flipbook_random_start': {'type': 'boolean'},
    'turbulence_strength': {'type': 'number'},
    'turbulence_frequency': {'type': 'number'},
    'turbulence_scroll': {'type': 'table'},
    'turbulence_seed': {'type': 'integer'},
    ...fields,
  },
);

Map<String, Object?> _sceneParticleMap(SceneParticle3d value) => {
  'max_particles': value.maxParticles,
  'rate': value.rate,
  'lifetime': value.lifetime,
  'shape': value.shape,
  'color': value.color,
  'size': value.size,
  'modules': List<String>.of(value.modules),
  'lifetime_distribution': _particleFloatMap(value.lifetimeDistribution),
  'start_speed': _particleFloatMap(value.startSpeed),
  'start_size': _particleFloatMap(value.startSize),
  'start_rotation': _particleFloatMap(value.startRotation),
  'start_angular_velocity': _particleFloatMap(value.startAngularVelocity),
  'gravity': _vector3Map(value.gravity),
  'looping': value.looping,
  'duration': value.duration,
  'fixed_step': value.fixedStep,
  'max_frame_time': value.maxFrameTime,
  if (value.seed != null) 'seed': value.seed,
  'prewarm': value.prewarm,
  'shape_direction': _vector3Map(value.shapeDirection),
  'shape_radius': value.shapeRadius,
  'shape_angle': value.shapeAngle,
  'shape_half_extents': _vector3Map(value.shapeHalfExtents),
  'shape_surface_only': value.shapeSurfaceOnly,
  'shape_hemisphere': value.shapeHemisphere,
  'bursts': [for (final burst in value.bursts) _particleBurstMap(burst)],
  if (value.acceleration != null)
    'acceleration': _vector3Map(value.acceleration!),
  if (value.dragCoefficient != null) 'drag_coefficient': value.dragCoefficient,
  if (value.sizeOverLife != null)
    'size_over_life': _particleFloatMap(value.sizeOverLife!),
  'color_over_life': [
    for (final stop in value.colorOverLife)
      {'time': stop.time, 'color': stop.color},
  ],
  if (value.flipbookFrames != null) 'flipbook_frames': value.flipbookFrames,
  if (value.flipbookFramesPerSecond != null)
    'flipbook_frames_per_second': value.flipbookFramesPerSecond,
  'flipbook_random_start': value.flipbookRandomStart,
  'turbulence_strength': value.turbulenceStrength,
  'turbulence_frequency': value.turbulenceFrequency,
  'turbulence_scroll': _vector3Map(value.turbulenceScroll),
  'turbulence_seed': value.turbulenceSeed,
};

SceneParticle3d _decodeSceneParticle(Object? raw) {
  final supplied = (raw as Map?)?.cast<Object?, Object?>() ?? const {};
  final data = <Object?, Object?>{
    'max_particles': 128,
    'rate': 10.0,
    'lifetime': 1.0,
    'shape': 'point',
    'color': '#ffffff',
    'size': .1,
    'modules': const <Object?>[],
    'looping': true,
    'duration': 5.0,
    'fixed_step': 1 / 60,
    'max_frame_time': .25,
    'prewarm': 0.0,
    'shape_direction': const {'x': 0.0, 'y': 1.0, 'z': 0.0},
    'shape_radius': .5,
    'shape_angle': .5,
    'shape_half_extents': const {'x': .5, 'y': .5, 'z': .5},
    'shape_surface_only': false,
    'shape_hemisphere': false,
    'bursts': const <Object?>[],
    'color_over_life': const <Object?>[],
    'flipbook_random_start': false,
    'turbulence_strength': 1.0,
    'turbulence_frequency': 1.0,
    'turbulence_scroll': const {'x': 0.0, 'y': 0.0, 'z': 0.0},
    'turbulence_seed': 1337,
    ...supplied,
  };
  final lifetime = (data['lifetime']! as num).toDouble();
  final size = (data['size']! as num).toDouble();
  final modules = [
    for (final module in _decodeObjectList(data['modules'])) module as String,
  ];
  return SceneParticle3d(
    maxParticles: (data['max_particles']! as num).toInt(),
    rate: (data['rate']! as num).toDouble(),
    lifetime: lifetime,
    shape: data['shape']! as String,
    color: data['color']! as String,
    size: size,
    modules: modules,
    lifetimeDistribution: _decodeParticleFloat(
      data['lifetime_distribution'],
      lifetime,
    ),
    startSpeed: _decodeParticleFloat(data['start_speed'], 1),
    startSize: _decodeParticleFloat(data['start_size'], size),
    startRotation: _decodeParticleFloat(data['start_rotation'], 0),
    startAngularVelocity: _decodeParticleFloat(
      data['start_angular_velocity'],
      0,
    ),
    gravity: data['gravity'] == null
        ? (modules.contains('gravity') ? Vector3(0, -9.8, 0) : Vector3.zero())
        : _decodeVector3(data['gravity']),
    looping: data['looping']! as bool,
    duration: (data['duration']! as num).toDouble(),
    fixedStep: (data['fixed_step']! as num).toDouble(),
    maxFrameTime: (data['max_frame_time']! as num).toDouble(),
    seed: (data['seed'] as num?)?.toInt(),
    prewarm: (data['prewarm']! as num).toDouble(),
    shapeDirection: _decodeVector3(data['shape_direction']),
    shapeRadius: (data['shape_radius']! as num).toDouble(),
    shapeAngle: (data['shape_angle']! as num).toDouble(),
    shapeHalfExtents: _decodeVector3(data['shape_half_extents']),
    shapeSurfaceOnly: data['shape_surface_only']! as bool,
    shapeHemisphere: data['shape_hemisphere']! as bool,
    bursts: [
      for (final burst in _decodeObjectList(data['bursts']))
        _decodeParticleBurst(burst),
    ],
    acceleration: data['acceleration'] == null
        ? null
        : _decodeVector3(data['acceleration']),
    dragCoefficient: (data['drag_coefficient'] as num?)?.toDouble(),
    sizeOverLife: data['size_over_life'] == null
        ? null
        : _decodeParticleFloat(data['size_over_life'], 1),
    colorOverLife: [
      for (final stop in _decodeObjectList(data['color_over_life']))
        _decodeParticleColorStop(stop),
    ],
    flipbookFrames: (data['flipbook_frames'] as num?)?.toInt(),
    flipbookFramesPerSecond: (data['flipbook_frames_per_second'] as num?)
        ?.toDouble(),
    flipbookRandomStart: data['flipbook_random_start']! as bool,
    turbulenceStrength: (data['turbulence_strength']! as num).toDouble(),
    turbulenceFrequency: (data['turbulence_frequency']! as num).toDouble(),
    turbulenceScroll: _decodeVector3(data['turbulence_scroll']),
    turbulenceSeed: (data['turbulence_seed']! as num).toInt(),
  );
}

Map<String, Object?> _particleFloatMap(SceneParticleFloat3d value) =>
    switch (value.kind) {
      SceneParticleFloatKind3d.constant => {
        'kind': 'constant',
        'value': value.value,
      },
      SceneParticleFloatKind3d.uniform => {
        'kind': 'uniform',
        'min': value.min,
        'max': value.max,
      },
      SceneParticleFloatKind3d.curve => {
        'kind': 'curve',
        'scale': value.scale,
        'keys': _particleCurveList(value.curve!),
      },
      SceneParticleFloatKind3d.uniformCurve => {
        'kind': 'uniform_curve',
        'min_keys': _particleCurveList(value.minCurve!),
        'max_keys': _particleCurveList(value.maxCurve!),
      },
    };

List<Map<String, double>> _particleCurveList(SceneParticleCurve3d value) => [
  for (final keyframe in value.keyframes)
    {'time': keyframe.time, 'value': keyframe.value},
];

SceneParticleFloat3d _decodeParticleFloat(Object? raw, double fallback) {
  if (raw == null) return SceneParticleFloat3d.constant(fallback);
  if (raw is num) return SceneParticleFloat3d.constant(raw.toDouble());
  final data = (raw as Map).cast<Object?, Object?>();
  return switch (data['kind']) {
    'uniform' => SceneParticleFloat3d.uniform(
      (data['min'] as num? ?? fallback).toDouble(),
      (data['max'] as num? ?? fallback).toDouble(),
    ),
    'curve' => SceneParticleFloat3d.curve(
      _decodeParticleCurve(data['keys']),
      scale: (data['scale'] as num? ?? 1).toDouble(),
    ),
    'uniform_curve' || 'uniformCurve' => SceneParticleFloat3d.uniformCurve(
      _decodeParticleCurve(data['min_keys']),
      _decodeParticleCurve(data['max_keys']),
    ),
    _ => SceneParticleFloat3d.constant(
      (data['value'] as num? ?? fallback).toDouble(),
    ),
  };
}

SceneParticleCurve3d _decodeParticleCurve(Object? raw) => SceneParticleCurve3d([
  for (final item in _decodeObjectList(raw))
    if ((item! as Map).cast<Object?, Object?>() case final data)
      SceneParticleKeyframe3d(
        (data['time'] as num? ?? 0).toDouble(),
        (data['value'] as num? ?? 0).toDouble(),
      ),
]);

List<Object?> _decodeObjectList(Object? raw) {
  if (raw == null) return const [];
  if (raw is List) return raw.cast<Object?>();
  if (raw is Map) {
    final entries = raw.entries.toList()
      ..sort((left, right) {
        final leftIndex = int.tryParse(left.key.toString()) ?? 0;
        final rightIndex = int.tryParse(right.key.toString()) ?? 0;
        return leftIndex.compareTo(rightIndex);
      });
    return [for (final entry in entries) entry.value];
  }
  throw ArgumentError.value(raw, 'value', 'Expected an array table');
}

Map<String, Object?> _particleBurstMap(SceneParticleBurst3d value) => {
  'time': value.time,
  'count': value.count,
  'interval': value.interval,
  if (value.cycles != null) 'cycles': value.cycles,
};

SceneParticleBurst3d _decodeParticleBurst(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneParticleBurst3d(
    time: (data['time'] as num? ?? 0).toDouble(),
    count: (data['count'] as num? ?? 0).toInt(),
    interval: (data['interval'] as num? ?? 0).toDouble(),
    cycles: (data['cycles'] as num?)?.toInt(),
  );
}

SceneParticleColorStop3d _decodeParticleColorStop(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneParticleColorStop3d(
    (data['time'] as num? ?? 0).toDouble(),
    data['color'] as String? ?? '#ffffff',
  );
}

ReflectedNativeComponent<SceneAsset3d> _sceneAssetBinding() =>
    ReflectedNativeComponent<SceneAsset3d>(
      name: 'scene_asset',
      schema: _renderSchema(
        const {
          'path': '',
          'kind': 'model',
          'apply_stage': false,
          'stream_all_lazy_subtrees': false,
          'lazy_subtrees': <Object?>[],
          'auto_play': true,
          'render_layer': 1,
          'raycastable': true,
          'animations': <Object?>[],
          'authored_animations': <Object?>[],
          'node_overrides': <Object?, Object?>{},
        },
        const {
          'path': {'type': 'string'},
          'kind': {'type': 'string'},
          'package': {'type': 'string'},
          'apply_stage': {'type': 'boolean'},
          'stream_all_lazy_subtrees': {'type': 'boolean'},
          'lazy_subtrees': {'type': 'table'},
          'source': {'type': 'string'},
          'subtree': {'type': 'string'},
          'material_variant': {'type': 'string'},
          'variant': {'type': 'string'},
          'animation': {'type': 'string'},
          'auto_play': {'type': 'boolean'},
          'render_layer': {'type': 'integer', 'min': 0},
          'raycastable': {'type': 'boolean'},
          'animations': {'type': 'table'},
          'authored_animations': {'type': 'table'},
          'node_overrides': {'type': 'table'},
        },
      ),
      encoder: (value) => {
        'path': value.path,
        'kind': value.kind.name,
        if (value.assetPackage != null) 'package': value.assetPackage,
        'apply_stage': value.applyStage,
        'stream_all_lazy_subtrees': value.streamAllLazySubtrees,
        'lazy_subtrees': List<String>.of(value.lazySubtrees),
        if (value.modelSource != null) 'source': value.modelSource,
        if (value.subtree != null) 'subtree': value.subtree,
        if (value.materialVariant != null)
          'material_variant': value.materialVariant,
        if (value.animation != null) 'animation': value.animation,
        'auto_play': value.autoPlay,
        'render_layer': value.renderLayer,
        'raycastable': value.raycastable,
        'animations': [
          for (final animation in value.animations)
            _sceneAnimationMap(animation),
        ],
        'authored_animations': [
          for (final animation in value.authoredAnimations)
            _sceneAuthoredAnimationMap(animation),
        ],
        'node_overrides': {
          for (final entry in value.nodeOverrides.entries)
            entry.key: _sceneNodeOverrideMap(entry.value),
        },
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'path': '',
          'kind': 'model',
          'apply_stage': false,
          'stream_all_lazy_subtrees': false,
          'lazy_subtrees': const <Object?>[],
          'auto_play': true,
          'render_layer': 1,
          'raycastable': true,
          'animations': const <Object?>[],
          'authored_animations': const <Object?>[],
          'node_overrides': const <Object?, Object?>{},
          ...?(raw as Map?),
        };
        return SceneAsset3d(
          data['path']! as String,
          kind: SceneAssetKind3d.values.byName(data['kind']! as String),
          assetPackage: data['package'] as String?,
          applyStage: data['apply_stage']! as bool,
          streamAllLazySubtrees: data['stream_all_lazy_subtrees']! as bool,
          lazySubtrees: [
            for (final subtree in _decodeObjectList(data['lazy_subtrees']))
              subtree as String,
          ],
          modelSource: data['source'] as String?,
          subtree: data['subtree'] as String?,
          materialVariant:
              data['material_variant'] as String? ?? data['variant'] as String?,
          animation: data['animation'] as String?,
          autoPlay: data['auto_play']! as bool,
          renderLayer: (data['render_layer']! as num).toInt(),
          raycastable: data['raycastable']! as bool,
          animations: [
            for (final animation in _decodeObjectList(data['animations']))
              _decodeSceneAnimation(animation),
          ],
          authoredAnimations: [
            for (final animation in _decodeObjectList(
              data['authored_animations'],
            ))
              _decodeSceneAuthoredAnimation(animation),
          ],
          nodeOverrides: _decodeSceneNodeOverrides(data['node_overrides']),
        );
      },
    );

Map<String, Object?> _sceneAnimationMap(SceneAnimation3d value) => {
  'name': value.name,
  'playing': value.playing,
  'loop': value.loop,
  'weight': value.weight,
  'speed': value.speed,
  'time': value.seekTime,
  'seek_revision': value.seekRevision,
};

SceneAnimation3d _decodeSceneAnimation(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneAnimation3d(
    data['name'] as String? ?? '',
    playing: data['playing'] as bool? ?? true,
    loop: data['loop'] as bool? ?? true,
    weight: (data['weight'] as num? ?? 1).toDouble(),
    speed: (data['speed'] as num? ?? 1).toDouble(),
    seekTime: (data['time'] as num? ?? 0).toDouble(),
    seekRevision: (data['seek_revision'] as num? ?? 0).toInt(),
  );
}

Map<String, Object?> _sceneAuthoredAnimationMap(
  SceneAuthoredAnimation3d value,
) => {
  'name': value.name,
  'revision': value.revision,
  'channels': [
    for (final channel in value.channels)
      {
        'node': channel.node,
        'property': channel.property.name,
        'keys': [
          for (var index = 0; index < channel.times.length; index++)
            {'time': channel.times[index], 'value': channel.values[index]},
        ],
      },
  ],
};

SceneAuthoredAnimation3d _decodeSceneAuthoredAnimation(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  return SceneAuthoredAnimation3d(
    data['name'] as String? ?? '',
    revision: (data['revision'] as num? ?? 0).toInt(),
    channels: [
      for (final rawChannel in _decodeObjectList(data['channels']))
        _decodeSceneAnimationChannel(rawChannel),
    ],
  );
}

SceneAnimationChannel3d _decodeSceneAnimationChannel(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  final keys = _decodeObjectList(data['keys']);
  return SceneAnimationChannel3d(
    node: data['node'] as String? ?? '',
    property: SceneAnimationProperty3d.values.byName(
      data['property'] as String? ?? 'translation',
    ),
    times: [
      for (final rawKey in keys)
        (((rawKey! as Map)['time'] as num?) ?? 0).toDouble(),
    ],
    values: [
      for (final rawKey in keys) _decodeNumberList((rawKey! as Map)['value']),
    ],
  );
}

Map<String, Object?> _sceneNodeOverrideMap(SceneModelNodeOverride3d value) => {
  if (value.visible != null) 'visible': value.visible,
  if (value.position != null) 'position': _vector3Map(value.position!),
  if (value.rotation != null)
    'rotation': [
      value.rotation!.x,
      value.rotation!.y,
      value.rotation!.z,
      value.rotation!.w,
    ],
  if (value.scale != null) 'scale': _vector3Map(value.scale!),
  if (value.morphWeights != null)
    'morph_weights': List<double>.of(value.morphWeights!),
};

Map<String, SceneModelNodeOverride3d> _decodeSceneNodeOverrides(Object? raw) =>
    {
      for (final entry in ((raw as Map?) ?? const {}).entries)
        entry.key.toString(): _decodeSceneNodeOverride(entry.value),
    };

SceneModelNodeOverride3d _decodeSceneNodeOverride(Object? raw) {
  final data = (raw! as Map).cast<Object?, Object?>();
  Quaternion? rotation;
  if (data['rotation'] != null) {
    rotation = _decodeQuaternion(data['rotation']);
  } else if (data['rotation_euler'] != null) {
    final euler = _decodeVector3(data['rotation_euler']);
    rotation = Quaternion.euler(euler.y, euler.x, euler.z);
  }
  return SceneModelNodeOverride3d(
    visible: data['visible'] as bool?,
    position: data['position'] == null
        ? null
        : _decodeVector3(data['position']),
    rotation: rotation,
    scale: data['scale'] == null ? null : _decodeVector3(data['scale']),
    morphWeights: data['morph_weights'] == null
        ? null
        : _decodeNumberList(data['morph_weights']),
  );
}

Quaternion _decodeQuaternion(Object? raw) {
  if (raw is List) {
    if (raw.length != 4) {
      throw ArgumentError.value(raw, 'rotation', 'Expected XYZW values');
    }
    return Quaternion(
      (raw[0] as num).toDouble(),
      (raw[1] as num).toDouble(),
      (raw[2] as num).toDouble(),
      (raw[3] as num).toDouble(),
    );
  }
  final data = (raw! as Map).cast<Object?, Object?>();
  return Quaternion(
    (data['x']! as num).toDouble(),
    (data['y']! as num).toDouble(),
    (data['z']! as num).toDouble(),
    (data['w']! as num).toDouble(),
  );
}

ReflectedNativeComponent<SceneEnvironment3d> _sceneEnvironmentBinding() =>
    ReflectedNativeComponent<SceneEnvironment3d>(
      name: 'scene_environment',
      schema: _renderSchema(
        const {
          'environment_asset_kind': 'auto',
          'environment_max_width': 4096,
          'environment_show_skybox': true,
          'environment_sky_blur': 0.0,
          'environment_rotation_y': 0.0,
          'fog': false,
          'ambient_occlusion': false,
          'global_illumination': false,
          'screen_space_reflections': false,
          'god_rays': false,
          'depth_of_field': false,
          'auto_exposure': false,
          'temporal_anti_aliasing': false,
          'exposure': 1.0,
          'environment_intensity': 1.0,
          'bloom': false,
          'bloom_intensity': .15,
          'lens_flare': false,
          'vignette': false,
          'chromatic_aberration': false,
          'film_grain': false,
          'tone_mapping': 'pbr_neutral',
          'agx_white': 16.29,
          'agx_contrast': 1.25,
          'highlight_thickness': 3.0,
          'color_grading': <Object?, Object?>{},
          'bloom_settings': <Object?, Object?>{},
          'lens_flare_settings': <Object?, Object?>{},
          'vignette_settings': <Object?, Object?>{},
          'chromatic_aberration_settings': <Object?, Object?>{},
          'film_grain_settings': <Object?, Object?>{},
          'taa_settings': <Object?, Object?>{},
          'fog_settings': <Object?, Object?>{},
          'ambient_occlusion_settings': <Object?, Object?>{},
          'screen_space_reflections_settings': <Object?, Object?>{},
          'global_illumination_settings': <Object?, Object?>{},
          'god_rays_settings': <Object?, Object?>{},
          'depth_of_field_settings': <Object?, Object?>{},
          'auto_exposure_settings': <Object?, Object?>{},
          'sky_settings': <Object?, Object?>{},
        },
        const {
          'environment_asset': {'type': 'string'},
          'sky_asset': {'type': 'string'},
          'environment_asset_kind': {'type': 'string'},
          'environment_max_width': {'type': 'integer', 'min': 1},
          'environment_diffuse_sh_asset': {'type': 'string'},
          'environment_show_skybox': {'type': 'boolean'},
          'environment_sky_blur': {'type': 'number'},
          'environment_rotation_y': {'type': 'number'},
          'fog': {'type': 'boolean'},
          'ambient_occlusion': {'type': 'boolean'},
          'global_illumination': {'type': 'boolean'},
          'screen_space_reflections': {'type': 'boolean'},
          'god_rays': {'type': 'boolean'},
          'depth_of_field': {'type': 'boolean'},
          'auto_exposure': {'type': 'boolean'},
          'temporal_anti_aliasing': {'type': 'boolean'},
          'exposure': {'type': 'number'},
          'environment_intensity': {'type': 'number'},
          'bloom': {'type': 'boolean'},
          'bloom_intensity': {'type': 'number'},
          'lens_flare': {'type': 'boolean'},
          'vignette': {'type': 'boolean'},
          'chromatic_aberration': {'type': 'boolean'},
          'film_grain': {'type': 'boolean'},
          'tone_mapping': {'type': 'string'},
          'agx_white': {'type': 'number'},
          'agx_contrast': {'type': 'number'},
          'highlight_thickness': {'type': 'number'},
          'color_grading': {'type': 'table'},
          'bloom_settings': {'type': 'table'},
          'lens_flare_settings': {'type': 'table'},
          'vignette_settings': {'type': 'table'},
          'chromatic_aberration_settings': {'type': 'table'},
          'film_grain_settings': {'type': 'table'},
          'taa_settings': {'type': 'table'},
          'fog_settings': {'type': 'table'},
          'ambient_occlusion_settings': {'type': 'table'},
          'screen_space_reflections_settings': {'type': 'table'},
          'global_illumination_settings': {'type': 'table'},
          'god_rays_settings': {'type': 'table'},
          'depth_of_field_settings': {'type': 'table'},
          'auto_exposure_settings': {'type': 'table'},
          'sky_settings': {'type': 'table'},
        },
      ),
      encoder: _sceneEnvironmentMap,
      decoder: _decodeSceneEnvironment,
    );

Map<String, Object?> _sceneEnvironmentMap(SceneEnvironment3d value) => {
  if (value.environmentAsset != null)
    'environment_asset': value.environmentAsset,
  if (value.skyAsset != null) 'sky_asset': value.skyAsset,
  'environment_asset_kind': value.environmentAssetKind.name,
  'environment_max_width': value.environmentMaxWidth,
  if (value.environmentDiffuseShAsset != null)
    'environment_diffuse_sh_asset': value.environmentDiffuseShAsset,
  'environment_show_skybox': value.environmentShowSkybox,
  'environment_sky_blur': value.environmentSkyBlur,
  'environment_rotation_y': value.environmentRotationY,
  'fog': value.fog,
  'ambient_occlusion': value.ambientOcclusion,
  'global_illumination': value.globalIllumination,
  'screen_space_reflections': value.screenSpaceReflections,
  'god_rays': value.godRays,
  'depth_of_field': value.depthOfField,
  'auto_exposure': value.autoExposure,
  'temporal_anti_aliasing': value.temporalAntiAliasing,
  'exposure': value.exposure,
  'environment_intensity': value.environmentIntensity,
  'bloom': value.bloom,
  'bloom_intensity': value.bloomIntensity,
  'lens_flare': value.lensFlare,
  'vignette': value.vignette,
  'chromatic_aberration': value.chromaticAberration,
  'film_grain': value.filmGrain,
  'tone_mapping': value.toneMapping == SceneToneMapping.pbrNeutral
      ? 'pbr_neutral'
      : value.toneMapping.name,
  'agx_white': value.agxWhite,
  'agx_contrast': value.agxContrast,
  'highlight_thickness': value.highlightThickness,
  'color_grading': {
    'enabled': value.colorGrading,
    if (value.colorGradingLutAsset != null)
      'lut_asset': value.colorGradingLutAsset,
    'lut_blend': value.colorGradingLutBlend,
    'brightness': value.brightness,
    'contrast': value.contrast,
    'saturation': value.saturation,
    'temperature': value.temperature,
    'tint': value.colorTint,
    'lift': _vector3Map(value.lift),
    'gamma': _vector3Map(value.gamma),
    'gain': _vector3Map(value.gain),
  },
  'bloom_settings': {
    'enabled': value.bloom,
    'intensity': value.bloomIntensity,
    'threshold': value.bloomThreshold,
    'scatter': value.bloomScatter,
  },
  'lens_flare_settings': {
    'enabled': value.lensFlare,
    'intensity': value.lensFlareIntensity,
    'ghost_count': value.lensFlareGhostCount,
    'ghost_spacing': value.lensFlareGhostSpacing,
    'halo_radius': value.lensFlareHaloRadius,
    'halo_intensity': value.lensFlareHaloIntensity,
    'chromatic_aberration': value.lensFlareChromaticAberration,
  },
  'vignette_settings': {
    'enabled': value.vignette,
    'intensity': value.vignetteIntensity,
    'radius': value.vignetteRadius,
    'smoothness': value.vignetteSmoothness,
  },
  'chromatic_aberration_settings': {
    'enabled': value.chromaticAberration,
    'intensity': value.chromaticAberrationIntensity,
  },
  'film_grain_settings': {
    'enabled': value.filmGrain,
    'intensity': value.filmGrainIntensity,
  },
  'taa_settings': _taaSettingsMap(value),
  'fog_settings': _fogSettingsMap(value.fogSettings),
  'ambient_occlusion_settings': _aoSettingsMap(value.ambientOcclusionSettings),
  'screen_space_reflections_settings': _ssrSettingsMap(
    value.screenSpaceReflectionsSettings,
  ),
  'global_illumination_settings': _giSettingsMap(
    value.globalIlluminationSettings,
  ),
  'god_rays_settings': _godRaysSettingsMap(value.godRaysSettings),
  'depth_of_field_settings': _dofSettingsMap(value.depthOfFieldSettings),
  'auto_exposure_settings': _autoExposureSettingsMap(
    value.autoExposureSettings,
  ),
  'sky_settings': _skySettingsMap(value.skySettings),
};

Map<String, Object?> _taaSettingsMap(SceneEnvironment3d value) => {
  'jitter_sequence_length': value.taaJitterSequenceLength,
  'jitter_scale': value.taaJitterScale,
  'minimum_current_weight': value.taaMinimumCurrentWeight,
  'variance_gamma': value.taaVarianceGamma,
  'sharpness': value.taaSharpness,
  'object_motion': value.taaObjectMotion,
  'skinned_motion': value.taaSkinnedMotion,
};

Map<String, Object?> _fogSettingsMap(SceneFogSettings3d value) => {
  'enabled': value.enabled,
  'mode': value.mode == SceneFogMode.exponentialSquared
      ? 'exponential_squared'
      : value.mode.name,
  'color': _vector3Map(value.color),
  'sky_color_influence': value.skyColorInfluence,
  'density': value.density,
  'start': value.start,
  'end': value.end,
  'max_opacity': value.maxOpacity,
  'cutoff_distance': value.cutoffDistance,
  'height': value.height,
  'height_falloff': value.heightFalloff,
  'sun_in_scatter': value.sunInScatter,
  'sun_in_scatter_exponent': value.sunInScatterExponent,
};

Map<String, Object?> _aoSettingsMap(SceneAmbientOcclusionSettings3d value) => {
  'enabled': value.enabled,
  'method': value.method == SceneAoMethod.groundTruth
      ? 'ground_truth'
      : 'obscurance',
  'radius': value.radius,
  'intensity': value.intensity,
  'power': value.power,
  'detail': value.detail,
  'bias': value.bias,
  'horizon_angle': value.horizonAngle,
  'direct_light_affect': value.directLightAffect,
  'multi_bounce': value.multiBounce,
  'sample_count': value.sampleCount,
  'slice_count': value.sliceCount,
  'steps_per_slice': value.stepsPerSlice,
  'indirect_light': value.indirectLight,
  'visibility_bitmask': value.visibilityBitmask,
  'thickness': value.thickness,
  'thickness_heuristic': value.thicknessHeuristic,
  'bent_normals': value.bentNormals,
  'half_resolution': value.halfResolution,
  'depth_mip_chain': value.depthMipChain,
  'specular_mode': value.specularMode == SceneSpecularAoMode.bentCone
      ? 'bent_cone'
      : value.specularMode.name,
};

Map<String, Object?> _ssrSettingsMap(
  SceneScreenSpaceReflectionsSettings3d value,
) => {
  'enabled': value.enabled,
  'intensity': value.intensity,
  'max_distance': value.maxDistance,
  'thickness': value.thickness,
  'stride': value.stride,
  'max_steps': value.maxSteps,
  'blur': value.blur,
  'distance_fade_start': value.distanceFadeStart,
  'resolution_scale': value.resolutionScale,
  'debug_view': switch (value.debugView) {
    SceneSsrDebugView.reflectedUv => 'reflected_uv',
    SceneSsrDebugView.hitMask => 'hit_mask',
    _ => value.debugView.name,
  },
};

Map<String, Object?> _giSettingsMap(SceneGlobalIlluminationSettings3d value) =>
    {
      'enabled': value.enabled,
      'volume_mode': switch (value.volumeMode) {
        SceneGiVolumeMode.fitScene => 'fit_scene',
        SceneGiVolumeMode.followCamera => 'follow_camera',
        SceneGiVolumeMode.component => 'component',
      },
      'resolution': _vector3Map(value.resolution),
      'extents': _vector3Map(value.extents),
      'intensity': value.intensity,
      'hysteresis': value.hysteresis,
      'shadow_bias': value.shadowBias,
      'visibility': value.visibility,
      'visibility_bias': value.visibilityBias,
      'probe_update_budget': value.probeUpdateBudget,
      'injection_resolution': value.injectionResolution.name,
      'firefly_clamp': value.fireflyClamp,
      'emissive_boost': value.emissiveBoost,
      'update_when_idle_only': value.updateWhenIdleOnly,
      'bake_only': value.bakeOnly,
    };

Map<String, Object?> _godRaysSettingsMap(SceneGodRaysSettings3d value) => {
  'enabled': value.enabled,
  'intensity': value.intensity,
  'density': value.density,
  'anisotropy': value.anisotropy,
  'step_count': value.stepCount,
  'max_distance': value.maxDistance,
  'jitter': value.jitter,
  'color': _vector3Map(value.color),
};

Map<String, Object?> _dofSettingsMap(SceneDepthOfFieldSettings3d value) => {
  'enabled': value.enabled,
  'focus_distance': value.focusDistance,
  'f_stop': value.fStop,
  'focal_length': value.focalLength,
  'sensor_height': value.sensorHeight,
  'blur_scale': value.blurScale,
  'max_foreground_blur': value.maxForegroundBlur,
  'max_background_blur': value.maxBackgroundBlur,
  'blade_count': value.bladeCount,
  'blade_rotation': value.bladeRotation,
  'blade_curvature': value.bladeCurvature,
  'quality': value.quality.name,
};

Map<String, Object?> _autoExposureSettingsMap(
  SceneAutoExposureSettings3d value,
) => {
  'enabled': value.enabled,
  'strength': value.strength,
  'compensation': value.compensation,
  'min_ev': value.minEv,
  'max_ev': value.maxEv,
  'speed_up': value.speedUp,
  'speed_down': value.speedDown,
  'reset_revision': value.resetRevision,
};

Map<String, Object?> _skySettingsMap(SceneSkySettings3d value) => {
  'kind': value.kind.name,
  'zenith_color': value.zenithColor,
  'horizon_color': value.horizonColor,
  'ground_color': value.groundColor,
  'sun_direction': _vector3Map(value.sunDirection),
  'sun_color': value.sunColor,
  'sun_sharpness': value.sunSharpness,
  'sun_angular_radius': value.sunAngularRadius,
  'rayleigh_coefficient': value.rayleighCoefficient,
  'rayleigh_color': value.rayleighColor,
  'mie_coefficient': value.mieCoefficient,
  'mie_eccentricity': value.mieEccentricity,
  'mie_color': value.mieColor,
  'turbidity': value.turbidity,
  'energy': value.energy,
  'visible': value.visible,
  'light_environment': value.lightEnvironment,
  'refresh': value.refresh == SceneSkyRefresh.everyFrame
      ? 'every_frame'
      : value.refresh.name,
  'refresh_interval': value.refreshInterval.inMicroseconds / 1000000,
  'face_resolution': value.faceResolution,
  'equirect_width': value.equirectWidth,
  'sun_light': value.sunLight,
  'sun_casts_shadows': value.sunCastsShadows,
  'sun_intensity_scale': value.sunIntensityScale,
  'sun_priority': value.sunPriority,
  'shadow_softness': value.shadowSoftness,
  'shadow_max_distance': value.shadowMaxDistance,
  'shadow_cascade_count': value.shadowCascadeCount,
  'shadow_map_resolution': value.shadowMapResolution,
  'contact_shadows': value.contactShadows,
  'contact_shadow_distance': value.contactShadowDistance,
  'invalidation_revision': value.invalidationRevision,
};

SceneEnvironment3d _decodeSceneEnvironment(Object? raw) {
  final data = (raw as Map?)?.cast<Object?, Object?>() ?? const {};
  final grading = _envMap(data['color_grading']);
  final bloom = _envMap(data['bloom_settings']);
  final flare = _envMap(data['lens_flare_settings']);
  final vignette = _envMap(data['vignette_settings']);
  final chromatic = _envMap(data['chromatic_aberration_settings']);
  final grain = _envMap(data['film_grain_settings']);
  final taa = _envMap(data['taa_settings']);
  final fog = _envMap(data['fog_settings']);
  final ao = _envMap(data['ambient_occlusion_settings']);
  final ssr = _envMap(data['screen_space_reflections_settings']);
  final gi = _envMap(data['global_illumination_settings']);
  final rays = _envMap(data['god_rays_settings']);
  final dof = _envMap(data['depth_of_field_settings']);
  final autoExposure = _envMap(data['auto_exposure_settings']);
  final sky = _envMap(data['sky_settings']);
  return SceneEnvironment3d(
    environmentAsset: data['environment_asset'] as String?,
    skyAsset: data['sky_asset'] as String?,
    environmentAssetKind: SceneEnvironmentAssetKind.values.byName(
      data['environment_asset_kind'] as String? ?? 'auto',
    ),
    environmentMaxWidth: _envInt(data, 'environment_max_width', 4096),
    environmentDiffuseShAsset: data['environment_diffuse_sh_asset'] as String?,
    environmentShowSkybox: _envBool(data, 'environment_show_skybox', true),
    environmentSkyBlur: _envNumber(data, 'environment_sky_blur', 0),
    environmentRotationY: _envNumber(data, 'environment_rotation_y', 0),
    fog: _envBool(data, 'fog', false),
    ambientOcclusion: _envBool(data, 'ambient_occlusion', false),
    globalIllumination: _envBool(data, 'global_illumination', false),
    screenSpaceReflections: _envBool(data, 'screen_space_reflections', false),
    godRays: _envBool(data, 'god_rays', false),
    depthOfField: _envBool(data, 'depth_of_field', false),
    autoExposure: _envBool(data, 'auto_exposure', false),
    temporalAntiAliasing: _envBool(data, 'temporal_anti_aliasing', false),
    exposure: _envNumber(data, 'exposure', 1),
    environmentIntensity: _envNumber(data, 'environment_intensity', 1),
    bloom: _envBool(data, 'bloom', false) || _envBool(bloom, 'enabled', false),
    bloomIntensity: bloom.containsKey('intensity')
        ? _envNumber(bloom, 'intensity', .15)
        : _envNumber(data, 'bloom_intensity', .15),
    lensFlare:
        _envBool(data, 'lens_flare', false) ||
        _envBool(flare, 'enabled', false),
    vignette:
        _envBool(data, 'vignette', false) ||
        _envBool(vignette, 'enabled', false),
    chromaticAberration:
        _envBool(data, 'chromatic_aberration', false) ||
        _envBool(chromatic, 'enabled', false),
    filmGrain:
        _envBool(data, 'film_grain', false) ||
        _envBool(grain, 'enabled', false),
    toneMapping: _decodeToneMapping(data['tone_mapping'] as String?),
    agxWhite: _envNumber(data, 'agx_white', 16.29),
    agxContrast: _envNumber(data, 'agx_contrast', 1.25),
    colorGrading:
        data['color_grading'] == true || _envBool(grading, 'enabled', false),
    colorGradingLutAsset: grading['lut_asset'] as String?,
    colorGradingLutBlend: _envNumber(grading, 'lut_blend', 1),
    brightness: _envNumber(grading, 'brightness', 1),
    contrast: _envNumber(grading, 'contrast', 1),
    saturation: _envNumber(grading, 'saturation', 1),
    temperature: _envNumber(grading, 'temperature', 0),
    colorTint: _envNumber(grading, 'tint', 0),
    lift: _envVector(grading, 'lift', Vector3.zero()),
    gamma: _envVector(grading, 'gamma', Vector3.all(1)),
    gain: _envVector(grading, 'gain', Vector3.all(1)),
    bloomThreshold: _envNumber(bloom, 'threshold', 1),
    bloomScatter: _envNumber(bloom, 'scatter', .7),
    lensFlareIntensity: _envNumber(flare, 'intensity', 1),
    lensFlareGhostCount: _envInt(flare, 'ghost_count', 4),
    lensFlareGhostSpacing: _envNumber(flare, 'ghost_spacing', .3),
    lensFlareHaloRadius: _envNumber(flare, 'halo_radius', .35),
    lensFlareHaloIntensity: _envNumber(flare, 'halo_intensity', 1),
    lensFlareChromaticAberration: _envNumber(
      flare,
      'chromatic_aberration',
      .005,
    ),
    vignetteIntensity: _envNumber(vignette, 'intensity', .5),
    vignetteRadius: _envNumber(vignette, 'radius', .75),
    vignetteSmoothness: _envNumber(vignette, 'smoothness', .5),
    chromaticAberrationIntensity: _envNumber(chromatic, 'intensity', .2),
    filmGrainIntensity: _envNumber(grain, 'intensity', .3),
    taaJitterSequenceLength: _envInt(taa, 'jitter_sequence_length', 11),
    taaJitterScale: _envNumber(taa, 'jitter_scale', .46),
    taaMinimumCurrentWeight: _envNumber(taa, 'minimum_current_weight', .15),
    taaVarianceGamma: _envNumber(taa, 'variance_gamma', 1.2),
    taaSharpness: _envNumber(taa, 'sharpness', .15),
    taaObjectMotion: _envBool(taa, 'object_motion', false),
    taaSkinnedMotion: _envBool(taa, 'skinned_motion', false),
    highlightThickness: _envNumber(data, 'highlight_thickness', 3),
    fogSettings: _decodeFogSettings(fog),
    ambientOcclusionSettings: _decodeAoSettings(ao),
    screenSpaceReflectionsSettings: _decodeSsrSettings(ssr),
    globalIlluminationSettings: _decodeGiSettings(gi),
    godRaysSettings: _decodeGodRaysSettings(rays),
    depthOfFieldSettings: _decodeDofSettings(dof),
    autoExposureSettings: _decodeAutoExposureSettings(autoExposure),
    skySettings: _decodeSkySettings(sky),
  );
}

Map<Object?, Object?> _envMap(Object? raw) =>
    (raw as Map?)?.cast<Object?, Object?>() ?? <Object?, Object?>{};

double _envNumber(Map<Object?, Object?> data, String key, double fallback) =>
    (data[key] as num?)?.toDouble() ?? fallback;

int _envInt(Map<Object?, Object?> data, String key, int fallback) =>
    (data[key] as num?)?.round() ?? fallback;

bool _envBool(Map<Object?, Object?> data, String key, bool fallback) =>
    data[key] as bool? ?? fallback;

Vector3 _envVector(Map<Object?, Object?> data, String key, Vector3 fallback) =>
    data[key] == null ? fallback : _decodeVector3(data[key]);

SceneToneMapping _decodeToneMapping(String? value) => switch (value) {
  null || 'pbr_neutral' || 'pbrNeutral' => SceneToneMapping.pbrNeutral,
  _ => SceneToneMapping.values.byName(value),
};

SceneFogSettings3d _decodeFogSettings(Map<Object?, Object?> data) =>
    SceneFogSettings3d(
      enabled: _envBool(data, 'enabled', false),
      mode: switch (data['mode']) {
        'exponential_squared' ||
        'exponentialSquared' => SceneFogMode.exponentialSquared,
        null => SceneFogMode.exponential,
        final String value => SceneFogMode.values.byName(value),
        _ => SceneFogMode.exponential,
      },
      color: _envVector(data, 'color', Vector3(.6, .7, .8)),
      skyColorInfluence: _envNumber(data, 'sky_color_influence', 0),
      density: _envNumber(data, 'density', .02),
      start: _envNumber(data, 'start', 0),
      end: _envNumber(data, 'end', 200),
      maxOpacity: _envNumber(data, 'max_opacity', 1),
      cutoffDistance: _envNumber(data, 'cutoff_distance', 0),
      height: _envNumber(data, 'height', 0),
      heightFalloff: _envNumber(data, 'height_falloff', 0),
      sunInScatter: _envNumber(data, 'sun_in_scatter', 0),
      sunInScatterExponent: _envNumber(data, 'sun_in_scatter_exponent', 8),
    );

SceneAmbientOcclusionSettings3d _decodeAoSettings(Map<Object?, Object?> data) =>
    SceneAmbientOcclusionSettings3d(
      enabled: _envBool(data, 'enabled', false),
      method: switch (data['method']) {
        'ground_truth' || 'groundTruth' => SceneAoMethod.groundTruth,
        _ => SceneAoMethod.obscurance,
      },
      radius: _envNumber(data, 'radius', .33),
      intensity: _envNumber(data, 'intensity', 1),
      power: _envNumber(data, 'power', 1.5),
      detail: _envNumber(data, 'detail', .5),
      bias: _envNumber(data, 'bias', .07),
      horizonAngle: _envNumber(data, 'horizon_angle', .06),
      directLightAffect: _envNumber(data, 'direct_light_affect', 0),
      multiBounce: _envNumber(data, 'multi_bounce', 0),
      sampleCount: _envInt(data, 'sample_count', 16),
      sliceCount: _envInt(data, 'slice_count', 3),
      stepsPerSlice: _envInt(data, 'steps_per_slice', 3),
      indirectLight: _envNumber(data, 'indirect_light', 0),
      visibilityBitmask: _envBool(data, 'visibility_bitmask', false),
      thickness: _envNumber(data, 'thickness', .5),
      thicknessHeuristic: _envNumber(data, 'thickness_heuristic', .004),
      bentNormals: _envBool(data, 'bent_normals', false),
      halfResolution: _envBool(data, 'half_resolution', true),
      depthMipChain: _envBool(data, 'depth_mip_chain', false),
      specularMode: switch (data['specular_mode']) {
        'simple' => SceneSpecularAoMode.simple,
        'bent_cone' || 'bentCone' => SceneSpecularAoMode.bentCone,
        _ => SceneSpecularAoMode.none,
      },
    );

SceneScreenSpaceReflectionsSettings3d _decodeSsrSettings(
  Map<Object?, Object?> data,
) => SceneScreenSpaceReflectionsSettings3d(
  enabled: _envBool(data, 'enabled', false),
  intensity: _envNumber(data, 'intensity', 1),
  maxDistance: _envNumber(data, 'max_distance', 24.4),
  thickness: _envNumber(data, 'thickness', .46),
  stride: _envNumber(data, 'stride', 9),
  maxSteps: _envInt(data, 'max_steps', 90),
  blur: _envNumber(data, 'blur', .3),
  distanceFadeStart: _envNumber(data, 'distance_fade_start', 0),
  resolutionScale: _envNumber(data, 'resolution_scale', 1),
  debugView: switch (data['debug_view']) {
    'reflected_uv' || 'reflectedUv' => SceneSsrDebugView.reflectedUv,
    'hit_mask' || 'hitMask' => SceneSsrDebugView.hitMask,
    null => SceneSsrDebugView.composite,
    final String value => SceneSsrDebugView.values.byName(value),
    _ => SceneSsrDebugView.composite,
  },
);

SceneGlobalIlluminationSettings3d _decodeGiSettings(
  Map<Object?, Object?> data,
) => SceneGlobalIlluminationSettings3d(
  enabled: _envBool(data, 'enabled', false),
  volumeMode: switch (data['volume_mode']) {
    'fit_scene' || 'fitScene' => SceneGiVolumeMode.fitScene,
    'component' => SceneGiVolumeMode.component,
    _ => SceneGiVolumeMode.followCamera,
  },
  resolution: _envVector(data, 'resolution', Vector3(16, 8, 16)),
  extents: _envVector(data, 'extents', Vector3(20, 10, 20)),
  intensity: _envNumber(data, 'intensity', 1),
  hysteresis: _envNumber(data, 'hysteresis', .95),
  shadowBias: _envNumber(data, 'shadow_bias', .3),
  visibility: _envNumber(data, 'visibility', .7),
  visibilityBias: _envNumber(data, 'visibility_bias', .08),
  probeUpdateBudget: _envInt(data, 'probe_update_budget', 0),
  injectionResolution: switch (data['injection_resolution']) {
    null => SceneGiInjectionResolution.eighth,
    final String value => SceneGiInjectionResolution.values.byName(value),
    _ => SceneGiInjectionResolution.eighth,
  },
  fireflyClamp: _envNumber(data, 'firefly_clamp', 8),
  emissiveBoost: _envNumber(data, 'emissive_boost', 1),
  updateWhenIdleOnly: _envBool(data, 'update_when_idle_only', false),
  bakeOnly: _envBool(data, 'bake_only', false),
);

SceneGodRaysSettings3d _decodeGodRaysSettings(Map<Object?, Object?> data) =>
    SceneGodRaysSettings3d(
      enabled: _envBool(data, 'enabled', false),
      intensity: _envNumber(data, 'intensity', 1),
      density: _envNumber(data, 'density', .5),
      anisotropy: _envNumber(data, 'anisotropy', .7),
      stepCount: _envInt(data, 'step_count', 24),
      maxDistance: _envNumber(data, 'max_distance', 200),
      jitter: _envNumber(data, 'jitter', 1),
      color: _envVector(data, 'color', Vector3.all(1)),
    );

SceneDepthOfFieldSettings3d _decodeDofSettings(Map<Object?, Object?> data) =>
    SceneDepthOfFieldSettings3d(
      enabled: _envBool(data, 'enabled', false),
      focusDistance: _envNumber(data, 'focus_distance', 10),
      fStop: _envNumber(data, 'f_stop', 2.8),
      focalLength: _envNumber(data, 'focal_length', 0),
      sensorHeight: _envNumber(data, 'sensor_height', .024),
      blurScale: _envNumber(data, 'blur_scale', 1),
      maxForegroundBlur: _envNumber(data, 'max_foreground_blur', 24),
      maxBackgroundBlur: _envNumber(data, 'max_background_blur', 32),
      bladeCount: _envInt(data, 'blade_count', 0),
      bladeRotation: _envNumber(data, 'blade_rotation', 0),
      bladeCurvature: _envNumber(data, 'blade_curvature', 0),
      quality: switch (data['quality']) {
        null => SceneDofQuality.medium,
        final String value => SceneDofQuality.values.byName(value),
        _ => SceneDofQuality.medium,
      },
    );

SceneAutoExposureSettings3d _decodeAutoExposureSettings(
  Map<Object?, Object?> data,
) {
  return SceneAutoExposureSettings3d(
    enabled: _envBool(data, 'enabled', false),
    strength: _envNumber(data, 'strength', .55),
    compensation: _envNumber(data, 'compensation', 0),
    minEv: _envNumber(data, 'min_ev', -4),
    maxEv: _envNumber(data, 'max_ev', 4),
    speedUp: _envNumber(data, 'speed_up', 3),
    speedDown: _envNumber(data, 'speed_down', 1),
  )..resetRevision = _envInt(data, 'reset_revision', 0);
}

SceneSkySettings3d _decodeSkySettings(Map<Object?, Object?> data) {
  return SceneSkySettings3d(
    kind: switch (data['kind']) {
      null => SceneSkyKind.none,
      final String value => SceneSkyKind.values.byName(value),
      _ => SceneSkyKind.none,
    },
    zenithColor: data['zenith_color'] as String? ?? '#0d2e8c',
    horizonColor: data['horizon_color'] as String? ?? '#739ee6',
    groundColor: data['ground_color'] as String? ?? '#29231f',
    sunDirection: _envVector(data, 'sun_direction', Vector3(.4, .5, .6)),
    sunColor: data['sun_color'] as String? ?? '#fff0cc',
    sunSharpness: _envNumber(data, 'sun_sharpness', 400),
    sunAngularRadius: _envNumber(data, 'sun_angular_radius', .0175),
    rayleighCoefficient: _envNumber(data, 'rayleigh_coefficient', 2),
    rayleighColor: data['rayleigh_color'] as String? ?? '#426994',
    mieCoefficient: _envNumber(data, 'mie_coefficient', .005),
    mieEccentricity: _envNumber(data, 'mie_eccentricity', .8),
    mieColor: data['mie_color'] as String? ?? '#b0bacf',
    turbidity: _envNumber(data, 'turbidity', 10),
    energy: _envNumber(data, 'energy', 1),
    visible: _envBool(data, 'visible', true),
    lightEnvironment: _envBool(data, 'light_environment', true),
    refresh: switch (data['refresh']) {
      'every_frame' || 'everyFrame' => SceneSkyRefresh.everyFrame,
      null => SceneSkyRefresh.manual,
      final String value => SceneSkyRefresh.values.byName(value),
      _ => SceneSkyRefresh.manual,
    },
    refreshInterval: Duration(
      microseconds: (_envNumber(data, 'refresh_interval', 1) * 1000000).round(),
    ),
    faceResolution: _envInt(data, 'face_resolution', 128),
    equirectWidth: _envInt(data, 'equirect_width', 512),
    sunLight: _envBool(data, 'sun_light', true),
    sunCastsShadows: _envBool(data, 'sun_casts_shadows', true),
    sunIntensityScale: _envNumber(data, 'sun_intensity_scale', 1),
    sunPriority: _envInt(data, 'sun_priority', 0),
    shadowSoftness: _envNumber(data, 'shadow_softness', .08),
    shadowMaxDistance: _envNumber(data, 'shadow_max_distance', 150),
    shadowCascadeCount: _envInt(data, 'shadow_cascade_count', 4),
    shadowMapResolution: _envInt(data, 'shadow_map_resolution', 1024),
    contactShadows: _envBool(data, 'contact_shadows', false),
    contactShadowDistance: _envNumber(data, 'contact_shadow_distance', .3),
  )..invalidationRevision = _envInt(data, 'invalidation_revision', 0);
}

String _materialKindName(SceneMaterialKind value) => switch (value) {
  SceneMaterialKind.physicallyBased => 'physically_based',
  SceneMaterialKind.shadowCatcher => 'shadow_catcher',
  _ => value.name,
};

SceneMaterialKind _materialKind(String value) => switch (value) {
  'physically_based' || 'physicallyBased' => SceneMaterialKind.physicallyBased,
  'shadow_catcher' || 'shadowCatcher' => SceneMaterialKind.shadowCatcher,
  _ => SceneMaterialKind.values.byName(value),
};

String _textureAddressModeName(SceneTextureAddressMode3d value) =>
    switch (value) {
      SceneTextureAddressMode3d.clampToEdge => 'clamp_to_edge',
      SceneTextureAddressMode3d.mirrorRepeat => 'mirror_repeat',
      _ => value.name,
    };

SceneTextureAddressMode3d _textureAddressMode(String value) => switch (value) {
  'clamp_to_edge' || 'clampToEdge' => SceneTextureAddressMode3d.clampToEdge,
  'mirror' ||
  'mirror_repeat' ||
  'mirrorRepeat' => SceneTextureAddressMode3d.mirrorRepeat,
  _ => SceneTextureAddressMode3d.values.byName(value),
};

String _renderUpdatePolicyName(SceneRenderUpdatePolicy value) =>
    value == SceneRenderUpdatePolicy.everyFrame ? 'every_frame' : value.name;

SceneRenderUpdatePolicy _renderUpdatePolicy(String value) => switch (value) {
  'every_frame' || 'everyFrame' => SceneRenderUpdatePolicy.everyFrame,
  _ => SceneRenderUpdatePolicy.values.byName(value),
};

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
          renderPolicy == null &&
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
