import 'package:vector_math/vector_math.dart';

import '../assets/assets.dart';
import '../audio/audio_components.dart';
import 'app.dart';
import 'commands.dart';
import 'entity.dart';
import 'plugin.dart';
import 'runtime.dart';
import 'schedule.dart';
import 'time.dart';
import 'world.dart';

/// Per-render-frame timing information.
class FrameTime {
  double delta = 0;
  double elapsed = 0;
  double unscaledDelta = 0;
  double unscaledElapsed = 0;
  int frame = 0;
  bool paused = false;
  double relativeSpeed = 1;
}

/// Deterministic fixed-step timing information.
class FixedTime {
  FixedTime(this.step);

  final double step;
  double elapsed = 0;
  int tick = 0;
}

class TimePlugin implements GamePlugin {
  const TimePlugin();

  @override
  String get name => 'node.time';

  @override
  void build(GameApp app) {
    app
      ..insertResource(FrameTime())
      ..insertResource(FixedTime(app.fixedDelta))
      ..addSystem(
        ScheduleLabel.first,
        const _FrameTimeSystem(),
        label: 'time.frame',
      )
      ..addSystem(
        ScheduleLabel.fixedFirst,
        const _FixedTimeSystem(),
        label: 'time.fixed',
      );
  }
}

class _FrameTimeSystem implements EngineSystem {
  const _FrameTimeSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final time = context.resources.get<FrameTime>();
    final control = context.resources.get<TimeControl>();
    time
      ..delta = deltaSeconds
      ..elapsed = control.elapsed
      ..unscaledDelta = control.unscaledDelta
      ..unscaledElapsed = control.unscaledElapsed
      ..paused = control.paused
      ..relativeSpeed = control.relativeSpeed;
    time.frame++;
  }
}

class _FixedTimeSystem implements EngineSystem {
  const _FixedTimeSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final time = context.resources.get<FixedTime>();
    time.elapsed += deltaSeconds;
    time.tick++;
  }
}

/// Generic button state. Platform adapters feed values before [GameApp.update].
class ButtonInput<T extends Object> {
  final Set<T> _pressed = <T>{};
  final Set<T> _justPressed = <T>{};
  final Set<T> _justReleased = <T>{};

  Set<T> get pressedValues => Set.unmodifiable(_pressed);
  bool pressed(T button) => _pressed.contains(button);
  bool justPressed(T button) => _justPressed.contains(button);
  bool justReleased(T button) => _justReleased.contains(button);

  void press(T button) {
    if (_pressed.add(button)) _justPressed.add(button);
  }

  void release(T button) {
    if (_pressed.remove(button)) _justReleased.add(button);
  }

  void releaseAll() {
    _justReleased.addAll(_pressed);
    _pressed.clear();
  }

  void clearTransitions() {
    _justPressed.clear();
    _justReleased.clear();
  }
}

/// Named gameplay actions decoupled from physical keyboard/gamepad codes.
class ActionInput {
  ActionInput(this.buttons);

  final ButtonInput<String> buttons;
  final Map<String, Set<String>> _bindings = <String, Set<String>>{};

  void bind(String action, Iterable<String> buttons) =>
      _bindings[action] = buttons.toSet();

  bool unbind(String action) => _bindings.remove(action) != null;

  void clearBindings() => _bindings.clear();

  Set<String> bindingsFor(String action) =>
      Set.unmodifiable(_bindings[action] ?? const <String>{});

  Set<String> get actions => Set.unmodifiable(_bindings.keys.toSet());

  bool pressed(String action) =>
      _bindings[action]?.any(buttons.pressed) ?? false;
  bool justPressed(String action) =>
      pressed(action) && (_bindings[action]?.any(buttons.justPressed) ?? false);
  bool justReleased(String action) =>
      !pressed(action) &&
      (_bindings[action]?.any(buttons.justReleased) ?? false);

  double axis(String negative, String positive) =>
      (pressed(positive) ? 1.0 : 0.0) - (pressed(negative) ? 1.0 : 0.0);
}

class InputPlugin implements GamePlugin {
  const InputPlugin();

  @override
  String get name => 'node.input';

  @override
  void build(GameApp app) {
    final installedButtons = app.context.resources
        .maybeGet<ButtonInput<String>>();
    final installedActions = app.context.resources.maybeGet<ActionInput>();
    if (installedButtons != null &&
        installedActions != null &&
        !identical(installedButtons, installedActions.buttons)) {
      throw StateError(
        'ActionInput is attached to a different ButtonInput resource',
      );
    }
    final buttons =
        installedButtons ?? installedActions?.buttons ?? ButtonInput<String>();
    final actions = installedActions ?? ActionInput(buttons);
    app
      ..insertResource(buttons)
      ..insertResource(actions)
      ..addSystem(
        ScheduleLabel.last,
        const _ClearInputTransitions(),
        label: 'input.clear_transitions',
      );
  }
}

class _ClearInputTransitions implements EngineSystem {
  const _ClearInputTransitions();

  @override
  void update(EngineContext context, double deltaSeconds) =>
      context.resources.get<ButtonInput<String>>().clearTransitions();
}

