import 'dart:math' as math;

import 'package:node/node_engine.dart';
import 'package:vector_math/vector_math.dart';

const gardenPulseSchedule = CustomScheduleLabel('garden_pulse');

enum GardenPhase { orbiting, dormant }

GameApp createOrbitalGarden(
  LuaBehaviorScheduler scripts, {
  AssetSource assetSource = const MissingAssetSource(),
}) {
  final telemetry = GameApp()
    ..insertResource(GardenTelemetry())
    ..addSystem(
      ScheduleLabel.update,
      const GardenTelemetrySystem(),
      label: 'garden.telemetry',
      access: const SystemAccess(
        resourceReads: {'garden_telemetry_input'},
        resourceWrites: {'garden_telemetry'},
      ),
    );
  return createNodeApp(
    assetSource: assetSource,
    luaScheduler: scripts,
    // OrbitalGardenPlugin declares this dependency itself. Keeping the
    // bootstrap switch off makes that dependency visible in this example.
    renderer: false,
    luaFixedAfter: const {'garden.orbit'},
    luaFrameBefore: const {'garden.events'},
    plugins: const [OrbitalGardenPlugin()],
  )..addSubApp(
    'telemetry',
    telemetry,
    extract: (main, sub) {
      sub.resources.insert(
        GardenTelemetryInput(
          entityCount: main.world.entityCount,
          orbitsCompleted: main.resources.get<GardenStats>().orbitsCompleted,
        ),
      );
    },
  );
}

class OrbitalGardenPlugin implements DependentGamePlugin {
  const OrbitalGardenPlugin();

  @override
  Iterable<GamePlugin> get dependencies => const [
    SceneRenderPlugin(),
    SceneCameraControllerPlugin(),
  ];

  @override
  String get name => 'example.orbital_garden';

