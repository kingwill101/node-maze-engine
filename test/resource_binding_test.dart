import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/resource_binding.dart';

void main() {
  test('native resource registry rejects name and type collisions', () {
    final registry = NativeResourceBindingRegistry();
    final first = ReflectedNativeResource<_Settings>(
      name: 'settings',
      encoder: (value) => {'volume': value.volume},
      decoder: (value) => _Settings(1),
    );
    registry.register(first);

    expect(() => registry.register(first), returnsNormally);
    expect(
      () => registry.register(
        ReflectedNativeResource<_OtherSettings>(
          name: 'settings',
          encoder: (_) => const {},
          decoder: (_) => const _OtherSettings(),
        ),
      ),
      throwsStateError,
    );
    expect(
      () => registry.register(
        ReflectedNativeResource<_Settings>(
          name: 'other_settings',
          encoder: (value) => {'volume': value.volume},
          decoder: (_) => _Settings(1),
        ),
      ),
      throwsStateError,
    );
  });
}

class _Settings {
  _Settings(this.volume);
  final double volume;
}

class _OtherSettings {
  const _OtherSettings();
}
