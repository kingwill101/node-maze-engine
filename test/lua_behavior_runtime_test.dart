import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/assets/assets.dart';
import 'package:node/assets/scene_archive_asset.dart';
import 'package:node/audio/audio_components.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/component_binding.dart';
import 'package:node/engine/core_plugins.dart';
import 'package:node/engine/deterministic_random.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/event_binding.dart';
import 'package:node/engine/events.dart';
import 'package:node/engine/hot_reload.dart';
import 'package:node/engine/system.dart';
import 'package:node/engine/world.dart';
import 'package:node/engine/resource_binding.dart';
import 'package:node/engine/scene_archive.dart';
import 'package:node/engine/scene_tree.dart';
import 'package:node/game/components.dart';
import 'package:node/physics/physics_plugin.dart';
import 'package:node/scene/render_components.dart';
import 'package:node/scene/render_diagnostics.dart';
import 'package:node/scene/render_plugin.dart';
import 'package:node/scene/resource_diagnostics.dart';
import 'package:node/scene/camera_plugin.dart';
import 'package:node/scene/custom_effects.dart';
import 'package:node/scene/environment_assets.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/picking.dart';
import 'package:node/scene/path_registry.dart';
import 'package:node/scripting/lua_behavior_runtime.dart';
import 'package:node/scripting/lua_behavior_plugin.dart';
import 'package:node/scripting/lua_behavior_scheduler.dart';
import 'package:node/scripting/lua_behavior_component.dart';
import 'package:node/scripting/lua_events.dart';
import 'package:node/scripting/script_resources.dart';
import 'package:scene/physics.dart' as scene_physics;
import 'package:vector_math/vector_math.dart';

