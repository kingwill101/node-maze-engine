import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  testWidgets(
    'keyboard bridge feeds physical keys and releases on focus loss',
    (tester) async {
      final app = createNodeApp(renderer: false);
      final buttons = app.context.resources.get<ButtonInput<String>>();

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: FlutterKeyboardInput(app: app, child: const SizedBox()),
        ),
      );
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      expect(buttons.pressed('KeyA'), isTrue);
      expect(buttons.justPressed('KeyA'), isTrue);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      expect(buttons.pressed('KeyA'), isFalse);
      expect(buttons.justReleased('KeyA'), isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      expect(buttons.pressed('ArrowLeft'), isTrue);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(buttons.pressedValues, isEmpty);

      await app.dispose();
    },
  );

  testWidgets('keyboard bridge reports a missing input plugin at mount', (
    tester,
  ) async {
    final app = GameApp();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterKeyboardInput(app: app, child: const SizedBox()),
      ),
    );

    expect(tester.takeException(), isA<StateError>());
    await app.dispose();
  });
}
