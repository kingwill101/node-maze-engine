import 'package:flutter_scene/physics.dart' as physics;
import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:scene/physics.dart' as sim;
import 'package:vector_math/vector_math.dart';

void main() {
  test(
    'physics plugin registers colliders and maps scene query hits',
    () async {
      final app = GameApp()..addPlugin(PhysicsPlugin());
      final near = app.context.world.create([
        LocalTransform(translation: Vector3(0, 0, 2)),
        PhysicsCollider3d.box(Vector3.all(.5), layer: 1 << 2),
      ]);
      app.context.world.create([
        LocalTransform(translation: Vector3(0, 0, 5)),
        PhysicsCollider3d.sphere(.5, layer: 1 << 3),
      ]);

      app.update(1 / 60);
      final runtime = app.context.resources.get<PhysicsRuntime>();

      expect(runtime.backendName, 'basic');
      expect(
        runtime
            .raycast(Vector3.zero(), Vector3(0, 0, 1), layerMask: 1 << 2)
            ?.entity,
        near,
      );
      expect(runtime.overlapSphere(Vector3(0, 0, 2), 1, layerMask: 1 << 2), [
        near,
      ]);
      expect(
        runtime
            .shapeCast(
              physics.SphereShape(radius: .25),
              Matrix4.identity(),
              Vector3(0, 0, 1),
              10,
              layerMask: 1 << 2,
            )
            ?.entity,
        near,
      );
      await app.dispose();
    },
  );

  test('trigger lifecycle is emitted as typed ECS events', () async {
    final app = GameApp()..addPlugin(PhysicsPlugin());
    final solid = app.context.world.create([
      LocalTransform(),
      PhysicsCollider3d.box(Vector3.all(1)),
    ]);
    final trigger = app.context.world.create([
      LocalTransform(),
      PhysicsBody3d(kind: physics.BodyType.kinematic),
      PhysicsCollider3d.sphere(1, isTrigger: true),
    ]);
    final events = <PhysicsContactEvent>[];
    app.context.events.on<PhysicsContactEvent>(events.add);

    app.update(1 / 60);
    await Future<void>.delayed(Duration.zero);

    expect(events, hasLength(1));
    expect(events.single.phase, PhysicsContactPhase.triggerEntered);
    expect({events.single.entityA, events.single.entityB}, {solid, trigger});
    final runtime = app.context.resources.get<PhysicsRuntime>();
    expect(
      runtime.contactsSince(0).single.event.phase,
      PhysicsContactPhase.triggerEntered,
    );

    app.context.world.get<LocalTransform>(trigger).translation.x = 10;
    app.update(1 / 60);
    await Future<void>.delayed(Duration.zero);

    expect(events.last.phase, PhysicsContactPhase.triggerExited);
    await app.dispose();
  });

  test(
    'portable joints remain authored on backends without joint support',
    () async {
      final app = GameApp()..addPlugin(PhysicsPlugin());
      final entity = app.context.world.create([
        LocalTransform(),
        PhysicsCollider3d.box(Vector3.all(1)),
        PhysicsJoint3d(kind: PhysicsJointKind.revolute, axis: Vector3(0, 1, 0)),
      ]);

      app.update(1 / 60);

      expect(app.context.world.has<PhysicsJoint3d>(entity), isTrue);
      expect(
        app.context.resources.get<PhysicsRuntime>().supportsJoints,
        isFalse,
      );
      await app.dispose();
    },
  );

  test('generic joint maps all six axes and motors to the backend', () async {
    final simulation = _JointSimulation();
    final app = GameApp()..addPlugin(PhysicsPlugin(simulation: simulation));
    final connected = app.context.world.create([
      LocalTransform(),
      PhysicsCollider3d.box(Vector3.all(1)),
    ]);
    app.context.world.create([
      LocalTransform(),
      PhysicsCollider3d.box(Vector3.all(.5)),
      PhysicsJoint3d(
        kind: PhysicsJointKind.generic,
        connectedEntity: connected,
        axes: {
          PhysicsJointAxis.linearX: const PhysicsJointAxis3d.locked(),
          PhysicsJointAxis.linearY: const PhysicsJointAxis3d(
            motion: PhysicsJointMotion.limited,
            lowerLimit: -2,
            upperLimit: 3,
            motor: PhysicsJointMotor3d(
              targetVelocity: 4,
              maxForce: 9,
              model: PhysicsJointMotorModel.force,
            ),
          ),
        },
      ),
    ]);

    app.update(1 / 60);

    final joint = simulation.created.single as sim.GenericJointDesc;
    expect(joint.axes, hasLength(6));
    expect(
      joint.axes[sim.JointAxis.linearX.index].motion,
      sim.JointAxisMotion.locked,
    );
    final limited = joint.axes[sim.JointAxis.linearY.index];
    expect(limited.motion, sim.JointAxisMotion.limited);
    expect(limited.lowerLimit, -2);
    expect(limited.upperLimit, 3);
    expect(limited.motor?.targetVelocity, 4);
    expect(limited.motor?.maxForce, 9);
    expect(limited.motor?.model, sim.JointMotorModel.force);
    expect(
      joint.axes[sim.JointAxis.angularZ.index].motion,
      sim.JointAxisMotion.free,
    );
    await app.dispose();
  });

  test('removing collider cleans its backend registration', () async {
    final app = GameApp()..addPlugin(PhysicsPlugin());
    final entity = app.context.world.create([
      LocalTransform(translation: Vector3(0, 0, 2)),
      PhysicsCollider3d.sphere(1),
    ]);
    app.update(1 / 60);
    expect(
      app.context.resources.get<PhysicsRuntime>().raycast(
        Vector3.zero(),
        Vector3(0, 0, 1),
      ),
      isNotNull,
    );

    app.context.world.remove<PhysicsCollider3d>(entity);
    app.update(1 / 60);

    expect(
      app.context.resources.get<PhysicsRuntime>().raycast(
        Vector3.zero(),
        Vector3(0, 0, 1),
      ),
      isNull,
    );
    await app.dispose();
  });

  test('default backend clearly rejects unsupported dynamic bodies', () {
    final app = GameApp()..addPlugin(PhysicsPlugin());
    app.context.world.create([
      LocalTransform(),
      PhysicsBody3d(kind: physics.BodyType.dynamic_),
      PhysicsCollider3d.sphere(1),
    ]);

    expect(() => app.update(1 / 60), throwsUnsupportedError);
  });
}

class _JointSimulation extends physics.BasicSimulation {
  final List<sim.JointDesc> created = [];

  @override
  bool get supportsJoints => true;

  @override
  int createJoint(sim.JointDesc desc) {
    created.add(desc);
    return created.length;
  }

  @override
  void updateJoint(int jointHandle, sim.JointDesc desc) {}

  @override
  void destroyJoint(int jointHandle) {}
}