void main() {
  test('Lua authors, queries, and traverses ECS relations', () async {
    final context = EngineContext();
    final first = context.world.create();
    final second = context.world.create();
    final third = context.world.create();
    final lua = LuaBehaviorRuntime(context);

    await lua.load('''
      assert(Relation.set("targets", ${first.id}, ${second.id}, { threat = 4 }) == nil)
      Relation.set("targets", ${second.id}, ${third.id}, { threat = 2 })
      assert(Relation.has("targets", ${first.id}, ${second.id}))
      assert(Relation.get("targets", ${first.id}, ${second.id}).threat == 4)
      local targets = Relation.targets("targets", ${first.id})
      assert(#targets == 1 and targets[1] == ${second.id})
      local sources = Relation.sources("targets", ${third.id})
      assert(#sources == 1 and sources[1] == ${second.id})
      local path = Relation.path("targets", ${first.id}, ${third.id})
      assert(#path == 3 and path[2] == ${second.id})
      local edges = Relation.edges("targets")
      assert(#edges == 2 and edges[1].value.threat == 4)
    ''');

    expect(context.world.relationCount, 2);
    expect(
      lua.renderLuaLanguageServerAnnotations(),
      contains('function Relation.reachable(name, source, max_depth)'),
    );
  });

  test('Lua uses documented named deterministic random streams', () async {
    final firstContext = EngineContext();
    final first = LuaBehaviorRuntime(firstContext, randomSeed: 73);
    await first.load('''
      local value = Random.integer("level", 100000)
      assert(value >= 0 and value < 100000)
      assert(type(Random.number("weather")) == "number")
      assert(type(Random.boolean("enemies")) == "boolean")
    ''');
    final checkpoint = firstContext.resources
        .get<DeterministicRandomStreams>()
        .captureState();

    final secondContext = EngineContext();
    final second = LuaBehaviorRuntime(secondContext, randomSeed: 73);
    await second.load('''
      Random.integer("level", 100000)
      Random.number("weather")
      Random.boolean("enemies")
    ''');

    expect(
      secondContext.resources.get<DeterministicRandomStreams>().captureState(),
      checkpoint,
    );
    expect(
      first.renderLuaLanguageServerAnnotations(),
      contains('function Random.integer(stream, max)'),
    );
  });

  test('Lua API publishes editor documentation through library builder', () {
    final lua = LuaBehaviorRuntime(EngineContext());
    final annotations = lua.renderLuaLanguageServerAnnotations();
    final metadata = lua.renderLuaApiJson();

    expect(annotations, contains('---@class SceneMeshOptions'));
    expect(annotations, contains('---@class SceneLightOptions'));
    expect(annotations, contains('---@class SceneParticleOptions'));
    expect(annotations, contains('---@class SceneRendererOptions'));
    expect(annotations, contains('---@class SceneCameraOptions'));
    expect(
      annotations,
      contains('function Scene.physical_camera_exposure(options)'),
    );
    expect(annotations, contains('function Scene.renderer(entity, options)'));
    expect(
      annotations,
      contains('---@field lifetime_distribution? SceneParticleFloat'),
    );
    expect(annotations, contains('---@field shadow_filter?'));
    expect(annotations, contains('---@field channel_mask? integer'));
    expect(annotations, contains('---@class SceneRenderPolicyOptions'));
    expect(annotations, contains('function Scene.render_policy('));
    expect(annotations, contains('---@class SceneTextureOptions'));
    expect(annotations, contains('---@class SceneMaterialTextures'));
    expect(annotations, contains('---@field textures? SceneMaterialTextures'));
    expect(annotations, contains('---@field emissive_color? string'));
    expect(annotations, contains('---@field lightmap_rgbm? boolean'));
    expect(annotations, contains('---@field clearcoat_normal_scale? Vec2'));
    expect(annotations, contains('---@param options SceneMeshOptions'));
    expect(annotations, isNot(contains('function scene_set_mesh')));
    expect(
      annotations,
      isNot(contains('Internal Node Engine compatibility binding')),
    );
    expect(annotations, contains('function Scene.mesh(entity, options)'));
    expect(annotations, contains('function World.query(...)'));
    expect(annotations, contains('function App.request_exit(code, reason)'));
    expect(annotations, contains('function App.exit_requested()'));
    expect(annotations, contains('function App.exit_info()'));
    expect(annotations, contains('function World.exists(entity)'));
    expect(annotations, contains('function World.components(entity)'));
    expect(annotations, contains('function World.inspect(entity)'));
    expect(annotations, contains('function World.archetypes()'));
    expect(annotations, contains('---@class WorldArchetypeInfo'));
    expect(annotations, contains('---@field cached_transitions integer'));
    expect(annotations, contains('---@class WorldStorageDiagnostics'));
    expect(annotations, contains('function World.diagnostics()'));
    expect(annotations, contains('---@field unordered? boolean'));
    expect(annotations, contains('---@return table<string|any>|nil'));
    expect(annotations, contains('function Physics.raycast('));
    expect(annotations, contains('---@class PhysicsColliderOptions'));
    expect(annotations, contains('---@class PhysicsCompoundChildOptions'));
    expect(annotations, contains('---@alias PhysicsCombineRule'));
    expect(annotations, contains('---@field geometry? PhysicsShapeOptions'));
    expect(annotations, contains('---@class PhysicsJointOptions'));
    expect(annotations, contains('---@class PhysicsJointAxes'));
    expect(annotations, contains('---@class PhysicsJointMotorOptions'));
    expect(annotations, contains('---@class PhysicsCharacterOptions'));
    expect(annotations, contains('function Physics.shape_cast('));
    expect(annotations, contains('function Physics.contact_events()'));
    expect(annotations, contains('---@class CameraControllerOptions'));
    expect(annotations, contains('function Camera.controller('));
    expect(annotations, contains('---@class CameraActionMapOptions'));
    expect(annotations, contains('function Camera.action_map('));
    expect(annotations, contains('---@class ScenePickHit'));
    expect(annotations, contains('function Scene.pick('));
    expect(annotations, contains('function Scene.material_variant('));
    expect(annotations, contains('---@class SceneModelVariantState'));
    expect(annotations, contains('---@alias FmatParameterValue'));
    expect(
      annotations,
      contains('---@field parameters? {[string]:FmatParameterValue}'),
    );
    expect(annotations, contains('---@class ScenePointerEvent'));
    expect(annotations, contains('function Pointer.events()'));
    expect(annotations, contains('function Assets.load_text(path)'));
    expect(annotations, contains('function Assets.recursive_state(handle)'));
    expect(annotations, contains('function Assets.text_recursive(handle)'));
    expect(annotations, contains('function Assets.events()'));
    expect(annotations, contains('function Assets.remove(handle)'));
    expect(annotations, contains('function Assets.dependencies(handle)'));
    expect(annotations, contains('function Assets.dependents(handle)'));
    expect(annotations, contains('function Assets.group(handles)'));
    expect(annotations, contains('function Assets.group_progress(group)'));
    expect(annotations, contains('function Assets.group_wait(group)'));
    expect(annotations, contains('---@class AssetGroupProgress'));
    expect(annotations, contains('function Assets.scope(label)'));
    expect(annotations, contains('function Assets.retain(scope, handle)'));
    expect(annotations, contains('function Assets.collect_unused()'));
    expect(annotations, contains('---@class AssetCollectionResult'));
    expect(annotations, contains('function SceneArchive.load(path)'));
    expect(
      annotations,
      contains('function SceneArchive.instantiate(handle, options)'),
    );
    expect(annotations, contains('function SceneArchive.instance(instance)'));
    expect(annotations, contains('function SceneArchive.despawn(instance)'));
    expect(annotations, contains('function SaveGame.save(slot, entities)'));
    expect(annotations, contains('function SaveGame.restore(slot, options)'));
    expect(annotations, contains('function SaveGame.export(slot)'));
    expect(annotations, contains('function SaveGame.import(slot, data)'));
    expect(annotations, contains('---@class AssetDependency'));
    expect(annotations, contains('---@class TextAssetEvent'));
    expect(annotations, contains('---@alias AssetEventKind'));
    expect(annotations, contains('---@alias AssetLoadState'));
    expect(annotations, contains('function Audio.source(entity, options)'));
    expect(annotations, contains('---@class AudioSourceOptions'));
    expect(annotations, contains('---@class SceneEnvironmentVolumeOptions'));
    expect(annotations, contains('function Scene.reflection_probe('));
    expect(annotations, contains('function Scene.invalidate_irradiance('));
    expect(annotations, contains('---@class ScenePathOptions'));
    expect(annotations, contains('---@class ScenePathFrame'));
    expect(annotations, contains('function Scene.define_path('));
    expect(annotations, contains('function Scene.sample_path('));
    expect(annotations, contains('---@class SceneTrailOptions'));
    expect(annotations, contains('function Scene.clear_trail(entity)'));
    expect(annotations, contains('---@class SceneInstancedMeshOptions'));
    expect(
      annotations,
      contains('---@class SceneShaderInstanceAttributeOptions'),
    );
    expect(annotations, contains('---@field vertex_shader_entry? string'));
    expect(annotations, contains('---@field culling_mode?'));
    expect(annotations, contains('---@field winding_order?'));
    expect(annotations, contains('---@field depth_bias? number'));
    expect(annotations, contains('---@class SceneAuthoredAnimationOptions'));
    expect(annotations, contains('function Scene.define_animation('));
    expect(annotations, contains('function Scene.remove_defined_animation('));
    expect(annotations, contains('---@class SceneModelNodeState'));
    expect(annotations, contains('function Scene.model_node('));
    expect(annotations, contains('function Scene.model_nodes('));
    expect(
      annotations,
      contains('---@field attributes? {[string]:number|number[]}'),
    );
    expect(annotations, contains('function Scene.update_instances('));
    expect(annotations, contains('---@class SceneLodOptions'));
    expect(annotations, contains('function Scene.lod_settings('));
    expect(annotations, contains('---@class SceneBillboardBatchOptions'));
    expect(annotations, contains('function Scene.update_billboards('));
    expect(annotations, contains('---@class SceneSweptGeometryOptions'));
    expect(annotations, contains('function Scene.update_swept_path('));
    expect(annotations, contains('---@class SceneMeshParticleOptions'));
    expect(annotations, contains('function Scene.mesh_particles_paused('));
    expect(annotations, contains('---@class SceneSemanticsOptions'));
    expect(annotations, contains('function Scene.semantics(entity, options)'));
    expect(annotations, contains('---@class SceneModelOptions'));
    expect(annotations, contains('---@field source? string'));
    expect(annotations, contains('---@field kind? "model"|"fscene"'));
    expect(annotations, contains('---@field package? string'));
    expect(annotations, contains('---@field apply_stage? boolean'));
    expect(annotations, contains('---@field lazy_subtrees? string[]'));
    expect(
      annotations,
      contains('---@field stream_all_lazy_subtrees? boolean'),
    );
    expect(annotations, contains('---@class SceneAnimationOptions'));
    expect(annotations, contains('---@class SceneAnimationControlOptions'));
    expect(annotations, contains('---@class SceneAnimationState'));
    expect(annotations, contains('function Scene.animation('));
    expect(annotations, contains('function Scene.animation_state('));
    expect(annotations, contains('---@class SceneWidgetSurfaceOptions'));
    expect(annotations, contains('function Scene.widget_surface('));
    expect(annotations, contains('---@class SceneSplatOptions'));
    expect(annotations, contains('function Scene.splat(entity, options)'));
    expect(annotations, contains('---@class SceneLineSegmentsOptions'));
    expect(annotations, contains('function Scene.update_line_segments('));
    expect(annotations, contains('---@class ScenePolylineOptions'));
    expect(annotations, contains('function Scene.update_polyline('));
    expect(annotations, contains('---@class RenderGraphCaptureOptions'));
    expect(annotations, contains('---@class RenderGraphCapturedPass'));
    expect(annotations, contains('function RenderDiagnostics.capture('));
    expect(annotations, contains('---@class EnvironmentAssetOptions'));
    expect(annotations, contains('---@alias EnvironmentAssetState'));
    expect(annotations, contains('function EnvironmentAssets.preload('));
    expect(annotations, contains('---@class GpuResourceGroupStatus'));
    expect(annotations, contains('---@class GpuMemoryReport'));
    expect(annotations, contains('---@alias GpuAssetKind'));
    expect(annotations, contains('function GpuResources.preload('));
    expect(annotations, contains('---@class PostEffectOptions'));
    expect(annotations, contains('---@class CustomRenderPassOptions'));
    expect(annotations, contains('---@alias CustomRenderStage'));
    expect(annotations, contains('function RenderEffects.custom_pass('));
    expect(annotations, contains('---@alias ShaderMaterialSceneInput'));
    expect(annotations, contains('---@class SceneProceduralMeshOptions'));
    expect(annotations, contains('---@class SceneMorphTarget'));
    expect(annotations, contains('---@alias SceneMeshTopology'));
    expect(annotations, contains('function Scene.procedural_mesh('));
    expect(annotations, contains('---@class SceneRenderViewOptions'));
    expect(annotations, contains('function Scene.request_render_target('));
    expect(annotations, contains('---@class SceneColorGradingOptions'));
    expect(annotations, contains('---@class SceneTaaOptions'));
    expect(annotations, contains('---@class SceneAmbientOcclusionOptions'));
    expect(annotations, contains('---@class SceneGlobalIlluminationOptions'));
    expect(annotations, contains('---@class SceneSkyOptions'));
    expect(annotations, contains('function Scene.invalidate_sky('));
    expect(annotations, contains('function Scene.reset_auto_exposure('));
    expect(metadata, isNot(contains('query_components')));
    expect(metadata, contains('"World"'));
    expect(metadata, contains('QueryFilter'));
    expect(annotations, contains('---@class QueryCursor'));
    expect(annotations, contains('---@class QueryRow'));
    expect(annotations, contains('---@class StructuralQueryClause'));
    expect(annotations, contains('---@class QueryCacheDiagnostics'));
    expect(annotations, contains('function World.query_cache()'));
    expect(annotations, contains('function World.query_single(filter)'));
    expect(annotations, contains('function World.query_row_single(filter)'));
    expect(annotations, contains('---@class QueryEntityPair'));
    expect(annotations, contains('---@class QueryRowPair'));
    expect(
      annotations,
      contains('function World.query_pairs(filter, max_pairs)'),
    );
    expect(
      annotations,
      contains('function World.query_row_pairs(filter, max_pairs)'),
    );
    expect(annotations, contains('---@class QueryChangeResult'));
    expect(annotations, contains('---@field fetch? string|string[]'));
    expect(annotations, contains('---@field fetch_optional? string|string[]'));
    expect(annotations, contains('---@field has? string|string[]'));
    expect(annotations, contains('---@field any_of? StructuralQueryClause[]'));
    expect(annotations, contains('---@field write? string|string[]'));
    expect(annotations, contains('---@field rows? QueryRow[]'));
    expect(annotations, contains('---@field removals_truncated? boolean'));
    expect(annotations, contains('function World.query_rows(filter)'));
    expect(
      annotations,
      contains('function World.query_many(entities, filter)'),
    );
    expect(
      annotations,
      contains('function World.query_rows_many(entities, filter)'),
    );
    expect(
      annotations,
      contains('function World.query_changes(filter, cursor)'),
    );
    expect(annotations, contains('---@alias SystemSchedule'));
    expect(annotations, contains('---@alias SystemHandler'));
    expect(annotations, contains('function App.add_system('));
    expect(annotations, contains('function App.add_plugin(name, plugin)'));
    expect(annotations, contains('---@class LuaPlugin'));
    expect(annotations, contains('---@class LuaBehaviorOptions'));
    expect(annotations, contains('---@field finish? fun()'));
    expect(annotations, contains('---@field cleanup? fun()'));
    expect(annotations, contains('function App.has_plugin(name)'));
    expect(annotations, contains('function App.plugins()'));
    expect(annotations, contains('function App.add_plugin_group(group)'));
    expect(annotations, contains('function PluginGroup.disable(group, name)'));
    expect(annotations, contains('---@class LuaPluginGroup'));
    expect(annotations, contains('function App.add_apply_deferred('));
    expect(annotations, contains('function App.configure_set('));
    expect(annotations, contains('function App.add_schedule('));
    expect(annotations, contains('function App.run_schedule('));
    expect(annotations, contains('function App.schedules('));
    expect(annotations, contains('function App.schedule_plan(name)'));
    expect(annotations, contains('---@class ScheduleDiagnostic'));
    expect(annotations, contains('---@class SystemExecutionDiagnostic'));
    expect(annotations, contains('function App.schedule_diagnostics(name)'));
    expect(annotations, contains('function App.clear_schedule_diagnostics('));
    expect(annotations, contains('---@field in_sets? string|string[]'));
    expect(annotations, contains('---@field local_state? table'));
    expect(
      annotations,
      contains('---@field on_error? "continue"|SystemErrorHandler'),
    );
    expect(annotations, contains('---@alias SystemErrorHandler'));
    expect(annotations, contains('function App.set_error_handler('));
    expect(annotations, contains('function Commands.apply_deferred()'));
    expect(annotations, contains('function Commands.apply_transactional()'));
    expect(annotations, contains('function Commands.spawn_batch(bundles)'));
    expect(annotations, contains('function Commands.add_batch(patches)'));
    expect(annotations, contains('function Commands.remove_batch(removals)'));
    expect(annotations, contains('function Commands.despawn_batch(entities)'));
    expect(
      annotations,
      contains('function Commands.despawn_recursive_batch(roots)'),
    );
    expect(annotations, contains('---@class ComponentBatchPatch'));
    expect(annotations, contains('---@class ComponentBatchRemoval'));
    expect(annotations, contains('---@field reads? string|string[]'));
    expect(annotations, contains('---@field writes? string|string[]'));
    expect(annotations, contains('---@field resource_reads? string|string[]'));
    expect(annotations, contains('---@field resource_writes? string|string[]'));
    expect(annotations, contains('---@field exclusive? boolean'));
    expect(
      annotations,
      contains('---@field allow_ambiguous_with? string|string[]'),
    );
    expect(annotations, contains('function System.add('));
    expect(annotations, contains('---@class SystemOptions'));
    expect(annotations, contains('---@class SystemSetOptions'));
    expect(annotations, contains('---@alias RunCondition'));
    expect(annotations, contains('function Component.define('));
    expect(
      annotations,
      contains('---@field requires? {[string]:table|boolean}'),
    );
    expect(annotations, contains('function Resource.insert('));
    expect(annotations, contains('function Resource.init('));
    expect(annotations, contains('function Resource.names('));
    expect(annotations, contains('function Resource.schema('));
    expect(annotations, contains('function Resource.registered('));
    expect(annotations, contains('function Resource.changes('));
    expect(annotations, contains('function Module.available('));
    expect(annotations, contains('function Module.unload('));
    expect(annotations, contains('function Json.encode('));
    expect(annotations, contains('function Json.decode('));
    expect(annotations, contains('function Commands.add('));
    expect(annotations, contains('function Commands.set_error_handler('));
    expect(annotations, contains('function Prefab.instantiate('));
    expect(annotations, contains('function Prefab.define_variant('));
    expect(annotations, contains('function Prefab.variants('));
    expect(annotations, contains('function Prefab.instance('));
    expect(annotations, contains('function Prefab.instances('));
    expect(annotations, contains('function Prefab.diff('));
    expect(annotations, contains('function Prefab.propagate('));
    expect(annotations, contains('---@class PrefabInstanceInfo'));
    expect(annotations, contains('---@class PrefabInstanceDiff'));
    expect(annotations, contains('function Prefab.define_all('));
    expect(annotations, contains('function Prefab.load('));
    expect(annotations, contains('function Prefab.reload('));
    expect(annotations, contains('function Prefab.spawn('));
    expect(annotations, contains('function Prefab.spawn_batch('));
    expect(annotations, contains('---@class PrefabSpawnRequest'));
    expect(annotations, contains('---@class PrefabCatalogLoadResult'));
    expect(annotations, contains('---@class ScriptEvent'));
    expect(annotations, contains('---@class EventReadResult'));
    expect(annotations, contains('function Event.send('));
    expect(annotations, contains('function Event.send_to('));
    expect(annotations, contains('function Event.read_all('));
    expect(annotations, contains('---@field target? integer|nil'));
    expect(annotations, contains("---@field event_target? integer|'self'"));
    expect(annotations, contains('function Event.schema('));
    expect(annotations, contains('function Event.registered('));
    expect(annotations, contains('---@class ReflectedTypeInfo'));
    expect(annotations, contains('function Reflect.catalog('));
    expect(annotations, contains('function Reflect.names('));
    expect(annotations, contains('function Reflect.schema('));
    expect(annotations, contains('---@alias StateValue'));
    expect(annotations, contains('---@class StateCondition'));
    expect(annotations, contains('function State.define('));
    expect(annotations, contains('function State.set('));
    expect(annotations, contains('function State.scope('));
    expect(annotations, contains('function State.spawn('));
    expect(annotations, contains('function Condition.all('));
    expect(annotations, contains('function Condition.every('));
    expect(annotations, contains('---@class TimerOptions'));
    expect(annotations, contains('function Time.set_scale('));
    expect(annotations, contains('function Timer.start('));
    expect(annotations, contains('function Input.bind(action, buttons)'));
    expect(annotations, contains('function Input.bind_axis('));
    expect(annotations, contains('function Input.value('));
    expect(annotations, contains('function Input.axis2d('));
    expect(annotations, contains('---@alias ComponentLifecycle'));
    expect(annotations, contains('function Observer.add('));
    expect(annotations, contains('function HotReload.path('));
  });

  test('Lua can invoke the shared application hot-reload pipeline', () async {
    final source = MemoryAssetSource({'logic.lua': utf8.encode('return 1')});
    final app = GameApp()
      ..addPlugin(AssetPlugin(source: source))
      ..addPlugin(const HotReloadPlugin())
      ..start();
    final assets = app.context.resources.get<AssetServer>();
    final handle = assets.load<TextAsset>('logic.lua');
    await assets.wait(handle);
    source.assets['logic.lua'] = utf8.encode('return 2');
    final root = app.context.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(app.context);
    await lua.load('''
      function ready(entity)
        local result = HotReload.path('script', 'logic.lua')
        Resource.insert('hot_reload_revision', result.revision)
        Resource.insert('hot_reload_targets', result.targets)
      end
    ''');

    await lua.ready(root);

    expect(assets.get(handle)?.text, 'return 2');
    expect(
      app.context.resources.get<ScriptResources>().get('hot_reload_revision'),
      1,
    );
    await app.dispose();
  });

  test('Lua can request application exit for its embedding host', () async {
    final engine = EngineContext();
    final lua = LuaBehaviorRuntime(engine);

    await lua.load('''
      assert(App.exit_requested() == false)
      assert(App.request_exit(7, "return to hub") == true)
      assert(App.request_exit(9, "ignored") == false)
      local request = App.exit_info()
      assert(request.code == 7)
      assert(request.reason == "return to hub")
    ''');

    final exit = engine.resources.get<AppLifecycle>().exit;
    expect(exit?.code, 7);
    expect(exit?.reason, 'return to hub');
  });

  test('Lua binds and consumes device-independent gameplay actions', () async {
    final engine = EngineContext();
    final entity = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Input.bind('move_left', {'KeyA', 'ArrowLeft'})
        Input.bind('move_right', {'KeyD', 'ArrowRight'})
        Input.bind('move_up', 'KeyW')
        Input.bind('move_down', 'KeyS')
        Input.bind_axis('look', 'GamepadRightX', 0.5)
        Input.inject_press('KeyD')
        Input.inject_press('KeyW')
        Input.inject_axis('GamepadRightX', 0.8)
        entity_set_property(entity, 'horizontal', Input.axis('move_left', 'move_right'))
        local movement = Input.axis2d('move_left', 'move_right', 'move_down', 'move_up')
        entity_set_property(entity, 'move_x', movement.x)
        entity_set_property(entity, 'move_y', movement.y)
        entity_set_property(entity, 'started', Input.just_pressed('move_right'))
        entity_set_property(entity, 'look', Input.value('look'))
        entity_set_property(entity, 'raw_look', Input.axis_value('GamepadRightX'))
        entity_set_property(entity, 'look_scale', Input.axis_bindings('look').GamepadRightX)
        Input.inject_release('KeyD')
        entity_set_property(entity, 'axis_cleared', Input.clear_axis('GamepadRightX'))
        entity_set_property(entity, 'stopped', Input.just_released('move_right'))
      end
    ''');

    await lua.ready(entity);

    final properties = engine.world.get<ScriptProperties>(entity).values;
    expect(properties['horizontal'], 1);
    expect(properties['move_x'], closeTo(math.sqrt1_2, 1e-10));
    expect(properties['move_y'], closeTo(math.sqrt1_2, 1e-10));
    expect(properties['started'], isTrue);
    expect(properties['look'], closeTo(.4, 1e-10));
    expect(properties['raw_look'], closeTo(.8, 1e-10));
    expect(properties['look_scale'], closeTo(.5, 1e-10));
    expect(properties['axis_cleared'], isTrue);
    expect(properties['stopped'], isTrue);
    expect(engine.resources.get<ActionInput>().bindingsFor('move_left'), {
      'KeyA',
      'ArrowLeft',
    });
  });

  test('Lua authors advanced Flutter Scene lights', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.light(entity, {
          kind = 'directional', direction = { 0, -1, 0.25 },
          intensity = 4, priority = 7, cast_shadows = true,
          channel_mask = 3, shadow_caster_channel_mask = 1,
          cache_static_shadows = false, shadow_fade_range = 5,
          shadow_softness = 0.25, shadow_cascade_count = 3,
          shadow_max_distance = 90, shadow_cascade_split_lambda = 0.75,
          first_cascade_far_bound = 12, cascade_overlap = 0.15,
          shadow_map_resolution = 2048, shadow_depth_bias = 0.01,
          shadow_normal_bias = 0.04, shadow_ambient_strength = 0.5,
          shadow_filter = 'pcss', shadow_caster_faces = 'back',
          contact_shadows = true, contact_shadow_distance = 0.4,
          angular_radius = 0.02,
        })
      end
    ''');

    await lua.ready(entity);
    final light = engine.world.get<SceneLight3d>(entity);
    expect(light.localDirection, Vector3(0, -1, .25));
    expect(light.priority, 7);
    expect(light.channelMask, 3);
    expect(light.shadowCasterChannelMask, 1);
    expect(light.cacheStaticShadows, isFalse);
    expect(light.shadowCascadeCount, 3);
    expect(light.shadowMaxDistance, 90);
    expect(light.firstCascadeFarBound, 12);
    expect(light.shadowMapResolution, 2048);
    expect(light.shadowFilter, SceneDirectionalShadowFilter.pcss);
    expect(light.shadowCasterFaces, SceneShadowCasterFaces.back);
    expect(light.contactShadows, isTrue);
    expect(light.contactShadowDistance, .4);
    expect(light.angularRadius, .02);
  });

  test(
    'Lua preloads typed environment assets and inspects residency',
    () async {
      final engine = EngineContext();
      final backend = _FakeEnvironmentAssetBackend();
      engine.resources.insert(SceneEnvironmentAssets(backend));
      final entity = engine.world.create();
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(entity)
        local loaded = EnvironmentAssets.preload('assets/sky/stars.ktx2', {
          kind = 'ktx2', max_width = 2048,
          diffuse_sh_asset = 'assets/sky/stars.sh',
        })
        entity_set_property(entity, 'environment_loaded', loaded)
        entity_set_property(entity, 'environment_state',
          EnvironmentAssets.state('assets/sky/stars.ktx2', {
            kind = 'ktx2', max_width = 2048,
            diffuse_sh_asset = 'assets/sky/stars.sh',
          }))
      end
    ''');

      await lua.ready(entity);

      expect(backend.request?.asset, 'assets/sky/stars.ktx2');
      expect(backend.request?.kind, SceneEnvironmentAssetKind.ktx2);
      expect(backend.request?.maxWidth, 2048);
      expect(
        backend.request?.diffuseSphericalHarmonicsAsset,
        'assets/sky/stars.sh',
      );
      final values = engine.world.get<ScriptProperties>(entity).values;
      expect(values['environment_loaded'], isTrue);
      expect(values['environment_state'], 'loaded');
    },
  );

  test('Lua owns GPU assets in named scopes and reports memory', () async {
    final engine = EngineContext();
    final backend = _FakeSceneResourceBackend();
    engine.resources.insert(SceneResources(backend));
    final entity = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        GpuResources.group('level-one')
        GpuResources.preload('level-one', 'texture', 'assets/wall.png')
        GpuResources.preload('level-one', 'scene', 'assets/hero.glb')
        GpuResources.wait('level-one')
        local status = GpuResources.status('level-one')
        local memory = GpuResources.memory_report()
        entity_set_property(entity, 'loads', status.completed)
        entity_set_property(entity, 'resident', memory.total_bytes)
        entity_set_property(entity, 'released',
          GpuResources.release('level-one'))
      end
    ''');

    await lua.ready(entity);

    expect(backend.loads, [
      (SceneGpuAssetKind.texture, 'assets/wall.png'),
      (SceneGpuAssetKind.scene, 'assets/hero.glb'),
    ]);
    final values = engine.world.get<ScriptProperties>(entity).values;
    expect(values['loads'], 2);
    expect(values['resident'], 4096);
    expect(values['released'], isTrue);
    expect(backend.hasGroup('level-one'), isFalse);
  });

  test('Lua authors post effects and depth-aware custom passes', () async {
    final engine = EngineContext();
    final backend = _FakeCustomEffectsBackend();
    engine.resources.insert(SceneCustomEffects(backend));
    final entity = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        RenderEffects.post_effect({
          id = 'dream', bundle = 'dream_fx', entry = 'DreamFragment',
          insertion = 'after_tone_mapping', use_frame_info = true,
          uniforms = { DreamInfo = {0.5, 1.0, 2.0, 0.0} },
        })
        RenderEffects.custom_pass({
          id = 'runes', bundle = 'rune_fx', entry = 'RuneFragment',
          stage = 'before_tone_mapping',
          inputs = {'depth', 'normals', 'shadow_map'},
          mask_layer = 8, mask_sampler = 'rune_mask',
          mask_color = {0.1, 0.8, 1.0, 1.0},
        })
        RenderEffects.set_enabled('runes', false)
        local state = RenderEffects.state()
        entity_set_property(entity, 'passes', #state.custom_passes)
      end
    ''');

    await lua.ready(entity);

    expect(backend.post?.id, 'dream');
    expect(backend.post?.insertion, ScenePostInsertion.afterToneMapping);
    expect(backend.post?.useFrameInfo, isTrue);
    expect(backend.post?.uniforms['DreamInfo'], [0.5, 1, 2, 0]);
    expect(backend.pass?.stage, SceneCustomRenderStage.beforeToneMapping);
    expect(backend.pass?.inputs, {
      SceneCustomRenderInput.depth,
      SceneCustomRenderInput.normals,
      SceneCustomRenderInput.shadowMap,
    });
    expect(backend.pass?.maskLayer, 8);
    expect(backend.pass?.maskSampler, 'rune_mask');
    expect(backend.enabled['runes'], isFalse);
    expect(engine.world.get<ScriptProperties>(entity).values['passes'], 1);
  });

  test('Lua captures portable render graph diagnostics', () async {
    final engine = EngineContext();
    final backend = _FakeRenderDiagnosticsBackend();
    engine.resources.insert(SceneRenderDiagnostics(backend));
    final entity = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        local capture = RenderDiagnostics.capture({
          view_index = 2,
          capture_images = true,
          thumbnail_max_dimension = 96,
          only_keys = {'sceneColor'},
          timeout_seconds = 2,
        })
        entity_set_property(entity, 'captured_pass', capture.passes[1].name)
        entity_set_property(entity, 'captured_width', capture.pixel_width)
      end
    ''');

    await lua.ready(entity);

    expect(backend.request?.viewIndex, 2);
    expect(backend.request?.captureImages, isTrue);
    expect(backend.request?.thumbnailMaxDimension, 96);
    expect(backend.request?.onlyKeys, {'sceneColor'});
    expect(backend.request?.timeout, const Duration(seconds: 2));
    final properties = engine.world.get<ScriptProperties>(entity).values;
    expect(properties['captured_pass'], 'opaque');
    expect(properties['captured_width'], 1280);
    final diagnostics = engine.resources.get<SceneRenderDiagnostics>();
    expect(diagnostics.revision, 1);
    expect(diagnostics.latest?.totalCpuMicroseconds, 37);
    expect(diagnostics.capturing, isFalse);
  });

  test(
    'Lua authors native continuous polylines and animated draw ranges',
    () async {
      final engine = EngineContext();
      final app = GameApp(context: engine)
        ..addPlugin(const SceneRenderPlugin());
      final entity = engine.world.create([Transform3(2, 3, 4)]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(entity)
        Scene.polyline(entity, {
          points = {{0, 0, 0}, {1, 1, 0}, {2, 0, 0}},
          width = 6, width_mode = 'screen_pixels', cap = 'round',
          dash_length = 0.4, gap_length = 0.2, dash_cap = 'round',
          vertex_widths = {2, 6, 3},
          vertex_colors = {{1, 0, 0, 1}, {0, 1, 0, 1}, {0, 0, 1, 1}},
          draw_start = 0.1, draw_end = 0.75,
        })
        Scene.update_polyline(entity, {draw_start = 0.25, draw_end = 0.9})
      end
    ''');

      await lua.ready(entity);
      app.update(1 / 60);

      final line = engine.world.get<ScenePolyline3d>(entity);
      expect(line.points, hasLength(3));
      expect(line.width, 6);
      expect(line.widthMode, ScenePolylineWidthMode.screenPixels);
      expect(line.cap, ScenePolylineCap.round);
      expect(line.dashLength, .4);
      expect(line.gapLength, .2);
      expect(line.dashCap, ScenePolylineCap.round);
      expect(line.vertexWidths, [2, 6, 3]);
      expect(line.vertexColors, hasLength(3));
      expect(line.drawStart, .25);
      expect(line.drawEnd, .9);

      final extracted = SceneRenderPlugin.sceneOf(app).entities
          .singleWhere((item) => item.entity == entity)
          .polyline!;
      expect(extracted.points[1], Vector3(1, 1, 0));
      expect(extracted.vertexWidths, [2, 6, 3]);
      expect(extracted.vertexColors![2], Vector4(0, 0, 1, 1));
      expect(extracted.drawStart, .25);
      await app.dispose();
    },
  );

  test('Lua authors line batches, highlights, and offscreen views', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final lineEntity = engine.world.create([Transform3(0, 0, 0)]);
    final cameraEntity = engine.world.create([Transform3(0, 2, -5)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        if entity == ${lineEntity.id} then
          Scene.line_segments(entity, {
            width = 0.08, normal_offset = 0.01,
            segments = {
              { start = { 0, 0, 0 }, ['end'] = { 1, 0, 0 } },
              { start = { 1, 0, 0 }, ['end'] = { 1, 1, 0 } },
            },
          })
          Scene.update_line_segments(entity, {
            { start = { 2, 3, 4 }, ['end'] = { 5, 6, 7 } },
          })
          Scene.highlight(entity, { 0.2, 0.8, 1, 0.9 })
        else
          Scene.camera(entity, {
            active = true, projection = 'orthographic',
            orthographic_height = 18, near = 0.2, far = 300,
          })
          Scene.material(entity, { parameters = {
            photo_exposure = Scene.physical_camera_exposure({
              aperture = 16, shutter_speed = 0.008, iso = 100,
            }),
          } })
          Scene.renderer(entity, {
            anti_aliasing = 'fxaa', render_scale = 0.75,
            filter_quality = 'none',
          })
          Scene.render_view(entity, {
            target = 'security_feed', target_width = 1024,
            target_height = 512, update = 'manual',
            target_filter = 'nearest', target_wrap = 'repeat',
            layer_mask = 5, order = -2, anti_aliasing = 'smaa',
            culling_planes = {
              { normal = { 0, 1, 0 }, constant = -0.5 },
            },
          })
          Scene.request_render_target(entity)
        end
      end
    ''');

    await lua.ready(lineEntity);
    await lua.ready(cameraEntity);
    app.update(1 / 60);

    final lines = engine.world.get<SceneLineSegments3d>(lineEntity);
    expect(lines.segments, hasLength(1));
    expect(lines.segments.single.start, Vector3(2, 3, 4));
    expect(lines.segments.single.end, Vector3(5, 6, 7));
    expect(lines.width, .08);
    expect(lines.revision, greaterThan(0));
    final highlight = engine.world.get<SceneHighlight3d>(lineEntity).color;
    expect(highlight[0], closeTo(.2, 1e-6));
    expect(highlight[1], closeTo(.8, 1e-6));
    expect(highlight[2], closeTo(1, 1e-6));
    expect(highlight[3], closeTo(.9, 1e-6));

    final view = engine.world.get<SceneRenderView3d>(cameraEntity);
    final camera = engine.world.get<SceneCamera3d>(cameraEntity);
    expect(camera.projection, SceneCameraProjection3d.orthographic);
    expect(camera.orthographicHeight, 18);
    expect(camera.near, .2);
    expect(
      engine.world
          .get<SceneMaterial3d>(cameraEntity)
          .parameters['photo_exposure'],
      closeTo(
        physicalCameraExposure3d(aperture: 16, shutterSpeed: .008, iso: 100),
        1e-12,
      ),
    );
    expect(view.target, 'security_feed');
    expect(view.targetWidth, 1024);
    expect(view.updatePolicy, SceneRenderUpdatePolicy.manual);
    expect(view.targetFilter, SceneTextureFilter3d.nearest);
    expect(view.targetAddressMode, SceneTextureAddressMode3d.repeat);
    expect(view.layerMask, 5);
    expect(view.antiAliasing, SceneAntiAliasing.smaa);
    expect(view.cullingPlanes.single.constant, -.5);
    expect(view.requestRevision, 1);
    final renderer = engine.world.get<SceneRenderer3d>(cameraEntity);
    expect(renderer.antiAliasing, SceneAntiAliasing.fxaa);
    expect(renderer.renderScale, .75);
    expect(renderer.filterQuality, SceneFilterQuality.none);
    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == cameraEntity);
    expect(extracted.renderView?.requestRevision, 1);
    expect(extracted.renderer?.antiAliasing, SceneAntiAliasing.fxaa);
    expect(extracted.renderer?.renderScale, .75);
    final sampling = realizeRenderTextureSampling(extracted.renderView!);
    expect(sampling.filter.name, 'nearest');
    expect(sampling.wrap.name, 'repeat');
    await app.dispose();
  });

  test('Lua authors widget surfaces, splats, and model variants', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final widgetEntity = engine.world.create([Transform3(0, 0, 0)]);
    final splatEntity = engine.world.create([Transform3(1, 0, 0)]);
    final modelEntity = engine.world.create([Transform3(2, 0, 0)]);
    final fsceneEntity = engine.world.create([Transform3(3, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        if entity == ${widgetEntity.id} then
          Scene.widget_surface(entity, {
            slot = 'quest_log', width = 640, height = 360,
            pixel_ratio = 2, world_height = 1.5,
            update = 'interval', interval_seconds = 0.25,
            input = 'manual', occlusion_hiding = true,
          })
        elseif entity == ${splatEntity.id} then
          Scene.splat(entity, {
            asset = 'assets/world/garden.ply', opacity = 0.75,
            splat_scale = 1.4, tint = { 1, 0.5, 0.25, 0.8 },
            sh_degree = 1, antialiased = false,
            crop_mode = 'exclude',
            crop = {
              position = { x = 1, y = 2, z = 3 },
              scale = { x = 2, y = 3, z = 4 },
            },
          })
        elseif entity == ${modelEntity.id} then
          Scene.model(entity, {
            path = 'assets/hero.glb', subtree = 'body',
            material_variant = 'moonlit', animation = 'idle',
          })
        else
          Scene.model(entity, {
            path = 'assets/levels/forest.fscene', kind = 'fscene',
            package = 'adventure_pack',
            apply_stage = true,
            lazy_subtrees = { 'north_chunk', 'boss_room' },
            stream_all_lazy_subtrees = false,
          })
          Scene.render_policy(entity, {
            frustum_culled = false, light_channel_mask = 5,
            shadow_static = true, casts_shadows = false,
          })
        end
      end
    ''');

    await lua.ready(widgetEntity);
    await lua.ready(splatEntity);
    await lua.ready(modelEntity);
    await lua.ready(fsceneEntity);
    app.update(1 / 60);

    final surface = engine.world.get<SceneWidgetSurface3d>(widgetEntity);
    expect(surface.slot, 'quest_log');
    expect(surface.width, 640);
    expect(surface.updatePolicy, SceneWidgetUpdatePolicy.interval);
    expect(surface.updateInterval, const Duration(milliseconds: 250));
    expect(surface.input, SceneWidgetInput.manual);
    expect(surface.occlusionHiding, isTrue);

    final splat = engine.world.get<SceneSplat3d>(splatEntity);
    expect(splat.asset, 'assets/world/garden.ply');
    expect(splat.opacity, .75);
    expect(splat.scale, 1.4);
    expect(splat.tint, Vector4(1, .5, .25, .8));
    expect(splat.cropMode, SceneSplatCropMode.exclude);
    expect(splat.cropTransform?.getTranslation(), Vector3(1, 2, 3));

    final model = engine.world.get<SceneAsset3d>(modelEntity);
    expect(model.subtree, 'body');
    expect(model.materialVariant, 'moonlit');
    final authoredScene = engine.world.get<SceneAsset3d>(fsceneEntity);
    expect(authoredScene.kind, SceneAssetKind3d.fscene);
    expect(authoredScene.assetPackage, 'adventure_pack');
    expect(authoredScene.applyStage, isTrue);
    expect(authoredScene.lazySubtrees, ['north_chunk', 'boss_room']);
    expect(authoredScene.streamAllLazySubtrees, isFalse);
    final policy = engine.world.get<SceneRenderPolicy3d>(fsceneEntity);
    expect(policy.frustumCulled, isFalse);
    expect(policy.lightChannelMask, 5);
    expect(policy.shadowStatic, isTrue);
    expect(policy.castsShadows, isFalse);
    final extracted = SceneRenderPlugin.sceneOf(app).entities;
    expect(
      extracted
          .singleWhere((item) => item.entity == widgetEntity)
          .widgetSurface
          ?.slot,
      'quest_log',
    );
    expect(
      extracted.singleWhere((item) => item.entity == splatEntity).splat?.asset,
      'assets/world/garden.ply',
    );
    await app.dispose();
  });

  test('Lua authors projected 3D semantics and standard actions', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.semantics(entity, {
          label = 'Moon gate', value = 'sealed',
          hint = 'Collect seven crystals', button = true,
          sort_order = 3, text_direction = 'ltr',
          occlusion_hiding = true,
          bounds_min = { x = -1, y = 0, z = -0.5 },
          bounds_max = { x = 1, y = 2, z = 0.5 },
          actions = { 'tap', 'long_press', 'focus_gained' },
        })
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final semantics = engine.world.get<SceneSemantics3d>(entity);
    expect(semantics.label, 'Moon gate');
    expect(semantics.value, 'sealed');
    expect(semantics.button, isTrue);
    expect(semantics.sortOrder, 3);
    expect(semantics.textDirection, SceneTextDirection.leftToRight);
    expect(semantics.boundsMin, Vector3(-1, 0, -.5));
    expect(semantics.boundsMax, Vector3(1, 2, .5));
    expect(semantics.actions, {
      SceneSemanticAction.tap,
      SceneSemanticAction.longPress,
      SceneSemanticAction.focusGained,
    });
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.semantics?.hint, 'Collect seven crystals');
    expect(extracted.semantics?.boundsMin, isNot(same(semantics.boundsMin)));
    await app.dispose();
  });

  test('Lua authors instanced 3D mesh particles and transport state', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.particles(entity, { max_particles = 2 })
        Scene.material(entity, { kind = 'unlit', color = '#ff8833' })
        Scene.mesh_particles(entity, {
          max_particles = 96, rate = 18, lifetime = 2.5,
          shape = 'cone', size = 0.2,
          shape_radius = 0.4, shape_angle = 0.7,
          lifetime_distribution = { kind = 'uniform', min = 1.5, max = 3.5 },
          start_speed = { kind = 'uniform', min = 2, max = 5 },
          start_size = { kind = 'curve', scale = 2, keys = {
            { time = 0, value = 0.1 }, { time = 1, value = 0.5 },
          } },
          gravity = { 0, -4, 0 }, looping = false, duration = 4,
          fixed_step = 0.01, max_frame_time = 0.1, seed = 42, prewarm = 0.2,
          bursts = { { time = 0.5, count = 12, interval = 1, cycles = 3 } },
          modules = { 'turbulence', 'rotation', 'drag' },
          acceleration = { 1, 2, 3 }, drag_coefficient = 0.4,
          size_over_life = { kind = 'uniform', min = 0.5, max = 1 },
          color_over_life = {
            { time = 0, color = '#ffffff' },
            { time = 1, color = '#ff000000' },
          },
          flipbook_frames = 16, flipbook_frames_per_second = 12,
          flipbook_random_start = true,
          turbulence_strength = 2.5, turbulence_frequency = 0.75,
          turbulence_scroll = { 0, 1, 0 }, turbulence_seed = 99,
          geometries = { 'icosphere', 'box', 'wedge' },
          facing = 'velocity_aligned',
        })
        Scene.mesh_particles_paused(entity, true)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final meshParticles = engine.world.get<SceneMeshParticle3d>(entity);
    expect(meshParticles.particle.maxParticles, 96);
    expect(meshParticles.particle.rate, 18);
    expect(meshParticles.particle.modules, ['turbulence', 'rotation', 'drag']);
    expect(
      meshParticles.particle.lifetimeDistribution.kind,
      SceneParticleFloatKind3d.uniform,
    );
    expect(meshParticles.particle.lifetimeDistribution.min, 1.5);
    expect(meshParticles.particle.startSpeed.max, 5);
    expect(meshParticles.particle.startSize.curve?.keyframes, hasLength(2));
    expect(meshParticles.particle.gravity, Vector3(0, -4, 0));
    expect(meshParticles.particle.looping, isFalse);
    expect(meshParticles.particle.seed, 42);
    expect(meshParticles.particle.bursts.single.count, 12);
    expect(meshParticles.particle.acceleration, Vector3(1, 2, 3));
    expect(meshParticles.particle.colorOverLife, hasLength(2));
    expect(meshParticles.particle.flipbookFrames, 16);
    expect(meshParticles.particle.turbulenceScroll, Vector3(0, 1, 0));
    expect(meshParticles.geometries, [
      ScenePrimitive.icosphere,
      ScenePrimitive.box,
      ScenePrimitive.wedge,
    ]);
    expect(meshParticles.facing, SceneMeshParticleFacing.velocityAligned);
    expect(meshParticles.paused, isTrue);
    expect(engine.world.has<SceneParticle3d>(entity), isFalse);
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.meshParticle?.particle.lifetime, 2.5);
    expect(extracted.meshParticle?.particle.seed, 42);
    expect(extracted.meshParticle?.particle.gravity, Vector3(0, -4, 0));
    expect(
      extracted.meshParticle?.particle.gravity,
      isNot(same(meshParticles.particle.gravity)),
    );
    expect(extracted.meshParticle?.particle.bursts.single.cycles, 3);
    await app.dispose();
  });

  test('Lua authors and updates swept tube paths', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.material(entity, { kind = 'unlit', color = '#33ddff' })
        Scene.swept(entity, {
          kind = 'tube', path_kind = 'catmull_rom',
          radius = 0.25, stations = 32, radial_segments = 8, caps = false,
          points = {
            { x = 0, y = 0, z = 0 }, { x = 1, y = 1, z = 0 },
            { x = 2, y = 0, z = 1 },
          },
        })
        Scene.update_swept_path(entity, {
          { x = 0, y = 0, z = 0 }, { x = 2, y = 2, z = 0 },
          { x = 4, y = 0, z = 2 },
        })
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final swept = engine.world.get<SceneSweptGeometry3d>(entity);
    expect(swept.kind, SceneSweptGeometryKind.tube);
    expect(swept.pathKind, ScenePathKind.catmullRom);
    expect(swept.radius, .25);
    expect(swept.radialSegments, 8);
    expect(swept.caps, isFalse);
    expect(swept.points[1], Vector3(2, 2, 0));
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.sweptGeometry?.points[2], Vector3(4, 0, 2));
    swept.points[2].setValues(99, 99, 99);
    expect(extracted.sweptGeometry?.points[2], Vector3(4, 0, 2));
    await app.dispose();
  });

  test('swept geometry validates Bezier paths and extrusion profiles', () {
    expect(
      () => SceneSweptGeometry3d(
        kind: SceneSweptGeometryKind.ribbon,
        pathKind: ScenePathKind.bezier,
        points: [Vector3.zero(), Vector3.all(1), Vector3(2, 0, 0)],
      ),
      throwsArgumentError,
    );
    expect(
      () => SceneSweptGeometry3d(
        kind: SceneSweptGeometryKind.extrude,
        points: [Vector3.zero(), Vector3.all(1)],
        profile: [Vector2.zero(), Vector2.all(1)],
      ),
      throwsArgumentError,
    );
  });

  test('Lua defines and evaluates reusable Flutter Scene paths', () async {
    final engine = EngineContext();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        local state = Scene.define_path('patrol', {
          kind = 'catmull_rom',
          points = {
            { x = 0, y = 0, z = 0 },
            { x = 2, y = 1, z = 0 },
            { x = 4, y = 0, z = 2 },
          },
        })
        local middle = Scene.path_position('patrol', 0.5)
        local frame = Scene.path_frame('patrol', state.length * 0.5, true)
        local samples = Scene.sample_path('patrol', 5, true)
        local names = Scene.paths()
        assert(state.point_count == 3)
        assert(middle.x > 0)
        assert(frame.tangent.x ~= nil)
        assert(#samples == 5)
        assert(names[1] == 'patrol')
      end
    ''');

    final entity = engine.world.create();
    await lua.ready(entity);
    final registry = engine.resources.get<ScenePathRegistry3d>();
    expect(registry.names, ['patrol']);
    expect(registry.get('patrol').path.length, greaterThan(4));
  });

  test(
    'Lua authors flipbook and velocity-stretched billboard batches',
    () async {
      final engine = EngineContext();
      final app = GameApp(context: engine)
        ..addPlugin(const SceneRenderPlugin());
      final entity = engine.world.create([Transform3(0, 0, 0)]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(entity)
        Scene.mesh(entity, { primitive = 'box' })
        Scene.material(entity, { kind = 'sprite', color = '#ffffff' })
        Scene.billboards(entity, {
          max_instances = 32,
          facing = 'velocity_stretched', velocity_stretch = 0.6,
          flipbook_columns = 4, flipbook_rows = 2, flipbook_blend = true,
          instances = {
            { center = { x = 1, y = 2, z = 3 }, width = 0.5, height = 1,
              frame = 2.5, velocity = { x = 4, y = 0, z = 0 } },
          },
        })
        Scene.update_billboards(entity, {
          { position = { x = 5, y = 6, z = 7 }, frame = 3.25,
            color = { x = 1, y = 0.5, z = 0.2, w = 0.8 } },
        })
      end
    ''');

      await lua.ready(entity);
      app.update(1 / 60);

      final batch = engine.world.get<SceneBillboardBatch3d>(entity);
      expect(batch.facing, SceneBillboardFacing.velocityStretched);
      expect(batch.flipbookColumns, 4);
      expect(batch.flipbookRows, 2);
      expect(batch.flipbookBlend, isTrue);
      expect(batch.velocityStretch, .6);
      expect(batch.instances.single.center, Vector3(5, 6, 7));
      expect(batch.instances.single.frame, 3.25);
      expect(engine.world.has<SceneMesh3d>(entity), isFalse);
      final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
      expect(extracted.billboards?.instances.single.color.w, closeTo(.8, 1e-6));
      batch.instances.single.center.setValues(99, 99, 99);
      expect(extracted.billboards?.instances.single.center, Vector3(5, 6, 7));
      await app.dispose();
    },
  );

  test('Lua authors validated screen-size LOD components', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.material(entity, { kind = 'unlit', color = '#8ad8ff' })
        Scene.lod(entity, {
          width = 2, height = 3, depth = 2,
          lod_bias = 1.2, hysteresis = 0.15, blend_range = 0.1,
          levels = {
            { primitive = 'icosphere', screen_size = 0.4 },
            { primitive = 'sphere', screen_size = 0.12 },
            { primitive = 'box', screen_size = 0.0 },
          },
        })
        Scene.lod_settings(entity, 1.6, 0.2)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final lod = engine.world.get<SceneLod3d>(entity);
    expect(lod.levels, hasLength(3));
    expect(lod.levels.first.primitive, ScenePrimitive.icosphere);
    expect(lod.levels.last.screenSize, 0);
    expect(lod.lodBias, 1.6);
    expect(lod.hysteresis, .15);
    expect(lod.blendRange, .2);
    expect(engine.world.has<SceneMesh3d>(entity), isFalse);
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.lod?.levels[1].primitive, ScenePrimitive.sphere);
    await app.dispose();
  });

  test('LOD rejects non-descending screen-size thresholds', () {
    expect(
      () => SceneLod3d(
        levels: const [
          SceneLodLevel3d(primitive: ScenePrimitive.sphere, screenSize: .2),
          SceneLodLevel3d(primitive: ScenePrimitive.box, screenSize: .2),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('Lua authors and updates GPU-instanced mesh batches', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.material(entity, {
          kind = 'shader', asset = 'instance_fx',
          shader_entry = 'InstanceFragment',
          vertex_shader_entry = 'InstanceVertex',
          depth_vertex_shader_entry = 'InstanceDepthVertex',
          is_opaque = false, double_sided = true, depth_bias = 0.025,
          culling_mode = 'front_face', winding_order = 'counter_clockwise',
          instance_attributes = {
            { name = 'wind_phase', type = 'float' },
            { name = 'damage_tint', type = 'vec3' },
          },
        })
        Scene.instances(entity, {
          primitive = 'box', width = 0.5, height = 2, depth = 0.5,
          cull_instances = true,
          instances = {
            { position = { x = 1, y = 0, z = 2 },
              scale = { x = 1, y = 2, z = 1 },
              color = { x = 1, y = 0, z = 0, w = 1 } },
            { position = { x = 3, y = 0, z = 4 } },
          },
        })
        Scene.update_instances(entity, {
            { position = { x = 5, y = 1, z = 6 },
            color = { x = 0, y = 1, z = 0, w = 1 },
            attributes = {
              wind_phase = 0.75,
              damage_tint = { 1, 0.25, 0 },
            } },
        })
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final batch = engine.world.get<SceneInstancedMesh3d>(entity);
    expect(batch.mesh.primitive, ScenePrimitive.box);
    expect(batch.mesh.height, 2);
    expect(batch.cullInstances, isTrue);
    expect(batch.instances, hasLength(1));
    expect(batch.instances.single.transform.getTranslation(), Vector3(5, 1, 6));
    expect(batch.instances.single.color, Vector4(0, 1, 0, 1));
    expect(batch.instances.single.attributes['wind_phase'], [.75]);
    expect(batch.instances.single.attributes['damage_tint'], [1, .25, 0]);
    final material = engine.world.get<SceneMaterial3d>(entity);
    expect(material.vertexShaderEntry, 'InstanceVertex');
    expect(material.depthVertexShaderEntry, 'InstanceDepthVertex');
    expect(material.isOpaque, isFalse);
    expect(material.doubleSided, isTrue);
    expect(material.depthBias, .025);
    expect(material.cullingMode, SceneCullMode3d.frontFace);
    expect(material.windingOrder, SceneWindingOrder3d.counterClockwise);
    expect(material.instanceAttributes, hasLength(2));
    expect(
      material.instanceAttributes.last.type,
      SceneShaderInstanceAttributeType3d.vec3,
    );
    expect(batch.revision, greaterThan(1));
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.material?.cullingMode, SceneCullMode3d.frontFace);
    expect(
      extracted.material?.windingOrder,
      SceneWindingOrder3d.counterClockwise,
    );
    expect(extracted.instancedMesh?.instances, hasLength(1));
    batch.instances.single.transform.setTranslationRaw(99, 99, 99);
    batch.instances.single.attributes['wind_phase']![0] = 99;
    expect(
      extracted.instancedMesh?.instances.single.transform.getTranslation(),
      Vector3(5, 1, 6),
    );
    expect(extracted.instancedMesh?.instances.single.attributes['wind_phase'], [
      .75,
    ]);
    await app.dispose();
  });

  test('shader instance schemas reject ambiguous portable data', () {
    expect(
      () => SceneMaterial3d(
        kind: SceneMaterialKind.shader,
        shaderEntry: 'Fragment',
        instanceAttributes: const [
          SceneShaderInstanceAttribute3d(
            name: 'phase',
            type: SceneShaderInstanceAttributeType3d.float,
          ),
        ],
      ),
      throwsArgumentError,
    );
    expect(
      () => SceneInstance3d(
        Matrix4.identity(),
        attributes: const {
          'oversized': [1, 2, 3, 4, 5],
        },
      ),
      throwsArgumentError,
    );
  });

  test('Lua authors and controls renderer-owned ribbon trails', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.trail(entity, {
          width = 0.4, lifetime = 1.5,
          min_vertex_distance = 0.1, max_points = 96,
        })
        Scene.trail_emitting(entity, false)
        Scene.clear_trail(entity)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final trail = engine.world.get<SceneTrail3d>(entity);
    expect(trail.width, .4);
    expect(trail.lifetime, 1.5);
    expect(trail.maxPoints, 96);
    expect(trail.emitting, isFalse);
    expect(trail.clearRevision, 1);
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.trail?.maxPoints, 96);
    expect(extracted.trail?.clearRevision, 1);
    await app.dispose();
  });

  test('Lua authors advanced Flutter Scene lighting volumes', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final entity = engine.world.create([Transform3(1, 2, 3)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.environment_volume(entity, {
          shape = 'sphere', radius = 7, blend_distance = 2, priority = 4,
          settings = { fog = true, bloom = true, bloom_intensity = 0.8 },
        })
        Scene.reflection_probe(entity, {
          extents = { x = 3, y = 4, z = 5 }, face_resolution = 256,
          capture_on_activate = false,
        })
        Scene.request_reflection_capture(entity)
        Scene.planar_reflector(entity, {
          resolution_scale = 0.75, reflection_group_id = 6,
          local_normal = { x = 0, y = 1, z = 0 },
        })
        Scene.irradiance_volume(entity, {
          extents = { x = 8, y = 4, z = 8 },
          resolution = { x = 12, y = 6, z = 12 },
          intensity = 1.4, hysteresis = 0.9,
          bake_source = 'moonfall.night',
        })
        Scene.invalidate_irradiance(entity)

        local sh = {
          { x = 0.8862269, y = 1.7724539, z = 2.6586808 },
          { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 },
        }
        local evaluated = Scene.evaluate_diffuse_sh(sh, { x = 0, y = 1, z = 0 })
        local summary = Scene.describe_diffuse_sh(sh, 64)
        entity_set_property(entity, 'sh_red', evaluated.x)
        entity_set_property(entity, 'sh_deviation', summary.constant_deviation)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final environment = engine.world.get<SceneEnvironmentVolume3d>(entity);
    expect(environment.shape, SceneVolumeShape.sphere);
    expect(environment.radius, 7);
    expect(environment.settings.fog, isTrue);
    expect(environment.settings.bloomIntensity, .8);
    final reflection = engine.world.get<SceneReflectionProbe3d>(entity);
    expect(reflection.extents.z, 5);
    expect(reflection.faceResolution, 256);
    expect(reflection.captureRevision, 1);
    expect(
      engine.world.get<ScenePlanarReflector3d>(entity).reflectionGroupId,
      6,
    );
    final irradiance = engine.world.get<SceneIrradianceVolume3d>(entity);
    expect(irradiance.resolution.x, 12);
    expect(irradiance.bakeSource, 'moonfall.night');
    expect(irradiance.invalidationRevision, 1);
    final properties = engine.world.get<ScriptProperties>(entity).values;
    expect(properties['sh_red'] as double, closeTo(.25, 1e-5));
    expect(properties['sh_deviation'] as double, closeTo(0, 1e-5));
    final extracted = SceneRenderPlugin.sceneOf(app).entities.single;
    expect(extracted.environmentVolume?.radius, 7);
    expect(extracted.reflectionProbe?.captureRevision, 1);
    expect(extracted.irradianceVolume?.invalidationRevision, 1);
    expect(extracted.irradianceVolume?.bakeSource, 'moonfall.night');
    await app.dispose();
  });

  test('Lua authors spatial audio sources, listeners, and buses', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const AudioPlugin());
    final entity = engine.world.create([Transform3(1, 2, 3)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Audio.source(entity, {
          asset = 'assets/audio/moon_gate.ogg',
          autoplay = true, looping = true, volume = 0.7, pitch = 1.1,
          positional = true, bus = 'ambience',
          min_distance = 2, max_distance = 80,
          rolloff = 'exponential', doppler_factor = 0.5,
        })
        Audio.listener(entity)
        Audio.play(entity)
        Audio.bus_volume('ambience', 0.4)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);

    final source = engine.world.get<AudioSource3d>(entity);
    expect(source.asset, 'assets/audio/moon_gate.ogg');
    expect(source.playback, AudioPlayback.playing);
    expect(source.rolloff, AudioRolloff3d.exponential);
    expect(source.dopplerFactor, .5);
    expect(engine.world.has<AudioListener3d>(entity), isTrue);
    expect(engine.resources.get<AudioBusSettings>().volumes['ambience'], .4);
    expect(
      SceneRenderPlugin.sceneOf(app).entities.single.audioSource?.asset,
      source.asset,
    );
    await app.dispose();
  });

  test(
    'Lua data prefabs author reflected spatial audio and mixer data',
    () async {
      final engine = EngineContext();
      final app = GameApp(context: engine)..addPlugin(const AudioPlugin());
      final root = engine.world.create([ScriptProperties()]);
      final tree = SceneTree()..register('/root', root);
      final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
      await lua.load('''
      Prefab.define('singing_orb', {
        components = {
          audio_source = {
            asset = 'assets/audio/orb.ogg', playback = 'playing',
            looping = true, volume = 0.55, pitch = 1.2,
            bus = 'magic', min_distance = 2, max_distance = 70,
            rolloff = 'linear', doppler_factor = 0.25,
          },
          audio_listener = {},
        },
      })

      function ready(root)
        Prefab.instantiate('singing_orb', '/root/orb', 1, 2, 3)
        Resource.insert('audio_bus_settings', {
          master_volume = 0.8,
          volumes = { magic = 0.35, ambience = 0.6 },
        })
      end
    ''');

      await lua.ready(root);
      final orb = tree.getNode('/root/orb')!;
      final source = engine.world.get<AudioSource3d>(orb);
      expect(source.asset, 'assets/audio/orb.ogg');
      expect(source.playback, AudioPlayback.playing);
      expect(source.rolloff, AudioRolloff3d.linear);
      expect(source.dopplerFactor, .25);
      expect(engine.world.has<AudioListener3d>(orb), isTrue);
      final buses = engine.resources.get<AudioBusSettings>();
      expect(buses.masterVolume, .8);
      expect(buses.volumes, {'magic': .35, 'ambience': .6});
      app.update(0);
      expect(
        SceneRenderPlugin.sceneOf(app).entities
            .singleWhere((item) => item.entity == orb)
            .audioSource
            ?.bus,
        'magic',
      );
      await app.dispose();
    },
  );

  test('Lua awaits typed text assets through AssetServer', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)
      ..addPlugin(
        AssetPlugin(
          source: MemoryAssetSource({
            'dialogue.txt': utf8.encode('The moon gate remembers.'),
          }),
        ),
      );
    final entity = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        local handle = Assets.load_text('dialogue.txt')
        local text = Assets.text(handle)
        local recursive_text = Assets.text_recursive(handle)
        entity_set_property(entity, 'dialogue', text)
        entity_set_property(entity, 'recursive_dialogue', recursive_text)
        entity_set_property(entity, 'asset_state', Assets.state(handle))
        entity_set_property(entity, 'asset_recursive_state', Assets.recursive_state(handle))
        local loaded = Assets.events()
        entity_set_property(entity, 'asset_loaded_events', #loaded)
        entity_set_property(entity, 'asset_loaded_kind', loaded[1].kind)
        entity_set_property(entity, 'asset_dependency_count', #Assets.dependencies(handle))
        entity_set_property(entity, 'asset_dependent_count', #Assets.dependents(handle))
        local group = Assets.group({handle})
        Assets.group_add(group, handle)
        entity_set_property(entity, 'asset_group_waited', Assets.group_wait(group))
        local progress = Assets.group_progress(group)
        entity_set_property(entity, 'asset_group_state', progress.state)
        entity_set_property(entity, 'asset_group_total', progress.total)
        entity_set_property(entity, 'asset_group_fraction', progress.fraction)
        Assets.group_release(group)
        local scope = Assets.scope('dialogue')
        Assets.retain(scope, handle)
        local collection = Assets.collect_unused()
        entity_set_property(entity, 'asset_retained_count', collection.retained)
        entity_set_property(entity, 'asset_collected_count', #collection.removed)
        entity_set_property(entity, 'asset_scope_members', #Assets.scope_members(scope))
        entity_set_property(entity, 'asset_unretained', Assets.unretain(scope, handle))
        Assets.retain(scope, handle)
        Assets.scope_release(scope)
        Assets.remove(handle)
        local removed = Assets.events()
        entity_set_property(entity, 'asset_removed_events', #removed)
        entity_set_property(entity, 'asset_removed_kind', removed[1].kind)
        entity_set_property(entity, 'asset_removed_state', Assets.state(handle))
      end
    ''');

    await lua.ready(entity);

    final properties = engine.world.get<ScriptProperties>(entity).values;
    expect(properties['dialogue'], 'The moon gate remembers.');
    expect(properties['recursive_dialogue'], 'The moon gate remembers.');
    expect(properties['asset_state'], 'loaded');
    expect(properties['asset_recursive_state'], 'loaded');
    expect(properties['asset_loaded_events'], 1);
    expect(properties['asset_loaded_kind'], 'loaded');
    expect(properties['asset_dependency_count'], 0);
    expect(properties['asset_dependent_count'], 0);
    expect(properties['asset_group_waited'], isTrue);
    expect(properties['asset_group_state'], 'loaded');
    expect(properties['asset_group_total'], 1);
    expect(properties['asset_group_fraction'], 1);
    expect(properties['asset_retained_count'], 1);
    expect(properties['asset_collected_count'], 0);
    expect(properties['asset_scope_members'], 1);
    expect(properties['asset_unretained'], isTrue);
    expect(properties['asset_removed_events'], 1);
    expect(properties['asset_removed_kind'], 'removed');
    expect(properties['asset_removed_state'], 'not_loaded');
    await app.dispose();
  });

  test('Lua behavior exit releases VM-owned asset scopes', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)
      ..addPlugin(
        AssetPlugin(
          source: MemoryAssetSource({
            'scene.txt': utf8.encode('retained scene'),
          }),
        ),
      );
    final entity = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        local handle = Assets.load_text('scene.txt')
        Assets.text(handle)
        local scope = Assets.scope('scene-owner')
        Assets.retain(scope, handle)
      end
    ''');
    await lua.ready(entity);

    final assets = engine.resources.get<AssetServer>();
    expect((await assets.collectUnused()).retained, 1);
    await lua.exit(entity);
    final collection = await assets.collectUnused();
    expect(collection.removed.map((asset) => asset.path), ['scene.txt']);
    await app.dispose();
  });

  test('Lua loads and repeatedly instantiates typed scene assets', () async {
    final archiveJson = jsonEncode({
      'format': SceneArchive.format,
      'version': SceneArchive.version,
      'entities': [
        {
          'id': 1,
          'path': '/root/flower',
          'transform': {'x': 3, 'y': 4, 'z': 5},
        },
      ],
    });
    final engine = EngineContext();
    final app = GameApp(context: engine)
      ..addPlugin(
        AssetPlugin(
          source: MemoryAssetSource({
            'garden.scene.json': utf8.encode(archiveJson),
          }),
        ),
      )
      ..addPlugin(const SceneArchiveAssetPlugin());
    final tree = SceneTree();
    final director = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      function ready(entity)
        local scene = SceneArchive.load('garden.scene.json')
        local preload = Assets.group({scene})
        Assets.group_wait(preload)
        local scope = Assets.scope('garden-instance')
        Assets.retain(scope, scene)
        local data = SceneArchive.data(scene)
        local first = SceneArchive.instantiate(scene, {
          path_prefix = '/root/instances/one',
        })
        local inspected = SceneArchive.instance(first.id)
        entity_set_property(entity, 'first_scene_entity', first.entities[1])
        entity_set_property(entity, 'scene_instance_size', #inspected.entities)
        entity_set_property(entity, 'scene_despawned', SceneArchive.despawn(first.id))
        local created = SceneArchive.instantiate(scene, {
          path_prefix = '/root/instances/two',
        })
        entity_set_property(entity, 'scene_state', SceneArchive.state(scene))
        entity_set_property(entity, 'scene_records', #data.entities)
        entity_set_property(entity, 'scene_entity', created.entities[1])
        entity_set_property(
          entity,
          'scene_group_state',
          Assets.group_progress(preload).state
        )
        Assets.group_release(preload)
        Assets.scope_release(scope)
      end
    ''');

    await lua.ready(director);

    final properties = engine.world.get<ScriptProperties>(director).values;
    final firstSpawned = Entity(properties['first_scene_entity']! as int);
    final spawned = Entity(properties['scene_entity']! as int);
    expect(properties['scene_state'], 'loaded');
    expect(properties['scene_records'], 1);
    expect(properties['scene_group_state'], 'loaded');
    expect(properties['scene_instance_size'], 1);
    expect(properties['scene_despawned'], isTrue);
    expect(engine.world.isAlive(firstSpawned), isFalse);
    expect(tree.getNode('/root/instances/one/flower'), isNull);
    expect(tree.getNode('/root/instances/two/flower'), spawned);
    expect(engine.world.get<Transform3>(spawned).z, 5);
    await app.dispose();
  });

  test('Lua authors and queries an ECS physics scene', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(PhysicsPlugin());
    final entity = engine.world.create([
      Transform3(0, 0, 3),
      ScriptProperties(),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Physics.body(entity, { kind = 'fixed' })
        Physics.collider(entity, {
          shape = 'box', half_extents = { x = 0.5, y = 0.5, z = 0.5 },
          layer = 4, friction = 0.8,
        })
      end

      function update(entity, delta)
        local hit = Physics.raycast(
          { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 1 },
          { max_distance = 10, layer_mask = 4 }
        )
        entity_set_property(entity, 'physics_hit', hit and hit.entity or 0)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);
    await lua.update(entity, 1 / 60);

    expect(engine.world.has<PhysicsBody3d>(entity), isTrue);
    expect(engine.world.has<PhysicsCollider3d>(entity), isTrue);
    expect(
      engine.world.get<ScriptProperties>(entity).values['physics_hit'],
      entity.id,
    );
    await app.dispose();
  });

  test('Lua authors advanced portable physics components', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(PhysicsPlugin());
    final entity = engine.world.create([
      Transform3(0, 0, 3),
      ScriptProperties(),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Physics.body(entity, { kind = 'kinematic' })
        Physics.collider(entity, { shape = 'capsule', radius = 0.4 })
        Physics.joint(entity, {
          kind = 'generic',
          axes = {
            linear_x = { motion = 'locked' },
            angular_y = {
              motion = 'limited', lower = -0.5, upper = 0.5,
              motor = { target_velocity = 2, max_force = 8, model = 'force' }
            }
          }
        })
        Physics.character(entity, { autostep = true, snap_to_ground = 0.2 })
        Physics.move_character(entity, { x = 1, y = 0, z = 0 })
      end

      function update(entity, delta)
        local hit = Physics.shape_cast(
          { shape = 'sphere', radius = 0.25 },
          { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 1 }, 10
        )
        entity_set_property(entity, 'shape_hit', hit and hit.entity or 0)
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);
    await lua.update(entity, 1 / 60);

    expect(engine.world.has<PhysicsJoint3d>(entity), isTrue);
    final joint = engine.world.get<PhysicsJoint3d>(entity);
    expect(joint.kind, PhysicsJointKind.generic);
    expect(
      joint.axes[PhysicsJointAxis.linearX]?.motion,
      PhysicsJointMotion.locked,
    );
    expect(joint.axes[PhysicsJointAxis.angularY]?.motor?.maxForce, 8);
    final controller = engine.world.get<PhysicsCharacterController3d>(entity);
    // BasicSimulation deliberately leaves authored character requests inert.
    expect(controller.desiredTranslation.x, 1);
    expect(
      engine.world.get<ScriptProperties>(entity).values['shape_hit'],
      entity.id,
    );
    await app.dispose();
  });

  test('Lua authors every portable collider shape and material rule', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(PhysicsPlugin());
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Physics.collider(entity, {
          geometry = {
            shape = 'compound',
            children = {
              { geometry = {
                  shape = 'convex_hull',
                  points = {
                    { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 },
                    { x = 0, y = 1, z = 0 }, { x = 0, y = 0, z = 1 },
                  },
                }, offset = { x = 1, y = 0, z = 0 } },
              { geometry = {
                  shape = 'triangle_mesh',
                  vertices = { 0, 0, 0, 1, 0, 0, 0, 1, 0 },
                  indices = { 0, 1, 2 },
                } },
              { geometry = {
                  shape = 'height_field', width = 2, depth = 2,
                  heights = { 0, 1, 2, 3 },
                  scale = { x = 2, y = 0.5, z = 3 },
                } },
              { geometry = {
                  shape = 'compound', children = {
                    { geometry = {
                        shape = 'cylinder', radius = 0.25, half_height = 1,
                      } },
                  },
                } },
            },
          },
          offset = { x = 2, y = 3, z = 4 },
          rotation = { x = 0, y = 0.5, z = 0 },
          friction = 0.7, restitution = 0.2, density = 4,
          friction_combine = 'multiply', restitution_combine = 'max',
        })
      end
    ''');

    await lua.ready(entity);
    app.update(1 / 60);
    final collider = engine.world.get<PhysicsCollider3d>(entity);
    final compound = collider.shape as scene_physics.CompoundShape;
    expect(compound.children, hasLength(4));
    expect(compound.children[0].shape, isA<scene_physics.ConvexHullShape>());
    expect(compound.children[1].shape, isA<scene_physics.TriMeshShape>());
    final heights =
        compound.children[2].shape as scene_physics.HeightFieldShape;
    expect(heights.heights, [0, 1, 2, 3]);
    expect(heights.scale, Vector3(2, .5, 3));
    expect(compound.children[3].shape, isA<scene_physics.CompoundShape>());
    expect(collider.localPose.getTranslation(), Vector3(2, 3, 4));
    expect(
      collider.material.frictionCombine,
      scene_physics.CombineRule.multiply,
    );
    expect(collider.material.restitutionCombine, scene_physics.CombineRule.max);
    await app.dispose();
  });

  test('Lua rejects malformed complex collider buffers', () async {
    final engine = EngineContext();
    final entity = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Physics.collider(entity, {
          geometry = {
            shape = 'triangle_mesh',
            vertices = { 0, 0, 0, 1, 0, 0, 0, 1, 0 },
            indices = { 0, 1, 9 },
          },
        })
      end
    ''');

    await expectLater(lua.ready(entity), throwsRangeError);
  });

  test('Lua authors and drives a portable fly camera', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)
      ..addPlugin(const SceneCameraControllerPlugin());
    final camera = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.camera(entity, { active = true })
        Node.add_component(entity, 'camera_controller', {
          kind = 'fly', move_speed = 5, move_vertical = false
        })
        Node.add_component(entity, 'camera_action_map', {
          move_right = 'camera_test_right', look_horizontal = 'camera_test_look'
        })
        Input.bind('camera_test_right', 'KeyD')
        Input.bind_axis('camera_test_look', 'GamepadRightX')
        Camera.look(entity, 0.25, 0)
        Camera.move(entity, { x = 0, y = 0, z = 1 })
      end
    ''');

    await lua.ready(camera);
    engine.resources.get<ButtonInput<String>>().press('KeyD');
    engine.resources.get<AxisInput<String>>().set('GamepadRightX', .5);
    app.update(.1);

    final controller = engine.world.get<SceneCameraController3d>(camera);
    expect(controller.yaw, greaterThan(.25));
    expect(engine.world.has<SceneCameraActionMap3d>(camera), isTrue);
    expect(
      engine.world.get<LocalTransform>(camera).translation.length,
      greaterThan(0),
    );
    await app.dispose();
  });

  test('Lua data prefabs create reflected render components', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('lua_orb', {
        components = {
          scene_mesh = {
            primitive = 'icosphere', material = 'orb',
            width = 0.6, height = 0.6, depth = 0.6,
          },
          scene_material = {
            kind = 'physically_based', color = '#ff78cf',
            emissive = 1.25, roughness = 0.2,
          },
          scene_light = {
            kind = 'point', color = '#7cf6dc', intensity = 3,
          },
          scene_render_policy = {
            frustum_culled = false, light_channel_mask = 3,
          },
          scene_highlight = { color = { 1, 0.25, 0.7, 1 } },
          scene_render_view = {
            target = 'lua-orb-preview', target_width = 256,
            target_height = 128, update_policy = 'manual',
            culling_planes = {
              { normal = { x = 0, y = 1, z = 0 }, constant = -1 },
            },
          },
          scene_semantics = {
            label = 'Lua orb', hint = 'Activate the singing orb',
            button = true, text_direction = 'ltr',
            actions = { 'tap', 'long_press', 'focus_gained' },
            bounds_min = { x = -0.3, y = -0.3, z = -0.3 },
            bounds_max = { x = 0.3, y = 0.3, z = 0.3 },
          },
          scene_widget_surface = {
            slot = 'orb-status', width = 480, height = 270,
            pixel_ratio = 2, world_height = 1.2,
            update = 'interval', interval_seconds = 0.25,
            input = 'manual', occlusion_hiding = true,
          },
        },
      })

      function ready(root)
        local orb = Prefab.instantiate('lua_orb', '/root/orb', 2, 1, -3)
        entity_set_property(root, 'orb', orb)
      end
    ''');

    await lua.ready(root);
    engine.world.flush();
    final orb = tree.getNode('/root/orb')!;
    expect(
      engine.world.get<SceneMesh3d>(orb).primitive,
      ScenePrimitive.icosphere,
    );
    expect(engine.world.get<SceneMaterial3d>(orb).emissive, 1.25);
    expect(engine.world.get<SceneLight3d>(orb).intensity, 3);
    expect(engine.world.get<SceneRenderPolicy3d>(orb).lightChannelMask, 3);
    expect(engine.world.get<SceneHighlight3d>(orb).color, [1, .25, .7, 1]);
    expect(engine.world.get<SceneRenderView3d>(orb).target, 'lua-orb-preview');
    final semantics = engine.world.get<SceneSemantics3d>(orb);
    expect(semantics.label, 'Lua orb');
    expect(semantics.textDirection, SceneTextDirection.leftToRight);
    expect(semantics.actions, contains(SceneSemanticAction.longPress));
    expect(semantics.boundsMax, Vector3(.3, .3, .3));
    final surface = engine.world.get<SceneWidgetSurface3d>(orb);
    expect(surface.slot, 'orb-status');
    expect(surface.updatePolicy, SceneWidgetUpdatePolicy.interval);
    expect(surface.updateInterval, const Duration(milliseconds: 250));
    expect(surface.input, SceneWidgetInput.manual);
    app.update(0);
    expect(
      SceneRenderPlugin.sceneOf(app).entities
          .singleWhere((item) => item.entity == orb)
          .mesh,
      isNotNull,
    );
    await app.dispose();
  });

  test('Lua data prefabs create reflected line and splat geometry', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('geometry_lab', {
        components = {
          scene_splat = {
            asset = 'assets/scans/garden.splat', opacity = 0.75,
            splat_scale = 1.3, tint = { 0.8, 0.9, 1, 0.95 },
            sh_degree = 3, crop_mode = 'exclude',
            crop = {
              position = { x = 1, y = 2, z = 3 },
              rotation = { x = 0, y = 0.2, z = 0 },
              scale = { x = 2, y = 1, z = 2 },
            },
          },
          scene_line_segments = {
            width = 0.04, normal_offset = 0.01,
            segments = {
              {
                start = { x = 0, y = 0, z = 0 },
                ['end'] = { x = 1, y = 1, z = 0 },
                start_normal = { x = 0, y = 1, z = 0 },
              },
            },
          },
          scene_polyline = {
            points = {
              { x = 0, y = 0, z = 0 },
              { x = 1, y = 2, z = 0 },
              { x = 3, y = 1, z = 1 },
            },
            width = 0.1, width_mode = 'world_units', cap = 'round',
            dash_length = 0.5, gap_length = 0.2, dash_cap = 'round',
            vertex_widths = { 0.1, 0.2, 0.3 },
            vertex_colors = {
              { 1, 0, 0, 1 }, { 0, 1, 0, 0.8 }, { 0, 0, 1, 0.6 },
            },
            draw_start = 0.1, draw_end = 0.9,
          },
        },
      })

      function ready(root)
        Prefab.instantiate('geometry_lab', '/root/geometry', 0, 1, -2)
      end
    ''');

    await lua.ready(root);
    final entity = tree.getNode('/root/geometry')!;
    expect(engine.world.get<SceneSplat3d>(entity).shDegree, 3);
    expect(engine.world.get<SceneSplat3d>(entity).cropTransform, isNotNull);
    expect(
      engine.world.get<SceneLineSegments3d>(entity).segments,
      hasLength(1),
    );
    final polyline = engine.world.get<ScenePolyline3d>(entity);
    expect(polyline.widthMode, ScenePolylineWidthMode.worldUnits);
    expect(polyline.vertexWidths, [.1, .2, .3]);
    expect(polyline.vertexColors?[1], Vector4(0, 1, 0, .8));
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == entity);
    expect(extracted.splat?.asset, 'assets/scans/garden.splat');
    expect(extracted.lineSegments?.segments, hasLength(1));
    expect(extracted.polyline?.drawEnd, .9);
    await app.dispose();
  });

  test('Lua data prefabs create reflected lighting probes', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('reflection_lab', {
        components = {
          scene_reflection_probe = {
            extents = { x = 4, y = 3, z = 2 }, blend_distance = 0.5,
            priority = 20, weight = 0.75, face_resolution = 256,
            capture_on_activate = false, capture_revision = 2,
          },
          scene_planar_reflector = {
            resolution_scale = 0.6, layer_mask = 15,
            reflection_group_id = 7, clip_bias = 0.002,
            local_normal = { x = 0, y = 0, z = 1 },
          },
          scene_irradiance_volume = {
            extents = { x = 8, y = 4, z = 6 },
            resolution = { x = 18, y = 9, z = 12 },
            priority = 3, intensity = 1.25, hysteresis = 0.9,
            visibility = 0.8, bake_source = 'garden.dusk',
            invalidation_revision = 4,
          },
        },
      })

      function ready(root)
        Prefab.instantiate('reflection_lab', '/root/probes', 0, 2, -4)
      end
    ''');

    await lua.ready(root);
    final entity = tree.getNode('/root/probes')!;
    final probe = engine.world.get<SceneReflectionProbe3d>(entity);
    expect(probe.faceResolution, 256);
    expect(probe.captureRevision, 2);
    final reflector = engine.world.get<ScenePlanarReflector3d>(entity);
    expect(reflector.reflectionGroupId, 7);
    expect(reflector.localNormal, Vector3(0, 0, 1));
    final irradiance = engine.world.get<SceneIrradianceVolume3d>(entity);
    expect(irradiance.bakeSource, 'garden.dusk');
    expect(irradiance.invalidationRevision, 4);
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == entity);
    expect(extracted.reflectionProbe?.weight, .75);
    expect(extracted.planarReflector?.layerMask, 15);
    expect(extracted.irradianceVolume?.intensity, 1.25);
    await app.dispose();
  });

  test('Lua data prefabs create reflected LOD and swept geometry', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('lod_orb', {
        components = {
          scene_lod = {
            levels = {
              { primitive = 'icosphere', screen_size = 0.5 },
              { primitive = 'sphere', screen_size = 0.2 },
              { primitive = 'box', screen_size = 0.05 },
            },
            width = 2, height = 3, depth = 4,
            lod_bias = 1.25, hysteresis = 0.08, blend_range = 0.04,
          },
        },
      })
      Prefab.define('swept_gate', {
        components = {
          scene_swept_geometry = {
            kind = 'extrude', path_kind = 'bezier',
            points = {
              { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 },
              { x = 1, y = 1, z = 0 }, { x = 2, y = 1, z = 0 },
            },
            profile = {
              { x = -0.2, y = 0 }, { x = 0.2, y = 0 },
              { x = 0, y = 0.4 },
            },
            stations = 24, radial_segments = 8, caps = false,
            alignment = 'path', up = { x = 0, y = 0, z = 1 },
            revision = 6,
          },
        },
      })

      function ready(root)
        Prefab.instantiate('lod_orb', '/root/lod', 0, 0, 0)
        Prefab.instantiate('swept_gate', '/root/gate', 2, 0, 0)
      end
    ''');

    await lua.ready(root);
    final lodEntity = tree.getNode('/root/lod')!;
    final gateEntity = tree.getNode('/root/gate')!;
    final lod = engine.world.get<SceneLod3d>(lodEntity);
    expect(lod.levels, hasLength(3));
    expect(lod.levels.first.primitive, ScenePrimitive.icosphere);
    expect(lod.lodBias, 1.25);
    final swept = engine.world.get<SceneSweptGeometry3d>(gateEntity);
    expect(swept.kind, SceneSweptGeometryKind.extrude);
    expect(swept.pathKind, ScenePathKind.bezier);
    expect(swept.profile, hasLength(3));
    expect(swept.ribbonAlignment, SceneRibbonAlignment.path);
    expect(swept.revision, 6);
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities;
    expect(
      extracted.singleWhere((item) => item.entity == lodEntity).lod,
      isNotNull,
    );
    expect(
      extracted.singleWhere((item) => item.entity == gateEntity).sweptGeometry,
      isNotNull,
    );
    await app.dispose();
  });

  test(
    'Lua data prefabs create reflected trails and geometry batches',
    () async {
      final engine = EngineContext();
      final app = GameApp(context: engine)
        ..addPlugin(const SceneRenderPlugin());
      final root = engine.world.create([ScriptProperties()]);
      final tree = SceneTree()..register('/root', root);
      final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
      await lua.load('''
      Prefab.define('trail_fx', {
        components = {
          scene_trail = {
            width = 0.4, lifetime = 1.5, min_vertex_distance = 0.02,
            max_points = 96, emitting = false, clear_revision = 7,
          },
        },
      })
      Prefab.define('instance_field', {
        components = {
          scene_instanced_mesh = {
            primitive = 'wedge', material = 'crystal', render_layer = 3,
            instances = {
              {
                position = { x = 2, y = 3, z = 4 },
                color = { x = 0.1, y = 0.2, z = 0.3, w = 0.4 },
                attributes = { wind = { 1, 2, 3 } },
              },
            },
            cull_instances = true, sort_transparent_instances = false,
            revision = 11,
          },
        },
      })
      Prefab.define('billboard_swarm', {
        components = {
          scene_billboard_batch = {
            max_instances = 12, facing = 'velocity_stretched',
            world_up = { x = 0, y = 0, z = 1 },
            flipbook_columns = 4, flipbook_rows = 2,
            flipbook_blend = true, velocity_stretch = 1.5,
            instances = {
              {
                center = { x = 5, y = 6, z = 7 }, width = 2, height = 3,
                frame = 3.5, velocity = { x = 1, y = 2, z = 3 },
              },
            },
            revision = 13,
          },
        },
      })
      Prefab.define('render_batches', {
        children = {
          { name = 'trail', prefab = 'trail_fx' },
          { name = 'instances', prefab = 'instance_field' },
          { name = 'billboards', prefab = 'billboard_swarm' },
        },
      })

      function ready(root)
        Prefab.instantiate('render_batches', '/root/batches', 0, 0, 0)
      end
    ''');

      await lua.ready(root);
      final trailEntity = tree.getNode('/root/batches/trail')!;
      final instanceEntity = tree.getNode('/root/batches/instances')!;
      final billboardEntity = tree.getNode('/root/batches/billboards')!;
      expect(engine.world.get<SceneTrail3d>(trailEntity).clearRevision, 7);
      final instances = engine.world.get<SceneInstancedMesh3d>(instanceEntity);
      expect(instances.mesh.primitive, ScenePrimitive.wedge);
      expect(
        instances.instances.single.transform.getTranslation(),
        Vector3(2, 3, 4),
      );
      expect(instances.revision, 11);
      final billboards = engine.world.get<SceneBillboardBatch3d>(
        billboardEntity,
      );
      expect(billboards.facing, SceneBillboardFacing.velocityStretched);
      expect(billboards.instances.single.frame, 3.5);
      expect(billboards.revision, 13);
      app.update(0);
      final extracted = SceneRenderPlugin.sceneOf(app).entities;
      expect(
        extracted.singleWhere((item) => item.entity == trailEntity).trail,
        isNotNull,
      );
      expect(
        extracted
            .singleWhere((item) => item.entity == instanceEntity)
            .instancedMesh,
        isNotNull,
      );
      expect(
        extracted
            .singleWhere((item) => item.entity == billboardEntity)
            .billboards,
        isNotNull,
      );
      await app.dispose();
    },
  );

  test('Lua data prefabs create reflected procedural geometry', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('morphing_flag', {
        components = {
          scene_procedural_mesh = {
            positions = { 0, 0, 0, 1, 0, 0, 0, 1, 0 },
            normals = { 0, 0, 1, 0, 0, 1, 0, 0, 1 },
            tex_coords = { 0, 0, 1, 0, 0, 1 },
            colors = { 1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1 },
            indices = { 0, 1, 2 }, topology = 'triangle_strip',
            dynamic = true, render_layer = 5, raycastable = false,
            attributes = {
              wind = { components = 2, data = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 } },
            },
            morph_targets = {
              {
                name = 'flutter',
                position_deltas = { 0, 0.1, 0, 0, 0.1, 0, 0, 0.1, 0 },
                default_weight = 0.25,
              },
            },
            morph_weights = { 0.75 }, revision = 17,
          },
        },
      })

      function ready(root)
        Prefab.instantiate('morphing_flag', '/root/flag', 0, 0, 0)
      end
    ''');

    await lua.ready(root);
    final entity = tree.getNode('/root/flag')!;
    final mesh = engine.world.get<SceneProceduralMesh3d>(entity);
    expect(mesh.topology, SceneMeshTopology.triangleStrip);
    expect(mesh.dynamic, isTrue);
    expect(mesh.attributes['wind']?.components, 2);
    expect(mesh.morphTargets.single.name, 'flutter');
    expect(mesh.morphWeights, [.75]);
    expect(mesh.revision, 17);
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == entity)
        .proceduralMesh;
    expect(extracted?.attributes['wind']?.data, [.1, .2, .3, .4, .5, .6]);
    expect(extracted?.morphTargets.single.defaultWeight, .25);
    await app.dispose();
  });

  test('Lua data prefabs create reflected particle families', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('magic_dust', {
        components = {
          scene_particle = {
            max_particles = 96, rate = 18, lifetime = 2.5,
            shape = 'cone', color = '#ff8833', size = 0.2,
            modules = { 'turbulence', 'rotation', 'drag' },
            lifetime_distribution = { kind = 'uniform', min = 1.5, max = 3.5 },
            start_speed = { kind = 'uniform', min = 2, max = 5 },
            start_size = { kind = 'curve', scale = 2, keys = {
              { time = 0, value = 0.1 }, { time = 1, value = 0.5 },
            } },
            gravity = { x = 0, y = -4, z = 0 }, looping = false,
            duration = 4, fixed_step = 0.01, max_frame_time = 0.1,
            seed = 42, prewarm = 0.2,
            bursts = { { time = 0.5, count = 12, interval = 1, cycles = 3 } },
            acceleration = { x = 1, y = 2, z = 3 }, drag_coefficient = 0.4,
            size_over_life = { kind = 'uniform', min = 0.5, max = 1 },
            color_over_life = {
              { time = 0, color = '#ffffff' },
              { time = 1, color = '#ff000000' },
            },
            flipbook_frames = 16, flipbook_frames_per_second = 12,
            flipbook_random_start = true,
            turbulence_strength = 2.5, turbulence_frequency = 0.75,
            turbulence_scroll = { x = 0, y = 1, z = 0 }, turbulence_seed = 99,
          },
        },
      })
      Prefab.define('magic_shards', {
        components = {
          scene_mesh_particle = {
            max_particles = 32, rate = 4,
            geometries = { 'icosphere', 'box', 'wedge' },
            facing = 'velocity_aligned', paused = true,
          },
        },
      })

      function ready(root)
        Prefab.instantiate('magic_dust', '/root/dust', 0, 0, 0)
        Prefab.instantiate('magic_shards', '/root/shards', 0, 0, 0)
      end
    ''');

    await lua.ready(root);
    final dustEntity = tree.getNode('/root/dust')!;
    final shardEntity = tree.getNode('/root/shards')!;
    final dust = engine.world.get<SceneParticle3d>(dustEntity);
    expect(dust.lifetimeDistribution.min, 1.5);
    expect(dust.startSize.curve?.keyframes, hasLength(2));
    expect(dust.bursts.single.cycles, 3);
    expect(dust.flipbookFrames, 16);
    final shards = engine.world.get<SceneMeshParticle3d>(shardEntity);
    expect(shards.geometries, [
      ScenePrimitive.icosphere,
      ScenePrimitive.box,
      ScenePrimitive.wedge,
    ]);
    expect(shards.facing, SceneMeshParticleFacing.velocityAligned);
    expect(shards.paused, isTrue);
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities;
    expect(
      extracted.singleWhere((item) => item.entity == dustEntity).particle,
      isNotNull,
    );
    expect(
      extracted.singleWhere((item) => item.entity == shardEntity).meshParticle,
      isNotNull,
    );
    await app.dispose();
  });

  test('Lua data prefabs create reflected scene assets', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('streamed_forest', {
        components = {
          scene_asset = {
            path = 'assets/levels/forest.fscene', kind = 'fscene',
            package = 'adventure_pack', apply_stage = true,
            lazy_subtrees = { 'north_chunk', 'boss_room' },
            stream_all_lazy_subtrees = false,
            source = 'assets/models/forest.glb', subtree = 'village',
            material_variant = 'moonlit', animation = 'idle',
            auto_play = false, render_layer = 6, raycastable = false,
            animations = {
              {
                name = 'walk', playing = false, loop = false,
                weight = 0.7, speed = 1.5, time = 2.25, seek_revision = 4,
              },
            },
            authored_animations = {
              {
                name = 'emote', revision = 3, channels = {
                  {
                    node = 'Face', property = 'weights', keys = {
                      { time = 0, value = { 0, 0 } },
                      { time = 0.5, value = { 1, 0.5 } },
                    },
                  },
                },
              },
            },
            node_overrides = {
              ['Hero/Hand.R'] = {
                visible = false, position = { x = 1, y = 2, z = 3 },
                rotation = { 0, 0.382683, 0, 0.92388 },
                scale = { x = 1.2, y = 1.2, z = 1.2 },
                morph_weights = { 0.25, 0.75 },
              },
            },
          },
        },
      })

      function ready(root)
        Prefab.instantiate('streamed_forest', '/root/forest', 0, 0, 0)
      end
    ''');

    await lua.ready(root);
    final entity = tree.getNode('/root/forest')!;
    final asset = engine.world.get<SceneAsset3d>(entity);
    expect(asset.kind, SceneAssetKind3d.fscene);
    expect(asset.lazySubtrees, ['north_chunk', 'boss_room']);
    expect(asset.animations.single.seekRevision, 4);
    expect(asset.authoredAnimations.single.revision, 3);
    expect(asset.authoredAnimations.single.channels.single.values.last, [
      1,
      .5,
    ]);
    expect(asset.nodeOverrides['Hero/Hand.R']?.position, Vector3(1, 2, 3));
    expect(asset.nodeOverrides['Hero/Hand.R']?.morphWeights, [.25, .75]);
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == entity)
        .asset;
    expect(extracted?.materialVariant, 'moonlit');
    expect(extracted?.nodeOverrides['Hero/Hand.R']?.visible, isFalse);
    await app.dispose();
  });

  test('Lua data prefabs create reflected scene environments', () async {
    final engine = EngineContext();
    final app = GameApp(context: engine)..addPlugin(const SceneRenderPlugin());
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('cinematic_environment', {
        components = {
          scene_environment = {
            environment_asset = 'assets/skies/dusk.ktx2',
            environment_asset_kind = 'ktx2', environment_max_width = 2048,
            environment_diffuse_sh_asset = 'assets/skies/dusk.sh.json',
            environment_show_skybox = false,
            fog = true, ambient_occlusion = true,
            global_illumination = true, screen_space_reflections = true,
            god_rays = true, depth_of_field = true,
            auto_exposure = true, temporal_anti_aliasing = true,
            exposure = 1.3, environment_intensity = 1.7,
            tone_mapping = 'agx',
            color_grading = {
              enabled = true, lut_asset = 'assets/luts/dusk.cube',
              lift = { x = 0.1, y = 0.2, z = 0.3 },
              gamma = { x = 0.9, y = 1, z = 1.1 },
              gain = { x = 1.2, y = 1.1, z = 1 },
            },
            bloom_settings = {
              enabled = true, intensity = 0.8,
              threshold = 0.7, scatter = 0.8,
            },
            lens_flare_settings = {
              enabled = true, intensity = 1.4, ghost_count = 6,
            },
            vignette_settings = { enabled = true, intensity = 0.6 },
            chromatic_aberration_settings = {
              enabled = true, intensity = 0.3,
            },
            film_grain_settings = { enabled = true, intensity = 0.2 },
            taa_settings = {
              jitter_sequence_length = 16,
              object_motion = true, skinned_motion = true,
            },
            fog_settings = {
              enabled = true, mode = 'exponential_squared', density = 0.04,
            },
            ambient_occlusion_settings = {
              enabled = true, method = 'ground_truth',
              specular_mode = 'bent_cone', bent_normals = true,
            },
            screen_space_reflections_settings = {
              enabled = true, debug_view = 'confidence',
            },
            global_illumination_settings = {
              enabled = true, volume_mode = 'component',
              injection_resolution = 'quarter',
            },
            god_rays_settings = { enabled = true, step_count = 32 },
            depth_of_field_settings = {
              enabled = true, quality = 'high', blade_count = 7,
            },
            auto_exposure_settings = { enabled = true, reset_revision = 5 },
            sky_settings = {
              kind = 'physical', refresh = 'interval',
              refresh_interval = 0.75, invalidation_revision = 9,
              contact_shadows = true,
            },
          },
        },
      })

      Prefab.define('warm_cavern_volume', {
        components = {
          scene_environment_volume = {
            shape = 'sphere', radius = 12, blend_distance = 3,
            priority = 4, weight = 0.8,
            settings = {
              exposure = 0.7, fog = true,
              fog_settings = {
                enabled = true, mode = 'linear',
                color = { x = 0.8, y = 0.3, z = 0.1 },
                start = 2, ['end'] = 24,
              },
              sky_settings = { kind = 'gradient', horizon_color = '#ff7733' },
            },
          },
        },
      })

      function ready(root)
        Prefab.instantiate(
          'cinematic_environment', '/root/environment', 0, 0, 0
        )
        Prefab.instantiate('warm_cavern_volume', '/root/cavern', 4, 2, 0)
      end
    ''');

    await lua.ready(root);
    final entity = tree.getNode('/root/environment')!;
    final environment = engine.world.get<SceneEnvironment3d>(entity);
    expect(environment.environmentAssetKind, SceneEnvironmentAssetKind.ktx2);
    expect(environment.toneMapping, SceneToneMapping.agx);
    expect(environment.fogSettings.mode, SceneFogMode.exponentialSquared);
    expect(
      environment.ambientOcclusionSettings.method,
      SceneAoMethod.groundTruth,
    );
    expect(
      environment.screenSpaceReflectionsSettings.debugView,
      SceneSsrDebugView.confidence,
    );
    expect(
      environment.globalIlluminationSettings.injectionResolution,
      SceneGiInjectionResolution.quarter,
    );
    expect(environment.depthOfFieldSettings.quality, SceneDofQuality.high);
    expect(environment.autoExposureSettings.resetRevision, 5);
    expect(environment.skySettings.invalidationRevision, 9);
    final volumeEntity = tree.getNode('/root/cavern')!;
    final volume = engine.world.get<SceneEnvironmentVolume3d>(volumeEntity);
    expect(volume.shape, SceneVolumeShape.sphere);
    expect(volume.radius, 12);
    expect(volume.settings.fogSettings.mode, SceneFogMode.linear);
    expect(volume.settings.skySettings.horizonColor, '#ff7733');
    app.update(0);
    final extracted = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == entity)
        .environment;
    expect(extracted?.environmentAsset, 'assets/skies/dusk.ktx2');
    expect(extracted?.skySettings.contactShadows, isTrue);
    final extractedVolume = SceneRenderPlugin.sceneOf(app).entities
        .singleWhere((item) => item.entity == volumeEntity)
        .environmentVolume;
    expect(extractedVolume?.blendDistance, 3);
    expect(extractedVolume?.settings.exposure, .7);
    await app.dispose();
  });

  test('Lua resolves render-geometry picks to ECS entities', () async {
    final engine = EngineContext();
    final entity = engine.world.create([ScriptProperties()]);
    engine.resources.insert(
      ScenePickingRuntime(
        (
          origin,
          direction, {
          maxDistance = double.infinity,
          layerMask = 0xFFFFFFFF,
          includeInvisible = false,
        }) => ScenePickHit3d(
          entity: entity,
          point: Vector3(1, 2, 3),
          normal: Vector3(0, 1, 0),
          distance: 4,
          uv: Vector2(.25, .75),
          barycentrics: Vector3(.2, .3, .5),
          triangleIndex: 7,
          primitiveIndex: 2,
        ),
      ),
    );
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        local hit = Scene.pick(
          { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 1 }
        )
        entity_set_property(entity, 'picked', hit.entity)
        entity_set_property(entity, 'triangle', hit.triangle_index)
        entity_set_property(entity, 'uv_y', hit.uv.y)
      end
    ''');

    await lua.ready(entity);

    final values = engine.world.get<ScriptProperties>(entity).values;
    expect(values['picked'], entity.id);
    expect(values['triangle'], 7);
    expect(values['uv_y'], .75);
  });

  test(
    'Lua drives independent scene pointers and consumes lifecycle events',
    () async {
      final engine = EngineContext();
      final entity = engine.world.create([ScriptProperties()]);
      engine.resources.insert(ScenePointerRuntime(_LuaPointerBackend(entity)));
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(entity)
        Pointer.point(3,
          { x = 0, y = 0, z = 0 },
          { x = 0, y = 0, z = 1 }
        )
        Pointer.press(3)
        Pointer.release(3)
        local events = Pointer.events()
        entity_set_property(entity, 'pointer_events', #events)
        entity_set_property(entity, 'pointer_phase', events[1].phase)
        entity_set_property(entity, 'pointer_hit', events[1].hit.entity)
      end
    ''');

      await lua.ready(entity);

      final values = engine.world.get<ScriptProperties>(entity).values;
      expect(values['pointer_events'], 4);
      expect(values['pointer_phase'], 'hoverEntered');
      expect(values['pointer_hit'], entity.id);
    },
  );

  test(
    'Lua defines components, resources, queries, and scheduled systems',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([
        Transform3(0, 0, 0),
        ScriptProperties(),
        ScriptComponents(),
      ]);
      final actor = engine.world.create([
        Transform3(2, 0, 0),
        ScriptComponents(),
      ]);
      final excluded = engine.world.create([
        Transform3(3, 0, 0),
        ScriptComponents({
          'disabled': {'value': true},
        }),
      ]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      Component.define('velocity', { x = 1, y = 0 }, {
        fields = {
          x = { type = 'number', min = -10, max = 10 },
          y = 'number',
        },
        allow_extra = false,
      })
      Component.define('quest', {}, {
        fields = { id = { type = 'string', required = true } },
        allow_extra = false,
      })
      local velocity_schema = Component.schema('velocity')
      local valid, validation_error = Component.validate('velocity', { x = 20 })
      local missing_required, required_error = Component.validate('quest', {})
      entity_set_property($root, 'schema_type', velocity_schema.fields.x.type)
      entity_set_property($root, 'schema_name', Component.has('velocity') and 'velocity' or '')
      entity_set_property($root, 'invalid_velocity', not valid)
      entity_set_property($root, 'validation_error', validation_error)
      entity_set_property($root, 'missing_required', not missing_required)
      entity_set_property($root, 'required_error', required_error)
      Node.add_component($actor, 'velocity', { x = 3 })
      Node.add_component($excluded, 'velocity', { x = 8 })
      local actor_location = World.location($actor)
      entity_set_property($root, 'actor_archetype', actor_location.archetype)
      entity_set_property($root, 'actor_row', actor_location.row)
      local indexed = World.query_changes({
        with = { 'transform', 'velocity' },
        fetch = { 'transform', 'velocity' },
        without = { 'disabled' },
        changed = 'velocity',
      }, { world_tick = 0 })
      entity_set_property($root, 'indexed_count', #indexed.entities)
      entity_set_property($root, 'indexed_rows', #indexed.rows)
      entity_set_property($root, 'indexed_velocity', indexed.rows[1].components.velocity.x)
      local direct_rows = World.query_rows({
        fetch = { 'velocity' },
        without = { 'disabled' },
      })
      entity_set_property($root, 'direct_rows', #direct_rows)
      local optional_rows = World.query_rows({
        fetch = { 'velocity' },
        fetch_optional = { 'disabled' },
      })
      local disabled_rows = 0
      for _, row in ipairs(optional_rows) do
        if row.components.disabled ~= nil then disabled_rows = disabled_rows + 1 end
      end
      entity_set_property($root, 'optional_rows', #optional_rows)
      entity_set_property($root, 'disabled_rows', disabled_rows)
      local presence_rows = World.query_rows({
        fetch = { 'velocity' },
        has = { 'disabled' },
      })
      local present_rows = 0
      for _, row in ipairs(presence_rows) do
        if row.has.disabled then present_rows = present_rows + 1 end
      end
      entity_set_property($root, 'presence_rows', present_rows)
      local alternative_rows = World.query_rows({
        fetch_optional = { 'transform' },
        any_of = {
          { all = { 'velocity' }, none = { 'disabled' } },
          { all = { 'disabled' } },
        },
      })
      entity_set_property($root, 'alternative_rows', #alternative_rows)
      local cache_before = World.query_cache()
      World.query_rows({
        fetch = { 'velocity' },
        without = { 'disabled' },
      })
      local cache_after = World.query_cache()
      entity_set_property($root, 'query_cache_plans', cache_after.plans)
      entity_set_property(
        $root, 'query_cache_reused',
        cache_after.plans == cache_before.plans and
          cache_after.refreshes == cache_before.refreshes and
          cache_after.archetype_checks == cache_before.archetype_checks
      )
      local unique_disabled = World.query_single({ with = { 'disabled' } })
      local unique_row = World.query_row_single({
        with = { 'disabled' }, fetch = { 'velocity' },
      })
      local absent = World.query_single_or_nil({ with = { 'missing' } })
      local unique_ok, unique_error = pcall(function()
        World.query_single({ with = { 'transform' } })
      end)
      entity_set_property($root, 'unique_disabled', unique_disabled)
      entity_set_property($root, 'unique_velocity', unique_row.components.velocity.x)
      entity_set_property($root, 'unique_absent', absent == nil)
      entity_set_property($root, 'unique_rejected_many', not unique_ok)
      local entity_pairs = World.query_pairs({ with = { 'transform' } })
      local row_pairs = World.query_row_pairs({ fetch = { 'velocity' } })
      local pairs_ok, pairs_error = pcall(function()
        World.query_pairs({ with = { 'transform' } }, 2)
      end)
      entity_set_property($root, 'entity_pair_count', #entity_pairs)
      entity_set_property($root, 'row_pair_count', #row_pairs)
      entity_set_property(
        $root, 'row_pair_velocity_sum',
        row_pairs[1].first.components.velocity.x +
          row_pairs[1].second.components.velocity.x
      )
      entity_set_property($root, 'pair_limit_rejected', not pairs_ok)
      local targeted = World.query_many(
        { $excluded, $actor, $root, $actor },
        { with = { 'velocity' }, without = { 'disabled' } }
      )
      local targeted_rows = World.query_rows_many(
        { $excluded, $actor, $root, $actor },
        { fetch = { 'velocity' }, without = { 'disabled' } }
      )
      entity_set_property($root, 'targeted_count', #targeted)
      entity_set_property($root, 'targeted_first', targeted[1])
      entity_set_property($root, 'targeted_last', targeted[2])
      entity_set_property(
        $root, 'targeted_velocity', targeted_rows[2].components.velocity.x
      )
      Resource.insert('difficulty', { multiplier = 2 })

      App.add_system('move', 'fixed_update', {
        fetch = { 'velocity' },
        write = { 'transform' },
        without = { 'disabled' },
        changed = 'velocity',
      }, function(rows, delta)
        local difficulty = Resource.get('difficulty')
        for _, row in ipairs(rows) do
          local entity = row.entity
          local velocity = row.components.velocity
          local transform = row.components.transform
          transform.x = transform.x + velocity.x * difficulty.multiplier * delta
        end
      end)

      local removed_velocity = false
      App.add_system('remove_velocity_once', 'update', function(entity, delta)
        if not removed_velocity then
          removed_velocity = true
          Commands.remove($actor, 'velocity')
        end
      end)
      App.add_system('observe_removed_velocity', 'fixed_update', {
        removed = 'velocity',
      }, function(entities, delta)
        for _, entity in ipairs(entities) do
          entity_set_position(
            $root,
            entity_get_x($root) + 1,
            entity_get_y($root),
            entity_get_z($root)
          )
        end
      end)
    ''');

      const velocityKey = RuntimeComponentKey('node.lua', 'velocity');
      const disabledKey = RuntimeComponentKey('node.lua', 'disabled');
      expect(engine.world.hasRuntime(actor, velocityKey), isTrue);
      expect(
        engine.world.get<ScriptProperties>(root).values['indexed_count'],
        1,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['indexed_rows'],
        1,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['indexed_velocity'],
        3,
      );
      expect(engine.world.get<ScriptProperties>(root).values['direct_rows'], 1);
      expect(
        engine.world.get<ScriptProperties>(root).values['optional_rows'],
        2,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['disabled_rows'],
        1,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['presence_rows'],
        1,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['alternative_rows'],
        2,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['query_cache_plans'],
        greaterThan(0),
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['query_cache_reused'],
        isTrue,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['unique_disabled'],
        excluded.id,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['unique_velocity'],
        8,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['unique_absent'],
        isTrue,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['unique_rejected_many'],
        isTrue,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['entity_pair_count'],
        3,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['row_pair_count'],
        1,
      );
      expect(
        engine.world
            .get<ScriptProperties>(root)
            .values['row_pair_velocity_sum'],
        11,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['pair_limit_rejected'],
        isTrue,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['targeted_count'],
        2,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['targeted_first'],
        actor.id,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['targeted_last'],
        actor.id,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['targeted_velocity'],
        3,
      );
      expect(
        engine.world.queryComponentKeys(
          withKeys: [Transform3, velocityKey],
          withoutKeys: [disabledKey],
        ),
        [actor],
      );

      final schemas = await lua.reflectedComponentSchemas();
      final velocitySchema = schemas['velocity'] as Map<Object?, Object?>;
      expect(velocitySchema['allow_extra'], isFalse);
      expect(
        ((velocitySchema['fields'] as Map<Object?, Object?>)['x']
            as Map<Object?, Object?>)['max'],
        10,
      );

      await lua.ready(root);
      await lua.fixedUpdate(root, .5);

      expect(engine.world.get<Transform3>(actor).x, 5);
      expect(engine.world.get<Transform3>(excluded).x, 3);
      final reflection = engine.world.get<ScriptProperties>(root).values;
      expect(reflection['schema_type'], 'number');
      expect(reflection['schema_name'], 'velocity');
      expect(reflection['invalid_velocity'], isTrue);
      expect(reflection['validation_error'], contains('above max'));
      expect(reflection['missing_required'], isTrue);
      expect(reflection['required_error'], contains('requires field id'));
      expect(reflection['actor_archetype'], isA<num>());
      expect(reflection['actor_row'], isA<num>());
      await lua.fixedUpdate(root, .5);
      expect(
        engine.world.get<Transform3>(actor).x,
        5,
        reason: 'a change-filtered system should not repeat without mutation',
      );
      expect(
        engine.world.get<ScriptComponents>(actor).values['velocity']?['y'],
        0,
      );
      await lua.update(root, .1);
      engine.world.flush();
      await lua.fixedUpdate(root, .5);
      expect(engine.world.get<Transform3>(root).x, 1);
      await lua.fixedUpdate(root, .5);
      expect(
        engine.world.get<Transform3>(root).x,
        1,
        reason: 'removed filters should consume each removal once per system',
      );
      expect(
        engine.world.get<ScriptComponents>(actor).values,
        isNot(contains('velocity')),
      );
    },
  );

  test('Lua incremental queries report truncated removal history', () async {
    final engine = EngineContext(world: World(maxRetainedRemovalsPerType: 1));
    const temporary = RuntimeComponentKey('node.lua', 'temporary');
    final first = engine.world.create();
    engine.world.addRuntime(first, temporary, const <String, Object?>{});
    engine.world.removeRuntime(first, temporary);
    final second = engine.world.create();
    engine.world.addRuntime(second, temporary, const <String, Object?>{});
    engine.world.removeRuntime(second, temporary);
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        local result = World.query_changes({ removed = 'temporary' }, {
          world_tick = 0,
        })
        entity_set_property(entity, 'truncated', result.removals_truncated)
        entity_set_property(entity, 'retained', #result.entities)
      end
    ''');

    await lua.ready(root);
    expect(engine.world.get<ScriptProperties>(root).values, {
      'truncated': true,
      'retained': 1,
    });
  });

  test(
    'Lua mutable query rows commit validated native and runtime data',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([
        Transform3(0, 0, 0),
        ScriptComponents(),
      ]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      Component.define('counter', { value = 1 }, {
        fields = {
          value = { type = 'number', min = 0, max = 2 },
        },
        allow_extra = false,
      })
      function ready(entity)
        Node.add_component(entity, 'counter')
      end
      App.add_system('mutate_rows', 'fixed_update', {
        query = { write = { 'transform', 'counter' } },
      }, function(rows, delta)
        for _, row in ipairs(rows) do
          row.components.transform.x = row.components.transform.x + 1
          row.components.counter.value = row.components.counter.value + 1
        end
      end)
    ''');

      await lua.ready(root);
      const counterKey = RuntimeComponentKey('node.lua', 'counter');
      expect(engine.world.hasRuntime(root, counterKey), isTrue);
      expect(
        engine.world.queryComponentKeys(withKeys: [Transform3, counterKey]),
        [root],
      );
      await lua.fixedUpdate(root, .1);
      expect(engine.world.get<Transform3>(root).x, 1);
      expect(
        engine.world.get<ScriptComponents>(root).values['counter']?['value'],
        2,
      );

      await expectLater(lua.fixedUpdate(root, .1), throwsA(isA<Exception>()));
      expect(
        engine.world.get<Transform3>(root).x,
        1,
        reason: 'all writable row values are validated before any commit',
      );
      expect(
        engine.world.get<ScriptComponents>(root).values['counter']?['value'],
        2,
      );
    },
  );

  test('reflected Lua components reject invalid public writes', () async {
    final engine = EngineContext();
    final entity = engine.world.create([ScriptComponents()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('health', { current = 10 }, {
        fields = { current = { type = 'number', min = 0, max = 10 } },
        allow_extra = false,
      })
      function ready(entity)
        Node.add_component(entity, 'health', { current = 11 })
      end
    ''');

    await expectLater(
      lua.ready(entity),
      throwsA(predicate((error) => error.toString().contains('above max'))),
    );
    expect(
      engine.world.get<ScriptComponents>(entity).values,
      isNot(contains('health')),
    );
  });

  test(
    'Lua resources are shared safely across isolated behavior VMs',
    () async {
      final engine = EngineContext();
      final entity = engine.world.create([ScriptProperties()]);
      final writer = LuaBehaviorRuntime(engine);
      await writer.load('''
      Resource.insert('campaign', {
        difficulty = 3,
        chapters = { 'harbor', 'moon' },
      })

      function update(entity)
        entity_set_property(entity, 'resource_removed', not Resource.has('campaign'))
      end
    ''');
      final reader = LuaBehaviorRuntime(engine);
      await reader.load('''
      local campaign = Resource.init('campaign', { difficulty = 99 })

      function ready(entity)
        local names = Resource.names()
        entity_set_property(entity, 'shared_difficulty', campaign.difficulty)
        entity_set_property(entity, 'shared_chapter', campaign.chapters[2])
        entity_set_property(entity, 'resource_name', names[1])
      end

      function update(entity)
        Resource.remove('campaign')
      end
    ''');

      await reader.ready(entity);
      final properties = engine.world.get<ScriptProperties>(entity).values;
      expect(properties['shared_difficulty'], 3);
      expect(properties['shared_chapter'], 'moon');
      expect(properties['resource_name'], 'campaign');

      await reader.update(entity, 1 / 60);
      await writer.update(entity, 1 / 60);
      expect(properties['resource_removed'], isTrue);
    },
  );

  test('Lua resources reject cyclic VM-owned tables', () async {
    final lua = LuaBehaviorRuntime(EngineContext());

    await expectLater(
      lua.load('''
        local cycle = {}
        cycle.self = cycle
        Resource.insert('cycle', cycle)
      '''),
      throwsA(anything),
    );
  });

  test(
    'Lua resource lifecycle cursors are independent and serializable',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(root)
        Resource.insert('weather', { kind = 'clear' })
        local first = Resource.changes('weather')
        assert(first.exists and first.added and first.changed)
        local quiet = Resource.changes('weather', first.cursor)
        assert(not quiet.added and not quiet.changed and not quiet.removed)
        Resource.insert('weather', { kind = 'storm' })
        local changed = Resource.changes('weather', quiet.cursor)
        assert(changed.changed and not changed.added)
        Resource.remove('weather')
        local removed = Resource.changes('weather', changed.cursor)
        assert(removed.removed and not removed.exists)
        entity_set_property(root, 'resource_cursor_tick', removed.cursor.script_tick)
      end
    ''');

      await lua.ready(root);
      expect(
        engine.world.get<ScriptProperties>(root).values['resource_cursor_tick'],
        greaterThan(0),
      );
    },
  );

  test(
    'Lua modules resolve dotted names, cache, and explicitly reload',
    () async {
      final engine = EngineContext();
      final entity = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      lua.registerModule('game.math.counter', '''
        local count = Resource.init('module_loads', 0) + 1
        Resource.insert('module_loads', count)
        return { count = count }
      ''', path: 'assets/games/example/counter.lua');
      await lua.load('''
      local first = require('game.math.counter')
      local second = require('game.math.counter')
      assert(first == second)
      assert(Module.is_loaded('game.math.counter'))
      assert(Module.path('game.math.counter') == 'assets/games/example/counter.lua')
      assert(Module.available()[1] == 'game.math.counter')
      assert(Module.unload('game.math.counter'))
      local third = require('game.math.counter')

      function ready(entity)
        entity_set_property(entity, 'first_load', first.count)
        entity_set_property(entity, 'second_load', third.count)
      end
      function update(entity)
        entity_set_property(entity, 'hot_load', third.count)
      end
    ''');

      await lua.ready(entity);

      final properties = engine.world.get<ScriptProperties>(entity).values;
      expect(properties['first_load'], 1);
      expect(properties['second_load'], 2);

      await lua.replaceModuleSource(
        'game.math.counter',
        'return { count = 99 }',
      );
      await lua.update(entity, 1 / 60);
      expect(properties['hot_load'], 99);
    },
  );

  test('Lua module cycles report the complete dependency chain', () async {
    final lua = LuaBehaviorRuntime(EngineContext())
      ..registerModule('cycle.a', "return require('cycle.b')")
      ..registerModule('cycle.b', "return require('cycle.a')");

    await expectLater(
      lua.load("require('cycle.a')"),
      throwsA(
        predicate(
          (error) => error.toString().contains(
            'Circular module dependency: cycle.a -> cycle.b -> cycle.a',
          ),
        ),
      ),
    );
  });

  test('Lua plugins compose systems once in deterministic order', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      ScriptProperties({'updates': 0}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      local dependency_builds = 0
      local game_builds = 0
      local function install_dependency()
        App.add_plugin('example.motion', function()
          dependency_builds = dependency_builds + 1
          App.add_system('plugin_update', 'update', function(entity, delta)
            entity_set_property(
              entity, 'updates', entity_get_property(entity, 'updates') + 1
            )
          end)
        end)
      end
      assert(App.add_plugin('example.game', function()
        game_builds = game_builds + 1
        install_dependency()
      end))
      assert(not App.add_plugin('example.game', function()
        error('duplicate plugin builder must not execute')
      end))
      install_dependency()
      assert(App.has_plugin('example.motion'))
      assert(App.has_plugin('example.game'))
      local plugins = App.plugins()
      Resource.insert('plugin_order', table.concat(plugins, ','))
      Resource.insert('plugin_builds', {
        dependency = dependency_builds,
        game = game_builds,
      })
    ''');

    await lua.update(root, .1);
    final resources = engine.resources.get<ScriptResources>();
    expect(resources.get('plugin_order'), 'example.motion,example.game');
    expect(resources.get('plugin_builds'), {'dependency': 1, 'game': 1});
    expect(engine.world.get<ScriptProperties>(root).values['updates'], 1);
  });

  test(
    'Lua plugin dependencies install declaratively before builders',
    () async {
      final engine = EngineContext();
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      local function record(name)
        Resource.insert('declarative_plugin_order',
          (Resource.get('declarative_plugin_order') or '') .. name .. ',')
      end
      local shared = {
        name = 'shared',
        build = function() record('shared') end,
      }
      local feature = {
        name = 'feature',
        dependencies = { shared },
        build = function() record('feature') end,
      }
      App.add_plugin('game', {
        name = 'game',
        dependencies = { shared, feature },
        build = function() record('game') end,
      })
      Resource.insert('declarative_plugins', table.concat(App.plugins(), ','))
    ''');

      final resources = engine.resources.get<ScriptResources>();
      expect(resources.get('declarative_plugin_order'), 'shared,feature,game,');
      expect(resources.get('declarative_plugins'), 'shared,feature,game');
    },
  );

  test(
    'Lua duplicate plugin dependencies fail before dependency build',
    () async {
      final engine = EngineContext();
      final lua = LuaBehaviorRuntime(engine);
      await expectLater(
        lua.load('''
        local dependency = {
          name = 'shared',
          build = function() Resource.insert('unexpected_build', true) end,
        }
        App.add_plugin('game', {
          name = 'game',
          dependencies = { dependency, dependency },
          build = function() end,
        })
      '''),
        throwsA(
          predicate(
            (error) => error.toString().contains(
              'Plugin game declares duplicate dependency shared',
            ),
          ),
        ),
      );
      expect(
        engine.resources.get<ScriptResources>().contains('unexpected_build'),
        isFalse,
      );
    },
  );

  test('Lua plugin cycles report the complete installation chain', () async {
    final lua = LuaBehaviorRuntime(EngineContext());

    await expectLater(
      lua.load('''
        local install_a, install_b
        install_a = function()
          App.add_plugin('plugin.a', function() install_b() end)
        end
        install_b = function()
          App.add_plugin('plugin.b', function() install_a() end)
        end
        install_a()
      '''),
      throwsA(
        predicate(
          (error) => error.toString().contains(
            'Lua plugin dependency cycle: plugin.a -> plugin.b -> plugin.a',
          ),
        ),
      ),
    );
  });

  test('Lua plugins finish in order and clean up in reverse order', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      local function record(value)
        Resource.insert(
          'plugin_lifecycle',
          (Resource.get('plugin_lifecycle') or '') .. value .. ','
        )
      end
      App.add_plugin('outer', {
        name = 'outer',
        build = function()
          record('outer.build')
          App.add_plugin('inner', {
            name = 'inner',
            build = function() record('inner.build') end,
            finish = function() record('inner.finish') end,
            cleanup = function() record('inner.cleanup') end,
          })
        end,
        finish = function() record('outer.finish') end,
        cleanup = function() record('outer.cleanup') end,
      })
      function ready(entity)
        Resource.insert('late_plugin_loaded', App.load_plugin('late', {
          name = 'late',
          build = function() record('late.build') end,
          finish = function() record('late.finish') end,
          cleanup = function() record('late.cleanup') end,
        }))
      end
    ''');

    await lua.ready(root);
    final resources = engine.resources.get<ScriptResources>();
    expect(
      resources.get('plugin_lifecycle'),
      'outer.build,inner.build,inner.finish,outer.finish,'
      'late.build,late.finish,',
    );
    expect(resources.get('late_plugin_loaded'), isTrue);

    await lua.exit(root);
    expect(
      resources.get('plugin_lifecycle'),
      'outer.build,inner.build,inner.finish,outer.finish,'
      'late.build,late.finish,late.cleanup,outer.cleanup,inner.cleanup,',
    );
    await lua.exit(root);
    expect(
      resources.get('plugin_lifecycle'),
      endsWith('outer.cleanup,inner.cleanup,'),
    );
  });

  test('Lua plugins dynamically unload and remove their systems', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      local feature = {
        name = 'dynamic.feature',
        build = function()
          App.add_system('dynamic.counter', 'update', function()
            Resource.insert('dynamic_runs',
              (Resource.get('dynamic_runs') or 0) + 1)
          end)
        end,
        finish = function() Resource.insert('dynamic_finished', true) end,
        cleanup = function() Resource.insert('dynamic_cleaned', true) end,
      }
      function ready(entity)
        App.load_plugin(feature.name, feature)
      end
      local unloaded = false
      function update(entity, delta)
        if not unloaded then
          unloaded = true
          local removed = App.unload_plugin(feature.name)
          Resource.insert('dynamic_removed', removed[1])
        end
      end
    ''');

    await lua.ready(root);
    await lua.update(root, .1);
    await lua.update(root, .1);
    final resources = engine.resources.get<ScriptResources>();
    expect(resources.get('dynamic_finished'), isTrue);
    expect(resources.get('dynamic_cleaned'), isTrue);
    expect(resources.get('dynamic_removed'), 'dynamic.feature');
    expect(resources.get('dynamic_runs'), 1);
  });

  test('Lua plugin unload protects live runtime components', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        App.load_plugin('dynamic.schema', function()
          Component.define('dynamic_marker', {})
        end)
        Node.add_component(entity, 'dynamic_marker', {})
      end
      function update(entity, delta)
        local ok, message = pcall(function()
          App.unload_plugin('dynamic.schema')
        end)
        Resource.insert('schema_unload_blocked', not ok)
        Resource.insert('schema_unload_error', tostring(message))
        Node.remove_component(entity, 'dynamic_marker')
        App.unload_plugin('dynamic.schema')
        Resource.insert('schema_still_registered',
          Component.has('dynamic_marker'))
      end
    ''');

    await lua.ready(root);
    await lua.update(root, .1);
    final resources = engine.resources.get<ScriptResources>();
    expect(resources.get('schema_unload_blocked'), isTrue);
    expect(
      resources.get('schema_unload_error').toString(),
      contains('live entities use it'),
    );
    expect(resources.get('schema_still_registered'), isFalse);
  });

  test('Lua plugin groups configure immutable ordered feature sets', () async {
    final engine = EngineContext();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      local function plugin(name)
        return {
          name = name,
          build = function()
            local order = Resource.get('group_order') or ''
            Resource.insert('group_order', order .. name .. ',')
          end,
        }
      end
      local base = PluginGroup.new('example.defaults', {
        plugin('render'), plugin('audio'), plugin('debug'),
      })
      local configured = PluginGroup.disable(base, 'debug')
      configured = PluginGroup.set(configured, plugin('audio'))
      configured = PluginGroup.add_before(configured, 'audio', plugin('physics'))
      configured = PluginGroup.add_after(configured, 'audio', plugin('ui'))
      configured = PluginGroup.add(configured, plugin('save'))
      local base_members = PluginGroup.members(base)
      local members = PluginGroup.members(configured)
      assert(base_members[3].enabled)
      assert(not members[5].enabled)
      assert(App.add_plugin_group(configured))
      assert(not App.add_plugin_group(configured))
      Resource.insert('group_members', table.concat({
        members[1].name, members[2].name, members[3].name,
        members[4].name, members[5].name, members[6].name,
      }, ','))
      Resource.insert('group_plugins', table.concat(App.plugins(), ','))
    ''');

    final resources = engine.resources.get<ScriptResources>();
    expect(
      resources.get('group_members'),
      'render,physics,audio,ui,debug,save',
    );
    expect(resources.get('group_order'), 'render,physics,audio,ui,save,');
    expect(
      resources.get('group_plugins'),
      'render,physics,audio,ui,save,example.defaults',
    );
  });

  test('Lua composes reusable stateful run conditions', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      Transform3(0, 0, 0),
      ScriptProperties({'once': 0, 'every': 0, 'any': 0}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      local always = function(entity, delta) return true end
      local never = function(entity, delta) return false end
      App.add_system('once', 'update', {
        run_if = Condition.all({ Condition.once(), Condition.negate(never) }),
      }, function(entity, delta)
        entity_set_property(entity, 'once', entity_get_property(entity, 'once') + 1)
      end)
      App.add_system('every', 'update', {
        run_if = Condition.every(2, 1),
      }, function(entity, delta)
        entity_set_property(entity, 'every', entity_get_property(entity, 'every') + 1)
      end)
      App.add_system('any', 'update', {
        run_if = Condition.any({ never, always }),
      }, function(entity, delta)
        entity_set_property(entity, 'any', entity_get_property(entity, 'any') + 1)
      end)
    ''');

    for (var index = 0; index < 5; index++) {
      await lua.update(root, .1);
    }
    expect(engine.world.get<ScriptProperties>(root).values, {
      'once': 1,
      'every': 2,
      'any': 5,
    });
  });

  test('Lua systems honor dependencies, sets, and run conditions', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      Transform3(0, 0, 0),
      ScriptProperties({'order': ''}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Resource.insert('enabled', true)
      App.configure_set('movement', 'update', {
        before = 'render',
        run_if = function(entity, delta)
          return Resource.get('enabled')
        end,
      })
      App.configure_set('enabled', 'update', {
        run_if = function(entity, delta)
          return Resource.get('enabled')
        end,
      })
      App.add_system('render', 'update', function(entity, delta)
        entity_set_property(entity, 'order', entity_get_property(entity, 'order') .. 'r')
      end)
      App.add_system('movement_b', 'update', {
        in_sets = {'movement', 'enabled'}, after = 'movement_a',
      }, function(entity, delta)
        entity_set_property(entity, 'order', entity_get_property(entity, 'order') .. 'b')
        Resource.insert('enabled', false)
      end)
      App.add_system('movement_a', 'update', {
        in_sets = {'movement', 'enabled'},
      }, function(entity, delta)
        entity_set_property(entity, 'order', entity_get_property(entity, 'order') .. 'a')
      end)
    ''');

    await lua.update(root, .1);
    expect(engine.world.get<ScriptProperties>(root).values['order'], 'abr');
    await lua.update(root, .1);
    expect(
      engine.world.get<ScriptProperties>(root).values['order'],
      'abrr',
      reason: 'the disabled set is skipped while render continues',
    );
  });

  test('Lua custom schedules are registered and run explicitly', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_schedule('combat_resolution')
      App.add_system('resolve_damage', 'combat_resolution', function(entity, delta)
        entity_set_property(entity, 'custom_delta', delta)
      end)
      function ready(entity)
        local schedules = App.schedules()
        assert(schedules[1] ~= nil)
        App.run_schedule('combat_resolution', entity, 0.25)
      end
    ''');

    await lua.ready(root);
    expect(
      engine.world.get<ScriptProperties>(root).values['custom_delta'],
      .25,
    );
  });

  test('Lua systems reject unordered declared access conflicts', () async {
    final engine = EngineContext();
    final root = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_system('move', 'update', {
        query = { write = { 'transform' } },
      }, function(rows, delta) end)
      App.add_system('camera', 'update', {
        query = { fetch_optional = { 'transform' } },
      }, function(rows, delta) end)
    ''');

    await expectLater(
      lua.update(root, .1),
      throwsA(
        predicate(
          (error) => error.toString().contains(
            'Unordered Lua system ambiguity between move and camera: '
            'components transform',
          ),
        ),
      ),
    );
  });

  test('Lua systems infer component-presence reads for scheduling', () async {
    final engine = EngineContext();
    final root = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_system('move', 'update', {
        query = { write = { 'transform' } },
      }, function(rows, delta) end)
      App.add_system('visibility', 'update', {
        query = { has = { 'transform' } },
      }, function(rows, delta) end)
    ''');

    await expectLater(
      lua.update(root, .1),
      throwsA(
        predicate(
          (error) => error.toString().contains(
            'Unordered Lua system ambiguity between move and visibility: '
            'components transform',
          ),
        ),
      ),
    );
  });

  test('Lua system ordering and exceptions resolve access conflicts', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      ScriptProperties({'runs': 0}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_system('write_time', 'update', {
        resource_writes = 'time', before = 'read_time',
      }, function(entity, delta)
        entity_set_property(entity, 'runs', entity_get_property(entity, 'runs') + 1)
      end)
      App.add_system('read_time', 'update', {
        resource_reads = 'time',
      }, function(entity, delta)
        entity_set_property(entity, 'runs', entity_get_property(entity, 'runs') + 1)
      end)
      App.add_system('debug_a', 'update', {
        exclusive = true,
        allow_ambiguous_with = { 'debug_b', 'write_time', 'read_time' },
      }, function(entity, delta) end)
      App.add_system('debug_b', 'update', {
        writes = 'debug_state',
      }, function(entity, delta) end)
      local plan = App.schedule_plan('update')
      assert(#plan == 3)
      assert(plan[1][1] == 'write_time' and plan[1][2] == 'debug_b')
      assert(plan[2][1] == 'read_time')
      assert(plan[3][1] == 'debug_a')
    ''');

    await lua.update(root, .1);
    expect(engine.world.get<ScriptProperties>(root).values['runs'], 2);
  });

  test('Lua custom schedules reject recursive execution', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_schedule('recursive')
      App.add_system('again', 'recursive', function(entity, delta)
        App.run_schedule('recursive', entity, delta)
      end)
    ''');

    await expectLater(lua.runSchedule('recursive', root, 0), throwsA(anything));
  });

  test(
    'Lua schedule diagnostics retain runs skips failures and timings',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      App.add_system('run', 'update', function(entity, delta) end)
      App.add_system('skip', 'update', {
        run_if = function(entity, delta) return false end,
      }, function(entity, delta) end)
      App.add_system('fail', 'update', {
        on_error = 'continue',
      }, function(entity, delta) error('measured failure') end)

      function update(entity, delta)
        Resource.insert('schedule_diagnostic', App.schedule_diagnostics('update'))
        App.clear_schedule_diagnostics('update')
        Resource.insert('cleared_diagnostic', App.schedule_diagnostics('update'))
      end
    ''');

      await lua.update(root, .1);
      final resources = engine.resources.get<ScriptResources>();
      final diagnostic = resources.get('schedule_diagnostic')! as Map;
      expect(diagnostic['name'], 'update');
      expect(diagnostic['runs'], 1);
      expect(diagnostic['last_microseconds'], isA<int>());
      final systems = (diagnostic['systems']! as Map).values
          .cast<Map>()
          .toList();
      expect(systems.map((system) => system['name']), ['run', 'skip', 'fail']);
      expect(systems[0]['runs'], 1);
      expect(systems[1]['skips'], 1);
      expect(systems[2]['runs'], 1);
      expect(systems[2]['failures'], 1);
      expect((resources.get('cleared_diagnostic')! as Map)['runs'], 0);
    },
  );

  test(
    'Lua apply deferred exposes spawned entities to later systems',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      Component.define('spawned_marker', {})
      App.add_system('spawn', 'update', {
        before = 'apply_spawn_commands',
      }, function(entity, delta)
        Commands.spawn({ spawned_marker = {} })
      end)
      App.add_apply_deferred('apply_spawn_commands', 'update', {
        before = 'observe_spawn',
      })
      App.add_system('observe_spawn', 'update', {
        query = { with = { 'spawned_marker' } },
      }, function(entities, delta)
        Resource.insert('spawned_seen', #entities)
      end)
    ''');

      await lua.update(root, .1);

      expect(engine.resources.get<ScriptResources>().get('spawned_seen'), 1);
      expect(
        engine.world.queryComponentKeys(
          withKeys: const [RuntimeComponentKey('node.lua', 'spawned_marker')],
        ),
        hasLength(1),
      );
    },
  );

  test(
    'Lua batch spawn crosses one deferred materialization boundary',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      Component.define('batch_marker', { index = 0 })
      function ready(entity)
        local entities = Commands.spawn_batch({
          { batch_marker = { index = 1 } },
          { batch_marker = { index = 2 } },
          { batch_marker = { index = 3 } },
        })
        assert(#entities == 3)
        assert(not World.exists(entities[1]))
        Commands.apply_deferred()
        assert(World.exists(entities[1]))
        entity_set_property(entity, 'batch_first', entities[1])
        entity_set_property(entity, 'batch_last', entities[3])
      end
    ''');

      await lua.ready(root);

      final properties = engine.world.get<ScriptProperties>(root).values;
      final first = Entity((properties['batch_first']! as num).toInt());
      final last = Entity((properties['batch_last']! as num).toInt());
      const marker = RuntimeComponentKey('node.lua', 'batch_marker');
      expect(engine.world.getRuntime(first, marker), {'index': 1});
      expect(engine.world.getRuntime(last, marker), {'index': 3});
      expect(
        engine.world.queryComponentKeys(withKeys: const [marker]),
        hasLength(3),
      );
    },
  );

  test('Lua transactional command flush rolls back a failed group', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('transaction_marker', { value = 0 })
      function ready(host)
        local spawned = Commands.spawn({
          transaction_marker = { value = 1 },
        })
        Commands.add(999999, 'transaction_marker', { value = 2 })
        local ok = pcall(Commands.apply_transactional)
        entity_set_property(host, 'transaction_failed', not ok)
        entity_set_property(host, 'spawn_survived', World.exists(spawned))
        entity_set_property(host, 'pending_after_failure',
          World.diagnostics().pending_commands)
      end
    ''');

    await lua.ready(root);

    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('transaction_failed', true),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('spawn_survived', false),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('pending_after_failure', 0),
    );
    expect(engine.world.validateStorage().pendingCommands, 0);
  });

  test('Lua batch-patches and unloads entity hierarchies', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('stream_base', { loaded = true })
      Component.define('stream_tile', { state = 'cold' }, {
        requires = { stream_base = { loaded = true } },
      })
      function ready(host)
        local entities = Commands.spawn_batch({
          { stream_tile = { state = 'cold' } },
          { stream_tile = { state = 'cold' } },
          { stream_tile = { state = 'cold' } },
        })
        Commands.apply_deferred()
        Node.set_parent(entities[2], entities[1])
        Commands.apply_deferred()

        local patched = Commands.add_batch({
          { entity = entities[1], components = { stream_tile = { state = 'hot' } } },
          { entity = entities[2], components = { stream_tile = { state = 'warm' } } },
          { entity = entities[3], components = { stream_tile = { state = 'hot' } } },
        })
        assert(#patched == 3)
        entity_set_property(host, 'patch_commands', World.diagnostics().pending_commands)
        Commands.apply_deferred()
        entity_set_property(host, 'first_state',
          Node.get_component(entities[1], 'stream_tile').state)
        entity_set_property(host, 'second_state',
          Node.get_component(entities[2], 'stream_tile').state)

        local removals = {}
        for index, entity in ipairs(entities) do
          removals[index] = {
            entity = entity, components = { 'stream_tile', 'stream_base' },
          }
        end
        Commands.remove_batch(removals)
        entity_set_property(host, 'removal_commands',
          World.diagnostics().pending_commands)
        Commands.apply_deferred()
        entity_set_property(host, 'components_removed',
          not World.has(entities[1], 'stream_tile') and
          not World.has(entities[1], 'stream_base') and
          not World.has(entities[3], 'stream_tile') and
          not World.has(entities[3], 'stream_base'))

        Commands.despawn_recursive_batch({ entities[1], entities[3] })
        entity_set_property(host, 'despawn_commands',
          World.diagnostics().pending_commands)
        Commands.apply_deferred()
        entity_set_property(host, 'chunk_unloaded',
          not World.exists(entities[1]) and not World.exists(entities[2]) and
          not World.exists(entities[3]))
      end
    ''');

    await lua.ready(root);
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('patch_commands', 1),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('despawn_commands', 1),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('removal_commands', 1),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('first_state', 'hot'),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('second_state', 'warm'),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('chunk_unloaded', true),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('components_removed', true),
    );
  });

  test('Lua mixed batch bundles land in one final archetype', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('alpha', { value = 0 })
      Component.define('beta', { value = 0 })
      function ready(host)
        local target = Commands.spawn({})
        Commands.apply_deferred()
        local before = World.diagnostics().archetypes
        Commands.add_batch({{
          entity = target,
          components = {
            transform = { x = 3, y = 2, z = 1 },
            alpha = { value = 4 },
            beta = { value = 5 },
          },
        }})
        Commands.apply_deferred()
        entity_set_property(host, 'archetypes_added',
          World.diagnostics().archetypes - before)
        entity_set_property(host, 'mixed_target', target)
      end
    ''');

    await lua.ready(root);
    final properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['archetypes_added'], 1);
    final target = Entity((properties['mixed_target']! as num).toInt());
    expect(engine.world.get<Transform3>(target).x, 3);
    expect(engine.world.get<Transform3>(target).y, 2);
    expect(engine.world.get<Transform3>(target).z, 1);
    expect(
      engine.world.getRuntime(
        target,
        const RuntimeComponentKey('node.lua', 'alpha'),
      ),
      {'value': 4},
    );
    expect(
      engine.world.getRuntime(
        target,
        const RuntimeComponentKey('node.lua', 'beta'),
      ),
      {'value': 5},
    );
  });

  test('Lua component batches reject duplicate entity transactions', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final target = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('marker', { value = 0 })
      function ready(host)
        Commands.add_batch({
          { entity = $target, components = { marker = { value = 1 } } },
          { entity = $target, components = { marker = { value = 2 } } },
        })
      end
    ''');

    await expectLater(lua.ready(root), throwsArgumentError);
    expect(
      engine.world.hasRuntime(
        target,
        const RuntimeComponentKey('node.lua', 'marker'),
      ),
      isFalse,
    );
    expect(engine.world.validateStorage().pendingCommands, 0);
  });

  test('Lua system dependency cycles fail before handlers run', () async {
    final engine = EngineContext();
    final root = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_system('a', 'update', { after = 'b' }, function(entity, delta) end)
      App.add_system('b', 'update', { after = 'a' }, function(entity, delta) end)
    ''');

    await expectLater(
      lua.update(root, .1),
      throwsA(
        predicate((error) => error.toString().contains('dependency cycle')),
      ),
    );
  });

  test('Lua rejects cycles between empty configured system sets', () async {
    final engine = EngineContext();
    final root = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.configure_set('a', 'update', { before = 'b' })
      App.configure_set('b', 'update', { before = 'a' })
    ''');

    await expectLater(lua.update(root, .1), throwsA(isA<Exception>()));
  });

  test('Lua scheduled systems read buffered events independently', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      Transform3(0, 0, 0),
      ScriptProperties({'first': 0, 'second': 0}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Event.send('damage', { amount = 4 }, $root)
      App.add_system('first_reader', 'update', {
        events = 'damage',
      }, function(entity, delta, events)
        entity_set_property(entity, 'first', entity_get_property(entity, 'first') + #events)
        if #events > 0 then
          entity_set_property(entity, 'amount', events[1].payload.amount)
        end
      end)
      App.add_system('second_reader', 'update', {
        events = { 'damage' },
      }, function(entity, delta, events)
        entity_set_property(entity, 'second', entity_get_property(entity, 'second') + #events)
      end)
    ''');

    await lua.update(root, .1);
    var properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['first'], 1);
    expect(properties['second'], 1);
    expect(properties['amount'], 4);

    await lua.update(root, .1);
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['first'], 1);
    expect(properties['second'], 1);

    engine.events.emit(
      LuaScriptEvent(name: 'damage', source: root.id, payload: {'amount': 7}),
    );
    await lua.update(root, .1);
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['first'], 2);
    expect(properties['second'], 2);
    expect(properties['amount'], 7);
  });

  test('Lua routes script events to entity-scoped systems', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final other = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Event.send('signal', { value = 3 }, $root)
      Event.send_to('signal', $root, { value = 7 }, $other)
      Event.send_to('signal', $other, { value = 11 }, $root)

      App.add_system('self_target', 'update', {
        events = 'signal', event_target = 'self',
      }, function(entity, delta, events)
        Resource.insert('self_event_count', #events)
        Resource.insert('self_event_value', events[1].payload.value)
        Resource.insert('self_event_target', events[1].target)
        Resource.insert('self_event_source', events[1].source)
      end)
      App.add_system('other_with_broadcast', 'update', {
        events = 'signal',
        event_target = $other,
        event_include_broadcast = true,
      }, function(entity, delta, events)
        Resource.insert('other_event_count', #events)
      end)
    ''');

    await lua.update(root, .1);

    final resources = engine.resources.get<ScriptResources>();
    expect(resources.get('self_event_count'), 1);
    expect(resources.get('self_event_value'), 7);
    expect(resources.get('self_event_target'), root.id);
    expect(resources.get('self_event_source'), other.id);
    expect(resources.get('other_event_count'), 2);
  });

  test(
    'Lua system local state persists and is isolated per registration',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([
        ScriptProperties({'first': 0, 'second': 0}),
      ]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      local initial = { runs = 0, nested = { value = 10 } }
      App.add_system('first_local', 'update', {
        local_state = initial,
      }, function(entity, delta, events, state)
        state.runs = state.runs + 1
        state.nested.value = state.nested.value + 1
        entity_set_property(entity, 'first', state.runs + state.nested.value)
      end)
      App.add_system('second_local', 'update', {
        local_state = initial,
      }, function(entity, delta, events, state)
        state.runs = state.runs + 1
        entity_set_property(entity, 'second', state.runs + state.nested.value)
      end)
    ''');

      await lua.update(root, .1);
      await lua.update(root, .1);

      final properties = engine.world.get<ScriptProperties>(root).values;
      expect(properties['first'], 14);
      expect(properties['second'], 12);
    },
  );

  test('Lua system error boundaries report failures and continue', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      ScriptProperties({'continued': false}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_system('fallible', 'update', {
        on_error = function(message, system, schedule)
          entity_set_property($root, 'error', message)
          entity_set_property($root, 'system', system)
          entity_set_property($root, 'schedule', schedule)
          return true
        end,
      }, function(entity, delta)
        error('expected failure')
      end)
      App.add_system('survivor', 'update', {
        after = 'fallible',
      }, function(entity, delta)
        entity_set_property($root, 'continued', true)
      end)
    ''');

    await lua.update(root, .1);

    final properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['continued'], isTrue);
    expect(properties['error'], contains('expected failure'));
    expect(properties['system'], 'fallible');
    expect(properties['schedule'], 'update');
  });

  test('Lua rejects unsupported system error policies', () async {
    final lua = LuaBehaviorRuntime(EngineContext());
    await expectLater(
      lua.load('''
        App.add_system('invalid', 'update', { on_error = 'ignore' },
          function(entity, delta) end)
      '''),
      throwsA(anything),
    );
  });

  test('Lua application error fallback yields to system overrides', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      ScriptProperties({'continued': false}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.set_error_handler('continue')
      App.add_system('fallback_failure', 'update', function(entity, delta)
        error('handled by fallback')
      end)
      App.add_system('after_failure', 'update', {
        after = 'fallback_failure',
      }, function(entity, delta)
        entity_set_property($root, 'continued', true)
      end)
    ''');

    await lua.update(root, .1);
    expect(
      engine.world.get<ScriptProperties>(root).values['continued'],
      isTrue,
    );

    final strict = LuaBehaviorRuntime(EngineContext());
    await strict.load('''
      App.set_error_handler('continue')
      App.add_system('strict', 'update', {
        on_error = function(message, system, schedule) return false end,
      }, function(entity, delta)
        error('override remains strict')
      end)
    ''');
    await expectLater(
      strict.update(strict.engine.world.create(), .1),
      throwsA(anything),
    );
  });

  test('Lua deferred command failures can continue and emit events', () async {
    final engine = EngineContext();
    final root = engine.world.create();
    final stale = engine.world.create();
    engine.world.destroy(stale);
    engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Commands.set_error_handler('continue')
        Commands.add($stale, 'transform', { x = 99, y = 0, z = 0 })
        Commands.add(entity, 'transform', { x = 4, y = 5, z = 6 })
      end
    ''');

    await lua.ready(root);
    engine.world.flush();

    expect(engine.world.get<Transform3>(root).x, 4);
    final failures = engine.events.read(EventReader<LuaScriptEvent>());
    expect(failures, hasLength(1));
    expect(failures.single.name, 'command_error');
    final payload = failures.single.payload! as Map<Object?, Object?>;
    expect(payload['command'], contains('lua add bundle'));
    expect(payload['error'], contains('not alive'));
    await lua.exit(root);
    expect(engine.world.commandErrorHandler, isNull);
  });

  test('Lua shutdown systems run before the behavior exit callback', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      ScriptProperties({'order': ''}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      App.add_system('save', 'shutdown', function(entity, delta)
        entity_set_property(entity, 'order', 'system')
      end)
      function exit(entity)
        entity_set_property(
          entity, 'order', entity_get_property(entity, 'order') .. ':exit'
        )
      end
    ''');

    await lua.exit(root);

    expect(
      engine.world.get<ScriptProperties>(root).values['order'],
      'system:exit',
    );
  });

  test('Lua observers react to component lifecycle changes', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      ScriptProperties({'added': 0, 'removed': 0}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('velocity', {x = 0})
      Node.add_component($root, 'velocity', {x = 3})
      Observer.add('velocity_added', 'velocity', 'added', 'update',
        function(entities, delta)
          entity_set_property($root, 'added', #entities)
        end)
      Observer.add('velocity_removed', 'velocity', 'removed', 'update',
        function(entities, delta)
          entity_set_property($root, 'removed', #entities)
        end)
      local removed = false
      function update(entity, delta)
        if not removed then
          removed = true
          Node.remove_component($root, 'velocity')
        end
      end
    ''');

    await lua.update(root, .1);
    expect(engine.world.get<ScriptProperties>(root).values['added'], 1);
    await lua.update(root, .1);
    expect(engine.world.get<ScriptProperties>(root).values['removed'], 1);
  });

  test('Lua states defer transitions and drive system conditions', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      Transform3(0, 0, 0),
      ScriptProperties({
        'menu': 0,
        'playing': 0,
        'entered': 0,
        'exited': 0,
        'transitions': 0,
      }),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      State.define('flow', 'menu')
      local requested = false
      App.add_system('menu', 'update', {
        in_state = { name = 'flow', value = 'menu' },
      }, function(entity, delta)
        entity_set_property(entity, 'menu', entity_get_property(entity, 'menu') + 1)
      end)
      App.add_system('request_playing', 'update', {
        after = 'menu',
      }, function(entity, delta)
        if not requested then
          requested = true
          State.set('flow', 'playing')
        end
      end)
      App.add_system('playing', 'update', {
        after = 'request_playing',
        in_state = { name = 'flow', value = 'playing' },
      }, function(entity, delta)
        entity_set_property(entity, 'playing', entity_get_property(entity, 'playing') + 1)
      end)
      App.add_system('entered', 'update', {
        on_enter = { name = 'flow', value = 'playing' },
      }, function(entity, delta)
        entity_set_property(entity, 'entered', entity_get_property(entity, 'entered') + 1)
      end)
      App.add_system('exited', 'update', {
        on_exit = { name = 'flow', value = 'menu' },
      }, function(entity, delta)
        entity_set_property(entity, 'exited', entity_get_property(entity, 'exited') + 1)
      end)
      App.add_system('state_events', 'update', {
        events = 'state_changed',
      }, function(entity, delta, events)
        entity_set_property(
          entity,
          'transitions',
          entity_get_property(entity, 'transitions') + #events
        )
      end)
    ''');

    await lua.update(root, .1);
    var properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['menu'], 1);
    expect(properties['playing'], 0, reason: 'State.set is deferred');
    expect(properties['entered'], 0);
    expect(properties['exited'], 0);

    await lua.update(root, .1);
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['menu'], 1);
    expect(properties['playing'], 1);
    expect(properties['entered'], 1);
    expect(properties['exited'], 1);
    expect(properties['transitions'], 1);

    await lua.update(root, .1);
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['playing'], 2);
    expect(properties['entered'], 1);
    expect(properties['exited'], 1);
    expect(properties['transitions'], 1);
  });

  test('Lua state-owned entities despawn recursively on exit', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      Transform3(0, 0, 0),
      ScriptProperties({'owned': 0, 'exit_saw_owned': false}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Component.define('state_owned', {})
      State.define('flow', 'menu')
      local owned = State.spawn('flow', 'menu', { state_owned = {} })
      entity_set_property($root, 'owned', owned)
      App.add_system('menu_exit', 'update', {
        on_exit = { name = 'flow', value = 'menu' },
      }, function(entity, delta)
        entity_set_property(entity, 'exit_saw_owned', World.exists(owned))
      end)
      local requested = false
      function update(entity, delta)
        if not requested then
          requested = true
          State.set('flow', 'playing')
        end
      end
    ''');

    await lua.ready(root);
    engine.world.flush();
    final owned = Entity(
      engine.world.get<ScriptProperties>(root).values['owned']! as int,
    );
    expect(engine.world.isAlive(owned), isTrue);

    await lua.update(root, .1);
    engine.world.flush();
    expect(engine.world.isAlive(owned), isTrue);

    await lua.update(root, .1);
    engine.world.flush();
    expect(engine.world.isAlive(owned), isFalse);
    expect(
      engine.world.get<ScriptProperties>(root).values['exit_saw_owned'],
      isTrue,
    );
  });

  test('Lua scaled clocks pause and drive frame and fixed timers', () async {
    final engine = EngineContext();
    final root = engine.world.create([
      Transform3(0, 0, 0),
      ScriptProperties({'timer_events': 0, 'timeouts': 0}),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      Time.set_scale(0.5)
      Timer.start('frame_alarm', 0.1, { clock = 'frame' })
      Timer.start('fixed_alarm', 0.2, { clock = 'fixed' })
      local updates = 0

      App.add_system('timer_events', 'update', {
        events = 'timer_finished',
      }, function(entity, delta, events)
        entity_set_property(
          entity,
          'timer_events',
          entity_get_property(entity, 'timer_events') + #events
        )
      end)

      function update(entity, delta)
        updates = updates + 1
        entity_set_property(entity, 'delta', Time.delta())
        entity_set_property(entity, 'elapsed', Time.elapsed())
        entity_set_property(entity, 'frame', Time.frame())
        if updates == 1 then Time.pause() end
        if updates == 2 then Time.resume() end
      end

      function timeout(entity, name)
        entity_set_property(
          entity,
          'timeouts',
          entity_get_property(entity, 'timeouts') + 1
        )
        entity_set_property(entity, name, true)
      end
    ''');

    await lua.update(root, .1);
    var properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['delta'], .05);
    expect(properties['elapsed'], .05);
    expect(properties['frame'], 1);

    await lua.update(root, .1);
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['delta'], 0);
    expect(properties['elapsed'], .05);

    await lua.update(root, .1);
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['frame_alarm'], isTrue);
    expect(properties['timer_events'], 1);

    for (var index = 0; index < 4; index++) {
      await lua.fixedUpdate(root, .1);
    }
    properties = engine.world.get<ScriptProperties>(root).values;
    expect(properties['fixed_alarm'], isTrue);
    expect(properties['timeouts'], 2);
  });

  test('Lua authors backend-neutral scene meshes and materials', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.mesh(entity, {
          primitive = 'capsule', width = 2, height = 3, depth = 1,
          cast_shadows = true, render_layer = 4,
        })
        Scene.material(entity, {
          kind = 'pbr', color = '#44ccff', metallic = 0.7,
          roughness = 0.2, opacity = 0.8, alpha_mode = 'blend',
          emissive = 2.5, emissive_color = '#ff8844',
          normal_scale = 0.65, clearcoat = 0.9,
          specular_color = '#88ccff', clearcoat_roughness = 0.15,
          clearcoat_normal_scale = { x = 0.4, y = 0.7 }, transmission = 0.4,
          diffuse_transmission_color = '#ffeecc',
          thickness = 0.25, dispersion = 0.3,
          iridescence = 0.75, anisotropy = 0.6,
          lightmap_intensity = 1.8, lightmap_rgbm = true,
          sprite_blend_mode = 'additive', soft_depth_fade = 0.5,
          textures = {
            base_color = {
              asset = 'assets/textures/hero.png', tex_coord = 1,
              offset = { 0.25, 0.5 }, scale = { 2, 3 }, rotation = 0.2,
              sampling = {
                mipmaps = true,
                min_filter = 'linear', mag_filter = 'nearest',
                mip_filter = 'nearest', max_anisotropy = 1,
                address_mode = 'clamp_to_edge',
              },
              atlas = { columns = 4, rows = 2, tile_size = 32, index = 5, padding = 2 },
            },
            emissive = { render_target = 'magic_portal' },
            normal = { live_source = 'camera.front' },
          },
          parameters = { glow = 3 },
        })
        Scene.camera(entity, { active = true, fov = 0.9, near = 0.1, far = 900 })
        Scene.model(entity, {
          path = 'assets/models/courier.glb', source = 'network.courier',
          variant = 'winter',
          animation = 'run', auto_play = true,
          animations = {
            { name = 'run', weight = 0.75, speed = 1.5 },
            { name = 'wave', playing = false, loop = false, weight = 0.25 },
          },
        })
        Scene.particles(entity, {
          max_particles = 256, rate = 30, lifetime = 2,
          shape = 'cone', color = '#ff44cc', size = 0.2,
          modules = { 'gravity', 'turbulence' },
        })
        Scene.environment(entity, {
          environment_asset = 'assets/sky/nebula.exr',
          environment_asset_kind = 'equirectangular',
          environment_max_width = 2048,
          environment_show_skybox = true,
          environment_sky_blur = 0.2,
          environment_rotation_y = 1.25,
          fog = true, bloom = true, bloom_intensity = 0.8,
          ambient_occlusion = true, temporal_anti_aliasing = true,
          tone_mapping = 'agx', agx_white = 14, agx_contrast = 1.4,
          color_grading = {
            enabled = true, brightness = 1.1, contrast = 1.2,
            saturation = 0.9, temperature = 0.15, tint = -0.1,
            lift = { 0.01, 0.02, 0.03 }, gamma = { 1, 0.95, 0.9 },
            gain = { 1.2, 1.1, 1 },
            lut_asset = 'assets/luts/moonfall.cube', lut_blend = 0.65,
          },
          bloom_settings = {
            enabled = true, threshold = 1.5, intensity = 0.6, scatter = 0.85,
          },
          lens_flare_settings = {
            enabled = true, intensity = 1.3, ghost_count = 6,
            ghost_spacing = 0.4, halo_radius = 0.5,
          },
          vignette_settings = {
            enabled = true, intensity = 0.35, radius = 0.8, smoothness = 0.6,
          },
          taa_settings = {
            jitter_sequence_length = 13, jitter_scale = 0.6,
            minimum_current_weight = 0.08, variance_gamma = 1.1,
            sharpness = 0.25, object_motion = true, skinned_motion = true,
          },
          fog_settings = {
            enabled = true, mode = 'exponential_squared',
            color = { 0.2, 0.3, 0.4 }, density = 0.04,
            height = 3, height_falloff = 0.25, sun_in_scatter = 0.7,
          },
          ambient_occlusion_settings = {
            enabled = true, method = 'ground_truth', radius = 0.8,
            slice_count = 5, steps_per_slice = 4,
            visibility_bitmask = true, bent_normals = true,
            specular_mode = 'bent_cone',
          },
          screen_space_reflections_settings = {
            enabled = true, intensity = 1.2, max_distance = 40,
            max_steps = 120, resolution_scale = 0.5,
            debug_view = 'confidence',
          },
          global_illumination_settings = {
            enabled = true, volume_mode = 'component',
            resolution = { 20, 10, 20 }, extents = { 30, 12, 30 },
            probe_update_budget = 64, injection_resolution = 'quarter',
            emissive_boost = 2.5, update_when_idle_only = true,
          },
          god_rays_settings = {
            enabled = true, intensity = 1.6, density = 0.7,
            anisotropy = 0.8, step_count = 36, color = { 1, 0.8, 0.5 },
          },
          depth_of_field_settings = {
            enabled = true, focus_distance = 7, f_stop = 1.8,
            blade_count = 7, blade_curvature = 0.4, quality = 'high',
          },
          auto_exposure_settings = {
            enabled = true, strength = 0.8, compensation = 0.5,
            min_ev = -6, max_ev = 6, speed_up = 4, speed_down = 2,
          },
          sky_settings = {
            kind = 'physical', sun_direction = { 0.2, 0.8, 0.3 },
            rayleigh_coefficient = 2.4, mie_coefficient = 0.008,
            turbidity = 7, energy = 1.3, refresh = 'interval',
            refresh_interval = 2.5, face_resolution = 256,
            sun_casts_shadows = true, shadow_cascade_count = 3,
            contact_shadows = true, contact_shadow_distance = 0.45,
          },
          highlight_thickness = 5,
        })
        Scene.reset_auto_exposure(entity)
        Scene.invalidate_sky(entity)
      end
    ''');

    await lua.ready(entity);

    final mesh = engine.world.get<SceneMesh3d>(entity);
    final material = engine.world.get<SceneMaterial3d>(entity);
    expect(mesh.primitive, ScenePrimitive.capsule);
    expect((mesh.width, mesh.height, mesh.depth), (2, 3, 1));
    expect(mesh.renderLayer, 4);
    expect(material.kind, SceneMaterialKind.physicallyBased);
    expect(material.color, '#44ccff');
    expect(material.metallic, .7);
    expect(material.emissive, 2.5);
    expect(material.emissiveColor, '#ff8844');
    expect(material.opacity, .8);
    expect(material.alphaMode, SceneAlphaMode.blend);
    expect(material.normalScale, .65);
    expect(material.clearcoat, .9);
    expect(material.specularColor, '#88ccff');
    expect(material.clearcoatNormalScale, Vector2(.4, .7));
    expect(material.transmission, .4);
    expect(material.diffuseTransmissionColor, '#ffeecc');
    expect(material.dispersion, .3);
    expect(material.iridescence, .75);
    expect(material.anisotropy, .6);
    expect(material.lightmapIntensity, 1.8);
    expect(material.lightmapRgbm, isTrue);
    expect(material.spriteBlendMode, SceneSpriteBlendMode.additive);
    expect(material.textures['base_color']?.asset, 'assets/textures/hero.png');
    expect(material.textures['base_color']?.texCoord, 1);
    expect(material.textures['base_color']?.offset, Vector2(.25, .5));
    expect(material.textures['base_color']?.scale, Vector2(2, 3));
    final heroTexture = material.textures['base_color']!;
    expect(heroTexture.sampling.magFilter, SceneTextureFilter3d.nearest);
    expect(heroTexture.sampling.mipFilter, SceneTextureMipFilter3d.nearest);
    expect(
      heroTexture.sampling.addressMode,
      SceneTextureAddressMode3d.clampToEdge,
    );
    expect(heroTexture.atlas?.index, 5);
    expect(heroTexture.atlas?.padding, 2);
    expect(material.textures['emissive']?.renderTarget, 'magic_portal');
    expect(material.textures['normal']?.liveSource, 'camera.front');
    expect(material.parameters['glow'], 3);
    expect(engine.world.get<SceneCamera3d>(entity).fovRadians, .9);
    expect(engine.world.get<SceneAsset3d>(entity).animation, 'run');
    expect(
      engine.world.get<SceneAsset3d>(entity).modelSource,
      'network.courier',
    );
    final animations = engine.world.get<SceneAsset3d>(entity).animations;
    expect(animations, hasLength(2));
    expect(animations.first.name, 'run');
    expect(animations.first.weight, .75);
    expect(animations.first.speed, 1.5);
    expect(animations.last.playing, isFalse);
    expect(animations.last.loop, isFalse);
    expect(engine.world.get<SceneParticle3d>(entity).modules, [
      'gravity',
      'turbulence',
    ]);
    final environment = engine.world.get<SceneEnvironment3d>(entity);
    expect(environment.environmentAsset, 'assets/sky/nebula.exr');
    expect(
      environment.environmentAssetKind,
      SceneEnvironmentAssetKind.equirectangular,
    );
    expect(environment.environmentMaxWidth, 2048);
    expect(environment.environmentShowSkybox, isTrue);
    expect(environment.environmentSkyBlur, .2);
    expect(environment.environmentRotationY, 1.25);
    expect(environment.bloomIntensity, .6);
    expect(environment.temporalAntiAliasing, isTrue);
    expect(environment.toneMapping, SceneToneMapping.agx);
    expect(environment.colorGrading, isTrue);
    expect(environment.brightness, 1.1);
    expect(environment.colorGradingLutAsset, 'assets/luts/moonfall.cube');
    expect(environment.colorGradingLutBlend, .65);
    expect(environment.lift, Vector3(.01, .02, .03));
    expect(environment.bloomThreshold, 1.5);
    expect(environment.skySettings.kind, SceneSkyKind.physical);
    expect(environment.skySettings.sunDirection, Vector3(.2, .8, .3));
    expect(environment.skySettings.rayleighCoefficient, 2.4);
    expect(environment.skySettings.turbidity, 7);
    expect(environment.skySettings.refresh, SceneSkyRefresh.interval);
    expect(
      environment.skySettings.refreshInterval,
      const Duration(milliseconds: 2500),
    );
    expect(environment.skySettings.faceResolution, 256);
    expect(environment.skySettings.shadowCascadeCount, 3);
    expect(environment.skySettings.contactShadows, isTrue);
    expect(environment.skySettings.invalidationRevision, 1);
    expect(environment.bloomScatter, .85);
    expect(environment.lensFlare, isTrue);
    expect(environment.lensFlareGhostCount, 6);
    expect(environment.vignetteIntensity, .35);
    expect(environment.taaJitterSequenceLength, 13);
    expect(environment.taaObjectMotion, isTrue);
    expect(environment.highlightThickness, 5);
    expect(environment.fogSettings.mode, SceneFogMode.exponentialSquared);
    expect(environment.fogSettings.density, .04);
    expect(
      environment.ambientOcclusionSettings.method,
      SceneAoMethod.groundTruth,
    );
    expect(environment.ambientOcclusionSettings.bentNormals, isTrue);
    expect(
      environment.ambientOcclusionSettings.specularMode,
      SceneSpecularAoMode.bentCone,
    );
    expect(
      environment.screenSpaceReflectionsSettings.debugView,
      SceneSsrDebugView.confidence,
    );
    expect(environment.globalIlluminationSettings.probeUpdateBudget, 64);
    expect(
      environment.globalIlluminationSettings.injectionResolution,
      SceneGiInjectionResolution.quarter,
    );
    expect(environment.godRaysSettings.stepCount, 36);
    expect(environment.depthOfFieldSettings.quality, SceneDofQuality.high);
    expect(environment.autoExposureSettings.compensation, .5);
    expect(environment.autoExposureSettings.resetRevision, 1);
  });

  test('Lua authors typed shader-bundle material bindings', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.material(entity, {
          kind = 'shader', asset = 'arcane_materials',
          shader_entry = 'PortalFragment', shader_package = 'node_fx',
          radiance_cube_shader_entry = 'PortalCubeFragment',
          vertex_shader_entry = 'PortalVertex',
          skinned_vertex_shader_entry = 'PortalSkinnedVertex',
          depth_vertex_shader_entry = 'PortalDepthVertex',
          use_environment = true, is_opaque = false,
          scene_inputs = {'opaque_scene_color', 'filtered_scene_color', 'depth'},
          uniform_blocks = { PortalInfo = {1, 2, 3, 4} },
          textures = { noise_map = { asset = 'assets/noise.ktx2' } },
        })
      end
    ''');

    await lua.ready(entity);

    final material = engine.world.get<SceneMaterial3d>(entity);
    expect(material.kind, SceneMaterialKind.shader);
    expect(material.asset, 'arcane_materials');
    expect(material.shaderEntry, 'PortalFragment');
    expect(material.radianceCubeShaderEntry, 'PortalCubeFragment');
    expect(material.vertexShaderEntry, 'PortalVertex');
    expect(material.skinnedVertexShaderEntry, 'PortalSkinnedVertex');
    expect(material.depthVertexShaderEntry, 'PortalDepthVertex');
    expect(material.shaderPackage, 'node_fx');
    expect(material.useEnvironment, isTrue);
    expect(material.isOpaque, isFalse);
    expect(material.sceneInputs, {
      'opaque_scene_color',
      'filtered_scene_color',
      'depth',
    });
    expect(material.uniformBlocks['PortalInfo'], [1, 2, 3, 4]);
    expect(material.textures['noise_map']?.asset, 'assets/noise.ktx2');
  });

  test('Lua controls imported animation clips as retained ECS state', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.model(entity, {
          path = 'assets/models/hero.glb',
          animations = {
            { name = 'idle', playing = true, time = 0.5 },
          },
        })
        local state = Scene.animation(entity, 'run', {
          playing = true, loop = false, weight = 0.35,
          speed = -1.5, time = 1.25,
        })
        assert(state.name == 'run')
        assert(state.seek_revision == 1)
        Scene.animation(entity, 'run', { replay = true, weight = 0.8 })
        Scene.remove_animation(entity, 'idle')
      end
    ''');

    await lua.ready(entity);

    final animations = engine.world.get<SceneAsset3d>(entity).animations;
    expect(animations, hasLength(1));
    final run = animations.single;
    expect(run.name, 'run');
    expect(run.playing, isTrue);
    expect(run.loop, isFalse);
    expect(run.weight, .8);
    expect(run.speed, -1.5);
    expect(run.seekTime, 0);
    expect(run.seekRevision, 2);
  });

  test(
    'Lua authors reusable transform and morph animation timelines',
    () async {
      final engine = EngineContext();
      final entity = engine.world.create([Transform3(0, 0, 0)]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(entity)
        Scene.model(entity, {
          path = 'assets/models/hero.glb',
          authored_animations = {{
            name = 'breathe', channels = {{
              node = 'Chest', property = 'scale', keys = {
                { time = 0, value = {1, 1, 1} },
                { time = 1, value = {1.05, 1.1, 1.05} },
              },
            }},
          }},
        })
        Scene.define_animation(entity, {
          name = 'emote', channels = {
            { node = '', property = 'rotation', keys = {
              { time = 0, value = {0, 0, 0, 1} },
              { time = 0.5, value = {0, 0.382683, 0, 0.92388} },
            }},
            { node = 'Face', property = 'weights', keys = {
              { time = 0, value = {0, 0} },
              { time = 0.5, value = {1, 0.5} },
            }},
          },
        })
        Scene.animation(entity, 'emote', { playing = true, loop = false })
      end
    ''');

      await lua.ready(entity);
      final asset = engine.world.get<SceneAsset3d>(entity);
      expect(asset.authoredAnimations, hasLength(2));
      final emote = asset.authoredAnimations.last;
      expect(emote.name, 'emote');
      expect(emote.channels, hasLength(2));
      expect(emote.channels.first.property, SceneAnimationProperty3d.rotation);
      expect(emote.channels.last.property, SceneAnimationProperty3d.weights);
      expect(emote.channels.last.values.last, [1, .5]);
      expect(asset.animations.single.name, 'emote');

      await lua.load('''
      function update(entity, delta)
        Scene.define_animation(entity, {
          name = 'emote', channels = {{ property = 'translation', keys = {
            { time = 0, value = {0, 0, 0} },
            { time = 2, value = {4, 0, 0} },
          }}},
        })
        Scene.remove_defined_animation(entity, 'breathe')
      end
    ''');
      await lua.update(entity, 1 / 60);
      expect(asset.authoredAnimations, hasLength(1));
      expect(asset.authoredAnimations.single.revision, 1);
      expect(asset.authoredAnimations.single.channels.single.times.last, 2);
    },
  );

  test('Lua controls and inspects named nodes in imported models', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final registry = SceneModelNodeRegistry()
      ..replace(entity.id, [
        SceneModelNodeState3d(
          path: '0/1',
          namePath: 'Hero/Armature/Hand.R',
          name: 'Hand.R',
          parentPath: '0',
          visible: true,
          position: Vector3(1, 2, 3),
          rotation: Quaternion.identity(),
          scale: Vector3.all(1),
          worldPosition: Vector3(4, 5, 6),
          morphTargetNames: const ['smile'],
          morphWeights: const [.25],
        ),
      ]);
    engine.resources.insert(registry);
    engine.resources.insert(
      SceneModelVariantRegistry()..replace(
        entity.id,
        const SceneModelVariantState3d(
          available: ['moonlit', 'damaged'],
          selected: 'moonlit',
        ),
      ),
    );
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.model(entity, {
          path = 'assets/models/hero.glb',
          node_overrides = {
            ['Armature/Hand.L'] = { visible = false },
          },
        })
        Scene.model_node(entity, '0/1', {
          position = { x = 2, y = 3, z = 4 },
          rotation_euler = { x = 0, y = 1.57, z = 0 },
          scale = { 1.2, 1.2, 1.2 }, morph_weights = { 1, 0.5 },
        })
        local hand = Scene.model_node_state(entity, 'Hand.R')
        assert(hand.path == '0/1')
        assert(hand.world_position.y == 5)
        assert(#Scene.model_nodes(entity) == 1)
        local variants = Scene.material_variant_state(entity)
        assert(variants.loaded and #variants.available == 2)
        assert(variants.selected == 'moonlit')
        local changed = Scene.material_variant(entity, 'damaged')
        assert(changed.requested == 'damaged')
        local reset = Scene.reset_material_variant(entity)
        assert(reset.requested == nil)
        Scene.material_variant(entity, 'moonlit')
        Scene.remove_model_node_override(entity, 'Armature/Hand.L')
      end
    ''');

    await lua.ready(entity);
    final asset = engine.world.get<SceneAsset3d>(entity);
    expect(asset.nodeOverrides, hasLength(1));
    final override = asset.nodeOverrides['0/1']!;
    expect(override.position, Vector3(2, 3, 4));
    expect(override.scale, Vector3.all(1.2));
    expect(override.morphWeights, [1, .5]);
    expect(override.rotation, isNotNull);
    expect(asset.materialVariant, 'moonlit');
  });

  test('Lua authors arbitrary dynamic mesh buffers and attributes', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Scene.procedural_mesh(entity, {
          positions = {0,0,0, 1,0,0, 0,1,0},
          tex_coords = {0,0, 1,0, 0,1},
          colors = {1,0,0,1, 0,1,0,1, 0,0,1,1},
          indices = {0,1,2}, topology = 'triangles', dynamic = true,
          render_layer = 16,
          attributes = {
            triangle_seed = {components = 1, data = {0.2, 0.2, 0.2}},
          },
          morph_targets = {
            {
              name = 'inflate', default_weight = 0.1,
              position_deltas = {0,0,0, 0.2,0,0, 0,0.2,0},
            },
          },
          morph_weights = {0.75},
        })
      end
    ''');

    await lua.ready(entity);

    final mesh = engine.world.get<SceneProceduralMesh3d>(entity);
    expect(mesh.positions, hasLength(9));
    expect(mesh.texCoords, hasLength(6));
    expect(mesh.colors, hasLength(12));
    expect(mesh.indices, [0, 1, 2]);
    expect(mesh.dynamic, isTrue);
    expect(mesh.renderLayer, 16);
    expect(mesh.attributes['triangle_seed']?.components, 1);
    expect(mesh.attributes['triangle_seed']?.data, [0.2, 0.2, 0.2]);
    expect(mesh.morphTargets.single.name, 'inflate');
    expect(mesh.morphTargets.single.defaultWeight, .1);
    expect(mesh.morphWeights, [.75]);
  });

  test(
    'Lua behavior can mutate an entity through the restricted bridge',
    () async {
      final engine = EngineContext();
      final entity = engine.world.create([Transform3(1, 0, 2)]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function fixed_update(entity, delta)
        entity_set_position(entity, entity_get_x(entity) + delta, 0, entity_get_z(entity))
      end
    ''');

      await lua.fixedUpdate(entity, .5);

      expect(engine.world.get<Transform3>(entity).x, 1.5);
    },
  );

  test('Lua behavior owns exported properties, groups, and timers', () async {
    final engine = EngineContext();
    final entity = engine.world.create([
      Transform3(1, 0, 2),
      ScriptProperties({'mood': 'asleep'}),
      ScriptGroups(['enemies']),
    ]);
    final signals = <LuaSignal>[];
    final lua = LuaBehaviorRuntime(engine, emitSignal: signals.add);
    await lua.load('''
      function ready(entity)
        entity_set_property(entity, 'mood', 'awake')
        entity_add_to_group(entity, 'flying')
        set_timer('howl', 0.1, false)
      end

      function timeout(entity, name)
        entity_set_property(entity, 'last_timer', name)
        emit_signal(entity, 'howled', entity_get_property(entity, 'mood'))
      end
    ''');

    await lua.ready(entity);
    await lua.fixedUpdate(entity, .2);

    final properties = engine.world.get<ScriptProperties>(entity).values;
    expect(properties['mood'], 'awake');
    expect(properties['last_timer'], 'howl');
    expect(engine.world.get<ScriptGroups>(entity).values, contains('flying'));
    expect(signals.single.name, 'howled');
    expect(signals.single.payload, 'awake');
  });

  test('Lua can inspect components and query entity groups', () async {
    final engine = EngineContext();
    final entity = engine.world.create([
      Transform3(1, 0, 2),
      ScriptProperties(),
      ScriptGroups(['enemies']),
    ]);
    engine.world.create([
      Transform3(4, 0, 2),
      ScriptGroups(['enemies']),
    ]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        entity_set_property(entity, 'enemy_count', group_count('enemies'))
        entity_set_property(entity, 'has_transform', entity_has_component(entity, 'transform'))
        entity_set_property(entity, 'nearest', group_nearest('enemies', 0, 2))
      end
    ''');

    await lua.ready(entity);

    final properties = engine.world.get<ScriptProperties>(entity).values;
    expect(properties['enemy_count'], 2);
    expect(properties['has_transform'], isTrue);
    expect(properties['nearest'], entity.id);
  });

  test('Lua preserves generational entity ids beyond 32 bits', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final stale = engine.world.create();
    engine.world.destroy(stale);
    final replacement = engine.world.create();
    expect(replacement.id, greaterThan(0xFFFFFFFF));

    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        assert($stale ~= $replacement)
        assert(not World.exists($stale))
        assert(World.exists($replacement))
        entity_set_property(entity, 'replacement', $replacement)
      end
    ''');

    await lua.ready(root);

    expect(
      engine.world.get<ScriptProperties>(root).values['replacement'],
      replacement.id,
    );
  });

  test('Lua creates and animates procedural drawing components', () async {
    final engine = EngineContext();
    final entity = engine.world.create([Transform3(0, 0, 0)]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        entity_add_component(entity, 'drawings')
        draw_sphere(entity, 'aura', 0, 0.2, 0, 0.5, '#31e7ff')
        drawing_set_animation(entity, 'aura', 'pulse', 4, 0.2)
        draw_box(entity, 'rune', 0, 0.8, 0, 0.1, 0.3, 0.1, '#b35cff')
      end
    ''');

    await lua.ready(entity);

    final drawings = engine.world.get<ScriptDrawings>(entity).values;
    expect(drawings.keys, containsAll(['aura', 'rune']));
    expect(drawings['aura']!.shape, ScriptPrimitiveShape.sphere);
    expect(drawings['aura']!.animation, 'pulse');
    expect(drawings['aura']!.animationSpeed, 4);
    expect(drawings['rune']!.shape, ScriptPrimitiveShape.box);
  });

  test('Lua creates, updates, and removes HUD components', () async {
    final engine = EngineContext();
    final root = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(root)
        entity_add_component(root, 'hud')
        hud_label(root, 'score', 'SCORE 00100', 'top_right', 20, 20, '#ffffff', 14)
        hud_bar(root, 'power', 3, 7, 'top_right', 20, 60, '#b35cff', 220, 8)
      end
    ''');

    await lua.ready(root);

    final hud = engine.world.get<ScriptHud>(root);
    expect(hud.elements['score']!.text, 'SCORE 00100');
    expect(hud.elements['score']!.anchor, 'top_right');
    expect(hud.elements['power']!.value, 3);
    expect(hud.elements['power']!.maximum, 7);
    expect(hud.elements['power']!.width, 220);
  });

  test('Lua instantiates prefabs into the scene tree at runtime', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('wisp', function(entity)
        draw_sphere(entity, 'core', 0, 0.28, 0, 0.16, '#31e7ff')
        Node.add_component(entity, 'guide', { role = 'pathfinder' })
      end)
      Prefab.define('bolt', function(entity)
        Node.add_component(entity, 'projectile', { damage = 2, hurts_player = true })
      end)

      function ready(root)
        local wisp = instantiate('wisp', '/root/effects/guide', 3, 0.2, 7)
        local bolt = instantiate('bolt', '/root/projectiles/test', 2, 0.2, 2)
        entity_set_velocity(bolt, 1, 0, -2, 4)
        entity_set_property(wisp, 'purpose', 'guide')
        entity_set_property(root, 'spawned', #get_nodes_in_group('script_spawned'))
        entity_set_property(root, 'wisp', get_node('/root/effects/guide'))
      end
    ''');

    await lua.ready(root);

    final wisp = tree.getNode('/root/effects/guide')!;
    expect(engine.world.get<Transform3>(wisp).x, 3);
    expect(engine.world.get<Transform3>(wisp).z, 7);
    expect(engine.world.get<ScriptProperties>(wisp).values['purpose'], 'guide');
    expect(engine.world.get<ScriptDrawings>(wisp).values, contains('core'));
    expect(
      engine.world.get<ScriptGroups>(wisp).values,
      contains('script_spawned'),
    );
    expect(engine.world.get<ScriptProperties>(root).values['spawned'], 2);
    expect(engine.world.get<ScriptProperties>(root).values['wisp'], wisp.id);
    final bolt = tree.getNode('/root/projectiles/test')!;
    expect(
      engine.world.get<ScriptComponents>(bolt).values['projectile']?['damage'],
      2,
    );
    expect(engine.world.get<ScriptVelocity>(bolt).z, -2);
    expect(engine.world.get<ScriptVelocity>(bolt).remainingSeconds, 4);
  });

  test(
    'Lua data prefabs inherit, override, inspect, and compose children',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final tree = SceneTree()..register('/root', root);
      final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
      await lua.load('''
      Component.define('stats', { health = 10, damage = 1 })

      Prefab.define('drone', {
        components = {
          stats = { health = 20 },
          groups = { values = { 'enemy', 'flying' } },
          properties = { role = 'scout' },
        },
        setup = function(entity)
          entity_set_property(entity, 'configured', true)
        end,
      })
      Prefab.define('wing', {
        components = {
          stats = { health = 4, damage = 0 },
          properties = { role = 'attachment' },
        },
      })
      Prefab.define('elite_drone', {
        extends = 'drone',
        components = {
          stats = { damage = 8 },
          properties = { rank = 'elite' },
        },
        children = {
          { prefab = 'wing', name = 'left_wing', x = -1 },
          { prefab = 'wing', name = 'right_wing', x = 1 },
        },
      })

      function ready(root)
        local snapshot = Prefab.inspect('elite_drone')
        snapshot.components.stats.damage = 999
        local drone = Prefab.instantiate(
          'elite_drone', '/root/drone', 3, 2, 1,
          { stats = { health = 75 } }
        )
        entity_set_property(root, 'drone', drone)
        entity_set_property(root, 'prefabs', table.concat(Prefab.names(), ','))
        local instance = Prefab.instance(drone)
        entity_set_property(root, 'tracked_wings', #Prefab.instances('wing'))
        entity_set_property(root, 'left_wing', instance.children.left_wing)
      end
    ''');

      await lua.ready(root);
      engine.world.flush();

      final drone = tree.getNode('/root/drone')!;
      expect(engine.world.get<Transform3>(drone), isA<Transform3>());
      expect(engine.world.get<Transform3>(drone).x, 3);
      expect(
        engine.world.getRuntime(
          drone,
          const RuntimeComponentKey('node.lua', 'stats'),
        ),
        {'health': 75, 'damage': 8},
      );
      expect(
        engine.world.get<ScriptGroups>(drone).values,
        containsAll(['enemy', 'flying', 'script_spawned', 'elite_drone']),
      );
      expect(
        engine.world.get<ScriptProperties>(drone).values,
        containsPair('role', 'scout'),
      );
      expect(
        engine.world.get<ScriptProperties>(drone).values,
        containsPair('rank', 'elite'),
      );
      expect(
        engine.world.get<ScriptProperties>(drone).values,
        containsPair('configured', true),
      );

      final leftWing = tree.getNode('/root/drone/left_wing')!;
      final rightWing = tree.getNode('/root/drone/right_wing')!;
      expect(engine.world.get<Parent>(leftWing).entity, drone);
      expect(engine.world.get<Parent>(rightWing).entity, drone);
      expect(engine.world.get<Transform3>(leftWing).x, 2);
      expect(engine.world.get<Transform3>(rightWing).x, 4);
      expect(
        engine.world.get<ScriptProperties>(root).values['prefabs'],
        'drone,elite_drone,wing',
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['tracked_wings'],
        2,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['left_wing'],
        leftWing.id,
      );
    },
  );

  test(
    'Lua prefab variants diff and propagate without erasing overrides',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final tree = SceneTree()..register('/root', root);
      final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
      await lua.load('''
      Component.define('stats', { health = 10, damage = 1, armor = 0 })
      Prefab.define('unit', {
        components = { stats = { health = 20, damage = 2 } },
      })
      Prefab.define_variant('elite', 'unit', {
        components = { stats = { health = 30 } },
      })

      function ready(root)
        local customized = Prefab.instantiate(
          'elite', '/root/customized', 0, 0, 0,
          { stats = { health = 50 } }
        )
        local inherited = Prefab.instantiate('elite', '/root/inherited', 1, 0, 0)
        Node.set_value(customized, 'stats', 'damage', 9)

        Prefab.define('unit', {
          components = { stats = { health = 25, damage = 4, armor = 7 } },
        })
        local before = Prefab.instance(customized)
        local changes = Prefab.diff(customized)
        local updated = Prefab.propagate('unit')
        local after = Prefab.instance(customized)
        local variants = Prefab.variants('unit')

        entity_set_property(root, 'customized', customized)
        entity_set_property(root, 'inherited', inherited)
        entity_set_property(root, 'was_stale', before.stale)
        entity_set_property(root, 'is_stale', after.stale)
        entity_set_property(root, 'had_stats_diff', changes.components.stats ~= nil)
        entity_set_property(root, 'updated_count', #updated)
        entity_set_property(root, 'variant', variants[1])
        entity_set_property(root, 'tracked_count', #Prefab.instances('elite'))
      end
    ''');

      await lua.ready(root);

      const stats = RuntimeComponentKey('node.lua', 'stats');
      final properties = engine.world.get<ScriptProperties>(root).values;
      final customized = Entity(properties['customized']! as int);
      final inherited = Entity(properties['inherited']! as int);
      expect(engine.world.getRuntime(customized, stats), {
        'health': 50,
        'damage': 9,
        'armor': 7,
      });
      expect(engine.world.getRuntime(inherited, stats), {
        'health': 30,
        'damage': 4,
        'armor': 7,
      });
      expect(properties, containsPair('was_stale', true));
      expect(properties, containsPair('is_stale', false));
      expect(properties, containsPair('had_stats_diff', true));
      expect(properties, containsPair('updated_count', 2));
      expect(properties, containsPair('variant', 'elite'));
      expect(properties, containsPair('tracked_count', 2));
    },
  );

  test('Lua prefab graph validation fails before scene mutation', () async {
    final engine = EngineContext();
    final root = engine.world.create();
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Prefab.define('cycle_a', {
        children = { { prefab = 'cycle_b', name = 'b' } },
      })
      Prefab.define('cycle_b', {
        children = { { prefab = 'cycle_a', name = 'a' } },
      })
      function ready(root)
        Prefab.instantiate('cycle_a', '/root/broken', 0, 0, 0)
      end
    ''');

    await expectLater(lua.ready(root), throwsA(anything));
    expect(engine.world.entityCount, 1);
    expect(tree.hasNode('/root/broken'), isFalse);
  });

  test('Lua loads and hot reloads versioned prefab catalog assets', () async {
    final source = MemoryAssetSource({
      'actors.prefabs.json': utf8.encode('''
        {"version":1,"prefabs":{"scout":{"components":{"stats":{"health":12,"damage":2}}}}}
      '''),
    });
    final engine = EngineContext();
    final app = GameApp(context: engine)
      ..addPlugin(AssetPlugin(source: source));
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Component.define('stats', { health = 1, damage = 1 })
      local catalog_handle = nil
      local phase = 0

      function ready(root)
        local loaded = Prefab.load('actors.prefabs.json')
        catalog_handle = loaded.handle
        local first = Prefab.instantiate('scout', '/root/first', 0, 0, 0)
        entity_set_property(root, 'catalog_version', loaded.version)
        entity_set_property(root, 'catalog_name', loaded.names[1])
        entity_set_property(root, 'first', first)
      end

      function update(root, delta)
        if phase == 0 then
          phase = 1
          local loaded = Prefab.reload(catalog_handle, true)
          local second = Prefab.instantiate('scout', '/root/second', 1, 0, 0)
          entity_set_property(root, 'reloaded_name', loaded.names[1])
          entity_set_property(root, 'second', second)
        elseif phase == 1 then
          phase = 2
          local valid = pcall(Prefab.reload, catalog_handle)
          local third = Prefab.instantiate('scout', '/root/third', 2, 0, 0)
          entity_set_property(root, 'invalid_reload_rejected', not valid)
          entity_set_property(root, 'third', third)
        end
      end
    ''');

    await lua.ready(root);
    final first = tree.getNode('/root/first')!;
    expect(
      engine.world.getRuntime(
        first,
        const RuntimeComponentKey('node.lua', 'stats'),
      ),
      {'health': 12, 'damage': 2},
    );

    source.assets['actors.prefabs.json'] = Uint8List.fromList(
      utf8.encode('''
        {"version":1,"prefabs":{"scout":{"components":{"stats":{"health":20,"damage":7}}}}}
      '''),
    );
    await lua.update(root, 0);

    expect(
      engine.world.getRuntime(
        first,
        const RuntimeComponentKey('node.lua', 'stats'),
      ),
      {'health': 20, 'damage': 7},
    );

    final second = tree.getNode('/root/second')!;
    expect(
      engine.world.getRuntime(
        second,
        const RuntimeComponentKey('node.lua', 'stats'),
      ),
      {'health': 20, 'damage': 7},
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('catalog_version', 1),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('catalog_name', 'scout'),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('reloaded_name', 'scout'),
    );

    source.assets['actors.prefabs.json'] = Uint8List.fromList(
      utf8.encode('''
        {"version":1,"prefabs":{"scout":{"extends":"broken"},"broken":{"extends":"scout"}}}
      '''),
    );
    await lua.update(root, 0);

    final third = tree.getNode('/root/third')!;
    expect(
      engine.world.getRuntime(
        third,
        const RuntimeComponentKey('node.lua', 'stats'),
      ),
      {'health': 20, 'damage': 7},
      reason: 'a rejected catalog reload retains the previous definitions',
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('invalid_reload_rejected', true),
    );
    await app.dispose();
  });

  test(
    'coordinated prefab reload propagates through attached Lua VMs',
    () async {
      final source = MemoryAssetSource({
        'actors.prefabs.json': utf8.encode('''
        {"version":1,"prefabs":{"scout":{"components":{"stats":{"health":12}}}}}
      '''),
      });
      final app = GameApp()
        ..addPlugin(AssetPlugin(source: source))
        ..addPlugin(const HotReloadPlugin())
        ..addPlugin(LuaBehaviorPlugin())
        ..start();
      final root = app.context.world.create([ScriptProperties()]);
      final tree = app.context.resources.get<SceneTree>()
        ..register('/root', root);
      final runtime = LuaBehaviorRuntime(app.context, sceneTree: tree);
      await app.context.resources.get<LuaBehaviorScheduler>().attach(
        entity: root,
        runtime: runtime,
        source: '''
        Component.define('stats', { health = 1 })
        function ready(root)
          Prefab.load('actors.prefabs.json')
          Prefab.instantiate('scout', '/root/first', 0, 0, 0)
        end
        function signal_received(root, name, source, payload)
          if name == 'spawn' then
            Prefab.instantiate('scout', '/root/second', 1, 0, 0)
          end
        end
      ''',
      );
      source.assets['actors.prefabs.json'] = utf8.encode('''
      {"version":1,"prefabs":{"scout":{"components":{"stats":{"health":20}}}}}
    ''');

      await app.context.resources.get<HotReloadCoordinator>().reload([
        HotReloadTarget.asset(
          'actors.prefabs.json',
          kind: HotReloadKind.prefab,
        ),
      ]);
      await runtime.signalReceived(
        root,
        LuaSignal(name: 'spawn', source: root.id),
      );
      app.context.world.flush();

      const stats = RuntimeComponentKey('node.lua', 'stats');
      expect(
        app.context.world.getRuntime(tree.getNode('/root/first')!, stats),
        {'health': 20},
      );
      expect(
        app.context.world.getRuntime(tree.getNode('/root/second')!, stats),
        {'health': 20},
      );
      await app.dispose();
    },
  );

  test('coordinated script reload waits for behavior replacement', () async {
    String script(int version) =>
        '''
      function ready(entity)
        entity_set_property(entity, 'script_version', $version)
      end
    ''';
    final source = MemoryAssetSource({'behavior.lua': utf8.encode(script(1))});
    final app = GameApp()
      ..addPlugin(AssetPlugin(source: source))
      ..addPlugin(const HotReloadPlugin())
      ..addPlugin(LuaBehaviorPlugin())
      ..start();
    final entity = app.context.world.create([
      ScriptProperties(),
      const LuaBehaviorScript.asset('behavior.lua'),
    ]);
    final attachments = app.context.resources.get<LuaBehaviorAttachments>();
    await attachments.synchronize(app.context);
    expect(
      app.context.world.get<ScriptProperties>(entity).values['script_version'],
      1,
    );
    source.assets['behavior.lua'] = utf8.encode(script(2));

    await app.context.resources.get<HotReloadCoordinator>().reload([
      HotReloadTarget.asset('behavior.lua', kind: HotReloadKind.script),
    ]);

    expect(
      app.context.world.get<ScriptProperties>(entity).values['script_version'],
      2,
    );
    await app.dispose();
  });

  test(
    'invalid coordinated script reload preserves asset and behavior',
    () async {
      const valid = '''
      function ready(entity)
        entity_set_property(entity, 'ready', true)
      end
      function update(entity, delta)
        entity_set_property(entity, 'ticks',
          (entity_get_property(entity, 'ticks') or 0) + 1)
      end
    ''';
      final source = MemoryAssetSource({'behavior.lua': utf8.encode(valid)});
      final app = GameApp()
        ..addPlugin(AssetPlugin(source: source))
        ..addPlugin(const HotReloadPlugin())
        ..addPlugin(LuaBehaviorPlugin())
        ..start();
      final entity = app.context.world.create([
        ScriptProperties(),
        const LuaBehaviorScript.asset('behavior.lua'),
      ]);
      await app.context.resources.get<LuaBehaviorAttachments>().synchronize(
        app.context,
      );
      source.assets['behavior.lua'] = utf8.encode('function broken(');

      await expectLater(
        app.context.resources.get<HotReloadCoordinator>().reload([
          HotReloadTarget.asset('behavior.lua', kind: HotReloadKind.script),
        ]),
        throwsA(isA<HotReloadFailure>()),
      );

      final assets = app.context.resources.get<AssetServer>();
      final handle = assets.load<TextAsset>('behavior.lua');
      expect(assets.get(handle)?.text, valid);
      app.update(1 / 60);
      await app.context.resources.get<LuaBehaviorScheduler>().idle;
      expect(
        app.context.world.get<ScriptProperties>(entity).values['ticks'],
        1,
      );
      await app.dispose();
    },
  );

  test('Lua command-buffers data prefab hierarchies from systems', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final tree = SceneTree()..register('/root', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      Component.define('stats', { health = 1 })
      Prefab.define('sensor', {
        components = {
          stats = { health = 3 },
          groups = { values = { 'attachment' } },
        },
      })
      Prefab.define('robot', {
        components = {
          stats = { health = 20 },
          groups = { values = { 'actor' } },
        },
        children = {
          { prefab = 'sensor', name = 'sensor', x = 0.5 },
        },
      })
      Prefab.define('imperative_robot', {
        extends = 'robot',
        setup = function(entity) entity_set_property(entity, 'ready', true) end,
      })

      App.add_system('spawn_robot', 'update', {
        run_if = Condition.once(),
      }, function(root, delta)
        local safe = pcall(
          Prefab.spawn, 'imperative_robot', '/root/unsafe', 0, 0, 0
        )
        local robots = Prefab.spawn_batch({
          {
            name = 'robot', path = '/root/robots/alpha', x = 4, y = 2, z = 1,
            components = { stats = { health = 35 } },
          },
          { name = 'robot', path = '/root/robots/beta', x = 8, y = 2, z = 1 },
        })
        entity_set_property(root, 'robot', robots[1])
        entity_set_property(root, 'robot_beta', robots[2])
        entity_set_property(root, 'setup_spawn_rejected', not safe)
        entity_set_property(root, 'reserved_before_flush',
          not World.exists(robots[1]) and not World.exists(robots[2]))
        entity_set_property(root, 'path_absent_before_flush',
          get_node('/root/robots/alpha') == 0 and
          get_node('/root/robots/beta') == 0)
      end)
    ''');

    await lua.update(root, 0);
    final robotId =
        engine.world.get<ScriptProperties>(root).values['robot']! as int;
    final robot = Entity(robotId);
    final beta = Entity(
      engine.world.get<ScriptProperties>(root).values['robot_beta']! as int,
    );
    expect(engine.world.isAlive(robot), isFalse);
    expect(engine.world.isAlive(beta), isFalse);
    expect(tree.hasNode('/root/robots/alpha'), isFalse);
    expect(tree.hasNode('/root/unsafe'), isFalse);

    engine.world.flush();

    expect(engine.world.isAlive(robot), isTrue);
    expect(engine.world.isAlive(beta), isTrue);
    expect(tree.getNode('/root/robots/alpha'), robot);
    expect(tree.getNode('/root/robots/beta'), beta);
    expect(
      engine.world.getRuntime(
        robot,
        const RuntimeComponentKey('node.lua', 'stats'),
      ),
      {'health': 35},
    );
    expect(
      engine.world.get<ScriptGroups>(robot).values,
      containsAll(['actor', 'script_spawned', 'robot']),
    );
    final sensor = tree.getNode('/root/robots/alpha/sensor')!;
    expect(engine.world.get<Parent>(sensor).entity, robot);
    expect(engine.world.get<Transform3>(sensor).x, 4.5);
    final betaSensor = tree.getNode('/root/robots/beta/sensor')!;
    expect(engine.world.get<Parent>(betaSensor).entity, beta);
    expect(engine.world.get<Transform3>(betaSensor).x, 8.5);
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('reserved_before_flush', true),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('path_absent_before_flush', true),
    );
    expect(
      engine.world.get<ScriptProperties>(root).values,
      containsPair('setup_spawn_rejected', true),
    );
  });

  test('Godot-like Lua API creates and queries game components', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(root)
        Node.add_component(root, 'dialogue', { speaker = 'Oracle', line = 3 })
        Node.set_value(root, 'dialogue', 'mood', 'ominous')
        entity_set_property(root, 'found', #SceneTree.get_nodes_with_component('dialogue'))
        entity_set_property(root, 'speaker', Node.get_value(root, 'dialogue', 'speaker'))
      end
    ''');

    await lua.ready(root);

    final component = engine.world
        .get<ScriptComponents>(root)
        .values['dialogue']!;
    expect(component, containsPair('mood', 'ominous'));
    expect(engine.world.get<ScriptProperties>(root).values['found'], 1);
    expect(
      engine.world.get<ScriptProperties>(root).values['speaker'],
      'Oracle',
    );
  });

  test('Lua controls door and trap components', () async {
    final engine = EngineContext();
    final root = engine.world.create([ScriptProperties()]);
    final door = engine.world.create([DoorTag(), ScriptProperties()]);
    final trap = engine.world.create([TrapTag(), ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(root)
        door_set_open(${door.id}, true)
        trap_set_active(${trap.id}, false)
        entity_set_property(root, 'door_open', door_is_open(${door.id}))
      end
    ''');

    await lua.ready(root);

    expect(engine.world.get<DoorTag>(door).open, isTrue);
    expect(engine.world.get<TrapTag>(trap).active, isFalse);
    expect(
      engine.world.get<ScriptProperties>(root).values['door_open'],
      isTrue,
    );
  });

  test('Lua creates, updates, and clears particle emitters', () async {
    final engine = EngineContext();
    final entity = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        particle_emitter(entity, 'aura', 24, 1.2, 2.5, 0.05, '#31e7ff', 'orbit')
        particle_emitter(entity, 'too_many', 999, 2, 1, 0.1, '#ffffff', 'burst')
        particle_emitter(entity, 'flash', 8, 1, 3, 0.05, '#ffffff', 'burst', 0.4)
        particle_remove(entity, 'too_many')
      end
    ''');

    await lua.ready(entity);

    final particles = engine.world.get<ScriptParticleEmitters>(entity).values;
    expect(particles, hasLength(2));
    expect(particles['aura']!.count, 24);
    expect(particles['aura']!.radius, 1.2);
    expect(particles['aura']!.speed, 2.5);
    expect(particles['aura']!.pattern, 'orbit');
    expect(particles['flash']!.remainingSeconds, 0.4);
  });

  test('Lua authors and recursively destroys entity hierarchies', () async {
    final engine = EngineContext();
    final root = engine.world.create();
    final child = engine.world.create();
    final grandchild = engine.world.create();
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Node.set_parent($child, $root)
        Node.set_parent($grandchild, $child)
      end

      function update(entity)
        assert(Node.parent($child) == $root)
        assert(Node.parent($grandchild) == $child)
        local children = Node.children($root)
        assert(#children == 1 and children[1] == $child)
        Commands.despawn_recursive($root)
      end
    ''');

    await lua.ready(root);
    engine.world.flush();
    expect(engine.world.get<Parent>(child).entity, root);
    expect(engine.world.get<Parent>(grandchild).entity, child);

    await lua.update(root, 1 / 60);
    engine.world.flush();

    expect(engine.world.isAlive(root), isFalse);
    expect(engine.world.isAlive(child), isFalse);
    expect(engine.world.isAlive(grandchild), isFalse);
  });

  test('Lua archives and clones portable entity hierarchies', () async {
    final engine = EngineContext();
    final tree = SceneTree();
    final root = engine.world.create([
      Transform3(1, 2, 3),
      ScriptProperties({'name': 'source'}),
      ScriptGroups(['saveable']),
      ScriptComponents({
        'health': {'current': 7},
      }),
    ]);
    final child = engine.world.create([
      Transform3(4, 5, 6),
      ScriptComponents({
        'loot': {'kind': 'moon'},
      }),
    ]);
    tree
      ..register('/root/source', root)
      ..register('/root/source/child', child);
    setParentInWorld(engine.world, child, root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      function ready(entity)
        Component.define('quest_state', { stage = 1, active = true })
        Node.add_component($child, 'quest_state', {
          stage = 4,
          active = false,
        })
        local archive = SceneArchive.decode(SceneArchive.encode(
          SceneArchive.capture({ $root, $child })
        ))
        local clones = SceneArchive.restore(archive, {
          path_prefix = '/root/copy',
        })
        entity_set_property(entity, 'clone_root', clones[1])
        entity_set_property(entity, 'clone_child', clones[2])
      end
    ''');

    await lua.ready(root);

    final properties = engine.world.get<ScriptProperties>(root).values;
    final cloneRoot = Entity((properties['clone_root'] as num).toInt());
    final cloneChild = Entity((properties['clone_child'] as num).toInt());
    expect(tree.getNode('/root/copy/source'), cloneRoot);
    expect(tree.getNode('/root/copy/source/child'), cloneChild);
    expect(engine.world.get<Parent>(cloneChild).entity, cloneRoot);
    expect(engine.world.get<Transform3>(cloneChild).z, 6);
    expect(
      engine.world.get<ScriptComponents>(cloneChild).values['loot']?['kind'],
      'moon',
    );
    expect(
      engine.world.getRuntime(
        cloneChild,
        const RuntimeComponentKey('node.lua', 'quest_state'),
      ),
      {'stage': 4, 'active': false},
    );
  });

  test('Lua owns incremental save slots without Dart game glue', () async {
    final engine = EngineContext();
    final tree = SceneTree();
    final root = engine.world.create([
      ScriptProperties({'chapter': 4}),
    ]);
    tree.register('/root/hero', root);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      function ready(entity)
        local first = SaveGame.save('campaign', { entity })
        assert(first.revision == 1)
        entity_set_property(entity, 'chapter', 9)
        local second = SaveGame.save('campaign', { entity })
        assert(second.revision == 2 and second.increment_count == 1)

        local portable = SaveGame.export('campaign')
        assert(SaveGame.remove('campaign'))
        SaveGame.import('restored', portable)
        local slots = SaveGame.slots()
        assert(#slots == 1 and slots[1].name == 'restored')
        local entities = SaveGame.restore('restored', {
          path_prefix = '/root/checkpoint',
        })
        entity_set_property(entity, 'loaded_entity', entities[1])
      end
    ''');

    await lua.ready(root);

    final values = engine.world.get<ScriptProperties>(root).values;
    final restored = Entity((values['loaded_entity']! as num).toInt());
    expect(engine.world.get<ScriptProperties>(restored).values['chapter'], 9);
    expect(tree.getNode('/root/checkpoint/hero'), restored);
  });

  test(
    'plugins expose native ECS components through generic Lua APIs',
    () async {
      final engine = EngineContext();
      final binding = ReflectedNativeComponent<_NativeHealth>(
        name: 'native_health',
        schema: const {
          'defaults': {'current': 10, 'maximum': 10},
          'fields': {
            'current': {'type': 'integer', 'min': 0},
            'maximum': {'type': 'integer', 'min': 1},
          },
          'allow_extra': false,
        },
        encoder: (health) => {
          'current': health.current,
          'maximum': health.maximum,
        },
        decoder: (value) {
          final data = value! as Map<Object?, Object?>;
          return _NativeHealth(
            (data['current']! as num).toInt(),
            (data['maximum']! as num).toInt(),
          );
        },
      );
      engine.resources.get<NativeComponentBindingRegistry>().register(binding);
      expect(
        engine.resources.get<SceneArchiveCodecRegistry>().byName(
          'native_health',
        ),
        same(binding),
      );
      final entity = engine.world.create([
        ScriptComponents({
          'status': {'active': true},
        }),
      ]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(entity)
        assert(Component.has('native_health'))
        assert(Component.schema('native_health').allow_extra == false)
        Commands.add(entity, 'native_health', { current = 7, maximum = 12 })
        assert(not World.has(entity, 'native_health'))
        local spawned = Commands.spawn({
          native_health = { current = 3, maximum = 8 },
          loot = { kind = 'moon_key' },
        })
        assert(not entity_is_alive(spawned))
        assert(not World.exists(spawned))
        assert(#World.components(spawned) == 0)
        assert(World.inspect(spawned) == nil)
        Commands.add(spawned, 'status', { active = true })
        spawned_entity = spawned
        entity_set_property(entity, 'spawned', spawned)
        for _, candidate in ipairs(World.query('native_health')) do
          assert(candidate ~= spawned)
        end
      end
      function update(entity)
        assert(World.has(entity, 'native_health'))
        assert(World.get(entity, 'native_health').current == 7)
        assert(World.exists(entity))
        local names = World.components(entity)
        assert(#names == 3)
        assert(names[1] == 'native_health')
        assert(names[2] == 'properties')
        assert(names[3] == 'status')
        local snapshot = World.inspect(entity)
        assert(snapshot.native_health.current == 7)
        assert(snapshot.native_health.maximum == 12)
        assert(snapshot.properties.spawned == spawned_entity)
        assert(snapshot.status.active == true)
        local matches = World.query('native_health')
        assert(#matches == 2)
        assert(matches[1] == entity and matches[2] == spawned_entity)
        local health_entities = 0
        for _, layout in ipairs(World.archetypes()) do
          if layout.active then
            for _, component in ipairs(layout.components) do
              if component == 'native_health' then
                health_entities = health_entities + layout.entities
              end
            end
          end
        end
        assert(health_entities == 2)
        local additions = World.query_changes({ added = { 'native_health' } }, {
          world_tick = 0,
        })
        assert(#additions.entities == 2)
        assert(additions.entities[1] == entity)
        assert(additions.entities[2] == spawned_entity)
        Node.set_value(entity, 'native_health', 'current', 5)
        Commands.remove(entity, 'native_health')
        assert(World.has(entity, 'native_health'))
      end
    ''');

      await lua.ready(entity);
      expect(engine.world.has<_NativeHealth>(entity), isFalse);
      engine.world.flush();
      expect(engine.world.get<_NativeHealth>(entity).current, 7);
      final spawned = Entity(
        (engine.world.get<ScriptProperties>(entity).values['spawned']! as num)
            .toInt(),
      );
      expect(engine.world.isAlive(spawned), isTrue);
      expect(engine.world.get<_NativeHealth>(spawned).current, 3);
      expect(
        engine.world.get<ScriptComponents>(spawned).values,
        containsPair('loot', containsPair('kind', 'moon_key')),
      );
      expect(
        engine.world.get<ScriptComponents>(spawned).values,
        containsPair('status', containsPair('active', true)),
      );
      expect(await lua.reflectedComponentSchemas(), contains('native_health'));

      await lua.update(entity, 1 / 60);
      expect(engine.world.get<_NativeHealth>(entity).current, 5);
      engine.world.flush();
      expect(engine.world.has<_NativeHealth>(entity), isFalse);
    },
  );

  test('Lua delegates native requirements to the world registry', () async {
    final engine = EngineContext();
    final bindings = engine.resources.get<NativeComponentBindingRegistry>();
    bindings
      ..register(
        ReflectedNativeComponent<_NativePosition>(
          name: 'native_position',
          schema: const {
            'defaults': {'x': 0},
          },
          encoder: (value) => {'x': value.x},
          decoder: (raw) {
            final data = raw! as Map<Object?, Object?>;
            return _NativePosition((data['x']! as num).toDouble());
          },
        ),
      )
      ..register(
        ReflectedNativeComponent<_NativeHealth>(
          name: 'native_health',
          schema: const {
            'defaults': {'current': 10, 'maximum': 10},
            'requires': {
              'native_position': {'x': 4},
            },
          },
          encoder: (value) => {
            'current': value.current,
            'maximum': value.maximum,
          },
          decoder: (raw) {
            final data = raw! as Map<Object?, Object?>;
            return _NativeHealth(
              (data['current']! as num).toInt(),
              (data['maximum']! as num).toInt(),
            );
          },
        ),
      );
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(entity)
        Commands.add(entity, 'native_health', { current = 7, maximum = 9 })
      end
      function update(entity)
        Commands.remove(entity, 'native_position')
      end
    ''');

    await lua.ready(root);
    engine.world.flush();
    expect(engine.world.get<_NativePosition>(root).x, 4);
    expect(engine.world.get<_NativeHealth>(root).current, 7);

    await lua.update(root, 1 / 60);
    expect(engine.world.flush, throwsStateError);
    expect(engine.world.has<_NativePosition>(root), isTrue);
  });

  test(
    'Lua required components compose bundles and protect invariants',
    () async {
      final engine = EngineContext();
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      Component.define('position2d', { x = 0, y = 0 })
      Component.define('velocity2d', { x = 0, y = 0 }, {
        requires = { position2d = { x = 4, y = 5 } },
      })
      Component.define('controller', { speed = 1 }, {
        requires = {
          velocity2d = { x = 2 },
          transform = { x = 9, y = 1, z = 0 },
        },
      })

      function ready(root)
        Node.add_component(root, 'position2d', { x = 99, y = 88 })
        Commands.add(root, 'controller', { speed = 8 })
        local spawned = Commands.spawn({ controller = { speed = 3 } })
        local queued = Commands.spawn()
        Commands.add(queued, 'velocity2d', { x = 7 })
        Commands.add(queued, 'controller', { speed = 6 })
        entity_set_property(root, 'required_spawn', spawned)
        entity_set_property(root, 'required_queued', queued)
      end

      function update(root)
        Commands.remove(root, 'position2d')
      end
    ''');

      await lua.ready(root);
      engine.world.flush();
      final rootComponents = engine.world.get<ScriptComponents>(root).values;
      expect(rootComponents['controller'], containsPair('speed', 8));
      expect(rootComponents['velocity2d'], containsPair('x', 2));
      expect(rootComponents['position2d'], containsPair('x', 99));
      expect(rootComponents['position2d'], containsPair('y', 88));
      expect(engine.world.get<Transform3>(root).x, 9);
      final controllerDescriptor = engine.world.runtimeComponentRegistry
          .descriptor(const RuntimeComponentKey('node.lua', 'controller'));
      expect(
        controllerDescriptor?.requires,
        contains(const RuntimeComponentKey('node.lua', 'velocity2d')),
      );
      expect(
        () => engine.world.removeRuntime(
          root,
          const RuntimeComponentKey('node.lua', 'position2d'),
        ),
        throwsStateError,
        reason: 'the invariant is owned by World rather than only this VM',
      );

      final spawned = Entity(
        (engine.world.get<ScriptProperties>(root).values['required_spawn']!
                as num)
            .toInt(),
      );
      final spawnedComponents = engine.world
          .get<ScriptComponents>(spawned)
          .values;
      expect(
        spawnedComponents.keys,
        containsAll(['controller', 'velocity2d', 'position2d']),
      );
      expect(engine.world.get<Transform3>(spawned).y, 1);

      final queued = Entity(
        (engine.world.get<ScriptProperties>(root).values['required_queued']!
                as num)
            .toInt(),
      );
      final queuedComponents = engine.world
          .get<ScriptComponents>(queued)
          .values;
      expect(queuedComponents['velocity2d'], containsPair('x', 7));
      expect(queuedComponents['position2d'], containsPair('x', 4));
      expect(queuedComponents['controller'], containsPair('speed', 6));

      await lua.update(root, 1 / 60);
      expect(engine.world.flush, throwsStateError);
      expect(rootComponents, contains('position2d'));
    },
  );

  test(
    'Lua required component cycles fail before commands are queued',
    () async {
      final engine = EngineContext();
      final lua = LuaBehaviorRuntime(engine);
      await expectLater(
        lua.load('''
          Component.define('cycle_a', {}, { requires = { cycle_b = true } })
          Component.define('cycle_b', {}, { requires = { cycle_a = true } })
        '''),
        throwsStateError,
      );
      expect(engine.world.entityCount, 0);
      expect(engine.world.runtimeComponentRegistry.descriptors, isEmpty);
    },
  );

  test('Lua VMs share one deterministic runtime component universe', () async {
    final engine = EngineContext();
    final first = LuaBehaviorRuntime(engine);
    final identical = LuaBehaviorRuntime(engine);
    final conflicting = LuaBehaviorRuntime(engine);

    await first.load('''
      Component.define('shared_health', { current = 10 }, {
        fields = { current = { type = 'integer', min = 0 } },
        allow_extra = false,
      })
    ''');
    await identical.load('''
      Component.define('shared_health', { current = 10 }, {
        fields = { current = { type = 'integer', min = 0 } },
        allow_extra = false,
      })
    ''');

    await expectLater(
      conflicting.load('''
        Component.define('shared_health', { current = 20 })
      '''),
      throwsStateError,
    );
    expect(engine.world.runtimeComponentRegistry.descriptors, hasLength(1));
    expect(
      engine.world.runtimeComponentRegistry
          .descriptor(const RuntimeComponentKey('node.lua', 'shared_health'))
          ?.defaults,
      {'current': 10},
    );
  });

  test('Lua spawns both gameplay and renderer-native transforms', () async {
    final engine = EngineContext();
    final tree = SceneTree();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      function ready(root)
        assert(Component.has('transform'))
        assert(Component.has('local_transform'))
        local entity = Commands.spawn({
          transform = { x = 1, y = 2, z = 3 },
          local_transform = {
            translation = { x = 4, y = 5, z = 6 },
            rotation = { x = 0, y = 0, z = 0, w = 1 },
            scale = { x = 2, y = 3, z = 4 },
          },
          properties = { label = 'renderer_spawn' },
          groups = { values = { 'renderable', 'saveable' } },
        })
        entity_set_property(root, 'spawned_transform', entity)
      end
      function update(root)
        local entity = entity_get_property(root, 'spawned_transform')
        Node.set_value(entity, 'transform', 'x', 9)
      end
    ''');

    await lua.ready(root);
    engine.world.flush();
    final spawned = Entity(
      (engine.world.get<ScriptProperties>(root).values['spawned_transform']!
              as num)
          .toInt(),
    );
    expect(engine.world.get<Transform3>(spawned).x, 1);
    final local = engine.world.get<LocalTransform>(spawned);
    expect(local.translation, Vector3(4, 5, 6));
    expect(local.scale, Vector3(2, 3, 4));
    expect(
      engine.world.get<ScriptProperties>(spawned).values['label'],
      'renderer_spawn',
    );
    expect(
      engine.world.get<ScriptGroups>(spawned).values,
      containsAll(['renderable', 'saveable']),
    );
    expect(
      engine.world.maybeGet<ScriptComponents>(spawned)?.values,
      isNot(contains('transform')),
    );

    await lua.update(root, 1 / 60);
    expect(engine.world.get<Transform3>(spawned).x, 9);
    final archive = SceneArchive(
      engine.resources.get<SceneArchiveCodecRegistry>(),
    ).capture(engine.world, tree, entities: [spawned]);
    final record =
        (archive['entities']! as List<Object?>).single as Map<String, Object?>;
    expect(record, contains('transform'));
    expect(record, contains('local_transform'));
    expect(record, contains('properties'));
    expect(record, contains('groups'));
    expect(record, isNot(contains('native_components')));
  });

  test('Lua generically authors built-in gameplay components', () async {
    final engine = EngineContext();
    final tree = SceneTree();
    final root = engine.world.create([ScriptProperties()]);
    final lua = LuaBehaviorRuntime(engine, sceneTree: tree);
    await lua.load('''
      function ready(root)
        local entity = Commands.spawn({
          mover = { speed = 7, direction = 'left', requested = 'up' },
          player = {},
          ghost = {},
          door = { open = false },
          key = {},
          trap = { active = true, cooldown = 1.5 },
        })
        entity_set_property(root, 'spawned_gameplay', entity)
      end
      function update(root)
        local entity = entity_get_property(root, 'spawned_gameplay')
        Node.set_value(entity, 'door', 'open', true)
        Node.set_value(entity, 'trap', 'cooldown', 2.25)
      end
    ''');

    await lua.ready(root);
    engine.world.flush();
    final entity = Entity(
      (engine.world.get<ScriptProperties>(root).values['spawned_gameplay']!
              as num)
          .toInt(),
    );
    final mover = engine.world.get<GridMover>(entity);
    expect(mover.speed, 7);
    expect(mover.direction, MoveDirection.left);
    expect(mover.requested, MoveDirection.up);
    expect(engine.world.has<PlayerTag>(entity), isTrue);
    expect(engine.world.has<GhostTag>(entity), isTrue);
    expect(engine.world.has<KeyPickupTag>(entity), isTrue);
    expect(engine.world.get<DoorTag>(entity).open, isFalse);
    expect(engine.world.get<TrapTag>(entity).cooldown, 1.5);

    await lua.update(root, 1 / 60);
    expect(engine.world.get<DoorTag>(entity).open, isTrue);
    expect(engine.world.get<TrapTag>(entity).cooldown, 2.25);

    final archive = SceneArchive(
      engine.resources.get<SceneArchiveCodecRegistry>(),
    ).capture(engine.world, tree, entities: [entity]);
    final record =
        (archive['entities']! as List<Object?>).single as Map<String, Object?>;
    final native = record['native_components']! as Map<String, Object?>;
    expect(
      native.keys,
      containsAll(['mover', 'player', 'ghost', 'door', 'key', 'trap']),
    );

    final restoredEngine = EngineContext();
    // Installing a runtime registers the same portable core bindings in the
    // destination world before archive restoration.
    LuaBehaviorRuntime(restoredEngine, sceneTree: SceneTree());
    final restored = SceneArchive(
      restoredEngine.resources.get<SceneArchiveCodecRegistry>(),
    ).restore(restoredEngine.world, SceneTree(), archive).entities.single;
    expect(restoredEngine.world.get<GridMover>(restored).speed, 7);
    expect(restoredEngine.world.get<DoorTag>(restored).open, isTrue);
    expect(restoredEngine.world.get<TrapTag>(restored).cooldown, 2.25);
    expect(restoredEngine.world.has<PlayerTag>(restored), isTrue);
  });

  test(
    'plugins expose native ECS resources through generic Lua APIs',
    () async {
      final engine = EngineContext();
      engine.resources.get<NativeResourceBindingRegistry>().register(
        ReflectedNativeResource<_NativeSettings>(
          name: 'native_settings',
          schema: const {
            'defaults': {'difficulty': 1, 'title': 'Untitled'},
            'fields': {
              'difficulty': {'type': 'number', 'min': 0},
              'title': {'type': 'string'},
            },
            'allow_extra': false,
          },
          encoder: (value) => {
            'difficulty': value.difficulty,
            'title': value.title,
          },
          decoder: (value) {
            final data = value as Map;
            return _NativeSettings(
              (data['difficulty'] as num).toDouble(),
              data['title'] as String,
            );
          },
        ),
      );
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(root)
        assert(Resource.schema('native_settings').allow_extra == false)
        assert(Resource.registered()[1] == 'native_settings')
        Resource.insert('native_settings', {
          difficulty = 2.5,
          title = 'Moonfall',
        })
        Resource.insert('script_only', { enabled = true })
        local settings = Resource.get('native_settings')
        entity_set_property(root, 'native_title', settings.title)
      end
      function update(root)
        local removed = Resource.remove('native_settings')
        entity_set_property(root, 'removed_difficulty', removed.difficulty)
      end
    ''');

      await lua.ready(root);
      final settings = engine.resources.get<_NativeSettings>();
      expect(settings.difficulty, 2.5);
      expect(settings.title, 'Moonfall');
      expect(
        engine.resources.get<ScriptResources>().contains('script_only'),
        isTrue,
      );
      expect(
        engine.world.get<ScriptProperties>(root).values['native_title'],
        'Moonfall',
      );

      await lua.update(root, 1 / 60);
      expect(engine.resources.contains<_NativeSettings>(), isFalse);
      expect(
        engine.world.get<ScriptProperties>(root).values['removed_difficulty'],
        2.5,
      );
    },
  );

  test('native Lua resources apply defaults and validate fields', () async {
    final engine = EngineContext();
    engine.resources.get<NativeResourceBindingRegistry>().register(
      ReflectedNativeResource<_NativeSettings>(
        name: 'native_settings',
        schema: const {
          'defaults': {'difficulty': 1, 'title': 'Untitled'},
          'fields': {
            'difficulty': {'type': 'number', 'min': 0},
            'title': {'type': 'string'},
          },
          'allow_extra': false,
        },
        encoder: (value) => {
          'difficulty': value.difficulty,
          'title': value.title,
        },
        decoder: (value) {
          final data = value as Map;
          return _NativeSettings(
            (data['difficulty'] as num).toDouble(),
            data['title'] as String,
          );
        },
      ),
    );
    final lua = LuaBehaviorRuntime(engine);
    await lua.load('''
      function ready(root)
        Resource.insert('native_settings', { difficulty = 3 })
      end
    ''');
    await lua.ready(engine.world.create());
    expect(engine.resources.get<_NativeSettings>().title, 'Untitled');

    final invalid = LuaBehaviorRuntime(engine);
    await invalid.load('''
      function ready(root)
        Resource.insert('native_settings', { difficulty = -1, typo = true })
      end
    ''');
    await expectLater(
      invalid.ready(engine.world.create()),
      throwsA(isA<Exception>()),
    );
    expect(engine.resources.get<_NativeSettings>().difficulty, 3);
  });

  test(
    'plugins expose typed events through ordered generic Lua APIs',
    () async {
      final engine = EngineContext();
      engine.resources.get<NativeEventBindingRegistry>().register(
        ReflectedNativeEvent<_NativeDamage>(
          name: 'native_damage',
          schema: const {
            'defaults': {'amount': 1},
            'fields': {
              'amount': {'type': 'integer', 'min': 1},
            },
            'allow_extra': false,
          },
          encoder: (event) => ReflectedEventValue(
            payload: {'amount': event.amount},
            source: event.source,
          ),
          decoder: (payload, source) {
            final data = payload as Map;
            return _NativeDamage(data['amount'] as int, source);
          },
        ),
      );
      final reader = EventReader<_NativeDamage>();
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(root)
        assert(Event.schema('native_damage').allow_extra == false)
        assert(Event.registered()[1] == 'native_damage')
        Event.send('before', { step = 1 }, root)
        Event.send('native_damage', {}, root)
        Event.send('after', { step = 3 }, root)
        local result = Event.read_all({
          'native_damage', 'after', 'before'
        }, {})
        entity_set_property(root, 'event_1', result.events[1].name)
        entity_set_property(root, 'event_2', result.events[2].name)
        entity_set_property(root, 'event_3', result.events[3].name)
        entity_set_property(root, 'damage_amount', result.events[2].payload.amount)
      end
    ''');

      await lua.ready(root);
      final damage = engine.events.read(reader).single;
      expect(damage.amount, 1);
      expect(damage.source, root.id);
      final properties = engine.world.get<ScriptProperties>(root).values;
      expect(
        [properties['event_1'], properties['event_2'], properties['event_3']],
        ['before', 'native_damage', 'after'],
      );
      expect(properties['damage_amount'], 1);
    },
  );

  test(
    'Lua reflection catalog unifies components resources and events',
    () async {
      final engine = EngineContext();
      engine.resources.get<NativeResourceBindingRegistry>().register(
        ReflectedNativeResource<_NativeSettings>(
          name: 'catalog_settings',
          encoder: (value) => {
            'difficulty': value.difficulty,
            'title': value.title,
          },
          decoder: (_) => const _NativeSettings(1, 'Catalog'),
        ),
      );
      engine.resources.get<NativeEventBindingRegistry>().register(
        ReflectedNativeEvent<_NativeDamage>(
          name: 'catalog_damage',
          encoder: (event) => ReflectedEventValue(
            payload: {'amount': event.amount},
            source: event.source,
          ),
          decoder: (_, source) => _NativeDamage(1, source),
        ),
      );
      final root = engine.world.create([ScriptProperties()]);
      final lua = LuaBehaviorRuntime(engine);
      await lua.load('''
      function ready(root)
        local catalog = Reflect.catalog()
        local component_names = Reflect.names('component')
        local resource_names = Reflect.names('resource')
        local event_names = Reflect.names('event')
        assert(#catalog >= 3)
        assert(resource_names[1] == 'catalog_settings')
        assert(event_names[1] == 'catalog_damage')
        assert(Reflect.schema('component', 'transform') ~= nil)
        assert(Reflect.schema('resource', 'catalog_settings') ~= nil)
        assert(Reflect.schema('event', 'catalog_damage') ~= nil)
        entity_set_property(root, 'component_count', #component_names)
      end
    ''');

      await lua.ready(root);
      expect(
        engine.world.get<ScriptProperties>(root).values['component_count'],
        greaterThan(0),
      );
    },
  );
}

class _NativeSettings {
  const _NativeSettings(this.difficulty, this.title);
  final double difficulty;
  final String title;
}

class _NativeDamage {
  const _NativeDamage(this.amount, this.source);
  final int amount;
  final int? source;
}

class _NativeHealth {
  const _NativeHealth(this.current, this.maximum);

  final int current;
  final int maximum;
}

class _NativePosition {
  const _NativePosition(this.x);

  final double x;
}

class _FakeRenderDiagnosticsBackend implements SceneRenderDiagnosticsBackend {
  SceneRenderGraphRequest? request;

  @override
  Future<SceneRenderGraphCapture> capture(
    SceneRenderGraphRequest request,
  ) async {
    this.request = request;
    return const SceneRenderGraphCapture(
      pixelWidth: 1280,
      pixelHeight: 720,
      passes: [
        SceneCapturedPass(
          name: 'opaque',
          index: 0,
          cpuMicroseconds: 37,
          reads: ['depth'],
          writes: ['sceneColor'],
        ),
      ],
      resources: [
        SceneCapturedResource(
          key: 'sceneColor',
          passIndex: 0,
          width: 1280,
          height: 720,
          format: 'rgba16Float',
          sampleCount: 1,
          isTexture: true,
          shaderReadable: true,
          snapshotFailed: false,
          hasSnapshot: false,
          hasThumbnail: true,
        ),
      ],
    );
  }
}

class _FakeEnvironmentAssetBackend implements SceneEnvironmentAssetBackend {
  SceneEnvironmentAssetRequest? request;

  @override
  Future<void> load(SceneEnvironmentAssetRequest request) async {
    this.request = request;
  }

  @override
  SceneEnvironmentAssetState state(SceneEnvironmentAssetRequest request) =>
      this.request?.asset == request.asset
      ? SceneEnvironmentAssetState.loaded
      : SceneEnvironmentAssetState.notLoaded;

  @override
  Object? error(SceneEnvironmentAssetRequest request) => null;
}

class _FakeSceneResourceBackend implements SceneResourceBackend {
  final Set<String> groups = {};
  final List<(SceneGpuAssetKind, String)> loads = [];

  @override
  void createGroup(String name) => groups.add(name);

  @override
  bool hasGroup(String name) => groups.contains(name);

  @override
  Future<void> preload(
    String group,
    SceneGpuAssetKind kind,
    String asset,
  ) async {
    if (!hasGroup(group)) throw StateError('Unknown group');
    loads.add((kind, asset));
  }

  @override
  Future<void> wait(String group) async {}

  @override
  SceneResourceGroupStatus status(String group) => SceneResourceGroupStatus(
    total: loads.length,
    completed: loads.length,
    progress: 1,
    isReady: true,
    failures: const [],
  );

  @override
  Future<bool> release(String group) async => groups.remove(group);

  @override
  SceneMemorySnapshot memoryReport() => const SceneMemorySnapshot(
    totalBytes: 4096,
    categories: [SceneMemoryCategory(name: 'textures', bytes: 4096, count: 1)],
  );

  @override
  Future<void> clearCaches() async => groups.clear();
}

class _FakeCustomEffectsBackend implements SceneCustomEffectsBackend {
  ScenePostEffectSpec? post;
  SceneCustomPassSpec? pass;
  final Map<String, bool> enabled = {};

  @override
  Future<void> setPostEffect(ScenePostEffectSpec spec) async {
    post = spec;
    enabled[spec.id] = spec.enabled;
  }

  @override
  Future<void> setCustomPass(SceneCustomPassSpec spec) async {
    pass = spec;
    enabled[spec.id] = spec.enabled;
  }

  @override
  bool removePostEffect(String id) {
    if (post?.id != id) return false;
    post = null;
    enabled.remove(id);
    return true;
  }

  @override
  bool removeCustomPass(String id) {
    if (pass?.id != id) return false;
    pass = null;
    enabled.remove(id);
    return true;
  }

  @override
  void setEnabled(String id, bool value) => enabled[id] = value;

  @override
  SceneCustomEffectsState state() => SceneCustomEffectsState(
    postEffects: post == null ? const [] : [post!.id],
    customPasses: pass == null ? const [] : [pass!.id],
    loading: const [],
    errors: const {},
  );

  @override
  void clear() {
    post = null;
    pass = null;
    enabled.clear();
  }
}

class _LuaPointerBackend implements ScenePointerBackend {
  _LuaPointerBackend(this.entity);

  final Entity entity;

  @override
  ScenePickHit3d? pointAlong(
    int pointer,
    Vector3 origin,
    Vector3 direction, {
    int layerMask = 0xFFFFFFFF,
    int interactionMask = 0xFFFFFFFF,
    double maxDistance = double.infinity,
  }) => ScenePickHit3d(
    entity: entity,
    point: Vector3(0, 0, 1),
    normal: Vector3(0, 0, -1),
    distance: 1,
    barycentrics: Vector3(1, 0, 0),
    triangleIndex: 0,
    primitiveIndex: 0,
  );

  @override
  void press(int pointer) {}
  @override
  void release(int pointer) {}
  @override
  void cancel(int pointer) {}
  @override
  void scroll(int pointer, Vector2 delta) {}
  @override
  void remove(int pointer) {}
}
