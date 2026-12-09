import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter_scene/audio.dart' as scene_audio;
import 'package:flutter_scene/gpu.dart' as scene_gpu;
import 'package:flutter_scene/scene.dart';
import 'package:flutter_scene/fscene.dart' as fscene;
// PrimitiveType is part of MeshData's public signature but is not re-exported
// by flutter_scene/gpu.dart in 0.23.0.
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as scene_internal_gpu;
// Animation channel primitives are public classes in flutter_scene 0.23.0,
// but scene.dart currently exports only Animation/Clip/Player.
// ignore: implementation_imports
import 'package:flutter_scene/src/animation.dart' as scene_animation;
import 'package:vector_math/vector_math.dart';

import '../engine/entity.dart';
import '../engine/hot_reload.dart';
import '../audio/audio_components.dart';
import 'environment_assets.dart';
import 'custom_effects.dart';
import 'render_components.dart';
import 'render_diagnostics.dart';
import 'render_plugin.dart';
import 'resource_diagnostics.dart';
import 'picking.dart';

typedef SceneMaterialResolver = Material Function(
  SceneMaterial3d? material,
  SceneMesh3d mesh,
);

typedef SceneSemanticActionHandler = void Function(
  Entity entity,
  SceneSemanticAction action,
);

typedef SceneWidgetFactory = Widget Function();

typedef FlutterSceneNodeTransform = ({
  Vector3? position,
  Matrix4? transform,
  Vector3? scale,
});

/// Resolves portable mesh placement and dimensions into one Flutter Scene
/// matrix.
///
/// Flutter Scene requires callers to choose between a full matrix and the
/// decomposed position/rotation/scale properties. Keeping mesh realization on
/// the matrix path makes that exclusivity structural, including for extracted
/// ECS entities which always carry a matrix.
FlutterSceneNodeTransform sceneMeshNodeTransform({
  required SceneMesh3d mesh,
  Vector3? position,
  Matrix4? transform,
}) {
  final dimensions = Vector3(mesh.width, mesh.height, mesh.depth);
  final resolved = transform?.clone() ?? Matrix4.identity();
  if (position != null) resolved.translateByVector3(position);
  resolved.multiply(Matrix4.diagonal3(dimensions));
  return (position: null, transform: resolved, scale: null);
}

/// Builds the Flutter widget for an optional retained offscreen target.
///
/// Keeping the absent-target branch independent of [FlutterSceneAdapter]
/// allows loading and placeholder UI to remain GPU-free in widget tests.
Widget? sceneRenderTextureView(
  RenderTexture? target, {
  Key? key,
  BoxFit fit = BoxFit.contain,
  ui.FilterQuality filterQuality = ui.FilterQuality.medium,
  bool followLayout = false,
}) => target == null
    ? null
    : RenderTextureView(
        target,
        key: key,
        fit: fit,
        filterQuality: filterQuality,
        followLayout: followLayout,
      );

/// Applies backend-neutral values to a reflected Flutter Scene FMAT block.
///
/// Lua arrays become vectors/matrices, hex strings become source-color-aware
/// vec4 values, and numeric scalars are coerced to the reflected scalar type.
void applyPortableFmatParameters(
  MaterialParameters target,
  Map<String, Object?> values, {
  Map<String, TextureSource?> textures = const {},
}) {
  final declarations = {
    for (final value in target.parameters) value.name: value.type,
  };
  final samplers = target.samplerNames.toSet();
  for (final name in values.keys) {
    if (!declarations.containsKey(name)) {
      throw ArgumentError.value(
        name,
        'values',
        'Unknown FMAT parameter; declared parameters are ${declarations.keys.toList()}',
      );
    }
  }
  for (final entry in values.entries) {
    final type = declarations[entry.key]!;
    final value = entry.value;
    switch (type) {
      case 'float':
        if (value is! num) _invalidFmatValue(entry.key, type, value);
        target.setFloat(entry.key, value.toDouble());
      case 'int':
        if (value is! num) _invalidFmatValue(entry.key, type, value);
        target.setInt(entry.key, value.toInt());
      case 'vec2':
        final numbers = _fmatNumbers(entry.key, value, 2);
        target.setVec2(entry.key, Vector2(numbers[0], numbers[1]));
      case 'vec3':
        final numbers = _fmatNumbers(entry.key, value, 3);
        target.setVec3(entry.key, Vector3(numbers[0], numbers[1], numbers[2]));
      case 'vec4':
        if (value is String) {
          target.setColor(entry.key, FlutterSceneAdapter._uiColor(value));
        } else {
          final numbers = _fmatNumbers(entry.key, value, 4);
          target.setVec4(
            entry.key,
            Vector4(numbers[0], numbers[1], numbers[2], numbers[3]),
          );
        }
      case 'mat4':
        target.setMat4(
          entry.key,
          Matrix4.fromList(_fmatNumbers(entry.key, value, 16)),
        );
      default:
        throw ArgumentError.value(type, entry.key, 'Unsupported FMAT type');
    }
  }
  for (final entry in textures.entries) {
    if (!samplers.contains(entry.key)) {
      throw ArgumentError.value(
        entry.key,
        'textures',
        'Unknown FMAT sampler; declared samplers are ${samplers.toList()}',
      );
    }
    final source = entry.value;
    final texture = source?.sampledTexture;
    if (texture != null) {
      target.setTexture(entry.key, texture, sampler: source!.sampledSampler);
    }
  }
}

Never _invalidFmatValue(String name, String type, Object? value) =>
    throw ArgumentError.value(value, name, 'FMAT parameter requires $type');

List<double> _fmatNumbers(String name, Object? value, int length) {
  final raw = switch (value) {
    List value => value,
    Map value => [
      value['x'] ?? value[1],
      value['y'] ?? value[2],
      if (length > 2) value['z'] ?? value[3],
      if (length > 3) value['w'] ?? value[4],
    ],
    _ => const <Object?>[],
  };
  if (raw.length != length || raw.any((item) => item is! num)) {
    throw ArgumentError.value(
      value,
      name,
      'FMAT parameter requires $length numbers',
    );
  }
  return [for (final item in raw) (item as num).toDouble()];
}

/// Maps portable offscreen-target sampling without requiring a live GPU.
RenderTextureSampling realizeRenderTextureSampling(SceneRenderView3d spec) =>
    RenderTextureSampling(
      filter: spec.targetFilter == SceneTextureFilter3d.nearest
          ? scene_gpu.MinMagFilter.nearest
          : scene_gpu.MinMagFilter.linear,
      wrap: switch (spec.targetAddressMode) {
        SceneTextureAddressMode3d.repeat => scene_gpu.SamplerAddressMode.repeat,
        SceneTextureAddressMode3d.clampToEdge =>
          scene_gpu.SamplerAddressMode.clampToEdge,
        SceneTextureAddressMode3d.mirrorRepeat =>
          scene_gpu.SamplerAddressMode.mirror,
      },
    );

/// Maps portable shader face-culling state to Flutter Scene's GPU backend.
scene_internal_gpu.CullMode realizeSceneCullMode(SceneCullMode3d mode) =>
    switch (mode) {
      SceneCullMode3d.none => scene_internal_gpu.CullMode.none,
      SceneCullMode3d.frontFace => scene_internal_gpu.CullMode.frontFace,
      SceneCullMode3d.backFace => scene_internal_gpu.CullMode.backFace,
    };

/// Maps portable shader front-face winding to Flutter Scene's GPU backend.
scene_internal_gpu.WindingOrder realizeSceneWindingOrder(
  SceneWindingOrder3d order,
) => switch (order) {
  SceneWindingOrder3d.clockwise => scene_internal_gpu.WindingOrder.clockwise,
  SceneWindingOrder3d.counterClockwise =>
    scene_internal_gpu.WindingOrder.counterClockwise,
};

