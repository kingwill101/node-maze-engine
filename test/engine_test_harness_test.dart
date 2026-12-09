import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/core_plugins.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/system.dart';
import 'package:node/testing.dart';

final class Counter {
  Counter(this.value);
  int value;
}

final class _CountSystem implements EngineSystem {
  @override
  void update(EngineContext context, double deltaSeconds) {
    for (final (_, counter) in context.world.query<Counter>()) {
      counter.value++;
    }
  }
}

void main() {
  test('harness steps deterministic frames and explicit schedules', () {
    final app = GameApp(fixedDelta: .25)
      ..addSystem(ScheduleLabel.fixedUpdate, _CountSystem())
      ..addSystem(ScheduleLabel.update, _CountSystem());
    final harness = EngineTestHarness(app: app, frameDelta: .25);
    final entity = harness.spawn([Counter(0)]);

    harness.stepFrames(2);
    expect(harness.world.get<Counter>(entity).value, 4);
    expect(harness.frame, 2);
    harness.runSchedule(ScheduleLabel.update);
    expect(harness.world.get<Counter>(entity).value, 5);
  });

  test(
    'scripted input configures buttons and axes without platform events',
    () {
      final harness = EngineTestHarness();
      harness.scriptInput(press: ['jump'], axes: {'move_x': -.75});

      final buttons = harness.context.resources.get<ButtonInput<String>>();
      final axes = harness.context.resources.get<AxisInput<String>>();
      expect(buttons.pressed('jump'), isTrue);
      expect(buttons.justPressed('jump'), isTrue);
      expect(axes.value('move_x'), -.75);

      harness.scriptInput(release: ['jump'], clearAxes: ['move_x']);
      expect(buttons.justReleased('jump'), isTrue);
      expect(axes.value('move_x'), 0);
    },
  );

  test('checkpoints rewind mutable fixtures with a supplied cloner', () {
    final harness = EngineTestHarness();
    final entity = harness.spawn([Counter(2)]);
    harness.checkpoint(
      cloneComponent: (_, value) =>
          value is Counter ? Counter(value.value) : value,
    );
    harness.world.get<Counter>(entity).value = 99;
    harness.world.markChanged<Counter>(entity);
    harness.step();

    harness.rollbackTo(0);

    expect(harness.world.get<Counter>(entity).value, 2);
    expect(harness.frame, 0);
  });

  test('world signatures support stable structural assertions', () {
    final harness = EngineTestHarness();
    harness.spawn([Counter(1)]);
    final expected = harness.signature();
    harness.requireSignature(expected);

    harness.spawn();
    expect(() => harness.requireSignature(expected), throwsStateError);
  });

  test('Lua helper loads modules against the fixture world', () async {
    final harness = EngineTestHarness();
    final entity = harness.spawn();
    await harness.loadLua(
      '''
        local values = require("fixture.values")
        Relation.set("owns", ${entity.id}, ${entity.id}, values.payload)
        assert(Relation.get("owns", ${entity.id}, ${entity.id}).score == 7)
      ''',
      modules: {'fixture.values': 'return { payload = { score = 7 } }'},
    );

    expect(harness.world.relationCount, 1);
  });
}
