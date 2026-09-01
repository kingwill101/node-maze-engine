import 'commands.dart';
import 'context.dart';
import 'entity.dart';
import 'world.dart';

/// Canonical parent relationship for ECS hierarchies.
class Parent {
  const Parent(this.entity);

  final Entity entity;
}

/// Cached children of an entity, rebuilt by hierarchy maintenance systems.
class Children {
  Children([Iterable<Entity> values = const []]) : values = values.toList();

  final List<Entity> values;
}

/// Sets or clears an entity's parent immediately.
void setParent(EngineContext context, Entity child, Entity? parent) {
  setParentInWorld(context.world, child, parent);
}

/// Low-level hierarchy mutation for commands and host integrations.
void setParentInWorld(World world, Entity child, Entity? parent) {
  if (!world.isAlive(child)) throw StateError('Child $child is not alive');
  if (parent == child) throw StateError('Entity $child cannot parent itself');
  final previous = world.maybeGet<Parent>(child)?.entity;
  if (previous == parent) return;
  if (previous != null && world.isAlive(previous)) {
    final previousChildren = world.maybeGet<Children>(previous);
    if (previousChildren?.values.remove(child) ?? false) {
      world.markChanged<Children>(previous);
    }
  }
  if (parent == null) {
    world.remove<Parent>(child);
    return;
  }
  if (!world.isAlive(parent)) {
    throw StateError('Parent $parent is not alive');
  }
  world.add(child, Parent(parent));
  final children = world.maybeGet<Children>(parent);
  if (children == null) {
    world.add(parent, Children([child]));
  } else if (!children.values.contains(child)) {
    children.values.add(child);
    world.markChanged<Children>(parent);
  }
}

/// Returns a deterministic child-first snapshot of [root]'s live hierarchy.
///
/// [Parent] is authoritative, so this is correct even before a maintenance
/// system has rebuilt cached [Children] components. Cycles fail explicitly.
List<Entity> hierarchyPostOrder(World world, Entity root) {
  if (!world.isAlive(root)) return const <Entity>[];
  final childrenByParent = <Entity, List<Entity>>{};
  for (final (child, parent) in world.query<Parent>()) {
    if (!world.isAlive(parent.entity)) continue;
    (childrenByParent[parent.entity] ??= <Entity>[]).add(child);
  }
  for (final children in childrenByParent.values) {
    children.sort((a, b) => a.id.compareTo(b.id));
  }
  final visiting = <Entity>{};
  final complete = <Entity>{};
  final ordered = <Entity>[];

  void visit(Entity entity) {
    if (complete.contains(entity)) return;
    if (!visiting.add(entity)) {
      throw StateError('Hierarchy contains a cycle at $entity');
    }
    for (final child in childrenByParent[entity] ?? const <Entity>[]) {
      visit(child);
    }
    visiting.remove(entity);
    complete.add(entity);
    ordered.add(entity);
  }

  visit(root);
  return ordered;
}

/// Destroys [root] and every live descendant, children before parents.
void despawnHierarchy(World world, Entity root) {
  for (final entity in hierarchyPostOrder(world, root)) {
    world.destroy(entity);
  }
}

extension HierarchyCommands on Commands {
  /// Queues recursive hierarchy destruction for the next world flush.
  void despawnRecursive(Entity entity) =>
      world.defer((world) => despawnHierarchy(world, entity));

  /// Queues several hierarchy roots for child-first destruction as one command.
  void despawnRecursiveBatch(Iterable<Entity> roots) {
    final ids = List<Entity>.unmodifiable(roots);
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Hierarchy batch contains duplicate root ids');
    }
    world.defer((world) {
      final ordered = <Entity>[];
      final seen = <Entity>{};
      for (final root in ids) {
        for (final entity in hierarchyPostOrder(world, root)) {
          if (seen.add(entity)) ordered.add(entity);
        }
      }
      world.destroyBatch(ordered);
    }, name: 'despawn hierarchy batch (${ids.length} roots)');
  }
}