/// Local translation, rotation and scale relative to [Parent].
class LocalTransform {
  LocalTransform({Vector3? translation, Quaternion? rotation, Vector3? scale})
    : translation = translation ?? Vector3.zero(),
      rotation = rotation ?? Quaternion.identity(),
      scale = scale ?? Vector3.all(1);

  final Vector3 translation;
  final Quaternion rotation;
  final Vector3 scale;

  Matrix4 matrix() => Matrix4.compose(translation, rotation, scale);
}

/// Computed world transform. It is updated by [TransformPlugin].
class GlobalTransform {
  GlobalTransform([Matrix4? matrix]) : matrix = matrix ?? Matrix4.identity();

  final Matrix4 matrix;
}

class Parent {
  const Parent(this.entity);
  final Entity entity;
}

class Children {
  Children([Iterable<Entity> values = const []]) : values = values.toList();
  final List<Entity> values;
}

class TransformPlugin implements GamePlugin {
  const TransformPlugin();

  @override
  String get name => 'node.transform';

  @override
  void build(GameApp app) {
    app
      ..addSystem(
        ScheduleLabel.postUpdate,
        const HierarchyMaintenanceSystem(),
        label: 'hierarchy.maintain',
        before: const {'transform.propagate'},
      )
      ..addSystem(
        ScheduleLabel.postUpdate,
        const TransformPropagationSystem(),
        label: 'transform.propagate',
      );
  }
}

/// Maintains the bidirectional hierarchy components used by transform systems.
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

/// Destroys [root] and every live descendant, children before parents.
///
/// [Parent] is the source of truth so this remains correct before the
/// hierarchy maintenance system has rebuilt cached [Children] components.
void despawnHierarchy(World world, Entity root) {
  if (!world.isAlive(root)) return;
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
  void destroy(Entity entity) {
    if (complete.contains(entity)) return;
    if (!visiting.add(entity)) {
      throw StateError('Hierarchy contains a cycle at $entity');
    }
    for (final child in childrenByParent[entity] ?? const <Entity>[]) {
      destroy(child);
    }
    visiting.remove(entity);
    complete.add(entity);
    world.destroy(entity);
  }

  destroy(root);
}

extension HierarchyCommands on Commands {
  /// Queues recursive hierarchy destruction for the next world flush.
  void despawnRecursive(Entity entity) =>
      world.defer((world) => despawnHierarchy(world, entity));
}

/// Repairs cached child lists after direct ECS component authoring.
///
/// This makes [Parent] the canonical relationship and permits generic tools,
/// deserializers, and Lua scripts to author hierarchy components directly.
class HierarchyMaintenanceSystem implements EngineSystem {
  const HierarchyMaintenanceSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final world = context.world;
    final expected = <Entity, List<Entity>>{};
    for (final (child, parent) in world.query<Parent>().toList()) {
      if (!world.isAlive(parent.entity)) {
        world.remove<Parent>(child);
        continue;
      }
      (expected[parent.entity] ??= <Entity>[]).add(child);
    }
    for (final children in expected.values) {
      children.sort((a, b) => a.id.compareTo(b.id));
    }

    for (final (parent, cached) in world.query<Children>().toList()) {
      final desired = expected.remove(parent) ?? const <Entity>[];
      if (_sameEntities(cached.values, desired)) continue;
      cached.values
        ..clear()
        ..addAll(desired);
      world.markChanged<Children>(parent);
    }
    for (final entry in expected.entries) {
      world.add(entry.key, Children(entry.value));
    }
  }

  static bool _sameEntities(List<Entity> left, List<Entity> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}

class TransformPropagationSystem implements EngineSystem {
  const TransformPropagationSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final visiting = <Entity>{};
    final complete = <Entity>{};

    void propagate(Entity entity) {
      if (complete.contains(entity)) return;
      if (!visiting.add(entity)) {
        throw StateError('Transform hierarchy contains a cycle at $entity');
      }
      final local = context.world.maybeGet<LocalTransform>(entity);
      if (local == null) {
        visiting.remove(entity);
        complete.add(entity);
        return;
      }
      final parent = context.world.maybeGet<Parent>(entity)?.entity;
      final worldMatrix = local.matrix();
      if (parent != null) {
        if (!context.world.isAlive(parent)) {
          throw StateError('Entity $entity references dead parent $parent');
        }
        propagate(parent);
        final parentGlobal = context.world.maybeGet<GlobalTransform>(parent);
        if (parentGlobal != null) {
          worldMatrix.setFrom(parentGlobal.matrix * worldMatrix);
        }
      }
      final global = context.world.maybeGet<GlobalTransform>(entity);
      if (global == null) {
        context.world.add(entity, GlobalTransform(worldMatrix));
      } else {
        global.matrix.setFrom(worldMatrix);
      }
      visiting.remove(entity);
      complete.add(entity);
    }

    for (final (entity, _) in context.world.query<LocalTransform>()) {
      propagate(entity);
    }
  }
}

class DefaultPlugins extends PluginGroup {
  const DefaultPlugins()
    : super('node.default_plugins', const [
        AssetPlugin(),
        AudioPlugin(),
        TimePlugin(),
        InputPlugin(),
        TransformPlugin(),
      ]);
}
