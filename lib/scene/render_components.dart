import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'environment_assets.dart';

/// Serializable gameplay-side descriptions realized by a scene backend.
/// These contain no Flutter, GPU, geometry, or material instances.
enum ScenePrimitive {
  box,
  sphere,
  icosphere,
  plane,
  cylinder,
  capsule,
  torus,
  disc,
  ring,
  wedge,
}

enum SceneMaterialKind {
  unlit,
  physicallyBased,
  sprite,
  shadowCatcher,
  shader,
  fmat,
}

enum SceneAlphaMode { opaque, mask, blend }

enum SceneSpriteBlendMode { alpha, additive }

enum SceneShadowCatcherMode { live, baked }

enum SceneMeshTopology { triangles, triangleStrip, lines, lineStrip, points }

/// Renderer scheduling and lighting policy shared by every visual component
/// attached to an entity.
class SceneRenderPolicy3d {
  SceneRenderPolicy3d({
    this.frustumCulled = true,
    this.lightChannelMask = 0xFF,
    this.shadowStatic = false,
    this.castsShadows = true,
    this.recursive = true,
  }) {
    if (lightChannelMask < 0 || lightChannelMask > 0xFF) {
      throw RangeError.range(lightChannelMask, 0, 0xFF, 'lightChannelMask');
    }
  }

  bool frustumCulled;
  int lightChannelMask;
  bool shadowStatic;
  bool castsShadows;
  bool recursive;
}

class SceneVertexAttribute3d {
  SceneVertexAttribute3d({required this.components, required List<double> data})
    : data = List<double>.from(data) {
    if (components < 1 || components > 4) {
      throw ArgumentError.value(
        components,
        'components',
        'must be 1 through 4',
      );
    }
  }

  int components;
  final List<double> data;
}

class SceneMorphTarget3d {
  SceneMorphTarget3d({
    this.name = '',
    required List<double> positionDeltas,
    List<double>? normalDeltas,
    List<double>? tangentDeltas,
    this.defaultWeight = 0,
  }) : positionDeltas = List<double>.from(positionDeltas),
       normalDeltas = normalDeltas == null
           ? null
           : List<double>.from(normalDeltas),
       tangentDeltas = tangentDeltas == null
           ? null
           : List<double>.from(tangentDeltas);

  String name;
  final List<double> positionDeltas;
  final List<double>? normalDeltas;
  final List<double>? tangentDeltas;
  double defaultWeight;
}

/// Arbitrary structure-of-arrays mesh data authored by gameplay or Lua.
class SceneProceduralMesh3d {
  SceneProceduralMesh3d({
    required List<double> positions,
    List<double>? normals,
    List<double>? texCoords,
    List<double>? texCoords1,
    List<double>? colors,
    List<double>? tangents,
    List<int>? indices,
    this.topology = SceneMeshTopology.triangles,
    this.dynamic = false,
    this.visible = true,
    this.renderLayer = 1,
    this.raycastable = true,
    Map<String, SceneVertexAttribute3d>? attributes,
    List<SceneMorphTarget3d>? morphTargets,
    List<double>? morphWeights,
    this.revision = 0,
  }) : positions = List<double>.from(positions),
       normals = normals == null ? null : List<double>.from(normals),
       texCoords = texCoords == null ? null : List<double>.from(texCoords),
       texCoords1 = texCoords1 == null ? null : List<double>.from(texCoords1),
       colors = colors == null ? null : List<double>.from(colors),
       tangents = tangents == null ? null : List<double>.from(tangents),
       indices = indices == null ? null : List<int>.from(indices),
       attributes = attributes ?? <String, SceneVertexAttribute3d>{},
       morphTargets = morphTargets ?? <SceneMorphTarget3d>[],
       morphWeights = morphWeights == null
           ? null
           : List<double>.from(morphWeights) {
    if (this.positions.length % 3 != 0) {
      throw ArgumentError('positions must contain one XYZ triple per vertex');
    }
    final vertices = this.positions.length ~/ 3;
    void expectLength(String name, List<double>? values, int components) {
      if (values != null && values.length != vertices * components) {
        throw ArgumentError(
          '$name has ${values.length} values; expected ${vertices * components}',
        );
      }
    }

    expectLength('normals', this.normals, 3);
    expectLength('texCoords', this.texCoords, 2);
    expectLength('texCoords1', this.texCoords1, 2);
    expectLength('colors', this.colors, 4);
    expectLength('tangents', this.tangents, 4);
    for (final entry in this.attributes.entries) {
      expectLength(entry.key, entry.value.data, entry.value.components);
    }
    for (final target in this.morphTargets) {
      expectLength('morph position deltas', target.positionDeltas, 3);
      expectLength('morph normal deltas', target.normalDeltas, 3);
      expectLength('morph tangent deltas', target.tangentDeltas, 3);
    }
    for (final index in this.indices ?? const <int>[]) {
      if (index < 0 || index >= vertices) {
        throw RangeError.range(index, 0, vertices - 1, 'indices');
      }
    }
  }

  final List<double> positions;
  final List<double>? normals;
  final List<double>? texCoords;
  final List<double>? texCoords1;
  final List<double>? colors;
  final List<double>? tangents;
  final List<int>? indices;
  SceneMeshTopology topology;
  bool dynamic;
  bool visible;
  int renderLayer;
  bool raycastable;
  final Map<String, SceneVertexAttribute3d> attributes;
  final List<SceneMorphTarget3d> morphTargets;
  final List<double>? morphWeights;
  int revision;

  void markDirty() => revision++;
}

enum SceneTextureFilter3d { nearest, linear }

enum SceneTextureMipFilter3d { nearest, linear }

enum SceneTextureAddressMode3d { repeat, clampToEdge, mirrorRepeat }

/// Sampling policy for a cooked static texture asset.
class SceneTextureSampling3d {
  const SceneTextureSampling3d({
    this.mipmaps = true,
    this.minFilter = SceneTextureFilter3d.linear,
    this.magFilter = SceneTextureFilter3d.linear,
    this.mipFilter = SceneTextureMipFilter3d.linear,
    this.maxAnisotropy = 8,
    this.addressMode = SceneTextureAddressMode3d.repeat,
  }) : assert(maxAnisotropy >= 1);

  final bool mipmaps;
  final SceneTextureFilter3d minFilter;
  final SceneTextureFilter3d magFilter;
  final SceneTextureMipFilter3d mipFilter;
  final int maxAnisotropy;
  final SceneTextureAddressMode3d addressMode;
}

/// One tile in a uniform, padded texture atlas.
class SceneTextureAtlasTile3d {
  SceneTextureAtlasTile3d({
    required this.columns,
    required this.rows,
    required this.tileSize,
    required this.index,
    this.padding = 0,
  }) {
    if (columns <= 0 || rows <= 0 || tileSize <= 0 || padding < 0) {
      throw ArgumentError('Atlas dimensions must be positive');
    }
    if (index < 0 || index >= columns * rows) {
      throw RangeError.range(index, 0, columns * rows - 1, 'index');
    }
  }

  final int columns;
  final int rows;
  final int tileSize;
  final int index;
  final int padding;

  Vector4 get bounds {
    final cell = tileSize + padding * 2;
    final x = (index % columns) * cell + padding;
    final y = (index ~/ columns) * cell + padding;
    final width = columns * cell;
    final height = rows * cell;
    return Vector4(
      x / width,
      y / height,
      (x + tileSize) / width,
      (y + tileSize) / height,
    );
  }
}

/// A portable texture slot. At most one source may be set. Assets resolve
/// asynchronously, render targets are renderer-owned, and [liveSource] names
/// a host-owned camera, video, widget, or native texture stream.
class SceneTexture3d {
  SceneTexture3d({
    this.asset,
    this.renderTarget,
    this.liveSource,
    this.sampling = const SceneTextureSampling3d(),
    this.atlas,
    this.texCoord = 0,
    Vector2? offset,
    Vector2? scale,
    this.rotation = 0,
  }) : offset = offset ?? Vector2.zero(),
       scale = scale ?? Vector2.all(1) {
    if ([asset, renderTarget, liveSource].whereType<String>().length > 1) {
      throw ArgumentError('A texture cannot name more than one source');
    }
    if (texCoord < 0 || texCoord > 1) {
      throw ArgumentError.value(texCoord, 'texCoord', 'must be 0 or 1');
    }
  }

  String? asset;
  String? renderTarget;
  String? liveSource;
  SceneTextureSampling3d sampling;
  SceneTextureAtlasTile3d? atlas;
  int texCoord;
  Vector2 offset;
  Vector2 scale;
  double rotation;
}

enum SceneTextDirection { ambient, leftToRight, rightToLeft }

enum SceneSemanticAction {
  tap,
  longPress,
  increase,
  decrease,
  focusGained,
  focusLost,
}

/// Backend-neutral accessibility metadata for a projected 3D entity.
class SceneSemantics3d {
  SceneSemantics3d({
    this.label,
    this.value,
    this.hint,
    this.button = false,
    this.sortOrder,
    this.textDirection = SceneTextDirection.ambient,
    this.occlusionHiding = true,
    this.boundsMin,
    this.boundsMax,
    Set<SceneSemanticAction>? actions,
  }) : actions = {...?actions} {
    if ((boundsMin == null) != (boundsMax == null)) {
      throw ArgumentError(
        'bounds_min and bounds_max must be provided together',
      );
    }
  }

