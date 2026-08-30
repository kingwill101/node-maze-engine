import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test('native marker bindings provide an empty reflected schema', () {
    final binding = ReflectedNativeMarker<_Marker>(
      name: 'marker',
      create: _Marker.new,
    );

    expect(binding.schema['allow_extra'], isFalse);
    expect(binding.encode(const _Marker()), isEmpty);
    expect(binding.decode(const {}), isA<_Marker>());
  });

  test('archive exclusion survives late registry attachment', () {
    final bindings = NativeComponentBindingRegistry();
    bindings.register(
      ReflectedNativeMarker<_Marker>(name: 'marker', create: _Marker.new),
      archive: false,
    );
    final archives = SceneArchiveCodecRegistry();

    bindings.attachArchiveRegistry(archives);

    expect(archives.byName('marker'), isNull);
  });

  test('native bindings normalize marker schemas and join scene archives', () {
    final engine = EngineContext();
    final binding = ReflectedNativeComponent<_Marker>(
      name: 'example.marker',
      encoder: (_) => const <String, Object?>{},
      decoder: (_) => const _Marker(),
    );

    engine.resources.get<NativeComponentBindingRegistry>().register(binding);

    expect(binding.schema['defaults'], isEmpty);
    expect(binding.schema['fields'], isEmpty);
    expect(binding.schema['allow_extra'], isTrue);
    expect(
      engine.resources.get<SceneArchiveCodecRegistry>().byName(
        'example.marker',
      ),
      same(binding),
    );
  });

  test('native component requirements are normalized and validated', () {
    final binding = ReflectedNativeComponent<_Marker>(
      name: 'dependent',
      schema: const {
        'requires': {
          'transform': true,
          'health': {'current': 10},
        },
      },
      encoder: (_) => const {},
      decoder: (_) => const _Marker(),
    );

    expect(binding.schema['requires'], {
      'transform': <String, Object?>{},
      'health': {'current': 10},
    });
    expect(
      () => ReflectedNativeComponent<_OtherMarker>(
        name: 'invalid',
        schema: const {
          'requires': {'transform': 1},
        },
        encoder: (_) => const {},
        decoder: (_) => const _OtherMarker(),
      ),
      throwsArgumentError,
    );
  });

  test('native binding names and Dart types are unique', () {
    final registry = NativeComponentBindingRegistry()
      ..register(
        ReflectedNativeComponent<_Marker>(
          name: 'example.marker',
          encoder: (_) => const {},
          decoder: (_) => const _Marker(),
        ),
      );

    expect(
      () => registry.register(
        ReflectedNativeComponent<_OtherMarker>(
          name: 'example.marker',
          encoder: (_) => const {},
          decoder: (_) => const _OtherMarker(),
        ),
      ),
      throwsStateError,
    );
    expect(
      () => registry.register(
        ReflectedNativeComponent<_Marker>(
          name: 'example.other',
          encoder: (_) => const {},
          decoder: (_) => const _Marker(),
        ),
      ),
      throwsStateError,
    );
  });
}

class _Marker {
  const _Marker();
}

class _OtherMarker {
  const _OtherMarker();
}
