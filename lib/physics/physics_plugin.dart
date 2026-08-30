import 'dart:async';

import 'package:scene/physics.dart' as physics;
import 'package:vector_math/vector_math.dart';

import '../engine/app.dart';
import '../engine/core_plugins.dart';
import '../engine/entity.dart';
import '../engine/plugin.dart';
import '../engine/resources.dart';
import '../engine/system.dart';
import '../engine/schedule.dart';

/// Backend-neutral body configuration. Dynamic bodies require a solver backend.
class PhysicsBody3d {
  PhysicsBody3d({
    this.kind = physics.BodyType.fixed,
    this.mass,
    Vector3? linearVelocity,
    Vector3? angularVelocity,
    this.linearDamping = 0,
    this.angularDamping = 0,
    this.gravityScale = 1,
    this.continuousCollisionDetection = false,
    Vector3? linearAxisFactor,
    Vector3? angularAxisFactor,
  }) : linearVelocity = linearVelocity ?? Vector3.zero(),
       angularVelocity = angularVelocity ?? Vector3.zero(),
       linearAxisFactor = linearAxisFactor ?? Vector3.all(1),
       angularAxisFactor = angularAxisFactor ?? Vector3.all(1);

  final physics.BodyType kind;
  final double? mass;
  final Vector3 linearVelocity;
  final Vector3 angularVelocity;
  final double linearDamping;
  final double angularDamping;
  final double gravityScale;
  final bool continuousCollisionDetection;
  final Vector3 linearAxisFactor;
  final Vector3 angularAxisFactor;
}

/// Collision geometry attached to an entity body.
class PhysicsCollider3d {
  PhysicsCollider3d({
    required this.shape,
    this.material = physics.PhysicsMaterial.defaultMaterial,
    this.isTrigger = false,
    Matrix4? localPose,
    this.layer = 0xFFFFFFFF,
    this.mask = 0xFFFFFFFF,
  }) : localPose = localPose ?? Matrix4.identity();

  PhysicsCollider3d.box(
    Vector3 halfExtents, {
    physics.PhysicsMaterial material = physics.PhysicsMaterial.defaultMaterial,
    bool isTrigger = false,
    Matrix4? localPose,
    int layer = 0xFFFFFFFF,
    int mask = 0xFFFFFFFF,
  }) : this(
         shape: physics.BoxShape(halfExtents: halfExtents),
         material: material,
         isTrigger: isTrigger,
         localPose: localPose,
         layer: layer,
         mask: mask,
       );

  PhysicsCollider3d.sphere(
    double radius, {
    physics.PhysicsMaterial material = physics.PhysicsMaterial.defaultMaterial,
    bool isTrigger = false,
    Matrix4? localPose,
    int layer = 0xFFFFFFFF,
    int mask = 0xFFFFFFFF,
  }) : this(
         shape: physics.SphereShape(radius: radius),
         material: material,
         isTrigger: isTrigger,
         localPose: localPose,
         layer: layer,
         mask: mask,
       );

  final physics.Shape shape;
  final physics.PhysicsMaterial material;
  final bool isTrigger;
  final Matrix4 localPose;
  final int layer;
  final int mask;
}

enum PhysicsContactPhase { began, ended, triggerEntered, triggerExited }

class PhysicsContactEvent {
  const PhysicsContactEvent({
    required this.phase,
    required this.entityA,
    required this.entityB,
    this.contacts = const [],
  });

  final PhysicsContactPhase phase;
  final Entity entityA;
  final Entity entityB;
  final List<physics.ContactPoint> contacts;
}

class PhysicsRayHit {
  const PhysicsRayHit({
    required this.entity,
    required this.point,
    required this.normal,
    required this.distance,
  });

  final Entity entity;
  final Vector3 point;
  final Vector3 normal;
  final double distance;
}

enum PhysicsJointKind { fixed, spherical, revolute, prismatic, generic }

enum PhysicsJointAxis {
  linearX,
  linearY,
  linearZ,
  angularX,
  angularY,
  angularZ,
}

enum PhysicsJointMotion { locked, free, limited }

enum PhysicsJointMotorModel { acceleration, force }

