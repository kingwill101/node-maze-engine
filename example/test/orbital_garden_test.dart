import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:node_ecs_example/orbital_garden.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('reference plugin builds and advances through public engine APIs', () {
    final app = createOrbitalGarden(LuaBehaviorScheduler())..start();

    expect(
      app.plugins,
      containsAll([
        'node.default_plugins',
        'node.lua_behavior',
        'node.scene_render',
        'example.orbital_garden',
      ]),
    );
    expect(
      app.context.resources.get<GardenScene>().director.id,
      greaterThan(0),
    );
    final camera = app.context.resources.get<GardenScene>().camera;
    expect(app.context.world.get<SceneCamera3d>(camera).active, isTrue);
    expect(app.context.world.has<SceneCameraController3d>(camera), isTrue);
    expect(app.context.world.query<OrbitMotion>().length, 10);
    expect(
      app.context.resources.get<StateMachine<GardenPhase>>().current,
      GardenPhase.orbiting,
    );
    expect(
      app.executionPlan(OnEnter(GardenPhase.orbiting)).single.single.label,
      'garden.enter_orbiting',
    );
    expect(SceneRenderPlugin.sceneOf(app).entities, isNotEmpty);
    expect(app.context.resources.contains<ExtractedScene>(), isFalse);
    expect(app.subApps.keys, contains('render'));
    expect(app.subApps.keys, contains('telemetry'));
    expect(app.plugins, contains('node.input'));
    expect(app.plugins, contains('node.camera_controllers'));
    expect(
      app.context.resources.get<ActionInput>().bindingsFor('garden_right'),
      containsAll(['KeyD', 'ArrowRight']),
    );
    final fixedPlan = app.executionPlan(ScheduleLabel.fixedUpdate);
    final orbitBatch = fixedPlan.indexWhere(
      (batch) => batch.any((system) => system.label == 'garden.orbit'),
    );
    final luaBatch = fixedPlan.indexWhere(
      (batch) => batch.any((system) => system.label == 'lua_behavior.fixed'),
    );
    expect(orbitBatch, greaterThanOrEqualTo(0));
    expect(luaBatch, greaterThan(orbitBatch));
    expect(
      GardenExecutionPlan.from(app, ScheduleLabel.fixedUpdate).batches,
      fixedPlan.length,
    );
    app.update(0);
    expect(
      app
          .subApp('telemetry')
          .context
          .resources
          .get<GardenTelemetry>()
          .entityCount,
      app.context.world.entityCount,
    );
    expect(
      app.subApp('telemetry').context.resources.contains<GardenStats>(),
      isFalse,
      reason: 'the sub-app receives an extracted copy, not gameplay resources',
    );

    final before = app.context.world.query<OrbitMotion>().first.$2.phase;
    final pulseBefore = app.context.resources.get<GardenPulse>().ticks;
    app.update(1 / 30);
    final after = app.context.world.query<OrbitMotion>().first.$2.phase;
    expect(after, greaterThan(before));
    expect(app.context.resources.get<GardenPulse>().ticks, pulseBefore + 1);

    final pilot = app.context.resources.get<GardenScene>().pilot;
    final pilotTransform = app.context.world.get<LocalTransform>(pilot);
    final pilotBefore = pilotTransform.translation.x;
    app.context.resources.get<ButtonInput<String>>().press('KeyD');
    app.update(1 / 60);
    expect(pilotTransform.translation.x, greaterThan(pilotBefore));
    final analogBefore = pilotTransform.translation.x;
    app.context.resources.get<ButtonInput<String>>().release('KeyD');
    app.context.resources.get<AxisInput<String>>().set('GamepadLeftX', -.75);
    app.update(1 / 60);
    expect(pilotTransform.translation.x, lessThan(analogBefore));

    app.context.resources.get<StateMachine<GardenPhase>>().setNext(
      GardenPhase.dormant,
    );
    app.update(0);
    expect(app.context.world.query<StateScoped<GardenPhase>>(), isEmpty);
    expect(app.context.world.query<OrbitMotion>(), isEmpty);
  });

  test('Lua director composes reflected native components', () async {
    final scripts = LuaBehaviorScheduler();
    final app = createOrbitalGarden(
      scripts,
      assetSource: MemoryAssetSource({
        'assets/orbital_garden.lua': utf8.encode(
          File('assets/orbital_garden.lua').readAsStringSync(),
        ),
        'assets/orbiting_probe.lua': utf8.encode(
          File('assets/orbiting_probe.lua').readAsStringSync(),
        ),
        'assets/orbital_garden.prefabs.json': File(
          'assets/orbital_garden.prefabs.json',
        ).readAsBytesSync(),
      }),
    )..start();
    final director = app.context.resources.get<GardenScene>().director;
    const directorKey = RuntimeComponentKey('node.lua', 'garden_director');
    final directorChanges = RuntimeComponentChangeCursor();
    final mixedDirectorQuery = QueryState(
      QueryFilter(all: const [OrbitMotion], added: const [directorKey]),
    );

    app.context.world.add(
      director,
      const LuaBehaviorScript.asset('assets/orbital_garden.lua'),
    );
    await app.context.resources.get<LuaBehaviorAttachments>().synchronize(
      app.context,
    );

    expect(app.context.world.get<OrbitMotion>(director).radius, 4.7);
    expect(app.context.world.has<LocalTransform>(director), isTrue);
    expect(app.context.world.hasRuntime(director, directorKey), isTrue);
    final addedDirector = app.context.world
        .readRuntimeChanges(directorKey, directorChanges)
        .added;
    expect(addedDirector.map((entry) => entry.$1), [director]);
    expect(addedDirector.single.$2, isA<Map<String, Object?>>());
    expect(mixedDirectorQuery.read(app.context.world).entities, [director]);
    expect(app.context.world.query<OrbitMotion>().length, 14);
    final atmosphereId =
        app.context.resources.get<ScriptResources>().get(
              'lua_environment_volume',
            )!
            as int;
    final atmosphere = Entity(atmosphereId);
    final volume = app.context.world.get<SceneEnvironmentVolume3d>(atmosphere);
    expect(volume.shape, SceneVolumeShape.sphere);
    expect(volume.settings.fogSettings.density, .018);
    expect(volume.settings.colorGrading, isTrue);
    final probes = app.context.world.query<LuaBehaviorScript>().where((entry) {
      return entry.$2.assetPath == 'assets/orbiting_probe.lua';
    }).toList();
    expect(probes, hasLength(1));
    final properties = app.context.resources
        .get<NativeComponentBindingRegistry>()
        .byName('properties')!;
    expect(
      (properties.encode(
        app.context.world.maybeGetType(
          probes.single.$1,
          properties.componentType,
        )!,
      ) as Map)['probe_ready'],
      isTrue,
    );
    final probe = probes.single.$1;
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_scene_asset_entity',
      ),
      probe.id,
      reason: 'the visible probe is the behavior-bearing archive instance',
    );
    expect(app.context.world.get<SceneMeshParticle3d>(probe).particle.rate, 18);
    expect(app.context.world.get<SceneTrail3d>(probe).maxPoints, 80);
    expect(
      app.context.world.get<SceneLight3d>(probe).kind,
      SceneLightKind.point,
    );
    expect(app.context.world.get<SceneLight3d>(probe).intensity, 5.5);
    app.update(0);
    await scripts.idle;
    final extractedProbe = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((entity) => entity.entity == probe);
    expect(extractedProbe.meshParticle, isNotNull);
    expect(extractedProbe.trail, isNotNull);
    expect(extractedProbe.light, isNotNull);
    final extractedScene = SceneRenderPlugin.sceneOf(app);
    final extractedCamera = extractedScene.entities.singleWhere(
      (entity) => entity.entity == extractedScene.activeCamera,
    );
    final cameraPosition = extractedCamera.transform.getTranslation();
    final cameraForward = extractedCamera.transform.getRotation().transform(
      Vector3(0, 0, 1),
    );
    final pilotPosition = app.context.world
        .get<GlobalTransform>(app.context.resources.get<GardenScene>().pilot)
        .matrix
        .getTranslation();
    expect(
      [
        ...cameraPosition.storage,
        ...cameraForward.storage,
      ].every((value) => value.isFinite),
      isTrue,
    );
    expect(
      cameraForward.dot(pilotPosition - cameraPosition),
      greaterThan(0),
      reason: 'the extracted camera must face the visible garden',
    );
    expect(scripts.length, 2);
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_batch_orbiter_count',
      ),
      2,
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_prefab_base'),
      'garden_orbiter_reverse_data',
    );
    expect(
      (app.context.resources.get<ScriptResources>().get(
        'lua_prefab_catalog',
      ) as Map).values,
      containsAll(['garden_orbiter', 'garden_orbiter_reverse']),
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_prefab_asset_version',
      ),
      1,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_prefab_asset_handle',
      ),
      isA<int>(),
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_plugin_count'),
      3,
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_plugin_name'),
      'orbital_garden.runtime',
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_plugin_dependency_ready',
      ),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_plugin_finished'),
      isTrue,
    );
    final renderedOrbiters = app.context.world
        .query<OrbitMotion>()
        .where((row) => app.context.world.has<SceneMesh3d>(row.$1))
        .where((row) => app.context.world.has<SceneMaterial3d>(row.$1));
    expect(renderedOrbiters, hasLength(14));
    expect(
      app.context.resources.get<ScriptResources>().contains('lua_director'),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_asset_lore'),
      'The garden remembers every completed orbit.',
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_asset_recursive_state',
      ),
      'loaded',
    );
    final assetGroupProgress = app.context.resources.get<ScriptResources>().get(
      'lua_asset_group_progress',
    ) as Map;
    expect(assetGroupProgress['state'], 'loaded');
    expect(assetGroupProgress['fraction'], 1);
    expect(assetGroupProgress['total'], 2);
    final assetCollection = app.context.resources.get<ScriptResources>().get(
      'lua_asset_collection',
    ) as Map;
    expect(
      assetCollection['retained'],
      4,
      reason: 'the behavior source and prefab catalog remain reloadable',
    );
    expect(assetCollection['removed'], isEmpty);
    expect(
      app.context.resources.get<ScriptResources>().get('lua_scene_asset_state'),
      'loaded',
    );
    final sceneAssetEntity = Entity(
      app.context.resources.get<ScriptResources>().get('lua_scene_asset_entity')
          as int,
    );
    expect(
      app.context.resources.get<SceneTree>().getNode(
        '/root/lua-template/seed-marker',
      ),
      sceneAssetEntity,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_scene_instance_size',
      ),
      1,
    );
    final instanceId = SceneArchiveInstanceId(
      app.context.resources.get<ScriptResources>().get('lua_scene_instance_id')
          as int,
    );
    expect(
      app.context.resources
          .get<SceneArchiveSpawner>()
          .instance(instanceId)
          ?.entities,
      [sceneAssetEntity],
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_asset_event_kind'),
      'added',
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_asset_dependency_count',
      ),
      0,
    );
    final luaPlan = app.context.resources.get<ScriptResources>().get(
      'lua_schedule_plan',
    );
    expect(luaPlan, isA<Map<Object?, Object?>>());
    final luaBatches = luaPlan! as Map<Object?, Object?>;
    expect(luaBatches, hasLength(5));
    expect((luaBatches[1]! as Map<Object?, Object?>).values, [
      'advance_ritual',
    ]);
    expect((luaBatches[2]! as Map<Object?, Object?>).values, [
      'apply_ritual_commands',
    ]);
    expect((luaBatches[3]! as Map<Object?, Object?>).values, [
      'decorate_markers',
    ]);
    expect((luaBatches[4]! as Map<Object?, Object?>).values, [
      'apply_marker_patches',
    ]);
    expect((luaBatches[5]! as Map<Object?, Object?>).values, [
      'observe_signal',
    ]);
    app.update(.01);
    await scripts.idle;
    final frameClock = app.context.resources.get<ScriptResources>().get(
      'lua_frame_clock',
    ) as Map;
    expect(frameClock['frames'], greaterThanOrEqualTo(1));
    expect(frameClock['elapsed'], greaterThan(0));
    expect(scripts.diagnostics.frame.batches, greaterThanOrEqualTo(1));
    expect(scripts.diagnostics.frame.failures, 0);
    scripts.fixedUpdate(1 / 60);
    await scripts.idle;
    final targetedSignal = app.context.resources.get<ScriptResources>().get(
      'lua_targeted_signal',
    ) as Map;
    expect(targetedSignal['count'], 1);
    expect(targetedSignal['target'], director.id);
    expect(targetedSignal['source'], director.id);
    expect(targetedSignal['message'], 'the archived garden is online');
    final luaDiagnostic = app.context.resources.get<ScriptResources>().get(
      'lua_schedule_diagnostic',
    );
    expect(luaDiagnostic, isA<Map<Object?, Object?>>());
    final diagnostic = luaDiagnostic! as Map<Object?, Object?>;
    expect(diagnostic['name'], 'garden_ritual');
    expect(diagnostic['runs'], 1);
    expect((diagnostic['systems']! as Map<Object?, Object?>), hasLength(5));
    expect(
      app.context.resources.get<ScriptResources>().get('lua_ritual_visible'),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_deferred_prefab_reserved',
      ),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_deferred_prefab_count',
      ),
      3,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_deferred_prefab_live',
      ),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_deferred_prefab_visualized',
      ),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_deferred_prefab_patched',
      ),
      isTrue,
    );
    expect(
      app.context.resources.get<ScriptResources>().get(
        'lua_deferred_prefab_path_ready',
      ),
      isTrue,
    );
    final scriptedLocation = app.context.resources.get<ScriptResources>().get(
      'lua_director_location',
    );
    expect(scriptedLocation, isA<Map<Object?, Object?>>());
    final locationMap = scriptedLocation! as Map<Object?, Object?>;
    expect(
      locationMap['archetype'],
      app.context.world.locationOf(director)!.archetypeId,
    );
    expect(locationMap['row'], app.context.world.locationOf(director)!.row);
    final archetypes = app.context.resources.get<ScriptResources>().get(
      'lua_archetypes',
    );
    expect(archetypes, isA<Map<Object?, Object?>>());
    final archetypeMap = archetypes! as Map<Object?, Object?>;
    expect(archetypeMap, isNotEmpty);
    expect(
      archetypeMap.values.whereType<Map<Object?, Object?>>().every(
        (layout) =>
            layout['cached_add_transitions'] is num &&
            layout['cached_remove_transitions'] is num &&
            layout['cached_transitions'] is num,
      ),
      isTrue,
    );
    expect(
      archetypeMap.values.whereType<Map<Object?, Object?>>().any(
        (layout) =>
            layout['active'] == true &&
            (layout['components']! as Map<Object?, Object?>).values.contains(
              'orbit_motion',
            ),
      ),
      isTrue,
    );
    final diagnostics = app.context.resources.get<ScriptResources>().get(
      'lua_world_diagnostics',
    );
    expect(diagnostics, isA<Map<Object?, Object?>>());
    final diagnosticMap = diagnostics! as Map<Object?, Object?>;
    expect(diagnosticMap['entities'], app.context.world.entityCount);
    expect(diagnosticMap['packed_rows'], app.context.world.entityCount);
    expect(diagnosticMap['packed_values'], greaterThan(0));
    expect(diagnosticMap['cached_transitions'], isA<num>());
    final queryCache = app.context.resources.get<ScriptResources>().get(
      'lua_query_cache',
    );
    expect(queryCache, isA<Map<Object?, Object?>>());
    final queryCacheMap = queryCache! as Map<Object?, Object?>;
    expect(queryCacheMap['plans'], greaterThan(0));
    expect(queryCacheMap['scanned_archetypes'], greaterThan(0));
    expect(queryCacheMap['matched_archetypes'], greaterThan(0));
    expect(queryCacheMap['archetype_checks'], greaterThan(0));
    expect(
      app.context.resources.get<ScriptResources>().get('lua_unique_director'),
      director.id,
    );
    expect(
      app.context.resources.get<ScriptResources>().get('lua_orbit_pair_count'),
      91,
    );
    final orbitSnapshot = app.context.resources.get<ScriptResources>().get(
      'lua_orbit_snapshot',
    );
    expect(orbitSnapshot, isA<Map<Object?, Object?>>());
    final orbitSnapshotMap = orbitSnapshot! as Map<Object?, Object?>;
    expect(orbitSnapshotMap['count'], 14);
    expect(orbitSnapshotMap['directors'], 1);
    expect(orbitSnapshotMap['first_entity'], isA<num>());
    expect(orbitSnapshotMap['first_radius'], isA<num>());
    expect(
      app.context.world.getRuntime(director, directorKey),
      containsPair('samples', 1),
    );
    expect(
      archetypeMap.values.whereType<Map<Object?, Object?>>().any(
        (layout) =>
            layout['active'] == true &&
            (layout['components']! as Map<Object?, Object?>).values.contains(
              'garden_director',
            ),
      ),
      isTrue,
    );
    final ritual = app.context.resources.get<ScriptResources>().get(
      'lua_ritual',
    );
    expect(ritual, isA<Map<Object?, Object?>>());
    expect((ritual! as Map<Object?, Object?>)['ticks'], 1);
    expect(
      (app.context.resources.get<ScriptResources>().get('lua_director')!
          as Map<Object?, Object?>)['observed'],
      isTrue,
    );
    final scriptResources = app.context.resources.get<ScriptResources>();
    await app.dispose();
    expect(scriptResources.get('lua_plugin_cleaned'), isTrue);
  });
}
