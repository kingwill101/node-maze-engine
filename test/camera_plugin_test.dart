import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('fly controller consumes local movement intent', () async {
    final app = GameApp()..addPlugin(const SceneCameraControllerPlugin());
    final camera = app.context.world.create([
      LocalTransform(),
      SceneCameraController3d(
        kind: SceneCameraControllerKind.fly,
        moveSpeed: 5,
        pitch: 0,
      )..moveIntent.z = 1,
    ]);

    app.update(.1);

    final transform = app.context.world.get<LocalTransform>(camera);
    expect(transform.translation.z, closeTo(-.5, 1e-6));
    expect(
      app.context.world.get<SceneCameraController3d>(camera).moveIntent,
      Vector3.zero(),
    );
    await app.dispose();
  });

  test(
    'follow controller tracks an ECS target with immediate smoothing',
    () async {
      final app = GameApp()..addPlugin(const SceneCameraControllerPlugin());
      final target = app.context.world.create([
        LocalTransform(translation: Vector3(4, 1, 2)),
      ]);
      final camera = app.context.world.create([
        LocalTransform(),
        SceneCameraController3d(
          kind: SceneCameraControllerKind.follow,
          targetEntity: target,
          distance: 6,
          pitch: 0,
          smoothing: 0,
        ),
      ]);

      app.update(1 / 60);
      expect(
        app.context.world.get<LocalTransform>(camera).translation,
        closeToVector(Vector3(4, 1, -4)),
      );

      app.context.world.get<LocalTransform>(target).translation.x = 8;
      app.update(1 / 60);
      expect(app.context.world.get<LocalTransform>(camera).translation.x, 8);
      await app.dispose();
    },
  );
}

Matcher closeToVector(Vector3 expected) => predicate<Vector3>(
  (actual) => (actual - expected).length < 1e-6,
  'is within 1e-6 of $expected',
);