class PhysicsJointMotor3d {
  const PhysicsJointMotor3d({
    this.targetPosition = 0,
    this.targetVelocity = 0,
    this.stiffness = 0,
    this.damping = 0,
    this.maxForce = double.infinity,
    this.model = PhysicsJointMotorModel.acceleration,
  });

  final double targetPosition;
  final double targetVelocity;
  final double stiffness;
  final double damping;
  final double maxForce;
  final PhysicsJointMotorModel model;
}

class PhysicsJointAxis3d {
  const PhysicsJointAxis3d({
    this.motion = PhysicsJointMotion.free,
    this.lowerLimit = 0,
    this.upperLimit = 0,
    this.motor,
  });

  const PhysicsJointAxis3d.locked()
    : motion = PhysicsJointMotion.locked,
      lowerLimit = 0,
      upperLimit = 0,
      motor = null;

  final PhysicsJointMotion motion;
  final double lowerLimit;
  final double upperLimit;
  final PhysicsJointMotor3d? motor;
}

/// Backend-neutral constraint authored as an ECS component.
///
/// When [connectedEntity] is null the joint is anchored to the world.
class PhysicsJoint3d {
  PhysicsJoint3d({
    this.kind = PhysicsJointKind.fixed,
    this.connectedEntity,
    Vector3? localAnchor,
    Vector3? connectedAnchor,
    Vector3? axis,
    Quaternion? localBasis,
    Quaternion? connectedBasis,
    Map<PhysicsJointAxis, PhysicsJointAxis3d>? axes,
    this.lowerLimit,
    this.upperLimit,
    this.motorTargetVelocity,
    this.motorMaxForce,
    this.collisionsEnabled = false,
  }) : localAnchor = localAnchor ?? Vector3.zero(),
       connectedAnchor = connectedAnchor ?? Vector3.zero(),
       axis = axis ?? Vector3(1, 0, 0),
       localBasis = localBasis ?? Quaternion.identity(),
       connectedBasis = connectedBasis ?? Quaternion.identity(),
       axes = Map.unmodifiable(axes ?? const {});

  final PhysicsJointKind kind;
  final Entity? connectedEntity;
  final Vector3 localAnchor;
  final Vector3 connectedAnchor;
  final Vector3 axis;
  final Quaternion localBasis;
  final Quaternion connectedBasis;
  final Map<PhysicsJointAxis, PhysicsJointAxis3d> axes;
  final double? lowerLimit;
  final double? upperLimit;
  final double? motorTargetVelocity;
  final double? motorMaxForce;
  final bool collisionsEnabled;
}

/// ECS-owned kinematic move-and-slide controller.
class PhysicsCharacterController3d {
  PhysicsCharacterController3d({
    Vector3? up,
    this.offset = .01,
    this.slide = true,
    this.maxSlopeClimbAngle = .7853981633974483,
    this.minSlopeSlideAngle = .7853981633974483,
    this.snapToGround = .1,
    this.autostep = false,
    this.autostepMaxHeight = .3,
    this.autostepMinWidth = .1,
    this.autostepIncludeDynamicBodies = true,
    this.mass = 0,
  }) : up = up ?? Vector3(0, 1, 0);

  final Vector3 up;
  final double offset;
  final bool slide;
  final double maxSlopeClimbAngle;
  final double minSlopeSlideAngle;
  final double? snapToGround;
  final bool autostep;
  final double autostepMaxHeight;
  final double autostepMinWidth;
  final bool autostepIncludeDynamicBodies;
  final double mass;

  final Vector3 desiredTranslation = Vector3.zero();
  bool grounded = false;
  bool slidingDownSlope = false;
}

class PhysicsContactRecord {
  const PhysicsContactRecord(this.sequence, this.event);

  final int sequence;
  final PhysicsContactEvent event;
}

/// ECS-facing owner and query interface for a Flutter Scene physics backend.
class PhysicsRuntime implements DisposableResource {
  PhysicsRuntime(this.simulation, this.context) {
    _collisionSubscription = simulation.collisions.listen(_onCollision);
  }

