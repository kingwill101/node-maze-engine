enum ScenePostInsertion { beforeToneMapping, afterToneMapping }

enum SceneCustomRenderStage {
  afterScene,
  beforeToneMapping,
  afterToneMapping,
  afterAntiAliasing,
}

enum SceneCustomRenderInput { depth, normals, shadowMap }

class SceneShaderAsset {
  const SceneShaderAsset({
    required this.bundle,
    required this.entry,
    this.package,
  });

  final String bundle;
  final String entry;
  final String? package;
}

class ScenePostEffectSpec {
  const ScenePostEffectSpec({
    required this.id,
    required this.shader,
    this.insertion = ScenePostInsertion.beforeToneMapping,
    this.enabled = true,
    this.useFrameInfo = false,
    this.uniforms = const {},
  });

  final String id;
  final SceneShaderAsset shader;
  final ScenePostInsertion insertion;
  final bool enabled;
  final bool useFrameInfo;
  final Map<String, List<double>> uniforms;
}

class SceneCustomPassSpec {
  const SceneCustomPassSpec({
    required this.id,
    required this.shader,
    this.stage = SceneCustomRenderStage.afterScene,
    this.enabled = true,
    this.useFrameInfo = false,
    this.inputs = const {},
    this.uniforms = const {},
    this.maskLayer,
    this.maskSampler = 'object_mask',
    this.maskColor = const [1, 1, 1, 1],
  });

  final String id;
  final SceneShaderAsset shader;
  final SceneCustomRenderStage stage;
  final bool enabled;
  final bool useFrameInfo;
  final Set<SceneCustomRenderInput> inputs;
  final Map<String, List<double>> uniforms;
  final int? maskLayer;
  final String maskSampler;
  final List<double> maskColor;
}

class SceneCustomEffectsState {
  const SceneCustomEffectsState({
    required this.postEffects,
    required this.customPasses,
    required this.loading,
    required this.errors,
  });

  final List<String> postEffects;
  final List<String> customPasses;
  final List<String> loading;
  final Map<String, String> errors;
}

abstract interface class SceneCustomEffectsBackend {
  Future<void> setPostEffect(ScenePostEffectSpec spec);
  Future<void> setCustomPass(SceneCustomPassSpec spec);
  bool removePostEffect(String id);
  bool removeCustomPass(String id);
  void setEnabled(String id, bool enabled);
  SceneCustomEffectsState state();
  void clear();
}

/// Portable ECS resource for shader-bundle post effects and custom passes.
class SceneCustomEffects {
  SceneCustomEffects(this.backend);

  final SceneCustomEffectsBackend backend;

  Future<void> setPostEffect(ScenePostEffectSpec spec) =>
      backend.setPostEffect(spec);
  Future<void> setCustomPass(SceneCustomPassSpec spec) =>
      backend.setCustomPass(spec);
  bool removePostEffect(String id) => backend.removePostEffect(id);
  bool removeCustomPass(String id) => backend.removeCustomPass(id);
  void setEnabled(String id, bool enabled) => backend.setEnabled(id, enabled);
  SceneCustomEffectsState state() => backend.state();
  void clear() => backend.clear();
}
