import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:node/node_engine.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'orbital_garden.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Scene.initializeStaticResources();
  runApp(const OrbitalGardenApp());
}

class OrbitalGardenApp extends StatelessWidget {
  const OrbitalGardenApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Node ECS · Orbital Garden',
    theme: ThemeData.dark(useMaterial3: true),
    home: const OrbitalGardenView(),
  );
}

class OrbitalGardenView extends StatefulWidget {
  const OrbitalGardenView({super.key});

  @override
  State<OrbitalGardenView> createState() => _OrbitalGardenViewState();
}

class _OrbitalGardenViewState extends State<OrbitalGardenView> {
  late final Scene scene;
  late final FlutterSceneAdapter adapter;
  late final LuaBehaviorScheduler scripts;
  late final GameApp game;
  bool luaReady = false;
  int spawnedSeeds = 0;

  void _advance(double delta) {
    game.update(delta);
    if (mounted) setState(() {});
  }

  void _togglePause() {
    game.context.resources.get<TimeControl>().togglePause();
    setState(() {});
  }

  void _stepSimulation() {
    final time = game.context.resources.get<TimeControl>();
    final wasPaused = time.paused;
    time.resume();
    _advance(1 / 60);
    if (wasPaused) time.pause();
    setState(() {});
  }

  void _setTimeScale(double value) {
    game.context.resources.get<TimeControl>().relativeSpeed = value;
    setState(() {});
  }

  void _spawnArchivedSeed() {
    final assets = game.context.resources.get<AssetServer>();
    final handle = assets.load<SceneArchiveAsset>(
      'orbital_garden/seed.scene.json',
    );
    final archive = assets.get(handle);
    if (archive == null) return;
    final index = spawnedSeeds++;
    final instance = game.context.resources.get<SceneArchiveSpawner>().spawn(
      archive,
      pathPrefix: '/root/demo-seed-$index',
    );
    final entity = instance.entities.single;
    game.context.world
      ..add(
        entity,
        LocalTransform(
          translation: vm.Vector3(-3.6 + (index % 5) * 1.8, 1.2, -1.2),
        ),
      )
      ..add(
        entity,
        SceneMesh3d(
          primitive: ScenePrimitive.icosphere,
          width: .55,
          height: .55,
          depth: .55,
        ),
      )
      ..add(
        entity,
        SceneMaterial3d(
          kind: SceneMaterialKind.physicallyBased,
          color: '#ff78cf',
          emissive: 1.1,
          emissiveColor: '#7cf6dc',
          metallic: .25,
          roughness: .2,
        ),
      );
    _advance(0);
  }

  void _despawnLastSeed() {
    final spawner = game.context.resources.get<SceneArchiveSpawner>();
    final instances = spawner.instances.toList(growable: false);
    if (instances.length <= 1) return;
    spawner.despawn(instances.last.id);
    _advance(0);
  }

  @override
  void initState() {
    super.initState();
    scene = Scene();
    adapter = FlutterSceneAdapter();
    scripts = LuaBehaviorScheduler();
    game = createOrbitalGarden(scripts)..update(0);
    unawaited(_attachLuaDirector());
  }

  Future<void> _attachLuaDirector() async {
    final source = await rootBundle.loadString('assets/orbital_garden.lua');
    final director = game.context.resources.get<GardenScene>().director;
    await scripts.attach(
      entity: director,
      runtime: LuaBehaviorRuntime(game.context),
      source: source,
      scriptPath: 'assets/orbital_garden.lua',
    );
    if (mounted) setState(() => luaReady = true);
  }

