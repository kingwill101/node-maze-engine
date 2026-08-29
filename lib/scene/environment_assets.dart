enum SceneEnvironmentAssetKind { auto, equirectangular, ktx2 }

enum SceneEnvironmentAssetState { notLoaded, loading, loaded, failed }

class SceneEnvironmentAssetRequest {
  const SceneEnvironmentAssetRequest({
    required this.asset,
    this.kind = SceneEnvironmentAssetKind.auto,
    this.maxWidth = 4096,
    this.diffuseSphericalHarmonicsAsset,
  });

  final String asset;
  final SceneEnvironmentAssetKind kind;
  final int maxWidth;
  final String? diffuseSphericalHarmonicsAsset;
}

abstract interface class SceneEnvironmentAssetBackend {
  Future<void> load(SceneEnvironmentAssetRequest request);
  SceneEnvironmentAssetState state(SceneEnvironmentAssetRequest request);
  Object? error(SceneEnvironmentAssetRequest request);
}

/// Portable resource for preloading and inspecting HDR environment assets.
class SceneEnvironmentAssets {
  SceneEnvironmentAssets(this.backend);

  final SceneEnvironmentAssetBackend backend;

  Future<void> load(SceneEnvironmentAssetRequest request) =>
      backend.load(request);

  SceneEnvironmentAssetState state(SceneEnvironmentAssetRequest request) =>
      backend.state(request);

  Object? error(SceneEnvironmentAssetRequest request) => backend.error(request);
}
