typedef RequiredComponentFactory = Object Function();

Object? _snapshotRuntimeComponentValue(Object? value) {
  if (value is Map) {
    return Map<Object?, Object?>.unmodifiable({
      for (final entry in value.entries)
        entry.key: _snapshotRuntimeComponentValue(entry.value),
    });
  }
  if (value is List) {
    return List<Object?>.unmodifiable(
      value.map(_snapshotRuntimeComponentValue),
    );
  }
  if (value is Set) {
    return Set<Object?>.unmodifiable(value.map(_snapshotRuntimeComponentValue));
  }
  return value;
}

Object? _copyRuntimeComponentValue(Object? value) {
  if (value is Map) {
    return <Object?, Object?>{
      for (final entry in value.entries)
        entry.key: _copyRuntimeComponentValue(entry.value),
    };
  }
  if (value is Iterable && value is! String) {
    return <Object?>[
      for (final item in value) _copyRuntimeComponentValue(item),
    ];
  }
  return value;
}

bool _runtimeValuesEqual(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.entries.every(
          (entry) =>
              b.containsKey(entry.key) &&
              _runtimeValuesEqual(entry.value, b[entry.key]),
        );
  }
  if (a is Set && b is Set) {
    return a.length == b.length &&
        a.every((left) => b.any((right) => _runtimeValuesEqual(left, right)));
  }
  if (a is Iterable && b is Iterable && a is! String && b is! String) {
    final left = a.toList(growable: false);
    final right = b.toList(growable: false);
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!_runtimeValuesEqual(left[index], right[index])) return false;
    }
    return true;
  }
  return a == b;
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
    Object? metadata,
    Map<RuntimeComponentKey, Object?> requires = const {},
  }) : defaults = _snapshotRuntimeComponentValue(defaults),
       metadata = _snapshotRuntimeComponentValue(metadata),
       requires = Map.unmodifiable({
         for (final entry in requires.entries)
           entry.key: _snapshotRuntimeComponentValue(entry.value),
       });

  final RuntimeComponentKey key;
  final Object? defaults;
  final Object? metadata;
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

  /// Removes a runtime component descriptor when no registered descriptor
  /// depends on it. Stored component values must be checked by the caller.
  bool unregister(RuntimeComponentKey key) {
    final blockers = <RuntimeComponentKey>[
      for (final descriptor in _descriptors.values)
        if (descriptor.key != key && descriptor.requires.containsKey(key))
          descriptor.key,
    ]..sort((a, b) => a.toString().compareTo(b.toString()));
    if (blockers.isNotEmpty) {
      throw StateError(
        'Cannot unregister runtime component $key; required by '
        '${blockers.join(', ')}',
      );
    }
    return _descriptors.remove(key) != null;
  }

  void register(
    RuntimeComponentKey key, {
    Object? defaults,
    Object? metadata,
    Map<RuntimeComponentKey, Object?> requires = const {},
    bool replace = false,
  }) {
    if (key.namespace.isEmpty || key.name.isEmpty) {
      throw ArgumentError.value(key, 'key', 'Runtime component key is empty');
    }
    if (requires.containsKey(key)) {
      throw StateError('Runtime component $key cannot require itself');
    }
    final candidate = RuntimeComponentDescriptor(
      key,
      defaults: defaults,
      metadata: metadata,
      requires: requires,
    );
    final existing = _descriptors[key];
    if (existing != null) {
      final equivalent =
          _runtimeValuesEqual(existing.defaults, candidate.defaults) &&
          _runtimeValuesEqual(existing.metadata, candidate.metadata) &&
          _runtimeValuesEqual(existing.requires, candidate.requires);
      if (equivalent) return;
      if (!replace) {
        throw StateError(
          'Runtime component $key conflicts with its registered descriptor',
        );
      }
    }
    _descriptors[key] = candidate;
  }

  /// Atomically merges a set of descriptors and validates the complete graph.
  void registerAll(
    Iterable<RuntimeComponentDescriptor> descriptors, {
    bool replace = false,
  }) {
    final staged = RuntimeComponentRegistry()
      .._descriptors.addAll(_descriptors);
    for (final descriptor in descriptors) {
      staged.register(
        descriptor.key,
        defaults: descriptor.defaults,
        metadata: descriptor.metadata,
        requires: descriptor.requires,
        replace: replace,
      );
    }
    staged.validate();
    _descriptors
      ..clear()
      ..addAll(staged._descriptors);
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

  /// Validates all declared dependencies, including currently unused types.
  void validate() {
    final complete = <RuntimeComponentKey>{};
    final visiting = <RuntimeComponentKey>{};

    void visit(RuntimeComponentKey key) {
      if (complete.contains(key)) return;
      if (!visiting.add(key)) {
        throw StateError('Required runtime component cycle contains $key');
      }
      final descriptor = _descriptors[key]!;
      for (final required in descriptor.requires.keys) {
        if (!_descriptors.containsKey(required)) {
          throw StateError(
            'Runtime component $key requires unknown component $required',
          );
        }
        visit(required);
      }
      visiting.remove(key);
      complete.add(key);
    }

    for (final key in _descriptors.keys) {
      visit(key);
    }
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

  bool unregisterType(Type type) {
    final blockers = <Type>[
      for (final descriptor in _descriptors.values)
        if (descriptor.type != type && descriptor.requires.containsKey(type))
          descriptor.type,
    ];
    if (blockers.isNotEmpty) {
      throw StateError(
        'Cannot unregister component $type; required by ${blockers.join(', ')}',
      );
    }
    return _descriptors.remove(type) != null;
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
