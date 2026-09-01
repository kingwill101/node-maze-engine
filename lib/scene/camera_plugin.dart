import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import '../engine/app.dart';
import '../engine/core_plugins.dart';
import '../engine/entity.dart';
import '../engine/plugin.dart';
import '../engine/system.dart';
import '../engine/schedule.dart';

enum SceneCameraControllerKind { orbit, fly, follow }

/// Intent-driven camera controller suitable for Dart systems or Lua scripts.
class SceneCameraController3d {
  SceneCameraController3d({
    this.kind = SceneCameraControllerKind.orbit,
    this.targetEntity,
    Vector3? target,
    this.distance = 6,
    this.yaw = 0,
    this.pitch = .3,
    this.minDistance = .1,
    this.maxDistance = double.infinity,
    this.minPitch = -1.5,
    this.maxPitch = 1.5,
    this.lookHeight = 0,
    this.moveSpeed = 5,
    this.boostMultiplier = 4,
    this.smoothing = .12,
    this.movementSmoothing = 0,
    this.moveVertical = true,
    this.enabled = true,
  }) : target = target ?? Vector3.zero();

  SceneCameraControllerKind kind;
  Entity? targetEntity;
  final Vector3 target;
  double distance;
  double yaw;
  double pitch;
  double minDistance;
  double maxDistance;
  double minPitch;
  double maxPitch;
  double lookHeight;
  double moveSpeed;
  double boostMultiplier;
  double smoothing;
  double movementSmoothing;
  bool moveVertical;
  bool enabled;

  /// Local camera-space movement: X right, Y up, Z forward.
  final Vector3 moveIntent = Vector3.zero();
  final Vector2 lookIntent = Vector2.zero();
  final Vector2 panIntent = Vector2.zero();
  double dollyIntent = 0;
  bool boost = false;

  final Vector3 _position = Vector3.zero();
  final Vector3 _velocity = Vector3.zero();
  final Vector3 _smoothedTarget = Vector3.zero();
  bool _initialized = false;
}

/// Named gameplay actions translated into camera-controller intent.
class SceneCameraActionMap3d {
  const SceneCameraActionMap3d({
    this.moveLeft = 'camera_left',
    this.moveRight = 'camera_right',
    this.moveDown = 'camera_down',
    this.moveUp = 'camera_up',
    this.moveForward = 'camera_forward',
    this.moveBack = 'camera_back',
    this.lookHorizontal = 'camera_look_x',
    this.lookVertical = 'camera_look_y',
    this.panHorizontal = 'camera_pan_x',
    this.panVertical = 'camera_pan_y',
    this.dollyIn = 'camera_dolly_in',
    this.dollyOut = 'camera_dolly_out',
    this.dollyAnalog = 'camera_dolly',
    this.boost = 'camera_boost',
    this.lookSpeed = 2.4,
    this.panSpeed = 1,
    this.dollySpeed = 2,
    this.enabled = true,
  }) : assert(lookSpeed >= 0 && lookSpeed < double.infinity),
       assert(panSpeed >= 0 && panSpeed < double.infinity),
       assert(dollySpeed >= 0 && dollySpeed < double.infinity);

  final String moveLeft;
  final String moveRight;
  final String moveDown;
  final String moveUp;
  final String moveForward;
  final String moveBack;
  final String lookHorizontal;
  final String lookVertical;
  final String panHorizontal;
  final String panVertical;
  final String dollyIn;
  final String dollyOut;
  final String dollyAnalog;
  final String boost;
  final double lookSpeed;
  final double panSpeed;
  final double dollySpeed;
  final bool enabled;
}

class SceneCameraControllerPlugin implements GamePlugin {
  const SceneCameraControllerPlugin();

  @override
  String get name => 'node.camera_controllers';