  final physics.PhysicsSimulation simulation;
  final EngineContext context;
  final Map<Entity, _PhysicsRegistration> _registrations = {};
  final Map<int, Entity> _colliderEntities = {};
  final Map<Entity, _PhysicsJointRegistration> _joints = {};
  final List<PhysicsContactRecord> _contactHistory = [];
  int _contactSequence = 0;
  late final StreamSubscription<physics.SimCollisionEvent>
  _collisionSubscription;

  String get backendName => simulation.backendName;

  bool get supportsJoints => simulation.supportsJoints;
  bool get supportsCharacters => simulation.supportsCharacters;

  List<PhysicsContactRecord> contactsSince(int sequence) => _contactHistory
      .where((record) => record.sequence > sequence)
      .toList(growable: false);

  physics.CharacterMovement moveCharacter(
    Entity entity,
    Vector3 desiredTranslation, {
    double? deltaSeconds,
  }) {
    if (!supportsCharacters) {
      throw UnsupportedError('$backendName has no character controller');
    }
    final registration = _requireRegistration(entity);
    final controller = context.world.get<PhysicsCharacterController3d>(entity);
    final movement = simulation.moveCharacter(
      registration.colliderHandles.first,
      position: registration.target.worldTranslation,
      desiredTranslation: desiredTranslation,
      deltaSeconds: deltaSeconds,
      up: controller.up,
      offset: controller.offset,
      slide: controller.slide,
      maxSlopeClimbAngle: controller.maxSlopeClimbAngle,
      minSlopeSlideAngle: controller.minSlopeSlideAngle,
      snapToGround: controller.snapToGround,
      autostep: controller.autostep,
      autostepMaxHeight: controller.autostepMaxHeight,
      autostepMinWidth: controller.autostepMinWidth,
      autostepIncludeDynamicBodies: controller.autostepIncludeDynamicBodies,
      characterMass: controller.mass,
    );
    registration.target.setWorldPose(
      registration.target.worldTranslation + movement.translation,
      registration.target.worldRotation,
    );
    controller
      ..grounded = movement.grounded
      ..slidingDownSlope = movement.slidingDownSlope;
    return movement;
  }

  PhysicsRayHit? raycast(
    Vector3 origin,
    Vector3 direction, {
    double maxDistance = double.infinity,
    int layerMask = 0xFFFFFFFF,
    bool includeTriggers = false,
  }) {
    final hit = simulation.raycast(
      Ray.originDirection(origin, direction.normalized()),
      maxDistance: maxDistance,
      layerMask: layerMask,
      includeTriggers: includeTriggers,
    );
    return hit == null ? null : _rayHit(hit);
  }

  List<PhysicsRayHit> raycastAll(
    Vector3 origin,
    Vector3 direction, {
    double maxDistance = double.infinity,
    int layerMask = 0xFFFFFFFF,
    bool includeTriggers = false,
  }) => simulation
      .raycastAll(
        Ray.originDirection(origin, direction.normalized()),
        maxDistance: maxDistance,
        layerMask: layerMask,
        includeTriggers: includeTriggers,
      )
      .map(_rayHit)
      .toList(growable: false);

  List<Entity> overlapSphere(
    Vector3 center,
    double radius, {
    int layerMask = 0xFFFFFFFF,
    bool includeTriggers = false,
  }) => simulation
      .overlapSphere(
        center,
        radius,
        layerMask: layerMask,
        includeTriggers: includeTriggers,
      )
      .map((hit) => _colliderEntities[hit.colliderHandle])
      .whereType<Entity>()
      .toSet()
      .toList(growable: false);

  List<Entity> overlapBox(
    Vector3 center,
    Vector3 halfExtents, {
    Quaternion? rotation,
    int layerMask = 0xFFFFFFFF,
    bool includeTriggers = false,
  }) => simulation
      .overlapBox(
        center,
        halfExtents,
        rotation ?? Quaternion.identity(),
        layerMask: layerMask,
        includeTriggers: includeTriggers,
      )
      .map((hit) => _colliderEntities[hit.colliderHandle])
      .whereType<Entity>()
      .toSet()
      .toList(growable: false);

