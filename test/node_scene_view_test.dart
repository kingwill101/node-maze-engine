import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  testWidgets('scene host reports a missing render extraction sub-app', (
    tester,
  ) async {
    final app = GameApp();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: NodeSceneView(app: app, autoTick: false),
      ),
    );

    expect(tester.takeException(), isA<StateError>());
    await app.dispose();
  });
}