  @override
  void build(GameApp app) {
    app
      ..addPlugin(const TransformPlugin())
      ..addPlugin(const InputPlugin())
      ..addSystem(
        ScheduleLabel.update,
        const _SceneCameraActionInputSystem(),
        label: 'camera.action_input',
        before: const {'camera.controllers'},
      )
      ..addSystem(
        ScheduleLabel.update,
        const _SceneCameraControllerSystem(),
        label: 'camera.controllers',
      );
  }
}

class _SceneCameraActionInputSystem implements EngineSystem {
  const _SceneCameraActionInputSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final input = context.resources.get<ActionInput>();
    for (final (entity, mapping)
        in context.world.query<SceneCameraActionMap3d>()) {
      if (!mapping.enabled) continue;
      final controller = context.world.maybeGet<SceneCameraController3d>(
        entity,
      );
      if (controller == null || !controller.enabled) continue;
      controller.moveIntent.add(
        Vector3(
          input.axis(mapping.moveLeft, mapping.moveRight),
          input.axis(mapping.moveDown, mapping.moveUp),
          input.axis(mapping.moveBack, mapping.moveForward),
        ),
      );
      controller.lookIntent.add(
        Vector2(
              input.value(mapping.lookHorizontal),
              input.value(mapping.lookVertical),
            ) *
            (mapping.lookSpeed * deltaSeconds),
      );
      controller.panIntent.add(
        Vector2(
              input.value(mapping.panHorizontal),
              input.value(mapping.panVertical),
            ) *
            (mapping.panSpeed * deltaSeconds),
      );
      controller.dollyIntent +=
          (input.axis(mapping.dollyOut, mapping.dollyIn) +
              input.value(mapping.dollyAnalog)) *
          mapping.dollySpeed *
          deltaSeconds;
      controller.boost = input.pressed(mapping.boost);
    }
  }
}

