import 'scene_archive.dart';
import 'component_registry.dart';
import 'reflection_schema.dart';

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
  }) : schema = normalizeReflectionSchema(schema, subject: 'Native component');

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
  NativeComponentBindingRegistry([
    SceneArchiveCodecRegistry? archives,
    ComponentRegistry? components,
  ]) : _archives = archives,
       _components = components;

  final Map<String, NativeComponentBinding> _byName = {};
  final Map<Type, NativeComponentBinding> _byType = {};
  final Set<Type> _archiveExcluded = {};
  SceneArchiveCodecRegistry? _archives;
  ComponentRegistry? _components;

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
    _synchronizeRequirements();
  }

  bool unregister(NativeComponentBinding binding) {
    if (!identical(_byName[binding.name], binding) ||
        !identical(_byType[binding.componentType], binding)) {
      return false;
    }
    final dependents = <String>[
      for (final candidate in _byName.values)
        if (!identical(candidate, binding) &&
            ((candidate.schema['requires'] as Map?)?.containsKey(
                  binding.name,
                ) ??
                false))
          candidate.name,
    ];
    if (dependents.isNotEmpty) {
      throw StateError(
        'Cannot unregister native component `${binding.name}`; required by '
        '${dependents.join(', ')}',
      );
    }
    _byName.remove(binding.name);
    _byType.remove(binding.componentType);
    _archiveExcluded.remove(binding.componentType);
    if (binding is SceneArchiveComponentCodec) {
      _archives?.unregister(binding as SceneArchiveComponentCodec);
    }
    _components?.unregisterType(binding.componentType);
    _synchronizeRequirements();
    return true;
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

  void attachComponentRegistry(ComponentRegistry components) {
    final previous = _components;
    if (previous != null && !identical(previous, components)) {
      throw StateError(
        'Native component bindings already use another component registry',
      );
    }
    _components = components;
    _synchronizeRequirements();
  }

  /// Synchronizes every fully native requirement and validates that graph.
  ///
  /// Unresolved names remain reflected for Lua-defined component targets.
  void validateRequirements() {
    _synchronizeRequirements();
    _components?.validate();
  }

  void _synchronizeRequirements() {
    final components = _components;
    if (components == null) return;
    for (final binding in bindings) {
      final factories = <Type, RequiredComponentFactory>{};
      final requirements = binding.schema['requires'];
      if (requirements is Map) {
        var complete = true;
        for (final entry in requirements.entries) {
          final target = entry.key is String ? _byName[entry.key] : null;
          if (target == null) {
            complete = false;
            break;
          }
          final defaults = <Object?, Object?>{
            ...?(target.schema['defaults'] as Map?),
            ...?(entry.value as Map?),
          };
          factories[target.componentType] = () => target.decode(defaults);
        }
        if (!complete) continue;
      }
      components.registerType(
        binding.componentType,
        requires: factories,
        replace: components.descriptor(binding.componentType) != null,
      );
    }
  }

  NativeComponentBinding? byName(String name) => _byName[name];
  NativeComponentBinding? byType(Type type) => _byType[type];
}
