import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

final class _Position {
  _Position(this.x);
  double x;
}

final class _Velocity {
  const _Velocity(this.x);
  final double x;
}

final class _Frozen {
  const _Frozen();
}

final class _Speed {
  const _Speed(this.scale);
  final double scale;
}

final class _Pulse {
  const _Pulse(this.amount);
  final double amount;
}

void main() {
  test('typed query and resource params drive a system without casts', () {
    final app = GameApp(maxFrameDelta: .5)..insertResource(const _Speed(2));
    final moving = app.context.world.create([_Position(1), _Velocity(3)]);
    app.context.world.create([_Position(20), _Velocity(5), const _Frozen()]);

    app.addParameterizedSystem(
      ScheduleLabel.update,
      System3(
        Query2Param<_Position, _Velocity>(
          writeFirst: true,
          filter: QueryFilter(none: [_Frozen]),
        ),
        const ResParam<_Speed>(),
        const DeltaParam(),
        (
          Query2<_Position, _Velocity> movers,
          Res<_Speed> speed,
          DeltaSeconds delta,
        ) {
          for (final row in movers) {
            row.first.x += row.second.x * speed.value.scale * delta.value;
          }
        },
      ),
    );

    app.update(.5);

    expect(app.context.world.get<_Position>(moving).x, 4);
    expect(
      app.context.world.wasComponentKeyChangedSince(moving, _Position, 0),
      isTrue,
    );
  });

  test('event, local, and commands params retain registration-local state', () {
    final app = GameApp();
    app.addParameterizedSystem(
      ScheduleLabel.update,
      System3(
        EventReaderParam<_Pulse>(),
        LocalParam<int>(() => 40),
        const CommandsParam(),
        (Events<_Pulse> pulses, Local<int> base, Commands commands) {
          for (final pulse in pulses) {
            commands.spawn([_Position(base.value + pulse.amount)]);
            base.value++;
          }
        },
      ),
    );

    app.context.events.emit(const _Pulse(2));
    app.update(0);
    app.context.events.emit(const _Pulse(2));
    app.update(0);

    final positions = app.context.world.query<_Position>().toList();
    expect(positions.map((entry) => entry.$2.x), [42, 43]);
  });

  test('parameter access automatically participates in ambiguity checks', () {
    final app = GameApp();
    for (final label in ['first', 'second']) {
      app.addParameterizedSystem(
        ScheduleLabel.update,
        System1(Query1Param<_Position>(write: true), (Query1<_Position> _) {}),
        label: label,
      );
    }

    final ambiguities = app.schedules.get(ScheduleLabel.update).ambiguities();
    expect(ambiguities, hasLength(1));
    expect(ambiguities.single.reason, contains('_Position'));
  });
}
