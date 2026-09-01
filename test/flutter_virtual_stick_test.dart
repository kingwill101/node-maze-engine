import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  testWidgets('virtual stick normalizes pointer input and releases its axes', (
    tester,
  ) async {
    final app = createNodeApp(renderer: false);
    final axes = app.context.resources.get<AxisInput<String>>();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: FlutterVirtualStick(
            app: app,
            horizontalAxis: 'VirtualX',
            verticalAxis: 'VirtualY',
            size: 100,
            deadZone: .1,
          ),
        ),
      ),
    );

    final center = tester.getCenter(find.byType(FlutterVirtualStick));
    final gesture = await tester.startGesture(center);
    await gesture.moveTo(center + const Offset(50, 0));
    await tester.pump();
    expect(axes.value('VirtualX'), closeTo(1, 1e-6));
    expect(axes.value('VirtualY'), closeTo(0, 1e-6));

    await gesture.moveTo(center + const Offset(2, 2));
    await tester.pump();
    expect(axes.value('VirtualX'), 0);
    expect(axes.value('VirtualY'), 0);

    await gesture.moveTo(center + const Offset(40, 40));
    await gesture.up();
    await tester.pump();
    expect(axes.values, isEmpty);

    await app.dispose();
  });

  testWidgets('virtual stick rejects apps without the input plugin', (
    tester,
  ) async {
    final app = GameApp();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterVirtualStick(
          app: app,
          horizontalAxis: 'x',
          verticalAxis: 'y',
        ),
      ),
    );

    expect(tester.takeException(), isA<StateError>());
    await app.dispose();
  });
}