  String? label;
  String? value;
  String? hint;
  bool button;
  double? sortOrder;
  SceneTextDirection textDirection;
  bool occlusionHiding;
  Vector3? boundsMin;
  Vector3? boundsMax;
  final Set<SceneSemanticAction> actions;
}

class SceneMesh3d {
  SceneMesh3d({
    required this.primitive,
    this.material = 'default',
    this.width = 1,
    this.height = 1,
    this.depth = 1,
    this.visible = true,
    this.replacesDefault = true,
    this.castShadows = true,
    this.receiveShadows = true,
    this.renderLayer = 1,
    this.raycastable = true,
  });

  ScenePrimitive primitive;
  String material;
  double width;
  double height;
  double depth;
  bool visible;
  bool replacesDefault;
  bool castShadows;
  bool receiveShadows;
  int renderLayer;
  bool raycastable;
}

class SceneMaterial3d {
  SceneMaterial3d({
    this.kind = SceneMaterialKind.unlit,
    this.color = '#ffffff',
    this.asset,
    this.metallic = 0,
    this.roughness = 1,
    this.emissive = 0,
    this.emissiveColor = '#ffffff',
    this.opacity = 1,
    this.alphaMode = SceneAlphaMode.opaque,
    this.alphaCutoff = .5,
    this.vertexColorWeight = 1,
    this.normalScale = 1,
    this.occlusionStrength = 1,
    this.specular = 1,
    this.specularColor = '#ffffff',
    this.ior = 1.5,
    this.clearcoat = 0,
    this.clearcoatRoughness = 0,
    Vector2? clearcoatNormalScale,
    this.sheenColor = '#000000',
    this.sheenRoughness = 0,
    this.transmission = 0,
    this.diffuseTransmission = 0,
    this.diffuseTransmissionColor = '#ffffff',
    this.thickness = 0,
    this.attenuationDistance = double.infinity,
    this.attenuationColor = '#ffffff',
    this.dispersion = 0,
    this.iridescence = 0,
    this.iridescenceIor = 1.3,
    this.iridescenceThicknessMinimum = 100,
    this.iridescenceThicknessMaximum = 400,
    this.anisotropy = 0,
    this.anisotropyRotation = 0,
    this.lightmapIntensity = 1,
    this.lightmapRgbm = false,
    this.spriteBlendMode = SceneSpriteBlendMode.alpha,
    this.softDepthFade = 0,
    this.cameraNearFade = 0,
    this.shadowCatcherMode = SceneShadowCatcherMode.live,
    this.shadowIntensity = .8,
    this.ambientOcclusionStrength = .5,
    this.shadowSoftness = 0,
    this.shadowFadeStart = 0,
    this.shadowFadeEnd = 0,
    this.shaderEntry,
    this.radianceCubeShaderEntry,
    this.vertexShaderEntry,
    this.skinnedVertexShaderEntry,
    this.depthVertexShaderEntry,
    this.shaderPackage,
    this.useEnvironment = false,
    this.isOpaque = true,
    this.doubleSided = false,
    this.depthBias = 0,
    this.cullingMode = SceneCullMode3d.backFace,
    this.windingOrder = SceneWindingOrder3d.clockwise,
    Set<String>? sceneInputs,
    Map<String, List<double>>? uniformBlocks,
    Map<String, SceneTexture3d>? textures,
    Map<String, Object?>? parameters,
    Iterable<SceneShaderInstanceAttribute3d> instanceAttributes = const [],
  }) : clearcoatNormalScale = clearcoatNormalScale ?? Vector2.all(1),
       sceneInputs = sceneInputs ?? <String>{},
       uniformBlocks = uniformBlocks ?? <String, List<double>>{},
       textures = textures ?? <String, SceneTexture3d>{},
       parameters = parameters ?? <String, Object?>{},
       instanceAttributes = List.unmodifiable(instanceAttributes) {
    if (!depthBias.isFinite) {
      throw ArgumentError.value(depthBias, 'depthBias', 'Must be finite');
    }
    final names = <String>{};
    for (final attribute in this.instanceAttributes) {
      if (attribute.name.trim().isEmpty) {
        throw ArgumentError.value(
          attribute.name,
          'instanceAttributes',
          'Names cannot be empty',
        );
      }
      if (!names.add(attribute.name)) {
        throw ArgumentError.value(
          attribute.name,
          'instanceAttributes',
          'Names must be unique',
        );
      }
    }
    if (kind == SceneMaterialKind.shader &&
        this.instanceAttributes.isNotEmpty &&
        (vertexShaderEntry == null || vertexShaderEntry!.isEmpty)) {
      throw ArgumentError.value(
        vertexShaderEntry,
        'vertexShaderEntry',
        'A shader material with instance attributes needs a custom vertex shader',
      );
    }
  }

  SceneMaterialKind kind;
  String color;
  String? asset;
  double metallic;
  double roughness;
  double emissive;
  String emissiveColor;
  double opacity;
  SceneAlphaMode alphaMode;
  double alphaCutoff;
  double vertexColorWeight;
  double normalScale;
  double occlusionStrength;
  double specular;
  String specularColor;
  double ior;
  double clearcoat;
  double clearcoatRoughness;
  Vector2 clearcoatNormalScale;
  String sheenColor;
  double sheenRoughness;
  double transmission;
  double diffuseTransmission;
  String diffuseTransmissionColor;
  double thickness;
  double attenuationDistance;
  String attenuationColor;
  double dispersion;
  double iridescence;
  double iridescenceIor;
  double iridescenceThicknessMinimum;
  double iridescenceThicknessMaximum;
  double anisotropy;
  double anisotropyRotation;
  double lightmapIntensity;
  bool lightmapRgbm;
  SceneSpriteBlendMode spriteBlendMode;
  double softDepthFade;
  double cameraNearFade;
  SceneShadowCatcherMode shadowCatcherMode;
  double shadowIntensity;
  double ambientOcclusionStrength;
  double shadowSoftness;
  double shadowFadeStart;
  double shadowFadeEnd;
  String? shaderEntry;
  String? radianceCubeShaderEntry;
  String? vertexShaderEntry;
  String? skinnedVertexShaderEntry;
  String? depthVertexShaderEntry;
  String? shaderPackage;
  bool useEnvironment;
  bool isOpaque;

  /// Renders both triangle faces for built-in materials.
  ///
  /// Custom shader materials use [cullingMode] instead. FMAT assets retain
  /// the raster state authored in the FMAT document.
  bool doubleSided;
  double depthBias;
  SceneCullMode3d cullingMode;
  SceneWindingOrder3d windingOrder;
  final Set<String> sceneInputs;
  final Map<String, List<double>> uniformBlocks;
  final Map<String, SceneTexture3d> textures;
  final Map<String, Object?> parameters;
  final List<SceneShaderInstanceAttribute3d> instanceAttributes;
}

/// Face rejection used by custom shader materials.
enum SceneCullMode3d { none, frontFace, backFace }

/// Front-face winding used by custom shader materials.
enum SceneWindingOrder3d { clockwise, counterClockwise }

enum SceneShaderInstanceAttributeType3d { float, vec2, vec3, vec4 }

/// A shader input supplied once per instance in a GPU-instanced mesh batch.
class SceneShaderInstanceAttribute3d {
  const SceneShaderInstanceAttribute3d({
    required this.name,
    required this.type,
  });

  final String name;
  final SceneShaderInstanceAttributeType3d type;

  int get componentCount => switch (type) {
    SceneShaderInstanceAttributeType3d.float => 1,
    SceneShaderInstanceAttributeType3d.vec2 => 2,
    SceneShaderInstanceAttributeType3d.vec3 => 3,
    SceneShaderInstanceAttributeType3d.vec4 => 4,
  };
}

enum SceneLightKind { directional, point, spot, area }

enum SceneShadowCasterFaces { front, back, both }

enum SceneDirectionalShadowFilter {
  rotatedPoisson,
  fixedPcf,
  pcss,
  bilinearPcf,
}

