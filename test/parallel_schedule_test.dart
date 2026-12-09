import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test('worker systems execute in an isolate and merge on the world', () async {
    final context = EngineContext()..resources.insert(_Results());
    final schedule = EngineSchedule()
      ..add(
        SystemConfig(
          system: const _IsolateSystem(),
          label: 'worker',
          access: const SystemAccess(resourceWrites: {'results'}),
        ),
      );

    await schedule.runParallel(context, 1 / 60);

    final result = context.resources.get<_Results>().values.single;
    expect(result.$1, 42);
    if (supportsTaskIsolates) {
      expect(result.$2, isNot(Isolate.current.hashCode));
    }
  });

  test(
    'independent worker phases overlap and apply in schedule order',
    () async {
      final gate = _WorkerGate(2);
      final context = EngineContext()..resources.insert(_Results());
      final schedule = EngineSchedule()
        ..add(
          SystemConfig(
            system: _GatedSystem('first', gate),
            label: 'first',
            access: const SystemAccess(resourceWrites: {'first_result'}),
          ),
        )
        ..add(
          SystemConfig(
            system: _GatedSystem('second', gate),
            label: 'second',
            access: const SystemAccess(resourceWrites: {'second_result'}),
          ),
        );

      await schedule.runParallel(context, 1 / 60);

      expect(gate.peak, 2);
      expect(context.resources.get<_Results>().labels, <String>[
        'first',
        'second',
      ]);
    },
  );

  test(
    'conflicting systems use separate batches and observe prior apply',
    () async {
      final context = EngineContext()..resources.insert(_Counter(2));
      final schedule = EngineSchedule()
        ..add(
          SystemConfig(
            system: const _CounterSystem(multiplier: 3),
            label: 'triple',
            access: const SystemAccess(resourceWrites: {'counter'}),
          ),
        )
        ..add(
          SystemConfig(
            system: const _CounterSystem(multiplier: 5),
            label: 'quintuple',
            after: const {'triple'},
            access: const SystemAccess(resourceWrites: {'counter'}),
          ),
        );

      await schedule.runParallel(context, 1 / 60);

      expect(context.resources.get<_Counter>().value, 30);
    },
  );

  test('continue error policy lets remaining worker results apply', () async {
    final context = EngineContext()..resources.insert(_Results());
    final schedule = EngineSchedule()
      ..add(
        SystemConfig(
          system: const _FailingSystem(),
          label: 'failure',
          access: const SystemAccess(resourceWrites: {'failed_result'}),
          onError: (_) => SystemErrorDirective.continueSchedule,
        ),
      )
      ..add(
        SystemConfig(
          system: const _ValueSystem('survivor'),
          label: 'survivor',
          access: const SystemAccess(resourceWrites: {'good_result'}),
        ),
      );

    await schedule.runParallel(context, 1 / 60);

    expect(context.resources.get<_Results>().labels, ['survivor']);
    final diagnostics = schedule.diagnostics();
    expect(
      diagnostics.systems
          .singleWhere((entry) => entry.name == 'failure')
          .failures,
      1,
    );
    expect(
      diagnostics.systems.singleWhere((entry) => entry.name == 'survivor').runs,
      1,
    );
  });

  test('GameApp updateParallel drives frame and fixed schedules', () async {
    final app = GameApp(fixedDelta: 0.01)
      ..insertResource(_Results())
      ..addSystem(
        ScheduleLabel.update,
        const _ValueSystem('frame'),
        access: const SystemAccess(resourceWrites: {'frame_result'}),
      )
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const _ValueSystem('fixed'),
        access: const SystemAccess(resourceWrites: {'fixed_result'}),
      );

    await app.updateParallel(0.025);

    expect(app.context.resources.get<_Results>().labels, [
      'fixed',
      'fixed',
      'frame',
    ]);
    await app.dispose();
  });

  test('synchronous execution rejects worker-only systems', () {
    final context = EngineContext()..resources.insert(_Results());
    final schedule = EngineSchedule()
      ..add(SystemConfig(system: const _ValueSystem('worker')));

    expect(
      () => schedule.run(context, 1 / 60),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('runParallel/updateParallel'),
        ),
      ),
    );
  });
}

final class _Results {
  final List<(int, int)> values = [];
  final List<String> labels = [];
}

final class _Counter {
  _Counter(this.value);
  int value;
}

final class _IsolateSystem extends ParallelEngineSystem {
  const _IsolateSystem();

  @override
  int prepare(EngineContext context, double deltaSeconds) => 21;

  @override
  (int, int) execute(Object? input) =>
      ((input as int) * 2, Isolate.current.hashCode);

  @override
  void apply(EngineContext context, Object? output) {
    context.resources.get<_Results>().values.add(output as (int, int));
  }
}

final class _WorkerGate {
  _WorkerGate(this.target);

  final int target;
  final Completer<void> _release = Completer<void>();
  int active = 0;
  int peak = 0;

  Future<void> enter() async {
    active++;
    if (active > peak) peak = active;
    if (active == target) _release.complete();
    await _release.future;
    active--;
  }
}

final class _GatedSystem extends ParallelEngineSystem {
  const _GatedSystem(this.label, this.gate);

  final String label;
  final _WorkerGate gate;

  @override
  bool get useIsolate => false;

  @override
  String prepare(EngineContext context, double deltaSeconds) => label;

  @override
  Future<String> execute(Object? input) async {
    await gate.enter();
    return input! as String;
  }

  @override
  void apply(EngineContext context, Object? output) {
    context.resources.get<_Results>().labels.add(output! as String);
  }
}

final class _CounterSystem extends ParallelEngineSystem {
  const _CounterSystem({required this.multiplier});

  final int multiplier;

  @override
  int prepare(EngineContext context, double deltaSeconds) =>
      context.resources.get<_Counter>().value;

  @override
  int execute(Object? input) => (input! as int) * multiplier;

  @override
  void apply(EngineContext context, Object? output) {
    context.resources.get<_Counter>().value = output! as int;
  }
}

final class _FailingSystem extends ParallelEngineSystem {
  const _FailingSystem();

  @override
  Object? prepare(EngineContext context, double deltaSeconds) => null;

  @override
  Object? execute(Object? input) => throw StateError('worker failed');

  @override
  void apply(EngineContext context, Object? output) {}
}

final class _ValueSystem extends ParallelEngineSystem {
  const _ValueSystem(this.value);

  final String value;

  @override
  String prepare(EngineContext context, double deltaSeconds) => value;

  @override
  String execute(Object? input) => input! as String;

  @override
  void apply(EngineContext context, Object? output) {
    context.resources.get<_Results>().labels.add(output! as String);
  }
}
