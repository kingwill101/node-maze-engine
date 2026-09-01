import 'dart:async';

import 'package:flutter/material.dart';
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
  late final LuaBehaviorScheduler scripts;
  late final GameApp game;
  bool luaReady = false;
  bool showEngineMap = true;
  int spawnedSeeds = 0;
  int luaReloads = 0;
  AppExit? lastExit;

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

  void _runGardenPulse() {
    game.runSchedule(gardenPulseSchedule, 1 / 60);
    setState(() {});
  }

  void _requestDemoExit() {
    game.requestExit(reason: 'Orbital Garden requested the game-center hub');
  }

  void _handleExit(AppExit exit) {
    game.lifecycle.clearExit();
    if (mounted) setState(() => lastExit = exit);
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
    game.context.world.patchComponentKeys(
      entity,
      upsert: {
        LocalTransform: LocalTransform(
          translation: vm.Vector3(-3.6 + (index % 5) * 1.8, 1.2, -1.2),
        ),
        SceneMesh3d: SceneMesh3d(
          primitive: ScenePrimitive.icosphere,
          width: .55,
          height: .55,
          depth: .55,
        ),
        SceneMaterial3d: SceneMaterial3d(
          kind: SceneMaterialKind.physicallyBased,
          color: '#ff78cf',
          emissive: 1.1,
          emissiveColor: '#7cf6dc',
          metallic: .25,
          roughness: .2,
        ),
      },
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

  Future<void> _reloadProbeBehavior() async {
    final assets = game.context.resources.get<AssetServer>();
    await assets.reloadPath('assets/orbiting_probe.lua');
    await game.context.resources.get<LuaBehaviorAttachments>().synchronize(
      game.context,
    );
    if (mounted) setState(() => luaReloads++);
  }

  @override
  void initState() {
    super.initState();
    scripts = LuaBehaviorScheduler();
    game = createOrbitalGarden(
      scripts,
      assetSource: const FlutterBundleAssetSource(),
    )..start();
    unawaited(_attachLuaDirector());
  }

  Future<void> _attachLuaDirector() async {
    final director = game.context.resources.get<GardenScene>().director;
    game.context.world.add(
      director,
      const LuaBehaviorScript.asset('assets/orbital_garden.lua'),
    );
    await game.context.resources.get<LuaBehaviorAttachments>().synchronize(
      game.context,
    );
    if (mounted) setState(() => luaReady = true);
  }

  @override
  void dispose() {
    unawaited(game.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stats = game.context.resources.get<GardenStats>();
    final telemetry = game
        .subApp('telemetry')
        .context
        .resources
        .get<GardenTelemetry>();
    final fixedPlan = GardenExecutionPlan.from(game, ScheduleLabel.fixedUpdate);
    final time = game.context.resources.get<TimeControl>();
    final luaDiagnostics = scripts.diagnostics;
    final attachmentDiagnostics = game.context.resources
        .get<LuaBehaviorAttachments>()
        .diagnostics;
    final scriptResources = game.context.resources.maybeGet<ScriptResources>();
    final sceneInstances = game.context.resources
        .get<SceneArchiveSpawner>()
        .instances
        .length;
    return Scaffold(
      backgroundColor: const Color(0xff040713),
      body: FlutterKeyboardInput(
        app: game,
        child: Stack(
          children: [
            Positioned.fill(
              child: NodeSceneView(
                app: game,
                camera: PerspectiveCamera(
                  position: vm.Vector3(0, 7.5, 13),
                  target: vm.Vector3(0, .4, 0),
                  fovRadiansY: .78,
                  fovNear: .05,
                ),
                environment: game.context.resources
                    .get<GardenEnvironment>()
                    .value,
                onTick: (_, _) {
                  if (mounted) setState(() {});
                },
                onExitRequested: _handleExit,
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _TitleCard(
                      showEngineMap: showEngineMap,
                      onToggleEngineMap: () =>
                          setState(() => showEngineMap = !showEngineMap),
                    ),
                    _StatsCard(
                      stats: stats,
                      telemetry: telemetry,
                      luaReady: luaReady,
                      fixedPlan: fixedPlan,
                      sceneInstances: sceneInstances,
                      luaDiagnostics: luaDiagnostics,
                      attachmentDiagnostics: attachmentDiagnostics,
                      luaReloads: luaReloads,
                    ),
                  ],
                ),
              ),
            ),
            if (showEngineMap)
              Positioned(
                left: 24,
                top: 112,
                child: _EngineMapCard(
                  entities: game.context.world.entityCount,
                  archetypes: game.context.world.archetypes.length,
                  fixedPlan: fixedPlan,
                  luaResources: scriptResources?.names.length ?? 0,
                  luaPlugins:
                      (scriptResources?.get('lua_plugin_count') as num?)
                          ?.toInt() ??
                      0,
                  sceneInstances: sceneInstances,
                  started: game.isStarted,
                  exitStatus: lastExit == null
                      ? null
                      : 'host handled code ${lastExit!.code}',
                ),
              ),
            const Positioned(
              left: 24,
              bottom: 22,
              child: Text(
                'WASD / ARROWS MOVE  ·  DART PLUGINS  ·  LUA  ·  FLUTTER SCENE',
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
                onReloadLua: () => unawaited(_reloadProbeBehavior()),
                onPulse: _runGardenPulse,
                onRequestExit: _requestDemoExit,
              ),
            ),
            Positioned(
              right: 28,
              bottom: 28,
              child: FlutterVirtualStick(
                app: game,
                horizontalAxis: 'VirtualMoveX',
                verticalAxis: 'VirtualMoveY',
                size: 112,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard({
    required this.showEngineMap,
    required this.onToggleEngineMap,
  });

  final bool showEngineMap;
  final VoidCallback onToggleEngineMap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'ORBITAL GARDEN',
        style: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w800,
          letterSpacing: 3,
        ),
      ),
      const SizedBox(height: 6),
      const Text(
        'A clean Node ECS reference scene',
        style: TextStyle(color: Color(0xff91a5cf), fontSize: 14),
      ),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: onToggleEngineMap,
        icon: Icon(
          showEngineMap ? Icons.account_tree : Icons.account_tree_outlined,
          size: 16,
        ),
        label: Text(showEngineMap ? 'HIDE ENGINE MAP' : 'SHOW ENGINE MAP'),
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xff7cf6dc),
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
      ),
    ],
  );
}

class _EngineMapCard extends StatelessWidget {
  const _EngineMapCard({
    required this.entities,
    required this.archetypes,
    required this.fixedPlan,
    required this.luaResources,
    required this.luaPlugins,
    required this.sceneInstances,
    required this.started,
    required this.exitStatus,
  });

  final int entities;
  final int archetypes;
  final GardenExecutionPlan fixedPlan;
  final int luaResources;
  final int luaPlugins;
  final int sceneInstances;
  final bool started;
  final String? exitStatus;

  @override
  Widget build(BuildContext context) => Container(
    width: 380,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xe60b1023),
      border: Border.all(color: const Color(0xff334c82)),
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x66000000),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'LIVE ENGINE MAP',
          style: TextStyle(
            color: Color(0xffffc96b),
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 12),
        _EngineMapRow(
          number: '01',
          title: 'APP LIFECYCLE',
          value:
              exitStatus ??
              (started ? 'started · initial state entered' : 'configuring'),
          file: 'GameApp.start()',
        ),
        _EngineMapRow(
          number: '02',
          title: 'PLUGIN + WORLD',
          value: '$entities entities · $archetypes archetypes',
          file: 'lib/orbital_garden.dart',
        ),
        _EngineMapRow(
          number: '03',
          title: 'ATOMIC BUNDLES',
          value: 'mixed component keys → one archetype move',
          file: 'World.patchComponentKeys()',
        ),
        _EngineMapRow(
          number: '04',
          title: 'SCHEDULE + QUERY',
          value: '${fixedPlan.systems} systems · ${fixedPlan.batches} batches',
          file: 'updateOrbits()',
        ),
        _EngineMapRow(
          number: '05',
          title: 'LUA BEHAVIOR',
          value:
              '$luaPlugins ${luaPlugins == 1 ? 'plugin' : 'plugins'} · '
              '$luaResources shared resources',
          file: 'assets/orbital_garden.lua',
        ),
        const _EngineMapRow(
          number: '06',
          title: 'EVENT FLOW',
          value: 'targeted orbit_completed → stats',
          file: 'EventReader<OrbitCompleted>',
        ),
        _EngineMapRow(
          number: '07',
          title: 'SCENE ARCHIVES',
          value: '$sceneInstances tracked instances',
          file: 'SceneArchiveSpawner',
        ),
        const _EngineMapRow(
          number: '08',
          title: 'RENDER EXTRACTION',
          value: 'ECS data → render sub-app → Flutter Scene',
          file: 'FlutterSceneAdapter',
          last: true,
        ),
      ],
    ),
  );
}