class SceneLight3d {
  SceneLight3d({
    required this.kind,
    this.color = '#ffffff',
    this.intensity = 1,
    this.range = 10,
    this.innerAngle = .35,
    this.outerAngle = .65,
    this.castShadows = false,
    this.width = 1,
    this.height = 1,
    Vector3? localDirection,
    this.falloffExponent = 2,
    this.priority = 0,
    this.channelMask = 0xFF,
    this.shadowCasterChannelMask = 0xFF,
    this.cacheStaticShadows = true,
    this.shadowFadeRange = 2,
    this.shadowSoftness = .08,
    this.shadowCascadeCount = 4,
    this.shadowMaxDistance = 150,
    this.shadowCascadeSplitLambda = .6,
    this.firstCascadeFarBound,
    this.cascadeOverlap = 0,
    this.shadowMapResolution = 1024,
    this.shadowNear = .1,
    this.shadowDepthBias = .02,
    this.shadowNormalBias = .02,
    this.shadowAmbientStrength = 0,
    this.shadowFilter = SceneDirectionalShadowFilter.rotatedPoisson,
    this.shadowCasterFaces = SceneShadowCasterFaces.front,
    this.contactShadows = false,
    this.contactShadowDistance = .3,
    this.angularRadius = .005,
  }) : localDirection = localDirection ?? Vector3(0, 0, 1) {
    if (channelMask < 0 || channelMask > 0xFF) {
      throw RangeError.range(channelMask, 0, 0xFF, 'channelMask');
    }
    if (shadowCasterChannelMask < 0 || shadowCasterChannelMask > 0xFF) {
      throw RangeError.range(
        shadowCasterChannelMask,
        0,
        0xFF,
        'shadowCasterChannelMask',
      );
    }
    if (shadowCascadeCount < 1 || shadowCascadeCount > 4) {
      throw RangeError.range(shadowCascadeCount, 1, 4, 'shadowCascadeCount');
    }
  }

  SceneLightKind kind;
  String color;
  double intensity;
  double range;
  double innerAngle;
  double outerAngle;
  bool castShadows;
  double width;
  double height;
  Vector3 localDirection;
  double falloffExponent;
  int priority;
  int channelMask;
  int shadowCasterChannelMask;
  bool cacheStaticShadows;
  double shadowFadeRange;
  double shadowSoftness;
  int shadowCascadeCount;
  double shadowMaxDistance;
  double shadowCascadeSplitLambda;
  double? firstCascadeFarBound;
  double cascadeOverlap;
  int shadowMapResolution;
  double shadowNear;
  double shadowDepthBias;
  double shadowNormalBias;
  double shadowAmbientStrength;
  SceneDirectionalShadowFilter shadowFilter;
  SceneShadowCasterFaces shadowCasterFaces;
  bool contactShadows;
  double contactShadowDistance;
  double angularRadius;
}

enum SceneCameraProjection3d { perspective, orthographic }

/// Physical-camera exposure matching Flutter Scene's public helper.
double physicalCameraExposure3d({
  required double aperture,
  required double shutterSpeed,
  required double iso,
}) {
  if (aperture <= 0 || shutterSpeed <= 0 || iso <= 0) {
    throw ArgumentError('Aperture, shutter speed, and ISO must be positive');
  }
  final ev100 =
      math.log(aperture * aperture / shutterSpeed * 100 / iso) / math.ln2;
  return 1 / (1.2 * math.pow(2, ev100));
}

class SceneCamera3d {
  SceneCamera3d({
    this.active = false,
    this.projection = SceneCameraProjection3d.perspective,
    this.fovRadians = 1,
    this.orthographicHeight = 10,
    this.near = .05,
    this.far = 500,
  }) {
    if (near <= 0 || far <= near) {
      throw ArgumentError(
        'Camera near must be positive and far must exceed it',
      );
    }
    if (fovRadians <= 0 || fovRadians >= 3.141592653589793) {
      throw ArgumentError.value(fovRadians, 'fovRadians', 'Must be in (0, pi)');
    }
    if (orthographicHeight <= 0 || !orthographicHeight.isFinite) {
      throw ArgumentError.value(
        orthographicHeight,
        'orthographicHeight',
        'Must be positive and finite',
      );
    }
  }

  bool active;
  SceneCameraProjection3d projection;
  double fovRadians;
  double orthographicHeight;
  double near;
  double far;
}

class SceneAnimation3d {
  SceneAnimation3d(
    this.name, {
    this.playing = true,
    this.loop = true,
    double weight = 1,
    this.speed = 1,
    this.seekTime = 0,
    this.seekRevision = 0,
  }) : _weight = weight.clamp(0, 1).toDouble() {
    if (!weight.isFinite) {
      throw ArgumentError.value(weight, 'weight', 'Must be finite');
    }
    if (!speed.isFinite) {
      throw ArgumentError.value(speed, 'speed', 'Must be finite');
    }
    if (!seekTime.isFinite) {
      throw ArgumentError.value(seekTime, 'seekTime', 'Must be finite');
    }
    if (seekTime < 0) seekTime = 0;
  }

  String name;
  bool playing;
  bool loop;
  double _weight;
  double get weight => _weight;
  set weight(double value) {
    if (!value.isFinite) {
      throw ArgumentError.value(value, 'weight', 'Must be finite');
    }
    _weight = value.clamp(0, 1).toDouble();
  }

  double speed;
  double seekTime;
  int seekRevision;

  void seek(double seconds, {bool? play}) {
    if (!seconds.isFinite) {
      throw ArgumentError.value(seconds, 'seconds', 'Must be finite');
    }
    seekTime = seconds < 0 ? 0 : seconds;
    seekRevision++;
    if (play != null) playing = play;
  }

  void replay() => seek(0, play: true);
}

enum SceneAnimationProperty3d { translation, rotation, scale, weights }

/// One portable keyframed channel in a script-authored animation.
class SceneAnimationChannel3d {
  SceneAnimationChannel3d({
    required this.node,
    required this.property,
    required List<double> times,
    required List<List<double>> values,
  }) : times = List.unmodifiable(times),
       values = List.unmodifiable(values.map(List<double>.unmodifiable)) {
    if (this.times.isEmpty || this.times.length != this.values.length) {
      throw ArgumentError('Animation times and values must be equally sized');
    }
    var previous = -double.infinity;
    for (final time in this.times) {
      if (!time.isFinite || time < 0 || time < previous) {
        throw ArgumentError.value(
          times,
          'times',
          'Times must be finite, non-negative, and ordered',
        );
      }
      previous = time;
    }
    final width = property == SceneAnimationProperty3d.rotation ? 4 : 3;
    if (property != SceneAnimationProperty3d.weights &&
        this.values.any((value) => value.length != width)) {
      throw ArgumentError.value(values, 'values', 'Expected $width values');
    }
    if (property == SceneAnimationProperty3d.rotation &&
        this.values.any(
          (value) =>
              value.fold<double>(0, (sum, item) => sum + item * item) <= 1e-12,
        )) {
      throw ArgumentError.value(
        values,
        'values',
        'Rotation quaternions cannot have zero length',
      );
    }
    if (property == SceneAnimationProperty3d.weights) {
      final targetCount = this.values.first.length;
      if (targetCount == 0 ||
          this.values.any((value) => value.length != targetCount)) {
        throw ArgumentError.value(
          values,
          'values',
          'Morph keyframes need one consistent, non-empty weight vector',
        );
      }
    }
    if (this.values.expand((value) => value).any((value) => !value.isFinite)) {
      throw ArgumentError.value(values, 'values', 'Values must be finite');
    }
  }

  /// Empty targets the imported model root; otherwise resolves by node name.
  final String node;
  final SceneAnimationProperty3d property;
  final List<double> times;
  final List<List<double>> values;
}

/// A reusable animation clip authored by Dart or Lua instead of an asset.
class SceneAuthoredAnimation3d {
  SceneAuthoredAnimation3d(
    this.name, {
    required List<SceneAnimationChannel3d> channels,
    this.revision = 0,
  }) : channels = List.unmodifiable(channels) {
    if (name.trim().isEmpty || this.channels.isEmpty) {
      throw ArgumentError('Authored animations need a name and channels');
    }
  }

  final String name;
  final List<SceneAnimationChannel3d> channels;
  final int revision;
}

/// Declarative changes applied to a named node inside an imported model.
class SceneModelNodeOverride3d {
  SceneModelNodeOverride3d({
    this.visible,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    List<double>? morphWeights,
  }) : position = position?.clone(),
       rotation = rotation == null ? null : (rotation.clone()..normalize()),
       scale = scale?.clone(),
       morphWeights = morphWeights == null
           ? null
           : List<double>.unmodifiable(morphWeights) {
    bool finiteVector(Vector3? value) =>
        value == null ||
        (value.x.isFinite && value.y.isFinite && value.z.isFinite);
    if (!finiteVector(this.position) || !finiteVector(this.scale)) {
      throw ArgumentError('Model node vectors must be finite');
    }
    if (rotation != null &&
        (!rotation.length2.isFinite || rotation.length2 <= 1e-12)) {
      throw ArgumentError.value(
        rotation,
        'rotation',
        'Must be finite and non-zero',
      );
    }
    if (morphWeights?.any((value) => !value.isFinite) ?? false) {
      throw ArgumentError.value(
        morphWeights,
        'morphWeights',
        'Weights must be finite',
      );
    }
  }

  final bool? visible;
  final Vector3? position;
  final Quaternion? rotation;
  final Vector3? scale;
  final List<double>? morphWeights;
}

/// Read-only snapshot of one realized node in an imported model.
class SceneModelNodeState3d {
  SceneModelNodeState3d({
    required this.path,
    required this.namePath,
    required this.name,
    required this.parentPath,
    required this.visible,
    required this.position,
    required this.rotation,
    required this.scale,
    required this.worldPosition,
    required List<String> morphTargetNames,
    List<double>? morphWeights,
  }) : morphTargetNames = List.unmodifiable(morphTargetNames),
       morphWeights = morphWeights == null
           ? null
           : List<double>.unmodifiable(morphWeights);