  @override
  void build(GameApp app) {
    app.context.resources.get<ActionInput>()
      ..bind('garden_left', const ['KeyA', 'ArrowLeft'])
      ..bind('garden_right', const ['KeyD', 'ArrowRight'])
      ..bind('garden_forward', const ['KeyW', 'ArrowUp'])
      ..bind('garden_back', const ['KeyS', 'ArrowDown'])
      ..bindAxis('garden_horizontal', 'GamepadLeftX')
      ..bindAxis('garden_horizontal', 'VirtualMoveX')
      ..bindAxis('garden_depth', 'GamepadLeftY')
      ..bindAxis('garden_depth', 'VirtualMoveY')
      ..bind('camera_zoom_in', const ['KeyQ'])
      ..bind('camera_zoom_out', const ['KeyE'])
      ..bindAxis('camera_look_x', 'GamepadRightX')
      ..bindAxis('camera_look_y', 'GamepadRightY');
    app.context.resources.get<AssetServer>()
      ..add(
        const TextAsset('The garden remembers every completed orbit.'),
        label: 'orbital_garden/lore.txt',
      )
      ..add(
        SceneArchiveAsset({
          'format': SceneArchive.format,
          'version': SceneArchive.version,
          'entities': [
            {
              'id': 1,
              'path': '/root/seed-marker',
              'transform': {'x': 0, 'y': 0, 'z': 0},
              'properties': {'kind': 'archive-seed'},
              'groups': ['garden-template'],
              'native_components': {
                'scene_mesh': {
                  'primitive': 'icosphere',
                  'width': .55,
                  'height': .55,
                  'depth': .55,
                },
                'scene_material': {
                  'kind': 'physically_based',
                  'color': '#ff78cf',
                  'emissive': 1.1,
                  'emissive_color': '#7cf6dc',
                  'metallic': .25,
                  'roughness': .2,
                },
                'scene_render_policy': {
                  'frustum_culled': true,
                  'light_channel_mask': 255,
                  'casts_shadows': true,
                },
                'scene_highlight': {
                  'color': [0.49, 0.96, 0.86, 1.0],
                },
                'scene_semantics': {
                  'label': 'Archived garden seed',
                  'hint': 'A Lua-powered orbiting scene instance',
                  'actions': ['tap'],
                  'bounds_min': {'x': -.3, 'y': -.3, 'z': -.3},
                  'bounds_max': {'x': .3, 'y': .3, 'z': .3},
                },
                'lua_behavior': {
                  'asset': 'assets/orbiting_probe.lua',
                  'enabled': true,
                },
              },
            },
          ],
        }),
        label: 'orbital_garden/seed.scene.json',
      );
    app
      ..registerComponent(
        ReflectedNativeComponent<OrbitMotion>(
          name: 'orbit_motion',
          schema: const {
            'defaults': {'radius': 3.0, 'speed': 1.0, 'phase': 0.0},
            'fields': {
              'radius': {'type': 'number', 'min': 0.1},
              'speed': {'type': 'number'},
              'phase': {'type': 'number'},
            },
            'allow_extra': false,
            'requires': {'local_transform': true},
          },
          encoder: (value) => {
            'radius': value.radius,
            'speed': value.speed,
            'phase': value.phase,
          },
          decoder: (raw) {
            final data = raw! as Map<Object?, Object?>;
            return OrbitMotion(
              radius: (data['radius']! as num).toDouble(),
              speed: (data['speed']! as num).toDouble(),
              phase: (data['phase']! as num).toDouble(),
            );
          },
        ),
      )
      ..registerComponent(
        ReflectedNativeComponent<GardenPilot>(
          name: 'garden_pilot',
          schema: const {
            'defaults': {'speed': 4.5},
            'fields': {
              'speed': {'type': 'number', 'min': 0.1},
            },
            'allow_extra': false,
            'requires': {'local_transform': true},
          },
          encoder: (value) => {'speed': value.speed},
          decoder: (raw) => GardenPilot(
            speed: ((raw! as Map<Object?, Object?>)['speed']! as num)
                .toDouble(),
          ),
        ),
      )
      ..registerResource(
        ReflectedNativeResource<GardenStats>(
          name: 'garden_stats',
          schema: const {
            'defaults': {'orbits_completed': 0},
            'fields': {
              'orbits_completed': {'type': 'integer', 'min': 0},
            },
            'allow_extra': false,
          },
          encoder: (value) => {'orbits_completed': value.orbitsCompleted},
          decoder: (raw) => GardenStats(
            orbitsCompleted:
                ((raw! as Map<Object?, Object?>)['orbits_completed']! as num)
                    .toInt(),
          ),
        ),
      )
      ..registerEvent(
        ReflectedNativeEvent<OrbitCompleted>(
          name: 'orbit_completed',
          encoder: (event) => ReflectedEventValue(
            payload: {'entity': event.entity.id},
            source: event.entity.id,
          ),
          decoder: (raw, source) => OrbitCompleted(
            Entity(
              ((raw! as Map<Object?, Object?>)['entity'] as num?)?.toInt() ??
                  source!,
            ),
          ),
        ),
      )
      ..insertResource(GardenStats())
      ..insertResource(GardenEnvironment())
      ..insertResource(GardenPulse())
      ..initState(GardenPhase.orbiting)
      ..addSchedule(gardenPulseSchedule)
      ..addSystem(
        gardenPulseSchedule,
        const GardenPulseSystem(),
        label: 'garden.pulse.advance',
        access: const SystemAccess(resourceWrites: {'garden_pulse'}),
      )
      ..addSystem(
        OnEnter(GardenPhase.orbiting),
        const SeedGardenSystem(),
        label: 'garden.enter_orbiting',
        access: const SystemAccess(resourceWrites: {'garden_scene'}),
      )
      ..addLocalSystem<QueryRowState>(
        ScheduleLabel.fixedUpdate,
        create: () => QueryRowState(
          QueryFilter(),
          write: const [OrbitMotion, LocalTransform],
          unordered: true,
        ),
        update: updateOrbits,
        label: 'garden.orbit',
        runIf: RunConditions.all([
          inState(GardenPhase.orbiting),
          resourceExists<GardenStats>(),
        ]),
        access: const SystemAccess(
          writes: {'orbit_motion', 'local_transform'},
          resourceWrites: {'event:orbit_completed'},
        ),
      )
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const MoveGardenPilotSystem(),
        label: 'garden.pilot_input',
        after: const {'garden.orbit'},
        access: const SystemAccess(
          reads: {'garden_pilot'},
          writes: {'local_transform'},
          resourceReads: {'action_input'},
        ),
      )
      ..addLocalSystem<EventReader<OrbitCompleted>>(
        ScheduleLabel.update,
        create: EventReader<OrbitCompleted>.new,
        update: countCompletedOrbits,
        label: 'garden.events',
        access: const SystemAccess(
          resourceReads: {'event:orbit_completed'},
          resourceWrites: {'garden_stats'},
        ),
      )
      ..addSystem(
        ScheduleLabel.update,
        const RunGardenPulseScheduleSystem(),
        label: 'garden.run_pulse_schedule',
        after: const {'garden.events'},
        access: const SystemAccess(
          resourceReads: {'schedules'},
          resourceWrites: {'garden_pulse'},
        ),
      );
  }
}

class GardenExecutionPlan {
  const GardenExecutionPlan({required this.batches, required this.systems});

