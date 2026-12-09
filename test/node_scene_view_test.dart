import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_scene/scene.dart';
import 'package:node/node_engine.dart';

void main() {
  testWidgets(
    'queued scene ticks ignore an app disposed before unmount',
    (tester) async {
      final app = createNodeApp()..start();
      var ticks = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Offstage(
            child: NodeSceneView(
              app: app,
              autoTick: false,
              onTick: (_, _) => ticks++,
            ),
          ),
        ),
      );
      final tick = tester
          .widget<SceneView>(find.byType(SceneView, skipOffstage: false))
          .onTick!;
      tick(Duration.zero, 0);
      expect(ticks, 1);
      await app.dispose();
      tick(const Duration(milliseconds: 16), .016);
      expect(ticks, 1);
      await tester.pump();
      expect(find.byType(SceneView, skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      tick(const Duration(milliseconds: 32), .016);
      expect(tester.takeException(), isNull);
    },
    skip: !kIsWeb,
  ); // The native widget runner cannot create a Flutter GPU scene.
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