class _SceneCameraControllerSystem implements EngineSystem {
  const _SceneCameraControllerSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final dt = deltaSeconds.clamp(0.0, .1).toDouble();
    for (final (entity, controller)
        in context.world.query<SceneCameraController3d>()) {
      if (!controller.enabled) continue;
      final local = context.world.maybeGet<LocalTransform>(entity);
      if (local == null) continue;
      controller
        ..yaw += controller.lookIntent.x
        ..pitch = (controller.pitch + controller.lookIntent.y).clamp(
          controller.minPitch,
          controller.maxPitch,
        )
        ..distance = (controller.distance * math.exp(-controller.dollyIntent))
            .clamp(controller.minDistance, controller.maxDistance);
      controller.lookIntent.setZero();
      controller.dollyIntent = 0;

      switch (controller.kind) {
        case SceneCameraControllerKind.fly:
          _updateFly(context, entity, local, controller, dt);
        case SceneCameraControllerKind.orbit:
        case SceneCameraControllerKind.follow:
          _updateOrbit(context, entity, local, controller, dt);
      }
      controller
        ..moveIntent.setZero()
        ..panIntent.setZero();
    }
  }

  void _updateFly(
    EngineContext context,
    Entity entity,
    LocalTransform local,
    SceneCameraController3d controller,
    double dt,
  ) {
    if (!controller._initialized) {
      controller._position.setFrom(_worldPosition(context, entity));
      controller._initialized = true;
    }
    final forward = _forward(controller.yaw, controller.pitch);
    final flatForward = Vector3(forward.x, 0, forward.z);
    if (flatForward.length2 > 0) flatForward.normalize();
    final right = Vector3(
      math.cos(controller.yaw),
      0,
      -math.sin(controller.yaw),
    );
    final desired = right * controller.moveIntent.x;
    desired.addScaled(
      controller.moveVertical ? forward : flatForward,
      controller.moveIntent.z,
    );
    if (controller.moveVertical) desired.y += controller.moveIntent.y;
    if (desired.length2 > 1) desired.normalize();
    desired.scale(
      controller.moveSpeed *
          (controller.boost ? controller.boostMultiplier : 1),
    );
    final response = _response(controller.movementSmoothing, dt);
    controller._velocity.addScaled(desired - controller._velocity, response);
    controller._position.addScaled(controller._velocity, dt);
    _setWorldPose(
      context,
      entity,
      local,
      controller._position,
      controller._position + forward,
    );
  }

  void _updateOrbit(
    EngineContext context,
    Entity entity,
    LocalTransform local,
    SceneCameraController3d controller,
    double dt,
  ) {
    final targetEntity = controller.targetEntity;
    final target = targetEntity != null && context.world.isAlive(targetEntity)
        ? _worldPosition(context, targetEntity) +
              Vector3(0, controller.lookHeight, 0)
        : controller.target;
    final horizontal = math.cos(controller.pitch) * controller.distance;
    final desiredPosition =
        target +
        Vector3(-math.sin(controller.yaw), 0, -math.cos(controller.yaw)) *
            horizontal +
        Vector3(0, math.sin(controller.pitch) * controller.distance, 0);
    if (!controller._initialized) {
      controller
        .._position.setFrom(desiredPosition)
        .._smoothedTarget.setFrom(target)
        .._initialized = true;
    } else {
      final response = _response(controller.smoothing, dt);
      controller
        .._position.addScaled(desiredPosition - controller._position, response)
        .._smoothedTarget.addScaled(
          target - controller._smoothedTarget,
          response,
        );
    }
    if (controller.panIntent.length2 > 0) {
      final forward = (controller._smoothedTarget - controller._position)
        ..normalize();
      final right = Vector3(0, 1, 0).cross(forward)..normalize();
      final up = forward.cross(right)..normalize();
      controller.target.addScaled(
        right,
        controller.panIntent.x * controller.distance,
      );
      controller.target.addScaled(
        up,
        controller.panIntent.y * controller.distance,
      );
    }
    _setWorldPose(
      context,
      entity,
      local,
      controller._position,
      controller._smoothedTarget,
    );
  }

  double _response(double smoothing, double dt) =>
      smoothing <= 0 ? 1 : 1 - math.exp(-4.605170185988091 * dt / smoothing);

  Vector3 _forward(double yaw, double pitch) {
    final cp = math.cos(pitch);
    return Vector3(-math.sin(yaw) * cp, math.sin(pitch), -math.cos(yaw) * cp);
  }

  Vector3 _worldPosition(EngineContext context, Entity entity) {
    Matrix4 resolve(Entity current, Set<Entity> visiting) {
      if (!visiting.add(current)) {
        throw StateError('Transform hierarchy contains a cycle at $current');
      }
      final matrix = context.world.get<LocalTransform>(current).matrix();
      final parent = context.world.maybeGet<Parent>(current)?.entity;
      return parent == null ? matrix : resolve(parent, visiting) * matrix;
    }

    return resolve(entity, <Entity>{}).getTranslation();
  }

  void _setWorldPose(
    EngineContext context,
    Entity entity,
    LocalTransform local,
    Vector3 position,
    Vector3 target,
  ) {
    final forward = (target - position)..normalize();
    var right = Vector3(0, 1, 0).cross(forward);
    if (right.length2 < 1e-10) right = Vector3(1, 0, 0);
    right.normalize();
    final up = forward.cross(right)..normalize();
    final rotation = Quaternion.fromRotation(
      Matrix3.columns(right, up, forward),
    );
    var world = Matrix4.compose(position, rotation, local.scale);
    final parent = context.world.maybeGet<Parent>(entity)?.entity;
    if (parent != null) {
      final parentWorld = context.world
          .maybeGet<GlobalTransform>(parent)
          ?.matrix;
      if (parentWorld != null) {
        world = Matrix4.copy(parentWorld)..invert();
        world.multiply(Matrix4.compose(position, rotation, local.scale));
      }
    }
    world.decompose(local.translation, local.rotation, local.scale);
  }
}
