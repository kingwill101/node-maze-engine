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

enum ScenePointerPhase {
  hoverEntered,
  hoverExited,
  moved,
  pressed,
  released,
  cancelled,
  scrolled,
}

class ScenePointerEvent3d {
  ScenePointerEvent3d({
    required this.sequence,
    required this.pointer,
    required this.phase,
    this.hit,
    Vector2? scroll,
  }) : scroll = scroll ?? Vector2.zero();

  final int sequence;
  final int pointer;
  final ScenePointerPhase phase;
  final ScenePickHit3d? hit;
  final Vector2 scroll;
}

abstract interface class ScenePointerBackend {
  ScenePickHit3d? pointAlong(
    int pointer,
    Vector3 origin,
    Vector3 direction, {
    int layerMask,
    int interactionMask,
    double maxDistance,
  });

  void press(int pointer);
  void release(int pointer);
  void cancel(int pointer);
  void scroll(int pointer, Vector2 delta);
  void remove(int pointer);
}

/// Multi-pointer ECS owner with a bounded, monotonically sequenced event log.
class ScenePointerRuntime {
  ScenePointerRuntime(this.backend, {this.historyLimit = 512});

  final ScenePointerBackend backend;
  final int historyLimit;
  final Map<int, ScenePickHit3d?> _hits = {};
  final List<ScenePointerEvent3d> _history = [];
  int _sequence = 0;

  ScenePickHit3d? hit(int pointer) => _hits[pointer];

  List<ScenePointerEvent3d> eventsSince(int sequence) => _history
      .where((event) => event.sequence > sequence)
      .toList(growable: false);

  ScenePickHit3d? pointAlong(
    int pointer,
    Vector3 origin,
    Vector3 direction, {
    int layerMask = 0xFFFFFFFF,
    int interactionMask = 0xFFFFFFFF,
    double maxDistance = double.infinity,
  }) {
    final previous = _hits[pointer];
    final hit = backend.pointAlong(
      pointer,
      origin,
      direction,
      layerMask: layerMask,
      interactionMask: interactionMask,
      maxDistance: maxDistance,
    );
    if (previous?.entity != hit?.entity) {
      if (previous != null) {
        _emit(pointer, ScenePointerPhase.hoverExited, previous);
      }
      if (hit != null) _emit(pointer, ScenePointerPhase.hoverEntered, hit);
    }
    _hits[pointer] = hit;
    _emit(pointer, ScenePointerPhase.moved, hit);
    return hit;
  }

  void press(int pointer) {
    backend.press(pointer);
    _emit(pointer, ScenePointerPhase.pressed, _hits[pointer]);
  }

  void release(int pointer) {
    backend.release(pointer);
    _emit(pointer, ScenePointerPhase.released, _hits[pointer]);
  }

  void cancel(int pointer) {
    backend.cancel(pointer);
    _emit(pointer, ScenePointerPhase.cancelled, _hits[pointer]);
  }

  void scroll(int pointer, Vector2 delta) {
    backend.scroll(pointer, delta);
    _emit(pointer, ScenePointerPhase.scrolled, _hits[pointer], scroll: delta);
  }

  void remove(int pointer) {
    final previous = _hits.remove(pointer);
    backend.remove(pointer);
    if (previous != null) {
      _emit(pointer, ScenePointerPhase.hoverExited, previous);
    }
  }

  void _emit(
    int pointer,
    ScenePointerPhase phase,
    ScenePickHit3d? hit, {
    Vector2? scroll,
  }) {
    _history.add(
      ScenePointerEvent3d(
        sequence: ++_sequence,
        pointer: pointer,
        phase: phase,
        hit: hit,
        scroll: scroll ?? Vector2.zero(),
      ),
    );
    while (_history.length > historyLimit) {
      _history.removeAt(0);
    }
  }
}