  PhysicsRayHit? shapeCast(
    physics.Shape shape,
    Matrix4 from,
    Vector3 direction,
    double distance, {
    int layerMask = 0xFFFFFFFF,
    bool includeTriggers = false,
  }) {
    final hit = simulation.shapeCast(
      shape,
      from,
      direction.normalized(),
      distance,
      layerMask: layerMask,
      includeTriggers: includeTriggers,
    );
    return hit == null ? null : _rayHit(hit);
  }

  void setLinearVelocity(Entity entity, Vector3 velocity) {
    final registration = _requireRegistration(entity);
    registration.body?.linearVelocity.setFrom(velocity);
    simulation.setBodyLinearVelocity(registration.bodyHandle, velocity);
  }

  Vector3 linearVelocity(Entity entity) => simulation.readBodyLinearVelocity(
    _requireRegistration(entity).bodyHandle,
  );

  void applyImpulse(Entity entity, Vector3 impulse, {Vector3? atWorldPoint}) {
    simulation.applyImpulse(
      _requireRegistration(entity).bodyHandle,
      impulse,
      atWorldPoint: atWorldPoint,
    );
  }

  void applyForce(Entity entity, Vector3 force, {Vector3? atWorldPoint}) =>
      simulation.applyForce(
        _requireRegistration(entity).bodyHandle,
        force,
        atWorldPoint: atWorldPoint,
      );

  _PhysicsRegistration _requireRegistration(Entity entity) =>
      _registrations[entity] ??
      (throw StateError('$entity has no registered physics body'));

  PhysicsRayHit _rayHit(physics.SimRaycastHit hit) => PhysicsRayHit(
    entity: _colliderEntities[hit.colliderHandle]!,
    point: hit.worldPoint,
    normal: hit.worldNormal,
    distance: hit.distance,
  );

  void _onCollision(physics.SimCollisionEvent event) {
    final a = _colliderEntities[event.colliderHandleA];
    final b = _colliderEntities[event.colliderHandleB];
    if (a == null || b == null) return;
    final phase = switch (event) {
      physics.SimCollisionBegan() => PhysicsContactPhase.began,
      physics.SimCollisionEnded() => PhysicsContactPhase.ended,
      physics.SimTriggerEntered() => PhysicsContactPhase.triggerEntered,
      physics.SimTriggerExited() => PhysicsContactPhase.triggerExited,
    };
    final contact = PhysicsContactEvent(
      phase: phase,
      entityA: a,
      entityB: b,
      contacts: event is physics.SimCollisionBegan ? event.contacts : const [],
    );
    context.events.emit(contact);
    _contactHistory.add(PhysicsContactRecord(++_contactSequence, contact));
    if (_contactHistory.length > 256) _contactHistory.removeAt(0);
  }

  @override
  Future<void> dispose() async {
    await _collisionSubscription.cancel();
    simulation.dispose();
    _registrations.clear();
    _colliderEntities.clear();
    _joints.clear();
    _contactHistory.clear();
  }
}

class PhysicsPlugin implements GamePlugin {
  PhysicsPlugin({physics.PhysicsSimulation? simulation})
    : simulation = simulation ?? physics.BasicSimulation();

  final physics.PhysicsSimulation simulation;

  @override
  String get name => 'node.physics';

  @override
  void build(GameApp app) {
    simulation.fixedTimestep = app.fixedDelta;
    final runtime = PhysicsRuntime(simulation, app.context);
    app
      ..addPlugin(const TransformPlugin())
      ..insertResource(runtime)
      ..addSystem(
        ScheduleLabel.fixedPreUpdate,
        const _PhysicsSyncSystem(),
        label: 'physics.sync',
      )
      ..addSystem(
        ScheduleLabel.fixedPreUpdate,
        const _PhysicsCharacterSystem(),
        label: 'physics.characters',
        after: const {'physics.sync'},
      )
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const _PhysicsStepSystem(),
        label: 'physics.step',
      )
      ..addSystem(
        ScheduleLabel.postUpdate,
        const _PhysicsInterpolationSystem(),
        label: 'physics.interpolate',
        before: const {'transform.propagate'},
      );
  }
}

