import 'scene_archive.dart';

typedef NativeComponentEncoder<T extends Object> = Object? Function(T value);
typedef NativeComponentDecoder<T extends Object> = T Function(Object? value);

/// Type-erased Lua/editor reflection contract for a native ECS component.
abstract interface class NativeComponentBinding {
  String get name;
  Type get componentType;
  Map<String, Object?> get schema;
  Object? encode(Object component);
  Object decode(Object? value);
}

/// Typed convenience binding installed by an engine plugin.
class ReflectedNativeComponent<T extends Object>
    implements NativeComponentBinding, SceneArchiveComponentCodec {
  ReflectedNativeComponent({
    required this.name,
    required this.encoder,
    required this.decoder,
    Map<String, Object?> schema = const {},
  }) : schema = _normalizeSchema(schema);

  @override
  final String name;
  final NativeComponentEncoder<T> encoder;
  final NativeComponentDecoder<T> decoder;

  @override
  final Map<String, Object?> schema;

  @override
  Type get componentType => T;

  @override
  Object? encode(Object component) => encoder(component as T);

  @override
  T decode(Object? value) => decoder(value);
}

/// Reflection binding for a native marker/tag component with no fields.
///
/// Marker bindings let plugins expose hot-path Dart tags to Lua without
/// repeating empty schema and serialization boilerplate.
class ReflectedNativeMarker<T extends Object>
    extends ReflectedNativeComponent<T> {
  ReflectedNativeMarker({required super.name, required T Function() create})
    : super(
        schema: const {
          'defaults': <String, Object?>{},
          'fields': <String, Object?>{},
          'allow_extra': false,
        },
        encoder: (_) => const <String, Object?>{},
        decoder: (_) => create(),
      );
}

/// Plugin-extensible name/type lookup used by Lua's generic ECS APIs.
class NativeComponentBindingRegistry {
  NativeComponentBindingRegistry([SceneArchiveCodecRegistry? archives])
    : _archives = archives;

  final Map<String, NativeComponentBinding> _byName = {};
  final Map<Type, NativeComponentBinding> _byType = {};
  final Set<Type> _archiveExcluded = {};
  SceneArchiveCodecRegistry? _archives;

  Iterable<NativeComponentBinding> get bindings {
    final result = _byName.values.toList(growable: false)
      ..sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  void register(NativeComponentBinding binding, {bool archive = true}) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_.-]*$').hasMatch(binding.name)) {
      throw ArgumentError.value(binding.name, 'binding.name', 'Invalid name');
    }
    final named = _byName[binding.name];
    final typed = _byType[binding.componentType];
    if (named != null && !identical(named, binding)) {
      throw StateError('Native component `${binding.name}` is already bound');
    }
    if (typed != null && !identical(typed, binding)) {
      throw StateError(
        'Native component ${binding.componentType} already uses `${typed.name}`',
      );
    }
    _byName[binding.name] = binding;
    _byType[binding.componentType] = binding;
    if (!archive) _archiveExcluded.add(binding.componentType);
    if (archive && binding is SceneArchiveComponentCodec) {
      _archives?.register(binding as SceneArchiveComponentCodec);
    }
  }

  void attachArchiveRegistry(SceneArchiveCodecRegistry archives) {
    final previous = _archives;
    if (previous != null && !identical(previous, archives)) {
      throw StateError(
        'Native component bindings already use another archive registry',
      );
    }
    _archives = archives;
    for (final binding in bindings) {
      if (binding is SceneArchiveComponentCodec &&
          !_archiveExcluded.contains(binding.componentType)) {
        archives.register(binding as SceneArchiveComponentCodec);
      }
    }
  }

  NativeComponentBinding? byName(String name) => _byName[name];
  NativeComponentBinding? byType(Type type) => _byType[type];
}

Map<String, Object?> _copyMap(Map<String, Object?> source) => {
  for (final entry in source.entries) entry.key: _copyValue(entry.value),
};

Map<String, Object?> _normalizeSchema(Map<String, Object?> source) {
  final result = _copyMap(source);
  result.putIfAbsent('defaults', () => <String, Object?>{});
  result.putIfAbsent('fields', () => <String, Object?>{});
  result.putIfAbsent('allow_extra', () => true);
  if (result['defaults'] is! Map || result['fields'] is! Map) {
    throw ArgumentError(
      'Native component schema defaults and fields must be maps',
    );
  }
  if (result['allow_extra'] is! bool) {
    throw ArgumentError('Native component schema allow_extra must be boolean');
  }
  return result;
}

Object? _copyValue(Object? value) => switch (value) {
  Map<String, Object?>() => _copyMap(value),
  Map() => {
    for (final entry in value.entries) entry.key: _copyValue(entry.value),
  },
  List() => [for (final item in value) _copyValue(item)],
  _ => value,
};
