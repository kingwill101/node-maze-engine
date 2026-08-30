import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test('typed resources expose independent lifecycle cursors', () {
    final resources = Resources();
    final first = ResourceChangeCursor<_Settings>();
    final second = ResourceChangeCursor<_Settings>();

    resources.insert(_Settings(1));
    final inserted = resources.readChanges(first);
    expect(inserted.added, isTrue);
    expect(inserted.changed, isTrue);
    expect(resources.readChanges(second).added, isTrue);

    resources.getMut<_Settings>().difficulty = 2;
    final changed = resources.readChanges(first);
    expect(changed.added, isFalse);
    expect(changed.changed, isTrue);
    expect(changed.value?.difficulty, 2);
    expect(resources.readChanges(second).changed, isTrue);

    resources.remove<_Settings>();
    final removed = resources.readChanges(first);
    expect(removed.removed, isTrue);
    expect(removed.value, isNull);
    expect(resources.readChanges(first).removed, isFalse);
  });

  test('system-set conditions are evaluated once per schedule run', () {
    final context = EngineContext();
    var conditionCalls = 0;
    var systemCalls = 0;
    final schedule = EngineSchedule()
      ..configureSet(
        SystemSetConfig(
          name: 'active',
          runIf: (_) {
            conditionCalls++;
            return true;
          },
        ),
      )
      ..add(
        SystemConfig(
          system: _CallbackSystem(() => systemCalls++),
          inSets: const {'active'},
        ),
      )
      ..add(
        SystemConfig(
          system: _CallbackSystem(() => systemCalls++),
          inSets: const {'active'},
        ),
      );

    schedule.run(context, 1 / 60);
    expect(conditionCalls, 1);
    expect(systemCalls, 2);
  });

  test('resource run conditions retain private cursors', () {
    final context = EngineContext();
    final schedule = EngineSchedule();
    var runs = 0;
    schedule.add(
      SystemConfig(
        system: _CallbackSystem(() => runs++),
        runIf: resourceChanged<_Settings>(),
      ),
    );

    context.resources.insert(_Settings(1));
    schedule.run(context, 0);
    schedule.run(context, 0);
    expect(runs, 1);

    context.resources.getMut<_Settings>().difficulty = 3;
    schedule.run(context, 0);
    expect(runs, 2);
  });
}

class _Settings {
  _Settings(this.difficulty);
  int difficulty;
}

class _CallbackSystem implements EngineSystem {
  const _CallbackSystem(this.callback);
  final void Function() callback;

  @override
  void update(EngineContext context, double deltaSeconds) => callback();
}
