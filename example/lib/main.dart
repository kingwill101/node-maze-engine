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
    adapter.configureEnvironment(
      scene,
      game.context.resources.get<GardenEnvironment>().value,
    );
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
                game.update(delta);
                if (mounted) setState(() {});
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
  });

  final GardenStats stats;
  final GardenTelemetry telemetry;
  final bool luaReady;
  final GardenExecutionPlan fixedPlan;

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
      ],
    ),
  );
}