class _PhysicsSyncSystem implements EngineSystem {
  const _PhysicsSyncSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final runtime = context.resources.get<PhysicsRuntime>();
    final desired = <Entity>{
      for (final (entity, _)
          in context.world.queryUnordered<PhysicsCollider3d>())
        entity,
    };
    for (final entity in runtime._registrations.keys.toList()) {
      if (!desired.contains(entity) || !context.world.isAlive(entity)) {
        _unregister(runtime, entity);
      }
    }
    for (final entity in desired) {
      final collider = context.world.get<PhysicsCollider3d>(entity);
      final body = context.world.maybeGet<PhysicsBody3d>(entity);
      final existing = runtime._registrations[entity];
      if (existing == null ||
          !identical(existing.collider, collider) ||
          !identical(existing.body, body)) {
        if (existing != null) _unregister(runtime, entity);
        _register(runtime, entity, body, collider);
      } else if (body?.kind == physics.BodyType.kinematic) {
        final pose = existing.target;
        runtime.simulation.setBodyKinematicTargetPose(
          existing.bodyHandle,
          pose.worldTranslation,
          pose.worldRotation,
        );
      }
    }
    _syncJoints(runtime);
  }

  void _syncJoints(PhysicsRuntime runtime) {
    final desired = <Entity>{
      for (final (entity, _)
          in runtime.context.world.queryUnordered<PhysicsJoint3d>())
        entity,
    };
    for (final entity in runtime._joints.keys.toList()) {
      final registration = runtime._joints[entity]!;
      final joint = runtime.context.world.maybeGet<PhysicsJoint3d>(entity);
      if (!desired.contains(entity) ||
          !runtime.context.world.isAlive(entity) ||
          !identical(registration.joint, joint)) {
        _unregisterJoint(runtime, entity);
      }
    }
    if (!runtime.supportsJoints) return;
    for (final entity in desired) {
      if (runtime._joints.containsKey(entity)) continue;
      final own = runtime._registrations[entity];
      final joint = runtime.context.world.get<PhysicsJoint3d>(entity);
      if (own == null) continue;
      final connected = joint.connectedEntity;
      final int bodyB;
      int? anchorHandle;
      if (connected == null) {
        bodyB = anchorHandle = runtime.simulation.createAnchorBody();
      } else {
        final other = runtime._registrations[connected];
        if (other == null) continue;
        bodyB = other.bodyHandle;
      }
      final desc = _jointDescription(joint, own.bodyHandle, bodyB);
      final handle = runtime.simulation.createJoint(desc);
      runtime._joints[entity] = _PhysicsJointRegistration(
        handle,
        anchorHandle,
        joint,
      );
    }
  }

  physics.JointDesc _jointDescription(
    PhysicsJoint3d joint,
    int bodyA,
    int bodyB,
  ) => switch (joint.kind) {
    PhysicsJointKind.fixed => physics.FixedJointDesc(
      bodyA: bodyA,
      bodyB: bodyB,
      localAnchorA: joint.localAnchor,
      localAnchorB: joint.connectedAnchor,
      collisionsEnabled: joint.collisionsEnabled,
    ),
    PhysicsJointKind.spherical => physics.SphericalJointDesc(
      bodyA: bodyA,
      bodyB: bodyB,
      localAnchorA: joint.localAnchor,
      localAnchorB: joint.connectedAnchor,
      collisionsEnabled: joint.collisionsEnabled,
    ),
    PhysicsJointKind.revolute => physics.RevoluteJointDesc(
      bodyA: bodyA,
      bodyB: bodyB,
      localAnchorA: joint.localAnchor,
      localAnchorB: joint.connectedAnchor,
      localAxisA: joint.axis,
      localAxisB: joint.axis,
      lowerLimit: joint.lowerLimit,
      upperLimit: joint.upperLimit,
      motorTargetVelocity: joint.motorTargetVelocity,
      motorMaxForce: joint.motorMaxForce,
      collisionsEnabled: joint.collisionsEnabled,
    ),
    PhysicsJointKind.prismatic => physics.PrismaticJointDesc(
      bodyA: bodyA,
      bodyB: bodyB,
      localAnchorA: joint.localAnchor,
      localAnchorB: joint.connectedAnchor,
      localAxisA: joint.axis,
      localAxisB: joint.axis,
      lowerLimit: joint.lowerLimit,
      upperLimit: joint.upperLimit,
      motorTargetVelocity: joint.motorTargetVelocity,
      motorMaxForce: joint.motorMaxForce,
      collisionsEnabled: joint.collisionsEnabled,
    ),
    PhysicsJointKind.generic => physics.GenericJointDesc(
      bodyA: bodyA,
      bodyB: bodyB,
      localAnchorA: joint.localAnchor,
      localAnchorB: joint.connectedAnchor,
      localBasisA: joint.localBasis,
      localBasisB: joint.connectedBasis,
      axes: [
        for (final axis in PhysicsJointAxis.values)
          _jointAxisConfig(joint.axes[axis]),
      ],
      collisionsEnabled: joint.collisionsEnabled,
    ),
  };

  physics.JointAxisConfig _jointAxisConfig(PhysicsJointAxis3d? config) {
    config ??= const PhysicsJointAxis3d();
    final motor = config.motor == null
        ? null
        : physics.JointMotor(
            targetPosition: config.motor!.targetPosition,
            targetVelocity: config.motor!.targetVelocity,
            stiffness: config.motor!.stiffness,
            damping: config.motor!.damping,
            maxForce: config.motor!.maxForce,
            model: switch (config.motor!.model) {
              PhysicsJointMotorModel.acceleration =>
                physics.JointMotorModel.acceleration,
              PhysicsJointMotorModel.force => physics.JointMotorModel.force,
            },
          );
    return switch (config.motion) {
      PhysicsJointMotion.locked => const physics.JointAxisConfig.locked(),
      PhysicsJointMotion.free => physics.JointAxisConfig.free(motor: motor),
      PhysicsJointMotion.limited => physics.JointAxisConfig.limited(
        config.lowerLimit,
        config.upperLimit,
        motor: motor,
      ),
    };
  }

  void _register(
    PhysicsRuntime runtime,
    Entity entity,
    PhysicsBody3d? body,
    PhysicsCollider3d collider,
  ) {
    final target = _EcsPoseTarget(runtime.context, entity);
    final bodyHandle = runtime.simulation.createBody(
      target: target,
      type: body?.kind ?? physics.BodyType.fixed,
      additionalMass: body?.mass,
    );
    if (body != null) {
      runtime.simulation
        ..setBodyLinearVelocity(bodyHandle, body.linearVelocity)
        ..setBodyAngularVelocity(bodyHandle, body.angularVelocity)
        ..setBodyLinearDamping(bodyHandle, body.linearDamping)
        ..setBodyAngularDamping(bodyHandle, body.angularDamping)
        ..setBodyGravityScale(bodyHandle, body.gravityScale)
        ..setBodyCcdEnabled(bodyHandle, body.continuousCollisionDetection)
        ..setBodyAxisLocks(
          bodyHandle,
          body.linearAxisFactor,
          body.angularAxisFactor,
        );
    }
    final colliderHandles = runtime.simulation.createColliders(
      bodyHandle,
      collider.shape,
      material: collider.material,
      isTrigger: collider.isTrigger,
      localPose: collider.localPose,
      collisionLayer: collider.layer,
      collisionMask: collider.mask,
    );
    if (colliderHandles.isEmpty) {
      runtime.simulation.destroyBody(bodyHandle);
      throw UnsupportedError(
        '${runtime.backendName} does not support ${collider.shape.runtimeType}',
      );
    }
    runtime._registrations[entity] = _PhysicsRegistration(
      bodyHandle,
      colliderHandles,
      target,
      body,
      collider,
    );
    for (final handle in colliderHandles) {
      runtime._colliderEntities[handle] = entity;
    }
  }

  void _unregister(PhysicsRuntime runtime, Entity entity) {
    for (final owner in runtime._joints.keys.toList()) {
      final joint = runtime._joints[owner]!.joint;
      if (owner == entity || joint.connectedEntity == entity) {
        _unregisterJoint(runtime, owner);
      }
    }
    final registration = runtime._registrations.remove(entity);
    if (registration == null) return;
    for (final handle in registration.colliderHandles) {
      runtime._colliderEntities.remove(handle);
      runtime.simulation.destroyCollider(handle);
    }
    runtime.simulation.destroyBody(registration.bodyHandle);
  }

  void _unregisterJoint(PhysicsRuntime runtime, Entity entity) {
    final registration = runtime._joints.remove(entity);
    if (registration == null) return;
    runtime.simulation.destroyJoint(registration.handle);
    final anchor = registration.anchorHandle;
    if (anchor != null) runtime.simulation.destroyAnchorBody(anchor);
  }
}

