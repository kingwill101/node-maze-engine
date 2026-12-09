import 'entity.dart';

/// Deterministic capacity limits for a world.
///
/// These are storage units rather than estimated bytes: Dart does not expose a
/// portable object-size API. A component slot is one value in an archetype
/// column.
final class WorldMemoryPolicy {
  const WorldMemoryPolicy({
    this.maxEntities,
    this.maxArchetypes,
    this.maxComponentSlots,
    this.reclaimWhenEmptyArchetypesReach,
  }) : assert(maxEntities == null || maxEntities > 0),
       assert(maxArchetypes == null || maxArchetypes > 0),
       assert(maxComponentSlots == null || maxComponentSlots > 0),
       assert(
         reclaimWhenEmptyArchetypesReach == null ||
             reclaimWhenEmptyArchetypesReach > 0,
       );

  final int? maxEntities;
  final int? maxArchetypes;
  final int? maxComponentSlots;

  /// Reclaim unused layouts before allocating another layout once this many
  /// empty archetypes exist.
  final int? reclaimWhenEmptyArchetypesReach;
}

enum WorldMemoryBudget { entities, archetypes, componentSlots }

final class WorldMemoryBudgetExceeded implements Exception {
  const WorldMemoryBudgetExceeded({
    required this.budget,
    required this.limit,
    required this.requested,
  });

  final WorldMemoryBudget budget;
  final int limit;
  final int requested;

  @override
  String toString() =>
      'WorldMemoryBudgetExceeded($budget: requested $requested, limit $limit)';
}

/// Logical owner used for per-game, per-plugin, or per-streamed-chunk usage.
final class WorldMemoryOwner {
  const WorldMemoryOwner(this.name);
  final String name;

  @override
  bool operator ==(Object other) =>
      other is WorldMemoryOwner && other.name == name;
  @override
  int get hashCode => name.hashCode;
  @override
  String toString() => 'WorldMemoryOwner($name)';
}

final class WorldMemoryUsage {
  const WorldMemoryUsage({
    required this.entities,
    required this.componentSlots,
  });

  final int entities;
  final int componentSlots;
}

/// Explicit opt-in object reuse for hot component types.
final class ComponentPool<T extends Object> {
  ComponentPool({this.maxRetained = 256, this.reset}) {
    if (maxRetained < 0) {
      throw ArgumentError.value(maxRetained, 'maxRetained');
    }
  }

  final int maxRetained;
  final void Function(T value)? reset;
  final List<T> _available = <T>[];

  int get retained => _available.length;

  T acquire(T Function() create) =>
      _available.isEmpty ? create() : _available.removeLast();

  bool release(T value) {
    reset?.call(value);
    if (_available.length >= maxRetained) return false;
    _available.add(value);
    return true;
  }

  void clear() => _available.clear();
}

/// Convenience ownership record for diagnostics and inspectors.
final class OwnedEntityMemory {
  const OwnedEntityMemory(this.entity, this.owner);
  final Entity entity;
  final WorldMemoryOwner owner;
}