  @override
  void dispose() {
    unawaited(scripts.clear());
    unawaited(game.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extracted = SceneRenderPlugin.sceneOf(game);
    final stats = game.context.resources.get<GardenStats>();
    final telemetry = game
        .subApp('telemetry')
        .context
        .resources
        .get<GardenTelemetry>();
    final fixedPlan = GardenExecutionPlan.from(game, ScheduleLabel.fixedUpdate);
    final time = game.context.resources.get<TimeControl>();
    adapter.configureEnvironment(
      scene,
      game.context.resources.get<GardenEnvironment>().value,
    );
    final sceneInstances = game.context.resources
        .get<SceneArchiveSpawner>()
        .instances
        .length;
    return Scaffold(
      backgroundColor: const Color(0xff040713),
      body: Stack(
        children: [
          Positioned.fill(
            child: SceneView(
              scene,
              camera: PerspectiveCamera(
                position: vm.Vector3(0, 7.5, 13),
                target: vm.Vector3(0, .4, 0),
                fovRadiansY: .78,
                fovNear: .05,
              ),
              onTick: (_, delta) {
                _advance(delta);
              },
              children: [
                for (final entity in extracted.entities)
                  ...adapter.entity(entity),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const _TitleCard(),
                  _StatsCard(
                    stats: stats,
                    telemetry: telemetry,
                    luaReady: luaReady,
                    fixedPlan: fixedPlan,
                    sceneInstances: sceneInstances,
                  ),
                ],
              ),
            ),
          ),
          const Positioned(
            left: 24,
            bottom: 22,
            child: Text(
              'DART PLUGINS  ·  LUA BEHAVIOR  ·  FLUTTER SCENE',
              style: TextStyle(
                color: Color(0xff7d8fb7),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 2.2,
              ),
            ),
          ),
          Positioned(
            left: 24,
            bottom: 52,
            child: _DemoControls(
              paused: time.paused,
              timeScale: time.relativeSpeed,
              onPause: _togglePause,
              onStep: _stepSimulation,
              onTimeScale: _setTimeScale,
              onSpawn: _spawnArchivedSeed,
              onDespawn: _despawnLastSeed,
            ),
          ),
        ],
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'ORBITAL GARDEN',
        style: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w800,
          letterSpacing: 3,
        ),
      ),
      SizedBox(height: 6),
      Text(
        'A clean Node ECS reference scene',
        style: TextStyle(color: Color(0xff91a5cf), fontSize: 14),
      ),
    ],
  );
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.stats,
    required this.telemetry,
    required this.luaReady,
    required this.fixedPlan,
    required this.sceneInstances,
  });

  final GardenStats stats;
  final GardenTelemetry telemetry;
  final bool luaReady;
  final GardenExecutionPlan fixedPlan;
  final int sceneInstances;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    decoration: BoxDecoration(
      color: const Color(0xdd0b1023),
      border: Border.all(color: const Color(0xff334c82)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${stats.orbitsCompleted} ORBITS',
          style: const TextStyle(
            color: Color(0xff7cf6dc),
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          luaReady ? 'LUA DIRECTOR ONLINE' : 'LOADING LUA DIRECTOR',
          style: const TextStyle(
            color: Color(0xffffc96b),
            fontSize: 10,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'SUB-APP  ${telemetry.entityCount} ENTITIES  ·  ${telemetry.framesObserved} FRAMES',
          style: const TextStyle(
            color: Color(0xff91a5cf),
            fontSize: 9,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'FIXED PLAN  ${fixedPlan.systems} SYSTEMS  ·  ${fixedPlan.batches} SAFE BATCHES',
          style: const TextStyle(
            color: Color(0xff70d7ff),
            fontSize: 9,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'SCENE SPAWNER  $sceneInstances TRACKED INSTANCES',
          style: const TextStyle(
            color: Color(0xffff86d7),
            fontSize: 9,
            letterSpacing: 1.1,
          ),
        ),
      ],
    ),
  );
}

class _DemoControls extends StatelessWidget {
  const _DemoControls({
    required this.paused,
    required this.timeScale,
    required this.onPause,
    required this.onStep,
    required this.onTimeScale,
    required this.onSpawn,
    required this.onDespawn,
  });

  final bool paused;
  final double timeScale;
  final VoidCallback onPause;
  final VoidCallback onStep;
  final ValueChanged<double> onTimeScale;
  final VoidCallback onSpawn;
  final VoidCallback onDespawn;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: const Color(0xdd0b1023),
      border: Border.all(color: const Color(0xff334c82)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DemoButton(
          icon: paused ? Icons.play_arrow : Icons.pause,
          label: paused ? 'RESUME' : 'PAUSE',
          onPressed: onPause,
        ),
        _DemoButton(
          icon: Icons.skip_next,
          label: 'STEP',
          onPressed: paused ? onStep : null,
        ),
        for (final speed in const [.25, 1.0, 2.0])
          _DemoButton(
            icon: timeScale == speed ? Icons.speed : Icons.circle_outlined,
            label: '$speed×',
            onPressed: () => onTimeScale(speed),
          ),
        _DemoButton(
          icon: Icons.add_circle_outline,
          label: 'SPAWN SCENE',
          onPressed: onSpawn,
        ),
        _DemoButton(
          icon: Icons.remove_circle_outline,
          label: 'DESPAWN',
          onPressed: onDespawn,
        ),
      ],
    ),
  );
}

class _DemoButton extends StatelessWidget {
  const _DemoButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 16),
    label: Text(label),
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xffb8c8ec),
      textStyle: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
      ),
    ),
  );
}