  /// Stable index path (`.` for the root, then `0/2/...` for descendants).
  final String path;
  final String namePath;
  final String name;
  final String? parentPath;
  final bool visible;
  final Vector3 position;
  final Quaternion rotation;
  final Vector3 scale;
  final Vector3 worldPosition;
  final List<String> morphTargetNames;
  final List<double>? morphWeights;
}

/// Renderer-fed inventory used by Lua to inspect asynchronously loaded models.
class SceneModelNodeRegistry {
  final Map<int, List<SceneModelNodeState3d>> _nodes = {};

  List<SceneModelNodeState3d> nodes(int entity) =>
      List.unmodifiable(_nodes[entity] ?? const []);

  SceneModelNodeState3d? find(int entity, String selector) {
    for (final node in _nodes[entity] ?? const []) {
      if (node.path == selector ||
          node.namePath == selector ||
          node.name == selector) {
        return node;
      }
    }
    return null;
  }

  void replace(int entity, List<SceneModelNodeState3d> nodes) {
    _nodes[entity] = List.unmodifiable(nodes);
  }

  void clear(int entity) => _nodes.remove(entity);

  void clearAll() => _nodes.clear();
}

/// Renderer-fed material-variant inventory for an asynchronously loaded model.
class SceneModelVariantState3d {
  const SceneModelVariantState3d({
    this.available = const <String>[],
    this.selected,
    this.error,
  });

  final List<String> available;
  final String? selected;
  final String? error;
}

class SceneModelVariantRegistry {
  final Map<int, SceneModelVariantState3d> _states = {};

  SceneModelVariantState3d? state(int entity) => _states[entity];

  void replace(int entity, SceneModelVariantState3d state) {
    _states[entity] = SceneModelVariantState3d(
      available: List.unmodifiable(state.available),
      selected: state.selected,
      error: state.error,
    );
  }

  void clear(int entity) => _states.remove(entity);

  void clearAll() => _states.clear();
}

enum SceneAssetKind3d { model, fscene }

class SceneAsset3d {
  SceneAsset3d(
    this.path, {
    this.kind = SceneAssetKind3d.model,
    this.assetPackage,
    this.applyStage = false,
    this.streamAllLazySubtrees = false,
    List<String>? lazySubtrees,
    this.modelSource,
    this.subtree,
    this.materialVariant,
    this.animation,
    this.autoPlay = true,
    this.renderLayer = 1,
    this.raycastable = true,
    List<SceneAnimation3d>? animations,
    List<SceneAuthoredAnimation3d>? authoredAnimations,
    Map<String, SceneModelNodeOverride3d>? nodeOverrides,
  }) : animations = animations ?? <SceneAnimation3d>[],
       authoredAnimations = authoredAnimations ?? <SceneAuthoredAnimation3d>[],
       nodeOverrides = nodeOverrides ?? <String, SceneModelNodeOverride3d>{},
       lazySubtrees = lazySubtrees ?? <String>[];

  String path;
  SceneAssetKind3d kind;
  String? assetPackage;
  bool applyStage;
  bool streamAllLazySubtrees;
  final List<String> lazySubtrees;
  String? modelSource;
  String? subtree;
  String? materialVariant;
  String? animation;
  bool autoPlay;
  int renderLayer;
  bool raycastable;
  final List<SceneAnimation3d> animations;
  final List<SceneAuthoredAnimation3d> authoredAnimations;
  final Map<String, SceneModelNodeOverride3d> nodeOverrides;
}

enum SceneWidgetUpdatePolicy { everyFrame, interval, manual }

enum SceneWidgetInput { automatic, manual }

/// A world-space Flutter widget referenced through a host-owned named slot.
class SceneWidgetSurface3d {
  SceneWidgetSurface3d({
    required this.slot,
    this.width = 320,
    this.height = 180,
    this.pixelRatio = 1,
    this.worldHeight = 1,
    this.updatePolicy = SceneWidgetUpdatePolicy.everyFrame,
    this.updateInterval = const Duration(milliseconds: 100),
    this.input = SceneWidgetInput.automatic,
    this.occlusionHiding = false,
    this.visible = true,
  }) {
    if (width <= 0 || height <= 0 || pixelRatio <= 0 || worldHeight <= 0) {
      throw ArgumentError('Widget surface dimensions must be positive');
    }
  }

  String slot;
  double width;
  double height;
  double pixelRatio;
  double worldHeight;
  SceneWidgetUpdatePolicy updatePolicy;
  Duration updateInterval;
  SceneWidgetInput input;
  bool occlusionHiding;
  bool visible;
}

enum SceneSplatCropMode { include, exclude }

/// A registered Gaussian-splat asset and its live renderer controls.
class SceneSplat3d {
  SceneSplat3d({
    required this.asset,
    this.opacity = 1,
    this.scale = 1,
    Vector4? tint,
    this.shDegree = 2,
    this.antialiased = true,
    this.cropTransform,
    this.cropMode = SceneSplatCropMode.include,
    this.visible = true,
  }) : tint = tint ?? Vector4.all(1);

  String asset;
  double opacity;
  double scale;
  Vector4 tint;
  int shDegree;
  bool antialiased;
  Matrix4? cropTransform;
  SceneSplatCropMode cropMode;
  bool visible;
}

class SceneLineSegment3d {
  SceneLineSegment3d(this.start, this.end, {this.startNormal, this.endNormal});

  Vector3 start;
  Vector3 end;
  Vector3? startNormal;
  Vector3? endNormal;
}

/// GPU-expanded, camera-facing disconnected line segments.
class SceneLineSegments3d {
  SceneLineSegments3d({
    Iterable<SceneLineSegment3d> segments = const [],
    this.width = .02,
    this.normalOffset = 0,
    this.visible = true,
  }) : segments = List.of(segments),
       revision = ++_nextRevision;

  SceneLineSegments3d.snapshot({
    required Iterable<SceneLineSegment3d> segments,
    required this.width,
    required this.normalOffset,
    required this.visible,
    required this.revision,
  }) : segments = List.of(segments);

  static int _nextRevision = 0;
  final List<SceneLineSegment3d> segments;
  double width;
  double normalOffset;
  bool visible;
  int revision;

  void replaceSegments(Iterable<SceneLineSegment3d> values) {
    segments
      ..clear()
      ..addAll(values);
    revision++;
  }
}

enum ScenePolylineWidthMode { screenPixels, worldUnits }

enum ScenePolylineCap { butt, round }

/// A continuous camera-facing line realized with Flutter Scene's native
/// [PolylineGeometry] backend.
class ScenePolyline3d {
  ScenePolyline3d({
    required Iterable<Vector3> points,
    this.width = 8,
    this.widthMode = ScenePolylineWidthMode.screenPixels,
    this.cap = ScenePolylineCap.butt,
    this.dashLength,
    this.gapLength,
    this.dashCap = ScenePolylineCap.butt,
    Iterable<double>? vertexWidths,
    Iterable<Vector4>? vertexColors,
    this.drawStart = 0,
    this.drawEnd = 1,
    this.visible = true,
  }) : points = [for (final point in points) point.clone()],
       vertexWidths = vertexWidths == null ? null : List.of(vertexWidths),
       vertexColors = vertexColors == null
           ? null
           : [for (final color in vertexColors) color.clone()],
       revision = ++_nextRevision {
    _validate();
  }

  ScenePolyline3d.snapshot({
    required Iterable<Vector3> points,
    required this.width,
    required this.widthMode,
    required this.cap,
    required this.dashLength,
    required this.gapLength,
    required this.dashCap,
    required Iterable<double>? vertexWidths,
    required Iterable<Vector4>? vertexColors,
    required this.drawStart,
    required this.drawEnd,
    required this.visible,
    required this.revision,
  }) : points = [for (final point in points) point.clone()],
       vertexWidths = vertexWidths == null ? null : List.of(vertexWidths),
       vertexColors = vertexColors == null
           ? null
           : [for (final color in vertexColors) color.clone()] {
    _validate();
  }

  static int _nextRevision = 0;
  final List<Vector3> points;
  double width;
  ScenePolylineWidthMode widthMode;
  ScenePolylineCap cap;
  double? dashLength;
  double? gapLength;
  ScenePolylineCap dashCap;
  List<double>? vertexWidths;
  List<Vector4>? vertexColors;
  double drawStart;
  double drawEnd;
  bool visible;
  int revision;

  void replacePoints(
    Iterable<Vector3> values, {
    Iterable<double>? widths,
    Iterable<Vector4>? colors,
  }) {
    final nextPoints = [for (final point in values) point.clone()];
    final nextWidths = widths == null ? null : List.of(widths);
    final nextColors = colors == null
        ? null
        : [for (final color in colors) color.clone()];
    if (nextPoints.length < 2) {
      throw ArgumentError('A polyline needs at least two points');
    }
    if (nextWidths != null && nextWidths.length != nextPoints.length) {
      throw ArgumentError('widths must contain one value per point');
    }
    if (nextColors != null && nextColors.length != nextPoints.length) {
      throw ArgumentError('colors must contain one value per point');
    }
    points
      ..clear()
      ..addAll(nextPoints);
    vertexWidths = nextWidths;
    vertexColors = nextColors;
    revision++;
  }