class _PhysicsCharacterSystem implements EngineSystem {
  const _PhysicsCharacterSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final runtime = context.resources.get<PhysicsRuntime>();
    if (!runtime.supportsCharacters) return;
    for (final (entity, controller)
        in context.world.queryUnordered<PhysicsCharacterController3d>()) {
      if (controller.desiredTranslation.length2 == 0 ||
          !runtime._registrations.containsKey(entity)) {
        continue;
      }
      runtime.moveCharacter(
        entity,
        controller.desiredTranslation,
        deltaSeconds: deltaSeconds,
      );
      controller.desiredTranslation.setZero();
    }
  }
}

class _PhysicsStepSystem implements EngineSystem {
  const _PhysicsStepSystem();

  @override
  void update(EngineContext context, double deltaSeconds) =>
      context.resources.get<PhysicsRuntime>().simulation.step(deltaSeconds);
}

class _PhysicsInterpolationSystem implements EngineSystem {
  const _PhysicsInterpolationSystem();

  @override
  void update(EngineContext context, double deltaSeconds) => context.resources
      .get<PhysicsRuntime>()
      .simulation
      .interpolatePoses(context.resources.get<FixedInterpolation>().alpha);
}

class _PhysicsRegistration {
  const _PhysicsRegistration(
    this.bodyHandle,
    this.colliderHandles,
    this.target,
    this.body,
    this.collider,
  );

