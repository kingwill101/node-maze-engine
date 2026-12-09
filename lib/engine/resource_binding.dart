import 'reflection_schema.dart';

typedef NativeResourceEncoder<T extends Object> = Object? Function(T value);
typedef NativeResourceDecoder<T extends Object> = T Function(Object? value);

/// Type-erased Lua/editor reflection contract for a native ECS resource.
abstract interface class NativeResourceBinding {
  String get name;
  Type get resourceType;
  Map<String, Object?> get schema;
  Object? encode(Object resource);
  Object decode(Object? value);
}

/// Typed convenience binding installed by an engine plugin.
class ReflectedNativeResource<T extends Object>
    implements NativeResourceBinding {
  ReflectedNativeResource({
    required this.name,
    required this.encoder,
    required this.decoder,
    Map<String, Object?> schema = const {},
  }) : schema = normalizeReflectionSchema(schema, subject: 'Native resource');

  @override
  final String name;
  final NativeResourceEncoder<T> encoder;
  final NativeResourceDecoder<T> decoder;

  @override
  final Map<String, Object?> schema;

  @override
  Type get resourceType => T;

  @override
  Object? encode(Object resource) => encoder(resource as T);

  @override
  T decode(Object? value) => decoder(value);
}

/// Plugin-extensible name/type lookup used by Lua's generic Resource API.
class NativeResourceBindingRegistry {
  final Map<String, NativeResourceBinding> _byName = {};
  final Map<Type, NativeResourceBinding> _byType = {};

  Iterable<NativeResourceBinding> get bindings {
    final result = _byName.values.toList(growable: false)
      ..sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  void register(NativeResourceBinding binding) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_.-]*$').hasMatch(binding.name)) {
      throw ArgumentError.value(binding.name, 'binding.name', 'Invalid name');
    }
    final named = _byName[binding.name];
    final typed = _byType[binding.resourceType];
    if (named != null && !identical(named, binding)) {
      throw StateError('Native resource `${binding.name}` is already bound');
    }
    if (typed != null && !identical(typed, binding)) {
      throw StateError(
        'Native resource ${binding.resourceType} already uses `${typed.name}`',
      );
    }
    _byName[binding.name] = binding;
    _byType[binding.resourceType] = binding;
  }

  bool unregister(NativeResourceBinding binding) {
    if (!identical(_byName[binding.name], binding) ||
        !identical(_byType[binding.resourceType], binding)) {
      return false;
    }
    _byName.remove(binding.name);
    _byType.remove(binding.resourceType);
    return true;
  }

  NativeResourceBinding? byName(String name) => _byName[name];
  NativeResourceBinding? byType(Type type) => _byType[type];
}