  void _validate() {
    if (points.length < 2) {
      throw ArgumentError('A polyline needs at least two points');
    }
    if (width <= 0) throw ArgumentError.value(width, 'width', 'must be > 0');
    if (vertexWidths != null && vertexWidths!.length != points.length) {
      throw ArgumentError('vertexWidths must contain one value per point');
    }
    if (vertexColors != null && vertexColors!.length != points.length) {
      throw ArgumentError('vertexColors must contain one value per point');
    }
    if ((dashLength == null) != (gapLength == null)) {
      throw ArgumentError('dashLength and gapLength must be supplied together');
    }
    if ((dashLength ?? 1) <= 0 || (gapLength ?? 1) <= 0) {
      throw ArgumentError('dash and gap lengths must be positive');
    }
  }
}

/// Selection-outline settings for an entity's primary scene node.
class SceneHighlight3d {
  SceneHighlight3d({this.color = const <double>[0, 1, 1, 1]}) {
    if (color.length != 4) throw ArgumentError('Highlight color needs RGBA');
  }

  List<double> color;
}

enum SceneRenderUpdatePolicy { everyFrame, interval, manual }

enum SceneAntiAliasing { inherit, none, msaa, fxaa, smaa, taa, auto }

enum SceneFilterQuality { inherit, none, low, medium, high }

/// Root Flutter Scene rendering policy, independent from environment effects.
class SceneRenderer3d {
  SceneRenderer3d({
    this.antiAliasing = SceneAntiAliasing.auto,
    this.renderScale = 1,
    this.filterQuality = SceneFilterQuality.medium,
  }) {
    if (!renderScale.isFinite || renderScale <= 0) {
      throw ArgumentError.value(
        renderScale,
        'renderScale',
        'Must be positive and finite',
      );
    }
  }

  SceneAntiAliasing antiAliasing;
  double renderScale;
  SceneFilterQuality filterQuality;
}

class SceneCullingPlane3d {
  SceneCullingPlane3d(this.normal, this.constant);
  Vector3 normal;
  double constant;
}

/// An ECS camera's screen or named offscreen Flutter Scene render view.
class SceneRenderView3d {
  SceneRenderView3d({
    this.target,
    this.targetWidth = 512,
    this.targetHeight = 512,
    this.targetFilter = SceneTextureFilter3d.linear,
    this.targetAddressMode = SceneTextureAddressMode3d.clampToEdge,
    this.updatePolicy = SceneRenderUpdatePolicy.everyFrame,
    this.updateInterval = const Duration(milliseconds: 100),
    this.viewportX = 0,
    this.viewportY = 0,
    this.viewportWidth = 1,
    this.viewportHeight = 1,
    this.layerMask = -1,
    this.order = 0,
    this.antiAliasing = SceneAntiAliasing.inherit,
    this.renderScale,
    this.filterQuality = SceneFilterQuality.inherit,
    Iterable<SceneCullingPlane3d> cullingPlanes = const [],
  }) : cullingPlanes = List.of(cullingPlanes) {
    if (target != null && (targetWidth <= 0 || targetHeight <= 0)) {
      throw ArgumentError('Render target dimensions must be positive');
    }
  }

  String? target;
  int targetWidth;
  int targetHeight;
  SceneTextureFilter3d targetFilter;
  SceneTextureAddressMode3d targetAddressMode;
  SceneRenderUpdatePolicy updatePolicy;
  Duration updateInterval;
  double viewportX;
  double viewportY;
  double viewportWidth;
  double viewportHeight;
  int layerMask;
  int order;
  SceneAntiAliasing antiAliasing;
  double? renderScale;
  SceneFilterQuality filterQuality;
  final List<SceneCullingPlane3d> cullingPlanes;

  /// Increment to request the next frame for a manual target.
  int requestRevision = 0;
}

class SceneParticleKeyframe3d {
  const SceneParticleKeyframe3d(this.time, this.value);

  final double time;
  final double value;
}

class SceneParticleCurve3d {
  SceneParticleCurve3d(Iterable<SceneParticleKeyframe3d> keyframes)
    : keyframes = List.unmodifiable(keyframes);

  final List<SceneParticleKeyframe3d> keyframes;
}

enum SceneParticleFloatKind3d { constant, uniform, curve, uniformCurve }

class SceneParticleFloat3d {
  const SceneParticleFloat3d.constant(double value)
    : kind = SceneParticleFloatKind3d.constant,
      value = value,
      min = value,
      max = value,
      curve = null,
      minCurve = null,
      maxCurve = null,
      scale = 1;

  const SceneParticleFloat3d.uniform(this.min, this.max)
    : kind = SceneParticleFloatKind3d.uniform,
      value = min,
      curve = null,
      minCurve = null,
      maxCurve = null,
      scale = 1;

  const SceneParticleFloat3d.curve(this.curve, {this.scale = 1})
    : kind = SceneParticleFloatKind3d.curve,
      value = 0,
      min = 0,
      max = 0,
      minCurve = null,
      maxCurve = null;

  const SceneParticleFloat3d.uniformCurve(this.minCurve, this.maxCurve)
    : kind = SceneParticleFloatKind3d.uniformCurve,
      value = 0,
      min = 0,
      max = 0,
      curve = null,
      scale = 1;

  final SceneParticleFloatKind3d kind;
  final double value;
  final double min;
  final double max;
  final SceneParticleCurve3d? curve;
  final SceneParticleCurve3d? minCurve;
  final SceneParticleCurve3d? maxCurve;
  final double scale;
}

class SceneParticleColorStop3d {
  const SceneParticleColorStop3d(this.time, this.color);

  final double time;
  final String color;
}

class SceneParticleBurst3d {
  const SceneParticleBurst3d({
    required this.time,
    required this.count,
    this.interval = 0,
    this.cycles,
  });

  final double time;
  final int count;
  final double interval;
  final int? cycles;
}

class SceneParticle3d {
  SceneParticle3d({
    this.maxParticles = 128,
    this.rate = 10,
    this.lifetime = 1,
    this.shape = 'point',
    this.color = '#ffffff',
    this.size = .1,
    this.modules = const <String>[],
    SceneParticleFloat3d? lifetimeDistribution,
    this.startSpeed = const SceneParticleFloat3d.constant(1),
    SceneParticleFloat3d? startSize,
    this.startRotation = const SceneParticleFloat3d.constant(0),
    this.startAngularVelocity = const SceneParticleFloat3d.constant(0),
    Vector3? gravity,
    this.looping = true,
    this.duration = 5,
    this.fixedStep = 1 / 60,
    this.maxFrameTime = .25,
    this.seed,
    this.prewarm = 0,
    Vector3? shapeDirection,
    this.shapeRadius = .5,
    this.shapeAngle = .5,
    Vector3? shapeHalfExtents,
    this.shapeSurfaceOnly = false,
    this.shapeHemisphere = false,
    Iterable<SceneParticleBurst3d> bursts = const [],
    Vector3? acceleration,
    this.dragCoefficient,
    this.sizeOverLife,
    Iterable<SceneParticleColorStop3d> colorOverLife = const [],
    this.flipbookFrames,
    this.flipbookFramesPerSecond,
    this.flipbookRandomStart = false,
    this.turbulenceStrength = 1,
    this.turbulenceFrequency = 1,
    Vector3? turbulenceScroll,
    this.turbulenceSeed = 1337,
  }) : lifetimeDistribution =
           lifetimeDistribution ?? SceneParticleFloat3d.constant(lifetime),
       startSize = startSize ?? SceneParticleFloat3d.constant(size),
       gravity =
           gravity?.clone() ??
           (modules.contains('gravity') ? Vector3(0, -9.8, 0) : Vector3.zero()),
       shapeDirection = shapeDirection?.clone() ?? Vector3(0, 1, 0),
       shapeHalfExtents = shapeHalfExtents?.clone() ?? Vector3.all(.5),
       bursts = List.unmodifiable(bursts),
       acceleration = acceleration?.clone(),
       colorOverLife = List.unmodifiable(colorOverLife),
       turbulenceScroll = turbulenceScroll?.clone() ?? Vector3.zero() {
    if (maxParticles <= 0) {
      throw ArgumentError.value(
        maxParticles,
        'maxParticles',
        'Must be positive',
      );
    }
    if (rate < 0 || duration <= 0 || fixedStep <= 0 || prewarm < 0) {
      throw ArgumentError(
        'Particle timing values are outside their valid range',
      );
    }
    if (maxFrameTime < fixedStep) {
      throw ArgumentError.value(
        maxFrameTime,
        'maxFrameTime',
        'Must be at least fixedStep',
      );
    }
    if (shapeRadius < 0 || shapeAngle < 0) {
      throw ArgumentError('Particle shape radius and angle cannot be negative');
    }
    if (flipbookFrames != null && flipbookFrames! <= 0) {
      throw ArgumentError.value(
        flipbookFrames,
        'flipbookFrames',
        'Must be positive',
      );
    }
    if (flipbookFramesPerSecond != null && flipbookFramesPerSecond! <= 0) {
      throw ArgumentError.value(
        flipbookFramesPerSecond,
        'flipbookFramesPerSecond',
        'Must be positive',
      );
    }
  }

