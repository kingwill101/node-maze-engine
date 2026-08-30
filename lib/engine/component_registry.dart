typedef RequiredComponentFactory = Object Function();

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
