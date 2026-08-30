import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/event_binding.dart';

void main() {
  test('native event registry rejects name and type collisions', () {
    final registry = NativeEventBindingRegistry();
    final first = ReflectedNativeEvent<_Damage>(
      name: 'damage',
      encoder: (event) =>
          ReflectedEventValue(payload: {'amount': event.amount}),
      decoder: (payload, source) => _Damage(1),
    );
    registry.register(first);

    expect(() => registry.register(first), returnsNormally);
    expect(
      () => registry.register(
        ReflectedNativeEvent<_Heal>(
          name: 'damage',
          encoder: (_) => const ReflectedEventValue(),
          decoder: (_, _) => const _Heal(),
        ),
      ),
      throwsStateError,
    );
  });
}

class _Damage {
  const _Damage(this.amount);
  final int amount;
}

class _Heal {
  const _Heal();
}
