import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

class _Damage {
  const _Damage(this.amount);

  final int amount;
}

class _Sound {
  const _Sound(this.name);

  final String name;
}

void main() {
  test('typed event readers consume streams independently', () {
    final events = EventBus();
    final first = EventReader<_Damage>();
    final second = EventReader<_Damage>();

    events.emit(const _Damage(2));
    events.emit(const _Sound('impact'));
    events.emit(const _Damage(5));

    expect(events.read(first).map((event) => event.amount), [2, 5]);
    expect(events.read(first), isEmpty);
    expect(events.read(second).map((event) => event.amount), [2, 5]);
    events.emit(const _Damage(8));
    expect(events.read(first).single.amount, 8);
    expect(events.read(second).single.amount, 8);
  });

  test('bounded streams report events missed by a slow reader', () {
    final events = EventBus(maxRetainedPerType: 2);
    final reader = EventReader<_Damage>();

    for (var amount = 1; amount <= 5; amount++) {
      events.emit(_Damage(amount));
    }

    expect(events.retainedCount<_Damage>(), 2);
    expect(events.read(reader).map((event) => event.amount), [4, 5]);
    expect(reader.missedEvents, 3);
  });

  test('immediate listeners and buffered readers observe the same events', () {
    final events = EventBus();
    final observed = <int>[];
    final reader = EventReader<_Damage>();
    events.on<_Damage>((event) => observed.add(event.amount));

    events.emit(const _Damage(3));

    expect(observed, [3]);
    expect(events.read(reader).single.amount, 3);
  });

  test('reflected listeners cancel and readers retain independent cursors', () {
    final events = EventBus(maxRetainedPerType: 2);
    final observed = <int>[];
    final subscription = events.onType(
      _Damage,
      (event) => observed.add((event as _Damage).amount),
    );
    final first = TypeErasedEventReader();
    final second = TypeErasedEventReader();

    for (var amount = 1; amount <= 3; amount++) {
      events.emitType(_Damage, _Damage(amount));
    }
    expect(observed, [1, 2, 3]);
    expect(events.retainedCountType(_Damage), 2);
    expect(
      events.readType(_Damage, first).map((event) => (event as _Damage).amount),
      [2, 3],
    );
    expect(first.missedEvents, 1);
    expect(
      events
          .readType(_Damage, second)
          .map((event) => (event as _Damage).amount),
      [2, 3],
    );

    subscription.cancel();
    subscription.cancel();
    expect(subscription.isActive, isFalse);
    events.emit(const _Damage(4));
    expect(observed, [1, 2, 3]);
    expect(events.readType(_Damage, first).single, isA<_Damage>());
    expect(events.readType(_Damage, second).single, isA<_Damage>());
  });

  test('type-erased streams retain global cross-type send order', () {
    final events = EventBus();
    events.emit(const _Damage(1));
    events.emit(const _Sound('middle'));
    events.emit(const _Damage(2));

    final damage = events.readSinceType(_Damage, 0);
    final sound = events.readSinceType(_Sound, 0);

    expect(damage.records.map((record) => record.order), [1, 3]);
    expect(sound.records.single.order, 2);
  });
}