  factory GardenExecutionPlan.from(GameApp app, ScheduleKey schedule) {
    final plan = app.executionPlan(schedule);
    return GardenExecutionPlan(
      batches: plan.length,
      systems: plan.fold(0, (total, batch) => total + batch.length),
    );
  }

  final int batches;
  final int systems;
}

class OrbitMotion {
  OrbitMotion({required this.radius, required this.speed, required this.phase});

  double radius;
  double speed;
  double phase;
}

class GardenStats {
  GardenStats({this.orbitsCompleted = 0});
  int orbitsCompleted;
}

class GardenPulse {
  double phase = 0;
  int ticks = 0;
}

class GardenPulseSystem implements EngineSystem {
  const GardenPulseSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final pulse = context.resources.getMut<GardenPulse>();
    pulse.phase = (pulse.phase + deltaSeconds * 1.7) % (math.pi * 2);
    pulse.ticks++;
  }
}

class RunGardenPulseScheduleSystem implements EngineSystem {
  const RunGardenPulseScheduleSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    context.resources.get<Schedules>().run(
      gardenPulseSchedule,
      context,
      deltaSeconds,
    );
  }
}

class GardenTelemetryInput {
  const GardenTelemetryInput({
    required this.entityCount,
    required this.orbitsCompleted,
  });

  final int entityCount;
  final int orbitsCompleted;
}

class GardenTelemetry {
  int framesObserved = 0;
  int entityCount = 0;
  int orbitsCompleted = 0;
}

class GardenTelemetrySystem implements EngineSystem {
  const GardenTelemetrySystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final input = context.resources.get<GardenTelemetryInput>();
    final telemetry = context.resources.getMut<GardenTelemetry>();
    telemetry.framesObserved++;
    telemetry.entityCount = input.entityCount;
    telemetry.orbitsCompleted = input.orbitsCompleted;
  }
}

class OrbitCompleted {
  const OrbitCompleted(this.entity);
  final Entity entity;
}

class GardenScene {
  const GardenScene(this.director, this.pilot, this.camera);
  final Entity director;
  final Entity pilot;
  final Entity camera;
}

class GardenPilot {
  const GardenPilot({this.speed = 4.5});

  final double speed;
}

class GardenEnvironment {
  GardenEnvironment()
    : value = SceneEnvironment3d(
        bloom: true,
        bloomIntensity: .32,
        bloomThreshold: .75,
        vignette: true,
        vignetteIntensity: .28,
        ambientOcclusion: true,
        exposure: 1.1,
      );

  final SceneEnvironment3d value;
}

class SeedGardenSystem implements EngineSystem {
  const SeedGardenSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final commands = context.commands;
    commands.spawnScoped(GardenPhase.orbiting, [
      LocalTransform(translation: Vector3(0, -.65, 0)),
      SceneMesh3d(
        primitive: ScenePrimitive.cylinder,
        width: 9,
        height: .35,
        depth: 9,
      ),
      SceneMaterial3d(
        kind: SceneMaterialKind.physicallyBased,
        color: '#111b38',
        metallic: .72,
        roughness: .28,
      ),
    ]);
    commands.spawnScoped(GardenPhase.orbiting, [
      LocalTransform(translation: Vector3(0, .15, 0), scale: Vector3.all(1.4)),
      SceneMesh3d(primitive: ScenePrimitive.icosphere),
      SceneMaterial3d(
        kind: SceneMaterialKind.physicallyBased,
        color: '#ffd56a',
        emissive: 2.4,
        emissiveColor: '#ff9e45',
        roughness: .18,
      ),
    ]);
    commands.spawnScoped(GardenPhase.orbiting, [
      LocalTransform(translation: Vector3(3, 6, 5)),
      SceneLight3d(
        kind: SceneLightKind.directional,
        intensity: 2.2,
        color: '#dce9ff',
        castShadows: true,
        localDirection: Vector3(-.4, -1, -.5),
      ),
    ]);

    const colors = ['#69e6ff', '#b891ff', '#ff6fae', '#78f0b0', '#ffb45f'];
    for (var index = 0; index < 10; index++) {
      final size = .38 + (index % 3) * .09;
      commands.spawnScoped(GardenPhase.orbiting, [
        LocalTransform(),
        OrbitMotion(
          radius: 2.4 + (index % 4) * .68,
          speed: .34 + index * .035,
          phase: index * math.pi * .37,
        ),
        SceneMesh3d(
          primitive: index.isEven
              ? ScenePrimitive.icosphere
              : ScenePrimitive.torus,
          width: size,
          height: size,
          depth: size,
        ),
        SceneMaterial3d(
          kind: SceneMaterialKind.physicallyBased,
          color: colors[index % colors.length],
          emissive: .55,
          emissiveColor: colors[index % colors.length],
          metallic: .35,
          roughness: .22,
        ),
      ]);
    }