  int maxParticles;
  double rate;
  double lifetime;
  String shape;
  String color;
  double size;
  List<String> modules;
  SceneParticleFloat3d lifetimeDistribution;
  SceneParticleFloat3d startSpeed;
  SceneParticleFloat3d startSize;
  SceneParticleFloat3d startRotation;
  SceneParticleFloat3d startAngularVelocity;
  Vector3 gravity;
  bool looping;
  double duration;
  double fixedStep;
  double maxFrameTime;
  int? seed;
  double prewarm;
  Vector3 shapeDirection;
  double shapeRadius;
  double shapeAngle;
  Vector3 shapeHalfExtents;
  bool shapeSurfaceOnly;
  bool shapeHemisphere;
  final List<SceneParticleBurst3d> bursts;
  Vector3? acceleration;
  double? dragCoefficient;
  SceneParticleFloat3d? sizeOverLife;
  final List<SceneParticleColorStop3d> colorOverLife;
  int? flipbookFrames;
  double? flipbookFramesPerSecond;
  bool flipbookRandomStart;
  double turbulenceStrength;
  double turbulenceFrequency;
  Vector3 turbulenceScroll;
  int turbulenceSeed;
}

enum SceneMeshParticleFacing { tumble, velocityAligned }

/// Particle simulation rendered as instanced 3D primitive geometry.
class SceneMeshParticle3d {
  SceneMeshParticle3d({
    required this.particle,
    Iterable<ScenePrimitive> geometries = const [ScenePrimitive.icosphere],
    this.facing = SceneMeshParticleFacing.tumble,
    this.paused = false,
  }) : geometries = List.unmodifiable(geometries) {
    if (this.geometries.isEmpty) {
      throw ArgumentError.value(geometries, 'geometries', 'Cannot be empty');
    }
  }

  SceneParticle3d particle;
  final List<ScenePrimitive> geometries;
  SceneMeshParticleFacing facing;
  bool paused;
}

/// Backend-neutral description of a world-space ribbon trail.
class SceneTrail3d {
  SceneTrail3d({
    this.width = .25,
    this.lifetime = .6,
    this.minVertexDistance = .05,
    this.maxPoints = 48,
    this.emitting = true,
  });

  double width;
  double lifetime;
  double minVertexDistance;
  int maxPoints;
  bool emitting;

  /// Increment to make the render backend forget recorded trail points.
  int clearRevision = 0;
}

class SceneInstance3d {
  SceneInstance3d(
    this.transform, {
    Vector4? color,
    Map<String, List<double>> attributes = const {},
  }) : color = color ?? Vector4.all(1),
       attributes = {
         for (final entry in attributes.entries)
           entry.key: List<double>.of(entry.value),
       } {
    for (final entry in this.attributes.entries) {
      if (entry.key.trim().isEmpty ||
          entry.value.isEmpty ||
          entry.value.length > 4) {
        throw ArgumentError.value(
          entry,
          'attributes',
          'Attribute names must be non-empty and values must contain 1 to 4 numbers',
        );
      }
    }
  }

  Matrix4 transform;
  Vector4 color;
  final Map<String, List<double>> attributes;
}

/// Many copies of one primitive rendered as a single Flutter Scene item.
class SceneInstancedMesh3d {
  SceneInstancedMesh3d({
    required this.mesh,
    Iterable<SceneInstance3d> instances = const [],
    this.cullInstances = false,
    this.sortTransparentInstances = true,
  }) : instances = List.of(instances),
       revision = ++_nextRevision;

  SceneInstancedMesh3d.snapshot({
    required this.mesh,
    required Iterable<SceneInstance3d> instances,
    required this.cullInstances,
    required this.sortTransparentInstances,
    required this.revision,
  }) : instances = List.of(instances);

  static int _nextRevision = 0;

  SceneMesh3d mesh;
  final List<SceneInstance3d> instances;
  bool cullInstances;
  bool sortTransparentInstances;
  int revision;

  void replaceInstances(Iterable<SceneInstance3d> values) {
    instances
      ..clear()
      ..addAll(values);
    revision++;
  }

  void markDirty() => revision++;
}

class SceneLodLevel3d {
  const SceneLodLevel3d({required this.primitive, required this.screenSize});

  final ScenePrimitive primitive;
  final double screenSize;
}

/// Screen-size-selected geometry variants for one renderable entity.
class SceneLod3d {
  SceneLod3d({
    required Iterable<SceneLodLevel3d> levels,
    this.width = 1,
    this.height = 1,
    this.depth = 1,
    this.lodBias = 1,
    this.hysteresis = .1,
    this.blendRange = 0,
    this.visible = true,
  }) : levels = List.unmodifiable(levels) {
    if (this.levels.isEmpty) {
      throw ArgumentError.value(levels, 'levels', 'LOD requires a level');
    }
    for (var i = 1; i < this.levels.length; i++) {
      if (this.levels[i].screenSize >= this.levels[i - 1].screenSize) {
        throw ArgumentError.value(
          levels,
          'levels',
          'LOD screen_size values must strictly descend',
        );
      }
    }
  }

  final List<SceneLodLevel3d> levels;
  double width;
  double height;
  double depth;
  double lodBias;
  double hysteresis;
  double blendRange;
  bool visible;
}

enum SceneBillboardFacing { spherical, axisLocked, velocityStretched }

class SceneBillboardInstance3d {
  SceneBillboardInstance3d({
    Vector3? center,
    this.width = 1,
    this.height = 1,
    this.rotation = 0,
    Vector4? color,
    this.frame = 0,
    Vector3? velocity,
  }) : center = center ?? Vector3.zero(),
       color = color ?? Vector4.all(1),
       velocity = velocity ?? Vector3.zero();

  Vector3 center;
  double width;
  double height;
  double rotation;
  Vector4 color;
  double frame;
  Vector3 velocity;
}

/// Camera-facing sprite/impostor instances rendered in one batch.
class SceneBillboardBatch3d {
  SceneBillboardBatch3d({
    Iterable<SceneBillboardInstance3d> instances = const [],
    this.capacity = 256,
    this.facing = SceneBillboardFacing.spherical,
    Vector3? worldUp,
    this.flipbookColumns = 1,
    this.flipbookRows = 1,
    this.flipbookBlend = false,
    this.velocityStretch = 0,
    this.visible = true,
  }) : instances = List.of(instances),
       worldUp = worldUp ?? Vector3(0, 1, 0),
       revision = ++_nextRevision {
    if (capacity < this.instances.length || capacity < 1) {
      throw ArgumentError.value(
        capacity,
        'capacity',
        'Capacity must contain every billboard instance',
      );
    }
  }

  SceneBillboardBatch3d.snapshot({
    required Iterable<SceneBillboardInstance3d> instances,
    required this.capacity,
    required this.facing,
    required this.worldUp,
    required this.flipbookColumns,
    required this.flipbookRows,
    required this.flipbookBlend,
    required this.velocityStretch,
    required this.visible,
    required this.revision,
  }) : instances = List.of(instances);

  static int _nextRevision = 0;
  final List<SceneBillboardInstance3d> instances;
  int capacity;
  SceneBillboardFacing facing;
  Vector3 worldUp;
  int flipbookColumns;
  int flipbookRows;
  bool flipbookBlend;
  double velocityStretch;
  bool visible;
  int revision;

  void replaceInstances(Iterable<SceneBillboardInstance3d> values) {
    final replacements = List.of(values);
    if (replacements.length > capacity) {
      throw ArgumentError.value(
        replacements.length,
        'instances',
        'Instance count exceeds billboard capacity $capacity',
      );
    }
    instances
      ..clear()
      ..addAll(replacements);
    revision++;
  }
}

enum SceneSweptGeometryKind { ribbon, tube, extrude }

enum ScenePathKind { polyline, catmullRom, bezier }

enum SceneRibbonAlignment { ground, path }

/// Ribbon, tube, or arbitrary profile swept along a 3D curve.
class SceneSweptGeometry3d {
  SceneSweptGeometry3d({
    required this.kind,
    required Iterable<Vector3> points,
    this.pathKind = ScenePathKind.polyline,
    this.width = 1,
    this.radius = .5,
    Iterable<Vector2> profile = const [],
    this.stations = 64,
    this.radialSegments = 12,
    this.caps = true,
    this.ribbonAlignment = SceneRibbonAlignment.ground,
    Vector3? up,
    this.visible = true,
  }) : points = [for (final point in points) point.clone()],
       profile = [for (final point in profile) point.clone()],
       up = up ?? Vector3(0, 1, 0),
       revision = ++_nextRevision {
    _validate();
  }

  SceneSweptGeometry3d.snapshot({
    required this.kind,
    required this.pathKind,
    required this.points,
    required this.width,
    required this.radius,
    required this.profile,
    required this.stations,
    required this.radialSegments,
    required this.caps,
    required this.ribbonAlignment,
    required this.up,
    required this.visible,
    required this.revision,
  });

