import 'reflection_schema.dart';

class ReflectedEventValue {
  const ReflectedEventValue({this.payload, this.source});

  final Object? payload;
  final int? source;
}

typedef NativeEventEncoder<T extends Object> = ReflectedEventValue Function(
  T event,
);
typedef NativeEventDecoder<T extends Object> = T Function(
  Object? payload,
  int? source,
);

abstract interface class NativeEventBinding {
  String get name;
  Type get eventType;
  Map<String, Object?> get schema;
  ReflectedEventValue encode(Object event);
  Object decode(Object? payload, int? source);
}

class ReflectedNativeEvent<T extends Object> implements NativeEventBinding {
  ReflectedNativeEvent({
    required this.name,
    required this.encoder,
    required this.decoder,
    Map<String, Object?> schema = const {},
  }) : schema = normalizeReflectionSchema(schema, subject: 'Native event');

  @override
  final String name;
  final NativeEventEncoder<T> encoder;
  final NativeEventDecoder<T> decoder;
  @override
  final Map<String, Object?> schema;

  @override
  Type get eventType => T;
  @override
  ReflectedEventValue encode(Object event) => encoder(event as T);
  @override
  T decode(Object? payload, int? source) => decoder(payload, source);
}

class NativeEventBindingRegistry {
  final Map<String, NativeEventBinding> _byName = {};
  final Map<Type, NativeEventBinding> _byType = {};

  Iterable<NativeEventBinding> get bindings {
    final result = _byName.values.toList(growable: false)
      ..sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  void register(NativeEventBinding binding) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_.-]*$').hasMatch(binding.name)) {
      throw ArgumentError.value(binding.name, 'binding.name', 'Invalid name');
    }
    final named = _byName[binding.name];
    final typed = _byType[binding.eventType];
    if (named != null && !identical(named, binding)) {
      throw StateError('Native event `${binding.name}` is already bound');
    }
    if (typed != null && !identical(typed, binding)) {
      throw StateError(
        'Native event ${binding.eventType} already uses `${typed.name}`',
      );
    }
    _byName[binding.name] = binding;
    _byType[binding.eventType] = binding;
  }

  bool unregister(NativeEventBinding binding) {
    if (!identical(_byName[binding.name], binding) ||
        !identical(_byType[binding.eventType], binding)) {
      return false;
    }
    _byName.remove(binding.name);
    _byType.remove(binding.eventType);
    return true;
  }

  NativeEventBinding? byName(String name) => _byName[name];
  NativeEventBinding? byType(Type type) => _byType[type];
}
