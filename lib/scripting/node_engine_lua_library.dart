import 'package:lualike/library_builder.dart';

typedef NodeLuaCallback = Object? Function(List<Object?> arguments);

/// Marker for engine libraries included in generated editor metadata.
abstract class NodeEngineDocumentedLibrary extends Library {}

/// Documented native API installed into every Node Engine Lua VM.
///
/// It populates globals for compatibility. The higher-level `World`, `Scene`,
/// `HUD`, and `App` Lua tables are built on these documented primitives.
class NodeEngineLuaLibrary extends Library {
  NodeEngineLuaLibrary(this.bindings);

  final Map<String, NodeLuaCallback> bindings;

  @override
  String get name => '';

  @override
  void registerFunctions(LibraryRegistrationContext context) {
    final builder = BuiltinFunctionBuilder(context);
    for (final entry in bindings.entries) {
      final documentation = docs[entry.key] ?? _fallback(entry.key);
      context.define(
        entry.key,
        builder.create((arguments) {
          final result = entry.value(arguments);
          // BuiltinFunction treats a Dart List as multiple Lua return values.
          // Engine collections instead represent one Lua table, matching the
          // behavior of LuaLike.expose used by older engine versions.
          if (result is List || result is Map) {
            return Value.wrap(result);
          }
          return result;
        }),
      );
      context.describe(entry.key, documentation);
    }
  }

  static FunctionDoc _fallback(String name) => FunctionDoc(
    summary: 'Internal Node Engine compatibility binding `$name`.',
    params: const [DocParam('...', 'any', 'Native function arguments.')],
    returns: 'The operation result, or nil.',
    returnType: 'any',
    category: 'engine-internal',
    scope: AccessScope.private,
  );