  static int _nextRevision = 0;
  SceneSweptGeometryKind kind;
  ScenePathKind pathKind;
  final List<Vector3> points;
  double width;
  double radius;
  final List<Vector2> profile;
  int stations;
  int radialSegments;
  bool caps;
  SceneRibbonAlignment ribbonAlignment;
  Vector3 up;
  bool visible;
  int revision;

  void replacePath(Iterable<Vector3> values) {
    points
      ..clear()
      ..addAll(values.map((point) => point.clone()));
    _validatePath();
    revision++;
  }

  void _validate() {
    _validatePath();
    if (stations < 2) {
      throw ArgumentError.value(stations, 'stations', 'Must be at least 2');
    }
    if (kind == SceneSweptGeometryKind.tube && radialSegments < 3) {
      throw ArgumentError.value(
        radialSegments,
        'radialSegments',
        'Must be at least 3',
      );
    }
    if (kind == SceneSweptGeometryKind.extrude && profile.length < 3) {
      throw ArgumentError.value(
        profile.length,
        'profile',
        'Extrusion profile needs at least 3 points',
      );
    }
  }

  void _validatePath() {
    final valid = switch (pathKind) {
      ScenePathKind.polyline || ScenePathKind.catmullRom => points.length >= 2,
      ScenePathKind.bezier =>
        points.length >= 4 && (points.length - 1) % 3 == 0,
    };
    if (!valid) {
      throw ArgumentError.value(
        points.length,
        'points',
        'Invalid $pathKind path',
      );
    }
  }
}

enum SceneToneMapping { pbrNeutral, aces, reinhard, linear, agx }

enum SceneFogMode { linear, exponential, exponentialSquared }

class SceneFogSettings3d {
  SceneFogSettings3d({
    this.enabled = false,
    this.mode = SceneFogMode.exponential,
    Vector3? color,
    this.skyColorInfluence = 0,
    this.density = .02,
    this.start = 0,
    this.end = 200,
    this.maxOpacity = 1,
    this.cutoffDistance = 0,
    this.height = 0,
    this.heightFalloff = 0,
    this.sunInScatter = 0,
    this.sunInScatterExponent = 8,
  }) : color = color ?? Vector3(.6, .7, .8);
  bool enabled;
  SceneFogMode mode;
  Vector3 color;
  double skyColorInfluence;
  double density;
  double start;
  double end;
  double maxOpacity;
  double cutoffDistance;
  double height;
  double heightFalloff;
  double sunInScatter;
  double sunInScatterExponent;
}

enum SceneAoMethod { obscurance, groundTruth }

enum SceneSpecularAoMode { none, simple, bentCone }

class SceneAmbientOcclusionSettings3d {
  SceneAmbientOcclusionSettings3d({
    this.enabled = false,
    this.method = SceneAoMethod.obscurance,
    this.radius = .33,
    this.intensity = 1,
    this.power = 1.5,
    this.detail = .5,
    this.bias = .07,
    this.horizonAngle = .06,
    this.directLightAffect = 0,
    this.multiBounce = 0,
    this.sampleCount = 16,
    this.sliceCount = 3,
    this.stepsPerSlice = 3,
    this.indirectLight = 0,
    this.visibilityBitmask = false,
    this.thickness = .5,
    this.thicknessHeuristic = .004,
    this.bentNormals = false,
    this.halfResolution = true,
    this.depthMipChain = false,
    this.specularMode = SceneSpecularAoMode.none,
  });
  bool enabled;
  SceneAoMethod method;
  double radius;
  double intensity;
  double power;
  double detail;
  double bias;
  double horizonAngle;
  double directLightAffect;
  double multiBounce;
  int sampleCount;
  int sliceCount;
  int stepsPerSlice;
  double indirectLight;
  bool visibilityBitmask;
  double thickness;
  double thicknessHeuristic;
  bool bentNormals;
  bool halfResolution;
  bool depthMipChain;
  SceneSpecularAoMode specularMode;
}

enum SceneSsrDebugView {
  composite,
  reflectedUv,
  hitMask,
  normal,
  confidence,
  depth,
}

class SceneScreenSpaceReflectionsSettings3d {
  SceneScreenSpaceReflectionsSettings3d({
    this.enabled = false,
    this.intensity = 1,
    this.maxDistance = 24.4,
    this.thickness = .46,
    this.stride = 9,
    this.maxSteps = 90,
    this.blur = .3,
    this.distanceFadeStart = 0,
    this.resolutionScale = 1,
    this.debugView = SceneSsrDebugView.composite,
  });
  bool enabled;
  double intensity;
  double maxDistance;
  double thickness;
  double stride;
  int maxSteps;
  double blur;
  double distanceFadeStart;
  double resolutionScale;
  SceneSsrDebugView debugView;
}

enum SceneGiVolumeMode { fitScene, followCamera, component }

enum SceneGiInjectionResolution { half, quarter, eighth, sixteenth }

class SceneGlobalIlluminationSettings3d {
  SceneGlobalIlluminationSettings3d({
    this.enabled = false,
    this.volumeMode = SceneGiVolumeMode.followCamera,
    Vector3? resolution,
    Vector3? extents,
    this.intensity = 1,
    this.hysteresis = .95,
    this.shadowBias = .3,
    this.visibility = .7,
    this.visibilityBias = .08,
    this.probeUpdateBudget = 0,
    this.injectionResolution = SceneGiInjectionResolution.eighth,
    this.fireflyClamp = 8,
    this.emissiveBoost = 1,
    this.updateWhenIdleOnly = false,
    this.bakeOnly = false,
  }) : resolution = resolution ?? Vector3(16, 8, 16),
       extents = extents ?? Vector3(20, 10, 20);
  bool enabled;
  SceneGiVolumeMode volumeMode;
  Vector3 resolution;
  Vector3 extents;
  double intensity;
  double hysteresis;
  double shadowBias;
  double visibility;
  double visibilityBias;
  int probeUpdateBudget;
  SceneGiInjectionResolution injectionResolution;
  double fireflyClamp;
  double emissiveBoost;
  bool updateWhenIdleOnly;
  bool bakeOnly;
}

class SceneGodRaysSettings3d {
  SceneGodRaysSettings3d({
    this.enabled = false,
    this.intensity = 1,
    this.density = .5,
    this.anisotropy = .7,
    this.stepCount = 24,
    this.maxDistance = 200,
    this.jitter = 1,
    Vector3? color,
  }) : color = color ?? Vector3.all(1);
  bool enabled;
  double intensity;
  double density;
  double anisotropy;
  int stepCount;
  double maxDistance;
  double jitter;
  Vector3 color;
}

enum SceneDofQuality { low, medium, high }

class SceneDepthOfFieldSettings3d {
  SceneDepthOfFieldSettings3d({
    this.enabled = false,
    this.focusDistance = 10,
    this.fStop = 2.8,
    this.focalLength = 0,
    this.sensorHeight = .024,
    this.blurScale = 1,
    this.maxForegroundBlur = 24,
    this.maxBackgroundBlur = 32,
    this.bladeCount = 0,
    this.bladeRotation = 0,
    this.bladeCurvature = 0,
    this.quality = SceneDofQuality.medium,
  });
  bool enabled;
  double focusDistance;
  double fStop;
  double focalLength;
  double sensorHeight;
  double blurScale;
  double maxForegroundBlur;
  double maxBackgroundBlur;
  int bladeCount;
  double bladeRotation;
  double bladeCurvature;
  SceneDofQuality quality;
}

class SceneAutoExposureSettings3d {
  SceneAutoExposureSettings3d({
    this.enabled = false,
    this.strength = .55,
    this.compensation = 0,
    this.minEv = -4,
    this.maxEv = 4,
    this.speedUp = 3,
    this.speedDown = 1,
  });
  bool enabled;
  double strength;
  double compensation;
  double minEv;
  double maxEv;
  double speedUp;
  double speedDown;
  int resetRevision = 0;
}

enum SceneSkyKind { none, gradient, physical }

enum SceneSkyRefresh { manual, interval, everyFrame }

class SceneSkySettings3d {
  SceneSkySettings3d({
    this.kind = SceneSkyKind.none,
    this.zenithColor = '#0d2e8c',
    this.horizonColor = '#739ee6',
    this.groundColor = '#29231f',
    Vector3? sunDirection,
    this.sunColor = '#fff0cc',
    this.sunSharpness = 400,
    this.sunAngularRadius = .0175,
    this.rayleighCoefficient = 2,
    this.rayleighColor = '#426994',
    this.mieCoefficient = .005,
    this.mieEccentricity = .8,
    this.mieColor = '#b0bacf',
    this.turbidity = 10,
    this.energy = 1,
    this.visible = true,
    this.lightEnvironment = true,
    this.refresh = SceneSkyRefresh.manual,
    this.refreshInterval = const Duration(seconds: 1),
    this.faceResolution = 128,
    this.equirectWidth = 512,
    this.sunLight = true,
    this.sunCastsShadows = true,
    this.sunIntensityScale = 1,
    this.sunPriority = 0,
    this.shadowSoftness = .08,
    this.shadowMaxDistance = 150,
    this.shadowCascadeCount = 4,
    this.shadowMapResolution = 1024,
    this.contactShadows = false,
    this.contactShadowDistance = .3,
  }) : sunDirection = sunDirection ?? Vector3(.4, .5, .6);

