enum SceneGpuAssetKind { texture, scene }

class SceneResourceGroupStatus {
  const SceneResourceGroupStatus({
    required this.total,
    required this.completed,
    required this.progress,
    required this.isReady,
    required this.failures,
  });

  final int total;
  final int completed;
  final double progress;
  final bool isReady;
  final List<String> failures;
}

class SceneMemoryCategory {
  const SceneMemoryCategory({
    required this.name,
    required this.bytes,
    required this.count,
  });

  final String name;
  final int? bytes;
  final int count;
}

class SceneMemorySnapshot {
  const SceneMemorySnapshot({
    required this.totalBytes,
    required this.categories,
  });

  final int totalBytes;
  final List<SceneMemoryCategory> categories;
}

abstract interface class SceneResourceBackend {
  void createGroup(String name);
  bool hasGroup(String name);
  Future<void> preload(String group, SceneGpuAssetKind kind, String asset);
  Future<void> wait(String group);
  SceneResourceGroupStatus status(String group);
  Future<bool> release(String group);
  SceneMemorySnapshot memoryReport();
  Future<void> clearCaches();
}

/// Portable ECS resource for deterministic Flutter Scene asset ownership.
class SceneResources {
  SceneResources(this.backend);

  final SceneResourceBackend backend;

  void createGroup(String name) => backend.createGroup(name);
  bool hasGroup(String name) => backend.hasGroup(name);
  Future<void> preload(String group, SceneGpuAssetKind kind, String asset) =>
      backend.preload(group, kind, asset);
  Future<void> wait(String group) => backend.wait(group);
  SceneResourceGroupStatus status(String group) => backend.status(group);
  Future<bool> release(String group) => backend.release(group);
  SceneMemorySnapshot memoryReport() => backend.memoryReport();
  Future<void> clearCaches() => backend.clearCaches();
}
