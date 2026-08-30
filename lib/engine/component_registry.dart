typedef RequiredComponentFactory = Object Function();

Object? _copyRuntimeComponentValue(Object? value) {
  if (value is Map) {
    return <Object?, Object?>{
      for (final entry in value.entries)
        entry.key: _copyRuntimeComponentValue(entry.value),
    };
  }
  if (value is List) {
    return <Object?>[
      for (final item in value) _copyRuntimeComponentValue(item),
    ];
  }
  if (value is Set) {
    return <Object?>{
      for (final item in value) _copyRuntimeComponentValue(item),
    };
  }
  return value;
}

/// Stable world-level identity for a component whose type is defined at
/// runtime, such as a Lua `Component.define` declaration.
final class RuntimeComponentKey {
  const RuntimeComponentKey(this.namespace, this.name);

  final String namespace;
  final String name;

  @override
  int get hashCode => Object.hash(namespace, name);

  @override
  bool operator ==(Object other) =>
      other is RuntimeComponentKey &&
      other.namespace == namespace &&
      other.name == name;

  @override
  String toString() => '$namespace:$name';
}

/// Runtime component metadata shared by every authoring VM and mutation path.
final class RuntimeComponentDescriptor {
  RuntimeComponentDescriptor(
    this.key, {
    Object? defaults,
    Map<RuntimeComponentKey, Object?> requires = const {},
  }) : defaults = _copyRuntimeComponentValue(defaults),
       requires = Map.unmodifiable({
         for (final entry in requires.entries)
           entry.key: _copyRuntimeComponentValue(entry.value),
       });

  final RuntimeComponentKey key;
  final Object? defaults;
  final Map<RuntimeComponentKey, Object?> requires;
}

/// Bevy-style dependency graph for structurally independent runtime components.
class RuntimeComponentRegistry {
  final Map<RuntimeComponentKey, RuntimeComponentDescriptor> _descriptors = {};

  Iterable<RuntimeComponentDescriptor> get descriptors {
    final result = _descriptors.values.toList(growable: false)
      ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
    return result;
  }

  RuntimeComponentDescriptor? descriptor(RuntimeComponentKey key) =>
      _descriptors[key];

  void register(
    RuntimeComponentKey key, {
    Object? defaults,
    Map<RuntimeComponentKey, Object?> requires = const {},
    bool replace = false,
  }) {
    if (key.namespace.isEmpty || key.name.isEmpty) {
      throw ArgumentError.value(key, 'key', 'Runtime component key is empty');
    }
    if (requires.containsKey(key)) {
      throw StateError('Runtime component $key cannot require itself');
    }
    if (!replace && _descriptors.containsKey(key)) {
      throw StateError('Runtime component $key is already registered');
    }
    _descriptors[key] = RuntimeComponentDescriptor(
      key,
      defaults: defaults,
      requires: requires,
    );
  }

  /// Expands explicit values dependency-first and preserves explicit roots.
  List<(RuntimeComponentKey, Object?)> expand(
    Map<RuntimeComponentKey, Object?> explicit,
  ) {
    final roots = explicit.keys.toList(growable: false)
      ..sort((a, b) => a.toString().compareTo(b.toString()));
    final values = Map<RuntimeComponentKey, Object?>.of(explicit);
    final expanded = <RuntimeComponentKey>{};
    final visiting = <RuntimeComponentKey>{};
    final result = <(RuntimeComponentKey, Object?)>[];

    void visit(RuntimeComponentKey key) {
      if (expanded.contains(key)) return;
      if (!visiting.add(key)) {
        throw StateError('Required runtime component cycle contains $key');
      }
      final descriptor = _descriptors[key];
      final requirements =
          descriptor?.requires.entries.toList() ??
          <MapEntry<RuntimeComponentKey, Object?>>[];
      requirements.sort((a, b) => a.key.toString().compareTo(b.key.toString()));
      for (final requirement in requirements) {
        final target = _descriptors[requirement.key];
        if (target == null) {
          throw StateError(
            'Runtime component $key requires unknown component ${requirement.key}',
          );
        }
        values.putIfAbsent(
          requirement.key,
          () => _mergeDefaults(target.defaults, requirement.value),
        );
        visit(requirement.key);
      }
      visiting.remove(key);
      expanded.add(key);
      result.add((key, values[key]));
    }

    for (final root in roots) {
      visit(root);
    }
    return result;
  }

