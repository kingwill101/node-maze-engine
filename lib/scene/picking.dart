import 'package:vector_math/vector_math.dart';

import '../engine/entity.dart';

class ScenePickHit3d {
  const ScenePickHit3d({
    required this.entity,
    required this.point,
    required this.normal,
    required this.distance,
    required this.barycentrics,
    required this.triangleIndex,
    required this.primitiveIndex,
    this.uv,
  });

  final Entity entity;
  final Vector3 point;
  final Vector3 normal;
  final double distance;
  final Vector2? uv;
  final Vector3 barycentrics;
  final int triangleIndex;
  final int primitiveIndex;
}

typedef ScenePickCallback = ScenePickHit3d? Function(
  Vector3 origin,
  Vector3 direction, {
  double maxDistance,
  int layerMask,
  bool includeInvisible,
});

/// Host-provided render-geometry picking service available to ECS and Lua.
class ScenePickingRuntime {
  const ScenePickingRuntime(this._pick);

  final ScenePickCallback _pick;

  ScenePickHit3d? raycast(
    Vector3 origin,
    Vector3 direction, {
    double maxDistance = double.infinity,
    int layerMask = 0xFFFFFFFF,
    bool includeInvisible = false,
  }) => _pick(
    origin,
    direction,
    maxDistance: maxDistance,
    layerMask: layerMask,
    includeInvisible: includeInvisible,
  );
}