class _EngineMapRow extends StatelessWidget {
  const _EngineMapRow({
    required this.number,
    required this.title,
    required this.value,
    required this.file,
    this.last = false,
  });

  final String number;
  final String title;
  final String value;
  final String file;
  final bool last;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 11),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xff152347),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            number,
            style: const TextStyle(
              color: Color(0xff70d7ff),
              fontSize: 9,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xffdce6ff),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(color: Color(0xff91a5cf), fontSize: 10),
              ),
              Text(
                file,
                style: const TextStyle(color: Color(0xffff86d7), fontSize: 9),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.stats,
    required this.telemetry,
    required this.luaReady,
    required this.fixedPlan,
    required this.sceneInstances,
    required this.luaDiagnostics,
    required this.attachmentDiagnostics,
    required this.luaReloads,
  });

  final GardenStats stats;
  final GardenTelemetry telemetry;
  final bool luaReady;
  final GardenExecutionPlan fixedPlan;
  final int sceneInstances;
  final LuaBehaviorSchedulerDiagnostics luaDiagnostics;
  final LuaBehaviorAttachmentDiagnostics attachmentDiagnostics;
  final int luaReloads;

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
          'LUA QUEUE  ${luaDiagnostics.frame.batches + luaDiagnostics.fixed.batches} BATCHES  ·  '
          '${luaDiagnostics.frame.coalescedRequests + luaDiagnostics.fixed.coalescedRequests} COALESCED',
          style: const TextStyle(
            color: Color(0xffb89cff),
            fontSize: 9,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'BEHAVIORS  ${attachmentDiagnostics.tracked} TRACKED  ·  '
          '${attachmentDiagnostics.processedChanges} CHANGES  ·  '
          '${attachmentDiagnostics.overflowScans} FALLBACKS',
          style: const TextStyle(
            color: Color(0xff70d7ff),
            fontSize: 9,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'ASSET HOT RELOAD  $luaReloads COMPLETED',
          style: const TextStyle(
            color: Color(0xffffc96b),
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
    required this.onReloadLua,
    required this.onPulse,
    required this.onRequestExit,
  });

  final bool paused;
  final double timeScale;
  final VoidCallback onPause;
  final VoidCallback onStep;
  final ValueChanged<double> onTimeScale;
  final VoidCallback onSpawn;
  final VoidCallback onDespawn;
  final VoidCallback onReloadLua;
  final VoidCallback onPulse;
  final VoidCallback onRequestExit;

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
        _DemoButton(
          icon: Icons.refresh,
          label: 'RELOAD LUA',
          onPressed: onReloadLua,
        ),
        _DemoButton(
          icon: Icons.bolt,
          label: 'RUN SCHEDULE',
          onPressed: onPulse,
        ),
        _DemoButton(
          icon: Icons.logout,
          label: 'REQUEST EXIT',
          onPressed: onRequestExit,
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