  List<RuntimeComponentKey> removalBlockers(
    Iterable<RuntimeComponentKey> present,
    RuntimeComponentKey removed,
  ) {
    final blockers = <RuntimeComponentKey>[
      for (final key in present)
        if (_descriptors[key]?.requires.containsKey(removed) ?? false) key,
    ]..sort((a, b) => a.toString().compareTo(b.toString()));
    return blockers;
  }

  static Object? _mergeDefaults(Object? defaults, Object? overrides) {
    if (defaults is Map || overrides is Map) {
      return <Object?, Object?>{
        ...?(_copyRuntimeComponentValue(defaults) as Map?),
        ...?(_copyRuntimeComponentValue(overrides) as Map?),
      };
    }
    return _copyRuntimeComponentValue(overrides ?? defaults);
  }
}

/// Runtime metadata for one native Dart component type.
final class ComponentDescriptor {
  ComponentDescriptor(
    this.type, {
    Map<Type, RequiredComponentFactory> requires = const {},
  }) : requires = Map<Type, RequiredComponentFactory>.unmodifiable(requires);

  final Type type;
  final Map<Type, RequiredComponentFactory> requires;
}

/// Bevy-style native component dependency graph owned by one ECS world.
class ComponentRegistry {
  final Map<Type, ComponentDescriptor> _descriptors = {};

  Iterable<ComponentDescriptor> get descriptors {
    final result = _descriptors.values.toList(growable: false)
      ..sort((a, b) => a.type.toString().compareTo(b.type.toString()));
    return result;
  }

  ComponentDescriptor? descriptor(Type type) => _descriptors[type];

  void register<T extends Object>({
    Map<Type, RequiredComponentFactory> requires = const {},
  }) => registerType(T, requires: requires);

  void registerType(
    Type type, {
    Map<Type, RequiredComponentFactory> requires = const {},
    bool replace = false,
  }) {
    if (requires.containsKey(type)) {
      throw StateError('Component $type cannot require itself');
    }
    if (!replace && _descriptors.containsKey(type)) {
      throw StateError('Component $type is already registered');
    }
    _descriptors[type] = ComponentDescriptor(type, requires: requires);
  }

  /// Expands a bundle dependency-first while preserving explicit values.
  List<(Type, Object)> expand(Iterable<Object> components) => _expand({
    for (final component in components) component.runtimeType: component,
  });

  /// Expands one value registered under an explicit Dart component type.
  List<(Type, Object)> expandTyped(Type type, Object component) =>
      _expand(<Type, Object>{type: component});

  List<(Type, Object)> _expand(Map<Type, Object> explicit) {
    final roots = explicit.keys.toList(growable: false)
      ..sort((a, b) => a.toString().compareTo(b.toString()));
    final expanded = <Type>{};
    final visiting = <Type>{};
    final result = <(Type, Object)>[];

    void visit(Type type) {
      if (expanded.contains(type)) return;
      if (!visiting.add(type)) {
        throw StateError('Required component cycle contains $type');
      }
      final descriptor = _descriptors[type];
      final requirements =
          descriptor?.requires.entries.toList() ??
          <MapEntry<Type, RequiredComponentFactory>>[];
      requirements.sort((a, b) => a.key.toString().compareTo(b.key.toString()));
      for (final requirement in requirements) {
        explicit.putIfAbsent(requirement.key, requirement.value);
        visit(requirement.key);
      }
      visiting.remove(type);
      expanded.add(type);
      result.add((type, explicit[type]!));
    }

    for (final root in roots) {
      visit(root);
    }
    return result;
  }

  /// Present component types that directly require [removedType].
  List<Type> removalBlockers(Iterable<Type> presentTypes, Type removedType) {
    final blockers = <Type>[
      for (final type in presentTypes)
        if (_descriptors[type]?.requires.containsKey(removedType) ?? false)
          type,
    ]..sort((a, b) => a.toString().compareTo(b.toString()));
    return blockers;
  }

  /// Validates the complete registered graph without constructing values.
  void validate() {
    final complete = <Type>{};
    final visiting = <Type>{};
    void visit(Type type) {
      if (complete.contains(type)) return;
      if (!visiting.add(type)) {
        throw StateError('Required component cycle contains $type');
      }
      for (final required
          in _descriptors[type]?.requires.keys ?? const <Type>[]) {
        visit(required);
      }
      visiting.remove(type);
      complete.add(type);
    }

    for (final type in _descriptors.keys) {
      visit(type);
    }
  }
}
