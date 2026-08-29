/// Backend-neutral request for one Flutter Scene render-graph capture.
class SceneRenderGraphRequest {
  const SceneRenderGraphRequest({
    this.viewIndex = 0,
    this.captureImages = false,
    this.thumbnailMaxDimension = 256,
    this.fullResolution = false,
    this.onlyKeys,
    this.timeout = const Duration(seconds: 5),
  });

  final int viewIndex;
  final bool captureImages;
  final int? thumbnailMaxDimension;
  final bool fullResolution;
  final Set<String>? onlyKeys;
  final Duration timeout;
}

class SceneCapturedPass {
  const SceneCapturedPass({
    required this.name,
    required this.index,
    required this.cpuMicroseconds,
    required this.reads,
    required this.writes,
  });

  final String name;
  final int index;
  final int cpuMicroseconds;
  final List<String> reads;
  final List<String> writes;
}

class SceneCapturedResource {
  const SceneCapturedResource({
    required this.key,
    required this.passIndex,
    required this.width,
    required this.height,
    required this.sampleCount,
    required this.isTexture,
    required this.shaderReadable,
    required this.snapshotFailed,
    required this.hasSnapshot,
    required this.hasThumbnail,
    this.debugName,
    this.format,
    this.storageMode,
    this.byteLength,
  });

  final String key;
  final int passIndex;
  final String? debugName;
  final int width;
  final int height;
  final String? format;
  final int sampleCount;
  final String? storageMode;
  final bool isTexture;
  final int? byteLength;
  final bool shaderReadable;
  final bool snapshotFailed;
  final bool hasSnapshot;
  final bool hasThumbnail;
}

class SceneRenderGraphCapture {
  const SceneRenderGraphCapture({
    required this.pixelWidth,
    required this.pixelHeight,
    required this.passes,
    required this.resources,
  });

  final int pixelWidth;
  final int pixelHeight;
  final List<SceneCapturedPass> passes;
  final List<SceneCapturedResource> resources;

  int get totalCpuMicroseconds =>
      passes.fold(0, (total, pass) => total + pass.cpuMicroseconds);
}

abstract interface class SceneRenderDiagnosticsBackend {
  Future<SceneRenderGraphCapture> capture(SceneRenderGraphRequest request);
}

/// Engine resource used by scripts, editors, and debug tooling.
class SceneRenderDiagnostics {
  SceneRenderDiagnostics(this.backend);

  final SceneRenderDiagnosticsBackend backend;
  SceneRenderGraphCapture? latest;
  int revision = 0;
  bool capturing = false;
  Object? lastError;
  int _captureGeneration = 0;

  Future<SceneRenderGraphCapture> capture(
    SceneRenderGraphRequest request,
  ) async {
    final generation = ++_captureGeneration;
    capturing = true;
    lastError = null;
    try {
      final result = await backend.capture(request);
      if (generation == _captureGeneration) {
        latest = result;
        revision++;
      }
      return result;
    } catch (error) {
      if (generation == _captureGeneration) lastError = error;
      rethrow;
    } finally {
      if (generation == _captureGeneration) capturing = false;
    }
  }
}