/// Resolves portable lazy-subtree requests against a realized fscene graph.
List<Node> selectFsceneLazySubtrees(
  Node root, {
  required Iterable<String> names,
  required bool all,
}) {
  final wanted = names.toSet();
  final selected = <Node>[];
  void visit(Node node) {
    if (fscene.isLazySubtree(node) && (all || wanted.contains(node.name))) {
      selected.add(node);
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  visit(root);
  return selected;
}

/// Declaratively mounts a generated Flutter Scene document while balancing
/// the shared template claim acquired by [loadScene]. Hot reload patches the
/// owned subtree in place, so the ECS wrapper and its components stay stable.
class _FsceneAssetWidget extends StatefulWidget {
  const _FsceneAssetWidget({
    required this.path,
    required this.assetPackage,
    required this.name,
    required this.transform,
    required this.visible,
    required this.components,
    required this.applyStage,
    required this.lazySubtrees,
    required this.streamAllLazySubtrees,
    required this.renderPolicy,
    required this.variantController,
    super.key,
  });

  final String path;
  final String? assetPackage;
  final String name;
  final Matrix4 transform;
  final bool visible;
  final List<Component> components;
  final bool applyStage;
  final List<String> lazySubtrees;
  final bool streamAllLazySubtrees;
  final SceneRenderPolicy3d? renderPolicy;
  final SceneModelVariantController variantController;

  @override
  State<_FsceneAssetWidget> createState() => _FsceneAssetWidgetState();
}

class _FsceneAssetWidgetState extends State<_FsceneAssetWidget> {
  Node? _root;
  String? _claimedPath;
  String? _claimedPackage;
  int _generation = 0;
  Scene? _scene;
  bool _loadedDependencies = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scene = SceneScope.maybeOf(context)?.scene;
    if (_loadedDependencies && identical(scene, _scene)) return;
    _loadedDependencies = true;
    _scene = scene;
    _load();
  }

  @override
  void didUpdateWidget(_FsceneAssetWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.assetPackage != widget.assetPackage) {
      _load();
    } else if (oldWidget.applyStage != widget.applyStage ||
        oldWidget.streamAllLazySubtrees != widget.streamAllLazySubtrees ||
        !_sameStrings(oldWidget.lazySubtrees, widget.lazySubtrees)) {
      _load();
    } else if (oldWidget.variantController.requested !=
        widget.variantController.requested) {
      widget.variantController.apply();
    } else if (!identical(oldWidget.renderPolicy, widget.renderPolicy)) {
      final root = _root;
      final policy = widget.renderPolicy;
      if (root != null && policy != null) applySceneRenderPolicy(root, policy);
    }
  }

  static bool _sameStrings(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _streamRequested(Node root) async {
    final selected = selectFsceneLazySubtrees(
      root,
      names: widget.lazySubtrees,
      all: widget.streamAllLazySubtrees,
    );
    for (final node in selected) {
      await loadSceneSubtree(node, package: widget.assetPackage);
    }
  }

  Future<void> _streamAndApplyPolicy(Node root) async {
    await _streamRequested(root);
    final policy = widget.renderPolicy;
    if (policy != null) applySceneRenderPolicy(root, policy);
    widget.variantController
      ..bind(root)
      ..apply();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final oldPath = _claimedPath;
    final oldPackage = _claimedPackage;
    _claimedPath = null;
    _claimedPackage = null;
    _root = null;
    widget.variantController.bind(null);
    if (mounted) setState(() {});
    if (oldPath != null) {
      await releaseScene(oldPath, package: oldPackage);
    }
    final path = widget.path;
    final assetPackage = widget.assetPackage;
    try {
      late Node loadedRoot;
      final root = loadedRoot = await loadScene(
        path,
        package: assetPackage,
        applyStageTo: widget.applyStage ? _scene : null,
        onReload: (_) {
          if (mounted && generation == _generation) {
            unawaited(_streamAndApplyPolicy(loadedRoot));
            setState(() {});
          }
        },
      );
      await _streamAndApplyPolicy(root);
      if (!mounted || generation != _generation) {
        await releaseScene(path, package: assetPackage);
        return;
      }
      _claimedPath = path;
      _claimedPackage = assetPackage;
      setState(() => _root = root);
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _root = null);
    }
  }

  @override
  void dispose() {
    _generation++;
    final path = _claimedPath;
    if (path != null) {
      releaseScene(path, package: _claimedPackage);
    }
    widget.variantController.bind(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SceneNode(
    name: widget.name,
    transform: widget.transform,
    visible: widget.visible,
    components: widget.components,
    children: [if (_root case final root?) SceneNodeHost(node: root)],
  );
}

/// Host-owned Flutter widget slots referenced by portable ECS components.
class SceneWidgetRegistry extends ChangeNotifier {
  final Map<String, ({SceneWidgetFactory factory, int revision})> _slots = {};
  int _revision = 0;

  void register(String slot, SceneWidgetFactory factory) {
    _slots[slot] = (factory: factory, revision: ++_revision);
    notifyListeners();
  }

  void unregister(String slot) {
    if (_slots.remove(slot) != null) notifyListeners();
  }

  SceneWidgetFactory? factory(String slot) => _slots[slot]?.factory;
  int revision(String slot) => _slots[slot]?.revision ?? -1;
}

class _EcsEntityMetadata extends Component {
  _EcsEntityMetadata(this.entity, this.layer, this.raycastable);

  final Entity entity;
  final int layer;
  final bool raycastable;

  @override
  void onAttach() {
    node.layers = layer;
    node.raycastable = raycastable;
    enabled = false;
  }
}

void applySceneRenderPolicy(Node root, SceneRenderPolicy3d policy) {
  void apply(Node node) {
    node
      ..frustumCulled = policy.frustumCulled
      ..lightChannelMask = policy.lightChannelMask
      ..shadowStatic = policy.shadowStatic
      ..castsShadows = policy.castsShadows;
    if (policy.recursive) {
      for (final child in node.children) {
        apply(child);
      }
    }
  }

  apply(root);
}

class _RenderPolicyComponent extends Component {
  SceneRenderPolicy3d? _policy;

  void applyPolicy(SceneRenderPolicy3d policy) {
    _policy = policy;
    if (isAttached) applySceneRenderPolicy(node, policy);
  }

  @override
  void onAttach() {
    final policy = _policy;
    if (policy != null) applySceneRenderPolicy(node, policy);
    enabled = false;
  }
}

/// Async Gaussian-splat cache. Listen to this registry to rebuild on loads.
class SceneSplatRegistry extends ChangeNotifier {
  final Map<String, GaussianSplats> _assets = {};
  final Map<String, Future<GaussianSplats>> _loading = {};

  GaussianSplats? resolve(String asset) => _assets[asset];

  void register(String asset, GaussianSplats splats) {
    _assets[asset] = splats;
    notifyListeners();
  }

  Future<GaussianSplats> loadAsset(String asset) =>
      _loading.putIfAbsent(asset, () async {
        try {
          final splats = await GaussianSplats.fromAsset(asset);
          _assets[asset] = splats;
          notifyListeners();
          return splats;
        } finally {
          _loading.remove(asset);
        }
      });
}

/// Async texture cache used by portable [SceneTexture3d] asset references.
class SceneTextureRegistry extends ChangeNotifier {
  final Map<String, TextureSource> _assets = {};
  final Map<String, Future<TextureSource>> _loading = {};

  String _key(String asset, SceneTextureSampling3d sampling) => [
    asset,
    sampling.mipmaps,
    sampling.minFilter.name,
    sampling.magFilter.name,
    sampling.mipFilter.name,
    sampling.maxAnisotropy,
    sampling.addressMode.name,
  ].join(':');

  TextureSource? resolve(
    String asset, {
    SceneTextureSampling3d sampling = const SceneTextureSampling3d(),
  }) => _assets[_key(asset, sampling)];

  void register(
    String asset,
    TextureSource texture, {
    SceneTextureSampling3d sampling = const SceneTextureSampling3d(),
  }) {
    _assets[_key(asset, sampling)] = texture;
    notifyListeners();
  }

  Future<TextureSource> loadAsset(
    String asset, {
    SceneTextureSampling3d sampling = const SceneTextureSampling3d(),
  }) {
    final key = _key(asset, sampling);
    return _loading.putIfAbsent(key, () async {
      try {
        final texture = await loadTexture(
          asset,
          sampling: _textureSampling(sampling),
        );
        _assets[key] = texture;
        notifyListeners();
        return texture;
      } finally {
        _loading.remove(key);
      }
    });
  }
}

TextureSampling _textureSampling(SceneTextureSampling3d value) =>
    TextureSampling(
      mipmaps: value.mipmaps,
      minFilter: value.minFilter == SceneTextureFilter3d.nearest
          ? scene_gpu.MinMagFilter.nearest
          : scene_gpu.MinMagFilter.linear,
      magFilter: value.magFilter == SceneTextureFilter3d.nearest
          ? scene_gpu.MinMagFilter.nearest
          : scene_gpu.MinMagFilter.linear,
      mipFilter: value.mipFilter == SceneTextureMipFilter3d.nearest
          ? scene_gpu.MipFilter.nearest
          : scene_gpu.MipFilter.linear,
      maxAnisotropy: value.maxAnisotropy,
      addressMode: switch (value.addressMode) {
        SceneTextureAddressMode3d.repeat => scene_gpu.SamplerAddressMode.repeat,
        SceneTextureAddressMode3d.clampToEdge =>
          scene_gpu.SamplerAddressMode.clampToEdge,
        SceneTextureAddressMode3d.mirrorRepeat =>
          scene_gpu.SamplerAddressMode.mirror,
      },
    );

/// Host-owned live texture slots referenced by portable scene materials.
///
/// A video/camera plugin, widget capture, or native integration registers the
/// concrete Flutter Scene [TextureSource]; ECS and Lua only retain its name.
class SceneLiveTextureRegistry extends ChangeNotifier {
  final Map<String, TextureSource> _sources = {};

  TextureSource? resolve(String name) => _sources[name];
  Iterable<String> get names => _sources.keys;

  void register(String name, TextureSource source) {
    if (name.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    _sources[name] = source;
    notifyListeners();
  }

  void unregister(String name) {
    if (_sources.remove(name) != null) notifyListeners();
  }
}

/// Asynchronous `.cube` color-grading asset cache.
class SceneColorLutRegistry extends ChangeNotifier {
  final Map<String, ColorLut> _assets = {};
  final Map<String, Future<ColorLut>> _loading = {};

  ColorLut? resolve(String asset) => _assets[asset];

  Future<ColorLut> loadAsset(String asset) =>
      _loading.putIfAbsent(asset, () async {
        try {
          final lut = await ColorLut.fromCubeAsset(asset);
          _assets[asset] = lut;
          notifyListeners();
          return lut;
        } finally {
          _loading.remove(asset);
        }
      });
}

/// Host-owned runtime model sources referenced by stable ECS/Lua names.
///
/// Register a [MemoryModelSource] for downloaded/generated GLB bytes, or a
/// custom [SceneModelSource] whose `createNode` imports multi-file glTF or any
/// other application-specific representation.
class SceneModelSourceRegistry extends ChangeNotifier {
  final Map<String, SceneModelSource> _sources = {};

  SceneModelSource? resolve(String name) => _sources[name];
  Iterable<String> get names => _sources.keys;

  void register(String name, SceneModelSource source) {
    if (name.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    _sources[name] = source;
    notifyListeners();
  }

  void unregister(String name) {
    if (_sources.remove(name) != null) notifyListeners();
  }
}

/// Host-owned pre-baked irradiance fields referenced by portable ECS names.
class SceneIrradianceBakeRegistry extends ChangeNotifier {
  final Map<String, IrradianceFieldBake> _bakes = {};

  IrradianceFieldBake? resolve(String name) => _bakes[name];
  Iterable<String> get names => _bakes.keys;

  void register(String name, IrradianceFieldBake bake) {
    if (name.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    _bakes[name] = bake;
    notifyListeners();
  }

  void unregister(String name) {
    if (_bakes.remove(name) != null) notifyListeners();
  }
}

/// Async shader-bundle and FMAT cache used by portable custom materials.
class SceneShaderMaterialRegistry extends ChangeNotifier {
  final Map<String, scene_gpu.Shader> _shaders = {};
  final Map<String, Future<scene_gpu.Shader>> _shaderLoads = {};
  final Map<String, PreprocessedMaterial> _fmat = {};
  final Map<String, Future<PreprocessedMaterial>> _fmatLoads = {};
  final Map<String, PreprocessedMaterial> _fmatInstances = {};
  final Map<String, Future<PreprocessedMaterial>> _fmatInstanceLoads = {};

  SceneShaderMaterialCheckpoint captureCheckpoint() =>
      SceneShaderMaterialCheckpoint._(
        Map.of(_shaders),
        Map.of(_fmat),
        Map.of(_fmatInstances),
      );

  void restoreCheckpoint(SceneShaderMaterialCheckpoint checkpoint) {
    _shaders
      ..clear()
      ..addAll(checkpoint._shaders);
    _fmat
      ..clear()
      ..addAll(checkpoint._fmat);
    _fmatInstances
      ..clear()
      ..addAll(checkpoint._fmatInstances);
    notifyListeners();
  }

  String _shaderKey(String bundle, String entry, String? package) =>
      '${package ?? ''}:$bundle:$entry';

  scene_gpu.Shader? resolveShader(
    String bundle,
    String entry,
    String? package,
  ) => _shaders[_shaderKey(bundle, entry, package)];

  Future<scene_gpu.Shader> loadShader(
    String bundle,
    String entry,
    String? package,
  ) {
    final cacheKey = _shaderKey(bundle, entry, package);
    final ready = _shaders[cacheKey];
    if (ready != null) return Future.value(ready);
    return _shaderLoads.putIfAbsent(cacheKey, () async {
      try {
        final key = await scene_gpu.resolveShaderBundleKey(
          bundle,
          package: package,
        );
        final library = await scene_gpu.loadShaderLibraryAsync(key);
        final shader = library?[entry];
        if (shader == null) {
          throw StateError('Shader $entry is missing from $bundle');
        }
        _shaders[cacheKey] = shader;
        notifyListeners();
        return shader;
      } finally {
        _shaderLoads.remove(cacheKey);
      }
    });
  }

  Future<scene_gpu.Shader> reloadShader(
    String bundle,
    String entry,
    String? package,
  ) async {
    final cacheKey = _shaderKey(bundle, entry, package);
    final pending = _shaderLoads[cacheKey];
    if (pending != null) await pending;
    final previous = _shaders.remove(cacheKey);
    try {
      return await loadShader(bundle, entry, package);
    } catch (_) {
      if (previous != null) _shaders[cacheKey] = previous;
      notifyListeners();
      rethrow;
    }
  }

  PreprocessedMaterial? resolveFmat(String asset) => _fmat[asset];

  PreprocessedMaterial? resolveFmatInstance(String asset, int instanceKey) =>
      _fmatInstances['$asset#$instanceKey'];

  Future<PreprocessedMaterial> loadFmat(String asset) {
    final ready = _fmat[asset];
    if (ready != null) return Future.value(ready);
    return _fmatLoads.putIfAbsent(asset, () async {
      try {
        final material = await loadFmatMaterial(asset);
        _fmat[asset] = material;
        notifyListeners();
        return material;
      } finally {
        _fmatLoads.remove(asset);
      }
    });
  }

  Future<PreprocessedMaterial> reloadFmat(String asset) async {
    final pending = _fmatLoads[asset];
    if (pending != null) await pending;
    final previous = _fmat.remove(asset);
    final previousInstances = <String, PreprocessedMaterial>{
      for (final entry in _fmatInstances.entries)
        if (entry.key.startsWith('$asset#')) entry.key: entry.value,
    };
    _fmatInstances.removeWhere((key, _) => key.startsWith('$asset#'));
    try {
      return await loadFmat(asset);
    } catch (_) {
      if (previous != null) _fmat[asset] = previous;
      _fmatInstances.addAll(previousInstances);
      notifyListeners();
      rethrow;
    }
  }

  Future<PreprocessedMaterial> loadFmatInstance(String asset, int instanceKey) {
    final key = '$asset#$instanceKey';
    final ready = _fmatInstances[key];
    if (ready != null) return Future.value(ready);
    return _fmatInstanceLoads.putIfAbsent(key, () async {
      try {
        final material = await loadFmatMaterial(asset);
        _fmatInstances[key] = material;
        notifyListeners();
        return material;
      } finally {
        _fmatInstanceLoads.remove(key);
      }
    });
  }
}

final class SceneShaderMaterialCheckpoint {
  const SceneShaderMaterialCheckpoint._(
    this._shaders,
    this._fmat,
    this._fmatInstances,
  );

  final Map<String, scene_gpu.Shader> _shaders;
  final Map<String, PreprocessedMaterial> _fmat;
  final Map<String, PreprocessedMaterial> _fmatInstances;
}

final class SceneShaderReload {
  const SceneShaderReload(this.bundle, this.entry, {this.package});
  final String bundle;
  final String entry;
  final String? package;
}

final class SceneMaterialReload {
  const SceneMaterialReload(this.asset);
  final String asset;
}

extension SceneHotReloadDrivers on SceneShaderMaterialRegistry {
  void registerHotReloadDrivers(HotReloadCoordinator coordinator) {
    coordinator.registerDriver(HotReloadKind.shader, (context, payload) async {
      if (payload is! SceneShaderReload) {
        throw ArgumentError('Shader reload requires SceneShaderReload');
      }
      final checkpoint = captureCheckpoint();
      await reloadShader(payload.bundle, payload.entry, payload.package);
      return () => restoreCheckpoint(checkpoint);
    });
    coordinator.registerDriver(HotReloadKind.material, (
      context,
      payload,
    ) async {
      if (payload is! SceneMaterialReload) {
        throw ArgumentError('Material reload requires SceneMaterialReload');
      }
      final checkpoint = captureCheckpoint();
      await reloadFmat(payload.asset);
      return () => restoreCheckpoint(checkpoint);
    });
  }
}

/// Retained imperative playback bridge for one declaratively mounted model.
///
/// Flutter Scene owns clip evaluation; this controller reconciles portable
/// ECS animation state with clips bound to the current imported model root.
class SceneModelAnimationController {
  Node? _root;
  final Map<String, AnimationClip> _clips = {};
  final Map<String, SceneAnimation3d> _previous = {};
  final Map<String, int> _seekRevisions = {};
  final Map<String, scene_animation.Animation> _authored = {};
  final Map<String, int> _authoredRevisions = {};
  final Map<String, List<scene_animation.Animation>> _shadowedAnimations = {};

  void bind(Node? root) {
    final previousRoot = _root;
    if (previousRoot != null) {
      for (final clip in _clips.values) {
        clip.stop();
        previousRoot.removeAnimationClip(clip);
      }
      for (final animation in _authored.values) {
        previousRoot.parsedAnimations.remove(animation);
      }
      for (final animations in _shadowedAnimations.values) {
        previousRoot.parsedAnimations.addAll(animations);
      }
    }
    _root = root;
    _clips.clear();
    _previous.clear();
    _seekRevisions.clear();
    _authored.clear();
    _authoredRevisions.clear();
    _shadowedAnimations.clear();
  }

  void apply(
    Iterable<SceneAnimation3d> animations, {
    Iterable<SceneAuthoredAnimation3d> authored = const [],
  }) {
    final root = _root;
    if (root == null) return;
    _reconcileAuthored(root, authored);
    final specs = {
      for (final animation in animations) animation.name: animation,
    };
    for (final entry in _clips.entries.toList()) {
      if (specs.containsKey(entry.key)) continue;
      entry.value.stop();
      root.removeAnimationClip(entry.value);
      _clips.remove(entry.key);
      _previous.remove(entry.key);
      _seekRevisions.remove(entry.key);
    }
    for (final spec in specs.values) {
      if (spec.name.isEmpty) continue;
      var clip = _clips[spec.name];
      if (clip == null) {
        final animation = root.findAnimationByName(spec.name);
        if (animation == null) continue;
        clip = root.createAnimationClip(animation);
        _clips[spec.name] = clip;
      }
      clip
        ..loop = spec.loop
        ..weight = spec.weight
        ..playbackTimeScale = spec.speed;
      final previous = _previous[spec.name];
      final seekChanged = _seekRevisions[spec.name] != spec.seekRevision;
      if (seekChanged) {
        clip.seek(spec.seekTime);
        _seekRevisions[spec.name] = spec.seekRevision;
      }
      if (spec.playing) {
        if (!seekChanged &&
            previous != null &&
            !previous.playing &&
            !spec.loop) {
          clip.replay();
        } else {
          clip.play();
        }
      } else {
        clip.pause();
      }
      _previous[spec.name] = SceneAnimation3d(
        spec.name,
        playing: spec.playing,
        loop: spec.loop,
        weight: spec.weight,
        speed: spec.speed,
        seekTime: spec.seekTime,
        seekRevision: spec.seekRevision,
      );
    }
  }

  AnimationClip? clip(String name) => _clips[name];

  void _reconcileAuthored(
    Node root,
    Iterable<SceneAuthoredAnimation3d> definitions,
  ) {
    final next = {
      for (final definition in definitions) definition.name: definition,
    };
    for (final name in _authored.keys.toList()) {
      if (next.containsKey(name)) continue;
      _removeAuthored(root, name);
    }
    for (final definition in next.values) {
      if (_authoredRevisions[definition.name] == definition.revision) continue;
      _removeAuthored(root, definition.name);
      final shadowed = root.parsedAnimations
          .where((animation) => animation.name == definition.name)
          .toList();
      root.parsedAnimations.removeWhere(
        (animation) => animation.name == definition.name,
      );
      if (shadowed.isNotEmpty) {
        _shadowedAnimations[definition.name] = shadowed;
      }
      final animation = realizeSceneAuthoredAnimation(definition, root.name);
      root.addParsedAnimation(animation);
      _authored[definition.name] = animation;
      _authoredRevisions[definition.name] = definition.revision;
    }
  }

  void _removeAuthored(Node root, String name) {
    final clip = _clips.remove(name);
    if (clip != null) {
      clip.stop();
      root.removeAnimationClip(clip);
    }
    final animation = _authored.remove(name);
    if (animation != null) root.parsedAnimations.remove(animation);
    final shadowed = _shadowedAnimations.remove(name);
    if (shadowed != null) root.parsedAnimations.addAll(shadowed);
    _authoredRevisions.remove(name);
    _previous.remove(name);
    _seekRevisions.remove(name);
  }
}

/// Converts one backend-neutral authored clip to Flutter Scene timelines.
scene_animation.Animation realizeSceneAuthoredAnimation(
  SceneAuthoredAnimation3d spec,
  String rootName,
) => scene_animation.Animation(
  name: spec.name,
  channels: [
    for (final channel in spec.channels)
      scene_animation.AnimationChannel(
        bindTarget: scene_animation.BindKey(
          nodeName: channel.node.isEmpty ? rootName : channel.node,
          property: switch (channel.property) {
            SceneAnimationProperty3d.translation =>
              scene_animation.AnimationProperty.translation,
            SceneAnimationProperty3d.rotation =>
              scene_animation.AnimationProperty.rotation,
            SceneAnimationProperty3d.scale =>
              scene_animation.AnimationProperty.scale,
            SceneAnimationProperty3d.weights =>
              scene_animation.AnimationProperty.weights,
          },
        ),
        resolver: switch (channel.property) {
          SceneAnimationProperty3d.translation =>
            scene_animation.PropertyResolver.makeTranslationTimeline(
              channel.times,
              [
                for (final value in channel.values)
                  Vector3(value[0], value[1], value[2]),
              ],
            ),
          SceneAnimationProperty3d.rotation =>
            scene_animation.PropertyResolver.makeRotationTimeline(
              channel.times,
              [
                for (final value in channel.values)
                  Quaternion(value[0], value[1], value[2], value[3])
                    ..normalize(),
              ],
            ),
          SceneAnimationProperty3d.scale =>
            scene_animation.PropertyResolver.makeScaleTimeline(channel.times, [
              for (final value in channel.values)
                Vector3(value[0], value[1], value[2]),
            ]),
          SceneAnimationProperty3d.weights =>
            scene_animation.PropertyResolver.makeMorphWeightsTimeline(
              channel.times,
              Float32List.fromList(
                channel.values.expand((value) => value).toList(),
              ),
              targetCount: channel.values.first.length,
            ),
        },
      ),
  ],
);

/// Resolves a portable selector against an imported Flutter Scene subtree.
///
/// `.` selects the root, `0/2` is a stable child-index path, a slash-separated
/// name path walks direct children, and a single name performs depth-first
/// lookup. Inventories expose both path forms so duplicate names remain
/// addressable through their index path.
Node? selectSceneModelNode(Node root, String selector) {
  if (selector.isEmpty || selector == '.') return root;
  final segments = selector
      .split('/')
      .where((part) => part.isNotEmpty)
      .toList();
  if (segments.isNotEmpty &&
      segments.every((part) => int.tryParse(part) != null)) {
    Node current = root;
    for (final segment in segments) {
      final index = int.parse(segment);
      if (index < 0 || index >= current.children.length) return null;
      current = current.children[index];
    }
    return current;
  }
  if (segments.length > 1) {
    Node current = root;
    var index = segments.first == root.name ? 1 : 0;
    for (; index < segments.length; index++) {
      Node? next;
      for (final child in current.children) {
        if (child.name == segments[index]) {
          next = child;
          break;
        }
      }
      if (next == null) return null;
      current = next;
    }
    return current;
  }
  return root.name == selector ? root : root.getChildByName(selector);
}

class _ModelNodeSnapshot {
  _ModelNodeSnapshot(Node node)
    : visible = node.visible,
      position = node.position,
      rotation = node.rotation,
      scale = node.scale,
      morphWeights = node.morphWeights?.toList();

  final bool visible;
  final Vector3 position;
  final Quaternion rotation;
  final Vector3 scale;
  final List<double>? morphWeights;

  void restore(Node node) {
    node
      ..visible = visible
      ..position = position
      ..rotation = rotation
      ..scale = scale;
    if (morphWeights != null && node.morphTargetCount > 0) {
      node.setMorphWeights(morphWeights!);
    }
  }
}

class _AppliedModelNodeOverride {
  _AppliedModelNodeOverride(this.node, this.original);
  final Node node;
  final _ModelNodeSnapshot original;
}

/// Retained bridge for path-addressed changes inside an imported model.
class SceneModelNodeController {
  SceneModelNodeController(this.entity, this.registry);

  final Entity entity;
  final SceneModelNodeRegistry? registry;
  Node? _root;
  final Map<String, _AppliedModelNodeOverride> _applied = {};

  void bind(Node? root) {
    for (final applied in _applied.values) {
      applied.original.restore(applied.node);
    }
    _applied.clear();
    _root = root;
    if (root == null) registry?.clear(entity.id);
  }

  void apply(Map<String, SceneModelNodeOverride3d> overrides) {
    final root = _root;
    if (root == null) return;
    for (final selector in _applied.keys.toList()) {
      if (overrides.containsKey(selector)) continue;
      final previous = _applied.remove(selector)!;
      previous.original.restore(previous.node);
    }
    for (final entry in overrides.entries) {
      final node = selectSceneModelNode(root, entry.key);
      final previous = _applied[entry.key];
      if (node == null) {
        if (previous != null) {
          previous.original.restore(previous.node);
          _applied.remove(entry.key);
        }
        continue;
      }
      if (previous == null || !identical(previous.node, node)) {
        previous?.original.restore(previous.node);
        _applied[entry.key] = _AppliedModelNodeOverride(
          node,
          _ModelNodeSnapshot(node),
        );
      }
      final override = entry.value;
      if (override.visible case final visible?) node.visible = visible;
      if (override.position case final position?) node.position = position;
      if (override.rotation case final rotation?) node.rotation = rotation;
      if (override.scale case final scale?) node.scale = scale;
      if (override.morphWeights case final weights?) {
        if (node.morphTargetCount > 0) node.setMorphWeights(weights);
      }
    }
    registry?.replace(entity.id, _inventory(root));
  }

  static List<SceneModelNodeState3d> _inventory(Node root) {
    final result = <SceneModelNodeState3d>[];
    void visit(Node node, String path, String namePath, String? parentPath) {
      result.add(
        SceneModelNodeState3d(
          path: path,
          namePath: namePath,
          name: node.name,
          parentPath: parentPath,
          visible: node.visible,
          position: node.position,
          rotation: node.rotation,
          scale: node.scale,
          worldPosition: node.globalTransform.getTranslation(),
          morphTargetNames: node.morphTargetNames,
          morphWeights: node.morphWeights?.toList(),
        ),
      );
      for (var index = 0; index < node.children.length; index++) {
        final child = node.children[index];
        visit(
          child,
          path == '.' ? '$index' : '$path/$index',
          namePath.isEmpty ? child.name : '$namePath/${child.name}',
          path,
        );
      }
    }

    visit(root, '.', root.name, null);
    return result;
  }
}

/// Retained bridge for `KHR_materials_variants` on imported model subtrees.
class SceneModelVariantController {
  SceneModelVariantController(this.entity, this.registry);

  final Entity entity;
  final SceneModelVariantRegistry? registry;
  Node? _root;
  String? requested;

  void bind(Node? root) {
    _root = root;
    if (root == null) registry?.clear(entity.id);
  }

  void apply() {
    final root = _root;
    if (root == null) return;
    final components = MaterialsVariantsComponent.allOf(root);
    final available = <String>{
      for (final component in components) ...component.variants,
    }.toList(growable: false);
    String? error;
    var applied = false;
    for (final component in components) {
      if (requested == null || component.variants.contains(requested)) {
        component.select(requested);
        applied = true;
      } else {
        component.select(null);
      }
    }
    if (requested != null && !applied) {
      error = 'Unknown material variant "$requested"';
    }
    registry?.replace(
      entity.id,
      SceneModelVariantState3d(
        available: available,
        selected: applied ? requested : null,
        error: error,
      ),
    );
  }
}

/// Shared async cache for equirectangular HDR/EXR/LDR and pre-baked KTX2 IBL.
class SceneEnvironmentRegistry extends ChangeNotifier
    implements SceneEnvironmentAssetBackend {
  final Map<String, EnvironmentMap> _assets = {};
  final Map<String, Future<EnvironmentMap>> _loading = {};
  final Map<String, Object> _errors = {};

  String _key(SceneEnvironmentAssetRequest request) => [
    request.asset,
    request.kind.name,
    request.maxWidth,
    request.diffuseSphericalHarmonicsAsset ?? '',
  ].join('|');

  EnvironmentMap? resolve(SceneEnvironmentAssetRequest request) =>
      _assets[_key(request)];

  @override
  Future<void> load(SceneEnvironmentAssetRequest request) async {
    await loadEnvironment(request);
  }

  Future<EnvironmentMap> loadEnvironment(SceneEnvironmentAssetRequest request) {
    final key = _key(request);
    final ready = _assets[key];
    if (ready != null) return Future.value(ready);
    return _loading.putIfAbsent(key, () async {
      _errors.remove(key);
      try {
        final kind = request.kind == SceneEnvironmentAssetKind.auto
            ? (request.asset.toLowerCase().endsWith('.ktx2')
                  ? SceneEnvironmentAssetKind.ktx2
                  : SceneEnvironmentAssetKind.equirectangular)
            : request.kind;
        final environment = switch (kind) {
          SceneEnvironmentAssetKind.ktx2 => EnvironmentMap.fromKtx2Asset(
            assetPath: request.asset,
            diffuseShAssetPath: request.diffuseSphericalHarmonicsAsset,
          ),
          SceneEnvironmentAssetKind.auto ||
          SceneEnvironmentAssetKind.equirectangular =>
            EnvironmentMap.fromEquirectImageAsset(
              assetPath: request.asset,
              maxWidth: request.maxWidth,
            ),
        };
        final result = await environment;
        _assets[key] = result;
        notifyListeners();
        return result;
      } catch (error) {
        _errors[key] = error;
        notifyListeners();
        rethrow;
      } finally {
        _loading.remove(key);
      }
    });
  }

  @override
  SceneEnvironmentAssetState state(SceneEnvironmentAssetRequest request) {
    final key = _key(request);
    if (_assets.containsKey(key)) return SceneEnvironmentAssetState.loaded;
    if (_loading.containsKey(key)) return SceneEnvironmentAssetState.loading;
    if (_errors.containsKey(key)) return SceneEnvironmentAssetState.failed;
    return SceneEnvironmentAssetState.notLoaded;
  }

  @override
  Object? error(SceneEnvironmentAssetRequest request) => _errors[_key(request)];
}

/// Flutter Scene realization backend for extracted ECS scene components.
///
/// Geometry objects are cached once per adapter. Construct this only after
/// Flutter GPU has been enabled and the Flutter binding has initialized.
class FlutterSceneAdapter {
  FlutterSceneAdapter({
    this.materialResolver,
    this.semanticActionHandler,
    this.widgetRegistry,
    this.splatRegistry,
    this.textureRegistry,
    this.liveTextureRegistry,
    this.colorLutRegistry,
    this.modelSourceRegistry,
    this.irradianceBakeRegistry,
    this.environmentRegistry,
    this.shaderMaterialRegistry,
    this.modelNodeRegistry,
    this.modelVariantRegistry,
  });

  /// Optional custom material hook. When absent, portable material components
  /// are realized with Flutter Scene's built-in material classes.
  final SceneMaterialResolver? materialResolver;
  final SceneSemanticActionHandler? semanticActionHandler;
  final SceneWidgetRegistry? widgetRegistry;
  final SceneSplatRegistry? splatRegistry;
  final SceneTextureRegistry? textureRegistry;
  final SceneLiveTextureRegistry? liveTextureRegistry;
  final SceneColorLutRegistry? colorLutRegistry;
  final SceneModelSourceRegistry? modelSourceRegistry;
  final SceneIrradianceBakeRegistry? irradianceBakeRegistry;
  final SceneEnvironmentRegistry? environmentRegistry;
  final SceneShaderMaterialRegistry? shaderMaterialRegistry;
  final SceneModelNodeRegistry? modelNodeRegistry;
  final SceneModelVariantRegistry? modelVariantRegistry;
  late final SceneResourceBackend _resourceBackend =
      _FlutterSceneResourceBackend();
  final CuboidGeometry _box = CuboidGeometry(Vector3.all(1));
  final SphereGeometry _sphere = SphereGeometry(radius: .5);
  final IcosphereGeometry _icosphere = IcosphereGeometry(radius: .5);
  final PlaneGeometry _plane = PlaneGeometry();
  final CylinderGeometry _cylinder = CylinderGeometry();
  final CapsuleGeometry _capsule = CapsuleGeometry(radius: .25, height: .5);
  final TorusGeometry _torus = TorusGeometry();
  final DiscGeometry _disc = DiscGeometry();
  final RingGeometry _ring = RingGeometry();
  final WedgeGeometry _wedge = WedgeGeometry(Vector3.all(1));
  final Map<Entity, ({int signature, ParticleEmitterComponent component})>
  _particleEmitters = {};
  final Map<Entity, SceneModelAnimationController> _modelAnimations = {};
  final Map<Entity, SceneModelNodeController> _modelNodes = {};
  final Map<Entity, SceneModelVariantController> _modelVariants = {};
  final Map<Entity, ({int signature, MeshParticleEmitterComponent component})>
  _meshParticleEmitters = {};
  final Map<
    Entity,
    ({int maxPoints, int clearRevision, TrailComponent component})
  >
  _trails = {};
  final Map<
    Entity,
    ({
      int signature,
      int revision,
      InstancedMesh mesh,
      InstancedMeshComponent component,
    })
  >
  _instancedMeshes = {};
  final Map<Entity, ({int signature, LodComponent component})> _lods = {};
  final Map<
    Entity,
    ({
      int signature,
      int revision,
      BillboardGeometry geometry,
      Material material,
    })
  >
  _billboards = {};
  final Map<
    Entity,
    ({int signature, int revision, MeshGeometry geometry, Material material})
  >
  _sweptGeometries = {};
  final Map<
    Entity,
    ({AudioPlayback playback, scene_audio.ClipAudioSource source})
  >
  _audioSources = {};
  final Map<Entity, scene_audio.AudioListener> _audioListeners = {};
  final Map<Entity, EnvironmentVolumeComponent> _environmentVolumes = {};
  final Map<Entity, ({int revision, ReflectionProbeComponent component})>
  _reflectionProbes = {};
  final Map<Entity, PlanarReflectorComponent> _planarReflectors = {};
  final Map<Entity, ({int revision, IrradianceVolumeComponent component})>
  _irradianceVolumes = {};
  final Map<Entity, _RetainedSemantics> _semantics = {};
  final Map<Entity, ({int signature, WidgetComponent component})>
  _widgetSurfaces = {};
  final Map<Entity, ({String asset, SplatComponent component})> _splats = {};
  final Map<int, ShaderMaterial> _shaderMaterials = {};
  final Map<
    Entity,
    ({int revision, double normalOffset, LineSegmentsGeometry geometry})
  >
  _lineSegments = {};
  final Map<
    Entity,
    ({int signature, Matrix4 transform, PolylineGeometry geometry})
  >
  _polylines = {};
  final Map<
    Entity,
    ({
      int revision,
      SceneMeshTopology topology,
      bool dynamic,
      int morphTargets,
      Geometry geometry,
    })
  >
  _proceduralMeshes = {};
  final Map<Entity, _MorphWeightsComponent> _morphWeights = {};
  final Map<Entity, _HighlightComponent> _highlights = {};
  final Map<Entity, _RenderPolicyComponent> _renderPolicies = {};
  final Map<String, ({int signature, RenderTexture texture, int request})>
  _renderTargets = {};
  final Map<int, Material> _materials = {};
  int _autoExposureResetRevision = -1;
  SceneSkyKind _skyKind = SceneSkyKind.none;
  ShaderSkySource? _skySource;
  SkyEnvironment? _skyEnvironment;
  SunLight? _sunLight;
  int _skyInvalidationRevision = -1;
  String? _environmentAssetKey;

  Widget mesh({
    required Entity entity,
    required SceneMesh3d mesh,
    required SceneMaterial3d? material,
    Vector3? position,
    Matrix4? transform,
    List<Component> components = const [],
  }) {
    final nodeTransform = sceneMeshNodeTransform(
      mesh: mesh,
      position: position,
      transform: transform,
    );
    return SceneMesh(
      key: ValueKey<String>('ecs-scene-mesh-${entity.id}'),
      name: 'ecs-scene-mesh-${entity.id}',
      geometry: geometry(mesh.primitive),
      material: _resolveMaterial(material, mesh),
      position: nodeTransform.position,
      transform: nodeTransform.transform,
      scale: nodeTransform.scale,
      visible: mesh.visible,
      components: components,
    );
  }

  /// Casts against realized render geometry and resolves the hit back to ECS.
  ScenePickHit3d? raycast(
    Scene scene,
    Vector3 origin,
    Vector3 direction, {
    double maxDistance = double.infinity,
    int layerMask = 0xFFFFFFFF,
    bool includeInvisible = false,
  }) {
    final hit = scene.raycast(
      Ray.originDirection(origin, direction.normalized()),
      maxDistance: maxDistance,
      where: (node) {
        final metadata = _metadataFor(node);
        return metadata != null &&
            metadata.raycastable &&
            (metadata.layer & layerMask) != 0;
      },
      includeInvisible: includeInvisible,
    );
    return hit == null ? null : _portableHit(hit);
  }

  /// Creates the backend used by the portable render-diagnostics resource.
  SceneRenderDiagnosticsBackend renderDiagnosticsBackend(Scene scene) =>
      _FlutterSceneRenderDiagnosticsBackend(scene);

  /// Returns the retained backend for named, deterministic asset scopes.
  SceneResourceBackend resourceBackend() => _resourceBackend;

  /// Creates a retained custom-effect bridge for one render scene.
  SceneCustomEffectsBackend customEffectsBackend(Scene scene) =>
      _FlutterSceneCustomEffectsBackend(scene);

  /// Creates a multi-pointer bridge that retains Flutter Scene capture state.
  ScenePointerBackend pointerBackend(Scene scene) =>
      _FlutterScenePointerBackend(this, scene);

  ScenePickHit3d? _portableHit(SceneRaycastHit hit) {
    final metadata = _metadataFor(hit.node);
    if (metadata == null) return null;
    return ScenePickHit3d(
      entity: metadata.entity,
      point: hit.worldPoint,
      normal: hit.worldNormal,
      distance: hit.distance,
      uv: hit.uv,
      barycentrics: hit.barycentrics,
      triangleIndex: hit.triangleIndex,
      primitiveIndex: hit.primitiveIndex,
    );
  }

  _EcsEntityMetadata? _metadataFor(Node node) {
    for (Node? current = node; current != null; current = current.parent) {
      final metadata = current.getComponent<_EcsEntityMetadata>();
      if (metadata != null) return metadata;
    }
    return null;
  }

  Widget light({
    required Entity entity,
    required SceneLight3d light,
    Vector3? position,
    Matrix4? transform,
  }) => SceneNode(
    key: ValueKey<String>('ecs-scene-light-${entity.id}'),
    name: 'ecs-scene-light-${entity.id}',
    position: position,
    transform: transform,
    components: [_lightComponent(light)],
  );

  List<Widget> entity(ExtractedSceneEntity entity) {
    final renderPolicy = entity.renderPolicy == null
        ? null
        : _renderPolicyComponent(entity.entity, entity.renderPolicy!);
    final semantics = entity.semantics == null
        ? null
        : _semanticsComponent(entity.entity, entity.semantics!);
    final highlight = entity.highlight == null
        ? null
        : _highlightComponent(entity.entity, entity.highlight!);
    final semanticTarget = entity.mesh != null
        ? 'mesh'
        : entity.proceduralMesh != null
        ? 'procedural_mesh'
        : entity.asset != null
        ? 'asset'
        : entity.widgetSurface != null
        ? 'widget'
        : entity.splat != null
        ? 'splat'
        : entity.instancedMesh != null
        ? 'instances'
        : entity.lod != null
        ? 'lod'
        : entity.billboards != null
        ? 'billboards'
        : entity.sweptGeometry != null
        ? 'swept'
        : entity.lineSegments != null
        ? 'lines'
        : entity.polyline != null
        ? 'polyline'
        : 'standalone';
    return [
      if (entity.light case final sceneLight?)
        light(
          entity: entity.entity,
          light: sceneLight,
          transform: entity.transform,
        ),
      if (entity.mesh case final sceneMesh?)
        mesh(
          entity: entity.entity,
          mesh: sceneMesh,
          material: entity.material,
          transform: entity.transform,
          components: [
            _EcsEntityMetadata(
              entity.entity,
              sceneMesh.renderLayer,
              sceneMesh.raycastable,
            ),
            if (semanticTarget == 'mesh' && semantics != null) semantics,
            if (semanticTarget == 'mesh' && highlight != null) highlight,
            ?renderPolicy,
          ],
        ),
      if (entity.proceduralMesh case final procedural?)
        _proceduralMeshWidget(
          entity.entity,
          procedural,
          entity.material,
          entity.transform,
          semanticTarget == 'procedural_mesh' ? semantics : null,
          semanticTarget == 'procedural_mesh' ? highlight : null,
          renderPolicy,
        ),
      if (entity.asset case final asset?)
        _sceneModel(
          entity.entity,
          asset,
          key: ValueKey<String>('ecs-scene-model-${entity.entity.id}'),
          name: 'ecs-scene-model-${entity.entity.id}',
          transform: entity.transform,
          components: [
            _EcsEntityMetadata(
              entity.entity,
              asset.renderLayer,
              asset.raycastable,
            ),
            if (semanticTarget == 'asset' && semantics != null) semantics,
            if (semanticTarget == 'asset' && highlight != null) highlight,
            ?renderPolicy,
          ],
          renderPolicy: entity.renderPolicy,
        ),
      if (entity.widgetSurface case final surface?)
        if (_widgetSurface(entity.entity, surface) case final component?)
          SceneNode(
            key: ValueKey<String>('ecs-widget-surface-${entity.entity.id}'),
            name: 'ecs-widget-surface-${entity.entity.id}',
            transform: entity.transform,
            visible: surface.visible,
            components: [
              _EcsEntityMetadata(entity.entity, 1, true),
              component,
              if (semanticTarget == 'widget' && semantics != null) semantics,
              if (semanticTarget == 'widget' && highlight != null) highlight,
            ],
          ),
      if (entity.splat case final splat?)
        if (_splat(entity.entity, splat) case final component?)
          SceneNode(
            key: ValueKey<String>('ecs-splat-${entity.entity.id}'),
            name: 'ecs-splat-${entity.entity.id}',
            transform: entity.transform,
            visible: splat.visible,
            components: [
              component,
              if (semanticTarget == 'splat' && semantics != null) semantics,
              if (semanticTarget == 'splat' && highlight != null) highlight,
            ],
          ),
      if (entity.lineSegments case final lines?)
        _lineSegmentMesh(
          entity.entity,
          lines,
          entity.material,
          entity.transform,
          semanticTarget == 'lines' ? semantics : null,
          semanticTarget == 'lines' ? highlight : null,
        ),
      if (entity.polyline case final polyline?)
        _polylineMesh(
          entity.entity,
          polyline,
          entity.material,
          entity.transform,
          semanticTarget == 'polyline' ? semantics : null,
          semanticTarget == 'polyline' ? highlight : null,
        ),
      if (entity.particle case final particle?)
        SceneNode(
          key: ValueKey<String>('ecs-scene-particles-${entity.entity.id}'),
          name: 'ecs-scene-particles-${entity.entity.id}',
          transform: entity.transform,
          components: [_particle(entity.entity, particle)],
        ),
      if (entity.meshParticle case final particle?)
        SceneNode(
          key: ValueKey<String>('ecs-mesh-particles-${entity.entity.id}'),
          name: 'ecs-mesh-particles-${entity.entity.id}',
          transform: entity.transform,
          components: [_meshParticle(entity.entity, particle, entity.material)],
        ),
      if (entity.trail case final trail?)
        SceneNode(
          key: ValueKey<String>('ecs-scene-trail-${entity.entity.id}'),
          name: 'ecs-scene-trail-${entity.entity.id}',
          transform: entity.transform,
          components: [_trail(entity.entity, trail)],
        ),
      if (entity.instancedMesh case final batch?)
        SceneNode(
          key: ValueKey<String>('ecs-instanced-mesh-${entity.entity.id}'),
          name: 'ecs-instanced-mesh-${entity.entity.id}',
          transform: entity.transform,
          visible: batch.mesh.visible,
          components: [
            _instancedMesh(entity.entity, batch, entity.material),
            if (semanticTarget == 'instances' && semantics != null) semantics,
            if (semanticTarget == 'instances' && highlight != null) highlight,
          ],
        ),
      if (entity.lod case final lod?)
        SceneNode(
          key: ValueKey<String>('ecs-lod-${entity.entity.id}'),
          name: 'ecs-lod-${entity.entity.id}',
          transform: Matrix4.copy(entity.transform)
            ..multiply(
              Matrix4.diagonal3(Vector3(lod.width, lod.height, lod.depth)),
            ),
          visible: lod.visible,
          components: [
            _lod(entity.entity, lod, entity.material),
            if (semanticTarget == 'lod' && semantics != null) semantics,
            if (semanticTarget == 'lod' && highlight != null) highlight,
          ],
        ),
      if (entity.billboards case final billboards?)
        _billboard(
          entity.entity,
          billboards,
          entity.material,
          entity.transform,
          semanticTarget == 'billboards' ? semantics : null,
          semanticTarget == 'billboards' ? highlight : null,
        ),
      if (entity.audioSource case final source?)
        SceneNode(
          key: ValueKey<String>('ecs-audio-source-${entity.entity.id}'),
          name: 'ecs-audio-source-${entity.entity.id}',
          transform: entity.transform,
          components: [_audioSource(entity.entity, source)],
        ),
      if (entity.sweptGeometry case final swept?)
        _sweptGeometry(
          entity.entity,
          swept,
          entity.material,
          entity.transform,
          semanticTarget == 'swept' ? semantics : null,
          semanticTarget == 'swept' ? highlight : null,
        ),
      if (entity.audioListener != null)
        SceneNode(
          key: ValueKey<String>('ecs-audio-listener-${entity.entity.id}'),
          name: 'ecs-audio-listener-${entity.entity.id}',
          transform: entity.transform,
          components: [
            _audioListeners.putIfAbsent(
              entity.entity,
              scene_audio.AudioListener.new,
            ),
          ],
        ),
      if (entity.environmentVolume != null ||
          entity.reflectionProbe != null ||
          entity.planarReflector != null ||
          entity.irradianceVolume != null)
        SceneNode(
          key: ValueKey<String>('ecs-environment-feature-${entity.entity.id}'),
          name: 'ecs-environment-feature-${entity.entity.id}',
          transform: entity.transform,
          components: [
            if (entity.environmentVolume case final volume?)
              _environmentVolume(entity.entity, volume),
            if (entity.reflectionProbe case final probe?)
              _reflectionProbe(entity.entity, probe),
            if (entity.planarReflector case final reflector?)
              _planarReflector(entity.entity, reflector),
            if (entity.irradianceVolume case final volume?)
              _irradianceVolume(entity.entity, volume),
          ],
        ),
      if (semanticTarget == 'standalone' && semantics != null)
        SceneNode(
          key: ValueKey<String>('ecs-semantics-${entity.entity.id}'),
          name: 'ecs-semantics-${entity.entity.id}',
          transform: entity.transform,
          components: [semantics, ?highlight],
        ),
      if (semanticTarget == 'standalone' &&
          semantics == null &&
          highlight != null &&
          entity.widgetSurface == null &&
          entity.splat == null)
        SceneNode(
          key: ValueKey<String>('ecs-highlight-${entity.entity.id}'),
          name: 'ecs-highlight-${entity.entity.id}',
          transform: entity.transform,
          components: [highlight],
        ),
    ];
  }

  Widget _sceneModel(
    Entity entity,
    SceneAsset3d asset, {
    required Key key,
    required String name,
    required Matrix4 transform,
    required List<Component> components,
    required SceneRenderPolicy3d? renderPolicy,
  }) {
    if (asset.kind == SceneAssetKind3d.fscene) {
      _modelNodes.remove(entity)?.bind(null);
      final variantController = _modelVariants.putIfAbsent(
        entity,
        () => SceneModelVariantController(entity, modelVariantRegistry),
      )..requested = asset.materialVariant;
      return _FsceneAssetWidget(
        key: key,
        path: asset.path,
        assetPackage: asset.assetPackage,
        name: name,
        transform: transform,
        visible: true,
        components: components,
        applyStage: asset.applyStage,
        lazySubtrees: List.of(asset.lazySubtrees),
        streamAllLazySubtrees: asset.streamAllLazySubtrees,
        renderPolicy: renderPolicy,
        variantController: variantController,
      );
    }
    final animations = [
      for (final animation in asset.animations)
        SceneAnimation3d(
          animation.name,
          playing: animation.playing,
          loop: animation.loop,
          weight: animation.weight,
          speed: animation.speed,
          seekTime: animation.seekTime,
          seekRevision: animation.seekRevision,
        ),
      if (asset.animation case final animation?)
        if (!asset.animations.any((item) => item.name == animation))
          SceneAnimation3d(animation, playing: asset.autoPlay),
    ];
    final animationController = _modelAnimations.putIfAbsent(
      entity,
      SceneModelAnimationController.new,
    )..apply(animations, authored: asset.authoredAnimations);
    final nodeController = _modelNodes.putIfAbsent(
      entity,
      () => SceneModelNodeController(entity, modelNodeRegistry),
    )..apply(asset.nodeOverrides);
    final variantController = _modelVariants.putIfAbsent(
      entity,
      () => SceneModelVariantController(entity, modelVariantRegistry),
    )..requested = asset.materialVariant;
    variantController.apply();
    final sourceName = asset.modelSource;
    final source = sourceName == null
        ? null
        : modelSourceRegistry?.resolve(sourceName);
    if (sourceName != null && source == null) {
      nodeController.bind(null);
      variantController.bind(null);
      return SceneNode(
        key: key,
        name: name,
        transform: transform,
        components: components,
      );
    }
    if (source != null) {
      return SceneModel.from(
        source,
        key: key,
        name: name,
        variant: asset.materialVariant ?? asset.subtree,
        animations: const [],
        transform: transform,
        components: components,
        onLoaded: (root) {
          if (renderPolicy != null) applySceneRenderPolicy(root, renderPolicy);
          animationController
            ..bind(root)
            ..apply(animations, authored: asset.authoredAnimations);
          nodeController
            ..bind(root)
            ..apply(asset.nodeOverrides);
          variantController
            ..bind(root)
            ..apply();
        },
      );
    }
    return SceneModel(
      asset.path,
      key: key,
      name: name,
      variant: asset.materialVariant ?? asset.subtree,
      animations: const [],
      transform: transform,
      components: components,
      onLoaded: (root) {
        if (renderPolicy != null) applySceneRenderPolicy(root, renderPolicy);
        animationController
          ..bind(root)
          ..apply(animations, authored: asset.authoredAnimations);
        nodeController
          ..bind(root)
          ..apply(asset.nodeOverrides);
        variantController
          ..bind(root)
          ..apply();
      },
    );
  }

  Camera? camera(ExtractedScene scene) {
    final cameraEntity = scene.activeCamera;
    if (cameraEntity == null) return null;
    final extracted = scene.entities
        .where((item) => item.entity == cameraEntity)
        .firstOrNull;
    if (extracted == null || extracted.camera == null) return null;
    return _cameraFor(extracted);
  }

  /// Regenerates every retained native polyline for a render view.
  ///
  /// Flutter Scene polylines are camera-facing, so hosts call this immediately
  /// before rendering each view (and again for offscreen views).
  void preparePolylinesForView(Camera camera, ui.Size viewportSize) {
    for (final retained in _polylines.values) {
      final inverse = Matrix4.zero();
      if (inverse.copyInverse(retained.transform) == 0) continue;
      retained.geometry.updateForCamera(
        _TransformedCamera(camera, inverse),
        viewportSize,
      );
    }
  }

  Camera _cameraFor(ExtractedSceneEntity extracted) {
    final spec = extracted.camera!;
    final position = extracted.transform.getTranslation();
    final rotation = extracted.transform.getRotation();
    final forward = rotation.transform(Vector3(0, 0, 1));
    return _EcsCamera(
      position: position,
      forward: forward,
      up: rotation.transform(Vector3(0, 1, 0)),
      projection: switch (spec.projection) {
        SceneCameraProjection3d.perspective => PerspectiveProjection(
          fovRadiansY: spec.fovRadians,
          near: spec.near,
          far: spec.far,
        ),
        SceneCameraProjection3d.orthographic => OrthographicProjection3d(
          height: spec.orthographicHeight,
          near: spec.near,
          far: spec.far,
        ),
      },
    );
  }

  /// Realizes every ECS camera view, including named offscreen targets.
  List<RenderView> views(ExtractedScene scene) {
    final views = <RenderView>[];
    for (final extracted in scene.entities) {
      if (extracted.camera == null) continue;
      final spec = extracted.renderView;
      if (spec == null) {
        if (extracted.entity == scene.activeCamera) {
          views.add(RenderView(camera: _cameraFor(extracted)));
        }
        continue;
      }
      final target = spec.target == null ? null : _renderTarget(spec);
      views.add(
        RenderView(
          camera: _cameraFor(extracted),
          target: target,
          viewport: target == null
              ? ui.Rect.fromLTWH(
                  spec.viewportX,
                  spec.viewportY,
                  spec.viewportWidth,
                  spec.viewportHeight,
                )
              : null,
          layerMask: spec.layerMask,
          order: spec.order,
          antiAliasingMode: switch (spec.antiAliasing) {
            SceneAntiAliasing.inherit => null,
            SceneAntiAliasing.none => AntiAliasingMode.none,
            SceneAntiAliasing.msaa => AntiAliasingMode.msaa,
            SceneAntiAliasing.fxaa => AntiAliasingMode.fxaa,
            SceneAntiAliasing.smaa => AntiAliasingMode.smaa,
            SceneAntiAliasing.taa => AntiAliasingMode.taa,
            SceneAntiAliasing.auto => AntiAliasingMode.auto,
          },
          renderScale: spec.renderScale,
          filterQuality: switch (spec.filterQuality) {
            SceneFilterQuality.inherit => null,
            SceneFilterQuality.none => ui.FilterQuality.none,
            SceneFilterQuality.low => ui.FilterQuality.low,
            SceneFilterQuality.medium => ui.FilterQuality.medium,
            SceneFilterQuality.high => ui.FilterQuality.high,
          },
          cullingPlanes: [
            for (final plane in spec.cullingPlanes)
              Plane.normalconstant(plane.normal, plane.constant),
          ],
        ),
      );
    }
    return views;
  }

  RenderTexture? renderTexture(String name) => _renderTargets[name]?.texture;

  /// Displays a named offscreen ECS render target in the Flutter widget tree.
  ///
  /// The target is retained by this adapter and is created when [views]
  /// realizes a [SceneRenderView3d] with the same non-null target name. Until
  /// then this returns null, which lets hosts build optional mirrors, portals,
  /// security cameras, and minimaps without owning Flutter Scene resources.
  Widget? renderTextureView(
    String name, {
    Key? key,
    BoxFit fit = BoxFit.contain,
    ui.FilterQuality filterQuality = ui.FilterQuality.medium,
    bool followLayout = false,
  }) {
    return sceneRenderTextureView(
      renderTexture(name),
      key: key,
      fit: fit,
      filterQuality: filterQuality,
      followLayout: followLayout,
    );
  }

  RenderTexture _renderTarget(SceneRenderView3d spec) {
    final name = spec.target!;
    final signature = Object.hash(
      spec.targetWidth,
      spec.targetHeight,
      spec.updatePolicy,
      spec.updateInterval,
      spec.targetFilter,
      spec.targetAddressMode,
    );
    var retained = _renderTargets[name];
    if (retained == null) {
      retained = (
        signature: signature,
        texture: RenderTexture(
          width: spec.targetWidth,
          height: spec.targetHeight,
          update: _renderTextureUpdate(spec),
          sampling: realizeRenderTextureSampling(spec),
        ),
        request: spec.requestRevision,
      );
      _renderTargets[name] = retained;
    } else if (retained.signature != signature) {
      retained.texture
        ..resize(spec.targetWidth, spec.targetHeight)
        ..update = _renderTextureUpdate(spec)
        ..sampling = realizeRenderTextureSampling(spec);
      retained = (
        signature: signature,
        texture: retained.texture,
        request: spec.requestRevision,
      );
      _renderTargets[name] = retained;
    } else if (retained.request != spec.requestRevision) {
      retained.texture.requestUpdate();
      retained = (
        signature: retained.signature,
        texture: retained.texture,
        request: spec.requestRevision,
      );
      _renderTargets[name] = retained;
    }
    return retained.texture;
  }

  RenderTextureUpdate _renderTextureUpdate(SceneRenderView3d spec) =>
      switch (spec.updatePolicy) {
        SceneRenderUpdatePolicy.everyFrame => RenderTextureUpdate.everyFrame,
        SceneRenderUpdatePolicy.interval => RenderTextureUpdate.interval(
          spec.updateInterval,
        ),
        SceneRenderUpdatePolicy.manual => RenderTextureUpdate.manual,
      };

  EnvironmentSettings? environment(ExtractedScene scene) {
    final spec = scene.entities
        .map((entity) => entity.environment)
        .whereType<SceneEnvironment3d>()
        .firstOrNull;
    if (spec == null) return null;
    return _environmentSettings(spec);
  }

  EnvironmentSettings _environmentSettings(
    SceneEnvironment3d spec,
  ) => EnvironmentSettings(
    toneMapping: switch (spec.toneMapping) {
      SceneToneMapping.pbrNeutral => ToneMappingMode.pbrNeutral,
      SceneToneMapping.aces => ToneMappingMode.aces,
      SceneToneMapping.reinhard => ToneMappingMode.reinhard,
      SceneToneMapping.linear => ToneMappingMode.linear,
      SceneToneMapping.agx => ToneMappingMode.agx,
    },
    agxWhite: spec.agxWhite,
    agxContrast: spec.agxContrast,
    environmentIntensity: spec.environmentIntensity,
    exposure: spec.exposure,
    colorGradingEnabled: spec.colorGrading,
    brightness: spec.brightness,
    contrast: spec.contrast,
    saturation: spec.saturation,
    temperature: spec.temperature,
    tint: spec.colorTint,
    lift: spec.lift,
    gamma: spec.gamma,
    gain: spec.gain,
    colorGradingLut: _resolveColorLut(spec.colorGradingLutAsset),
    colorGradingLutBlend: spec.colorGradingLutBlend.clamp(0, 1),
    bloomEnabled: spec.bloom,
    bloomThreshold: spec.bloomThreshold,
    bloomIntensity: spec.bloomIntensity,
    bloomScatter: spec.bloomScatter,
    lensFlareEnabled: spec.lensFlare,
    lensFlareIntensity: spec.lensFlareIntensity,
    lensFlareGhostCount: spec.lensFlareGhostCount,
    lensFlareGhostSpacing: spec.lensFlareGhostSpacing,
    lensFlareHaloRadius: spec.lensFlareHaloRadius,
    lensFlareHaloIntensity: spec.lensFlareHaloIntensity,
    lensFlareChromaticAberration: spec.lensFlareChromaticAberration,
    vignetteEnabled: spec.vignette,
    vignetteIntensity: spec.vignetteIntensity,
    vignetteRadius: spec.vignetteRadius,
    vignetteSmoothness: spec.vignetteSmoothness,
    chromaticAberrationEnabled: spec.chromaticAberration,
    chromaticAberrationIntensity: spec.chromaticAberrationIntensity,
    filmGrainEnabled: spec.filmGrain,
    filmGrainIntensity: spec.filmGrainIntensity,
    ambientOcclusionEnabled:
        spec.ambientOcclusion || spec.ambientOcclusionSettings.enabled,
    ambientOcclusionMethod:
        spec.ambientOcclusionSettings.method == SceneAoMethod.groundTruth
        ? AmbientOcclusionMethod.groundTruth
        : AmbientOcclusionMethod.obscurance,
    ambientOcclusionRadius: spec.ambientOcclusionSettings.radius,
    ambientOcclusionIntensity: spec.ambientOcclusionSettings.intensity,
    ambientOcclusionBias: spec.ambientOcclusionSettings.bias,
    ambientOcclusionPower: spec.ambientOcclusionSettings.power,
    ambientOcclusionDetail: spec.ambientOcclusionSettings.detail,
    ambientOcclusionHorizonAngle: spec.ambientOcclusionSettings.horizonAngle,
    ambientOcclusionDirectLightAffect:
        spec.ambientOcclusionSettings.directLightAffect,
    ambientOcclusionMultiBounce: spec.ambientOcclusionSettings.multiBounce,
    ambientOcclusionSampleCount: spec.ambientOcclusionSettings.sampleCount,
    ambientOcclusionSliceCount: spec.ambientOcclusionSettings.sliceCount,
    ambientOcclusionStepsPerSlice: spec.ambientOcclusionSettings.stepsPerSlice,
    ambientOcclusionVisibilityBitmask:
        spec.ambientOcclusionSettings.visibilityBitmask,
    ambientOcclusionThickness: spec.ambientOcclusionSettings.thickness,
    ambientOcclusionThicknessHeuristic:
        spec.ambientOcclusionSettings.thicknessHeuristic,
    ambientOcclusionBentNormals: spec.ambientOcclusionSettings.bentNormals,
    ambientOcclusionIndirectLight: spec.ambientOcclusionSettings.indirectLight,
    ambientOcclusionHalfResolution:
        spec.ambientOcclusionSettings.halfResolution,
    ambientOcclusionDepthMipChain: spec.ambientOcclusionSettings.depthMipChain,
    ambientOcclusionSpecularMode:
        switch (spec.ambientOcclusionSettings.specularMode) {
          SceneSpecularAoMode.none => SpecularAmbientOcclusionMode.none,
          SceneSpecularAoMode.simple => SpecularAmbientOcclusionMode.simple,
          SceneSpecularAoMode.bentCone => SpecularAmbientOcclusionMode.bentCone,
        },
    screenSpaceReflectionsEnabled:
        spec.screenSpaceReflections ||
        spec.screenSpaceReflectionsSettings.enabled,
    screenSpaceReflectionsIntensity:
        spec.screenSpaceReflectionsSettings.intensity,
    screenSpaceReflectionsMaxDistance:
        spec.screenSpaceReflectionsSettings.maxDistance,
    screenSpaceReflectionsThickness:
        spec.screenSpaceReflectionsSettings.thickness,
    screenSpaceReflectionsStride: spec.screenSpaceReflectionsSettings.stride,
    screenSpaceReflectionsMaxSteps:
        spec.screenSpaceReflectionsSettings.maxSteps,
    screenSpaceReflectionsBlur: spec.screenSpaceReflectionsSettings.blur,
    screenSpaceReflectionsDistanceFadeStart:
        spec.screenSpaceReflectionsSettings.distanceFadeStart,
    screenSpaceReflectionsResolutionScale:
        spec.screenSpaceReflectionsSettings.resolutionScale,
    globalIlluminationEnabled:
        spec.globalIllumination || spec.globalIlluminationSettings.enabled,
    globalIlluminationVolumeMode:
        switch (spec.globalIlluminationSettings.volumeMode) {
          SceneGiVolumeMode.fitScene => IrradianceVolumeMode.fitScene,
          SceneGiVolumeMode.followCamera => IrradianceVolumeMode.followCamera,
          SceneGiVolumeMode.component => IrradianceVolumeMode.component,
        },
    globalIlluminationResolution: spec.globalIlluminationSettings.resolution,
    globalIlluminationExtents: spec.globalIlluminationSettings.extents,
    globalIlluminationIntensity: spec.globalIlluminationSettings.intensity,
    globalIlluminationHysteresis: spec.globalIlluminationSettings.hysteresis,
    globalIlluminationShadowBias: spec.globalIlluminationSettings.shadowBias,
    globalIlluminationVisibility: spec.globalIlluminationSettings.visibility,
    globalIlluminationVisibilityBias:
        spec.globalIlluminationSettings.visibilityBias,
    globalIlluminationProbeUpdateBudget:
        spec.globalIlluminationSettings.probeUpdateBudget,
    globalIlluminationInjectionResolution: switch (spec
        .globalIlluminationSettings
        .injectionResolution) {
      SceneGiInjectionResolution.half => IrradianceInjectionResolution.half,
      SceneGiInjectionResolution.quarter =>
        IrradianceInjectionResolution.quarter,
      SceneGiInjectionResolution.eighth => IrradianceInjectionResolution.eighth,
      SceneGiInjectionResolution.sixteenth =>
        IrradianceInjectionResolution.sixteenth,
    },
    globalIlluminationFireflyClamp:
        spec.globalIlluminationSettings.fireflyClamp,
    globalIlluminationEmissiveBoost:
        spec.globalIlluminationSettings.emissiveBoost,
    globalIlluminationUpdateWhenIdleOnly:
        spec.globalIlluminationSettings.updateWhenIdleOnly,
    globalIlluminationBakeOnly: spec.globalIlluminationSettings.bakeOnly,
    fogEnabled: spec.fog || spec.fogSettings.enabled,
    fogMode: switch (spec.fogSettings.mode) {
      SceneFogMode.linear => FogMode.linear,
      SceneFogMode.exponential => FogMode.exponential,
      SceneFogMode.exponentialSquared => FogMode.exponentialSquared,
    },
    fogColor: spec.fogSettings.color,
    fogSkyColorInfluence: spec.fogSettings.skyColorInfluence,
    fogDensity: spec.fogSettings.density,
    fogStart: spec.fogSettings.start,
    fogEnd: spec.fogSettings.end,
    fogMaxOpacity: spec.fogSettings.maxOpacity,
    fogCutoffDistance: spec.fogSettings.cutoffDistance,
    fogHeight: spec.fogSettings.height,
    fogHeightFalloff: spec.fogSettings.heightFalloff,
    fogSunInScatter: spec.fogSettings.sunInScatter,
    fogSunInScatterExponent: spec.fogSettings.sunInScatterExponent,
    godRaysEnabled: spec.godRays || spec.godRaysSettings.enabled,
    godRaysIntensity: spec.godRaysSettings.intensity,
    godRaysDensity: spec.godRaysSettings.density,
    godRaysAnisotropy: spec.godRaysSettings.anisotropy,
    godRaysStepCount: spec.godRaysSettings.stepCount,
    godRaysMaxDistance: spec.godRaysSettings.maxDistance,
    godRaysJitter: spec.godRaysSettings.jitter,
    godRaysColor: spec.godRaysSettings.color,
    depthOfFieldEnabled: spec.depthOfField || spec.depthOfFieldSettings.enabled,
    depthOfFieldFocusDistance: spec.depthOfFieldSettings.focusDistance,
    depthOfFieldFStop: spec.depthOfFieldSettings.fStop,
    depthOfFieldFocalLength: spec.depthOfFieldSettings.focalLength,
    depthOfFieldSensorHeight: spec.depthOfFieldSettings.sensorHeight,
    depthOfFieldBlurScale: spec.depthOfFieldSettings.blurScale,
    depthOfFieldMaxForegroundBlur: spec.depthOfFieldSettings.maxForegroundBlur,
    depthOfFieldMaxBackgroundBlur: spec.depthOfFieldSettings.maxBackgroundBlur,
    depthOfFieldBladeCount: spec.depthOfFieldSettings.bladeCount,
    depthOfFieldBladeRotation: spec.depthOfFieldSettings.bladeRotation,
    depthOfFieldBladeCurvature: spec.depthOfFieldSettings.bladeCurvature,
    depthOfFieldQuality: switch (spec.depthOfFieldSettings.quality) {
      SceneDofQuality.low => DepthOfFieldQuality.low,
      SceneDofQuality.medium => DepthOfFieldQuality.medium,
      SceneDofQuality.high => DepthOfFieldQuality.high,
    },
    autoExposureEnabled: spec.autoExposure || spec.autoExposureSettings.enabled,
    autoExposureStrength: spec.autoExposureSettings.strength,
    autoExposureCompensation: spec.autoExposureSettings.compensation,
    autoExposureMinEv: spec.autoExposureSettings.minEv,
    autoExposureMaxEv: spec.autoExposureSettings.maxEv,
    autoExposureSpeedUp: spec.autoExposureSettings.speedUp,
    autoExposureSpeedDown: spec.autoExposureSettings.speedDown,
  );

  void configureScene(Scene scene, ExtractedScene extracted) {
    final environment = extracted.entities
        .map((entity) => entity.environment)
        .whereType<SceneEnvironment3d>()
        .firstOrNull;
    final renderer = extracted.entities
        .map((entity) => entity.renderer)
        .whereType<SceneRenderer3d>()
        .firstOrNull;
    if (environment != null) {
      configureEnvironment(
        scene,
        environment,
        configureAntiAliasing: renderer == null,
      );
    }
    if (renderer != null) configureRenderer(scene, renderer);
  }

  /// Applies root rendering policy independently from lighting/environment.
  void configureRenderer(Scene scene, SceneRenderer3d spec) {
    scene
      ..antiAliasingMode = _antiAliasingMode(spec.antiAliasing)
      ..renderScale = spec.renderScale
      ..filterQuality = _filterQuality(spec.filterQuality);
  }

  /// Applies one portable environment directly to a Flutter Scene.
  void configureEnvironment(
    Scene scene,
    SceneEnvironment3d spec, {
    bool configureAntiAliasing = true,
  }) {
    scene.environmentSettings = _environmentSettings(spec);
    scene
      ..exposure = spec.exposure
      ..environmentIntensity = spec.environmentIntensity
      ..highlightStyle.thickness = spec.highlightThickness;
    if (configureAntiAliasing) {
      scene.antiAliasingMode = spec.temporalAntiAliasing
          ? AntiAliasingMode.taa
          : AntiAliasingMode.msaa;
    }
    if (!_configureEnvironmentAsset(scene, spec)) {
      _configureSky(scene, spec.skySettings);
    }
    final taa = scene.temporalAntiAliasing;
    taa
      ..jitterSequenceLength = spec.taaJitterSequenceLength
      ..jitterScale = spec.taaJitterScale
      ..minimumCurrentWeight = spec.taaMinimumCurrentWeight
      ..varianceGamma = spec.taaVarianceGamma
      ..sharpness = spec.taaSharpness
      ..objectMotion = spec.taaObjectMotion
      ..skinnedMotion = spec.taaSkinnedMotion;
    scene.screenSpaceReflections.debugView =
        switch (spec.screenSpaceReflectionsSettings.debugView) {
          SceneSsrDebugView.composite => SsrDebugView.composite,
          SceneSsrDebugView.reflectedUv => SsrDebugView.reflectedUv,
          SceneSsrDebugView.hitMask => SsrDebugView.hitMask,
          SceneSsrDebugView.normal => SsrDebugView.normal,
          SceneSsrDebugView.confidence => SsrDebugView.confidence,
          SceneSsrDebugView.depth => SsrDebugView.depth,
        };
    if (_autoExposureResetRevision != spec.autoExposureSettings.resetRevision) {
      _autoExposureResetRevision = spec.autoExposureSettings.resetRevision;
      scene.autoExposure.reset();
    }
  }

  AntiAliasingMode _antiAliasingMode(SceneAntiAliasing value) =>
      switch (value) {
        SceneAntiAliasing.inherit ||
        SceneAntiAliasing.auto => AntiAliasingMode.auto,
        SceneAntiAliasing.none => AntiAliasingMode.none,
        SceneAntiAliasing.msaa => AntiAliasingMode.msaa,
        SceneAntiAliasing.fxaa => AntiAliasingMode.fxaa,
        SceneAntiAliasing.smaa => AntiAliasingMode.smaa,
        SceneAntiAliasing.taa => AntiAliasingMode.taa,
      };

  ui.FilterQuality _filterQuality(SceneFilterQuality value) => switch (value) {
    SceneFilterQuality.inherit ||
    SceneFilterQuality.medium => ui.FilterQuality.medium,
    SceneFilterQuality.none => ui.FilterQuality.none,
    SceneFilterQuality.low => ui.FilterQuality.low,
    SceneFilterQuality.high => ui.FilterQuality.high,
  };

  bool _configureEnvironmentAsset(Scene scene, SceneEnvironment3d spec) {
    final asset = spec.environmentAsset ?? spec.skyAsset;
    if (asset == null || asset.isEmpty) {
      if (_environmentAssetKey != null) {
        scene
          ..environment = null
          ..skybox = null;
        _environmentAssetKey = null;
      }
      return false;
    }
    final request = SceneEnvironmentAssetRequest(
      asset: asset,
      kind: spec.environmentAssetKind,
      maxWidth: spec.environmentMaxWidth,
      diffuseSphericalHarmonicsAsset: spec.environmentDiffuseShAsset,
    );
    final registry = environmentRegistry;
    if (registry == null) return true;
    final environment = registry.resolve(request);
    if (environment == null) {
      if (registry.state(request) == SceneEnvironmentAssetState.notLoaded) {
        unawaited(
          registry.loadEnvironment(request).then<void>((_) {}, onError: (_) {}),
        );
      }
      return true;
    }
    _environmentAssetKey = registry._key(request);
    _skyKind = SceneSkyKind.none;
    _skySource = null;
    _skyEnvironment = null;
    _sunLight = null;
    scene
      ..skyEnvironment = null
      ..sunLight = null
      ..environment = environment
      ..environmentTransform = Matrix3.rotationY(spec.environmentRotationY)
      ..skybox = spec.environmentShowSkybox
          ? Skybox(EnvironmentSkySource(blurriness: spec.environmentSkyBlur))
          : null;
    return true;
  }

  void _configureSky(Scene scene, SceneSkySettings3d spec) {
    if (spec.kind == SceneSkyKind.none) {
      if (_skyKind != SceneSkyKind.none) {
        scene
          ..skybox = null
          ..skyEnvironment = null
          ..sunLight = null;
      }
      _skyKind = SceneSkyKind.none;
      _skySource = null;
      _skyEnvironment = null;
      _sunLight = null;
      return;
    }
    if (_skySource == null || _skyKind != spec.kind) {
      _skyKind = spec.kind;
      _skySource = switch (spec.kind) {
        SceneSkyKind.gradient => GradientSkySource(),
        SceneSkyKind.physical => PhysicalSkySource(),
        SceneSkyKind.none => null,
      };
      _skyEnvironment = null;
      _sunLight = null;
      _skyInvalidationRevision = -1;
    }
    final source = _skySource!;
    switch (source) {
      case final GradientSkySource sky:
        sky
          ..zenithColor.setFrom(_linearColor(spec.zenithColor))
          ..horizonColor.setFrom(_linearColor(spec.horizonColor))
          ..groundColor.setFrom(_linearColor(spec.groundColor))
          ..sunDirection.setFrom(spec.sunDirection)
          ..sunColor.setFrom(_linearColor(spec.sunColor))
          ..sunSharpness = spec.sunSharpness;
      case final PhysicalSkySource sky:
        sky
          ..sunDirection.setFrom(spec.sunDirection)
          ..sunAngularRadius = spec.sunAngularRadius
          ..rayleighCoefficient = spec.rayleighCoefficient
          ..rayleighColor.setFrom(_linearColor(spec.rayleighColor))
          ..mieCoefficient = spec.mieCoefficient
          ..mieEccentricity = spec.mieEccentricity
          ..mieColor.setFrom(_linearColor(spec.mieColor))
          ..turbidity = spec.turbidity
          ..groundColor.setFrom(_linearColor(spec.groundColor))
          ..energy = spec.energy;
    }
    scene.skybox = spec.visible ? Skybox(source) : null;
    if (spec.lightEnvironment) {
      final environment = _skyEnvironment ??= SkyEnvironment(source);
      environment
        ..source = source
        ..refresh = switch (spec.refresh) {
          SceneSkyRefresh.manual => SkyEnvironmentRefresh.manual,
          SceneSkyRefresh.interval => SkyEnvironmentRefresh.interval,
          SceneSkyRefresh.everyFrame => SkyEnvironmentRefresh.everyFrame,
        }
        ..interval = spec.refreshInterval
        ..faceResolution = spec.faceResolution
        ..equirectWidth = spec.equirectWidth;
      if (_skyInvalidationRevision != spec.invalidationRevision) {
        environment.invalidate();
        _skyInvalidationRevision = spec.invalidationRevision;
      }
      scene.skyEnvironment = environment;
    } else {
      scene.skyEnvironment = null;
    }
    if (spec.sunLight) {
      final sunSource = source as SunSky;
      final sun = _sunLight ??= SunLight(sunSource);
      sun
        ..source = sunSource
        ..castsShadow = spec.sunCastsShadows
        ..intensityScale = spec.sunIntensityScale
        ..priority = spec.sunPriority
        ..shadowSoftness = spec.shadowSoftness
        ..shadowMaxDistance = spec.shadowMaxDistance
        ..shadowCascadeCount = spec.shadowCascadeCount
        ..shadowMapResolution = spec.shadowMapResolution
        ..contactShadows = spec.contactShadows
        ..contactShadowDistance = spec.contactShadowDistance;
      scene.sunLight = sun;
    } else {
      scene.sunLight = null;
    }
  }

  /// Configures a concrete Flutter Scene audio backend for an ECS scene root.
  /// Attach the returned engine to an ancestor [SceneNode] of realized audio.
  scene_audio.AudioEngine configureAudio(
    scene_audio.AudioEngine engine,
    AudioBusSettings settings,
  ) {
    engine.masterVolume = settings.masterVolume;
    for (final entry in settings.volumes.entries) {
      final bus = engine.findBus(entry.key) ?? engine.createBus(entry.key);
      bus.volume = entry.value;
    }
    return engine;
  }

  Material _resolveMaterial(SceneMaterial3d? material, SceneMesh3d mesh) {
    final custom = materialResolver;
    if (custom != null) return custom(material, mesh);
    final spec = material ?? SceneMaterial3d(color: mesh.material);
    final resolvedTextures = <String, TextureSource?>{
      for (final entry in spec.textures.entries)
        entry.key: _resolveTexture(entry.value),
    };
    final customMaterial = _resolveCustomMaterial(spec, resolvedTextures);
    final signature = Object.hashAll([
      spec.kind,
      spec.color,
      spec.metallic,
      spec.roughness,
      spec.emissive,
      spec.emissiveColor,
      spec.opacity,
      spec.alphaMode,
      spec.alphaCutoff,
      spec.vertexColorWeight,
      spec.normalScale,
      spec.occlusionStrength,
      spec.specular,
      spec.specularColor,
      spec.ior,
      spec.clearcoat,
      spec.clearcoatRoughness,
      spec.clearcoatNormalScale.x,
      spec.clearcoatNormalScale.y,
      spec.sheenColor,
      spec.sheenRoughness,
      spec.transmission,
      spec.diffuseTransmission,
      spec.diffuseTransmissionColor,
      spec.thickness,
      spec.attenuationDistance,
      spec.attenuationColor,
      spec.dispersion,
      spec.iridescence,
      spec.iridescenceIor,
      spec.iridescenceThicknessMinimum,
      spec.iridescenceThicknessMaximum,
      spec.anisotropy,
      spec.anisotropyRotation,
      spec.lightmapIntensity,
      spec.lightmapRgbm,
      spec.spriteBlendMode,
      spec.softDepthFade,
      spec.cameraNearFade,
      spec.shadowCatcherMode,
      spec.shadowIntensity,
      spec.ambientOcclusionStrength,
      spec.shadowSoftness,
      spec.shadowFadeStart,
      spec.shadowFadeEnd,
      spec.asset,
      spec.shaderEntry,
      spec.radianceCubeShaderEntry,
      spec.vertexShaderEntry,
      spec.skinnedVertexShaderEntry,
      spec.depthVertexShaderEntry,
      spec.shaderPackage,
      spec.useEnvironment,
      spec.isOpaque,
      spec.doubleSided,
      spec.depthBias,
      spec.cullingMode,
      spec.windingOrder,
      ...spec.sceneInputs,
      for (final attribute in spec.instanceAttributes) ...[
        attribute.name,
        attribute.type,
      ],
      for (final entry in spec.uniformBlocks.entries) ...[
        entry.key,
        ...entry.value,
      ],
      for (final entry in spec.parameters.entries) ...[
        entry.key,
        _portableValueHash(entry.value),
      ],
      identityHashCode(customMaterial),
      for (final entry in spec.textures.entries) ...[
        entry.key,
        entry.value.asset,
        entry.value.renderTarget,
        entry.value.liveSource,
        entry.value.sampling.mipmaps,
        entry.value.sampling.minFilter,
        entry.value.sampling.magFilter,
        entry.value.sampling.mipFilter,
        entry.value.sampling.maxAnisotropy,
        entry.value.sampling.addressMode,
        entry.value.atlas?.columns,
        entry.value.atlas?.rows,
        entry.value.atlas?.tileSize,
        entry.value.atlas?.index,
        entry.value.atlas?.padding,
        entry.value.texCoord,
        entry.value.offset.x,
        entry.value.offset.y,
        entry.value.scale.x,
        entry.value.scale.y,
        entry.value.rotation,
        identityHashCode(resolvedTextures[entry.key]),
      ],
    ]);
    return _materials.putIfAbsent(
      signature,
      () => customMaterial ?? _createBuiltInMaterial(spec, resolvedTextures),
    );
  }

  Material? _resolveCustomMaterial(
    SceneMaterial3d spec,
    Map<String, TextureSource?> resolvedTextures,
  ) {
    final registry = shaderMaterialRegistry;
    final asset = spec.asset;
    if (registry == null || asset == null || asset.isEmpty) return null;
    if (spec.kind == SceneMaterialKind.fmat) {
      final instanceKey = Object.hashAll([
        for (final entry in spec.parameters.entries) ...[
          entry.key,
          _portableValueHash(entry.value),
        ],
        for (final entry in resolvedTextures.entries) ...[
          entry.key,
          identityHashCode(entry.value),
        ],
      ]);
      final material = registry.resolveFmatInstance(asset, instanceKey);
      if (material == null) {
        unawaited(
          registry
              .loadFmatInstance(asset, instanceKey)
              .then<void>((_) {}, onError: (_) {}),
        );
      } else {
        applyPortableFmatParameters(
          material.parameters,
          spec.parameters,
          textures: resolvedTextures,
        );
      }
      return material;
    }
    if (spec.kind != SceneMaterialKind.shader) return null;
    final entry = spec.shaderEntry;
    if (entry == null || entry.isEmpty) return null;
    final shader = _resolveShader(registry, asset, entry, spec.shaderPackage);
    if (shader == null) {
      return null;
    }
    final radianceCubeShader = _resolveOptionalShader(
      registry,
      asset,
      spec.radianceCubeShaderEntry,
      spec.shaderPackage,
    );
    final vertexShader = _resolveOptionalShader(
      registry,
      asset,
      spec.vertexShaderEntry,
      spec.shaderPackage,
    );
    final skinnedVertexShader = _resolveOptionalShader(
      registry,
      asset,
      spec.skinnedVertexShaderEntry,
      spec.shaderPackage,
    );
    final depthVertexShader = _resolveOptionalShader(
      registry,
      asset,
      spec.depthVertexShaderEntry,
      spec.shaderPackage,
    );
    if ((spec.radianceCubeShaderEntry?.isNotEmpty == true &&
            radianceCubeShader == null) ||
        (spec.vertexShaderEntry?.isNotEmpty == true && vertexShader == null) ||
        (spec.skinnedVertexShaderEntry?.isNotEmpty == true &&
            skinnedVertexShader == null) ||
        (spec.depthVertexShaderEntry?.isNotEmpty == true &&
            depthVertexShader == null)) {
      return null;
    }
    final key = Object.hashAll([
      identityHashCode(shader),
      identityHashCode(radianceCubeShader),
      identityHashCode(vertexShader),
      identityHashCode(skinnedVertexShader),
      identityHashCode(depthVertexShader),
      spec.useEnvironment,
      spec.isOpaque,
      spec.depthBias,
      spec.cullingMode,
      spec.windingOrder,
      ...spec.sceneInputs,
      for (final attribute in spec.instanceAttributes) ...[
        attribute.name,
        attribute.type,
      ],
      for (final entry in spec.uniformBlocks.entries) ...[
        entry.key,
        ...entry.value,
      ],
      for (final entry in spec.textures.entries) ...[
        entry.key,
        identityHashCode(_resolveTexture(entry.value)),
      ],
    ]);
    return _shaderMaterials.putIfAbsent(key, () {
      final material = ShaderMaterial(
        fragmentShader: shader,
        radianceCubeFragmentShader: radianceCubeShader,
        vertexShader: vertexShader,
        skinnedVertexShader: skinnedVertexShader,
        depthVertexShader: depthVertexShader,
        useEnvironment: spec.useEnvironment,
        isOpaqueOverride: spec.isOpaque,
        cullingMode: realizeSceneCullMode(spec.cullingMode),
        windingOrder: realizeSceneWindingOrder(spec.windingOrder),
        sceneInputs: {
          if (spec.sceneInputs.contains('opaque_scene_color'))
            RenderInput.opaqueSceneColor,
          if (spec.sceneInputs.contains('filtered_scene_color'))
            RenderInput.filteredSceneColor,
          if (spec.sceneInputs.contains('depth')) RenderInput.depth,
        },
        instanceAttributes: [
          for (final attribute in spec.instanceAttributes)
            ShaderInstanceAttribute(attribute.name, switch (attribute.type) {
              SceneShaderInstanceAttributeType3d.float =>
                ShaderInstanceAttributeType.float,
              SceneShaderInstanceAttributeType3d.vec2 =>
                ShaderInstanceAttributeType.vec2,
              SceneShaderInstanceAttributeType3d.vec3 =>
                ShaderInstanceAttributeType.vec3,
              SceneShaderInstanceAttributeType3d.vec4 =>
                ShaderInstanceAttributeType.vec4,
            }),
        ],
      );
      for (final entry in spec.uniformBlocks.entries) {
        material.setUniformBlockFromFloats(entry.key, entry.value);
      }
      for (final entry in spec.textures.entries) {
        final texture = _resolveTexture(entry.value);
        if (texture != null) material.setTexture(entry.key, texture);
      }
      material.depthBias = spec.depthBias;
      return material;
    });
  }

  static int _portableValueHash(Object? value) => switch (value) {
    Map value => Object.hashAllUnordered(
      value.entries.map(
        (entry) => Object.hash(entry.key, _portableValueHash(entry.value)),
      ),
    ),
    Iterable value => Object.hashAll(value.map(_portableValueHash)),
    _ => value.hashCode,
  };

  scene_gpu.Shader? _resolveShader(
    SceneShaderMaterialRegistry registry,
    String asset,
    String entry,
    String? package,
  ) {
    final shader = registry.resolveShader(asset, entry, package);
    if (shader == null) {
      unawaited(
        registry
            .loadShader(asset, entry, package)
            .then<void>((_) {}, onError: (_) {}),
      );
    }
    return shader;
  }

  scene_gpu.Shader? _resolveOptionalShader(
    SceneShaderMaterialRegistry registry,
    String asset,
    String? entry,
    String? package,
  ) => entry == null || entry.isEmpty
      ? null
      : _resolveShader(registry, asset, entry, package);

  TextureSource? _resolveTexture(SceneTexture3d texture) {
    final target = texture.renderTarget;
    if (target != null) return _renderTargets[target]?.texture;
    final live = texture.liveSource;
    if (live != null) return liveTextureRegistry?.resolve(live);
    final asset = texture.asset;
    final registry = textureRegistry;
    if (asset == null || registry == null) return null;
    final resolved = registry.resolve(asset, sampling: texture.sampling);
    if (resolved == null) {
      unawaited(
        registry
            .loadAsset(asset, sampling: texture.sampling)
            .then<void>((_) {}, onError: (_) {}),
      );
    }
    return resolved;
  }

  ColorLut? _resolveColorLut(String? asset) {
    final registry = colorLutRegistry;
    if (asset == null || asset.isEmpty || registry == null) return null;
    final resolved = registry.resolve(asset);
    if (resolved == null) {
      unawaited(registry.loadAsset(asset).then<void>((_) {}, onError: (_) {}));
    }
    return resolved;
  }

  Material _createBuiltInMaterial(
    SceneMaterial3d spec,
    Map<String, TextureSource?> textures,
  ) {
    final color = _linearColor4(spec.color)..a *= spec.opacity;
    switch (spec.kind) {
      case SceneMaterialKind.physicallyBased:
        final result = PhysicallyBasedMaterial(
          baseColorTexture: textures['base_color'],
          metallicRoughnessTexture: textures['metallic_roughness'],
          normalTexture: textures['normal'],
          emissiveTexture: textures['emissive'],
          occlusionTexture: textures['occlusion'],
        );
        result
          ..baseColorFactor = color
          ..metallicFactor = spec.metallic
          ..roughnessFactor = spec.roughness
          ..emissiveFactor = _linearColor4(spec.emissiveColor)
          ..emissiveStrength = spec.emissive
          ..vertexColorWeight = spec.vertexColorWeight
          ..normalScale = spec.normalScale
          ..occlusionStrength = spec.occlusionStrength
          ..alphaMode = _alphaMode(spec.alphaMode)
          ..alphaCutoff = spec.alphaCutoff
          ..specular = spec.specular
          ..specularColor = _linearColor4(spec.specularColor)
          ..ior = spec.ior
          ..clearcoat = spec.clearcoat
          ..clearcoatRoughness = spec.clearcoatRoughness
          ..clearcoatNormalScale = spec.clearcoatNormalScale.clone()
          ..sheenColor = _linearColor4(spec.sheenColor)
          ..sheenRoughness = spec.sheenRoughness
          ..transmission = spec.transmission
          ..diffuseTransmission = spec.diffuseTransmission
          ..diffuseTransmissionColor = _linearColor4(
            spec.diffuseTransmissionColor,
          )
          ..thickness = spec.thickness
          ..attenuationDistance = spec.attenuationDistance
          ..attenuationColor = _linearColor4(spec.attenuationColor)
          ..dispersion = spec.dispersion
          ..iridescence = spec.iridescence
          ..iridescenceIor = spec.iridescenceIor
          ..iridescenceThicknessMinimum = spec.iridescenceThicknessMinimum
          ..iridescenceThicknessMaximum = spec.iridescenceThicknessMaximum
          ..anisotropy = spec.anisotropy
          ..anisotropyRotation = spec.anisotropyRotation
          ..lightmapTexture = textures['lightmap']
          ..lightmapIntensity = spec.lightmapIntensity
          ..lightmapRgbm = spec.lightmapRgbm
          ..specularTexture = textures['specular']
          ..specularColorTexture = textures['specular_color']
          ..clearcoatTexture = textures['clearcoat']
          ..clearcoatRoughnessTexture = textures['clearcoat_roughness']
          ..clearcoatNormalTexture = textures['clearcoat_normal']
          ..sheenColorTexture = textures['sheen_color']
          ..sheenRoughnessTexture = textures['sheen_roughness']
          ..transmissionTexture = textures['transmission']
          ..diffuseTransmissionTexture = textures['diffuse_transmission']
          ..diffuseTransmissionColorTexture =
              textures['diffuse_transmission_color']
          ..thicknessTexture = textures['thickness']
          ..iridescenceTexture = textures['iridescence']
          ..iridescenceThicknessTexture = textures['iridescence_thickness']
          ..anisotropyTexture = textures['anisotropy'];
        FlutterSceneAdapter.applyPbrTextureTransforms(result, spec);
        return _applyCommonMaterialState(result, spec);
      case SceneMaterialKind.sprite:
        return _applyCommonMaterialState(
          SpriteMaterial(colorTexture: textures['base_color'])
            ..tint = color
            ..blendMode = spec.spriteBlendMode == SceneSpriteBlendMode.additive
                ? SpriteBlendMode.additive
                : SpriteBlendMode.alpha
            ..softDepthFade = spec.softDepthFade
            ..cameraNearFade = spec.cameraNearFade,
          spec,
        );
      case SceneMaterialKind.shadowCatcher:
        return _applyCommonMaterialState(
          ShadowCatcherMaterial(
            shadowColor: _uiColor(spec.color),
            shadowIntensity: spec.shadowIntensity,
            aoStrength: spec.ambientOcclusionStrength,
            softness: spec.shadowSoftness,
            fadeStart: spec.shadowFadeStart,
            fadeEnd: spec.shadowFadeEnd,
            mode: spec.shadowCatcherMode == SceneShadowCatcherMode.baked
                ? ShadowCatcherMode.baked
                : ShadowCatcherMode.live,
          ),
          spec,
        );
      case SceneMaterialKind.unlit:
      case SceneMaterialKind.shader:
      case SceneMaterialKind.fmat:
        final texture = spec.textures['base_color'];
        final result = UnlitMaterial(colorTexture: textures['base_color'])
          ..baseColorFactor = color
          ..vertexColorWeight = spec.vertexColorWeight
          ..alphaMode = _alphaMode(spec.alphaMode);
        if (texture != null) {
          result
            ..baseColorTextureTexCoord = texture.texCoord
            ..baseColorTextureTransform = _textureTransform(texture);
        }
        return _applyCommonMaterialState(result, spec);
    }
  }

  static T _applyCommonMaterialState<T extends Material>(
    T material,
    SceneMaterial3d spec,
  ) => material
    ..doubleSided = spec.doubleSided
    ..depthBias = spec.depthBias;

  /// Applies every portable UV transform and UV-set selection to a PBR slot.
  ///
  /// Public so custom presentation hosts can realize [SceneMaterial3d] with
  /// the same complete Flutter Scene mapping as the default adapter.
  static void applyPbrTextureTransforms(
    PhysicallyBasedMaterial material,
    SceneMaterial3d spec,
  ) {
    void apply(
      String name,
      void Function(TextureTransform) transform,
      void Function(int) texCoord,
    ) {
      final slot = spec.textures[name];
      if (slot == null) return;
      transform(_textureTransform(slot));
      texCoord(slot.texCoord);
    }

    apply(
      'base_color',
      (v) => material.baseColorTextureTransform = v,
      (v) => material.baseColorTextureTexCoord = v,
    );
    apply(
      'metallic_roughness',
      (v) => material.metallicRoughnessTextureTransform = v,
      (v) => material.metallicRoughnessTextureTexCoord = v,
    );
    apply(
      'normal',
      (v) => material.normalTextureTransform = v,
      (v) => material.normalTextureTexCoord = v,
    );
    apply(
      'emissive',
      (v) => material.emissiveTextureTransform = v,
      (v) => material.emissiveTextureTexCoord = v,
    );
    apply(
      'occlusion',
      (v) => material.occlusionTextureTransform = v,
      (v) => material.occlusionTextureTexCoord = v,
    );
    apply(
      'lightmap',
      (v) => material.lightmapTextureTransform = v,
      (v) => material.lightmapTextureTexCoord = v,
    );
    apply(
      'specular',
      (v) => material.specularTextureTransform = v,
      (v) => material.specularTextureTexCoord = v,
    );
    apply(
      'specular_color',
      (v) => material.specularColorTextureTransform = v,
      (v) => material.specularColorTextureTexCoord = v,
    );
    apply(
      'clearcoat',
      (v) => material.clearcoatTextureTransform = v,
      (v) => material.clearcoatTextureTexCoord = v,
    );
    apply(
      'clearcoat_roughness',
      (v) => material.clearcoatRoughnessTextureTransform = v,
      (v) => material.clearcoatRoughnessTextureTexCoord = v,
    );
    apply(
      'clearcoat_normal',
      (v) => material.clearcoatNormalTextureTransform = v,
      (v) => material.clearcoatNormalTextureTexCoord = v,
    );
    apply(
      'sheen_color',
      (v) => material.sheenColorTextureTransform = v,
      (v) => material.sheenColorTextureTexCoord = v,
    );
    apply(
      'sheen_roughness',
      (v) => material.sheenRoughnessTextureTransform = v,
      (v) => material.sheenRoughnessTextureTexCoord = v,
    );
    apply(
      'transmission',
      (v) => material.transmissionTextureTransform = v,
      (v) => material.transmissionTextureTexCoord = v,
    );
    apply(
      'diffuse_transmission',
      (v) => material.diffuseTransmissionTextureTransform = v,
      (v) => material.diffuseTransmissionTextureTexCoord = v,
    );
    apply(
      'diffuse_transmission_color',
      (v) => material.diffuseTransmissionColorTextureTransform = v,
      (v) => material.diffuseTransmissionColorTextureTexCoord = v,
    );
    apply(
      'thickness',
      (v) => material.thicknessTextureTransform = v,
      (v) => material.thicknessTextureTexCoord = v,
    );
    apply(
      'iridescence',
      (v) => material.iridescenceTextureTransform = v,
      (v) => material.iridescenceTextureTexCoord = v,
    );
    apply(
      'iridescence_thickness',
      (v) => material.iridescenceThicknessTextureTransform = v,
      (v) => material.iridescenceThicknessTextureTexCoord = v,
    );
    apply(
      'anisotropy',
      (v) => material.anisotropyTextureTransform = v,
      (v) => material.anisotropyTextureTexCoord = v,
    );
  }

  static TextureTransform _textureTransform(SceneTexture3d texture) {
    final atlasTile = texture.atlas;
    if (atlasTile == null) {
      return TextureTransform(
        offset: texture.offset.clone(),
        scale: texture.scale.clone(),
        rotation: texture.rotation,
      );
    }
    final bounds = TextureAtlas(
      columns: atlasTile.columns,
      rows: atlasTile.rows,
      tileSize: atlasTile.tileSize,
      padding: atlasTile.padding,
    ).tileBounds(atlasTile.index);
    final atlasScale = Vector2(bounds.z - bounds.x, bounds.w - bounds.y);
    return TextureTransform(
      offset: Vector2(
        bounds.x + texture.offset.x * atlasScale.x,
        bounds.y + texture.offset.y * atlasScale.y,
      ),
      scale: Vector2(
        texture.scale.x * atlasScale.x,
        texture.scale.y * atlasScale.y,
      ),
      rotation: texture.rotation,
    );
  }

  static AlphaMode _alphaMode(SceneAlphaMode value) => switch (value) {
    SceneAlphaMode.opaque => AlphaMode.opaque,
    SceneAlphaMode.mask => AlphaMode.mask,
    SceneAlphaMode.blend => AlphaMode.blend,
  };

  static ui.Color _uiColor(String source) {
    final normalized = source.replaceFirst('#', '');
    final value = int.tryParse(
      normalized.length == 6 ? 'ff$normalized' : normalized,
      radix: 16,
    );
    return ui.Color(value ?? 0xff000000);
  }

  Geometry geometry(ScenePrimitive primitive) => switch (primitive) {
    ScenePrimitive.box => _box,
    ScenePrimitive.sphere => _sphere,
    ScenePrimitive.icosphere => _icosphere,
    ScenePrimitive.plane => _plane,
    ScenePrimitive.cylinder => _cylinder,
    ScenePrimitive.capsule => _capsule,
    ScenePrimitive.torus => _torus,
    ScenePrimitive.disc => _disc,
    ScenePrimitive.ring => _ring,
    ScenePrimitive.wedge => _wedge,
  };

  Component _lightComponent(SceneLight3d light) {
    final color = _linearColor(light.color);
    return switch (light.kind) {
      SceneLightKind.directional => DirectionalLightComponent.aimed(
        DirectionalLight(
          color: color,
          intensity: light.intensity,
          priority: light.priority,
          castsShadow: light.castShadows,
          cacheStaticShadows: light.cacheStaticShadows,
          shadowFadeRange: light.shadowFadeRange,
          shadowSoftness: light.shadowSoftness,
          shadowCascadeCount: light.shadowCascadeCount,
          shadowMaxDistance: light.shadowMaxDistance,
          shadowCascadeSplitLambda: light.shadowCascadeSplitLambda,
          firstCascadeFarBound: light.firstCascadeFarBound,
          cascadeOverlap: light.cascadeOverlap,
          shadowMapResolution: light.shadowMapResolution,
          shadowDepthBias: light.shadowDepthBias,
          shadowNormalBias: light.shadowNormalBias,
          shadowAmbientStrength: light.shadowAmbientStrength,
          shadowFilter: _directionalShadowFilter(light.shadowFilter),
          shadowCasterFaces: _shadowCasterFaces(light.shadowCasterFaces),
          contactShadows: light.contactShadows,
          contactShadowDistance: light.contactShadowDistance,
          angularRadius: light.angularRadius,
          channelMask: light.channelMask,
          shadowCasterChannelMask: light.shadowCasterChannelMask,
        ),
        light.localDirection,
      ),
      SceneLightKind.point => PointLightComponent(
        PointLight(
          color: color,
          intensity: light.intensity,
          range: light.range,
          falloffExponent: light.falloffExponent,
          channelMask: light.channelMask,
        ),
      ),
      SceneLightKind.spot => SpotLightComponent(
        SpotLight(
          color: color,
          intensity: light.intensity,
          range: light.range,
          innerConeAngle: light.innerAngle,
          outerConeAngle: light.outerAngle,
          castsShadow: light.castShadows,
          direction: light.localDirection,
          falloffExponent: light.falloffExponent,
          shadowMapResolution: light.shadowMapResolution,
          shadowNear: light.shadowNear,
          shadowDepthBias: light.shadowDepthBias,
          shadowNormalBias: light.shadowNormalBias,
          shadowSoftness: light.shadowSoftness,
          shadowCasterFaces: _shadowCasterFaces(light.shadowCasterFaces),
          channelMask: light.channelMask,
        ),
      ),
      SceneLightKind.area => RectAreaLightComponent(
        RectAreaLight(
          color: color,
          intensity: light.intensity,
          range: light.range,
          width: light.width,
          height: light.height,
          channelMask: light.channelMask,
        ),
      ),
    };
  }

  DirectionalShadowFilter _directionalShadowFilter(
    SceneDirectionalShadowFilter value,
  ) => switch (value) {
    SceneDirectionalShadowFilter.rotatedPoisson =>
      DirectionalShadowFilter.rotatedPoisson,
    SceneDirectionalShadowFilter.fixedPcf => DirectionalShadowFilter.fixedPcf,
    SceneDirectionalShadowFilter.pcss => DirectionalShadowFilter.pcss,
    SceneDirectionalShadowFilter.bilinearPcf =>
      DirectionalShadowFilter.bilinearPcf,
  };

  ShadowCasterFaces _shadowCasterFaces(SceneShadowCasterFaces value) =>
      switch (value) {
        SceneShadowCasterFaces.front => ShadowCasterFaces.front,
        SceneShadowCasterFaces.back => ShadowCasterFaces.back,
        SceneShadowCasterFaces.both => ShadowCasterFaces.both,
      };

  ParticleEmitterComponent _particle(Entity entity, SceneParticle3d spec) {
    final signature = Object.hashAll([
      spec.maxParticles,
      spec.rate,
      spec.lifetime,
      spec.shape,
      spec.color,
      spec.size,
      Object.hashAll(spec.modules),
      _particleFloatSignature(spec.lifetimeDistribution),
      _particleFloatSignature(spec.startSpeed),
      _particleFloatSignature(spec.startSize),
      _particleFloatSignature(spec.startRotation),
      _particleFloatSignature(spec.startAngularVelocity),
      spec.gravity,
      spec.looping,
      spec.duration,
      spec.fixedStep,
      spec.maxFrameTime,
      spec.seed,
      spec.prewarm,
      spec.shapeDirection,
      spec.shapeRadius,
      spec.shapeAngle,
      spec.shapeHalfExtents,
      spec.shapeSurfaceOnly,
      spec.shapeHemisphere,
      Object.hashAll(
        spec.bursts.map(
          (v) => Object.hash(v.time, v.count, v.interval, v.cycles),
        ),
      ),
      spec.acceleration,
      spec.dragCoefficient,
      spec.sizeOverLife == null
          ? null
          : _particleFloatSignature(spec.sizeOverLife!),
      Object.hashAll(
        spec.colorOverLife.map((v) => Object.hash(v.time, v.color)),
      ),
      spec.flipbookFrames,
      spec.flipbookFramesPerSecond,
      spec.flipbookRandomStart,
      spec.turbulenceStrength,
      spec.turbulenceFrequency,
      spec.turbulenceScroll,
      spec.turbulenceSeed,
    ]);
    final cached = _particleEmitters[entity];
    if (cached != null && cached.signature == signature) {
      return cached.component;
    }
    final system = _particleSystem(entity, spec);
    final component = ParticleEmitterComponent(system: system);
    _particleEmitters[entity] = (signature: signature, component: component);
    return component;
  }

  ParticleSystem _particleSystem(Entity entity, SceneParticle3d spec) =>
      ParticleSystem(
        maxParticles: spec.maxParticles,
        shape: switch (spec.shape) {
          'sphere' => SphereEmitterShape(
            radius: spec.shapeRadius,
            surfaceOnly: spec.shapeSurfaceOnly,
            hemisphere: spec.shapeHemisphere,
          ),
          'box' => BoxEmitterShape(
            halfExtents: spec.shapeHalfExtents,
            direction: spec.shapeDirection,
          ),
          'cone' => ConeEmitterShape(
            angle: spec.shapeAngle,
            radius: spec.shapeRadius,
          ),
          _ => PointEmitterShape(direction: spec.shapeDirection),
        },
        spawner: Spawner(
          rate: spec.rate,
          bursts: [
            for (final burst in spec.bursts)
              ParticleBurst(
                time: burst.time,
                count: burst.count,
                interval: burst.interval,
                cycles: burst.cycles,
              ),
          ],
        ),
        lifetime: _particleFloat(spec.lifetimeDistribution),
        startSpeed: _particleFloat(spec.startSpeed),
        startSize: _particleFloat(spec.startSize),
        startRotation: _particleFloat(spec.startRotation),
        startAngularVelocity: _particleFloat(spec.startAngularVelocity),
        startColor: ConstantColor(_linearColor4(spec.color)),
        gravity: spec.gravity,
        looping: spec.looping,
        duration: spec.duration,
        fixedStep: spec.fixedStep,
        maxFrameTime: spec.maxFrameTime,
        prewarm: spec.prewarm,
        modules: [
          if (spec.acceleration != null) AccelerationModule(spec.acceleration!),
          if (spec.sizeOverLife != null)
            SizeOverLifeModule(_particleFloat(spec.sizeOverLife!)),
          if (spec.colorOverLife.isNotEmpty)
            ColorOverLifeModule(
              GradientColor(
                ColorGradient([
                  for (final stop in spec.colorOverLife)
                    ColorStop(stop.time, _linearColor4(stop.color)),
                ]),
              ),
            ),
          if (spec.flipbookFrames != null)
            FlipbookModule(
              frameCount: spec.flipbookFrames!,
              framesPerSecond: spec.flipbookFramesPerSecond,
              randomStartFrame: spec.flipbookRandomStart,
            ),
          if (spec.modules.contains('turbulence'))
            TurbulenceModule(
              strength: spec.turbulenceStrength,
              frequency: spec.turbulenceFrequency,
              scroll: spec.turbulenceScroll,
              seed: spec.turbulenceSeed,
            ),
          if (spec.modules.contains('rotation')) const RotationModule(),
          if (spec.dragCoefficient != null || spec.modules.contains('drag'))
            LinearDragModule(spec.dragCoefficient ?? 1),
        ],
        seed: spec.seed ?? entity.id,
      );

  int _particleFloatSignature(SceneParticleFloat3d value) => Object.hash(
    value.kind,
    value.value,
    value.min,
    value.max,
    value.scale,
    _particleCurveSignature(value.curve),
    _particleCurveSignature(value.minCurve),
    _particleCurveSignature(value.maxCurve),
  );

  int? _particleCurveSignature(SceneParticleCurve3d? curve) => curve == null
      ? null
      : Object.hashAll(
          curve.keyframes.map((v) => Object.hash(v.time, v.value)),
        );

  FloatDistribution _particleFloat(SceneParticleFloat3d value) =>
      switch (value.kind) {
        SceneParticleFloatKind3d.constant => ConstantFloat(value.value),
        SceneParticleFloatKind3d.uniform => UniformFloat(value.min, value.max),
        SceneParticleFloatKind3d.curve => CurveFloat(
          _particleCurve(value.curve!),
          scale: value.scale,
        ),
        SceneParticleFloatKind3d.uniformCurve => UniformCurveFloat(
          _particleCurve(value.minCurve!),
          _particleCurve(value.maxCurve!),
        ),
      };

  ParticleCurve _particleCurve(SceneParticleCurve3d value) => ParticleCurve([
    for (final keyframe in value.keyframes)
      ParticleKeyframe(keyframe.time, keyframe.value),
  ]);

  MeshParticleEmitterComponent _meshParticle(
    Entity entity,
    SceneMeshParticle3d spec,
    SceneMaterial3d? material,
  ) {
    final particle = spec.particle;
    final signature = Object.hash(
      particle.maxParticles,
      particle.rate,
      particle.lifetime,
      particle.shape,
      particle.color,
      particle.size,
      Object.hashAll(particle.modules),
      Object.hashAll(spec.geometries),
      material?.kind,
      material?.color,
      material?.asset,
      material?.metallic,
      material?.roughness,
      material?.emissive,
      material?.opacity,
      Object.hashAllUnordered(
        material?.parameters.entries.map(
              (entry) => Object.hash(entry.key, entry.value),
            ) ??
            const <int>[],
      ),
    );
    var cached = _meshParticleEmitters[entity];
    if (cached == null || cached.signature != signature) {
      final meshSpec = SceneMesh3d(primitive: spec.geometries.first);
      final component = MeshParticleEmitterComponent(
        system: _particleSystem(entity, particle),
        geometries: [
          for (final primitive in spec.geometries) geometry(primitive),
        ],
        material: _resolveMaterial(material, meshSpec),
        facing: spec.facing == SceneMeshParticleFacing.velocityAligned
            ? MeshParticleFacing.velocityAligned
            : MeshParticleFacing.tumble,
      );
      cached = (signature: signature, component: component);
      _meshParticleEmitters[entity] = cached;
    }
    cached.component
      ..facing = spec.facing == SceneMeshParticleFacing.velocityAligned
          ? MeshParticleFacing.velocityAligned
          : MeshParticleFacing.tumble
      ..paused = spec.paused;
    return cached.component;
  }

  TrailComponent _trail(Entity entity, SceneTrail3d spec) {
    var cached = _trails[entity];
    if (cached == null || cached.maxPoints != spec.maxPoints) {
      final component = TrailComponent(
        width: spec.width,
        lifetime: spec.lifetime,
        minVertexDistance: spec.minVertexDistance,
        maxPoints: spec.maxPoints.clamp(2, 4096),
      );
      cached = (
        maxPoints: spec.maxPoints,
        clearRevision: spec.clearRevision,
        component: component,
      );
      _trails[entity] = cached;
    }
    final component = cached.component
      ..width = spec.width
      ..lifetime = spec.lifetime
      ..minVertexDistance = spec.minVertexDistance
      ..emitting = spec.emitting;
    if (cached.clearRevision != spec.clearRevision) {
      component.clear();
      _trails[entity] = (
        maxPoints: cached.maxPoints,
        clearRevision: spec.clearRevision,
        component: component,
      );
    }
    return component;
  }

  InstancedMeshComponent _instancedMesh(
    Entity entity,
    SceneInstancedMesh3d spec,
    SceneMaterial3d? material,
  ) {
    final resolvedMaterial = _resolveMaterial(material, spec.mesh);
    final signature = Object.hashAll([
      spec.mesh.primitive,
      spec.mesh.width,
      spec.mesh.height,
      spec.mesh.depth,
      spec.cullInstances,
      spec.sortTransparentInstances,
      material?.kind,
      material?.color,
      material?.asset,
      material?.metallic,
      material?.roughness,
      material?.emissive,
      material?.opacity,
      material?.shaderEntry,
      material?.radianceCubeShaderEntry,
      material?.vertexShaderEntry,
      material?.skinnedVertexShaderEntry,
      material?.depthVertexShaderEntry,
      material?.shaderPackage,
      identityHashCode(resolvedMaterial),
      Object.hashAll([
        for (final attribute
            in material?.instanceAttributes ??
                const <SceneShaderInstanceAttribute3d>[])
          Object.hash(attribute.name, attribute.type),
      ]),
      Object.hashAllUnordered(
        material?.parameters.entries.map(
              (entry) => Object.hash(entry.key, entry.value),
            ) ??
            const <int>[],
      ),
    ]);
    var cached = _instancedMeshes[entity];
    if (cached == null || cached.signature != signature) {
      final mesh = InstancedMesh(
        geometry: geometry(spec.mesh.primitive),
        material: resolvedMaterial,
        cullInstances: spec.cullInstances,
        sortTransparentInstances: spec.sortTransparentInstances,
      );
      for (final instance in spec.instances) {
        mesh.addInstance(
          _scaledInstanceTransform(instance.transform, spec.mesh),
          color: instance.color,
        );
      }
      _setInstanceAttributes(mesh, spec.instances, material, resolvedMaterial);
      cached = (
        signature: signature,
        revision: spec.revision,
        mesh: mesh,
        component: InstancedMeshComponent(mesh),
      );
      _instancedMeshes[entity] = cached;
      return cached.component;
    }
    if (cached.revision != spec.revision ||
        cached.mesh.instanceCount != spec.instances.length) {
      if (cached.mesh.instanceCount != spec.instances.length) {
        cached.mesh.clearInstances();
        for (final instance in spec.instances) {
          cached.mesh.addInstance(
            _scaledInstanceTransform(instance.transform, spec.mesh),
            color: instance.color,
          );
        }
        _setInstanceAttributes(
          cached.mesh,
          spec.instances,
          material,
          resolvedMaterial,
        );
      } else {
        cached.mesh.updateInstanceTransforms((transforms) {
          for (var i = 0; i < transforms.length; i++) {
            transforms[i].setFrom(
              _scaledInstanceTransform(spec.instances[i].transform, spec.mesh),
            );
          }
        });
        for (var i = 0; i < spec.instances.length; i++) {
          cached.mesh.setInstanceColor(i, spec.instances[i].color);
        }
        _setInstanceAttributes(
          cached.mesh,
          spec.instances,
          material,
          resolvedMaterial,
        );
      }
      _instancedMeshes[entity] = (
        signature: cached.signature,
        revision: spec.revision,
        mesh: cached.mesh,
        component: cached.component,
      );
    }
    return cached.component;
  }

  void _setInstanceAttributes(
    InstancedMesh mesh,
    List<SceneInstance3d> instances,
    SceneMaterial3d? material,
    Material resolvedMaterial,
  ) {
    if (resolvedMaterial is! ShaderMaterial &&
        resolvedMaterial is! PreprocessedMaterial) {
      return;
    }
    final schema = {
      for (final attribute
          in material?.instanceAttributes ??
              const <SceneShaderInstanceAttribute3d>[])
        attribute.name: attribute,
    };
    for (var index = 0; index < instances.length; index++) {
      final values = instances[index].attributes;
      if (material?.kind == SceneMaterialKind.shader) {
        for (final name in values.keys) {
          if (!schema.containsKey(name)) {
            throw StateError(
              'Instance attribute `$name` is not declared by the shader material.',
            );
          }
        }
        for (final declaration in schema.values) {
          final value =
              values[declaration.name] ??
              List<double>.filled(declaration.componentCount, 0);
          if (value.length != declaration.componentCount) {
            throw StateError(
              'Instance attribute `${declaration.name}` expects ${declaration.componentCount} values, got ${value.length}.',
            );
          }
          mesh.setInstanceAttribute(
            index,
            declaration.name,
            _nativeInstanceAttribute(declaration.name, value),
          );
        }
      } else {
        for (final entry in values.entries) {
          mesh.setInstanceAttribute(
            index,
            entry.key,
            _nativeInstanceAttribute(entry.key, entry.value),
          );
        }
      }
    }
  }

  Object _nativeInstanceAttribute(String name, List<double> value) =>
      switch (value) {
        [final x] => x,
        [final x, final y] => Vector2(x, y),
        [final x, final y, final z] => Vector3(x, y, z),
        [final x, final y, final z, final w] => Vector4(x, y, z, w),
        _ => throw StateError('Invalid instance attribute `$name`.'),
      };

  Matrix4 _scaledInstanceTransform(Matrix4 transform, SceneMesh3d mesh) =>
      Matrix4.copy(transform)..multiply(
        Matrix4.diagonal3(Vector3(mesh.width, mesh.height, mesh.depth)),
      );

  LodComponent _lod(Entity entity, SceneLod3d spec, SceneMaterial3d? material) {
    final signature = Object.hash(
      spec.hysteresis,
      Object.hashAll([
        for (final level in spec.levels)
          Object.hash(level.primitive, level.screenSize),
      ]),
      material?.kind,
      material?.color,
      material?.asset,
      material?.metallic,
      material?.roughness,
      material?.emissive,
      material?.opacity,
      Object.hashAllUnordered(
        material?.parameters.entries.map(
              (entry) => Object.hash(entry.key, entry.value),
            ) ??
            const <int>[],
      ),
    );
    var cached = _lods[entity];
    if (cached == null || cached.signature != signature) {
      final meshSpec = SceneMesh3d(primitive: spec.levels.first.primitive);
      final resolvedMaterial = _resolveMaterial(material, meshSpec);
      final component = LodComponent(
        [
          for (final level in spec.levels)
            LodLevel(
              geometry: geometry(level.primitive),
              material: resolvedMaterial,
              screenSize: level.screenSize,
            ),
        ],
        lodBias: spec.lodBias,
        hysteresis: spec.hysteresis,
        blendRange: spec.blendRange,
      );
      cached = (signature: signature, component: component);
      _lods[entity] = cached;
    }
    cached.component
      ..lodBias = spec.lodBias
      ..blendRange = spec.blendRange;
    return cached.component;
  }

  Widget _billboard(
    Entity entity,
    SceneBillboardBatch3d spec,
    SceneMaterial3d? material,
    Matrix4 transform,
    SemanticsComponent? semantics,
    _HighlightComponent? highlight,
  ) {
    final signature = Object.hash(
      spec.capacity,
      material?.kind,
      material?.color,
      material?.asset,
      material?.metallic,
      material?.roughness,
      material?.emissive,
      material?.opacity,
      Object.hashAllUnordered(
        material?.parameters.entries.map(
              (entry) => Object.hash(entry.key, entry.value),
            ) ??
            const <int>[],
      ),
    );
    var cached = _billboards[entity];
    if (cached == null || cached.signature != signature) {
      final geometry = BillboardGeometry(capacity: spec.capacity);
      final meshSpec = SceneMesh3d(primitive: ScenePrimitive.plane);
      cached = (
        signature: signature,
        revision: -1,
        geometry: geometry,
        material: _resolveMaterial(material, meshSpec),
      );
      _billboards[entity] = cached;
    }
    final geometry = cached.geometry
      ..facing = switch (spec.facing) {
        SceneBillboardFacing.spherical => BillboardFacing.spherical,
        SceneBillboardFacing.axisLocked => BillboardFacing.axisLocked,
        SceneBillboardFacing.velocityStretched =>
          BillboardFacing.velocityStretched,
      }
      ..worldUp.setFrom(spec.worldUp)
      ..flipbookColumns = spec.flipbookColumns.clamp(1, 4096)
      ..flipbookRows = spec.flipbookRows.clamp(1, 4096)
      ..flipbookBlend = spec.flipbookBlend
      ..velocityStretch = spec.velocityStretch;
    if (cached.revision != spec.revision) {
      for (var i = 0; i < spec.instances.length; i++) {
        final instance = spec.instances[i];
        geometry.setInstance(
          i,
          center: instance.center,
          width: instance.width,
          height: instance.height,
          rotation: instance.rotation,
          color: instance.color,
          frame: instance.frame,
          velocity: instance.velocity,
        );
      }
      geometry.commit(spec.instances.length);
      cached = (
        signature: cached.signature,
        revision: spec.revision,
        geometry: geometry,
        material: cached.material,
      );
      _billboards[entity] = cached;
    }
    return SceneMesh(
      key: ValueKey<String>('ecs-billboards-${entity.id}'),
      name: 'ecs-billboards-${entity.id}',
      geometry: geometry,
      material: cached.material,
      transform: transform,
      visible: spec.visible,
      components: [?semantics, ?highlight],
    );
  }

  Widget _sweptGeometry(
    Entity entity,
    SceneSweptGeometry3d spec,
    SceneMaterial3d? material,
    Matrix4 transform,
    SemanticsComponent? semantics,
    _HighlightComponent? highlight,
  ) {
    final signature = Object.hash(
      spec.kind,
      spec.pathKind,
      spec.width,
      spec.radius,
      spec.stations,
      spec.radialSegments,
      spec.caps,
      spec.ribbonAlignment,
      spec.up.x,
      spec.up.y,
      spec.up.z,
      Object.hashAll([
        for (final point in spec.profile) Object.hash(point.x, point.y),
      ]),
      material?.kind,
      material?.color,
      material?.asset,
      material?.metallic,
      material?.roughness,
      material?.emissive,
      material?.opacity,
      Object.hashAllUnordered(
        material?.parameters.entries.map(
              (entry) => Object.hash(entry.key, entry.value),
            ) ??
            const <int>[],
      ),
    );
    var cached = _sweptGeometries[entity];
    if (cached == null || cached.signature != signature) {
      final path = _scenePath(spec);
      final geometry = switch (spec.kind) {
        SceneSweptGeometryKind.ribbon => RibbonGeometry(
          path,
          width: spec.width,
          stations: spec.stations,
          alignment: spec.ribbonAlignment == SceneRibbonAlignment.path
              ? RibbonAlignment.path
              : RibbonAlignment.ground,
          up: spec.up,
          storage: GeometryStorage.updatable,
        ),
        SceneSweptGeometryKind.tube => TubeGeometry(
          path,
          radius: spec.radius,
          radialSegments: spec.radialSegments,
          stations: spec.stations,
          caps: spec.caps,
          storage: GeometryStorage.updatable,
        ),
        SceneSweptGeometryKind.extrude => ExtrudeGeometry(
          path,
          profile: spec.profile,
          stations: spec.stations,
          caps: spec.caps,
          storage: GeometryStorage.updatable,
        ),
      };
      final meshSpec = SceneMesh3d(primitive: ScenePrimitive.plane);
      cached = (
        signature: signature,
        revision: spec.revision,
        geometry: geometry,
        material: _resolveMaterial(material, meshSpec),
      );
      _sweptGeometries[entity] = cached;
    } else if (cached.revision != spec.revision) {
      final path = _scenePath(spec);
      switch (cached.geometry) {
        case final RibbonGeometry geometry:
          geometry.updatePath(path);
        case final TubeGeometry geometry:
          geometry.updatePath(path);
        case final ExtrudeGeometry geometry:
          geometry.updatePath(path);
      }
      cached = (
        signature: cached.signature,
        revision: spec.revision,
        geometry: cached.geometry,
        material: cached.material,
      );
      _sweptGeometries[entity] = cached;
    }
    return SceneMesh(
      key: ValueKey<String>('ecs-swept-${entity.id}'),
      name: 'ecs-swept-${entity.id}',
      geometry: cached.geometry,
      material: cached.material,
      transform: transform,
      visible: spec.visible,
      components: [?semantics, ?highlight],
    );
  }

  SemanticsComponent _semanticsComponent(Entity entity, SceneSemantics3d spec) {
    final retained = _semantics.putIfAbsent(
      entity,
      () => _RetainedSemantics(entity, semanticActionHandler),
    );
    retained.update(spec, semanticActionHandler);
    return retained.component;
  }

  Widget _proceduralMeshWidget(
    Entity entity,
    SceneProceduralMesh3d spec,
    SceneMaterial3d? material,
    Matrix4 transform,
    SemanticsComponent? semantics,
    _HighlightComponent? highlight,
    _RenderPolicyComponent? renderPolicy,
  ) {
    final data = MeshData.build(
      positions: Float32List.fromList(spec.positions),
      normals: spec.normals == null
          ? null
          : Float32List.fromList(spec.normals!),
      texCoords: spec.texCoords == null
          ? null
          : Float32List.fromList(spec.texCoords!),
      texCoords1: spec.texCoords1 == null
          ? null
          : Float32List.fromList(spec.texCoords1!),
      colors: spec.colors == null ? null : Float32List.fromList(spec.colors!),
      tangents: spec.tangents == null
          ? null
          : Float32List.fromList(spec.tangents!),
      indices: spec.indices,
      primitiveType: switch (spec.topology) {
        SceneMeshTopology.triangles =>
          scene_internal_gpu.PrimitiveType.triangle,
        SceneMeshTopology.triangleStrip =>
          scene_internal_gpu.PrimitiveType.triangleStrip,
        SceneMeshTopology.lines => scene_internal_gpu.PrimitiveType.line,
        SceneMeshTopology.lineStrip =>
          scene_internal_gpu.PrimitiveType.lineStrip,
        SceneMeshTopology.points => scene_internal_gpu.PrimitiveType.point,
      },
      customAttributes: {
        for (final entry in spec.attributes.entries)
          entry.key: MeshAttributeData(
            Float32List.fromList(entry.value.data),
            components: entry.value.components,
          ),
      },
    );
    var retained = _proceduralMeshes[entity];
    if (retained == null ||
        retained.topology != spec.topology ||
        retained.dynamic != spec.dynamic ||
        retained.morphTargets != spec.morphTargets.length) {
      retained = (
        revision: spec.revision,
        topology: spec.topology,
        dynamic: spec.dynamic,
        morphTargets: spec.morphTargets.length,
        geometry: _createProceduralGeometry(data, spec),
      );
      _proceduralMeshes[entity] = retained;
    } else if (retained.revision != spec.revision) {
      if (spec.dynamic && retained.geometry is MeshGeometry) {
        (retained.geometry as MeshGeometry).applyMeshData(data);
        retained = (
          revision: spec.revision,
          topology: spec.topology,
          dynamic: spec.dynamic,
          morphTargets: spec.morphTargets.length,
          geometry: retained.geometry,
        );
      } else {
        retained = (
          revision: spec.revision,
          topology: spec.topology,
          dynamic: spec.dynamic,
          morphTargets: spec.morphTargets.length,
          geometry: _createProceduralGeometry(data, spec),
        );
      }
      _proceduralMeshes[entity] = retained;
    }
    return SceneMesh(
      key: ValueKey<String>('ecs-procedural-mesh-${entity.id}'),
      name: 'ecs-procedural-mesh-${entity.id}',
      geometry: retained.geometry,
      material: _resolveMaterial(
        material,
        SceneMesh3d(primitive: ScenePrimitive.box, material: '#ffffff'),
      ),
      transform: transform,
      visible: spec.visible,
      components: [
        _EcsEntityMetadata(entity, spec.renderLayer, spec.raycastable),
        if (spec.morphTargets.isNotEmpty)
          _morphWeightsComponent(entity, spec.morphWeights),
        ?semantics,
        ?highlight,
        ?renderPolicy,
      ],
    );
  }

  Geometry _createProceduralGeometry(
    MeshData data,
    SceneProceduralMesh3d spec,
  ) {
    if (spec.morphTargets.isEmpty) {
      return MeshGeometry.fromMeshData(
        data,
        storage: spec.dynamic
            ? GeometryStorage.updatable
            : GeometryStorage.fixed,
      );
    }
    final positionDeltas = <double>[];
    final normalDeltas = <double>[];
    final tangentDeltas = <double>[];
    var hasNormals = true;
    var hasTangents = true;
    for (final target in spec.morphTargets) {
      positionDeltas.addAll(target.positionDeltas);
      if (target.normalDeltas case final values?) {
        normalDeltas.addAll(values);
      } else {
        hasNormals = false;
      }
      if (target.tangentDeltas case final values?) {
        tangentDeltas.addAll(values);
      } else {
        hasTangents = false;
      }
    }
    final geometry = MorphedUnskinnedGeometry(
      MorphTargetData(
        vertexCount: data.vertexCount,
        targetCount: spec.morphTargets.length,
        positionDeltas: Float32List.fromList(positionDeltas),
        normalDeltas: hasNormals ? Float32List.fromList(normalDeltas) : null,
        tangentDeltas: hasTangents ? Float32List.fromList(tangentDeltas) : null,
        targetNames: [for (final target in spec.morphTargets) target.name],
        defaultWeights: [
          for (final target in spec.morphTargets) target.defaultWeight,
        ],
      ),
    );
    final encodedIndices = _encodeMeshIndices(data.indices, data.vertexCount);
    // Flutter Scene exposes public morph constructors but currently marks its
    // structure-of-arrays upload entry point internal.
    // ignore: invalid_use_of_internal_member
    geometry.uploadUnskinnedAttributes(
      positions: data.positions,
      vertexCount: data.vertexCount,
      normals: data.normals,
      texCoords: data.texCoords,
      texCoords1: data.texCoords1,
      colors: data.colors,
      tangents: data.tangents,
      indices: encodedIndices.$1,
      indexType: encodedIndices.$2,
      retainCpuData: spec.raycastable,
    );
    geometry.primitiveType = data.primitiveType;
    for (final entry in data.customAttributes.entries) {
      geometry.setCustomAttribute(
        entry.key,
        entry.value.data,
        components: entry.value.components,
      );
    }
    return geometry;
  }

  _MorphWeightsComponent _morphWeightsComponent(
    Entity entity,
    List<double>? weights,
  ) {
    final component = _morphWeights.putIfAbsent(
      entity,
      _MorphWeightsComponent.new,
    );
    component.weights = weights;
    return component;
  }

  (ByteData?, scene_internal_gpu.IndexType) _encodeMeshIndices(
    List<int>? indices,
    int vertexCount,
  ) {
    if (indices == null) return (null, scene_internal_gpu.IndexType.int16);
    if (vertexCount <= 0xffff) {
      return (
        ByteData.sublistView(Uint16List.fromList(indices)),
        scene_internal_gpu.IndexType.int16,
      );
    }
    return (
      ByteData.sublistView(Uint32List.fromList(indices)),
      scene_internal_gpu.IndexType.int32,
    );
  }

  Widget _lineSegmentMesh(
    Entity entity,
    SceneLineSegments3d spec,
    SceneMaterial3d? material,
    Matrix4 transform,
    SemanticsComponent? semantics,
    _HighlightComponent? highlight,
  ) {
    var retained = _lineSegments[entity];
    if (retained == null ||
        retained.revision != spec.revision ||
        retained.normalOffset != spec.normalOffset) {
      final positions = Float32List(spec.segments.length * 6);
      final hasNormals = spec.segments.any(
        (segment) => segment.startNormal != null || segment.endNormal != null,
      );
      final normals = hasNormals ? Float32List(spec.segments.length * 6) : null;
      for (var i = 0; i < spec.segments.length; i++) {
        final segment = spec.segments[i];
        positions.setRange(i * 6, i * 6 + 6, [
          segment.start.x,
          segment.start.y,
          segment.start.z,
          segment.end.x,
          segment.end.y,
          segment.end.z,
        ]);
        if (normals != null) {
          final start = segment.startNormal ?? Vector3.zero();
          final end = segment.endNormal ?? Vector3.zero();
          normals.setRange(i * 6, i * 6 + 6, [
            start.x,
            start.y,
            start.z,
            end.x,
            end.y,
            end.z,
          ]);
        }
      }
      retained = (
        revision: spec.revision,
        normalOffset: spec.normalOffset,
        geometry: LineSegmentsGeometry(
          LineSegmentData(positions: positions, normals: normals),
          width: spec.width,
          normalOffset: spec.normalOffset,
        ),
      );
      _lineSegments[entity] = retained;
    } else {
      retained.geometry.width = spec.width;
    }
    return SceneMesh(
      key: ValueKey<String>('ecs-line-segments-${entity.id}'),
      name: 'ecs-line-segments-${entity.id}',
      geometry: retained.geometry,
      material: _resolveMaterial(
        material,
        SceneMesh3d(primitive: ScenePrimitive.plane),
      ),
      transform: transform,
      visible: spec.visible,
      components: [?semantics, ?highlight],
    );
  }

  Widget _polylineMesh(
    Entity entity,
    ScenePolyline3d spec,
    SceneMaterial3d? material,
    Matrix4 transform,
    SemanticsComponent? semantics,
    _HighlightComponent? highlight,
  ) {
    final signature = Object.hash(
      spec.revision,
      spec.width,
      spec.widthMode,
      spec.cap,
      spec.dashLength,
      spec.gapLength,
      spec.dashCap,
      Object.hashAll(
        spec.points.map((point) => Object.hash(point.x, point.y, point.z)),
      ),
      Object.hashAll(spec.vertexWidths ?? const <double>[]),
      Object.hashAll(
        (spec.vertexColors ?? const <Vector4>[]).map(
          (color) => Object.hash(color.x, color.y, color.z, color.w),
        ),
      ),
    );
    var retained = _polylines[entity];
    if (retained == null || retained.signature != signature) {
      final dash = spec.dashLength == null
          ? null
          : DashPattern(
              dashLength: spec.dashLength!,
              gapLength: spec.gapLength!,
              cap: spec.dashCap == ScenePolylineCap.round
                  ? PolylineCap.round
                  : PolylineCap.butt,
            );
      final geometry =
          PolylineGeometry(
              spec.points,
              width: spec.width,
              widthMode: spec.widthMode == ScenePolylineWidthMode.screenPixels
                  ? PolylineWidthMode.screenPixels
                  : PolylineWidthMode.worldUnits,
              cap: spec.cap == ScenePolylineCap.round
                  ? PolylineCap.round
                  : PolylineCap.butt,
              dash: dash,
              perVertexWidth: spec.vertexWidths,
              perVertexColor: spec.vertexColors,
            )
            ..drawStart = spec.drawStart.clamp(0, 1).toDouble()
            ..drawEnd = spec.drawEnd.clamp(0, 1).toDouble();
      retained = (
        signature: signature,
        transform: Matrix4.copy(transform),
        geometry: geometry,
      );
      _polylines[entity] = retained;
    } else {
      retained.transform.setFrom(transform);
      retained.geometry
        ..drawStart = spec.drawStart.clamp(0, 1).toDouble()
        ..drawEnd = spec.drawEnd.clamp(0, 1).toDouble();
    }
    return SceneMesh(
      key: ValueKey<String>('ecs-polyline-${entity.id}'),
      name: 'ecs-polyline-${entity.id}',
      geometry: retained.geometry,
      material: _resolveMaterial(
        material,
        SceneMesh3d(primitive: ScenePrimitive.plane),
      ),
      transform: transform,
      visible: spec.visible,
      components: [?semantics, ?highlight],
    );
  }

  _HighlightComponent _highlightComponent(
    Entity entity,
    SceneHighlight3d spec,
  ) {
    final retained = _highlights.putIfAbsent(entity, _HighlightComponent.new);
    retained.color = Vector4(
      spec.color[0],
      spec.color[1],
      spec.color[2],
      spec.color[3],
    );
    return retained;
  }

  _RenderPolicyComponent _renderPolicyComponent(
    Entity entity,
    SceneRenderPolicy3d policy,
  ) {
    final retained = _renderPolicies.putIfAbsent(
      entity,
      _RenderPolicyComponent.new,
    );
    retained.applyPolicy(policy);
    return retained;
  }

  WidgetComponent? _widgetSurface(Entity entity, SceneWidgetSurface3d spec) {
    final registry = widgetRegistry;
    final factory = registry?.factory(spec.slot);
    if (factory == null) return null;
    final signature = Object.hash(
      spec.slot,
      registry!.revision(spec.slot),
      spec.width,
      spec.height,
      spec.pixelRatio,
      spec.worldHeight,
      spec.updatePolicy,
      spec.updateInterval,
      spec.input,
      spec.occlusionHiding,
    );
    var retained = _widgetSurfaces[entity];
    if (retained == null || retained.signature != signature) {
      retained = (
        signature: signature,
        component: WidgetComponent(
          child: factory(),
          size: Size(spec.width, spec.height),
          pixelRatio: spec.pixelRatio,
          worldHeight: spec.worldHeight,
          update: switch (spec.updatePolicy) {
            SceneWidgetUpdatePolicy.everyFrame => WidgetUpdatePolicy.everyFrame,
            SceneWidgetUpdatePolicy.interval => WidgetUpdatePolicy.interval(
              spec.updateInterval,
            ),
            SceneWidgetUpdatePolicy.manual => WidgetUpdatePolicy.manual,
          },
          input: spec.input == SceneWidgetInput.automatic
              ? WidgetInput.automatic
              : WidgetInput.manual,
          occlusionHiding: spec.occlusionHiding,
        ),
      );
      _widgetSurfaces[entity] = retained;
    }
    return retained.component;
  }

  SplatComponent? _splat(Entity entity, SceneSplat3d spec) {
    final splats = splatRegistry?.resolve(spec.asset);
    if (splats == null) return null;
    var retained = _splats[entity];
    if (retained == null ||
        retained.asset != spec.asset ||
        !identical(retained.component.splats, splats)) {
      retained = (asset: spec.asset, component: SplatComponent(splats));
      _splats[entity] = retained;
    }
    retained.component
      ..opacity = spec.opacity.clamp(0, 1)
      ..splatScale = spec.scale
      ..tint = spec.tint
      ..shDegree = spec.shDegree
      ..antialiased = spec.antialiased
      ..setCropBox(
        spec.cropTransform,
        mode: spec.cropMode == SceneSplatCropMode.include
            ? SplatCropMode.include
            : SplatCropMode.exclude,
      );
    return retained.component;
  }

  ScenePath _scenePath(SceneSweptGeometry3d spec) => switch (spec.pathKind) {
    ScenePathKind.polyline => PolylinePath(spec.points),
    ScenePathKind.catmullRom => CatmullRomPath(spec.points),
    ScenePathKind.bezier => BezierPath(spec.points),
  };

  scene_audio.ClipAudioSource _audioSource(Entity entity, AudioSource3d spec) {
    final existing = _audioSources[entity];
    final source =
        existing?.source ??
        scene_audio.ClipAudioSource(
          asset: spec.asset,
          autoplay: spec.autoplay || spec.playback == AudioPlayback.playing,
          looping: spec.looping,
          volume: spec.volume,
          pitch: spec.pitch,
          positional: spec.positional,
          busName: spec.bus,
        );
    source
      ..asset = spec.asset
      ..autoplay = spec.autoplay
      ..looping = spec.looping
      ..volume = spec.volume
      ..pitch = spec.pitch
      ..positional = spec.positional
      ..busName = spec.bus
      ..attenuation = scene_audio.AudioAttenuation(
        minDistance: spec.minDistance,
        maxDistance: spec.maxDistance,
        rolloff: switch (spec.rolloff) {
          AudioRolloff3d.none => scene_audio.AudioRolloff.none,
          AudioRolloff3d.inverse => scene_audio.AudioRolloff.inverse,
          AudioRolloff3d.linear => scene_audio.AudioRolloff.linear,
          AudioRolloff3d.exponential => scene_audio.AudioRolloff.exponential,
        },
        rolloffFactor: spec.rolloffFactor,
        dopplerFactor: spec.dopplerFactor,
      );
    if (existing == null || existing.playback != spec.playback) {
      switch (spec.playback) {
        case AudioPlayback.playing:
          source.play();
        case AudioPlayback.paused:
          source.pause();
        case AudioPlayback.stopped:
          source.stop();
      }
    }
    _audioSources[entity] = (playback: spec.playback, source: source);
    return source;
  }

  EnvironmentVolumeComponent _environmentVolume(
    Entity entity,
    SceneEnvironmentVolume3d spec,
  ) {
    final component = _environmentVolumes.putIfAbsent(
      entity,
      () => EnvironmentVolumeComponent(
        settings: _environmentSettings(spec.settings),
      ),
    );
    component
      ..settings = _environmentSettings(spec.settings)
      ..shape = switch (spec.shape) {
        SceneVolumeShape.box => EnvironmentVolumeShape.box,
        SceneVolumeShape.sphere => EnvironmentVolumeShape.sphere,
      }
      ..extents.setFrom(spec.extents)
      ..radius = spec.radius
      ..blendDistance = spec.blendDistance
      ..priority = spec.priority
      ..weight = spec.weight;
    return component;
  }

  ReflectionProbeComponent _reflectionProbe(
    Entity entity,
    SceneReflectionProbe3d spec,
  ) {
    final existing = _reflectionProbes[entity];
    final component = existing?.component ?? ReflectionProbeComponent();
    component
      ..extents.setFrom(spec.extents)
      ..blendDistance = spec.blendDistance
      ..priority = spec.priority
      ..weight = spec.weight
      ..faceResolution = spec.faceResolution
      ..captureOnActivate = spec.captureOnActivate;
    if (existing != null && existing.revision != spec.captureRevision) {
      component.requestCapture();
    }
    _reflectionProbes[entity] = (
      revision: spec.captureRevision,
      component: component,
    );
    return component;
  }

  PlanarReflectorComponent _planarReflector(
    Entity entity,
    ScenePlanarReflector3d spec,
  ) {
    final component = _planarReflectors.putIfAbsent(
      entity,
      PlanarReflectorComponent.new,
    );
    component
      ..resolutionScale = spec.resolutionScale
      ..layerMask = spec.layerMask
      ..reflectionGroupId = spec.reflectionGroupId
      ..clipBias = spec.clipBias
      ..localNormal.setFrom(spec.localNormal);
    return component;
  }

  IrradianceVolumeComponent _irradianceVolume(
    Entity entity,
    SceneIrradianceVolume3d spec,
  ) {
    final existing = _irradianceVolumes[entity];
    final component = existing?.component ?? IrradianceVolumeComponent();
    component
      ..extents.setFrom(spec.extents)
      ..resolution.setFrom(spec.resolution)
      ..priority = spec.priority
      ..intensity = spec.intensity
      ..hysteresis = spec.hysteresis
      ..visibility = spec.visibility
      ..bake = spec.bakeSource == null
          ? null
          : irradianceBakeRegistry?.resolve(spec.bakeSource!);
    if (existing != null && existing.revision != spec.invalidationRevision) {
      component.invalidate();
    }
    _irradianceVolumes[entity] = (
      revision: spec.invalidationRevision,
      component: component,
    );
    return component;
  }

  static Vector3 _linearColor(String source) {
    final normalized = source.replaceFirst('#', '');
    final rgb =
        int.tryParse(
          normalized.length == 8 ? normalized.substring(2) : normalized,
          radix: 16,
        ) ??
        0xffffff;
    return Vector3(
      ((rgb >> 16) & 0xff) / 255,
      ((rgb >> 8) & 0xff) / 255,
      (rgb & 0xff) / 255,
    );
  }

  static Vector4 _linearColor4(String source) {
    final color = _linearColor(source);
    final normalized = source.replaceFirst('#', '');
    final alpha = normalized.length == 8
        ? (int.tryParse(normalized.substring(0, 2), radix: 16) ?? 255) / 255
        : 1.0;
    return Vector4(color.x, color.y, color.z, alpha);
  }
}

/// Flutter Scene projection used by portable orthographic ECS cameras.
class OrthographicProjection3d extends CameraProjection {
  OrthographicProjection3d({
    required this.height,
    required this.near,
    required this.far,
  });

  final double height;
  final double near;
  final double far;

  @override
  Matrix4 getProjectionMatrix(double aspectRatio, {Vector2? jitter}) {
    final halfHeight = height * .5;
    final halfWidth = halfHeight * aspectRatio;
    final depth = far - near;
    final result = Matrix4.zero()
      ..setEntry(0, 0, 1 / halfWidth)
      ..setEntry(1, 1, 1 / halfHeight)
      ..setEntry(2, 2, 1 / depth)
      ..setEntry(2, 3, -near / depth)
      ..setEntry(3, 3, 1);
    if (jitter != null) {
      result
        ..setEntry(0, 3, jitter.x)
        ..setEntry(1, 3, jitter.y);
    }
    return result;
  }
}

class _EcsCamera extends Camera {
  _EcsCamera({
    required this.position,
    required this.forward,
    required this.up,
    required this.projection,
  });

  @override
  final Vector3 position;

  @override
  final Vector3 forward;

  @override
  final Vector3 up;

  @override
  final CameraProjection projection;

  @override
  Matrix4 getViewMatrix() => realizeSceneCameraViewMatrix(
    position: position,
    forward: forward,
    up: up,
  );
}

class _TransformedCamera extends Camera {
  _TransformedCamera(this.source, Matrix4 worldToLocal)
    : position = worldToLocal.transform3(source.position.clone()),
      forward = worldToLocal.rotate3(source.forward.clone()).normalized(),
      up = worldToLocal.rotate3(source.up.clone()).normalized();

  final Camera source;

  @override
  final Vector3 position;

  @override
  final Vector3 forward;

  @override
  final Vector3 up;

  @override
  CameraProjection get projection => source.projection;

  @override
  Matrix4 getViewMatrix() => realizeSceneCameraViewMatrix(
    position: position,
    forward: forward,
    up: up,
  );
}

/// Builds Flutter Scene's positive-Z-forward world-to-view transform.
///
/// `vector_math.makeViewMatrix` uses the OpenGL negative-Z convention and
/// therefore places geometry in front of a Flutter Scene camera behind its
/// projection. Host camera adapters should use this function when realizing
/// an ECS pose as a Flutter Scene [Camera].
Matrix4 realizeSceneCameraViewMatrix({
  required Vector3 position,
  required Vector3 forward,
  required Vector3 up,
}) {
  final viewForward = forward.normalized();
  var right = up.cross(viewForward);
  if (right.length2 <= 1e-12) {
    throw ArgumentError.value(
      up,
      'up',
      'must not be parallel to the camera forward direction',
    );
  }
  right.normalize();
  final viewUp = viewForward.cross(right)..normalize();
  return Matrix4(
    right.x,
    viewUp.x,
    viewForward.x,
    0,
    right.y,
    viewUp.y,
    viewForward.y,
    0,
    right.z,
    viewUp.z,
    viewForward.z,
    0,
    -right.dot(position),
    -viewUp.dot(position),
    -viewForward.dot(position),
    1,
  );
}

class _FlutterSceneCustomEffectsBackend implements SceneCustomEffectsBackend {
  _FlutterSceneCustomEffectsBackend(this.scene);

  final Scene scene;
  final Map<String, PostEffect> _postEffects = {};
  final Map<String, _ConfiguredRenderPass> _customPasses = {};
  final Map<String, Future<scene_gpu.ShaderLibrary>> _libraries = {};
  final Set<String> _loading = {};
  final Map<String, String> _errors = {};

  String _shaderKey(SceneShaderAsset shader) =>
      '${shader.package ?? ''}:${shader.bundle}';

  Future<scene_gpu.Shader> _shader(SceneShaderAsset asset) async {
    final library = await _libraries.putIfAbsent(_shaderKey(asset), () async {
      final key = await scene_gpu.resolveShaderBundleKey(
        asset.bundle,
        package: asset.package,
      );
      final result = await scene_gpu.loadShaderLibraryAsync(key);
      if (result == null) {
        throw StateError('Could not load shader bundle: ${asset.bundle}');
      }
      return result;
    });
    return library[asset.entry] ??
        (throw StateError(
          'Shader ${asset.entry} is missing from ${asset.bundle}',
        ));
  }

  @override
  Future<void> setPostEffect(ScenePostEffectSpec spec) async {
    _validateId(spec.id);
    _loading.add(spec.id);
    _errors.remove(spec.id);
    try {
      final shader = await _shader(spec.shader);
      final effect = PostEffect(
        fragmentShader: shader,
        insertion: spec.insertion == ScenePostInsertion.beforeToneMapping
            ? PostInsertion.beforeTonemap
            : PostInsertion.afterTonemap,
        enabled: spec.enabled,
        useFrameInfo: spec.useFrameInfo,
      );
      for (final entry in spec.uniforms.entries) {
        effect.setUniformBlockFromFloats(entry.key, entry.value);
      }
      final previous = _postEffects[spec.id];
      if (previous != null) scene.postProcess.customEffects.remove(previous);
      _postEffects[spec.id] = effect;
      scene.postProcess.customEffects.add(effect);
    } catch (error) {
      _errors[spec.id] = error.toString();
      rethrow;
    } finally {
      _loading.remove(spec.id);
    }
  }

  @override
  Future<void> setCustomPass(SceneCustomPassSpec spec) async {
    _validateId(spec.id);
    _loading.add(spec.id);
    _errors.remove(spec.id);
    try {
      final pass = _ConfiguredRenderPass(spec, await _shader(spec.shader));
      final previous = _customPasses[spec.id];
      if (previous != null) scene.removeRenderPass(previous);
      _customPasses[spec.id] = pass;
      scene.addRenderPass(pass);
    } catch (error) {
      _errors[spec.id] = error.toString();
      rethrow;
    } finally {
      _loading.remove(spec.id);
    }
  }

  void _validateId(String id) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'must not be empty');
    }
  }

  @override
  bool removePostEffect(String id) {
    final effect = _postEffects.remove(id);
    _errors.remove(id);
    return effect != null && scene.postProcess.customEffects.remove(effect);
  }

  @override
  bool removeCustomPass(String id) {
    final pass = _customPasses.remove(id);
    _errors.remove(id);
    return pass != null && scene.removeRenderPass(pass);
  }

  @override
  void setEnabled(String id, bool enabled) {
    final post = _postEffects[id];
    final pass = _customPasses[id];
    if (post == null && pass == null) {
      throw StateError('Unknown custom effect or pass: $id');
    }
    post?.enabled = enabled;
    pass?.enabled = enabled;
  }

  @override
  SceneCustomEffectsState state() => SceneCustomEffectsState(
    postEffects: _postEffects.keys.toList(growable: false),
    customPasses: _customPasses.keys.toList(growable: false),
    loading: _loading.toList(growable: false),
    errors: Map.unmodifiable(_errors),
  );

  @override
  void clear() {
    for (final effect in _postEffects.values) {
      scene.postProcess.customEffects.remove(effect);
    }
    for (final pass in _customPasses.values) {
      scene.removeRenderPass(pass);
    }
    _postEffects.clear();
    _customPasses.clear();
    _loading.clear();
    _errors.clear();
  }
}

class _ConfiguredRenderPass extends CustomRenderPass {
  _ConfiguredRenderPass(this.spec, this.shader) {
    enabled = spec.enabled;
  }

  final SceneCustomPassSpec spec;
  final scene_gpu.Shader shader;

  @override
  String get name => spec.id;

  @override
  RenderStage get stage => switch (spec.stage) {
    SceneCustomRenderStage.afterScene => RenderStage.afterScene,
    SceneCustomRenderStage.beforeToneMapping => RenderStage.beforeToneMapping,
    SceneCustomRenderStage.afterToneMapping => RenderStage.afterToneMapping,
    SceneCustomRenderStage.afterAntiAliasing => RenderStage.afterAntiAliasing,
  };

  @override
  Set<RenderInput> get inputs => {
    for (final input in spec.inputs)
      switch (input) {
        SceneCustomRenderInput.depth => RenderInput.depth,
        SceneCustomRenderInput.normals => RenderInput.normals,
        SceneCustomRenderInput.shadowMap => RenderInput.shadowMap,
      },
  };

  @override
  void execute(RenderPassContext context) {
    final textures = <String, scene_gpu.Texture>{};
    final uniforms = <String, ByteData>{
      for (final entry in spec.uniforms.entries)
        entry.key: ByteData.sublistView(Float32List.fromList(entry.value)),
    };
    if (spec.inputs.contains(SceneCustomRenderInput.depth) ||
        spec.inputs.contains(SceneCustomRenderInput.normals)) {
      final depth = context.sceneDepthLinear;
      if (depth != null) textures['scene_depth_linear'] = depth;
      uniforms['PostCameraInfo'] = context.cameraInfo;
    }
    if (spec.inputs.contains(SceneCustomRenderInput.shadowMap)) {
      final shadowMap = context.shadowMap;
      final shadowInfo = context.shadowInfo;
      if (shadowMap != null) textures['shadow_map'] = shadowMap;
      if (shadowInfo != null) uniforms['PostShadowInfo'] = shadowInfo;
    }
    if (spec.maskLayer case final mask?) {
      final color = spec.maskColor;
      textures[spec.maskSampler] = context.drawObjects(
        filter: NodeFilter.layers(mask),
        color: Vector4(
          color.isNotEmpty ? color[0] : 1,
          color.length > 1 ? color[1] : 1,
          color.length > 2 ? color[2] : 1,
          color.length > 3 ? color[3] : 1,
        ),
      );
    }
    context.applyShader(
      shader,
      textures: textures,
      uniforms: uniforms,
      frameInfo: spec.useFrameInfo,
    );
  }
}

class _FlutterSceneResourceBackend implements SceneResourceBackend {
  final Map<String, ResourceGroup> _groups = {};

  @override
  void createGroup(String name) {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    _groups.putIfAbsent(name, ResourceGroup.new);
  }

  @override
  bool hasGroup(String name) => _groups.containsKey(name);

  ResourceGroup _group(String name) =>
      _groups[name] ?? (throw StateError('Unknown resource group: $name'));

  @override
  Future<void> preload(
    String group,
    SceneGpuAssetKind kind,
    String asset,
  ) async {
    if (asset.trim().isEmpty) {
      throw ArgumentError.value(asset, 'asset', 'must not be empty');
    }
    final resources = _group(group);
    switch (kind) {
      case SceneGpuAssetKind.texture:
        await resources.track(
          loadTexture(asset),
          release: () async {
            await releaseTexture(asset);
          },
        );
      case SceneGpuAssetKind.scene:
        await resources.track(
          loadScene(asset),
          release: () async {
            await releaseScene(asset);
          },
        );
    }
  }

  @override
  Future<void> wait(String group) => _group(group).ready;

  @override
  SceneResourceGroupStatus status(String group) {
    final resources = _group(group);
    return SceneResourceGroupStatus(
      total: resources.total,
      completed: resources.completed,
      progress: resources.progress.value,
      isReady: resources.isReady,
      failures: resources.failures.map((error) => error.toString()).toList(),
    );
  }

  @override
  Future<bool> release(String group) async {
    final resources = _groups.remove(group);
    if (resources == null) return false;
    resources.dispose();
    return true;
  }

  @override
  SceneMemorySnapshot memoryReport() {
    final report = takeMemoryReport();
    return SceneMemorySnapshot(
      totalBytes: report.totalBytes,
      categories: [
        for (final category in report.categories)
          SceneMemoryCategory(
            name: category.name,
            bytes: category.bytes,
            count: category.count,
          ),
      ],
    );
  }

  @override
  Future<void> clearCaches() async {
    final groups = _groups.values.toList(growable: false);
    _groups.clear();
    for (final group in groups) {
      group.dispose();
    }
    clearTextureCache();
    clearSceneTemplateCache();
  }
}

class _FlutterSceneRenderDiagnosticsBackend
    implements SceneRenderDiagnosticsBackend {
  _FlutterSceneRenderDiagnosticsBackend(this.scene);

  final Scene scene;

  @override
  Future<SceneRenderGraphCapture> capture(
    SceneRenderGraphRequest request,
  ) async {
    Scene.debugAllowRenderGraphCapture = true;
    final result = await scene.captureRenderGraph(
      viewIndex: request.viewIndex,
      request: RenderGraphCaptureRequest(
        captureImages: request.captureImages,
        thumbnailMaxDim: request.thumbnailMaxDimension,
        fullResolution: request.fullResolution,
        onlyKeys: request.onlyKeys,
      ),
      timeout: request.timeout,
    );
    return SceneRenderGraphCapture(
      pixelWidth: result.pixelWidth,
      pixelHeight: result.pixelHeight,
      passes: [
        for (final pass in result.passes)
          SceneCapturedPass(
            name: pass.name,
            index: pass.indexInGraph,
            cpuMicroseconds: pass.cpuMicros,
            reads: List.of(pass.reads),
            writes: List.of(pass.writes),
          ),
      ],
      resources: [
        for (final resource in result.resources)
          SceneCapturedResource(
            key: resource.key,
            passIndex: resource.passIndex,
            debugName: resource.debugName,
            width: resource.width,
            height: resource.height,
            format: resource.format?.name,
            sampleCount: resource.sampleCount,
            storageMode: resource.storageMode?.name,
            isTexture: resource.isTexture,
            byteLength: resource.byteLength,
            shaderReadable: resource.shaderReadable,
            snapshotFailed: resource.snapshotFailed,
            hasSnapshot: resource.snapshot != null,
            hasThumbnail: resource.thumbnail != null,
          ),
      ],
    );
  }
}

class _FlutterScenePointerBackend implements ScenePointerBackend {
  _FlutterScenePointerBackend(this.adapter, this.scene);

  final FlutterSceneAdapter adapter;
  final Scene scene;
  final Map<int, ScenePointer> _pointers = {};

  ScenePointer _pointer(
    int id,
    int layerMask,
    int interactionMask,
    double maxDistance,
  ) {
    final pointer = _pointers.putIfAbsent(id, () => ScenePointer(scene));
    return pointer
      ..layerMask = 0xFFFFFFFF
      ..interactionMask = interactionMask
      ..where = (node) {
        final metadata = adapter._metadataFor(node);
        return metadata != null &&
            metadata.raycastable &&
            (metadata.layer & layerMask) != 0;
      }
      ..maxDistance = maxDistance;
  }

  @override
  ScenePickHit3d? pointAlong(
    int pointer,
    Vector3 origin,
    Vector3 direction, {
    int layerMask = 0xFFFFFFFF,
    int interactionMask = 0xFFFFFFFF,
    double maxDistance = double.infinity,
  }) {
    final scenePointer = _pointer(
      pointer,
      layerMask,
      interactionMask,
      maxDistance,
    );
    scenePointer.pointAlong(
      Ray.originDirection(origin, direction.normalized()),
    );
    final hit = scenePointer.hit;
    return hit == null ? null : adapter._portableHit(hit);
  }

  @override
  void press(int pointer) => _pointers[pointer]?.press();

  @override
  void release(int pointer) => _pointers[pointer]?.release();

  @override
  void cancel(int pointer) => _pointers[pointer]?.cancel();

  @override
  void scroll(int pointer, Vector2 delta) =>
      _pointers[pointer]?.scroll(ui.Offset(delta.x, delta.y));

  @override
  void remove(int pointer) {
    _pointers.remove(pointer)?.cancel();
  }
}

class _RetainedSemantics {
  _RetainedSemantics(this.entity, this.handler)
    : component = SemanticsComponent();

  final Entity entity;
  final SemanticsComponent component;
  SceneSemanticActionHandler? handler;

  void tap() => handler?.call(entity, SceneSemanticAction.tap);
  void longPress() => handler?.call(entity, SceneSemanticAction.longPress);
  void increase() => handler?.call(entity, SceneSemanticAction.increase);
  void decrease() => handler?.call(entity, SceneSemanticAction.decrease);
  void focusGained() => handler?.call(entity, SceneSemanticAction.focusGained);
  void focusLost() => handler?.call(entity, SceneSemanticAction.focusLost);

  void update(SceneSemantics3d spec, SceneSemanticActionHandler? nextHandler) {
    handler = nextHandler;
    component
      ..label = spec.label
      ..value = spec.value
      ..hint = spec.hint
      ..button = spec.button
      ..sortOrder = spec.sortOrder
      ..textDirection = switch (spec.textDirection) {
        SceneTextDirection.ambient => null,
        SceneTextDirection.leftToRight => TextDirection.ltr,
        SceneTextDirection.rightToLeft => TextDirection.rtl,
      }
      ..occlusionHiding = spec.occlusionHiding
      ..boundsOverride = spec.boundsMin == null
          ? null
          : Aabb3.minMax(spec.boundsMin!, spec.boundsMax!)
      ..onTap = spec.actions.contains(SceneSemanticAction.tap) ? tap : null
      ..onLongPress = spec.actions.contains(SceneSemanticAction.longPress)
          ? longPress
          : null
      ..onIncrease = spec.actions.contains(SceneSemanticAction.increase)
          ? increase
          : null
      ..onDecrease = spec.actions.contains(SceneSemanticAction.decrease)
          ? decrease
          : null
      ..onDidGainAccessibilityFocus =
          spec.actions.contains(SceneSemanticAction.focusGained)
          ? focusGained
          : null
      ..onDidLoseAccessibilityFocus =
          spec.actions.contains(SceneSemanticAction.focusLost)
          ? focusLost
          : null;
  }
}

class _MorphWeightsComponent extends Component {
  List<double>? _weights;

  set weights(List<double>? value) {
    _weights = value == null ? null : List<double>.from(value);
    if (isAttached && _weights != null) node.setMorphWeights(_weights!);
  }

  @override
  void onAttach() {
    final values = _weights;
    if (values != null) node.setMorphWeights(values);
  }
}

class _HighlightComponent extends Component {
  Vector4 _color = Vector4(0, 1, 1, 1);

  set color(Vector4 value) {
    _color = value;
    if (isAttached) node.highlightColor = _color;
  }

  @override
  void onAttach() => node.highlightColor = _color;

  @override
  void onDetach() {
    if (identical(node.highlightColor, _color)) node.highlightColor = null;
  }
}
