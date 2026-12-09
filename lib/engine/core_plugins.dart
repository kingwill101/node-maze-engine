import 'package:vector_math/vector_math.dart';

import '../assets/assets.dart';
import '../assets/scene_archive_asset.dart';
import '../audio/audio_components.dart';
import '../scripting/lua_behavior_plugin.dart';
import 'app.dart';
import 'entity.dart';
import 'hierarchy.dart';
import 'hot_reload.dart';
import 'plugin.dart';
import 'system.dart';
import 'schedule.dart';
import 'time.dart';
import 'tasks.dart';
export 'hierarchy.dart';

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

  /// Independent input state, including this frame's transition edges.
  ButtonInput<T> snapshot() => ButtonInput<T>()
    .._pressed.addAll(_pressed)
    .._justPressed.addAll(_justPressed)
    .._justReleased.addAll(_justReleased);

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

/// Generic analog input state for gamepads, pointers, and virtual controls.
class AxisInput<T extends Object> {
  final Map<T, double> _values = <T, double>{};

  Map<T, double> get values => Map.unmodifiable(_values);
  double value(T axis) => _values[axis] ?? 0;

  void set(T axis, double value) {
    if (!value.isFinite) {
      throw ArgumentError.value(value, 'value', 'must be finite');
    }
    final normalized = value.clamp(-1.0, 1.0);
    if (normalized == 0) {
      _values.remove(axis);
    } else {
      _values[axis] = normalized;
    }
  }

  bool remove(T axis) => _values.remove(axis) != null;
  void clear() => _values.clear();
}

/// Named gameplay actions decoupled from physical keyboard/gamepad codes.
class ActionInput {
  ActionInput(this.buttons, [AxisInput<String>? axes])
    : axes = axes ?? AxisInput<String>();

  final ButtonInput<String> buttons;
  final AxisInput<String> axes;
  final Map<String, Set<String>> _bindings = <String, Set<String>>{};
  final Map<String, Map<String, double>> _axisBindings =
      <String, Map<String, double>>{};

  /// Captures bindings, held buttons, transitions, and analog values for a tick.
  ActionInput snapshot() {
    final copy = ActionInput(buttons.snapshot(), AxisInput<String>());
    for (final entry in axes.values.entries) {
      copy.axes.set(entry.key, entry.value);
    }
    for (final entry in _bindings.entries) {
      copy.bind(entry.key, entry.value);
    }
    for (final action in _axisBindings.entries) {
      for (final axis in action.value.entries) {
        copy.bindAxis(action.key, axis.key, scale: axis.value);
      }
    }
    return copy;
  }

  void bind(String action, Iterable<String> buttons) =>
      _bindings[action] = buttons.toSet();

  void bindAxis(String action, String axis, {double scale = 1}) {
    if (!scale.isFinite || scale == 0) {
      throw ArgumentError.value(scale, 'scale', 'must be finite and non-zero');
    }
    _axisBindings.putIfAbsent(action, () => <String, double>{})[axis] = scale;
  }

  bool unbindAxis(String action, [String? axis]) {
    if (axis == null) return _axisBindings.remove(action) != null;
    final bindings = _axisBindings[action];
    if (bindings == null) return false;
    final removed = bindings.remove(axis) != null;
    if (bindings.isEmpty) _axisBindings.remove(action);
    return removed;
  }

  bool unbind(String action) {
    final buttonsRemoved = _bindings.remove(action) != null;
    final axesRemoved = _axisBindings.remove(action) != null;
    return buttonsRemoved || axesRemoved;
  }

  void clearBindings() {
    _bindings.clear();
    _axisBindings.clear();
  }

  Set<String> bindingsFor(String action) =>
      Set.unmodifiable(_bindings[action] ?? const <String>{});

  Map<String, double> axisBindingsFor(String action) =>
      Map.unmodifiable(_axisBindings[action] ?? const <String, double>{});

  Set<String> get actions =>
      Set.unmodifiable({..._bindings.keys, ..._axisBindings.keys});

  bool pressed(String action) =>
      _bindings[action]?.any(buttons.pressed) ?? false;
  bool justPressed(String action) =>
      pressed(action) && (_bindings[action]?.any(buttons.justPressed) ?? false);
  bool justReleased(String action) =>
      !pressed(action) &&
      (_bindings[action]?.any(buttons.justReleased) ?? false);

  double analog(String action) {
    final bindings = _axisBindings[action];
    if (bindings == null) return 0;
    var result = 0.0;
    for (final entry in bindings.entries) {
      result += axes.value(entry.key) * entry.value;
    }
    return result.clamp(-1.0, 1.0);
  }

  double value(String action) =>
      ((pressed(action) ? 1.0 : 0.0) + analog(action)).clamp(-1.0, 1.0);

  double axis(String negative, String positive) =>
      (value(positive) - value(negative)).clamp(-1.0, 1.0);
}

class InputPlugin implements GamePlugin {
  const InputPlugin();

  @override
  String get name => 'node.input';

  @override
  void build(GameApp app) {
    final installedButtons = app.context.resources
        .maybeGet<ButtonInput<String>>();
    final installedAxes = app.context.resources.maybeGet<AxisInput<String>>();
    final installedActions = app.context.resources.maybeGet<ActionInput>();
    if (installedButtons != null &&
        installedActions != null &&
        !identical(installedButtons, installedActions.buttons)) {
      throw StateError(
        'ActionInput is attached to a different ButtonInput resource',
      );
    }
    if (installedAxes != null &&
        installedActions != null &&
        !identical(installedAxes, installedActions.axes)) {
      throw StateError(
        'ActionInput is attached to a different AxisInput resource',
      );
    }
    final buttons =
        installedButtons ?? installedActions?.buttons ?? ButtonInput<String>();
    final axes = installedAxes ?? installedActions?.axes ?? AxisInput<String>();
    final actions = installedActions ?? ActionInput(buttons, axes);
    app
      ..insertResource(buttons)
      ..insertResource(axes)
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
  DefaultPlugins()
    : super('node.default_plugins', [
        AssetPlugin(),
        const HotReloadPlugin(),
        const AsyncTaskPlugin(),
        SceneArchiveAssetPlugin(),
        AudioPlugin(),
        TimePlugin(),
        InputPlugin(),
        TransformPlugin(),
        LuaBehaviorPlugin(),
      ]);
}
