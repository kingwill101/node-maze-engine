import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('pointer runtime emits hover, capture, scroll, and removal phases', () {
    final backend = _PointerBackend();
    final runtime = ScenePointerRuntime(backend);

    runtime.pointAlong(7, Vector3.zero(), Vector3(0, 0, 1));
    runtime.press(7);
    runtime.scroll(7, Vector2(0, 12));
    runtime.release(7);
    runtime.remove(7);

    expect(runtime.eventsSince(0).map((event) => event.phase), [
      ScenePointerPhase.hoverEntered,
      ScenePointerPhase.moved,
      ScenePointerPhase.pressed,
      ScenePointerPhase.scrolled,
      ScenePointerPhase.released,
      ScenePointerPhase.hoverExited,
    ]);
    expect(backend.commands, ['press:7', 'scroll:7', 'release:7', 'remove:7']);
  });
}

class _PointerBackend implements ScenePointerBackend {
  final List<String> commands = [];

  @override
  ScenePickHit3d? pointAlong(
    int pointer,
    Vector3 origin,
    Vector3 direction, {
    int layerMask = 0xFFFFFFFF,
    int interactionMask = 0xFFFFFFFF,
    double maxDistance = double.infinity,
  }) => ScenePickHit3d(
    entity: const Entity(42),
    point: Vector3(0, 0, 1),
    normal: Vector3(0, 0, -1),
    distance: 1,
    barycentrics: Vector3(1, 0, 0),
    triangleIndex: 0,
    primitiveIndex: 0,
  );

  @override
  void press(int pointer) => commands.add('press:$pointer');
  @override
  void release(int pointer) => commands.add('release:$pointer');
  @override
  void cancel(int pointer) => commands.add('cancel:$pointer');
  @override
  void scroll(int pointer, Vector2 delta) => commands.add('scroll:$pointer');
  @override
  void remove(int pointer) => commands.add('remove:$pointer');
}