  SceneSkyKind kind;
  String zenithColor;
  String horizonColor;
  String groundColor;
  Vector3 sunDirection;
  String sunColor;
  double sunSharpness;
  double sunAngularRadius;
  double rayleighCoefficient;
  String rayleighColor;
  double mieCoefficient;
  double mieEccentricity;
  String mieColor;
  double turbidity;
  double energy;
  bool visible;
  bool lightEnvironment;
  SceneSkyRefresh refresh;
  Duration refreshInterval;
  int faceResolution;
  int equirectWidth;
  bool sunLight;
  bool sunCastsShadows;
  double sunIntensityScale;
  int sunPriority;
  double shadowSoftness;
  double shadowMaxDistance;
  int shadowCascadeCount;
  int shadowMapResolution;
  bool contactShadows;
  double contactShadowDistance;
  int invalidationRevision = 0;
}

class SceneEnvironment3d {
  SceneEnvironment3d({
    this.environmentAsset,
    this.skyAsset,
    this.environmentAssetKind = SceneEnvironmentAssetKind.auto,
    this.environmentMaxWidth = 4096,
    this.environmentDiffuseShAsset,
    this.environmentShowSkybox = true,
    this.environmentSkyBlur = 0,
    this.environmentRotationY = 0,
    this.fog = false,
    this.ambientOcclusion = false,
    this.globalIllumination = false,
    this.screenSpaceReflections = false,
    this.godRays = false,
    this.depthOfField = false,
    this.autoExposure = false,
    this.temporalAntiAliasing = false,
    this.exposure = 1,
    this.environmentIntensity = 1,
    this.bloom = false,
    this.bloomIntensity = .15,
    this.lensFlare = false,
    this.vignette = false,
    this.chromaticAberration = false,
    this.filmGrain = false,
    this.toneMapping = SceneToneMapping.pbrNeutral,
    this.agxWhite = 16.29,
    this.agxContrast = 1.25,
    this.colorGrading = false,
    this.colorGradingLutAsset,
    this.colorGradingLutBlend = 1,
    this.brightness = 1,
    this.contrast = 1,
    this.saturation = 1,
    this.temperature = 0,
    this.colorTint = 0,
    Vector3? lift,
    Vector3? gamma,
    Vector3? gain,
    this.bloomThreshold = 1,
    this.bloomScatter = .7,
    this.lensFlareIntensity = 1,
    this.lensFlareGhostCount = 4,
    this.lensFlareGhostSpacing = .3,
    this.lensFlareHaloRadius = .35,
    this.lensFlareHaloIntensity = 1,
    this.lensFlareChromaticAberration = .005,
    this.vignetteIntensity = .5,
    this.vignetteRadius = .75,
    this.vignetteSmoothness = .5,
    this.chromaticAberrationIntensity = .2,
    this.filmGrainIntensity = .3,
    this.taaJitterSequenceLength = 11,
    this.taaJitterScale = .46,
    this.taaMinimumCurrentWeight = .15,
    this.taaVarianceGamma = 1.2,
    this.taaSharpness = .15,
    this.taaObjectMotion = false,
    this.taaSkinnedMotion = false,
    this.highlightThickness = 3,
    SceneFogSettings3d? fogSettings,
    SceneAmbientOcclusionSettings3d? ambientOcclusionSettings,
    SceneScreenSpaceReflectionsSettings3d? screenSpaceReflectionsSettings,
    SceneGlobalIlluminationSettings3d? globalIlluminationSettings,
    SceneGodRaysSettings3d? godRaysSettings,
    SceneDepthOfFieldSettings3d? depthOfFieldSettings,
    SceneAutoExposureSettings3d? autoExposureSettings,
    SceneSkySettings3d? skySettings,
  }) : lift = lift ?? Vector3.zero(),
       gamma = gamma ?? Vector3.all(1),
       gain = gain ?? Vector3.all(1),
       fogSettings = fogSettings ?? SceneFogSettings3d(),
       ambientOcclusionSettings =
           ambientOcclusionSettings ?? SceneAmbientOcclusionSettings3d(),
       screenSpaceReflectionsSettings =
           screenSpaceReflectionsSettings ??
           SceneScreenSpaceReflectionsSettings3d(),
       globalIlluminationSettings =
           globalIlluminationSettings ?? SceneGlobalIlluminationSettings3d(),
       godRaysSettings = godRaysSettings ?? SceneGodRaysSettings3d(),
       depthOfFieldSettings =
           depthOfFieldSettings ?? SceneDepthOfFieldSettings3d(),
       autoExposureSettings =
           autoExposureSettings ?? SceneAutoExposureSettings3d(),
       skySettings = skySettings ?? SceneSkySettings3d();

  String? environmentAsset;

  /// Backward-compatible alias used when [environmentAsset] is absent.
  String? skyAsset;
  SceneEnvironmentAssetKind environmentAssetKind;
  int environmentMaxWidth;
  String? environmentDiffuseShAsset;
  bool environmentShowSkybox;
  double environmentSkyBlur;
  double environmentRotationY;
  bool fog;
  bool ambientOcclusion;
  bool globalIllumination;
  bool screenSpaceReflections;
  bool godRays;
  bool depthOfField;
  bool autoExposure;
  bool temporalAntiAliasing;
  double exposure;
  double environmentIntensity;
  bool bloom;
  double bloomIntensity;
  bool lensFlare;
  bool vignette;
  bool chromaticAberration;
  bool filmGrain;
  SceneToneMapping toneMapping;
  double agxWhite;
  double agxContrast;
  bool colorGrading;
  String? colorGradingLutAsset;
  double colorGradingLutBlend;
  double brightness;
  double contrast;
  double saturation;
  double temperature;
  double colorTint;
  Vector3 lift;
  Vector3 gamma;
  Vector3 gain;
  double bloomThreshold;
  double bloomScatter;
  double lensFlareIntensity;
  int lensFlareGhostCount;
  double lensFlareGhostSpacing;
  double lensFlareHaloRadius;
  double lensFlareHaloIntensity;
  double lensFlareChromaticAberration;
  double vignetteIntensity;
  double vignetteRadius;
  double vignetteSmoothness;
  double chromaticAberrationIntensity;
  double filmGrainIntensity;
  int taaJitterSequenceLength;
  double taaJitterScale;
  double taaMinimumCurrentWeight;
  double taaVarianceGamma;
  double taaSharpness;
  bool taaObjectMotion;
  bool taaSkinnedMotion;
  double highlightThickness;
  SceneFogSettings3d fogSettings;
  SceneAmbientOcclusionSettings3d ambientOcclusionSettings;
  SceneScreenSpaceReflectionsSettings3d screenSpaceReflectionsSettings;
  SceneGlobalIlluminationSettings3d globalIlluminationSettings;
  SceneGodRaysSettings3d godRaysSettings;
  SceneDepthOfFieldSettings3d depthOfFieldSettings;
  SceneAutoExposureSettings3d autoExposureSettings;
  SceneSkySettings3d skySettings;
}

enum SceneVolumeShape { box, sphere }

class SceneEnvironmentVolume3d {
  SceneEnvironmentVolume3d({
    required this.settings,
    this.shape = SceneVolumeShape.box,
    Vector3? extents,
    this.radius = 5,
    this.blendDistance = 1,
    this.priority = 0,
    this.weight = 1,
  }) : extents = extents ?? Vector3.all(5);

  SceneEnvironment3d settings;
  SceneVolumeShape shape;
  Vector3 extents;
  double radius;
  double blendDistance;
  double priority;
  double weight;
}

class SceneReflectionProbe3d {
  SceneReflectionProbe3d({
    Vector3? extents,
    this.blendDistance = 1,
    this.priority = 10,
    this.weight = 1,
    this.faceResolution = 128,
    this.captureOnActivate = true,
  }) : extents = extents ?? Vector3.all(5);

  Vector3 extents;
  double blendDistance;
  double priority;
  double weight;
  int faceResolution;
  bool captureOnActivate;
  int captureRevision = 0;
}

class ScenePlanarReflector3d {
  ScenePlanarReflector3d({
    this.resolutionScale = .5,
    this.layerMask = 0xFFFFFFFF,
    this.reflectionGroupId = -1,
    this.clipBias = .001,
    Vector3? localNormal,
  }) : localNormal = localNormal ?? Vector3(0, 1, 0);

  double resolutionScale;
  int layerMask;
  int reflectionGroupId;
  double clipBias;
  Vector3 localNormal;
}

class SceneIrradianceVolume3d {
  SceneIrradianceVolume3d({
    Vector3? extents,
    Vector3? resolution,
    this.priority = 0,
    this.intensity,
    this.hysteresis,
    this.visibility,
    this.bakeSource,
  }) : extents = extents ?? Vector3.all(10),
       resolution = resolution ?? Vector3(16, 8, 16);

  Vector3 extents;
  Vector3 resolution;
  double priority;
  double? intensity;
  double? hysteresis;
  double? visibility;

  /// Stable host registry name of an optional pre-baked irradiance atlas.
  String? bakeSource;
  int invalidationRevision = 0;
}
