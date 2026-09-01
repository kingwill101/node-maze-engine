import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  testWidgets('camera input targets the active ECS camera', (tester) async {
    final app = GameApp();
    final controller = SceneCameraController3d();
    app.context.world.create([
      LocalTransform(),
      SceneCamera3d(active: true),
      controller,
    ]);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterCameraInput(
          app: app,
          child: const SizedBox(width: 300, height: 200),
        ),
      ),
    );

    final look = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryMouseButton,
    );
    await look.down(const Offset(100, 100));
    await look.moveBy(const Offset(20, 10));
    await look.up();

    expect(controller.lookIntent.x, closeTo(.1, 1e-7));
    expect(controller.lookIntent.y, closeTo(.05, 1e-7));

    final pan = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await pan.down(const Offset(100, 100));
    await pan.moveBy(const Offset(20, 10));
    await pan.up();

    expect(controller.panIntent.x, closeTo(-.03, 1e-7));
    expect(controller.panIntent.y, closeTo(.015, 1e-7));

    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(100, 100),
        scrollDelta: Offset(0, 100),
      ),
    );
    expect(controller.dollyIntent, closeTo(-.15, 1e-7));
    await app.dispose();
  });

  testWidgets('camera input can target a non-active controller explicitly', (
    tester,
  ) async {
    final app = GameApp();
    final active = SceneCameraController3d();
    app.context.world.create([SceneCamera3d(active: true), active]);
    final selected = SceneCameraController3d();
    final selectedEntity = app.context.world.create([selected]);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterCameraInput(
          app: app,
          controllerEntity: selectedEntity,
          invertLookY: true,
          child: const SizedBox(width: 300, height: 200),
        ),
      ),
    );

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryMouseButton,
    );
    await gesture.down(const Offset(100, 100));
    await gesture.moveBy(const Offset(0, 20));
    await gesture.up();

    expect(selected.lookIntent.y, closeTo(-.1, 1e-7));
    expect(active.lookIntent.length2, 0);
    await app.dispose();
  });
}