  final int bodyHandle;
  final List<int> colliderHandles;
  final _EcsPoseTarget target;
  final PhysicsBody3d? body;
  final PhysicsCollider3d collider;
}

class _PhysicsJointRegistration {
  const _PhysicsJointRegistration(this.handle, this.anchorHandle, this.joint);

  final int handle;
  final int? anchorHandle;
  final PhysicsJoint3d joint;
}

class _EcsPoseTarget implements physics.PoseTarget {
  const _EcsPoseTarget(this.context, this.entity);

  final EngineContext context;
  final Entity entity;

  Matrix4 get _worldMatrix {
    Matrix4 resolve(Entity current, Set<Entity> visiting) {
      if (!visiting.add(current)) {
        throw StateError('Transform hierarchy contains a cycle at $current');
      }
      final result = context.world.get<LocalTransform>(current).matrix();
      final parent = context.world.maybeGet<Parent>(current)?.entity;
      if (parent != null) return resolve(parent, visiting) * result;
      return result;
    }

    return resolve(entity, <Entity>{});
  }

  @override
  Vector3 get worldTranslation => _worldMatrix.getTranslation();

  @override
  Quaternion get worldRotation {
    final translation = Vector3.zero();
    final rotation = Quaternion.identity();
    final scale = Vector3.zero();
    _worldMatrix.decompose(translation, rotation, scale);
    return rotation;
  }

  @override
  void setWorldPose(Vector3 translation, Quaternion rotation) {
    final local = context.world.get<LocalTransform>(entity);
    var world = Matrix4.compose(translation, rotation, local.scale);
    final parent = context.world.maybeGet<Parent>(entity)?.entity;
    if (parent != null) {
      final parentWorld = _EcsPoseTarget(context, parent)._worldMatrix;
      world = Matrix4.copy(parentWorld)..invert();
      world.multiply(Matrix4.compose(translation, rotation, local.scale));
    }
    world.decompose(local.translation, local.rotation, local.scale);
  }
}