    final director = commands.spawnScoped(GardenPhase.orbiting, [
      SceneMesh3d(
        primitive: ScenePrimitive.sphere,
        width: .7,
        height: .7,
        depth: .7,
      ),
      SceneMaterial3d(
        kind: SceneMaterialKind.physicallyBased,
        color: '#ffffff',
        emissive: 1.2,
        emissiveColor: '#70ffe4',
        roughness: .1,
      ),
    ]);
    final pilot = commands.spawnScoped(GardenPhase.orbiting, [
      LocalTransform(translation: Vector3(0, .2, 3.4)),
      const GardenPilot(),
      SceneMesh3d(
        primitive: ScenePrimitive.capsule,
        width: .55,
        height: .9,
        depth: .55,
      ),
      SceneMaterial3d(
        kind: SceneMaterialKind.physicallyBased,
        color: '#ff78cf',
        emissive: 1.4,
        emissiveColor: '#ff78cf',
        metallic: .2,
        roughness: .18,
      ),
    ]);
    final cameraPosition = Vector3(0, 7.5, 13);
    final cameraTarget = Vector3(0, .4, 0);
    final camera = commands.spawnScoped(GardenPhase.orbiting, [
      LocalTransform(
        translation: cameraPosition,
        rotation: _lookAtRotation(cameraPosition, cameraTarget),
      ),
      SceneCamera3d(active: true, fovRadians: .78, near: .05),
      SceneCameraController3d(
        kind: SceneCameraControllerKind.follow,
        targetEntity: pilot.id,
        distance: 15,
        yaw: math.pi,
        pitch: .5,
        lookHeight: .2,
        smoothing: .18,
      ),
      const SceneCameraActionMap3d(
        dollyIn: 'camera_zoom_in',
        dollyOut: 'camera_zoom_out',
        lookHorizontal: 'camera_look_x',
        lookVertical: 'camera_look_y',
      ),
    ]);
    context.resources.insert(GardenScene(director.id, pilot.id, camera.id));
  }
}

Quaternion _lookAtRotation(Vector3 position, Vector3 target) {
  final forward = (target - position)..normalize();
  final right = Vector3(0, 1, 0).cross(forward)..normalize();
  final up = forward.cross(right)..normalize();
  return Quaternion.fromRotation(Matrix3.columns(right, up, forward));
}

class MoveGardenPilotSystem implements EngineSystem {
  const MoveGardenPilotSystem();

  @override
  void update(EngineContext context, double deltaSeconds) {
    final input = context.resources.get<ActionInput>();
    final x =
        (input.axis('garden_left', 'garden_right') +
                input.value('garden_horizontal'))
            .clamp(-1.0, 1.0);
    final z =
        (input.axis('garden_forward', 'garden_back') +
                input.value('garden_depth'))
            .clamp(-1.0, 1.0);
    if (x == 0 && z == 0) return;
    final direction = Vector3(x, 0, z)..normalize();
    for (final (entity, pilot) in context.world.query<GardenPilot>()) {
      final transform = context.world.getMut<LocalTransform>(entity);
      transform.translation.addScaled(direction, pilot.speed * deltaSeconds);
      transform.translation
        ..x = transform.translation.x.clamp(-4.1, 4.1)
        ..z = transform.translation.z.clamp(-4.1, 4.1);
    }
  }
}

void updateOrbits(
  EngineContext context,
  double deltaSeconds,
  QueryRowState movers,
) {
  for (final row in movers.readRows(context.world)) {
    final entity = row.entity;
    final orbit = row.component<OrbitMotion>();
    final previous = orbit.phase;
    orbit.phase += orbit.speed * deltaSeconds;
    if ((previous / (math.pi * 2)).floor() !=
        (orbit.phase / (math.pi * 2)).floor()) {
      context.events.emitTo(entity, OrbitCompleted(entity));
    }
    final transform = row.component<LocalTransform>();
    transform.translation
      ..x = math.cos(orbit.phase) * orbit.radius
      ..y = .35 + math.sin(orbit.phase * 1.7) * .42
      ..z = math.sin(orbit.phase) * orbit.radius;
    transform.rotation.setFrom(
      Quaternion.axisAngle(Vector3(0, 1, 0), -orbit.phase * 1.5),
    );
  }
}

void countCompletedOrbits(
  EngineContext context,
  double deltaSeconds,
  EventReader<OrbitCompleted> reader,
) {
  final events = context.events.read(reader);
  if (events.isEmpty) return;
  context.resources.getMut<GardenStats>().orbitsCompleted += events.length;
}