  static const docs = <String, FunctionDoc>{
    'diagnostic_now': FunctionDoc(
      summary: 'Reads the VM monotonic profiling clock in microseconds.',
      params: [],
      returns: 'Elapsed microseconds since this Lua runtime was created.',
      returnType: 'integer',
      category: 'diagnostics',
      scope: AccessScope.private,
      nodiscard: true,
    ),
    'app_request_exit': FunctionDoc(
      summary: 'Requests application exit from the embedding host.',
      params: [
        DocParam('code', 'integer|nil', 'Result code.', optional: true),
        DocParam('reason', 'string|nil', 'Exit reason.', optional: true),
      ],
      returnType: 'boolean',
      category: 'application',
      scope: AccessScope.private,
    ),
    'app_exit_requested': FunctionDoc(
      summary: 'Tests for a pending application exit request.',
      params: [],
      returnType: 'boolean',
      category: 'application',
      scope: AccessScope.private,
      nodiscard: true,
    ),
    'app_exit_info': FunctionDoc(
      summary: 'Reads the pending application exit request.',
      params: [],
      returnType: '{code:integer,reason:string|nil}|nil',
      category: 'application',
      scope: AccessScope.private,
      nodiscard: true,
    ),
    'get_node': FunctionDoc(
      summary: 'Finds an entity by its scene-tree path.',
      params: [DocParam('path', 'string', 'Scene-tree path.')],
      returns: 'Entity identifier, or 0 when absent.',
      returnType: 'integer',
      category: 'scene-tree',
      nodiscard: true,
    ),
    'query_components': FunctionDoc(
      summary: 'Queries entities using component and group filters.',
      params: [DocParam('filter', 'QueryFilter', 'Query selection rules.')],
      returns: 'Matching entity identifiers.',
      returnType: 'integer[]',
      category: 'ecs',
      nodiscard: true,
    ),
    'entity_add_component': FunctionDoc(
      summary: 'Adds or replaces a script-defined component.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('component', 'string', 'Registered component name.'),
        DocParam('data', 'table', 'Component fields.', optional: true),
      ],
      category: 'ecs',
    ),
    'entity_remove_component': FunctionDoc(
      summary: 'Removes a script-defined component.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('component', 'string', 'Registered component name.'),
      ],
      category: 'ecs',
    ),
    'command_set_error_handler': FunctionDoc(
      summary: 'Sets or clears the world fallback for deferred Lua commands.',
      params: [
        DocParam(
          'handler',
          '"continue"|nil',
          'Continue policy, or nil to restore fail-fast behavior.',
          optional: true,
        ),
      ],
      category: 'ecs',
    ),
    'command_flush': FunctionDoc(
      summary: 'Applies all queued structural ECS commands immediately.',
      params: [],
      category: 'ecs',
      scope: AccessScope.private,
    ),
    'command_flush_transactional': FunctionDoc(
      summary: 'Applies queued structural ECS commands atomically, rolling back the group on failure.',
      params: [],
      category: 'ecs',
      scope: AccessScope.private,
    ),
    'get_component_value': FunctionDoc(
      summary: 'Reads a script-defined component field.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('component', 'string', 'Component name.'),
        DocParam('field', 'string', 'Field name.'),
      ],
      returns: 'Stored value, or nil.',
      returnType: 'any',
      category: 'ecs',
      nodiscard: true,
    ),
    'set_component_value': FunctionDoc(
      summary: 'Writes a script-defined component field.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('component', 'string', 'Component name.'),
        DocParam('field', 'string', 'Field name.'),
        DocParam('value', 'any', 'New value.'),
      ],
      category: 'ecs',
    ),
    'entity_set_position': FunctionDoc(
      summary: 'Sets an entity world position.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('x', 'number', 'World X coordinate.'),
        DocParam('y', 'number', 'World Y coordinate.'),
        DocParam('z', 'number', 'World Z coordinate.'),
      ],
      category: 'transform',
    ),
    'scene_set_mesh': FunctionDoc(
      summary: 'Creates or updates a backend-neutral 3D mesh.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneMeshOptions', 'Primitive dimensions.'),
      ],
      category: 'rendering',
    ),
    'scene_set_procedural_mesh': FunctionDoc(
      summary: 'Creates or rebuilds an arbitrary vertex-array mesh.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam(
          'options',
          'SceneProceduralMeshOptions',
          'Vertex and topology data.',
        ),
      ],
      category: 'rendering',
    ),
    'scene_remove_procedural_mesh': FunctionDoc(
      summary: 'Removes an arbitrary procedural mesh.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'rendering',
    ),
    'scene_set_material': FunctionDoc(
      summary: 'Creates or updates a backend-neutral material.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneMaterialOptions', 'Material properties.'),
      ],
      category: 'rendering',
    ),
    'scene_set_light': FunctionDoc(
      summary: 'Creates or updates a backend-neutral scene light.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneLightOptions', 'Light properties.'),
      ],
      category: 'rendering',
    ),
    'scene_set_trail': FunctionDoc(
      summary: 'Creates or updates a world-space Flutter Scene ribbon trail.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneTrailOptions', 'Trail settings.'),
      ],
      category: 'rendering',
    ),
    'scene_set_instances': FunctionDoc(
      summary: 'Creates or replaces a Flutter Scene GPU-instanced mesh batch.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneInstancedMeshOptions', 'Batch settings.'),
      ],
      category: 'rendering',
    ),
    'scene_set_lod': FunctionDoc(
      summary: 'Creates a Flutter Scene screen-size LOD component.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneLodOptions', 'LOD levels and policy.'),
      ],
      category: 'rendering',
    ),
    'scene_set_billboards': FunctionDoc(
      summary: 'Creates a Flutter Scene camera-facing billboard batch.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneBillboardBatchOptions', 'Batch settings.'),
      ],
      category: 'rendering',
    ),
    'scene_set_swept': FunctionDoc(
      summary: 'Creates Flutter Scene ribbon, tube, or extrusion geometry.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneSweptGeometryOptions', 'Sweep settings.'),
      ],
      category: 'rendering',
    ),
    'scene_define_path': FunctionDoc(
      summary: 'Defines or hot-reloads a reusable Flutter Scene path.',
      params: [
        DocParam('name', 'string', 'Stable path name.'),
        DocParam('options', 'ScenePathOptions', 'Curve definition.'),
      ],
      returns: 'Path summary.',
      returnType: 'ScenePathState',
      category: 'scene-path',
      nodiscard: true,
    ),
    'scene_remove_path': FunctionDoc(
      summary: 'Removes a reusable Flutter Scene path.',
      params: [DocParam('name', 'string', 'Path name.')],
      returns: 'Whether a path was removed.',
      returnType: 'boolean',
      category: 'scene-path',
    ),
    'scene_paths': FunctionDoc(
      summary: 'Lists reusable Flutter Scene path names.',
      params: [],
      returns: 'Sorted path names.',
      returnType: 'string[]',
      category: 'scene-path',
      nodiscard: true,
    ),
    'scene_path_state': FunctionDoc(
      summary: 'Inspects a reusable Flutter Scene path.',
      params: [DocParam('name', 'string', 'Path name.')],
      returns: 'Path summary.',
      returnType: 'ScenePathState',
      category: 'scene-path',
      nodiscard: true,
    ),
    'scene_path_position': FunctionDoc(
      summary: 'Evaluates a position on a reusable Flutter Scene path.',
      params: [
        DocParam('name', 'string', 'Path name.'),
        DocParam('value', 'number', 'Normalized parameter or distance.'),
        DocParam(
          'by_distance',
          'boolean',
          'Use arc-length distance.',
          optional: true,
        ),
      ],
      returns: 'World-space position.',
      returnType: 'Vec3',
      category: 'scene-path',
      nodiscard: true,
    ),
    'scene_path_frame': FunctionDoc(
      summary: 'Evaluates a rotation-minimizing frame on a path.',
      params: [
        DocParam('name', 'string', 'Path name.'),
        DocParam('value', 'number', 'Normalized parameter or distance.'),
        DocParam(
          'by_distance',
          'boolean',
          'Use arc-length distance.',
          optional: true,
        ),
      ],
      returns: 'Position, tangent, normal, and binormal.',
      returnType: 'ScenePathFrame',
      category: 'scene-path',
      nodiscard: true,
    ),
    'scene_sample_path': FunctionDoc(
      summary: 'Samples a reusable Flutter Scene path.',
      params: [
        DocParam('name', 'string', 'Path name.'),
        DocParam('count', 'integer', 'Sample count.'),
        DocParam(
          'evenly_spaced',
          'boolean',
          'Use equal arc-length spacing.',
          optional: true,
        ),
      ],
      returns: 'Sampled positions.',
      returnType: 'Vec3[]',
      category: 'scene-path',
      nodiscard: true,
    ),
    'scene_set_mesh_particles': FunctionDoc(
      summary: 'Creates Flutter Scene particles drawn as instanced 3D meshes.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneMeshParticleOptions', 'Emitter settings.'),
      ],
      category: 'rendering',
    ),
    'scene_set_particles': FunctionDoc(
      summary:
          'Creates a deterministic Flutter Scene billboard particle system.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam(
          'options',
          'SceneParticleOptions',
          'Emitter and simulation settings.',
        ),
      ],
      category: 'rendering',
    ),
    'scene_remove_mesh': FunctionDoc(
      summary: 'Removes the mesh from an entity.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'rendering',
    ),
    'scene_remove_light': FunctionDoc(
      summary: 'Removes the light from an entity.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'rendering',
    ),
    'scene_set_camera': FunctionDoc(
      summary: 'Creates a perspective or orthographic ECS camera.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneCameraOptions', 'Camera lens definition.'),
      ],
      category: 'rendering',
    ),
    'scene_set_material_variant': FunctionDoc(
      summary: 'Selects a named material variant on an imported model.',
      params: [
        DocParam('entity', 'integer', 'Model entity identifier.'),
        DocParam('name', 'string', 'KHR_materials_variants name.'),
      ],
      returns: 'Requested and realized variant state.',
      returnType: 'SceneModelVariantState',
      category: 'rendering',
    ),
    'scene_reset_material_variant': FunctionDoc(
      summary: 'Restores an imported model\'s source materials.',
      params: [DocParam('entity', 'integer', 'Model entity identifier.')],
      returns: 'Requested and realized variant state.',
      returnType: 'SceneModelVariantState',
      category: 'rendering',
    ),
    'scene_material_variant_state': FunctionDoc(
      summary: 'Inspects material variants discovered on a loaded model.',
      params: [DocParam('entity', 'integer', 'Model entity identifier.')],
      returns: 'Requested and realized variant state.',
      returnType: 'SceneModelVariantState',
      category: 'rendering',
      nodiscard: true,
    ),
    'scene_physical_camera_exposure': FunctionDoc(
      summary: 'Computes physical pinhole-camera exposure.',
      params: [
        DocParam(
          'options',
          'ScenePhysicalCameraOptions',
          'Photographic settings.',
        ),
      ],
      returns: 'Linear exposure multiplier.',
      returnType: 'number',
      category: 'rendering',
      nodiscard: true,
    ),
    'scene_set_semantics': FunctionDoc(
      summary: 'Adds projected accessibility metadata to a 3D entity.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneSemanticsOptions', 'Semantic properties.'),
      ],
      category: 'accessibility',
    ),
    'scene_remove_semantics': FunctionDoc(
      summary: 'Removes projected accessibility metadata.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'accessibility',
    ),
    'scene_set_widget_surface': FunctionDoc(
      summary: 'Places a named host Flutter widget on a world-space surface.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneWidgetSurfaceOptions', 'Capture settings.'),
      ],
      category: 'widgets',
    ),
    'scene_remove_widget_surface': FunctionDoc(
      summary: 'Removes a world-space Flutter widget surface.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'widgets',
    ),
    'scene_set_splat': FunctionDoc(
      summary: 'Places a registered Gaussian-splat asset in the scene.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneSplatOptions', 'Splat rendering controls.'),
      ],
      category: 'rendering',
    ),
    'scene_remove_splat': FunctionDoc(
      summary: 'Removes a Gaussian-splat scene component.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'rendering',
    ),
    'scene_set_line_segments': FunctionDoc(
      summary: 'Creates a retained GPU-expanded line-segment batch.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'SceneLineSegmentsOptions', 'Batch settings.'),
      ],
      category: 'rendering',
    ),
    'scene_update_line_segments': FunctionDoc(
      summary: 'Replaces endpoints in a retained line-segment batch.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('segments', 'SceneLineSegment[]', 'New line segments.'),
      ],
      category: 'rendering',
    ),
    'scene_set_polyline': FunctionDoc(
      summary: 'Creates a native continuous Flutter Scene polyline.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'ScenePolylineOptions', 'Polyline settings.'),
      ],
      category: 'rendering',
    ),
    'scene_update_polyline': FunctionDoc(
      summary: 'Updates points or animated draw range on a retained polyline.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('options', 'ScenePolylineUpdate', 'Mutable values.'),
      ],
      category: 'rendering',
    ),
    'scene_set_highlight': FunctionDoc(
      summary: 'Sets a Flutter Scene selection-outline color.',
      params: [
        DocParam('entity', 'integer', 'Entity identifier.'),
        DocParam('color', 'Vec4', 'Linear RGBA color.'),
      ],
      category: 'rendering',
    ),
    'scene_remove_highlight': FunctionDoc(
      summary: 'Removes a selection outline.',
      params: [DocParam('entity', 'integer', 'Entity identifier.')],
      category: 'rendering',
    ),
    'scene_set_render_view': FunctionDoc(
      summary: 'Configures a camera as a screen or offscreen render view.',
      params: [
        DocParam('entity', 'integer', 'Camera entity identifier.'),
        DocParam('options', 'SceneRenderViewOptions', 'View settings.'),
      ],
      category: 'rendering',
    ),
    'scene_set_renderer': FunctionDoc(
      summary: 'Configures root Flutter Scene rendering independently from the environment.',
      params: [
        DocParam('entity', 'integer', 'Settings entity identifier.'),
        DocParam('options', 'SceneRendererOptions', 'Renderer settings.'),
      ],
      category: 'rendering',
    ),
    'scene_remove_renderer': FunctionDoc(
      summary: 'Removes root Flutter Scene rendering policy.',
      params: [DocParam('entity', 'integer', 'Settings entity identifier.')],
      category: 'rendering',
    ),
    'scene_request_render_target': FunctionDoc(
      summary: 'Requests an update from a manual render target.',
      params: [DocParam('entity', 'integer', 'Camera entity identifier.')],
      category: 'rendering',
    ),
    'render_capture_graph': FunctionDoc(
      summary: 'Captures portable metadata from the next rendered frame.',
      params: [
        DocParam(
          'options',
          'RenderGraphCaptureOptions',
          'Capture limits and target view.',
          optional: true,
        ),
      ],
      returns: 'Pass timings, dependencies, and resource metadata.',
      returnType: 'RenderGraphCapture',
      category: 'rendering-diagnostics',
      async: true,
      nodiscard: true,
    ),
    'render_latest_capture': FunctionDoc(
      summary: 'Returns the most recent completed render-graph capture.',
      returns: 'Latest capture, or nil.',
      returnType: 'RenderGraphCapture|nil',
      category: 'rendering-diagnostics',
      nodiscard: true,
    ),
    'render_capture_state': FunctionDoc(
      summary: 'Returns render-capture availability and progress.',
      returns: 'Current diagnostics state.',
      returnType: 'RenderGraphCaptureState',
      category: 'rendering-diagnostics',
      nodiscard: true,
    ),
    'environment_asset_preload': FunctionDoc(
      summary: 'Loads and GPU-prefilters an environment asset.',
      params: [
        DocParam('asset', 'string', 'Flutter asset path.'),
        DocParam(
          'options',
          'EnvironmentAssetOptions',
          'Decode and bake settings.',
          optional: true,
        ),
      ],
      returns: 'True after the environment becomes resident.',
      returnType: 'boolean',
      category: 'assets',
      async: true,
      nodiscard: true,
    ),
    'environment_asset_state': FunctionDoc(
      summary: 'Returns an environment asset load state.',
      params: [
        DocParam('asset', 'string', 'Flutter asset path.'),
        DocParam(
          'options',
          'EnvironmentAssetOptions',
          'Load identity.',
          optional: true,
        ),
      ],
      returns: 'Current asynchronous state.',
      returnType: 'EnvironmentAssetState',
      category: 'assets',
      nodiscard: true,
    ),
    'environment_asset_error': FunctionDoc(
      summary: 'Returns an environment asset failure message.',
      params: [
        DocParam('asset', 'string', 'Flutter asset path.'),
        DocParam(
          'options',
          'EnvironmentAssetOptions',
          'Load identity.',
          optional: true,
        ),
      ],
      returns: 'Failure message, or nil.',
      returnType: 'string|nil',
      category: 'assets',
      nodiscard: true,
    ),
    'gpu_resource_group_create': FunctionDoc(
      summary: 'Creates or reuses a named GPU asset ownership scope.',
      params: [DocParam('name', 'string', 'Stable scope name.')],
      returns: 'The scope name.',
      returnType: 'string',
      category: 'assets',
      nodiscard: true,
    ),
    'render_set_post_effect': FunctionDoc(
      summary: 'Creates or replaces a shader-bundle post effect.',
      params: [DocParam('options', 'PostEffectOptions', 'Effect definition.')],
      returnType: 'boolean',
      category: 'rendering',
      async: true,
      nodiscard: true,
    ),
    'render_set_custom_pass': FunctionDoc(
      summary: 'Creates or replaces a custom render-pipeline pass.',
      params: [
        DocParam('options', 'CustomRenderPassOptions', 'Pass definition.'),
      ],
      returnType: 'boolean',
      category: 'rendering',
      async: true,
      nodiscard: true,
    ),
    'render_remove_post_effect': FunctionDoc(
      summary: 'Removes a custom post effect.',
      params: [DocParam('id', 'string', 'Effect identifier.')],
      returnType: 'boolean',
      category: 'rendering',
      nodiscard: true,
    ),
    'render_remove_custom_pass': FunctionDoc(
      summary: 'Removes a custom render pass.',
      params: [DocParam('id', 'string', 'Pass identifier.')],
      returnType: 'boolean',
      category: 'rendering',
      nodiscard: true,
    ),
    'render_effect_set_enabled': FunctionDoc(
      summary: 'Enables or disables a custom effect or pass.',
      params: [
        DocParam('id', 'string', 'Effect or pass identifier.'),
        DocParam('enabled', 'boolean', 'New enabled state.'),
      ],
      category: 'rendering',
    ),
    'render_effect_state': FunctionDoc(
      summary: 'Returns registered, loading, and failed render effects.',
      returnType: 'RenderEffectsState',
      category: 'rendering-diagnostics',
      nodiscard: true,
    ),
    'render_effect_clear': FunctionDoc(
      summary: 'Removes every custom post effect and render pass.',
      category: 'rendering',
    ),
    'gpu_resource_preload': FunctionDoc(
      summary: 'Loads an asset and assigns its cache claim to a scope.',
      params: [
        DocParam('group', 'string', 'Existing scope name.'),
        DocParam('kind', 'GpuAssetKind', 'Asset loader kind.'),
        DocParam('asset', 'string', 'Flutter asset path.'),
      ],
      returns: 'True when ready to render.',
      returnType: 'boolean',
      category: 'assets',
      async: true,
      nodiscard: true,
    ),
    'gpu_resource_wait': FunctionDoc(
      summary: 'Waits for all current loads in a GPU resource scope.',
      params: [DocParam('group', 'string', 'Existing scope name.')],
      returnType: 'boolean',
      category: 'assets',
      async: true,
      nodiscard: true,
    ),
    'gpu_resource_group_status': FunctionDoc(
      summary: 'Returns progress and failures for a GPU resource scope.',
      params: [DocParam('group', 'string', 'Existing scope name.')],
      returnType: 'GpuResourceGroupStatus',
      category: 'assets',
      nodiscard: true,
    ),
    'gpu_resource_group_release': FunctionDoc(
      summary: 'Returns every shared-cache claim owned by a scope.',
      params: [DocParam('group', 'string', 'Scope name.')],
      returnType: 'boolean',
      category: 'assets',
      async: true,
      nodiscard: true,
    ),
    'gpu_memory_report': FunctionDoc(
      summary: 'Reports shared Flutter Scene GPU cache residency.',
      returnType: 'GpuMemoryReport',
      category: 'rendering-diagnostics',
      nodiscard: true,
    ),
    'gpu_resource_clear_caches': FunctionDoc(
      summary: 'Releases all scopes and force-clears shared scene caches.',
      returnType: 'boolean',
      category: 'assets',
      async: true,
      nodiscard: true,
    ),
    'scene_reset_auto_exposure': FunctionDoc(
      summary: 'Clears automatic-exposure temporal adaptation.',
      params: [DocParam('entity', 'integer', 'Environment entity identifier.')],
      category: 'rendering',
    ),
    'set_timer': FunctionDoc(
      summary: 'Schedules a Lua callback after a delay.',
      params: [
        DocParam('seconds', 'number', 'Delay in seconds.'),
        DocParam('callback', 'fun()', 'Function to invoke.'),
      ],
      returns: 'Timer identifier.',
      returnType: 'integer',
      category: 'time',
      nodiscard: true,
    ),
    'emit_signal': FunctionDoc(
      summary: 'Emits an engine signal with an optional payload.',
      params: [
        DocParam('name', 'string', 'Signal name.'),
        DocParam('payload', 'any', 'Signal payload.', optional: true),
      ],
      category: 'events',
    ),
  };

  static const _particleFields = <FieldDoc>[
    FieldDoc(
      key: 'max_particles',
      type: 'integer',
      description: 'Fixed simulation and storage capacity.',
    ),
    FieldDoc(
      key: 'rate',
      type: 'number',
      description: 'Steady particles spawned per second.',
    ),
    FieldDoc(
      key: 'lifetime',
      type: 'number',
      description: 'Legacy constant lifetime in seconds.',
    ),
    FieldDoc(
      key: 'lifetime_distribution',
      type: 'SceneParticleFloat',
      description: 'Per-particle lifetime distribution.',
    ),
    FieldDoc(
      key: 'start_speed',
      type: 'SceneParticleFloat',
      description: 'Initial emission speed distribution.',
    ),
    FieldDoc(
      key: 'size',
      type: 'number',
      description: 'Legacy constant starting scale.',
    ),
    FieldDoc(
      key: 'start_size',
      type: 'SceneParticleFloat',
      description: 'Initial size distribution.',
    ),
    FieldDoc(
      key: 'start_rotation',
      type: 'SceneParticleFloat',
      description: 'Initial rotation in radians.',
    ),
    FieldDoc(
      key: 'start_angular_velocity',
      type: 'SceneParticleFloat',
      description: 'Initial angular velocity distribution.',
    ),
    FieldDoc(
      key: 'color',
      type: 'string',
      description: 'Initial hexadecimal color.',
    ),
    FieldDoc(
      key: 'shape',
      type: '"point"|"sphere"|"box"|"cone"',
      description: 'Emitter shape.',
    ),
    FieldDoc(
      key: 'shape_direction',
      type: 'Vec3',
      description: 'Point or box emission direction.',
    ),
    FieldDoc(
      key: 'shape_radius',
      type: 'number',
      description: 'Sphere radius or cone base radius.',
    ),
    FieldDoc(
      key: 'shape_angle',
      type: 'number',
      description: 'Cone half-angle in radians.',
    ),
    FieldDoc(
      key: 'shape_half_extents',
      type: 'Vec3',
      description: 'Box emitter half extents.',
    ),
    FieldDoc(
      key: 'shape_surface_only',
      type: 'boolean',
      description: 'Spawn sphere particles on its shell.',
    ),
    FieldDoc(
      key: 'shape_hemisphere',
      type: 'boolean',
      description: 'Restrict sphere emission to the positive-Y hemisphere.',
    ),
    FieldDoc(
      key: 'gravity',
      type: 'Vec3',
      description: 'Constant simulation gravity.',
    ),
    FieldDoc(
      key: 'looping',
      type: 'boolean',
      description: 'Whether emission repeats after duration.',
    ),
    FieldDoc(
      key: 'duration',
      type: 'number',
      description: 'Non-looping emission duration in seconds.',
    ),
    FieldDoc(
      key: 'fixed_step',
      type: 'number',
      description: 'Deterministic simulation timestep.',
    ),
    FieldDoc(
      key: 'max_frame_time',
      type: 'number',
      description: 'Maximum frame delta admitted to simulation.',
    ),
    FieldDoc(
      key: 'seed',
      type: 'integer',
      description: 'Optional deterministic random seed.',
    ),
    FieldDoc(
      key: 'prewarm',
      type: 'number',
      description: 'Seconds simulated before first display.',
    ),
    FieldDoc(
      key: 'bursts',
      type: 'SceneParticleBurst[]',
      description: 'One-shot or repeating scheduled bursts.',
    ),
    FieldDoc(
      key: 'modules',
      type: 'string[]',
      description:
          'Compatibility flags: gravity, turbulence, rotation, and drag.',
    ),
    FieldDoc(
      key: 'acceleration',
      type: 'Vec3',
      description: 'Additional constant acceleration module.',
    ),
    FieldDoc(
      key: 'drag_coefficient',
      type: 'number',
      description: 'Linear velocity drag per second.',
    ),
    FieldDoc(
      key: 'size_over_life',
      type: 'SceneParticleFloat',
      description: 'Size multiplier sampled over normalized life.',
    ),
    FieldDoc(
      key: 'color_over_life',
      type: 'SceneParticleColorStop[]',
      description: 'Linear color gradient over normalized life.',
    ),
    FieldDoc(
      key: 'flipbook_frames',
      type: 'integer',
      description: 'Number of animation cells in a texture atlas.',
    ),
    FieldDoc(
      key: 'flipbook_frames_per_second',
      type: 'number',
      description: 'Optional looping flipbook rate; omit for once over life.',
    ),
    FieldDoc(
      key: 'flipbook_random_start',
      type: 'boolean',
      description: 'Randomize each particle flipbook start frame.',
    ),
    FieldDoc(
      key: 'turbulence_strength',
      type: 'number',
      description: 'Curl-noise acceleration strength.',
    ),
    FieldDoc(
      key: 'turbulence_frequency',
      type: 'number',
      description: 'Curl-noise spatial frequency.',
    ),
    FieldDoc(
      key: 'turbulence_scroll',
      type: 'Vec3',
      description: 'Curl-noise field scroll velocity.',
    ),
    FieldDoc(
      key: 'turbulence_seed',
      type: 'integer',
      description: 'Curl-noise field seed.',
    ),
  ];

  static const tables = <TableDoc>[
    TableDoc(
      name: 'ReflectedTypeInfo',
      description: 'One native ECS type exposed through engine reflection.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: "'component'|'resource'|'event'",
          description: 'Registry containing this type.',
        ),
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Stable scripting name.',
        ),
        FieldDoc(
          key: 'dart_type',
          type: 'string',
          description: 'Native Dart runtime type name.',
        ),
        FieldDoc(
          key: 'schema',
          type: 'ReflectedComponentSchema',
          description: 'Defaults and field validation metadata.',
        ),
      ],
    ),
    TableDoc(
      name: 'TransformComponent',
      description:
          'Reflected `transform` value used by grid and world gameplay.',
      fields: [
        FieldDoc(key: 'x', type: 'number', description: 'World X position.'),
        FieldDoc(key: 'y', type: 'number', description: 'World Y position.'),
        FieldDoc(key: 'z', type: 'number', description: 'World Z position.'),
      ],
    ),
    TableDoc(
      name: 'LocalTransformComponent',
      description: 'Reflected `local_transform` value consumed by renderer hierarchy propagation.',
      fields: [
        FieldDoc(
          key: 'translation',
          type: 'Vec3',
          description: 'Translation relative to the parent.',
        ),
        FieldDoc(
          key: 'rotation',
          type: 'Vec4',
          description: 'Quaternion rotation as x, y, z, w.',
        ),
        FieldDoc(
          key: 'scale',
          type: 'Vec3',
          description: 'Scale relative to the parent.',
        ),
      ],
    ),
    TableDoc(
      name: 'GroupsComponent',
      description: 'Reflected `groups` value used by scene/group queries.',
      fields: [
        FieldDoc(
          key: 'values',
          type: 'string[]',
          description: 'Unique group names.',
        ),
      ],
    ),
    TableDoc(
      name: 'MoverComponent',
      description: 'Reflected `mover` component for grid-based movement.',
      fields: [
        FieldDoc(
          key: 'speed',
          type: 'number',
          description: 'Movement speed in world units per second.',
        ),
        FieldDoc(
          key: 'direction',
          type: "'none'|'left'|'right'|'up'|'down'",
          description: 'Current movement direction.',
        ),
        FieldDoc(
          key: 'requested',
          type: "'none'|'left'|'right'|'up'|'down'",
          description: 'Buffered direction requested by input or AI.',
        ),
      ],
    ),
    TableDoc(
      name: 'DoorComponent',
      description: 'Reflected `door` state.',
      fields: [
        FieldDoc(
          key: 'open',
          type: 'boolean',
          description: 'Whether actors may pass through the door.',
        ),
      ],
    ),
    TableDoc(
      name: 'TrapComponent',
      description: 'Reflected `trap` state.',
      fields: [
        FieldDoc(
          key: 'active',
          type: 'boolean',
          description: 'Whether the trap can currently trigger.',
        ),
        FieldDoc(
          key: 'cooldown',
          type: 'number',
          description: 'Remaining cooldown in seconds.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneArchiveRestoreOptions',
      description: 'Controls path remapping while restoring portable scenes.',
      fields: [
        FieldDoc(
          key: 'path_prefix',
          type: 'string',
          description: 'Destination root prepended to archived /root paths.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneArchiveInstance',
      description: 'Entities created from one reusable scene asset.',
      fields: [
        FieldDoc(
          key: 'id',
          type: 'integer',
          description: 'Stable tracked scene instance identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'entities',
          type: 'integer[]',
          description: 'Created entities in archive-local id order.',
          required: true,
        ),
        FieldDoc(
          key: 'path_prefix',
          type: 'string',
          description: 'Normalized path prefix used for this instance.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneArchiveRuntimeComponent',
      description: 'One independently stored Lua/runtime ECS component.',
      fields: [
        FieldDoc(
          key: 'namespace',
          type: 'string',
          description: 'Stable component namespace.',
          required: true,
        ),
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Component name within the namespace.',
          required: true,
        ),
        FieldDoc(
          key: 'value',
          type: 'any',
          description: 'JSON-compatible component value, including nil.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneArchiveEntity',
      description: 'One backend-neutral entity in a versioned scene archive.',
      fields: [
        FieldDoc(
          key: 'id',
          type: 'integer',
          description: 'Archive-local id.',
          required: true,
        ),
        FieldDoc(
          key: 'parent',
          type: 'integer',
          description: 'Archive-local parent id.',
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Stable scene-tree path.',
        ),
        FieldDoc(
          key: 'transform',
          type: 'Vec3',
          description: 'Legacy gameplay position.',
        ),
        FieldDoc(
          key: 'local_transform',
          type: 'table',
          description: 'Translation, quaternion rotation, and scale.',
        ),
        FieldDoc(
          key: 'properties',
          type: 'table<string, any>',
          description: 'Portable exported properties.',
        ),
        FieldDoc(
          key: 'groups',
          type: 'string[]',
          description: 'Sorted scene groups.',
        ),
        FieldDoc(
          key: 'components',
          type: 'table<string, table>',
          description: 'Compatibility aggregate script components.',
        ),
        FieldDoc(
          key: 'runtime_components',
          type: 'SceneArchiveRuntimeComponent[]',
          description:
              'Independent Lua/runtime components with structural identities.',
        ),
        FieldDoc(
          key: 'native_components',
          type: 'table<string, any>',
          description: 'Plugin components encoded by registered native codecs.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneArchiveData',
      description: 'JSON-compatible Node scene archive.',
      fields: [
        FieldDoc(
          key: 'format',
          type: '"node.scene"',
          description: 'Archive format identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'version',
          type: 'integer',
          description: 'Archive schema version.',
          required: true,
        ),
        FieldDoc(
          key: 'entities',
          type: 'SceneArchiveEntity[]',
          description: 'Portable entity records.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'ComponentFieldSchema',
      description: 'Reflected validation and editor metadata for a script or native component field.',
      fields: [
        FieldDoc(
          key: 'type',
          type: '"any"|"boolean"|"entity"|"integer"|"number"|"string"|"table"',
          description: 'Expected Lua value type.',
        ),
        FieldDoc(
          key: 'default',
          type: 'any',
          description: 'Default used when the defaults table omits this field.',
        ),
        FieldDoc(
          key: 'required',
          type: 'boolean',
          description: 'Rejects nil values when true.',
        ),
        FieldDoc(
          key: 'description',
          type: 'string',
          description: 'Inspector tooltip and generated documentation.',
        ),
        FieldDoc(
          key: 'min',
          type: 'number',
          description: 'Inclusive numeric lower bound.',
        ),
        FieldDoc(
          key: 'max',
          type: 'number',
          description: 'Inclusive numeric upper bound.',
        ),
        FieldDoc(
          key: 'one_of',
          type: 'any[]',
          description: 'Finite set of permitted values.',
        ),
        FieldDoc(
          key: 'step',
          type: 'number',
          description: 'Suggested numeric inspector increment.',
        ),
        FieldDoc(
          key: 'editor',
          type: '"default"|"slider"|"color"|"entity"|"asset"',
          description: 'Preferred editor control.',
        ),
      ],
    ),
    TableDoc(
      name: 'ComponentSchemaOptions',
      description: 'Optional reflection settings passed to Component.define.',
      fields: [
        FieldDoc(
          key: 'fields',
          type: 'table<string, ComponentFieldSchema|string>',
          description: 'Field descriptors or shorthand type strings.',
        ),
        FieldDoc(
          key: 'allow_extra',
          type: 'boolean',
          description:
              'Whether undeclared fields are accepted; defaults to true.',
        ),
        FieldDoc(
          key: 'requires',
          type: '{[string]:table|boolean}',
          description: 'Required component names mapped to defaults, or true for defaults.',
        ),
      ],
    ),
    TableDoc(
      name: 'ReflectedComponentSchema',
      description: 'Normalized schema returned by Component.schema.',
      fields: [
        FieldDoc(
          key: 'defaults',
          type: 'table',
          description: 'Merged component defaults.',
          required: true,
        ),
        FieldDoc(
          key: 'fields',
          type: 'table<string, ComponentFieldSchema>',
          description: 'Normalized field descriptors.',
          required: true,
        ),
        FieldDoc(
          key: 'allow_extra',
          type: 'boolean',
          description: 'Whether undeclared fields are accepted.',
          required: true,
        ),
        FieldDoc(
          key: 'requires',
          type: '{[string]:table}',
          description: 'Components automatically installed with this one.',
        ),
      ],
    ),
    TableDoc(
      name: 'ResourceChangeCursor',
      description: 'Serializable cursor for named resource lifecycle reads.',
      fields: [
        FieldDoc(
          key: 'native_tick',
          type: 'integer',
          description: 'Last observed typed-resource tick.',
        ),
        FieldDoc(
          key: 'script_tick',
          type: 'integer',
          description: 'Last observed Lua-resource tick.',
        ),
      ],
    ),
    TableDoc(
      name: 'ResourceChangeResult',
      description: 'Lifecycle state for one named resource.',
      fields: [
        FieldDoc(
          key: 'exists',
          type: 'boolean',
          description: 'Whether the resource currently exists.',
          required: true,
        ),
        FieldDoc(
          key: 'added',
          type: 'boolean',
          description: 'Added since the supplied cursor.',
          required: true,
        ),
        FieldDoc(
          key: 'changed',
          type: 'boolean',
          description: 'Added or replaced since the supplied cursor.',
          required: true,
        ),
        FieldDoc(
          key: 'removed',
          type: 'boolean',
          description: 'Removed since the supplied cursor.',
          required: true,
        ),
        FieldDoc(
          key: 'cursor',
          type: 'ResourceChangeCursor',
          description: 'Cursor to provide to the next read.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'AssetDependency',
      description: 'Type-erased identity in the asset dependency graph.',
      fields: [
        FieldDoc(
          key: 'handle',
          type: 'integer',
          description: 'Stable asset identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Normalized logical path.',
          required: true,
        ),
        FieldDoc(
          key: 'type',
          type: 'string',
          description: 'Registered Dart asset type name.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'AssetGroupProgress',
      description: 'Deduplicated readiness across a preload group graph.',
      fields: [
        FieldDoc(
          key: 'state',
          type: 'AssetLoadState',
          description: 'Aggregate state with failures taking precedence.',
          required: true,
        ),
        FieldDoc(
          key: 'fraction',
          type: 'number',
          description: 'Loaded assets divided by all unique assets.',
          required: true,
        ),
        FieldDoc(
          key: 'total',
          type: 'integer',
          description: 'Unique members and transitive dependencies.',
          required: true,
        ),
        FieldDoc(
          key: 'loaded',
          type: 'integer',
          description: 'Loaded unique assets.',
          required: true,
        ),
        FieldDoc(
          key: 'loading',
          type: 'integer',
          description: 'Unique assets currently loading.',
          required: true,
        ),
        FieldDoc(
          key: 'not_loaded',
          type: 'integer',
          description: 'Unique assets no longer present in the server.',
          required: true,
        ),
        FieldDoc(
          key: 'failed',
          type: 'integer',
          description: 'Unique assets whose loader failed.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'AssetCollectionResult',
      description: 'Result of dependency-aware unused-asset collection.',
      fields: [
        FieldDoc(
          key: 'removed',
          type: 'AssetDependency[]',
          description: 'Assets disposed in dependent-first order.',
          required: true,
        ),
        FieldDoc(
          key: 'retained',
          type: 'integer',
          description: 'Assets protected by live scope dependency graphs.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'TextAssetEvent',
      description: 'One retained text-asset lifecycle transition.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: 'AssetEventKind',
          description: 'Lifecycle transition kind.',
          required: true,
        ),
        FieldDoc(
          key: 'handle',
          type: 'integer',
          description: 'Stable text-asset handle.',
          required: true,
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Normalized logical asset path.',
          required: true,
        ),
        FieldDoc(
          key: 'error',
          type: 'string',
          description: 'Failure text when kind is failed.',
        ),
      ],
    ),
    TableDoc(
      name: 'LuaModuleAsset',
      description:
          'Named Lua source module preloaded from a game package asset.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Dotted module name passed to require().',
          required: true,
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Relative Flutter asset path ending in .lua.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'GamePackageDefinition',
      description: 'Lua-first game metadata and script dependency graph.',
      fields: [
        FieldDoc(
          key: 'id',
          type: 'string',
          description: 'Stable game id.',
          required: true,
        ),
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Player-facing game name.',
          required: true,
        ),
        FieldDoc(
          key: 'tagline',
          type: 'string',
          description: 'Short launcher description.',
        ),
        FieldDoc(
          key: 'campaign',
          type: 'string',
          description: 'Campaign display name.',
        ),
        FieldDoc(
          key: 'autoload',
          type: 'string',
          description: 'Lua lifecycle entry-point asset.',
        ),
        FieldDoc(
          key: 'behavior',
          type: 'string|false',
          description: 'Per-actor behavior asset, or false to disable it.',
        ),
        FieldDoc(
          key: 'prefabs',
          type: 'string',
          description: 'Prefab registration module asset.',
        ),
        FieldDoc(
          key: 'prefab_module',
          type: 'string',
          description: 'Module name exported by the prefab asset.',
        ),
        FieldDoc(
          key: 'modules',
          type: 'LuaModuleAsset[]',
          description: 'Additional modules available through require().',
        ),
        FieldDoc(
          key: 'player_renderer',
          type: '"native"|"script"',
          description: 'Player rendering ownership.',
        ),
        FieldDoc(
          key: 'platform_environment',
          type: 'string',
          description: 'Platformer environment theme.',
        ),
        FieldDoc(
          key: 'controls',
          type: 'string',
          description: 'Control hint shown by the game HUD.',
        ),
        FieldDoc(
          key: 'icon',
          type: 'string',
          description: 'Launcher icon style.',
        ),
        FieldDoc(
          key: 'accent_color',
          type: 'string',
          description: 'Hex package accent color.',
        ),
        FieldDoc(
          key: 'background_color',
          type: 'string',
          description: 'Hex package background color.',
        ),
      ],
    ),
    TableDoc(
      name: 'GameCatalogManifest',
      description: 'Manifest returned by a Lua game package.',
      fields: [
        FieldDoc(
          key: 'catalog_name',
          type: 'string',
          description: 'Optional catalog display name.',
        ),
        FieldDoc(
          key: 'games',
          type: 'GamePackageDefinition[]',
          description: 'Games exported by this package.',
          required: true,
        ),
        FieldDoc(
          key: 'levels',
          type: 'table[]',
          description: 'Lua-authored campaign levels.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'GamePackageIndex',
      description: 'Root catalog listing independently loadable manifests.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Game-center display name.',
          required: true,
        ),
        FieldDoc(
          key: 'manifests',
          type: 'string[]',
          description: 'Relative Lua manifest asset paths.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'TimerOptions',
      description: 'Configuration for a named Lua timer.',
      fields: [
        FieldDoc(
          key: 'repeating',
          type: 'boolean',
          description: 'Restarts while preserving overshoot after expiration.',
        ),
        FieldDoc(
          key: 'clock',
          type: 'TimerClock',
          description: 'Clock advanced by update or fixed_update.',
        ),
        FieldDoc(
          key: 'paused',
          type: 'boolean',
          description: 'Starts this timer paused.',
        ),
      ],
    ),
    TableDoc(
      name: 'SystemExecutionDiagnostic',
      description: 'Retained execution measurements for one Lua system.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'System name.',
          required: true,
        ),
        FieldDoc(
          key: 'runs',
          type: 'integer',
          description: 'Executed handler count.',
          required: true,
        ),
        FieldDoc(
          key: 'skips',
          type: 'integer',
          description: 'Condition-skipped count.',
          required: true,
        ),
        FieldDoc(
          key: 'failures',
          type: 'integer',
          description: 'Caught handler failure count.',
          required: true,
        ),
        FieldDoc(
          key: 'last_microseconds',
          type: 'integer',
          description: 'Most recent handler duration.',
          required: true,
        ),
        FieldDoc(
          key: 'total_microseconds',
          type: 'integer',
          description: 'Accumulated handler duration.',
          required: true,
        ),
        FieldDoc(
          key: 'max_microseconds',
          type: 'integer',
          description: 'Longest handler duration.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'ScheduleDiagnostic',
      description: 'Retained schedule and per-system execution measurements.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Schedule name.',
          required: true,
        ),
        FieldDoc(
          key: 'runs',
          type: 'integer',
          description: 'Completed schedule count.',
          required: true,
        ),
        FieldDoc(
          key: 'last_microseconds',
          type: 'integer',
          description: 'Most recent schedule duration.',
          required: true,
        ),
        FieldDoc(
          key: 'total_microseconds',
          type: 'integer',
          description: 'Accumulated schedule duration.',
          required: true,
        ),
        FieldDoc(
          key: 'max_microseconds',
          type: 'integer',
          description: 'Longest schedule duration.',
          required: true,
        ),
        FieldDoc(
          key: 'systems',
          type: 'SystemExecutionDiagnostic[]',
          description: 'Systems in registration order.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'LuaBehaviorOptions',
      description: 'Reflected lua_behavior component; provide exactly one of source or asset.',
      fields: [
        FieldDoc(
          key: 'source',
          type: 'string',
          description: 'Inline Lua source for generated behaviors and tests.',
        ),
        FieldDoc(
          key: 'asset',
          type: 'string',
          description: 'Text asset path loaded through AssetServer.',
        ),
        FieldDoc(
          key: 'script_path',
          type: 'string',
          description: 'Optional diagnostic/module-resolution source path.',
        ),
        FieldDoc(
          key: 'enabled',
          type: 'boolean',
          description: 'Whether the VM should be attached; defaults to true.',
        ),
      ],
    ),
    TableDoc(
      name: 'LuaPlugin',
      description: 'Named reusable Lua application feature.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Stable plugin identity.',
          required: true,
        ),
        FieldDoc(
          key: 'build',
          type: 'fun()',
          description: 'Composition builder executed at most once.',
          required: true,
        ),
        FieldDoc(
          key: 'dependencies',
          type: 'LuaPlugin[]',
          description: 'Plugins installed before this plugin builds.',
        ),
        FieldDoc(
          key: 'finish',
          type: 'fun()',
          description: 'Optional hook run after the full plugin graph builds.',
        ),
        FieldDoc(
          key: 'cleanup',
          type: 'fun()',
          description: 'Optional reverse-order shutdown hook.',
        ),
      ],
    ),
    TableDoc(
      name: 'LuaPluginGroup',
      description: 'Immutable ordered and configurable Lua plugin bundle.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Stable group identity.',
          required: true,
        ),
        FieldDoc(
          key: 'members',
          type: 'LuaPlugin[]',
          description: 'Internal ordered plugin members.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'LuaPluginMemberState',
      description: 'Inspectable plugin-group member state.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Plugin identity.',
          required: true,
        ),
        FieldDoc(
          key: 'enabled',
          type: 'boolean',
          description: 'Whether installation includes this member.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabChild',
      description: 'Child prefab composed beneath a data-driven prefab.',
      fields: [
        FieldDoc(
          key: 'prefab',
          type: 'string',
          description: 'Registered prefab to instantiate.',
          required: true,
        ),
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Relative path segment; defaults to the array index.',
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Explicit scene path overriding the relative path.',
        ),
        FieldDoc(
          key: 'x',
          type: 'number',
          description: 'X offset from the parent instance.',
        ),
        FieldDoc(
          key: 'y',
          type: 'number',
          description: 'Y offset from the parent instance.',
        ),
        FieldDoc(
          key: 'z',
          type: 'number',
          description: 'Z offset from the parent instance.',
        ),
        FieldDoc(
          key: 'components',
          type: 'ComponentBundle',
          description: 'Per-child component overrides.',
        ),
      ],
    ),
    TableDoc(
      name: 'RelationEdge',
      description: 'One directed entity relation and its optional payload.',
      fields: [
        FieldDoc(
          key: 'source',
          type: 'integer',
          description: 'Source entity identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'target',
          type: 'integer',
          description: 'Target entity identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'value',
          type: 'any',
          description: 'Relation payload.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabDefinition',
      description:
          'Inspectable entity template with inheritance and child composition.',
      fields: [
        FieldDoc(
          key: 'extends',
          type: 'string',
          description: 'Base prefab whose component fields are inherited.',
        ),
        FieldDoc(
          key: 'components',
          type: 'ComponentBundle',
          description: 'Reflected native and Lua component fields.',
        ),
        FieldDoc(
          key: 'children',
          type: 'PrefabChild[]',
          description: 'Child instances parented to the created entity.',
        ),
        FieldDoc(
          key: 'setup',
          type: 'PrefabFactory',
          description: 'Optional imperative setup after component insertion.',
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabSpawnRequest',
      description:
          'One root hierarchy requested through a deferred prefab batch.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Registered data prefab to spawn.',
          required: true,
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Absolute scene path assigned after materialization.',
          required: true,
        ),
        FieldDoc(key: 'x', type: 'number', description: 'Root X position.'),
        FieldDoc(key: 'y', type: 'number', description: 'Root Y position.'),
        FieldDoc(key: 'z', type: 'number', description: 'Root Z position.'),
        FieldDoc(
          key: 'components',
          type: 'ComponentBundle',
          description: 'Per-root component overrides.',
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabInstanceInfo',
      description: 'Tracked provenance for one live data-prefab instance.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Live entity id.',
          required: true,
        ),
        FieldDoc(
          key: 'prefab',
          type: 'string',
          description: 'Instantiated prefab name.',
          required: true,
        ),
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Registered scene path.',
          required: true,
        ),
        FieldDoc(
          key: 'revision',
          type: 'integer',
          description: 'Last applied registry revision.',
          required: true,
        ),
        FieldDoc(
          key: 'current_revision',
          type: 'integer',
          description: 'Current registry revision.',
          required: true,
        ),
        FieldDoc(
          key: 'stale',
          type: 'boolean',
          description: 'Whether this prefab or an ancestor changed.',
          required: true,
        ),
        FieldDoc(
          key: 'overrides',
          type: 'ComponentBundle',
          description: 'Explicit per-instance overrides.',
          required: true,
        ),
        FieldDoc(
          key: 'children',
          type: '{[string]:integer}',
          description: 'Tracked composed child entities.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabComponentDiff',
      description: 'Three-way editor values for one changed component.',
      fields: [
        FieldDoc(
          key: 'previous',
          type: 'table|nil',
          description: 'Previously applied prefab value.',
        ),
        FieldDoc(
          key: 'current',
          type: 'table|nil',
          description: 'Current live component value.',
        ),
        FieldDoc(
          key: 'prefab',
          type: 'table|nil',
          description: 'Value resolved from the current prefab.',
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabInstanceDiff',
      description:
          'Inspectable differences between a live entity and its prefab.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Live entity id.',
          required: true,
        ),
        FieldDoc(
          key: 'prefab',
          type: 'string',
          description: 'Prefab name.',
          required: true,
        ),
        FieldDoc(
          key: 'stale',
          type: 'boolean',
          description: 'Whether a relevant definition changed.',
          required: true,
        ),
        FieldDoc(
          key: 'components',
          type: '{[string]:PrefabComponentDiff}',
          description: 'Changed components by reflected name.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'ComponentBatchPatch',
      description: 'One entity and component bundle in a deferred batch patch.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Live entity to update.',
          required: true,
        ),
        FieldDoc(
          key: 'components',
          type: 'ComponentBundle',
          description: 'Components to add or replace.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'ComponentBatchRemoval',
      description: 'Named component removals for one entity in a batch.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Live entity to update.',
          required: true,
        ),
        FieldDoc(
          key: 'components',
          type: 'string[]',
          description: 'Component names removed together.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'PrefabCatalogLoadResult',
      description: 'Result of loading or reloading a versioned prefab catalog.',
      fields: [
        FieldDoc(
          key: 'handle',
          type: 'integer',
          description: 'Typed text-asset handle used for later reloads.',
          required: true,
        ),
        FieldDoc(
          key: 'version',
          type: 'integer',
          description: 'Validated prefab catalog format version.',
          required: true,
        ),
        FieldDoc(
          key: 'names',
          type: 'string[]',
          description: 'Registered prefab names in stable order.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SystemOptions',
      description:
          'Query, ordering, set membership, and condition for a Lua system.',
      fields: [
        FieldDoc(
          key: 'query',
          type: 'QueryFilter',
          description: 'Entity query passed to the system handler.',
        ),
        FieldDoc(
          key: 'before',
          type: 'string|string[]',
          description: 'Systems or sets that must execute later.',
        ),
        FieldDoc(
          key: 'after',
          type: 'string|string[]',
          description: 'Systems or sets that must execute earlier.',
        ),
        FieldDoc(
          key: 'in_set',
          type: 'string',
          description: 'Legacy singular named set this system belongs to.',
        ),
        FieldDoc(
          key: 'in_sets',
          type: 'string|string[]',
          description: 'Named sets this system belongs to.',
        ),
        FieldDoc(
          key: 'run_if',
          type: 'RunCondition',
          description: 'Condition evaluated before each scheduled run.',
        ),
        FieldDoc(
          key: 'events',
          type: 'string|string[]',
          description:
              'Named buffered events passed as the handler third argument.',
        ),
        FieldDoc(
          key: 'event_target',
          type: "integer|'self'",
          description:
              'Optional entity routing filter; self is the behavior entity.',
        ),
        FieldDoc(
          key: 'event_include_broadcast',
          type: 'boolean',
          description:
              'Includes untargeted broadcasts when event_target is set.',
        ),
        FieldDoc(
          key: 'local_state',
          type: 'table',
          description: 'Initial state copied for this registration and passed as the handler fourth argument.',
        ),
        FieldDoc(
          key: 'on_error',
          type: '"continue"|SystemErrorHandler',
          description: 'Continues the schedule after a failed handler, optionally after invoking a callback.',
        ),
        FieldDoc(
          key: 'reads',
          type: 'string|string[]',
          description: 'Components read directly by this system.',
        ),
        FieldDoc(
          key: 'writes',
          type: 'string|string[]',
          description: 'Components mutated directly by this system.',
        ),
        FieldDoc(
          key: 'resource_reads',
          type: 'string|string[]',
          description: 'Named resources read directly by this system.',
        ),
        FieldDoc(
          key: 'resource_writes',
          type: 'string|string[]',
          description: 'Named resources mutated directly by this system.',
        ),
        FieldDoc(
          key: 'exclusive',
          type: 'boolean',
          description: 'Declares unrestricted world access.',
        ),
        FieldDoc(
          key: 'allow_ambiguous_with',
          type: 'string|string[]',
          description:
              'Systems allowed to remain unordered despite an access conflict.',
        ),
        FieldDoc(
          key: 'in_state',
          type: 'StateCondition',
          description: 'Runs only while the named state has this value.',
        ),
        FieldDoc(
          key: 'on_enter',
          type: 'StateCondition',
          description: 'Runs once on entry to the specified state.',
        ),
        FieldDoc(
          key: 'on_exit',
          type: 'StateCondition',
          description: 'Runs once on exit from the specified state.',
        ),
      ],
    ),
    TableDoc(
      name: 'SystemSetOptions',
      description:
          'Shared ordering and condition applied to a named system set.',
      fields: [
        FieldDoc(
          key: 'before',
          type: 'string|string[]',
          description: 'Systems or sets that must execute later.',
        ),
        FieldDoc(
          key: 'after',
          type: 'string|string[]',
          description: 'Systems or sets that must execute earlier.',
        ),
        FieldDoc(
          key: 'run_if',
          type: 'RunCondition',
          description: 'Condition shared by every member of the set.',
        ),
      ],
    ),
    TableDoc(
      name: 'StateCondition',
      description: 'A named Lua state machine and one matching value.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'State-machine name.',
        ),
        FieldDoc(
          key: 'value',
          type: 'StateValue',
          description: 'State value to match.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScriptStateTransition',
      description: 'Payload emitted when a deferred Lua state change applies.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'State-machine name.',
        ),
        FieldDoc(
          key: 'from',
          type: 'StateValue',
          description: 'Previous state.',
        ),
        FieldDoc(key: 'to', type: 'StateValue', description: 'New state.'),
      ],
    ),
    TableDoc(
      name: 'ScriptEvent',
      description:
          'One named Lua event retained by the shared engine event bus.',
      fields: [
        FieldDoc(key: 'name', type: 'string', description: 'Event name.'),
        FieldDoc(
          key: 'source',
          type: 'integer|nil',
          description: 'Optional source entity identifier.',
        ),
        FieldDoc(
          key: 'target',
          type: 'integer|nil',
          description: 'Optional target entity identifier.',
        ),
        FieldDoc(key: 'payload', type: 'any', description: 'Event payload.'),
        FieldDoc(
          key: 'sequence',
          type: 'integer',
          description: 'Monotonic event-bus sequence.',
        ),
      ],
    ),
    TableDoc(
      name: 'EventReadResult',
      description: 'One named event stream and its advanced cursor.',
      fields: [
        FieldDoc(
          key: 'events',
          type: 'ScriptEvent[]',
          description: 'Unseen matching events.',
        ),
        FieldDoc(
          key: 'cursor',
          type: 'integer',
          description: 'Cursor for the next read.',
        ),
        FieldDoc(
          key: 'missed',
          type: 'integer',
          description: 'Events lost because the reader exceeded retention.',
        ),
      ],
    ),
    TableDoc(
      name: 'EventReadAllResult',
      description: 'Merged named event streams and their independent cursors.',
      fields: [
        FieldDoc(
          key: 'events',
          type: 'ScriptEvent[]',
          description: 'Unseen events sorted by send sequence.',
        ),
        FieldDoc(
          key: 'cursors',
          type: '{[string]:integer}',
          description: 'Per-name cursors for the next read.',
        ),
        FieldDoc(
          key: 'missed',
          type: '{[string]:integer}',
          description: 'Per-name retention-overflow counts.',
        ),
      ],
    ),
    TableDoc(
      name: 'StructuralQueryClause',
      description: 'One structural branch used inside QueryFilter.any_of.',
      fields: [
        FieldDoc(
          key: 'with',
          type: 'string[]',
          description: 'Components that must all be present.',
        ),
        FieldDoc(key: 'all', type: 'string[]', description: 'Alias for with.'),
        FieldDoc(
          key: 'any',
          type: 'string[]',
          description: 'At least one component must be present.',
        ),
        FieldDoc(
          key: 'without',
          type: 'string[]',
          description: 'Components that must be absent.',
        ),
        FieldDoc(
          key: 'none',
          type: 'string[]',
          description: 'Alias for without.',
        ),
        FieldDoc(
          key: 'groups',
          type: 'string[]',
          description: 'Scene groups that must all be present.',
        ),
      ],
    ),
    TableDoc(
      name: 'QueryFilter',
      description: 'Declarative ECS filters used by World queries and systems.',
      fields: [
        FieldDoc(
          key: 'with',
          type: 'string[]',
          description: 'Components that must all be present.',
        ),
        FieldDoc(key: 'all', type: 'string[]', description: 'Alias for with.'),
        FieldDoc(
          key: 'any',
          type: 'string[]',
          description: 'At least one component must be present.',
        ),
        FieldDoc(
          key: 'without',
          type: 'string[]',
          description: 'Components that must be absent.',
        ),
        FieldDoc(
          key: 'none',
          type: 'string[]',
          description: 'Alias for without.',
        ),
        FieldDoc(
          key: 'groups',
          type: 'string[]',
          description: 'Required scene groups.',
        ),
        FieldDoc(
          key: 'any_of',
          type: 'StructuralQueryClause[]',
          description: 'Matches when at least one complete structural clause matches, in addition to the outer filter.',
        ),
        FieldDoc(
          key: 'fetch',
          type: 'string|string[]',
          description: 'Components copied into query rows; fetched components are implicitly required.',
        ),
        FieldDoc(
          key: 'fetch_optional',
          type: 'string|string[]',
          description: 'Components copied when present without restricting which entities match.',
        ),
        FieldDoc(
          key: 'has',
          type: 'string|string[]',
          description: 'Component names reported as booleans in QueryRow.has without fetching their values or restricting matches.',
        ),
        FieldDoc(
          key: 'write',
          type: 'string|string[]',
          description: 'Writable components copied into system rows and committed after a successful handler.',
        ),
        FieldDoc(
          key: 'added',
          type: 'string|string[]',
          description: 'Components added since this system or cursor last ran.',
        ),
        FieldDoc(
          key: 'changed',
          type: 'string|string[]',
          description: 'Components added or mutated since the previous run.',
        ),
        FieldDoc(
          key: 'removed',
          type: 'string|string[]',
          description: 'Components removed since the previous run.',
        ),
        FieldDoc(
          key: 'unordered',
          type: 'boolean',
          description: 'Streams packed archetype rows without sorting; use only when iteration order is irrelevant.',
        ),
      ],
    ),
    TableDoc(
      name: 'WorldArchetypeInfo',
      description: 'Stable native and runtime ECS component layout retained by one world.',
      fields: [
        FieldDoc(
          key: 'id',
          type: 'integer',
          description: 'World-local stable archetype identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'components',
          type: 'string[]',
          description: 'Sorted reflected, Lua-defined, or Dart type names in the layout.',
          required: true,
        ),
        FieldDoc(
          key: 'has',
          type: 'table<string, boolean>',
          description: 'Presence booleans requested through QueryFilter.has.',
          required: true,
        ),
        FieldDoc(
          key: 'entities',
          type: 'integer',
          description: 'Number of live entities currently in the layout.',
          required: true,
        ),
        FieldDoc(
          key: 'active',
          type: 'boolean',
          description: 'Whether the layout currently contains entities.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'WorldStorageDiagnostics',
      description:
          'Validated packed ECS storage shape for profiling and tools.',
      fields: [
        FieldDoc(
          key: 'entities',
          type: 'integer',
          description: 'Live entities.',
          required: true,
        ),
        FieldDoc(
          key: 'reserved_entities',
          type: 'integer',
          description: 'Reserved but not yet materialized entities.',
          required: true,
        ),
        FieldDoc(
          key: 'archetypes',
          type: 'integer',
          description: 'Stable layouts retained by the world.',
          required: true,
        ),
        FieldDoc(
          key: 'active_archetypes',
          type: 'integer',
          description: 'Layouts containing live rows.',
          required: true,
        ),
        FieldDoc(
          key: 'packed_rows',
          type: 'integer',
          description: 'Dense entity rows across all layouts.',
          required: true,
        ),
        FieldDoc(
          key: 'packed_columns',
          type: 'integer',
          description: 'Packed component columns across all layouts.',
          required: true,
        ),
        FieldDoc(
          key: 'packed_values',
          type: 'integer',
          description: 'Component values stored across all packed columns.',
          required: true,
        ),
        FieldDoc(
          key: 'component_keys',
          type: 'integer',
          description:
              'Native and runtime component identities known to the world.',
          required: true,
        ),
        FieldDoc(
          key: 'cached_transitions',
          type: 'integer',
          description: 'Reciprocal archetype transition edges.',
          required: true,
        ),
        FieldDoc(
          key: 'pending_commands',
          type: 'integer',
          description: 'Deferred structural commands awaiting flush.',
          required: true,
        ),
        FieldDoc(
          key: 'change_tick',
          type: 'integer',
          description: 'Current world change-detection tick.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'WorldEntityLocation',
      description:
          'Ephemeral dense row occupied by an entity in its current archetype.',
      fields: [
        FieldDoc(
          key: 'archetype',
          type: 'integer',
          description: 'Stable world-local archetype identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'row',
          type: 'integer',
          description: 'Dense row, which may change after structural mutation.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'QueryRow',
      description: 'One live entity and its component snapshots; fields declared by QueryFilter.write are mutable in system handlers.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Matching entity identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'components',
          type: 'table<string, any>',
          description: 'Values keyed by requested fetch/write names; absent optional names are omitted.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'QueryEntityPair',
      description: 'One unique unordered pair from World.query_pairs.',
      fields: [
        FieldDoc(
          key: 'first',
          type: 'integer',
          description: 'First entity identifier.',
          required: true,
        ),
        FieldDoc(
          key: 'second',
          type: 'integer',
          description: 'Second entity identifier.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'QueryRowPair',
      description: 'One unique unordered pair from World.query_row_pairs.',
      fields: [
        FieldDoc(
          key: 'first',
          type: 'QueryRow',
          description: 'First packed row.',
          required: true,
        ),
        FieldDoc(
          key: 'second',
          type: 'QueryRow',
          description: 'Second packed row.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'QueryCursor',
      description: 'Opaque lifecycle position returned by World.query_changes.',
      fields: [
        FieldDoc(
          key: 'world_tick',
          type: 'integer',
          description: 'Unified native and Lua component lifecycle tick.',
        ),
      ],
    ),
    TableDoc(
      name: 'QueryCacheDiagnostics',
      description: 'Aggregate prepared-query cache statistics for one Lua VM.',
      fields: [
        FieldDoc(
          key: 'plans',
          type: 'integer',
          description: 'Distinct structural query plans.',
          required: true,
        ),
        FieldDoc(
          key: 'scanned_archetypes',
          type: 'integer',
          description: 'Total layouts examined across plans.',
          required: true,
        ),
        FieldDoc(
          key: 'matched_archetypes',
          type: 'integer',
          description: 'Total matching layouts retained across plans.',
          required: true,
        ),
        FieldDoc(
          key: 'refreshes',
          type: 'integer',
          description: 'Incremental cache refresh passes.',
          required: true,
        ),
        FieldDoc(
          key: 'archetype_checks',
          type: 'integer',
          description:
              'Actual layout predicate evaluations across all refreshes.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'QueryChangeResult',
      description: 'Incremental query result and its next cursor.',
      fields: [
        FieldDoc(
          key: 'entities',
          type: 'integer[]',
          description: 'Entities matching the query.',
        ),
        FieldDoc(
          key: 'rows',
          type: 'QueryRow[]',
          description:
              'Data rows when the query declares fetch or write names.',
        ),
        FieldDoc(
          key: 'cursor',
          type: 'QueryCursor',
          description: 'Cursor to pass to the next query.',
        ),
        FieldDoc(
          key: 'removals_truncated',
          type: 'boolean',
          description:
              'True when this cursor lagged behind bounded removal history.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneMeshOptions',
      description: 'Backend-neutral primitive mesh definition.',
      fields: [
        FieldDoc(
          key: 'primitive',
          type: '"box"|"sphere"|"plane"|"cylinder"|"capsule"',
          description: 'Primitive shape.',
        ),
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'Width in world units.',
        ),
        FieldDoc(
          key: 'height',
          type: 'number',
          description: 'Height in world units.',
        ),
        FieldDoc(
          key: 'depth',
          type: 'number',
          description: 'Depth in world units.',
        ),
        FieldDoc(
          key: 'radius',
          type: 'number',
          description: 'Radius for rounded primitives.',
        ),
        FieldDoc(
          key: 'render_layer',
          type: 'integer',
          description: 'Render and picking layer mask.',
        ),
        FieldDoc(
          key: 'raycastable',
          type: 'boolean',
          description: 'Whether render-geometry picking tests this mesh.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneRenderPolicyOptions',
      description: 'Per-entity renderer scheduling and lighting policy.',
      fields: [
        FieldDoc(
          key: 'frustum_culled',
          type: 'boolean',
          description: 'Skips bounded subtrees outside the camera frustum.',
        ),
        FieldDoc(
          key: 'light_channel_mask',
          type: 'integer',
          description: 'Eight-bit mask selecting lights that affect meshes.',
        ),
        FieldDoc(
          key: 'shadow_static',
          type: 'boolean',
          description: 'Caches stable shadow casters across frames.',
        ),
        FieldDoc(
          key: 'casts_shadows',
          type: 'boolean',
          description: 'Whether meshes render into shadow maps.',
        ),
        FieldDoc(
          key: 'recursive',
          type: 'boolean',
          description: 'Applies policy to imported descendants.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneVertexAttribute',
      description: 'One named custom per-vertex float stream.',
      fields: [
        FieldDoc(
          key: 'components',
          type: 'integer',
          description: 'Values per vertex, from one through four.',
        ),
        FieldDoc(
          key: 'data',
          type: 'number[]',
          description: 'Tightly packed attribute values.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneProceduralMeshOptions',
      description: 'Structure-of-arrays data for arbitrary GPU geometry.',
      fields: [
        FieldDoc(
          key: 'positions',
          type: 'number[]',
          description: 'XYZ positions.',
        ),
        FieldDoc(
          key: 'normals',
          type: 'number[]',
          description:
              'Optional XYZ normals; generated for triangles when absent.',
        ),
        FieldDoc(
          key: 'tex_coords',
          type: 'number[]',
          description: 'Optional primary UV pairs.',
        ),
        FieldDoc(
          key: 'tex_coords_1',
          type: 'number[]',
          description: 'Optional secondary UV pairs.',
        ),
        FieldDoc(
          key: 'colors',
          type: 'number[]',
          description: 'Optional linear RGBA colors.',
        ),
        FieldDoc(
          key: 'tangents',
          type: 'number[]',
          description: 'Optional XYZW tangents.',
        ),
        FieldDoc(
          key: 'indices',
          type: 'integer[]',
          description: 'Optional vertex indices.',
        ),
        FieldDoc(
          key: 'topology',
          type: 'SceneMeshTopology',
          description: 'Primitive assembly mode.',
        ),
        FieldDoc(
          key: 'dynamic',
          type: 'boolean',
          description: 'Use reusable updatable GPU buffers.',
        ),
        FieldDoc(
          key: 'attributes',
          type: '{[string]: SceneVertexAttribute}',
          description: 'Custom shader vertex streams.',
        ),
        FieldDoc(
          key: 'morph_targets',
          type: 'SceneMorphTarget[]',
          description: 'Additive blend-shape deltas.',
        ),
        FieldDoc(
          key: 'morph_weights',
          type: 'number[]',
          description: 'Per-entity live blend-shape weights.',
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Whether the mesh draws.',
        ),
        FieldDoc(
          key: 'render_layer',
          type: 'integer',
          description: 'Render and picking layer mask.',
        ),
        FieldDoc(
          key: 'raycastable',
          type: 'boolean',
          description: 'Retain CPU data for triangle picking.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneMorphTarget',
      description: 'One additive morph target aligned to the base vertices.',
      fields: [
        FieldDoc(key: 'name', type: 'string', description: 'Target name.'),
        FieldDoc(
          key: 'position_deltas',
          type: 'number[]',
          description: 'XYZ position deltas.',
        ),
        FieldDoc(
          key: 'normal_deltas',
          type: 'number[]',
          description: 'Optional XYZ normal deltas.',
        ),
        FieldDoc(
          key: 'tangent_deltas',
          type: 'number[]',
          description: 'Optional XYZ tangent deltas.',
        ),
        FieldDoc(
          key: 'default_weight',
          type: 'number',
          description: 'Initial weight when live weights are absent.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneSemanticsOptions',
      description: 'Projected accessibility metadata for a 3D entity.',
      fields: [
        FieldDoc(key: 'label', type: 'string', description: 'Spoken label.'),
        FieldDoc(key: 'value', type: 'string', description: 'Spoken value.'),
        FieldDoc(key: 'hint', type: 'string', description: 'Interaction hint.'),
        FieldDoc(
          key: 'button',
          type: 'boolean',
          description: 'Whether the entity behaves as a button.',
        ),
        FieldDoc(
          key: 'sort_order',
          type: 'number',
          description: 'Accessibility traversal order.',
        ),
        FieldDoc(
          key: 'text_direction',
          type: '"ambient"|"ltr"|"rtl"',
          description: 'Direction used to read semantic text.',
        ),
        FieldDoc(
          key: 'occlusion_hiding',
          type: 'boolean',
          description: 'Hides semantics while scene geometry occludes it.',
        ),
        FieldDoc(
          key: 'bounds_min',
          type: 'Vec3',
          description: 'Optional local focus bounds minimum.',
        ),
        FieldDoc(
          key: 'bounds_max',
          type: 'Vec3',
          description: 'Optional local focus bounds maximum.',
        ),
        FieldDoc(
          key: 'actions',
          type: '("tap"|"long_press"|"increase"|"decrease"|"focus_gained"|"focus_lost")[]',
          description: 'Actions dispatched to the host action handler.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAnimationOptions',
      description: 'One concurrently blendable model animation clip.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Imported or script-authored clip name.',
          required: true,
        ),
        FieldDoc(
          key: 'playing',
          type: 'boolean',
          description: 'Whether playback advances.',
        ),
        FieldDoc(
          key: 'loop',
          type: 'boolean',
          description: 'Whether playback wraps.',
        ),
        FieldDoc(
          key: 'weight',
          type: 'number',
          description: 'Blend weight from 0 to 1.',
        ),
        FieldDoc(
          key: 'speed',
          type: 'number',
          description: 'Playback rate; negative reverses.',
        ),
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'Initial playback position in seconds.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAnimationKeyframe',
      description: 'One key in a script-authored animation timeline.',
      fields: [
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'Non-negative time in seconds.',
          required: true,
        ),
        FieldDoc(
          key: 'value',
          type: 'number[]',
          description: 'XYZ, XYZW quaternion, or a vector of morph weights.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAnimationChannelOptions',
      description: 'A named-node property timeline.',
      fields: [
        FieldDoc(
          key: 'node',
          type: 'string',
          description: 'Target node name; empty targets the model root.',
        ),
        FieldDoc(
          key: 'property',
          type: '"translation"|"rotation"|"scale"|"weights"',
          description: 'Animated local property.',
          required: true,
        ),
        FieldDoc(
          key: 'keys',
          type: 'SceneAnimationKeyframe[]',
          description: 'Ordered keyframes.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAuthoredAnimationOptions',
      description: 'A reusable animation authored entirely in Lua.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Unique clip name.',
          required: true,
        ),
        FieldDoc(
          key: 'channels',
          type: 'SceneAnimationChannelOptions[]',
          description: 'Transform and morph timelines.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneModelNodeOverrideOptions',
      description: 'Partial override for a node inside an imported model.',
      fields: [
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Node and subtree visibility.',
        ),
        FieldDoc(
          key: 'position',
          type: 'Vec3',
          description: 'Local translation.',
        ),
        FieldDoc(
          key: 'rotation',
          type: 'Vec4',
          description: 'Normalized local XYZW quaternion.',
        ),
        FieldDoc(
          key: 'rotation_euler',
          type: 'Vec3',
          description: 'Local XYZ Euler rotation in radians.',
        ),
        FieldDoc(key: 'scale', type: 'Vec3', description: 'Local scale.'),
        FieldDoc(
          key: 'morph_weights',
          type: 'number[]',
          description: 'Facial or mesh morph weights in imported target order.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneModelNodeState',
      description: 'Latest model-load or reconciliation snapshot of one imported model node.',
      fields: [
        FieldDoc(
          key: 'path',
          type: 'string',
          description: 'Stable child-index path.',
          required: true,
        ),
        FieldDoc(
          key: 'name_path',
          type: 'string',
          description: 'Readable hierarchy path.',
          required: true,
        ),
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Imported node name.',
          required: true,
        ),
        FieldDoc(
          key: 'parent_path',
          type: 'string|nil',
          description: 'Parent index path.',
          required: true,
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Current visibility.',
          required: true,
        ),
        FieldDoc(
          key: 'position',
          type: 'Vec3',
          description: 'Current local position.',
          required: true,
        ),
        FieldDoc(
          key: 'rotation',
          type: 'Vec4',
          description: 'Current local XYZW rotation.',
          required: true,
        ),
        FieldDoc(
          key: 'scale',
          type: 'Vec3',
          description: 'Current local scale.',
          required: true,
        ),
        FieldDoc(
          key: 'world_position',
          type: 'Vec3',
          description: 'Current world position.',
          required: true,
        ),
        FieldDoc(
          key: 'morph_target_names',
          type: 'string[]',
          description: 'Imported morph names.',
          required: true,
        ),
        FieldDoc(
          key: 'morph_weights',
          type: 'number[]|nil',
          description: 'Current morph weights.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAnimationControlOptions',
      description: 'Partial update for an imported animation clip.',
      fields: [
        FieldDoc(
          key: 'playing',
          type: 'boolean',
          description: 'Pause or resume.',
        ),
        FieldDoc(
          key: 'loop',
          type: 'boolean',
          description: 'Wrap at clip boundaries.',
        ),
        FieldDoc(
          key: 'weight',
          type: 'number',
          description: 'Blend weight from 0 to 1.',
        ),
        FieldDoc(
          key: 'speed',
          type: 'number',
          description: 'Rate multiplier; negative reverses.',
        ),
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'Seek position in seconds.',
        ),
        FieldDoc(
          key: 'replay',
          type: 'boolean',
          description: 'Seek to zero and start playback.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAnimationState',
      description: 'Requested ECS playback state for a model clip.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Imported or script-authored clip name.',
          required: true,
        ),
        FieldDoc(
          key: 'playing',
          type: 'boolean',
          description: 'Whether playback advances.',
          required: true,
        ),
        FieldDoc(
          key: 'loop',
          type: 'boolean',
          description: 'Whether playback wraps.',
          required: true,
        ),
        FieldDoc(
          key: 'weight',
          type: 'number',
          description: 'Blend weight.',
          required: true,
        ),
        FieldDoc(
          key: 'speed',
          type: 'number',
          description: 'Playback rate.',
          required: true,
        ),
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'Most recently requested seek position.',
          required: true,
        ),
        FieldDoc(
          key: 'seek_revision',
          type: 'integer',
          description: 'Monotonic seek command revision.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneModelOptions',
      description: 'Imported Flutter Scene model and playback settings.',
      fields: [
        FieldDoc(key: 'path', type: 'string', description: 'Asset path.'),
        FieldDoc(
          key: 'kind',
          type: '"model"|"fscene"',
          description:
              'GLB/runtime model source or generated Flutter Scene document.',
        ),
        FieldDoc(
          key: 'package',
          type: 'string',
          description: 'Optional package used to disambiguate fscene assets.',
        ),
        FieldDoc(
          key: 'apply_stage',
          type: 'boolean',
          description: 'Applies the fscene environment, exposure, sky, and stage settings to the active renderer.',
        ),
        FieldDoc(
          key: 'lazy_subtrees',
          type: 'string[]',
          description:
              'Named lazy prefab placeholders to stream when the fscene loads.',
        ),
        FieldDoc(
          key: 'stream_all_lazy_subtrees',
          type: 'boolean',
          description: 'Streams every lazy prefab placeholder in the fscene.',
        ),
        FieldDoc(
          key: 'source',
          type: 'string',
          description: 'Host-registered runtime model source for downloaded, generated, or multi-file content.',
        ),
        FieldDoc(
          key: 'subtree',
          type: 'string',
          description: 'Optional imported subtree selector.',
        ),
        FieldDoc(
          key: 'material_variant',
          type: 'string',
          description: 'KHR_materials_variants name.',
        ),
        FieldDoc(
          key: 'animation',
          type: 'string',
          description: 'Animation clip name.',
        ),
        FieldDoc(
          key: 'auto_play',
          type: 'boolean',
          description: 'Starts the selected animation automatically.',
        ),
        FieldDoc(
          key: 'animations',
          type: 'SceneAnimationOptions[]',
          description: 'Concurrent clips blended by weight.',
        ),
        FieldDoc(
          key: 'authored_animations',
          type: 'SceneAuthoredAnimationOptions[]',
          description: 'Reusable transform and morph clips defined in Lua.',
        ),
        FieldDoc(
          key: 'node_overrides',
          type: '{[string]: SceneModelNodeOverrideOptions}',
          description:
              'Initial node overrides keyed by name, hierarchy, or index path.',
        ),
        FieldDoc(
          key: 'render_layer',
          type: 'integer',
          description: 'Render and picking layer mask.',
        ),
        FieldDoc(
          key: 'raycastable',
          type: 'boolean',
          description: 'Whether picking tests this imported subtree.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneModelVariantState',
      description:
          'Requested and renderer-discovered KHR_materials_variants state.',
      fields: [
        FieldDoc(
          key: 'requested',
          type: 'string|nil',
          description: 'Variant requested in ECS, or nil for source defaults.',
          required: true,
        ),
        FieldDoc(
          key: 'selected',
          type: 'string|nil',
          description: 'Variant applied by the loaded Flutter Scene model.',
          required: true,
        ),
        FieldDoc(
          key: 'available',
          type: 'string[]',
          description: 'Variant names discovered across the model subtree.',
          required: true,
        ),
        FieldDoc(
          key: 'loaded',
          type: 'boolean',
          description: 'Whether renderer inventory is available.',
          required: true,
        ),
        FieldDoc(
          key: 'error',
          type: 'string|nil',
          description: 'Selection error, such as an unknown variant.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneWidgetSurfaceOptions',
      description: 'Host-registered Flutter widget capture in world space.',
      fields: [
        FieldDoc(
          key: 'slot',
          type: 'string',
          description: 'Name registered by the Flutter host.',
        ),
        FieldDoc(key: 'width', type: 'number', description: 'Logical width.'),
        FieldDoc(key: 'height', type: 'number', description: 'Logical height.'),
        FieldDoc(
          key: 'pixel_ratio',
          type: 'number',
          description: 'Texture pixels per logical pixel.',
        ),
        FieldDoc(
          key: 'world_height',
          type: 'number',
          description: 'Surface height in world units.',
        ),
        FieldDoc(
          key: 'update',
          type: '"every_frame"|"interval"|"manual"',
          description: 'Widget texture capture policy.',
        ),
        FieldDoc(
          key: 'interval_seconds',
          type: 'number',
          description: 'Capture interval for interval mode.',
        ),
        FieldDoc(
          key: 'input',
          type: '"automatic"|"manual"',
          description: 'Pointer forwarding mode.',
        ),
        FieldDoc(
          key: 'occlusion_hiding',
          type: 'boolean',
          description: 'Hides hosted semantics while occluded.',
        ),
        FieldDoc(key: 'visible', type: 'boolean', description: 'Visibility.'),
      ],
    ),
    TableDoc(
      name: 'SceneSplatOptions',
      description: 'Gaussian-splat asset and live rendering controls.',
      fields: [
        FieldDoc(
          key: 'asset',
          type: 'string',
          description: 'Registered .ply or .splat asset path.',
        ),
        FieldDoc(key: 'opacity', type: 'number', description: 'Opacity 0..1.'),
        FieldDoc(
          key: 'splat_scale',
          type: 'number',
          description: 'Footprint scale multiplier.',
        ),
        FieldDoc(key: 'tint', type: 'Vec4', description: 'Linear RGBA tint.'),
        FieldDoc(
          key: 'sh_degree',
          type: 'integer',
          description: 'Spherical-harmonic degree.',
        ),
        FieldDoc(
          key: 'antialiased',
          type: 'boolean',
          description: 'Small-footprint opacity compensation.',
        ),
        FieldDoc(
          key: 'crop',
          type: 'SceneInstanceOptions',
          description: 'Optional unit-cube crop transform.',
        ),
        FieldDoc(
          key: 'crop_mode',
          type: '"include"|"exclude"',
          description: 'Whether crop keeps or rejects contained splats.',
        ),
        FieldDoc(key: 'visible', type: 'boolean', description: 'Visibility.'),
      ],
    ),
    TableDoc(
      name: 'SceneLineSegment',
      description: 'Two endpoints in line-batch local space.',
      fields: [
        FieldDoc(key: 'start', type: 'Vec3', description: 'Start endpoint.'),
        FieldDoc(key: 'end', type: 'Vec3', description: 'End endpoint.'),
        FieldDoc(
          key: 'start_normal',
          type: 'Vec3',
          description: 'Optional source-surface normal at the start.',
        ),
        FieldDoc(
          key: 'end_normal',
          type: 'Vec3',
          description: 'Optional source-surface normal at the end.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneLineSegmentsOptions',
      description: 'GPU-expanded camera-facing line segment batch.',
      fields: [
        FieldDoc(
          key: 'segments',
          type: 'SceneLineSegment[]',
          description: 'Disconnected endpoint pairs.',
        ),
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'World-space ribbon width.',
        ),
        FieldDoc(
          key: 'normal_offset',
          type: 'number',
          description: 'Optional surface offset for derived edges.',
        ),
        FieldDoc(key: 'visible', type: 'boolean', description: 'Visibility.'),
      ],
    ),
    TableDoc(
      name: 'ScenePolylineOptions',
      description: 'Native continuous camera-facing Flutter Scene polyline.',
      fields: [
        FieldDoc(
          key: 'points',
          type: 'Vec3[]',
          description: 'At least two local-space control points.',
        ),
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'Default positive line width.',
        ),
        FieldDoc(
          key: 'width_mode',
          type: '"screen_pixels"|"world_units"',
          description: 'Whether width remains fixed on screen or in the world.',
        ),
        FieldDoc(
          key: 'cap',
          type: '"butt"|"round"',
          description: 'Polyline endpoint shape.',
        ),
        FieldDoc(
          key: 'dash_length',
          type: 'number',
          description: 'Optional positive dash length in scene units.',
        ),
        FieldDoc(
          key: 'gap_length',
          type: 'number',
          description: 'Optional positive gap length in scene units.',
        ),
        FieldDoc(
          key: 'dash_cap',
          type: '"butt"|"round"',
          description: 'Cap used on individual dashes.',
        ),
        FieldDoc(
          key: 'vertex_widths',
          type: 'number[]',
          description: 'Optional taper width for every point.',
        ),
        FieldDoc(
          key: 'vertex_colors',
          type: 'Vec4[]',
          description: 'Optional linear RGBA color for every point.',
        ),
        FieldDoc(
          key: 'draw_start',
          type: 'number',
          description: 'Visible arc-length start fraction from zero to one.',
        ),
        FieldDoc(
          key: 'draw_end',
          type: 'number',
          description: 'Visible arc-length end fraction from zero to one.',
        ),
        FieldDoc(key: 'visible', type: 'boolean', description: 'Visibility.'),
      ],
    ),
    TableDoc(
      name: 'ScenePolylineUpdate',
      description: 'Mutable retained-polyline values.',
      fields: [
        FieldDoc(
          key: 'points',
          type: 'Vec3[]',
          description: 'Replacement points.',
        ),
        FieldDoc(
          key: 'vertex_widths',
          type: 'number[]',
          description: 'Replacement taper widths.',
        ),
        FieldDoc(
          key: 'vertex_colors',
          type: 'Vec4[]',
          description: 'Replacement point colors.',
        ),
        FieldDoc(
          key: 'draw_start',
          type: 'number',
          description: 'Start fraction.',
        ),
        FieldDoc(key: 'draw_end', type: 'number', description: 'End fraction.'),
        FieldDoc(key: 'visible', type: 'boolean', description: 'Visibility.'),
      ],
    ),
    TableDoc(
      name: 'SceneCullingPlane',
      description: 'Additional world-space view culling half-space.',
      fields: [
        FieldDoc(
          key: 'normal',
          type: 'Vec3',
          description: 'Half-space normal.',
        ),
        FieldDoc(
          key: 'constant',
          type: 'number',
          description: 'Plane constant in normal dot point + constant.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneCameraOptions',
      description: 'Portable perspective or orthographic camera lens.',
      fields: [
        FieldDoc(
          key: 'active',
          type: 'boolean',
          description:
              'Makes this the first active camera in stable entity order.',
        ),
        FieldDoc(
          key: 'projection',
          type: '"perspective"|"orthographic"',
          description: 'Lens projection mode.',
        ),
        FieldDoc(
          key: 'fov',
          type: 'number',
          description: 'Perspective vertical field of view in radians.',
        ),
        FieldDoc(
          key: 'orthographic_height',
          type: 'number',
          description: 'Orthographic vertical world-space span.',
        ),
        FieldDoc(
          key: 'near',
          type: 'number',
          description: 'Positive near clipping distance.',
        ),
        FieldDoc(
          key: 'far',
          type: 'number',
          description: 'Far clipping distance greater than near.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePhysicalCameraOptions',
      description: 'Photographic exposure settings.',
      fields: [
        FieldDoc(
          key: 'aperture',
          type: 'number',
          description: 'Positive aperture in f-stops.',
        ),
        FieldDoc(
          key: 'shutter_speed',
          type: 'number',
          description: 'Positive shutter duration in seconds.',
        ),
        FieldDoc(
          key: 'iso',
          type: 'number',
          description: 'Positive sensor ISO.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneRendererOptions',
      description: 'Root renderer quality and resolution policy.',
      fields: [
        FieldDoc(
          key: 'anti_aliasing',
          type: '"none"|"msaa"|"fxaa"|"smaa"|"taa"|"auto"',
          description:
              'Root antialiasing mode; auto resolves against GPU support.',
        ),
        FieldDoc(
          key: 'render_scale',
          type: 'number',
          description: 'Positive display-relative screen rendering scale.',
        ),
        FieldDoc(
          key: 'filter_quality',
          type: '"none"|"low"|"medium"|"high"',
          description: 'Screen-view composition sampling quality.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneRenderViewOptions',
      description: 'Screen viewport or named offscreen render target.',
      fields: [
        FieldDoc(
          key: 'target',
          type: 'string',
          description: 'Named offscreen texture; omit for screen.',
        ),
        FieldDoc(
          key: 'target_width',
          type: 'integer',
          description: 'Offscreen physical width.',
        ),
        FieldDoc(
          key: 'target_height',
          type: 'integer',
          description: 'Offscreen physical height.',
        ),
        FieldDoc(
          key: 'target_filter',
          type: '"linear"|"nearest"',
          description:
              'Sampling filter used by materials displaying the target.',
        ),
        FieldDoc(
          key: 'target_wrap',
          type: '"clamp_to_edge"|"repeat"|"mirror"',
          description: 'UV addressing used by materials displaying the target.',
        ),
        FieldDoc(
          key: 'update',
          type: '"every_frame"|"interval"|"manual"',
          description: 'Offscreen refresh policy.',
        ),
        FieldDoc(
          key: 'interval_seconds',
          type: 'number',
          description: 'Interval refresh period.',
        ),
        FieldDoc(key: 'viewport_x', type: 'number', description: 'Screen x.'),
        FieldDoc(key: 'viewport_y', type: 'number', description: 'Screen y.'),
        FieldDoc(
          key: 'viewport_width',
          type: 'number',
          description: 'Normalized screen width.',
        ),
        FieldDoc(
          key: 'viewport_height',
          type: 'number',
          description: 'Normalized screen height.',
        ),
        FieldDoc(
          key: 'layer_mask',
          type: 'integer',
          description: 'Visible render-layer bit mask.',
        ),
        FieldDoc(key: 'order', type: 'integer', description: 'View order.'),
        FieldDoc(
          key: 'anti_aliasing',
          type: '"inherit"|"none"|"msaa"|"fxaa"|"smaa"|"taa"|"auto"',
          description: 'Per-view antialiasing override.',
        ),
        FieldDoc(
          key: 'render_scale',
          type: 'number',
          description: 'Screen rendering resolution multiplier.',
        ),
        FieldDoc(
          key: 'filter_quality',
          type: '"inherit"|"none"|"low"|"medium"|"high"',
          description: 'Screen composition sampling quality.',
        ),
        FieldDoc(
          key: 'culling_planes',
          type: 'SceneCullingPlane[]',
          description: 'Additional portal/horizon culling planes.',
        ),
      ],
    ),
    TableDoc(
      name: 'RenderGraphCaptureOptions',
      description: 'Limits for a one-frame Flutter Scene graph capture.',
      fields: [
        FieldDoc(
          key: 'view_index',
          type: 'integer',
          description: 'Zero-based screen render-view index.',
        ),
        FieldDoc(
          key: 'capture_images',
          type: 'boolean',
          description: 'Whether GPU texture copies should be captured.',
        ),
        FieldDoc(
          key: 'thumbnail_max_dimension',
          type: 'integer',
          description: 'Longest thumbnail edge; zero disables thumbnails.',
        ),
        FieldDoc(
          key: 'full_resolution',
          type: 'boolean',
          description: 'Also retain full-resolution GPU snapshots.',
        ),
        FieldDoc(
          key: 'only_keys',
          type: 'string[]',
          description: 'Optional resource-key image filter.',
        ),
        FieldDoc(
          key: 'timeout_seconds',
          type: 'number',
          description: 'Failure timeout when no matching frame renders.',
        ),
      ],
    ),
    TableDoc(
      name: 'RenderGraphCapturedPass',
      description: 'One measured render-graph pass.',
      fields: [
        FieldDoc(key: 'name', type: 'string', description: 'Pass name.'),
        FieldDoc(key: 'index', type: 'integer', description: 'Graph index.'),
        FieldDoc(
          key: 'cpu_microseconds',
          type: 'integer',
          description: 'CPU execution duration.',
        ),
        FieldDoc(key: 'reads', type: 'string[]', description: 'Read keys.'),
        FieldDoc(key: 'writes', type: 'string[]', description: 'Written keys.'),
      ],
    ),
    TableDoc(
      name: 'RenderGraphCapturedResource',
      description: 'Portable metadata for one captured resource write.',
      fields: [
        FieldDoc(key: 'key', type: 'string', description: 'Resource key.'),
        FieldDoc(
          key: 'pass_index',
          type: 'integer',
          description: 'Writer pass.',
        ),
        FieldDoc(key: 'debug_name', type: 'string', description: 'Debug name.'),
        FieldDoc(key: 'width', type: 'integer', description: 'Pixel width.'),
        FieldDoc(key: 'height', type: 'integer', description: 'Pixel height.'),
        FieldDoc(key: 'format', type: 'string', description: 'Pixel format.'),
        FieldDoc(
          key: 'sample_count',
          type: 'integer',
          description: 'MSAA samples.',
        ),
        FieldDoc(
          key: 'storage_mode',
          type: 'string',
          description: 'GPU storage mode.',
        ),
        FieldDoc(
          key: 'is_texture',
          type: 'boolean',
          description: 'Texture flag.',
        ),
        FieldDoc(
          key: 'byte_length',
          type: 'integer',
          description: 'Packed-data bytes.',
        ),
        FieldDoc(
          key: 'shader_readable',
          type: 'boolean',
          description: 'Readable flag.',
        ),
        FieldDoc(
          key: 'snapshot_failed',
          type: 'boolean',
          description: 'Copy failure.',
        ),
        FieldDoc(
          key: 'has_snapshot',
          type: 'boolean',
          description: 'Full copy exists.',
        ),
        FieldDoc(
          key: 'has_thumbnail',
          type: 'boolean',
          description: 'Thumbnail exists.',
        ),
      ],
    ),
    TableDoc(
      name: 'RenderGraphCapture',
      description: 'Portable product of one captured render frame.',
      fields: [
        FieldDoc(
          key: 'pixel_width',
          type: 'integer',
          description: 'View width.',
        ),
        FieldDoc(
          key: 'pixel_height',
          type: 'integer',
          description: 'View height.',
        ),
        FieldDoc(
          key: 'total_cpu_microseconds',
          type: 'integer',
          description: 'Sum of measured pass CPU durations.',
        ),
        FieldDoc(
          key: 'passes',
          type: 'RenderGraphCapturedPass[]',
          description: 'Executed passes.',
        ),
        FieldDoc(
          key: 'resources',
          type: 'RenderGraphCapturedResource[]',
          description: 'Observed resource writes.',
        ),
      ],
    ),
    TableDoc(
      name: 'RenderGraphCaptureState',
      description: 'Current render diagnostics state.',
      fields: [
        FieldDoc(
          key: 'available',
          type: 'boolean',
          description: 'Backend exists.',
        ),
        FieldDoc(
          key: 'capturing',
          type: 'boolean',
          description: 'Capture pending.',
        ),
        FieldDoc(
          key: 'revision',
          type: 'integer',
          description: 'Result revision.',
        ),
        FieldDoc(
          key: 'has_capture',
          type: 'boolean',
          description: 'Result exists.',
        ),
        FieldDoc(
          key: 'error',
          type: 'string',
          description: 'Last failure message.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneTextureSamplingOptions',
      description: 'Sampling policy for a cooked static texture asset.',
      fields: [
        FieldDoc(
          key: 'mipmaps',
          type: 'boolean',
          description: 'Sample the cooked mip chain.',
        ),
        FieldDoc(
          key: 'min_filter',
          type: '"nearest"|"linear"',
          description: 'Minification filter.',
        ),
        FieldDoc(
          key: 'mag_filter',
          type: '"nearest"|"linear"',
          description: 'Magnification filter.',
        ),
        FieldDoc(
          key: 'mip_filter',
          type: '"nearest"|"linear"',
          description: 'Mip-level filter.',
        ),
        FieldDoc(
          key: 'max_anisotropy',
          type: 'integer',
          description: 'Maximum anisotropy; one disables it.',
        ),
        FieldDoc(
          key: 'address_mode',
          type: '"repeat"|"clamp_to_edge"|"mirror_repeat"',
          description: 'UV addressing outside zero to one.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneTextureAtlasOptions',
      description: 'One tile in a uniform padded texture atlas.',
      fields: [
        FieldDoc(
          key: 'columns',
          type: 'integer',
          description: 'Atlas columns.',
        ),
        FieldDoc(key: 'rows', type: 'integer', description: 'Atlas rows.'),
        FieldDoc(
          key: 'tile_size',
          type: 'integer',
          description: 'Content edge length in texels.',
        ),
        FieldDoc(
          key: 'index',
          type: 'integer',
          description: 'Zero-based row-major tile index.',
        ),
        FieldDoc(
          key: 'padding',
          type: 'integer',
          description: 'Gutter texels around every tile.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneTextureOptions',
      description: 'One texture source plus a glTF-style UV transform.',
      fields: [
        FieldDoc(
          key: 'asset',
          type: 'string',
          description: 'Texture asset path.',
        ),
        FieldDoc(
          key: 'render_target',
          type: 'string',
          description: 'Named Scene render target sampled live.',
        ),
        FieldDoc(
          key: 'live_source',
          type: 'string',
          description: 'Host-registered camera, video, widget, or native texture source.',
        ),
        FieldDoc(
          key: 'sampling',
          type: 'SceneTextureSamplingOptions',
          description: 'Static asset sampling and mip policy.',
        ),
        FieldDoc(
          key: 'atlas',
          type: 'SceneTextureAtlasOptions',
          description: 'Optional uniform atlas tile selection.',
        ),
        FieldDoc(
          key: 'tex_coord',
          type: '0|1',
          description: 'UV channel index.',
        ),
        FieldDoc(key: 'offset', type: 'Vec2', description: 'UV offset.'),
        FieldDoc(key: 'scale', type: 'Vec2', description: 'UV scale.'),
        FieldDoc(
          key: 'rotation',
          type: 'number',
          description: 'UV rotation in radians.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneMaterialTextures',
      description: 'Named Flutter Scene material texture slots.',
      fields: [
        FieldDoc(
          key: 'base_color',
          type: 'SceneTextureOptions',
          description: 'Albedo or unlit/sprite color.',
        ),
        FieldDoc(
          key: 'metallic_roughness',
          type: 'SceneTextureOptions',
          description: 'Blue metallic and green roughness channels.',
        ),
        FieldDoc(
          key: 'normal',
          type: 'SceneTextureOptions',
          description: 'Tangent-space normal map.',
        ),
        FieldDoc(
          key: 'emissive',
          type: 'SceneTextureOptions',
          description: 'Emissive color.',
        ),
        FieldDoc(
          key: 'occlusion',
          type: 'SceneTextureOptions',
          description: 'Ambient occlusion.',
        ),
        FieldDoc(
          key: 'lightmap',
          type: 'SceneTextureOptions',
          description: 'Baked lighting.',
        ),
        FieldDoc(
          key: 'specular',
          type: 'SceneTextureOptions',
          description: 'Specular strength.',
        ),
        FieldDoc(
          key: 'specular_color',
          type: 'SceneTextureOptions',
          description: 'Specular color.',
        ),
        FieldDoc(
          key: 'clearcoat',
          type: 'SceneTextureOptions',
          description: 'Clearcoat weight.',
        ),
        FieldDoc(
          key: 'clearcoat_roughness',
          type: 'SceneTextureOptions',
          description: 'Clearcoat roughness.',
        ),
        FieldDoc(
          key: 'clearcoat_normal',
          type: 'SceneTextureOptions',
          description: 'Clearcoat normal.',
        ),
        FieldDoc(
          key: 'sheen_color',
          type: 'SceneTextureOptions',
          description: 'Sheen color.',
        ),
        FieldDoc(
          key: 'sheen_roughness',
          type: 'SceneTextureOptions',
          description: 'Sheen roughness.',
        ),
        FieldDoc(
          key: 'transmission',
          type: 'SceneTextureOptions',
          description: 'Specular transmission.',
        ),
        FieldDoc(
          key: 'diffuse_transmission',
          type: 'SceneTextureOptions',
          description: 'Diffuse transmission.',
        ),
        FieldDoc(
          key: 'diffuse_transmission_color',
          type: 'SceneTextureOptions',
          description: 'Diffuse transmission color.',
        ),
        FieldDoc(
          key: 'thickness',
          type: 'SceneTextureOptions',
          description: 'Volume thickness.',
        ),
        FieldDoc(
          key: 'iridescence',
          type: 'SceneTextureOptions',
          description: 'Iridescence weight.',
        ),
        FieldDoc(
          key: 'iridescence_thickness',
          type: 'SceneTextureOptions',
          description: 'Iridescent film thickness.',
        ),
        FieldDoc(
          key: 'anisotropy',
          type: 'SceneTextureOptions',
          description: 'Anisotropy strength and direction.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneMaterialOptions',
      description:
          'Portable unlit, PBR, sprite, shadow-catcher, or custom material.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"unlit"|"pbr"|"physically_based"|"sprite"|"shadow_catcher"|"shader"|"fmat"',
          description: 'Shading model.',
        ),
        FieldDoc(
          key: 'color',
          type: 'string',
          description: 'Hex base color such as #44ccff or #ff44ccff.',
        ),
        FieldDoc(
          key: 'metallic',
          type: 'number',
          description: 'Metallic response from 0 to 1.',
        ),
        FieldDoc(
          key: 'roughness',
          type: 'number',
          description: 'Surface roughness from 0 to 1.',
        ),
        FieldDoc(
          key: 'emissive',
          type: 'number',
          description: 'Emission strength.',
        ),
        FieldDoc(
          key: 'emissive_color',
          type: 'string',
          description: 'Linearized emissive color multiplied by strength.',
        ),
        FieldDoc(
          key: 'opacity',
          type: 'number',
          description: 'Surface opacity.',
        ),
        FieldDoc(
          key: 'alpha_mode',
          type: '"opaque"|"mask"|"blend"',
          description: 'Alpha rendering mode.',
        ),
        FieldDoc(
          key: 'alpha_cutoff',
          type: 'number',
          description: 'Mask cutoff.',
        ),
        FieldDoc(
          key: 'vertex_color_weight',
          type: 'number',
          description: 'Vertex-color influence.',
        ),
        FieldDoc(
          key: 'normal_scale',
          type: 'number',
          description: 'Normal-map strength.',
        ),
        FieldDoc(
          key: 'occlusion_strength',
          type: 'number',
          description: 'Occlusion-map strength.',
        ),
        FieldDoc(
          key: 'specular',
          type: 'number',
          description: 'Dielectric specular strength.',
        ),
        FieldDoc(
          key: 'specular_color',
          type: 'string',
          description: 'Dielectric specular tint.',
        ),
        FieldDoc(
          key: 'ior',
          type: 'number',
          description: 'Index of refraction.',
        ),
        FieldDoc(
          key: 'clearcoat',
          type: 'number',
          description: 'Clearcoat layer weight.',
        ),
        FieldDoc(
          key: 'clearcoat_roughness',
          type: 'number',
          description: 'Clearcoat roughness.',
        ),
        FieldDoc(
          key: 'clearcoat_normal_scale',
          type: 'Vec2',
          description: 'Clearcoat tangent-space normal XY strength.',
        ),
        FieldDoc(
          key: 'sheen_color',
          type: 'string',
          description: 'Sheen color.',
        ),
        FieldDoc(
          key: 'sheen_roughness',
          type: 'number',
          description: 'Sheen roughness.',
        ),
        FieldDoc(
          key: 'transmission',
          type: 'number',
          description: 'Specular transmission.',
        ),
        FieldDoc(
          key: 'diffuse_transmission',
          type: 'number',
          description: 'Diffuse transmission.',
        ),
        FieldDoc(
          key: 'diffuse_transmission_color',
          type: 'string',
          description: 'Diffuse transmission tint.',
        ),
        FieldDoc(
          key: 'thickness',
          type: 'number',
          description: 'Volume thickness.',
        ),
        FieldDoc(
          key: 'attenuation_distance',
          type: 'number',
          description: 'Volume attenuation distance.',
        ),
        FieldDoc(
          key: 'attenuation_color',
          type: 'string',
          description: 'Volume attenuation color.',
        ),
        FieldDoc(
          key: 'dispersion',
          type: 'number',
          description: 'Chromatic dispersion strength.',
        ),
        FieldDoc(
          key: 'iridescence',
          type: 'number',
          description: 'Iridescence strength.',
        ),
        FieldDoc(
          key: 'iridescence_ior',
          type: 'number',
          description: 'Iridescent film IOR.',
        ),
        FieldDoc(
          key: 'iridescence_thickness_minimum',
          type: 'number',
          description: 'Minimum film thickness.',
        ),
        FieldDoc(
          key: 'iridescence_thickness_maximum',
          type: 'number',
          description: 'Maximum film thickness.',
        ),
        FieldDoc(
          key: 'anisotropy',
          type: 'number',
          description: 'Anisotropic response.',
        ),
        FieldDoc(
          key: 'anisotropy_rotation',
          type: 'number',
          description: 'Anisotropy direction in radians.',
        ),
        FieldDoc(
          key: 'lightmap_intensity',
          type: 'number',
          description: 'Baked-light texture multiplier.',
        ),
        FieldDoc(
          key: 'lightmap_rgbm',
          type: 'boolean',
          description: 'Decode the lightmap as RGBM-encoded HDR.',
        ),
        FieldDoc(
          key: 'sprite_blend_mode',
          type: '"alpha"|"additive"',
          description: 'Sprite compositing mode.',
        ),
        FieldDoc(
          key: 'soft_depth_fade',
          type: 'number',
          description: 'Soft-particle intersection fade.',
        ),
        FieldDoc(
          key: 'camera_near_fade',
          type: 'number',
          description: 'Near-camera sprite fade.',
        ),
        FieldDoc(
          key: 'shadow_catcher_mode',
          type: '"live"|"baked"',
          description: 'Shadow catcher evaluation mode.',
        ),
        FieldDoc(
          key: 'shadow_intensity',
          type: 'number',
          description: 'Caught shadow strength.',
        ),
        FieldDoc(
          key: 'ao_strength',
          type: 'number',
          description: 'Caught ambient occlusion strength.',
        ),
        FieldDoc(
          key: 'shadow_softness',
          type: 'number',
          description: 'Baked shadow blur.',
        ),
        FieldDoc(
          key: 'shadow_fade_start',
          type: 'number',
          description: 'Radial fade start.',
        ),
        FieldDoc(
          key: 'shadow_fade_end',
          type: 'number',
          description: 'Radial fade end.',
        ),
        FieldDoc(
          key: 'textures',
          type: 'SceneMaterialTextures',
          description: 'Built-in PBR slots or reflected FMAT sampler names.',
        ),
        FieldDoc(
          key: 'parameters',
          type: '{[string]: FmatParameterValue}',
          description:
              'Reflected FMAT float, int, vector, color, and matrix values.',
        ),
        FieldDoc(
          key: 'asset',
          type: 'string',
          description: 'Shader bundle name or FMAT asset path.',
        ),
        FieldDoc(
          key: 'shader_entry',
          type: 'string',
          description: 'Fragment entry for a shader-bundle material.',
        ),
        FieldDoc(
          key: 'radiance_cube_shader_entry',
          type: 'string',
          description: 'Fragment variant used with cubemap environments.',
        ),
        FieldDoc(
          key: 'vertex_shader_entry',
          type: 'string',
          description:
              'Vertex entry for custom deformation and instance attributes.',
        ),
        FieldDoc(
          key: 'skinned_vertex_shader_entry',
          type: 'string',
          description: 'Optional custom vertex entry for skinned meshes.',
        ),
        FieldDoc(
          key: 'depth_vertex_shader_entry',
          type: 'string',
          description:
              'Optional custom vertex entry for depth and shadow passes.',
        ),
        FieldDoc(
          key: 'shader_package',
          type: 'string',
          description: 'Optional package containing the shader bundle.',
        ),
        FieldDoc(
          key: 'use_environment',
          type: 'boolean',
          description: 'Bind standard image-based-lighting textures.',
        ),
        FieldDoc(
          key: 'is_opaque',
          type: 'boolean',
          description: 'Select opaque or translucent render scheduling.',
        ),
        FieldDoc(
          key: 'double_sided',
          type: 'boolean',
          description:
              'Disable back-face culling for opaque built-in materials.',
        ),
        FieldDoc(
          key: 'depth_bias',
          type: 'number',
          description: 'World-space camera-facing offset for coplanar detail.',
        ),
        FieldDoc(
          key: 'culling_mode',
          type: '"none"|"front_face"|"back_face"',
          description: 'Face rejection for custom shader materials.',
        ),
        FieldDoc(
          key: 'winding_order',
          type: '"clockwise"|"counter_clockwise"',
          description: 'Front-face winding for custom shader materials.',
        ),
        FieldDoc(
          key: 'scene_inputs',
          type: 'ShaderMaterialSceneInput[]',
          description: 'Depth or accumulated scene-color inputs.',
        ),
        FieldDoc(
          key: 'uniform_blocks',
          type: '{[string]: number[]}',
          description: 'Fragment std140 uniform blocks packed from floats.',
        ),
        FieldDoc(
          key: 'instance_attributes',
          type: 'SceneShaderInstanceAttributeOptions[]',
          description: 'Typed values read as instance_<name> by the custom vertex shader.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneShaderInstanceAttributeOptions',
      description: 'One custom field in a GPU instance record.',
      fields: [
        FieldDoc(
          key: 'name',
          type: 'string',
          description: 'Input suffix; the shader receives instance_<name>.',
          required: true,
        ),
        FieldDoc(
          key: 'type',
          type: '"float"|"vec2"|"vec3"|"vec4"',
          description: 'Scalar or vector storage type.',
          required: true,
        ),
      ],
    ),
    TableDoc(
      name: 'SceneLightOptions',
      description: 'Portable light definition realized by Flutter Scene.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"directional"|"point"|"spot"|"area"',
          description: 'Light shape.',
        ),
        FieldDoc(
          key: 'color',
          type: 'integer',
          description: 'ARGB light color.',
        ),
        FieldDoc(
          key: 'intensity',
          type: 'number',
          description: 'Light intensity.',
        ),
        FieldDoc(
          key: 'range',
          type: 'number',
          description: 'Maximum influence distance.',
        ),
        FieldDoc(
          key: 'inner_angle',
          type: 'number',
          description: 'Spot inner angle in radians.',
        ),
        FieldDoc(
          key: 'outer_angle',
          type: 'number',
          description: 'Spot outer angle in radians.',
        ),
        FieldDoc(
          key: 'direction',
          type: 'Vec3',
          description: 'Local directional or spot-light aim vector.',
        ),
        FieldDoc(
          key: 'falloff_exponent',
          type: 'number',
          description: 'Point and spot distance falloff exponent.',
        ),
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'Area-light width.',
        ),
        FieldDoc(
          key: 'height',
          type: 'number',
          description: 'Area-light height.',
        ),
        FieldDoc(
          key: 'priority',
          type: 'integer',
          description: 'Directional-light shadow scheduling priority.',
        ),
        FieldDoc(
          key: 'channel_mask',
          type: 'integer',
          description: 'Eight-bit mask selecting illuminated meshes.',
        ),
        FieldDoc(
          key: 'cast_shadows',
          type: 'boolean',
          description: 'Enable directional or spot shadow maps.',
        ),
        FieldDoc(
          key: 'shadow_caster_channel_mask',
          type: 'integer',
          description: 'Directional-light mask selecting shadow casters.',
        ),
        FieldDoc(
          key: 'cache_static_shadows',
          type: 'boolean',
          description: 'Cache the static portion of directional shadows.',
        ),
        FieldDoc(
          key: 'shadow_fade_range',
          type: 'number',
          description: 'Directional-shadow fade distance.',
        ),
        FieldDoc(
          key: 'shadow_softness',
          type: 'number',
          description: 'Directional or spot shadow softness.',
        ),
        FieldDoc(
          key: 'shadow_cascade_count',
          type: 'integer',
          description: 'Directional cascade count from one through four.',
        ),
        FieldDoc(
          key: 'shadow_max_distance',
          type: 'number',
          description: 'Maximum directional-shadow distance.',
        ),
        FieldDoc(
          key: 'shadow_cascade_split_lambda',
          type: 'number',
          description: 'Directional cascade split distribution.',
        ),
        FieldDoc(
          key: 'first_cascade_far_bound',
          type: 'number',
          description: 'Optional explicit first-cascade far distance.',
        ),
        FieldDoc(
          key: 'cascade_overlap',
          type: 'number',
          description: 'Directional cascade blend overlap.',
        ),
        FieldDoc(
          key: 'shadow_map_resolution',
          type: 'integer',
          description: 'Directional or spot shadow-map edge resolution.',
        ),
        FieldDoc(
          key: 'shadow_near',
          type: 'number',
          description: 'Spot shadow-camera near plane.',
        ),
        FieldDoc(
          key: 'shadow_depth_bias',
          type: 'number',
          description: 'Directional or spot shadow depth bias.',
        ),
        FieldDoc(
          key: 'shadow_normal_bias',
          type: 'number',
          description: 'Directional or spot shadow normal bias.',
        ),
        FieldDoc(
          key: 'shadow_ambient_strength',
          type: 'number',
          description: 'Ambient contribution inside directional shadows.',
        ),
        FieldDoc(
          key: 'shadow_filter',
          type: '"rotated_poisson"|"fixed_pcf"|"pcss"|"bilinear_pcf"',
          description: 'Directional shadow filtering algorithm.',
        ),
        FieldDoc(
          key: 'shadow_caster_faces',
          type: '"front"|"back"|"both"',
          description: 'Directional or spot faces rendered into shadows.',
        ),
        FieldDoc(
          key: 'contact_shadows',
          type: 'boolean',
          description: 'Enable directional screen-space contact shadows.',
        ),
        FieldDoc(
          key: 'contact_shadow_distance',
          type: 'number',
          description: 'Directional contact-shadow ray distance.',
        ),
        FieldDoc(
          key: 'angular_radius',
          type: 'number',
          description: 'Directional source angular radius in radians.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneTrailOptions',
      description: 'World-space ribbon trail rendered behind a moving entity.',
      fields: [
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'Ribbon width in world units.',
        ),
        FieldDoc(
          key: 'lifetime',
          type: 'number',
          description: 'Seconds before recorded points expire.',
        ),
        FieldDoc(
          key: 'min_vertex_distance',
          type: 'number',
          description: 'Distance traveled before anchoring another point.',
        ),
        FieldDoc(
          key: 'max_points',
          type: 'integer',
          description: 'Maximum recorded points, from 2 to 4096.',
        ),
        FieldDoc(
          key: 'emitting',
          type: 'boolean',
          description: 'Whether new trail points are recorded.',
        ),
      ],
    ),
    TableDoc(
      name: 'Vec4',
      description: 'Four-dimensional vector, commonly linear RGBA color.',
      fields: [
        FieldDoc(key: 'x', type: 'number', description: 'X or red component.'),
        FieldDoc(
          key: 'y',
          type: 'number',
          description: 'Y or green component.',
        ),
        FieldDoc(key: 'z', type: 'number', description: 'Z or blue component.'),
        FieldDoc(
          key: 'w',
          type: 'number',
          description: 'W or alpha component.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneInstanceOptions',
      description: 'One transform and color in an instanced mesh batch.',
      fields: [
        FieldDoc(
          key: 'position',
          type: 'Vec3',
          description: 'Local translation.',
        ),
        FieldDoc(
          key: 'rotation',
          type: 'Vec3',
          description: 'Euler rotation in radians.',
        ),
        FieldDoc(key: 'scale', type: 'Vec3', description: 'Local scale.'),
        FieldDoc(
          key: 'color',
          type: 'Vec4',
          description: 'Linear RGBA multiplier.',
        ),
        FieldDoc(
          key: 'attributes',
          type: '{[string]: number|number[]}',
          description: 'Custom scalar/vector values declared by the material.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneInstancedMeshOptions',
      description:
          'One primitive and material rendered many times in one draw item.',
      fields: [
        FieldDoc(
          key: 'primitive',
          type: '"box"|"sphere"|"icosphere"|"plane"|"cylinder"|"capsule"|"torus"|"disc"|"ring"|"wedge"',
          description: 'Shared geometry primitive.',
        ),
        FieldDoc(key: 'width', type: 'number', description: 'Prototype width.'),
        FieldDoc(
          key: 'height',
          type: 'number',
          description: 'Prototype height.',
        ),
        FieldDoc(key: 'depth', type: 'number', description: 'Prototype depth.'),
        FieldDoc(
          key: 'instances',
          type: 'SceneInstanceOptions[]',
          description: 'Transforms and color multipliers.',
        ),
        FieldDoc(
          key: 'cull_instances',
          type: 'boolean',
          description: 'Enables per-instance frustum culling.',
        ),
        FieldDoc(
          key: 'sort_transparent_instances',
          type: 'boolean',
          description: 'Sorts translucent instances back to front.',
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Batch visibility.',
        ),
        FieldDoc(
          key: 'cast_shadows',
          type: 'boolean',
          description: 'Whether instances cast shadows.',
        ),
        FieldDoc(
          key: 'receive_shadows',
          type: 'boolean',
          description: 'Whether instances receive shadows.',
        ),
        FieldDoc(
          key: 'render_layer',
          type: 'integer',
          description: 'Render layer mask.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneLodLevelOptions',
      description: 'One geometry variant and its minimum projected size.',
      fields: [
        FieldDoc(
          key: 'primitive',
          type: '"box"|"sphere"|"icosphere"|"plane"|"cylinder"|"capsule"|"torus"|"disc"|"ring"|"wedge"',
          description: 'Geometry used at this detail level.',
        ),
        FieldDoc(
          key: 'screen_size',
          type: 'number',
          description: 'Minimum fraction of viewport height; levels must strictly descend.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneLodOptions',
      description: 'Screen-size level-of-detail geometry and selection policy.',
      fields: [
        FieldDoc(
          key: 'levels',
          type: 'SceneLodLevelOptions[]',
          description: 'Highest detail first with descending thresholds.',
        ),
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'Shared prototype width.',
        ),
        FieldDoc(
          key: 'height',
          type: 'number',
          description: 'Shared prototype height.',
        ),
        FieldDoc(
          key: 'depth',
          type: 'number',
          description: 'Shared prototype depth.',
        ),
        FieldDoc(
          key: 'lod_bias',
          type: 'number',
          description:
              'Projected-size multiplier; larger retains detail farther away.',
        ),
        FieldDoc(
          key: 'hysteresis',
          type: 'number',
          description: 'Boundary dead-band preventing level oscillation.',
        ),
        FieldDoc(
          key: 'blend_range',
          type: 'number',
          description:
              'Dithered cross-fade band half-width; zero switches immediately.',
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'LOD node visibility.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneBillboardInstanceOptions',
      description: 'One sprite, impostor, spark, or speed-line instance.',
      fields: [
        FieldDoc(
          key: 'center',
          type: 'Vec3',
          description: 'Local-space center; position is accepted as an alias.',
        ),
        FieldDoc(
          key: 'width',
          type: 'number',
          description: 'Quad width in world units.',
        ),
        FieldDoc(
          key: 'height',
          type: 'number',
          description: 'Quad height in world units.',
        ),
        FieldDoc(
          key: 'rotation',
          type: 'number',
          description: 'In-plane rotation in radians.',
        ),
        FieldDoc(
          key: 'color',
          type: 'Vec4',
          description: 'Linear RGBA multiplier.',
        ),
        FieldDoc(
          key: 'frame',
          type: 'number',
          description: 'Flipbook cell; fractional values blend when enabled.',
        ),
        FieldDoc(
          key: 'velocity',
          type: 'Vec3',
          description: 'Velocity used by stretched facing.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneBillboardBatchOptions',
      description: 'One-draw camera-facing quad batch.',
      fields: [
        FieldDoc(
          key: 'instances',
          type: 'SceneBillboardInstanceOptions[]',
          description: 'Live billboard records.',
        ),
        FieldDoc(
          key: 'max_instances',
          type: 'integer',
          description: 'Fixed backing-buffer capacity.',
        ),
        FieldDoc(
          key: 'facing',
          type: '"spherical"|"axis_locked"|"velocity_stretched"',
          description: 'How quads orient to the view.',
        ),
        FieldDoc(
          key: 'world_up',
          type: 'Vec3',
          description: 'Locked/up reference axis.',
        ),
        FieldDoc(
          key: 'flipbook_columns',
          type: 'integer',
          description: 'Texture atlas columns.',
        ),
        FieldDoc(
          key: 'flipbook_rows',
          type: 'integer',
          description: 'Texture atlas rows.',
        ),
        FieldDoc(
          key: 'flipbook_blend',
          type: 'boolean',
          description: 'Cross-fades adjacent fractional frames.',
        ),
        FieldDoc(
          key: 'velocity_stretch',
          type: 'number',
          description: 'Extra length per unit speed.',
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Batch visibility.',
        ),
      ],
    ),
    TableDoc(
      name: 'Vec2',
      description: 'Two-dimensional vector used by extrusion profiles.',
      fields: [
        FieldDoc(key: 'x', type: 'number', description: 'X component.'),
        FieldDoc(key: 'y', type: 'number', description: 'Y component.'),
      ],
    ),
    TableDoc(
      name: 'ScenePathOptions',
      description: 'A reusable Flutter Scene curve definition.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"polyline"|"catmull_rom"|"bezier"',
          description: 'Curve interpolation. Bezier needs 3n+1 points.',
        ),
        FieldDoc(
          key: 'points',
          type: 'Vec3[]',
          description: 'Path vertices or cubic Bezier control points.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePathState',
      description: 'Metadata for one named reusable path.',
      fields: [
        FieldDoc(key: 'name', type: 'string', description: 'Stable path name.'),
        FieldDoc(
          key: 'kind',
          type: '"polyline"|"catmull_rom"|"bezier"',
          description: 'Curve interpolation.',
        ),
        FieldDoc(
          key: 'point_count',
          type: 'integer',
          description: 'Source or control-point count.',
        ),
        FieldDoc(
          key: 'length',
          type: 'number',
          description: 'Baked approximate arc length in world units.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePathFrame',
      description: 'Rotation-minimizing coordinate frame along a path.',
      fields: [
        FieldDoc(key: 'position', type: 'Vec3', description: 'Path position.'),
        FieldDoc(
          key: 'tangent',
          type: 'Vec3',
          description: 'Forward unit axis.',
        ),
        FieldDoc(
          key: 'normal',
          type: 'Vec3',
          description: 'Stable normal unit axis.',
        ),
        FieldDoc(
          key: 'binormal',
          type: 'Vec3',
          description: 'Third unit axis.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneSweptGeometryOptions',
      description: 'A ribbon, tube, or arbitrary profile swept along a curve.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"ribbon"|"tube"|"extrude"',
          description: 'Generated geometry family.',
        ),
        FieldDoc(
          key: 'path_kind',
          type: '"polyline"|"catmull_rom"|"bezier"',
          description: 'Curve interpolation. Bezier needs 3n+1 points.',
        ),
        FieldDoc(
          key: 'points',
          type: 'Vec3[]',
          description: 'Path or control points.',
        ),
        FieldDoc(key: 'width', type: 'number', description: 'Ribbon width.'),
        FieldDoc(key: 'radius', type: 'number', description: 'Tube radius.'),
        FieldDoc(
          key: 'profile',
          type: 'Vec2[]',
          description: 'Closed extrusion profile of at least three points.',
        ),
        FieldDoc(
          key: 'stations',
          type: 'integer',
          description: 'Cross-sections sampled along the curve.',
        ),
        FieldDoc(
          key: 'radial_segments',
          type: 'integer',
          description: 'Tube circumference segments.',
        ),
        FieldDoc(
          key: 'caps',
          type: 'boolean',
          description: 'Closes tube or extrusion ends.',
        ),
        FieldDoc(
          key: 'alignment',
          type: '"ground"|"path"',
          description: 'Ribbon orientation across the path.',
        ),
        FieldDoc(
          key: 'up',
          type: 'Vec3',
          description: 'Ground ribbon reference up direction.',
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Geometry visibility.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneParticleKeyframe',
      description: 'Scalar curve key at normalized particle age.',
      fields: [
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'Normalized time from zero through one.',
        ),
        FieldDoc(
          key: 'value',
          type: 'number',
          description: 'Value at this key.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneParticleFloat',
      description: 'Constant, random range, curve, or random curve-envelope distribution.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"constant"|"uniform"|"curve"|"uniform_curve"',
          description: 'Distribution mode.',
        ),
        FieldDoc(key: 'value', type: 'number', description: 'Constant value.'),
        FieldDoc(
          key: 'min',
          type: 'number',
          description: 'Uniform lower bound.',
        ),
        FieldDoc(
          key: 'max',
          type: 'number',
          description: 'Uniform upper bound.',
        ),
        FieldDoc(
          key: 'keys',
          type: 'SceneParticleKeyframe[]',
          description: 'Curve keys.',
        ),
        FieldDoc(
          key: 'scale',
          type: 'number',
          description: 'Curve result multiplier.',
        ),
        FieldDoc(
          key: 'min_keys',
          type: 'SceneParticleKeyframe[]',
          description: 'Random envelope lower curve.',
        ),
        FieldDoc(
          key: 'max_keys',
          type: 'SceneParticleKeyframe[]',
          description: 'Random envelope upper curve.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneParticleBurst',
      description: 'Scheduled one-shot or repeating particle burst.',
      fields: [
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'First burst time in seconds.',
        ),
        FieldDoc(
          key: 'count',
          type: 'integer',
          description: 'Particles emitted per occurrence.',
        ),
        FieldDoc(
          key: 'interval',
          type: 'number',
          description: 'Repeat interval; zero means one shot.',
        ),
        FieldDoc(
          key: 'cycles',
          type: 'integer',
          description: 'Optional repeat count; omit for endless repeats.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneParticleColorStop',
      description: 'Color gradient stop at normalized particle age.',
      fields: [
        FieldDoc(
          key: 'time',
          type: 'number',
          description: 'Normalized time from zero through one.',
        ),
        FieldDoc(
          key: 'color',
          type: 'string',
          description: 'Hexadecimal color at this stop.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneParticleOptions',
      description: 'Deterministic Flutter Scene particle simulation.',
      fields: [..._particleFields],
    ),
    TableDoc(
      name: 'SceneMeshParticleOptions',
      description: 'Particle simulation rendered with instanced 3D geometry.',
      fields: [
        ..._particleFields,
        FieldDoc(
          key: 'geometries',
          type: 'string[]',
          description: 'Primitive variants selected stably per particle.',
        ),
        FieldDoc(
          key: 'facing',
          type: '"tumble"|"velocity_aligned"',
          description: 'Particle mesh orientation.',
        ),
        FieldDoc(
          key: 'paused',
          type: 'boolean',
          description: 'Holds simulation while keeping live particles visible.',
        ),
      ],
    ),
    TableDoc(
      name: 'Vec3',
      description: 'Three-dimensional vector accepted by engine APIs.',
      fields: [
        FieldDoc(key: 'x', type: 'number', description: 'X component.'),
        FieldDoc(key: 'y', type: 'number', description: 'Y component.'),
        FieldDoc(key: 'z', type: 'number', description: 'Z component.'),
      ],
    ),
    TableDoc(
      name: 'SceneColorGradingOptions',
      description: 'Scene-wide color grading controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(key: 'brightness', type: 'number', description: 'Brightness.'),
        FieldDoc(key: 'contrast', type: 'number', description: 'Contrast.'),
        FieldDoc(key: 'saturation', type: 'number', description: 'Saturation.'),
        FieldDoc(
          key: 'temperature',
          type: 'number',
          description: 'Temperature.',
        ),
        FieldDoc(
          key: 'tint',
          type: 'number',
          description: 'Green-magenta tint.',
        ),
        FieldDoc(key: 'lift', type: 'Vec3', description: 'Shadow lift.'),
        FieldDoc(key: 'gamma', type: 'Vec3', description: 'Midtone gamma.'),
        FieldDoc(key: 'gain', type: 'Vec3', description: 'Highlight gain.'),
        FieldDoc(
          key: 'lut_asset',
          type: 'string',
          description: 'Adobe/IRIDAS .cube asset applied after tone mapping.',
        ),
        FieldDoc(
          key: 'lut_blend',
          type: 'number',
          description: 'Lookup-table blend strength from zero to one.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneBloomOptions',
      description: 'HDR bloom controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(
          key: 'threshold',
          type: 'number',
          description: 'HDR threshold.',
        ),
        FieldDoc(key: 'intensity', type: 'number', description: 'Intensity.'),
        FieldDoc(
          key: 'scatter',
          type: 'number',
          description: 'Mip scattering.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneLensFlareOptions',
      description: 'Bloom-derived lens flare controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(key: 'intensity', type: 'number', description: 'Intensity.'),
        FieldDoc(
          key: 'ghost_count',
          type: 'integer',
          description: 'Ghost count.',
        ),
        FieldDoc(
          key: 'ghost_spacing',
          type: 'number',
          description: 'Ghost spacing.',
        ),
        FieldDoc(
          key: 'halo_radius',
          type: 'number',
          description: 'Halo radius.',
        ),
        FieldDoc(
          key: 'halo_intensity',
          type: 'number',
          description: 'Halo strength.',
        ),
        FieldDoc(
          key: 'chromatic_aberration',
          type: 'number',
          description: 'RGB separation.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneVignetteOptions',
      description: 'Vignette controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(key: 'intensity', type: 'number', description: 'Intensity.'),
        FieldDoc(key: 'radius', type: 'number', description: 'Inner radius.'),
        FieldDoc(
          key: 'smoothness',
          type: 'number',
          description: 'Edge softness.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneEffectIntensityOptions',
      description: 'Shared enabled/intensity post-effect settings.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(key: 'intensity', type: 'number', description: 'Intensity.'),
      ],
    ),
    TableDoc(
      name: 'SceneTaaOptions',
      description: 'Temporal antialiasing history and motion controls.',
      fields: [
        FieldDoc(
          key: 'jitter_sequence_length',
          type: 'integer',
          description: 'Halton sequence length.',
        ),
        FieldDoc(
          key: 'jitter_scale',
          type: 'number',
          description: 'Subpixel jitter scale.',
        ),
        FieldDoc(
          key: 'minimum_current_weight',
          type: 'number',
          description: 'Minimum current-frame contribution.',
        ),
        FieldDoc(
          key: 'variance_gamma',
          type: 'number',
          description: 'History clipping band.',
        ),
        FieldDoc(
          key: 'sharpness',
          type: 'number',
          description: 'Resolve sharpening.',
        ),
        FieldDoc(
          key: 'object_motion',
          type: 'boolean',
          description: 'Dynamic-object velocity buffer.',
        ),
        FieldDoc(
          key: 'skinned_motion',
          type: 'boolean',
          description: 'Skinned deformation velocity.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneFogOptions',
      description: 'Distance, height, sky, and sunlight fog controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(
          key: 'mode',
          type: '"linear"|"exponential"|"exponential_squared"',
          description: 'Density model.',
        ),
        FieldDoc(
          key: 'color',
          type: 'Vec3',
          description: 'Linear RGB fog color.',
        ),
        FieldDoc(
          key: 'sky_color_influence',
          type: 'number',
          description: 'Sky-color blend.',
        ),
        FieldDoc(key: 'density', type: 'number', description: 'Fog density.'),
        FieldDoc(
          key: 'start',
          type: 'number',
          description: 'Linear fog start.',
        ),
        FieldDoc(key: 'end', type: 'number', description: 'Linear fog end.'),
        FieldDoc(
          key: 'max_opacity',
          type: 'number',
          description: 'Opacity ceiling.',
        ),
        FieldDoc(
          key: 'cutoff_distance',
          type: 'number',
          description: 'Far cutoff.',
        ),
        FieldDoc(
          key: 'height',
          type: 'number',
          description: 'Height reference.',
        ),
        FieldDoc(
          key: 'height_falloff',
          type: 'number',
          description: 'Vertical falloff.',
        ),
        FieldDoc(
          key: 'sun_in_scatter',
          type: 'number',
          description: 'Sun scattering.',
        ),
        FieldDoc(
          key: 'sun_in_scatter_exponent',
          type: 'number',
          description: 'Sun lobe exponent.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAmbientOcclusionOptions',
      description: 'Obscurance or ground-truth ambient-occlusion controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(
          key: 'method',
          type: '"obscurance"|"ground_truth"',
          description: 'Estimator.',
        ),
        FieldDoc(
          key: 'radius',
          type: 'number',
          description: 'World-space radius.',
        ),
        FieldDoc(key: 'intensity', type: 'number', description: 'Strength.'),
        FieldDoc(key: 'power', type: 'number', description: 'Contrast power.'),
        FieldDoc(
          key: 'detail',
          type: 'number',
          description: 'Neighbour detail.',
        ),
        FieldDoc(
          key: 'bias',
          type: 'number',
          description: 'Self-occlusion bias.',
        ),
        FieldDoc(
          key: 'horizon_angle',
          type: 'number',
          description: 'Horizon rejection.',
        ),
        FieldDoc(
          key: 'direct_light_affect',
          type: 'number',
          description: 'Direct-light fraction.',
        ),
        FieldDoc(
          key: 'multi_bounce',
          type: 'number',
          description: 'Color-preserving bounce.',
        ),
        FieldDoc(
          key: 'sample_count',
          type: 'integer',
          description: 'Obscurance samples.',
        ),
        FieldDoc(
          key: 'slice_count',
          type: 'integer',
          description: 'Ground-truth slices.',
        ),
        FieldDoc(
          key: 'steps_per_slice',
          type: 'integer',
          description: 'Steps per slice.',
        ),
        FieldDoc(
          key: 'visibility_bitmask',
          type: 'boolean',
          description: 'Bitmask integration.',
        ),
        FieldDoc(
          key: 'thickness',
          type: 'number',
          description: 'Surface thickness.',
        ),
        FieldDoc(
          key: 'thickness_heuristic',
          type: 'number',
          description: 'Thickness heuristic.',
        ),
        FieldDoc(
          key: 'bent_normals',
          type: 'boolean',
          description: 'Produces bent normals.',
        ),
        FieldDoc(
          key: 'indirect_light',
          type: 'number',
          description: 'Indirect-light contribution.',
        ),
        FieldDoc(
          key: 'half_resolution',
          type: 'boolean',
          description: 'Half-resolution pass.',
        ),
        FieldDoc(
          key: 'depth_mip_chain',
          type: 'boolean',
          description: 'Depth mip acceleration.',
        ),
        FieldDoc(
          key: 'specular_mode',
          type: '"none"|"simple"|"bent_cone"',
          description: 'Specular occlusion model.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneSsrOptions',
      description: 'Screen-space reflection tracing and diagnostics.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(key: 'intensity', type: 'number', description: 'Strength.'),
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'Trace distance.',
        ),
        FieldDoc(
          key: 'thickness',
          type: 'number',
          description: 'Hit thickness.',
        ),
        FieldDoc(key: 'stride', type: 'number', description: 'Ray stride.'),
        FieldDoc(
          key: 'max_steps',
          type: 'integer',
          description: 'Trace step limit.',
        ),
        FieldDoc(key: 'blur', type: 'number', description: 'Reflection blur.'),
        FieldDoc(
          key: 'distance_fade_start',
          type: 'number',
          description: 'Fade start.',
        ),
        FieldDoc(
          key: 'resolution_scale',
          type: 'number',
          description: 'Trace resolution.',
        ),
        FieldDoc(
          key: 'debug_view',
          type: '"composite"|"reflected_uv"|"hit_mask"|"normal"|"confidence"|"depth"',
          description: 'Diagnostic output.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneGlobalIlluminationOptions',
      description: 'Dynamic irradiance-grid global illumination.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(
          key: 'volume_mode',
          type: '"fit_scene"|"follow_camera"|"component"',
          description: 'Volume placement.',
        ),
        FieldDoc(key: 'resolution', type: 'Vec3', description: 'Probe counts.'),
        FieldDoc(key: 'extents', type: 'Vec3', description: 'World size.'),
        FieldDoc(
          key: 'intensity',
          type: 'number',
          description: 'Diffuse strength.',
        ),
        FieldDoc(
          key: 'hysteresis',
          type: 'number',
          description: 'History persistence.',
        ),
        FieldDoc(
          key: 'shadow_bias',
          type: 'number',
          description: 'Receiver offset.',
        ),
        FieldDoc(
          key: 'visibility',
          type: 'number',
          description: 'Visibility strength.',
        ),
        FieldDoc(
          key: 'visibility_bias',
          type: 'number',
          description: 'Visibility bias.',
        ),
        FieldDoc(
          key: 'probe_update_budget',
          type: 'integer',
          description: 'Probes updated per frame; zero means all.',
        ),
        FieldDoc(
          key: 'injection_resolution',
          type: '"half"|"quarter"|"eighth"|"sixteenth"',
          description: 'Injection buffer scale.',
        ),
        FieldDoc(
          key: 'firefly_clamp',
          type: 'number',
          description: 'Radiance clamp.',
        ),
        FieldDoc(
          key: 'emissive_boost',
          type: 'number',
          description: 'Emissive injection multiplier.',
        ),
        FieldDoc(
          key: 'update_when_idle_only',
          type: 'boolean',
          description: 'Pauses during camera motion.',
        ),
        FieldDoc(
          key: 'bake_only',
          type: 'boolean',
          description: 'Uses baked field only.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneGodRaysOptions',
      description: 'Volumetric directional-light shaft controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(key: 'intensity', type: 'number', description: 'Strength.'),
        FieldDoc(
          key: 'density',
          type: 'number',
          description: 'Medium density.',
        ),
        FieldDoc(
          key: 'anisotropy',
          type: 'number',
          description: 'Scattering anisotropy.',
        ),
        FieldDoc(
          key: 'step_count',
          type: 'integer',
          description: 'Ray-march steps.',
        ),
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'March distance.',
        ),
        FieldDoc(key: 'jitter', type: 'number', description: 'Sample jitter.'),
        FieldDoc(key: 'color', type: 'Vec3', description: 'Linear RGB tint.'),
      ],
    ),
    TableDoc(
      name: 'SceneDepthOfFieldOptions',
      description: 'Physical camera and bokeh depth-of-field controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(
          key: 'focus_distance',
          type: 'number',
          description: 'Focus plane distance.',
        ),
        FieldDoc(
          key: 'f_stop',
          type: 'number',
          description: 'Aperture f-stop.',
        ),
        FieldDoc(
          key: 'focal_length',
          type: 'number',
          description: 'Focal length; zero derives it.',
        ),
        FieldDoc(
          key: 'sensor_height',
          type: 'number',
          description: 'Sensor height.',
        ),
        FieldDoc(
          key: 'blur_scale',
          type: 'number',
          description: 'Blur multiplier.',
        ),
        FieldDoc(
          key: 'max_foreground_blur',
          type: 'number',
          description: 'Foreground blur cap.',
        ),
        FieldDoc(
          key: 'max_background_blur',
          type: 'number',
          description: 'Background blur cap.',
        ),
        FieldDoc(
          key: 'blade_count',
          type: 'integer',
          description: 'Aperture blades.',
        ),
        FieldDoc(
          key: 'blade_rotation',
          type: 'number',
          description: 'Aperture rotation.',
        ),
        FieldDoc(
          key: 'blade_curvature',
          type: 'number',
          description: 'Blade curvature.',
        ),
        FieldDoc(
          key: 'quality',
          type: '"low"|"medium"|"high"',
          description: 'Sampling quality.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneAutoExposureOptions',
      description: 'Automatic exposure adaptation controls.',
      fields: [
        FieldDoc(key: 'enabled', type: 'boolean', description: 'Enabled.'),
        FieldDoc(
          key: 'strength',
          type: 'number',
          description: 'Adaptation strength.',
        ),
        FieldDoc(
          key: 'compensation',
          type: 'number',
          description: 'Exposure compensation.',
        ),
        FieldDoc(key: 'min_ev', type: 'number', description: 'Minimum EV.'),
        FieldDoc(key: 'max_ev', type: 'number', description: 'Maximum EV.'),
        FieldDoc(
          key: 'speed_up',
          type: 'number',
          description: 'Brightening speed.',
        ),
        FieldDoc(
          key: 'speed_down',
          type: 'number',
          description: 'Darkening speed.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneSkyOptions',
      description: 'Procedural visible sky, image-based lighting bake, and synchronized sun.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"none"|"gradient"|"physical"',
          description: 'Sky model.',
        ),
        FieldDoc(
          key: 'zenith_color',
          type: 'string',
          description: 'Gradient zenith color.',
        ),
        FieldDoc(
          key: 'horizon_color',
          type: 'string',
          description: 'Gradient horizon color.',
        ),
        FieldDoc(
          key: 'ground_color',
          type: 'string',
          description: 'Below-horizon color.',
        ),
        FieldDoc(
          key: 'sun_direction',
          type: 'Vec3',
          description: 'World direction toward the sun.',
        ),
        FieldDoc(
          key: 'sun_color',
          type: 'string',
          description: 'Gradient sky HDR sun color.',
        ),
        FieldDoc(
          key: 'sun_sharpness',
          type: 'number',
          description: 'Gradient sun-disk sharpness.',
        ),
        FieldDoc(
          key: 'sun_angular_radius',
          type: 'number',
          description: 'Physical sun angular radius.',
        ),
        FieldDoc(
          key: 'rayleigh_coefficient',
          type: 'number',
          description: 'Molecular scattering strength.',
        ),
        FieldDoc(
          key: 'rayleigh_color',
          type: 'string',
          description: 'Molecular scattering tint.',
        ),
        FieldDoc(
          key: 'mie_coefficient',
          type: 'number',
          description: 'Aerosol scattering strength.',
        ),
        FieldDoc(
          key: 'mie_eccentricity',
          type: 'number',
          description: 'Aerosol forward scattering.',
        ),
        FieldDoc(
          key: 'mie_color',
          type: 'string',
          description: 'Aerosol scattering tint.',
        ),
        FieldDoc(
          key: 'turbidity',
          type: 'number',
          description: 'Atmospheric haze density.',
        ),
        FieldDoc(
          key: 'energy',
          type: 'number',
          description: 'Physical sky energy.',
        ),
        FieldDoc(
          key: 'visible',
          type: 'boolean',
          description: 'Draws the sky background.',
        ),
        FieldDoc(
          key: 'light_environment',
          type: 'boolean',
          description: 'Bakes the sky into PBR lighting.',
        ),
        FieldDoc(
          key: 'refresh',
          type: '"manual"|"interval"|"every_frame"',
          description: 'Lighting rebake policy.',
        ),
        FieldDoc(
          key: 'refresh_interval',
          type: 'number',
          description: 'Interval seconds.',
        ),
        FieldDoc(
          key: 'face_resolution',
          type: 'integer',
          description: 'Lighting cube-face resolution.',
        ),
        FieldDoc(
          key: 'equirect_width',
          type: 'integer',
          description: 'Lighting bake width.',
        ),
        FieldDoc(
          key: 'sun_light',
          type: 'boolean',
          description: 'Creates a synchronized directional sun.',
        ),
        FieldDoc(
          key: 'sun_casts_shadows',
          type: 'boolean',
          description: 'Enables sun cascaded shadows.',
        ),
        FieldDoc(
          key: 'sun_intensity_scale',
          type: 'number',
          description: 'Sun intensity multiplier.',
        ),
        FieldDoc(
          key: 'sun_priority',
          type: 'integer',
          description: 'Primary directional-light priority.',
        ),
        FieldDoc(
          key: 'shadow_softness',
          type: 'number',
          description: 'Sun penumbra size.',
        ),
        FieldDoc(
          key: 'shadow_max_distance',
          type: 'number',
          description: 'Sun shadow distance.',
        ),
        FieldDoc(
          key: 'shadow_cascade_count',
          type: 'integer',
          description: 'Sun shadow cascade count.',
        ),
        FieldDoc(
          key: 'shadow_map_resolution',
          type: 'integer',
          description: 'Per-cascade resolution.',
        ),
        FieldDoc(
          key: 'contact_shadows',
          type: 'boolean',
          description: 'Enables sun contact shadows.',
        ),
        FieldDoc(
          key: 'contact_shadow_distance',
          type: 'number',
          description: 'Contact-shadow march distance.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneEnvironmentOptions',
      description: 'Lighting, sky, and post-processing environment settings.',
      fields: [
        FieldDoc(
          key: 'environment_asset',
          type: 'string',
          description: 'HDR environment asset.',
        ),
        FieldDoc(key: 'sky_asset', type: 'string', description: 'Sky asset.'),
        FieldDoc(
          key: 'environment_asset_kind',
          type: '"auto"|"equirectangular"|"ktx2"',
          description: 'Loader selection; auto detects KTX2 by extension.',
        ),
        FieldDoc(
          key: 'environment_max_width',
          type: 'integer',
          description: 'HDR/EXR working-width cap before GPU prefiltering.',
        ),
        FieldDoc(
          key: 'environment_diffuse_sh_asset',
          type: 'string',
          description: 'Optional KTX2 diffuse spherical-harmonics sidecar.',
        ),
        FieldDoc(
          key: 'environment_show_skybox',
          type: 'boolean',
          description: 'Shows the loaded environment behind geometry.',
        ),
        FieldDoc(
          key: 'environment_sky_blur',
          type: 'number',
          description: 'Visible environment roughness from zero to one.',
        ),
        FieldDoc(
          key: 'environment_rotation_y',
          type: 'number',
          description: 'World-space environment yaw in radians.',
        ),
        FieldDoc(key: 'fog', type: 'boolean', description: 'Enables fog.'),
        FieldDoc(
          key: 'ambient_occlusion',
          type: 'boolean',
          description: 'Enables ambient occlusion.',
        ),
        FieldDoc(
          key: 'global_illumination',
          type: 'boolean',
          description: 'Enables global illumination.',
        ),
        FieldDoc(
          key: 'screen_space_reflections',
          type: 'boolean',
          description: 'Enables screen-space reflections.',
        ),
        FieldDoc(
          key: 'god_rays',
          type: 'boolean',
          description: 'Enables volumetric light shafts.',
        ),
        FieldDoc(
          key: 'depth_of_field',
          type: 'boolean',
          description: 'Enables depth of field.',
        ),
        FieldDoc(
          key: 'auto_exposure',
          type: 'boolean',
          description: 'Enables automatic exposure.',
        ),
        FieldDoc(
          key: 'temporal_anti_aliasing',
          type: 'boolean',
          description: 'Enables temporal antialiasing.',
        ),
        FieldDoc(
          key: 'exposure',
          type: 'number',
          description: 'Scene exposure.',
        ),
        FieldDoc(
          key: 'environment_intensity',
          type: 'number',
          description: 'Image-based lighting intensity.',
        ),
        FieldDoc(key: 'bloom', type: 'boolean', description: 'Enables bloom.'),
        FieldDoc(
          key: 'bloom_intensity',
          type: 'number',
          description: 'Bloom strength.',
        ),
        FieldDoc(
          key: 'lens_flare',
          type: 'boolean',
          description: 'Enables lens flare.',
        ),
        FieldDoc(
          key: 'vignette',
          type: 'boolean',
          description: 'Enables vignette.',
        ),
        FieldDoc(
          key: 'chromatic_aberration',
          type: 'boolean',
          description: 'Enables chromatic aberration.',
        ),
        FieldDoc(
          key: 'film_grain',
          type: 'boolean',
          description: 'Enables film grain.',
        ),
        FieldDoc(
          key: 'tone_mapping',
          type: '"pbr_neutral"|"aces"|"reinhard"|"linear"|"agx"',
          description: 'HDR tone-mapping operator.',
        ),
        FieldDoc(key: 'agx_white', type: 'number', description: 'AgX white.'),
        FieldDoc(
          key: 'agx_contrast',
          type: 'number',
          description: 'AgX contrast.',
        ),
        FieldDoc(
          key: 'color_grading',
          type: 'boolean|SceneColorGradingOptions',
          description: 'Color-grading toggle or detailed settings.',
        ),
        FieldDoc(
          key: 'bloom_settings',
          type: 'SceneBloomOptions',
          description: 'Detailed bloom settings.',
        ),
        FieldDoc(
          key: 'lens_flare_settings',
          type: 'SceneLensFlareOptions',
          description: 'Detailed lens-flare settings.',
        ),
        FieldDoc(
          key: 'vignette_settings',
          type: 'SceneVignetteOptions',
          description: 'Detailed vignette settings.',
        ),
        FieldDoc(
          key: 'chromatic_aberration_settings',
          type: 'SceneEffectIntensityOptions',
          description: 'Chromatic-aberration settings.',
        ),
        FieldDoc(
          key: 'film_grain_settings',
          type: 'SceneEffectIntensityOptions',
          description: 'Film-grain settings.',
        ),
        FieldDoc(
          key: 'taa_settings',
          type: 'SceneTaaOptions',
          description: 'Temporal antialiasing tuning.',
        ),
        FieldDoc(
          key: 'highlight_thickness',
          type: 'number',
          description: 'Selection-outline width in screen pixels.',
        ),
        FieldDoc(
          key: 'fog_settings',
          type: 'SceneFogOptions',
          description: 'Detailed fog controls.',
        ),
        FieldDoc(
          key: 'ambient_occlusion_settings',
          type: 'SceneAmbientOcclusionOptions',
          description: 'Detailed AO controls.',
        ),
        FieldDoc(
          key: 'screen_space_reflections_settings',
          type: 'SceneSsrOptions',
          description: 'Detailed SSR controls.',
        ),
        FieldDoc(
          key: 'global_illumination_settings',
          type: 'SceneGlobalIlluminationOptions',
          description: 'Detailed GI controls.',
        ),
        FieldDoc(
          key: 'god_rays_settings',
          type: 'SceneGodRaysOptions',
          description: 'Detailed volumetric shaft controls.',
        ),
        FieldDoc(
          key: 'depth_of_field_settings',
          type: 'SceneDepthOfFieldOptions',
          description: 'Detailed depth-of-field controls.',
        ),
        FieldDoc(
          key: 'auto_exposure_settings',
          type: 'SceneAutoExposureOptions',
          description: 'Detailed automatic-exposure controls.',
        ),
        FieldDoc(
          key: 'sky_settings',
          type: 'SceneSkyOptions',
          description: 'Procedural sky, IBL bake, and synchronized sun.',
        ),
      ],
    ),
    TableDoc(
      name: 'EnvironmentAssetOptions',
      description: 'Identity and decode settings for an environment asset.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"auto"|"equirectangular"|"ktx2"',
          description: 'Source format selection.',
        ),
        FieldDoc(
          key: 'max_width',
          type: 'integer',
          description: 'HDR/EXR working-width cap.',
        ),
        FieldDoc(
          key: 'diffuse_sh_asset',
          type: 'string',
          description: 'Optional KTX2 diffuse SH sidecar asset.',
        ),
      ],
    ),
    TableDoc(
      name: 'GpuResourceGroupStatus',
      description: 'Aggregate loading state for a named ownership scope.',
      fields: [
        FieldDoc(key: 'total', type: 'integer', description: 'Tracked loads.'),
        FieldDoc(
          key: 'completed',
          type: 'integer',
          description: 'Settled loads, including failures.',
        ),
        FieldDoc(
          key: 'progress',
          type: 'number',
          description: 'Completion fraction from zero to one.',
        ),
        FieldDoc(
          key: 'is_ready',
          type: 'boolean',
          description: 'Whether every current load has settled.',
        ),
        FieldDoc(
          key: 'has_failures',
          type: 'boolean',
          description: 'Whether any tracked load failed.',
        ),
        FieldDoc(
          key: 'failures',
          type: 'string[]',
          description: 'Failure messages in completion order.',
        ),
      ],
    ),
    TableDoc(
      name: 'PostEffectOptions',
      description: 'A shader-bundle full-screen post effect.',
      fields: [
        FieldDoc(key: 'id', type: 'string', description: 'Stable identifier.'),
        FieldDoc(
          key: 'bundle',
          type: 'string',
          description: 'Shader bundle name.',
        ),
        FieldDoc(
          key: 'entry',
          type: 'string',
          description: 'Fragment entry name.',
        ),
        FieldDoc(
          key: 'package',
          type: 'string',
          description: 'Optional package name.',
        ),
        FieldDoc(
          key: 'insertion',
          type: 'PostEffectInsertion',
          description: 'Color-chain insertion point.',
        ),
        FieldDoc(
          key: 'enabled',
          type: 'boolean',
          description: 'Initial enabled state.',
        ),
        FieldDoc(
          key: 'use_frame_info',
          type: 'boolean',
          description: 'Bind the PostFrameInfo block.',
        ),
        FieldDoc(
          key: 'uniforms',
          type: '{[string]: number[]}',
          description: 'Std140 blocks packed from floats.',
        ),
      ],
    ),
    TableDoc(
      name: 'CustomRenderPassOptions',
      description: 'A shader pass inserted at a stable pipeline stage.',
      fields: [
        FieldDoc(key: 'id', type: 'string', description: 'Stable identifier.'),
        FieldDoc(
          key: 'bundle',
          type: 'string',
          description: 'Shader bundle name.',
        ),
        FieldDoc(
          key: 'entry',
          type: 'string',
          description: 'Fragment entry name.',
        ),
        FieldDoc(
          key: 'package',
          type: 'string',
          description: 'Optional package name.',
        ),
        FieldDoc(
          key: 'stage',
          type: 'CustomRenderStage',
          description: 'Pipeline anchor.',
        ),
        FieldDoc(
          key: 'inputs',
          type: 'CustomRenderInput[]',
          description: 'Requested geometry buffers.',
        ),
        FieldDoc(
          key: 'enabled',
          type: 'boolean',
          description: 'Initial enabled state.',
        ),
        FieldDoc(
          key: 'use_frame_info',
          type: 'boolean',
          description: 'Bind the PostFrameInfo block.',
        ),
        FieldDoc(
          key: 'uniforms',
          type: '{[string]: number[]}',
          description: 'Std140 blocks packed from floats.',
        ),
        FieldDoc(
          key: 'mask_layer',
          type: 'integer',
          description: 'Optional object-mask layer bits.',
        ),
        FieldDoc(
          key: 'mask_sampler',
          type: 'string',
          description: 'Object-mask sampler name.',
        ),
        FieldDoc(
          key: 'mask_color',
          type: 'number[]',
          description: 'Linear RGBA mask color.',
        ),
      ],
    ),
    TableDoc(
      name: 'RenderEffectsState',
      description: 'Custom effect registry state.',
      fields: [
        FieldDoc(
          key: 'post_effects',
          type: 'string[]',
          description: 'Resident post-effect identifiers.',
        ),
        FieldDoc(
          key: 'custom_passes',
          type: 'string[]',
          description: 'Resident pass identifiers.',
        ),
        FieldDoc(
          key: 'loading',
          type: 'string[]',
          description: 'Identifiers loading shaders.',
        ),
        FieldDoc(
          key: 'errors',
          type: '{[string]: string}',
          description: 'Last load failure per identifier.',
        ),
      ],
    ),
    TableDoc(
      name: 'GpuMemoryCategory',
      description: 'One category of resident shared GPU resources.',
      fields: [
        FieldDoc(key: 'name', type: 'string', description: 'Category name.'),
        FieldDoc(
          key: 'bytes',
          type: 'integer|nil',
          description: 'Known resident bytes, or nil when unavailable.',
        ),
        FieldDoc(key: 'count', type: 'integer', description: 'Resource count.'),
      ],
    ),
    TableDoc(
      name: 'GpuMemoryReport',
      description: 'Snapshot of Flutter Scene shared-cache residency.',
      fields: [
        FieldDoc(
          key: 'total_bytes',
          type: 'integer',
          description: 'Total bytes across measurable categories.',
        ),
        FieldDoc(
          key: 'categories',
          type: 'GpuMemoryCategory[]',
          description: 'Stable memory categories.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneEnvironmentVolumeOptions',
      description: 'Blended local environment volume.',
      fields: [
        FieldDoc(
          key: 'settings',
          type: 'SceneEnvironmentOptions',
          description: 'Environment active inside the volume.',
        ),
        FieldDoc(
          key: 'shape',
          type: '"box"|"sphere"',
          description: 'Volume shape.',
        ),
        FieldDoc(
          key: 'extents',
          type: 'Vec3',
          description: 'Box half-extents.',
        ),
        FieldDoc(key: 'radius', type: 'number', description: 'Sphere radius.'),
        FieldDoc(
          key: 'blend_distance',
          type: 'number',
          description: 'Boundary blend distance.',
        ),
        FieldDoc(
          key: 'priority',
          type: 'number',
          description: 'Overlap priority.',
        ),
        FieldDoc(key: 'weight', type: 'number', description: 'Blend weight.'),
      ],
    ),
    TableDoc(
      name: 'SceneReflectionProbeOptions',
      description: 'Local cubemap reflection capture settings.',
      fields: [
        FieldDoc(
          key: 'extents',
          type: 'Vec3',
          description: 'Probe half-extents.',
        ),
        FieldDoc(
          key: 'blend_distance',
          type: 'number',
          description: 'Boundary blend distance.',
        ),
        FieldDoc(
          key: 'priority',
          type: 'number',
          description: 'Overlap priority.',
        ),
        FieldDoc(
          key: 'weight',
          type: 'number',
          description: 'Reflection weight.',
        ),
        FieldDoc(
          key: 'face_resolution',
          type: 'integer',
          description: 'Cubemap face resolution.',
        ),
        FieldDoc(
          key: 'capture_on_activate',
          type: 'boolean',
          description: 'Captures when first activated.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePlanarReflectorOptions',
      description: 'Planar mirror or water reflection settings.',
      fields: [
        FieldDoc(
          key: 'resolution_scale',
          type: 'number',
          description: 'Reflection render scale.',
        ),
        FieldDoc(
          key: 'layer_mask',
          type: 'integer',
          description: 'Visible render layers.',
        ),
        FieldDoc(
          key: 'reflection_group_id',
          type: 'integer',
          description: 'Reflection grouping identifier.',
        ),
        FieldDoc(
          key: 'clip_bias',
          type: 'number',
          description: 'Reflection-plane clipping bias.',
        ),
        FieldDoc(
          key: 'local_normal',
          type: 'Vec3',
          description: 'Local reflection-plane normal.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneIrradianceVolumeOptions',
      description: 'Dynamic diffuse-light grid settings.',
      fields: [
        FieldDoc(
          key: 'extents',
          type: 'Vec3',
          description: 'Volume half-extents.',
        ),
        FieldDoc(
          key: 'resolution',
          type: 'Vec3',
          description: 'Probe-grid resolution.',
        ),
        FieldDoc(
          key: 'priority',
          type: 'number',
          description: 'Overlap priority.',
        ),
        FieldDoc(
          key: 'intensity',
          type: 'number',
          description: 'Optional indirect-light intensity.',
        ),
        FieldDoc(
          key: 'hysteresis',
          type: 'number',
          description: 'Optional temporal retention.',
        ),
        FieldDoc(
          key: 'visibility',
          type: 'number',
          description: 'Optional visibility strength.',
        ),
        FieldDoc(
          key: 'bake_source',
          type: 'string',
          description:
              'Host irradiance-bake registry name used to seed the volume.',
        ),
      ],
    ),
    TableDoc(
      name: 'SceneDiffuseShSummary',
      description: 'Diffuse spherical-harmonic quality diagnostics.',
      fields: [
        FieldDoc(
          key: 'mean',
          type: 'Vec3',
          description: 'Mean linear radiance.',
        ),
        FieldDoc(
          key: 'minimum',
          type: 'Vec3',
          description: 'Minimum sampled RGB.',
        ),
        FieldDoc(
          key: 'maximum',
          type: 'Vec3',
          description: 'Maximum sampled RGB.',
        ),
        FieldDoc(
          key: 'negative_fraction',
          type: 'number',
          description: 'Fraction of samples with a negative channel.',
        ),
        FieldDoc(
          key: 'constant_deviation',
          type: 'number',
          description: 'Normalized deviation from a constant field.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsBodyOptions',
      description: 'Rigid-body configuration consumed by Physics.body.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"fixed"|"kinematic"|"dynamic"',
          description: 'How the body moves. Dynamic requires a solver backend.',
        ),
        FieldDoc(key: 'mass', type: 'number', description: 'Additional mass.'),
        FieldDoc(
          key: 'velocity',
          type: 'Vec3',
          description: 'Initial linear velocity.',
        ),
        FieldDoc(
          key: 'angular_velocity',
          type: 'Vec3',
          description: 'Initial angular velocity.',
        ),
        FieldDoc(
          key: 'linear_damping',
          type: 'number',
          description: 'Linear damping coefficient.',
        ),
        FieldDoc(
          key: 'angular_damping',
          type: 'number',
          description: 'Angular damping coefficient.',
        ),
        FieldDoc(
          key: 'gravity_scale',
          type: 'number',
          description: 'Multiplier applied to world gravity.',
        ),
        FieldDoc(
          key: 'ccd',
          type: 'boolean',
          description: 'Enables continuous collision detection.',
        ),
        FieldDoc(
          key: 'linear_axis_factor',
          type: 'Vec3',
          description: 'Per-axis linear motion factors from 0 to 1.',
        ),
        FieldDoc(
          key: 'angular_axis_factor',
          type: 'Vec3',
          description: 'Per-axis angular motion factors from 0 to 1.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsColliderOptions',
      description: 'Collider shape, material, trigger, and filter values.',
      fields: [
        FieldDoc(
          key: 'shape',
          type: '"box"|"sphere"|"capsule"|"cylinder"',
          description: 'Legacy inline primitive collision shape.',
        ),
        FieldDoc(
          key: 'geometry',
          type: 'PhysicsShapeOptions',
          description: 'Primitive, mesh, height-field, or compound geometry.',
        ),
        FieldDoc(
          key: 'half_extents',
          type: 'Vec3',
          description: 'Box half-size on each axis.',
        ),
        FieldDoc(
          key: 'radius',
          type: 'number',
          description: 'Sphere, capsule, or cylinder radius.',
        ),
        FieldDoc(
          key: 'half_height',
          type: 'number',
          description: 'Capsule or cylinder half-height.',
        ),
        FieldDoc(key: 'offset', type: 'Vec3', description: 'Local offset.'),
        FieldDoc(
          key: 'rotation',
          type: 'Vec3',
          description: 'Local Euler rotation in radians.',
        ),
        FieldDoc(
          key: 'trigger',
          type: 'boolean',
          description: 'Reports overlaps without solid contact.',
        ),
        FieldDoc(
          key: 'friction',
          type: 'number',
          description: 'Surface friction.',
        ),
        FieldDoc(
          key: 'restitution',
          type: 'number',
          description: 'Surface bounciness.',
        ),
        FieldDoc(
          key: 'density',
          type: 'number',
          description: 'Mass per unit volume.',
        ),
        FieldDoc(
          key: 'friction_combine',
          type: 'PhysicsCombineRule',
          description: 'Rule for combining friction at a contact.',
        ),
        FieldDoc(
          key: 'restitution_combine',
          type: 'PhysicsCombineRule',
          description: 'Rule for combining restitution at a contact.',
        ),
        FieldDoc(
          key: 'layer',
          type: 'integer',
          description: 'Collision membership bit mask.',
        ),
        FieldDoc(
          key: 'mask',
          type: 'integer',
          description: 'Layers this collider interacts with.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsQueryOptions',
      description: 'Shared filtering options for spatial queries.',
      fields: [
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'Maximum ray distance.',
        ),
        FieldDoc(
          key: 'layer_mask',
          type: 'integer',
          description: 'Collider layers included by the query.',
        ),
        FieldDoc(
          key: 'include_triggers',
          type: 'boolean',
          description: 'Whether trigger volumes can be returned.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsRayHit',
      description: 'Entity-resolved scene-query result.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Hit entity identifier.',
        ),
        FieldDoc(key: 'point', type: 'Vec3', description: 'World hit point.'),
        FieldDoc(
          key: 'normal',
          type: 'Vec3',
          description: 'World surface normal.',
        ),
        FieldDoc(
          key: 'distance',
          type: 'number',
          description: 'Distance from query origin.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsShapeOptions',
      description:
          'Any Flutter Scene physics shape accepted by casts and colliders.',
      fields: [
        FieldDoc(
          key: 'shape',
          type: '"box"|"sphere"|"capsule"|"cylinder"|"convex_hull"|"triangle_mesh"|"height_field"|"compound"',
          description: 'Shape kind.',
        ),
        FieldDoc(
          key: 'half_extents',
          type: 'Vec3',
          description: 'Box half-size.',
        ),
        FieldDoc(
          key: 'radius',
          type: 'number',
          description: 'Round shape radius.',
        ),
        FieldDoc(
          key: 'half_height',
          type: 'number',
          description: 'Capsule or cylinder half-height.',
        ),
        FieldDoc(
          key: 'points',
          type: 'Vec3[]|number[]',
          description: 'Convex-hull points as vectors or packed xyz values.',
        ),
        FieldDoc(
          key: 'vertices',
          type: 'Vec3[]|number[]',
          description:
              'Triangle-mesh vertices as vectors or packed xyz values.',
        ),
        FieldDoc(
          key: 'indices',
          type: 'integer[]',
          description: 'Triangle vertex indices in groups of three.',
        ),
        FieldDoc(
          key: 'width',
          type: 'integer',
          description: 'Height-field sample columns.',
        ),
        FieldDoc(
          key: 'depth',
          type: 'integer',
          description: 'Height-field sample rows.',
        ),
        FieldDoc(
          key: 'heights',
          type: 'number[]',
          description: 'Row-major height-field samples.',
        ),
        FieldDoc(
          key: 'scale',
          type: 'Vec3',
          description: 'Height-field local XYZ sample scale.',
        ),
        FieldDoc(
          key: 'children',
          type: 'PhysicsCompoundChildOptions[]',
          description: 'Nested shapes forming a compound collider.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsCompoundChildOptions',
      description: 'One locally transformed child of a compound shape.',
      fields: [
        FieldDoc(
          key: 'geometry',
          type: 'PhysicsShapeOptions',
          description: 'Child collision geometry.',
        ),
        FieldDoc(
          key: 'offset',
          type: 'Vec3',
          description: 'Position relative to the compound origin.',
        ),
        FieldDoc(
          key: 'rotation',
          type: 'Vec3',
          description: 'Euler rotation relative to the compound origin.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsJointOptions',
      description:
          'Constraint between an entity body and another body or the world.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"fixed"|"spherical"|"revolute"|"prismatic"|"generic"',
          description: 'Constraint type.',
        ),
        FieldDoc(
          key: 'connected_entity',
          type: 'integer',
          description: 'Other body entity; omit to anchor to the world.',
        ),
        FieldDoc(
          key: 'local_anchor',
          type: 'Vec3',
          description: 'Anchor in the owning body.',
        ),
        FieldDoc(
          key: 'connected_anchor',
          type: 'Vec3',
          description: 'Anchor in the connected body.',
        ),
        FieldDoc(
          key: 'axis',
          type: 'Vec3',
          description: 'Hinge or slider axis.',
        ),
        FieldDoc(
          key: 'local_basis',
          type: 'Vec3',
          description: 'Owning-body generic-joint basis as Euler radians.',
        ),
        FieldDoc(
          key: 'connected_basis',
          type: 'Vec3',
          description: 'Connected-body generic-joint basis as Euler radians.',
        ),
        FieldDoc(
          key: 'axes',
          type: 'PhysicsJointAxes',
          description: 'Per-axis generic-joint constraints.',
        ),
        FieldDoc(
          key: 'lower_limit',
          type: 'number',
          description: 'Optional lower motion limit.',
        ),
        FieldDoc(
          key: 'upper_limit',
          type: 'number',
          description: 'Optional upper motion limit.',
        ),
        FieldDoc(
          key: 'motor_velocity',
          type: 'number',
          description: 'Optional motor target velocity.',
        ),
        FieldDoc(
          key: 'motor_max_force',
          type: 'number',
          description: 'Optional motor force cap.',
        ),
        FieldDoc(
          key: 'collisions_enabled',
          type: 'boolean',
          description: 'Allows joined bodies to collide.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsJointAxes',
      description: 'Six optional generic-joint degree-of-freedom configs.',
      fields: [
        FieldDoc(
          key: 'linear_x',
          type: 'PhysicsJointAxisOptions',
          description: 'Local linear X axis.',
        ),
        FieldDoc(
          key: 'linear_y',
          type: 'PhysicsJointAxisOptions',
          description: 'Local linear Y axis.',
        ),
        FieldDoc(
          key: 'linear_z',
          type: 'PhysicsJointAxisOptions',
          description: 'Local linear Z axis.',
        ),
        FieldDoc(
          key: 'angular_x',
          type: 'PhysicsJointAxisOptions',
          description: 'Local angular X axis.',
        ),
        FieldDoc(
          key: 'angular_y',
          type: 'PhysicsJointAxisOptions',
          description: 'Local angular Y axis.',
        ),
        FieldDoc(
          key: 'angular_z',
          type: 'PhysicsJointAxisOptions',
          description: 'Local angular Z axis.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsJointAxisOptions',
      description: 'Motion allowance and optional motor for one joint axis.',
      fields: [
        FieldDoc(
          key: 'motion',
          type: '"locked"|"free"|"limited"',
          description: 'Axis motion mode.',
        ),
        FieldDoc(
          key: 'lower',
          type: 'number',
          description: 'Lower limit for limited motion.',
        ),
        FieldDoc(
          key: 'upper',
          type: 'number',
          description: 'Upper limit for limited motion.',
        ),
        FieldDoc(
          key: 'motor',
          type: 'PhysicsJointMotorOptions',
          description: 'Optional position/velocity motor.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsJointMotorOptions',
      description: 'Generic-joint motor targets and strength model.',
      fields: [
        FieldDoc(
          key: 'target_position',
          type: 'number',
          description: 'Target axis position.',
        ),
        FieldDoc(
          key: 'target_velocity',
          type: 'number',
          description: 'Target axis velocity.',
        ),
        FieldDoc(
          key: 'stiffness',
          type: 'number',
          description: 'Position spring strength.',
        ),
        FieldDoc(
          key: 'damping',
          type: 'number',
          description: 'Velocity damping.',
        ),
        FieldDoc(
          key: 'max_force',
          type: 'number',
          description: 'Maximum motor force or acceleration.',
        ),
        FieldDoc(
          key: 'model',
          type: '"acceleration"|"force"',
          description: 'How motor strength is interpreted.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsCharacterOptions',
      description: 'Kinematic character move-and-slide configuration.',
      fields: [
        FieldDoc(
          key: 'up',
          type: 'Vec3',
          description: 'Character up direction.',
        ),
        FieldDoc(
          key: 'offset',
          type: 'number',
          description: 'Clearance retained around obstacles.',
        ),
        FieldDoc(
          key: 'slide',
          type: 'boolean',
          description: 'Slides along blocked surfaces.',
        ),
        FieldDoc(
          key: 'max_slope_climb_angle',
          type: 'number',
          description: 'Steepest climbable slope in radians.',
        ),
        FieldDoc(
          key: 'min_slope_slide_angle',
          type: 'number',
          description: 'Slope angle that begins sliding.',
        ),
        FieldDoc(
          key: 'snap_to_ground',
          type: 'number|boolean',
          description: 'Ground snap distance, or false to disable.',
        ),
        FieldDoc(
          key: 'autostep',
          type: 'boolean',
          description: 'Enables automatic step climbing.',
        ),
        FieldDoc(
          key: 'autostep_max_height',
          type: 'number',
          description: 'Maximum automatic step height.',
        ),
        FieldDoc(
          key: 'autostep_min_width',
          type: 'number',
          description: 'Minimum landing width.',
        ),
        FieldDoc(
          key: 'autostep_dynamic',
          type: 'boolean',
          description: 'Allows stepping on dynamic bodies.',
        ),
        FieldDoc(
          key: 'mass',
          type: 'number',
          description: 'Mass used when pushing dynamic bodies.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsCharacterState',
      description: 'Result of the most recent character movement.',
      fields: [
        FieldDoc(
          key: 'grounded',
          type: 'boolean',
          description: 'Whether the character is supported.',
        ),
        FieldDoc(
          key: 'sliding_down_slope',
          type: 'boolean',
          description: 'Whether slope rules forced a slide.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsContactEvent',
      description:
          'A collision or trigger transition resolved to ECS entities.',
      fields: [
        FieldDoc(
          key: 'sequence',
          type: 'integer',
          description: 'Monotonic event sequence.',
        ),
        FieldDoc(
          key: 'phase',
          type: '"began"|"ended"|"triggerEntered"|"triggerExited"',
          description: 'Contact transition.',
        ),
        FieldDoc(
          key: 'entity_a',
          type: 'integer',
          description: 'First entity.',
        ),
        FieldDoc(
          key: 'entity_b',
          type: 'integer',
          description: 'Second entity.',
        ),
        FieldDoc(
          key: 'contacts',
          type: 'PhysicsContactPoint[]',
          description: 'Contact manifold points for a began event.',
        ),
      ],
    ),
    TableDoc(
      name: 'PhysicsContactPoint',
      description: 'One point in a collision contact manifold.',
      fields: [
        FieldDoc(key: 'position', type: 'Vec3', description: 'World position.'),
        FieldDoc(key: 'normal', type: 'Vec3', description: 'World normal.'),
        FieldDoc(
          key: 'impulse',
          type: 'number',
          description: 'Resolved impulse.',
        ),
        FieldDoc(
          key: 'separation',
          type: 'number',
          description: 'Signed shape separation.',
        ),
      ],
    ),
    TableDoc(
      name: 'CameraControllerOptions',
      description: 'Portable orbit, follow, or fly camera configuration.',
      fields: [
        FieldDoc(
          key: 'kind',
          type: '"orbit"|"follow"|"fly"',
          description: 'Controller behavior.',
        ),
        FieldDoc(
          key: 'target_entity',
          type: 'integer',
          description: 'Entity followed by follow/orbit modes.',
        ),
        FieldDoc(
          key: 'target',
          type: 'Vec3',
          description: 'Fallback world-space target.',
        ),
        FieldDoc(
          key: 'distance',
          type: 'number',
          description: 'Orbit/follow distance.',
        ),
        FieldDoc(
          key: 'yaw',
          type: 'number',
          description: 'Initial azimuth in radians.',
        ),
        FieldDoc(
          key: 'pitch',
          type: 'number',
          description: 'Initial elevation in radians.',
        ),
        FieldDoc(
          key: 'min_distance',
          type: 'number',
          description: 'Closest dolly distance.',
        ),
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'Farthest dolly distance.',
        ),
        FieldDoc(
          key: 'min_pitch',
          type: 'number',
          description: 'Minimum elevation.',
        ),
        FieldDoc(
          key: 'max_pitch',
          type: 'number',
          description: 'Maximum elevation.',
        ),
        FieldDoc(
          key: 'look_height',
          type: 'number',
          description: 'Vertical follow-target offset.',
        ),
        FieldDoc(
          key: 'move_speed',
          type: 'number',
          description: 'Fly speed in world units per second.',
        ),
        FieldDoc(
          key: 'boost_multiplier',
          type: 'number',
          description: 'Fly boost speed multiplier.',
        ),
        FieldDoc(
          key: 'smoothing',
          type: 'number',
          description: 'Look/position settling time in seconds.',
        ),
        FieldDoc(
          key: 'movement_smoothing',
          type: 'number',
          description: 'Fly velocity settling time.',
        ),
        FieldDoc(
          key: 'move_vertical',
          type: 'boolean',
          description: 'Allows vertical and pitched fly movement.',
        ),
        FieldDoc(
          key: 'enabled',
          type: 'boolean',
          description: 'Whether the controller updates.',
        ),
      ],
    ),
    TableDoc(
      name: 'CameraActionMapOptions',
      description: 'Named actions translated into camera-controller intent.',
      fields: [
        FieldDoc(
          key: 'move_left',
          type: 'string',
          description: 'Move-left action.',
        ),
        FieldDoc(
          key: 'move_right',
          type: 'string',
          description: 'Move-right action.',
        ),
        FieldDoc(
          key: 'move_down',
          type: 'string',
          description: 'Move-down action.',
        ),
        FieldDoc(
          key: 'move_up',
          type: 'string',
          description: 'Move-up action.',
        ),
        FieldDoc(
          key: 'move_forward',
          type: 'string',
          description: 'Move-forward action.',
        ),
        FieldDoc(
          key: 'move_back',
          type: 'string',
          description: 'Move-back action.',
        ),
        FieldDoc(
          key: 'look_horizontal',
          type: 'string',
          description: 'Signed horizontal-look action.',
        ),
        FieldDoc(
          key: 'look_vertical',
          type: 'string',
          description: 'Signed vertical-look action.',
        ),
        FieldDoc(
          key: 'pan_horizontal',
          type: 'string',
          description: 'Signed horizontal-pan action.',
        ),
        FieldDoc(
          key: 'pan_vertical',
          type: 'string',
          description: 'Signed vertical-pan action.',
        ),
        FieldDoc(
          key: 'dolly_in',
          type: 'string',
          description: 'Digital dolly-in action.',
        ),
        FieldDoc(
          key: 'dolly_out',
          type: 'string',
          description: 'Digital dolly-out action.',
        ),
        FieldDoc(
          key: 'dolly',
          type: 'string',
          description: 'Signed analog dolly action.',
        ),
        FieldDoc(
          key: 'boost',
          type: 'string',
          description: 'Fly-camera boost action.',
        ),
        FieldDoc(
          key: 'look_speed',
          type: 'number',
          description: 'Analog look radians per second.',
        ),
        FieldDoc(
          key: 'pan_speed',
          type: 'number',
          description: 'Analog target-pan units per second.',
        ),
        FieldDoc(
          key: 'dolly_speed',
          type: 'number',
          description: 'Proportional dolly units per second.',
        ),
        FieldDoc(
          key: 'enabled',
          type: 'boolean',
          description: 'Whether action input is consumed.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePickOptions',
      description: 'Filtering options for render-geometry raycasts.',
      fields: [
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'Maximum world-space ray distance.',
        ),
        FieldDoc(
          key: 'layer_mask',
          type: 'integer',
          description: 'Renderable node layers included.',
        ),
        FieldDoc(
          key: 'include_invisible',
          type: 'boolean',
          description: 'Tests invisible render nodes.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePickHit',
      description:
          'Triangle-level hit against realized Flutter Scene geometry.',
      fields: [
        FieldDoc(
          key: 'entity',
          type: 'integer',
          description: 'Resolved ECS entity.',
        ),
        FieldDoc(
          key: 'point',
          type: 'Vec3',
          description: 'World hit position.',
        ),
        FieldDoc(
          key: 'normal',
          type: 'Vec3',
          description: 'World geometric normal.',
        ),
        FieldDoc(
          key: 'distance',
          type: 'number',
          description: 'Distance along the ray.',
        ),
        FieldDoc(
          key: 'uv',
          type: 'Vec2',
          description: 'Interpolated texture coordinate when present.',
        ),
        FieldDoc(
          key: 'barycentrics',
          type: 'Vec3',
          description: 'Triangle barycentric weights.',
        ),
        FieldDoc(
          key: 'triangle_index',
          type: 'integer',
          description: 'Triangle index in the primitive.',
        ),
        FieldDoc(
          key: 'primitive_index',
          type: 'integer',
          description: 'Mesh primitive index.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePointerOptions',
      description: 'Occlusion and interaction filtering for a scene pointer.',
      fields: [
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'Pointer reach in world units.',
        ),
        FieldDoc(
          key: 'layer_mask',
          type: 'integer',
          description: 'Layers that can occlude the pointer.',
        ),
        FieldDoc(
          key: 'interaction_mask',
          type: 'integer',
          description: 'Widget-surface layers the pointer may drive.',
        ),
      ],
    ),
    TableDoc(
      name: 'ScenePointerEvent',
      description:
          'Sequenced hover and interaction transition from one pointer.',
      fields: [
        FieldDoc(
          key: 'sequence',
          type: 'integer',
          description: 'Monotonic event sequence.',
        ),
        FieldDoc(
          key: 'pointer',
          type: 'integer',
          description: 'Application pointer identifier.',
        ),
        FieldDoc(
          key: 'phase',
          type: '"hoverEntered"|"hoverExited"|"moved"|"pressed"|"released"|"cancelled"|"scrolled"',
          description: 'Lifecycle phase.',
        ),
        FieldDoc(
          key: 'hit',
          type: 'ScenePickHit',
          description: 'Current render hit when present.',
        ),
        FieldDoc(
          key: 'scroll',
          type: 'Vec2',
          description: 'Scroll delta for scrolled events.',
        ),
      ],
    ),
    TableDoc(
      name: 'AudioSourceOptions',
      description: 'Flutter Scene compatible clip and spatialization settings.',
      fields: [
        FieldDoc(
          key: 'asset',
          type: 'string',
          description: 'Flutter audio asset key.',
        ),
        FieldDoc(
          key: 'playback',
          type: '"stopped"|"playing"|"paused"',
          description: 'Initial transport state.',
        ),
        FieldDoc(
          key: 'autoplay',
          type: 'boolean',
          description: 'Starts after the source loads and mounts.',
        ),
        FieldDoc(
          key: 'looping',
          type: 'boolean',
          description: 'Repeats playback.',
        ),
        FieldDoc(
          key: 'volume',
          type: 'number',
          description: 'Linear source gain.',
        ),
        FieldDoc(
          key: 'pitch',
          type: 'number',
          description: 'Playback-rate multiplier.',
        ),
        FieldDoc(
          key: 'positional',
          type: 'boolean',
          description: 'Enables world-space spatialization.',
        ),
        FieldDoc(
          key: 'bus',
          type: 'string',
          description: 'Named output mix bus.',
        ),
        FieldDoc(
          key: 'min_distance',
          type: 'number',
          description: 'Distance where attenuation begins.',
        ),
        FieldDoc(
          key: 'max_distance',
          type: 'number',
          description: 'Maximum attenuation distance.',
        ),
        FieldDoc(
          key: 'rolloff',
          type: '"none"|"inverse"|"linear"|"exponential"',
          description: 'Distance attenuation curve.',
        ),
        FieldDoc(
          key: 'rolloff_factor',
          type: 'number',
          description: 'Attenuation curve steepness.',
        ),
        FieldDoc(
          key: 'doppler_factor',
          type: 'number',
          description: 'Doppler strength; zero disables it.',
        ),
      ],
    ),
    TableDoc(
      name: 'HotReloadResult',
      description: 'Completed application hot-reload transaction.',
      fields: [
        FieldDoc(
          key: 'revision',
          type: 'integer',
          description: 'Monotonic reload revision.',
          required: true,
        ),
        FieldDoc(
          key: 'targets',
          type: 'string[]',
          description: 'Dependency-ordered target identifiers.',
          required: true,
        ),
        FieldDoc(
          key: 'microseconds',
          type: 'integer',
          description: 'Total coordinator execution time.',
          required: true,
        ),
      ],
    ),
  ];

  static const aliases = <AliasDoc>[
    AliasDoc(
      name: 'HotReloadKind',
      type: '"asset"|"scene"|"prefab"|"script"|"material"|"shader"',
      description: 'Asset-backed category accepted by HotReload.path.',
    ),
    AliasDoc(
      name: 'ComponentBundle',
      type: '{[string]:table}',
      description: 'Component names mapped to reflected field values.',
    ),
    AliasDoc(
      name: 'TimerClock',
      type: '"frame"|"fixed"',
      description: 'Scaled clock driving a Lua timer.',
    ),
    AliasDoc(
      name: 'StateValue',
      type: 'string|number|boolean',
      description: 'Comparable scalar value stored by a Lua state machine.',
    ),
    AliasDoc(
      name: 'ComponentLifecycle',
      type: '"added"|"changed"|"removed"',
      description: 'Component transition observed by a Lua observer system.',
    ),
    AliasDoc(
      name: 'SystemSchedule',
      type: '"startup"|"pre_update"|"fixed_update"|"update"|"post_update"|"shutdown"|string',
      description: 'Built-in stage or a custom schedule registered with App.add_schedule.',
    ),
    AliasDoc(
      name: 'SystemHandler',
      type: 'fun(context: integer|integer[]|QueryRow[], delta: number, events: ScriptEvent[], local_state: table)',
      description: 'Unfiltered systems receive the host entity; queried systems receive entity identifiers or fetched rows. Local state is isolated per registration.',
    ),
    AliasDoc(
      name: 'RunCondition',
      type: 'fun(entity: integer, delta: number): boolean',
      description: 'Predicate controlling whether a Lua system or set runs.',
    ),
    AliasDoc(
      name: 'SystemErrorHandler',
      type: 'fun(error: string, system: string, schedule: SystemSchedule): boolean',
      description: 'Handles one Lua system failure; return true to continue the schedule.',
    ),
    AliasDoc(
      name: 'PrefabFactory',
      type: 'fun(entity: integer)',
      description: 'Imperative setup function receiving the new entity.',
    ),
    AliasDoc(
      name: 'FmatParameterValue',
      type: 'number|Vec2|Vec3|Vec4|number[]|string',
      description: 'Typed FMAT value; hex strings target source-color-aware vec4 parameters and 16-number arrays target mat4.',
    ),
    AliasDoc(
      name: 'PhysicsCombineRule',
      type: '"average"|"min"|"max"|"multiply"',
      description: 'How two collider material values combine at contact.',
    ),
    AliasDoc(
      name: 'SceneMeshTopology',
      type: '"triangles"|"triangle_strip"|"lines"|"line_strip"|"points"',
      description: 'GPU primitive assembly for procedural geometry.',
    ),
    AliasDoc(
      name: 'ShaderMaterialSceneInput',
      type: '"opaque_scene_color"|"filtered_scene_color"|"depth"',
      description: 'Engine texture produced for a custom material.',
    ),
    AliasDoc(
      name: 'PostEffectInsertion',
      type: '"before_tone_mapping"|"after_tone_mapping"',
      description: 'Post-effect color-chain insertion point.',
    ),
    AliasDoc(
      name: 'CustomRenderStage',
      type: '"after_scene"|"before_tone_mapping"|"after_tone_mapping"|"after_anti_aliasing"',
      description: 'Stable custom-pass pipeline anchor.',
    ),
    AliasDoc(
      name: 'CustomRenderInput',
      type: '"depth"|"normals"|"shadow_map"',
      description: 'Optional engine geometry input requested by a pass.',
    ),
    AliasDoc(
      name: 'GpuAssetKind',
      type: '"texture"|"scene"',
      description: 'Shared-cache loader used by GpuResources.preload.',
    ),
    AliasDoc(
      name: 'EnvironmentAssetState',
      type: '"not_loaded"|"loading"|"loaded"|"failed"',
      description: 'Asynchronous HDR environment residency state.',
    ),
    AliasDoc(
      name: 'AssetEventKind',
      type: '"added"|"loaded"|"modified"|"failed"|"removed"',
      description: 'Lifecycle transition emitted by the typed asset cache.',
    ),
    AliasDoc(
      name: 'AssetLoadState',
      type: '"not_loaded"|"loading"|"loaded"|"failed"',
      description: 'Asynchronous state returned by Assets.state.',
    ),
  ];
}

/// Editor-only type schemas shared by the public namespaced engine libraries.
///
/// These descriptors deliberately have no runtime values: option-table and
/// alias names are LuaLS types, not globals scripts can read at runtime.
class NodeEngineLuaSchemaLibrary extends NodeEngineDocumentedLibrary {
  @override
  String get name => '';

  @override
  void registerFunctions(LibraryRegistrationContext context) {
    _validateSchema();
    for (final table in NodeEngineLuaLibrary.tables) {
      context.describeTable(table.name, table);
    }
    for (final alias in NodeEngineLuaLibrary.aliases) {
      context.describeAlias(alias.name, alias);
    }
  }

  static void _validateSchema() {
    final names = <String>{};
    for (final table in NodeEngineLuaLibrary.tables) {
      if (!names.add(table.name)) {
        throw StateError('Duplicate Lua editor schema `${table.name}`.');
      }
    }
    for (final alias in NodeEngineLuaLibrary.aliases) {
      if (!names.add(alias.name)) {
        throw StateError('Duplicate Lua editor schema `${alias.name}`.');
      }
    }
  }
}

/// A documented, namespaced Lua API assembled over native engine bindings.
class NodeEngineFacadeLibrary extends NodeEngineDocumentedLibrary {
  NodeEngineFacadeLibrary({
    required this.namespace,
    required this.summary,
    required this.functions,
  });

  final String namespace;
  final String summary;
  final Map<String, ({NodeLuaCallback callback, FunctionDoc doc})> functions;

  @override
  String get name => namespace;

  @override
  String get description => summary;

  @override
  void registerFunctions(LibraryRegistrationContext context) {
    if (namespace.isEmpty) {
      throw StateError('A public Node Engine Lua library needs a namespace.');
    }
    final builder = BuiltinFunctionBuilder(context);
    for (final entry in functions.entries) {
      if (entry.value.doc.summary.trim().isEmpty) {
        throw StateError(
          'Lua API `$namespace.${entry.key}` needs an editor summary.',
        );
      }
      context.define(
        entry.key,
        builder.create(
          (arguments) => _tableResult(entry.value.callback(arguments)),
        ),
      );
      context.describe(entry.key, entry.value.doc);
    }
  }

  static Object? _tableResult(Object? result) =>
      result is List || result is Map ? Value.wrap(result) : result;
}
