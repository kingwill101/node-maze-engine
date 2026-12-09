import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lualike/docs.dart';
import 'package:lualike/lualike.dart';
// These functions are publicly exported by flutter_scene/scene.dart, but the
// barrel also imports dart:ui. The Lua metadata generator is a pure Dart CLI,
// so import the UI-independent source module directly.
// ignore: implementation_imports
import 'package:flutter_scene/src/material/diffuse_sh.dart' as flutter_scene;
import 'package:scene/physics.dart' as scene_physics;
import 'package:vector_math/vector_math.dart';

import '../assets/assets.dart';
import '../assets/scene_archive_asset.dart';
import '../audio/audio_components.dart';
import '../engine/core_plugins.dart';
import '../engine/deterministic_random.dart';
import '../engine/app.dart';
import '../engine/component_binding.dart';
import '../engine/resource_binding.dart';
import '../engine/save_slots.dart';
import '../engine/entity.dart';
import '../engine/events.dart';
import '../engine/event_binding.dart';
import '../engine/hot_reload.dart';
import '../engine/system.dart';
import '../engine/world.dart';
import '../engine/scene_archive.dart';
import '../engine/scene_tree.dart';
import '../game/components.dart';
import '../platformer/platformer_components.dart';
import '../platformer/platformer_system.dart';
import '../physics/physics_plugin.dart';
import '../scene/camera_plugin.dart';
import '../scene/environment_assets.dart';
import '../scene/custom_effects.dart';
import '../scene/picking.dart';
import '../scene/path_registry.dart';
import '../scene/render_components.dart';
import '../scene/render_diagnostics.dart';
import '../scene/resource_diagnostics.dart';
import 'node_engine_lua_library.dart';
import 'script_resources.dart';
import 'lua_events.dart';

/// LuaLike bridge for Godot-style behavior callbacks.
///
/// A host owns one Lua VM so script globals are isolated. Mutating functions
/// are deliberately narrow; structural operations are deferred by [World].
class LuaBehaviorRuntime {
  LuaBehaviorRuntime(
    this.engine, {
    this.canMove,
    this.player,
    this.personality,
    this.chooseDirection,
    this.isPowerActive,
    this.emitSignal,
    this.randomSeed = 0,
    SceneTree? sceneTree,
  }) : sceneTree = sceneTree ?? engine.resources.maybeGet<SceneTree>() {
    _installInputResources();
    if (!engine.resources.contains<DeterministicRandomStreams>()) {
      engine.resources.insert(DeterministicRandomStreams(randomSeed));
    }
    _installNativeComponentBindings();
    _synchronizeScriptRuntimeComponents();
    _registerApi();
    _lua.register(NodeEngineLuaLibrary(_bindings));
    _lua.register(NodeEngineLuaSchemaLibrary());
    _registerFacadeLibraries();
  }

  final EngineContext engine;
  final bool Function(Entity entity, MoveDirection direction)? canMove;
  final Entity? player;
  final String Function(Entity entity)? personality;
  final MoveDirection Function(
    Entity entity,
    double targetX,
    double targetZ,
    bool flee,
  )?
  chooseDirection;
  final bool Function()? isPowerActive;
  final void Function(LuaSignal signal)? emitSignal;
  final SceneTree? sceneTree;
  final int randomSeed;
  // Game scripts do not expose Lua weak-table or __gc semantics, so Dart can
  // reclaim their object graphs without running Lua's parallel collector.
  final LuaLike _lua = LuaLike(gcPolicy: LuaGcPolicy.hostManaged);
  final Stopwatch _diagnosticClock = Stopwatch()..start();
  final Map<String, NodeLuaCallback> _bindings = {};
  final Map<String, String> _modulePaths = <String, String>{};
  final Map<String, _ScriptTimer> _timers = {};
  final Map<String, ComponentQueryPlan> _namedQueryPlans = {};
  final Map<String, RelationKey<Object?>> _luaRelations = {};
  RuntimeComponentRegistry? _loadingRuntimeComponents;
  final _LuaTimeState _time = _LuaTimeState();
  final Map<int, AssetHandle<TextAsset>> _luaTextAssets = {};
  final Map<int, AssetHandle<SceneArchiveAsset>> _luaSceneAssets = {};
  final Map<int, AssetLoadGroup> _luaAssetGroups = {};
  final Map<int, AssetRetentionScope> _luaAssetScopes = {};
  final EventReader<AssetEvent<TextAsset>> _textAssetEvents = EventReader();
  int _nextLuaAssetGroup = 1;
  int _physicsContactCursor = 0;
  int _pointerEventCursor = 0;
  bool _modulesSealed = false;
  CommandErrorHandler? _installedCommandErrorHandler;

  /// Registers a VM-local source module consumed by standard Lua `require`.
  ///
  /// Modules must be installed before [load]. LuaLike owns execution and
  /// `package.loaded` caching; the engine supplies portable virtual files.
  void registerModule(String name, String source, {String? path}) {
    if (_modulesSealed) {
      throw StateError('Lua modules must be registered before the main script');
    }
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_.]*$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'Invalid Lua module name');
    }
    final modulePath = _modulePath(name, path);
    final previous = _modulePaths[name];
    if (previous != null && previous != modulePath) {
      throw StateError('Lua module `$name` is already registered at $previous');
    }
    _modulePaths[name] = modulePath;
    _lua.fileManager.registerVirtualFile(modulePath, source);
    final resolverPath = '${name.replaceAll('.', '/')}.lua';
    if (resolverPath != modulePath) {
      _lua.fileManager.registerVirtualFile(resolverPath, source);
    }
  }

  List<String> get moduleNames =>
      _modulePaths.keys.toList(growable: false)..sort();

  String? modulePath(String name) => _modulePaths[name];

  /// Replaces a registered virtual module and hot-patches its cached table.
  ///
  /// Table identity is preserved, so Lua closures that retained the value from
  /// an earlier `require()` observe the replacement immediately. Modules that
  /// return scalars or functions are replaced in `package.loaded`, but existing
  /// local references to those immutable values cannot be rewritten.
  Future<Object?> replaceModuleSource(String name, String source) async {
    final path = _modulePaths[name];
    if (path == null) {
      throw ArgumentError.value(name, 'name', 'Lua module is not registered');
    }
    _lua.fileManager.registerVirtualFile(path, source);
    final resolverPath = '${name.replaceAll('.', '/')}.lua';
    if (resolverPath != path) {
      _lua.fileManager.registerVirtualFile(resolverPath, source);
    }
    if (!_modulesSealed) return null;
    return _lua.call('__node_reload_module', [name]);
  }

  Future<Object?> capturePrefabState() =>
      _lua.call('__node_capture_prefab_state', const []);

  Future<void> restorePrefabState(Object? snapshot) async {
    await _lua.call('__node_restore_prefab_state', [snapshot]);
  }

  Future<bool> refreshPrefabCatalog(
    String path, {
    bool propagate = true,
  }) async =>
      await _lua.call('__node_refresh_prefab_catalog', [path, propagate]) ==
      true;

  /// Returns VM-defined component schemas for inspectors and editor tooling.
  Future<Map<String, Object?>> reflectedComponentSchemas() async {
    if (!_modulesSealed) return const {};
    final result = await _lua.call(
      '__node_component_schema_snapshot',
      const [],
    );
    return _stringObjectMap(result);
  }

  NativeComponentBindingRegistry get _nativeBindings =>
      engine.resources.get<NativeComponentBindingRegistry>();

  NativeResourceBindingRegistry get _nativeResourceBindings =>
      engine.resources.get<NativeResourceBindingRegistry>();

  NativeEventBindingRegistry get _nativeEventBindings =>
      engine.resources.get<NativeEventBindingRegistry>();

  static String _modulePath(String name, String? requestedPath) {
    final normalized = (requestedPath ?? '${name.replaceAll('.', '/')}.lua')
        .replaceAll('\\', '/');
    final parts = normalized.split('/');
    if (normalized.startsWith('/') ||
        parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw ArgumentError.value(
        requestedPath,
        'path',
        'Lua module paths must be normalized relative paths',
      );
    }
    return normalized;
  }

  void _installInputResources() {
    final actions = engine.resources.maybeGet<ActionInput>();
    final buttons =
        engine.resources.maybeGet<ButtonInput<String>>() ??
        actions?.buttons ??
        ButtonInput<String>();
    final axes =
        engine.resources.maybeGet<AxisInput<String>>() ??
        actions?.axes ??
        AxisInput<String>();
    if (actions != null &&
        (!identical(actions.buttons, buttons) ||
            !identical(actions.axes, axes))) {
      throw StateError(
        'Installed ActionInput does not share the installed button and axis '
        'resources',
      );
    }
    if (!engine.resources.contains<ButtonInput<String>>()) {
      engine.resources.insert(buttons);
    }
    if (!engine.resources.contains<AxisInput<String>>()) {
      engine.resources.insert(axes);
    }
    if (!engine.resources.contains<ActionInput>()) {
      engine.resources.insert(ActionInput(buttons, axes));
    }
    if (!engine.resources.contains<ScriptResources>()) {
      engine.resources.insert(ScriptResources());
    }
  }

  void _installNativeComponentBindings() {
    void install<T extends Object>(
      ReflectedNativeComponent<T> binding, {
      bool archive = true,
    }) {
      final named = _nativeBindings.byName(binding.name);
      final typed = _nativeBindings.byType(binding.componentType);
      if (named != null || typed != null) {
        if (named?.componentType != binding.componentType ||
            typed?.name != binding.name) {
          throw StateError(
            'Core Lua component `${binding.name}` conflicts with a plugin binding',
          );
        }
        return;
      }
      _nativeBindings.register(binding, archive: archive);
    }

    install(
      ReflectedNativeComponent<Transform3>(
        name: 'transform',
        schema: const {
          'defaults': {'x': 0, 'y': 0, 'z': 0},
          'fields': {
            'x': {'type': 'number'},
            'y': {'type': 'number'},
            'z': {'type': 'number'},
          },
          'allow_extra': false,
        },
        encoder: (value) => {'x': value.x, 'y': value.y, 'z': value.z},
        decoder: (value) {
          final data = _stringObjectMap(value);
          return Transform3(
            (data['x'] as num).toDouble(),
            (data['y'] as num).toDouble(),
            (data['z'] as num).toDouble(),
          );
        },
      ),
      archive: false,
    );
    install(
      ReflectedNativeComponent<LocalTransform>(
        name: 'local_transform',
        schema: const {
          'defaults': {
            'translation': {'x': 0, 'y': 0, 'z': 0},
            'rotation': {'x': 0, 'y': 0, 'z': 0, 'w': 1},
            'scale': {'x': 1, 'y': 1, 'z': 1},
          },
          'fields': {
            'translation': {'type': 'table'},
            'rotation': {'type': 'table'},
            'scale': {'type': 'table'},
          },
          'allow_extra': false,
        },
        encoder: (value) => {
          'translation': _vec3Map(value.translation),
          'rotation': {
            'x': value.rotation.x,
            'y': value.rotation.y,
            'z': value.rotation.z,
            'w': value.rotation.w,
          },
          'scale': _vec3Map(value.scale),
        },
        decoder: (value) {
          final data = _stringObjectMap(value);
          final rotation = _vector4(data['rotation'], Vector4(0, 0, 0, 1));
          return LocalTransform(
            translation: _vector3(data['translation']),
            rotation: Quaternion(
              rotation.x,
              rotation.y,
              rotation.z,
              rotation.w,
            ),
            scale: _vector3(data['scale'], Vector3.all(1)),
          );
        },
      ),
      archive: false,
    );
    install(
      ReflectedNativeComponent<ScriptProperties>(
        name: 'properties',
        schema: const {
          'defaults': <String, Object?>{},
          'fields': <String, Object?>{},
          'allow_extra': true,
        },
        encoder: (value) => value.values,
        decoder: (value) => ScriptProperties(_stringObjectMap(value)),
      ),
      archive: false,
    );
    install(
      ReflectedNativeComponent<ScriptGroups>(
        name: 'groups',
        schema: const {
          'defaults': {'values': <Object?>[]},
          'fields': {
            'values': {'type': 'table'},
          },
          'allow_extra': false,
        },
        encoder: (value) => {'values': value.values.toList()..sort()},
        decoder: (value) {
          final data = _stringObjectMap(value);
          return ScriptGroups(_stringList(data['values']));
        },
      ),
      archive: false,
    );
    install(
      ReflectedNativeComponent<GridMover>(
        name: 'mover',
        schema: const {
          'defaults': {'speed': 4, 'direction': 'none', 'requested': 'none'},
          'fields': {
            'speed': {'type': 'number', 'min': 0},
            'direction': {
              'type': 'string',
              'one_of': ['none', 'left', 'right', 'up', 'down'],
            },
            'requested': {
              'type': 'string',
              'one_of': ['none', 'left', 'right', 'up', 'down'],
            },
          },
          'allow_extra': false,
        },
        encoder: (value) => {
          'speed': value.speed,
          'direction': value.direction.name,
          'requested': value.requested.name,
        },
        decoder: (value) {
          final data = _stringObjectMap(value);
          final mover = GridMover(speed: (data['speed'] as num).toDouble());
          mover.direction = _moveDirection(data['direction']);
          mover.requested = _moveDirection(data['requested']);
          return mover;
        },
      ),
    );
    install(
      ReflectedNativeMarker<PlayerTag>(name: 'player', create: PlayerTag.new),
    );
    install(
      ReflectedNativeMarker<GhostTag>(name: 'ghost', create: GhostTag.new),
    );
    install(
      ReflectedNativeComponent<DoorTag>(
        name: 'door',
        schema: const {
          'defaults': {'open': false},
          'fields': {
            'open': {'type': 'boolean'},
          },
          'allow_extra': false,
        },
        encoder: (value) => {'open': value.open},
        decoder: (value) =>
            DoorTag(open: _stringObjectMap(value)['open'] as bool),
      ),
    );
    install(
      ReflectedNativeMarker<KeyPickupTag>(
        name: 'key',
        create: KeyPickupTag.new,
      ),
    );
    install(
      ReflectedNativeComponent<TrapTag>(
        name: 'trap',
        schema: const {
          'defaults': {'active': true, 'cooldown': 0},
          'fields': {
            'active': {'type': 'boolean'},
            'cooldown': {'type': 'number', 'min': 0},
          },
          'allow_extra': false,
        },
        encoder: (value) => {
          'active': value.active,
          'cooldown': value.cooldown,
        },
        decoder: (value) {
          final data = _stringObjectMap(value);
          final trap = TrapTag(active: data['active'] as bool);
          trap.cooldown = (data['cooldown'] as num).toDouble();
          return trap;
        },
      ),
    );
  }

  bool isEntityAlive(Entity entity) => engine.world.isAlive(entity);

  void _registerFacadeLibraries() {
    NodeLuaCallback native(String name) =>
        (arguments) => _bindings[name]!(arguments);
    FunctionDoc doc(
      String summary,
      List<DocParam> params, {
      String? returns,
      String? returnType,
      bool async = false,
    }) => FunctionDoc(
      summary: summary,
      params: params,
      returns: returns,
      returnType: returnType,
      category: 'scripting',
      nodiscard: returnType != null,
      async: async,
    );

    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'World',
        summary: 'Dynamic ECS world access for Lua systems and behaviors.',
        functions: {
          'query': (
            callback: (args) =>
                _bindings['query_components']!([args, const []]),
            doc: doc(
              'Returns entities containing every requested component.',
              [DocParam('...', 'string', 'Required component names.')],
              returns: 'Matching entity identifiers.',
              returnType: 'integer[]',
            ),
          ),
          'query_filtered': (
            callback: (args) {
              final result = _bindings['query_components_since']!([
                args.isEmpty ? const <String, Object?>{} : args.first,
                const <String, Object?>{},
              ]);
              return (result as Map)['entities'];
            },
            doc: doc(
              'Returns entities matching a declarative ECS query filter.',
              [DocParam('filter', 'QueryFilter', 'Component query rules.')],
              returns: 'Matching entity identifiers.',
              returnType: 'integer[]',
            ),
          ),
          'query_rows': (
            callback: (args) {
              final result = _bindings['query_components_since']!([
                args.isEmpty ? const <String, Object?>{} : args.first,
                const <String, Object?>{},
              ]);
              return (result as Map)['rows'];
            },
            doc: doc(
              'Fetches named component values for entities matching a query.',
              [DocParam('filter', 'QueryFilter', 'Query with fetch names.')],
              returns: 'Live entity and component-value rows.',
              returnType: 'QueryRow[]',
            ),
          ),
          'query_many': (
            callback: (args) => _luaQueryMany(args, rows: false),
            doc: doc(
              'Filters a supplied entity list without scanning the world.',
              [
                DocParam('entities', 'integer[]', 'Entity identifiers.'),
                DocParam('filter', 'QueryFilter', 'Component query rules.'),
              ],
              returns: 'Matching live identifiers in supplied order.',
              returnType: 'integer[]',
            ),
          ),
          'query_rows_many': (
            callback: (args) => _luaQueryMany(args, rows: true),
            doc: doc(
              'Fetches query rows for a supplied entity list without a world scan.',
              [
                DocParam('entities', 'integer[]', 'Entity identifiers.'),
                DocParam('filter', 'QueryFilter', 'Query with fetch names.'),
              ],
              returns: 'Matching packed rows in supplied order.',
              returnType: 'QueryRow[]',
            ),
          ),
          'query_single': (
            callback: (args) =>
                _singleLuaQuery(args, rows: false, allowEmpty: false),
            doc: doc(
              'Returns the unique entity matching a declarative query.',
              [DocParam('filter', 'QueryFilter', 'Component query rules.')],
              returns: 'The unique matching entity; zero or many matches fail.',
              returnType: 'integer',
            ),
          ),
          'query_single_or_nil': (
            callback: (args) =>
                _singleLuaQuery(args, rows: false, allowEmpty: true),
            doc: doc(
              'Returns zero or one matching entity while rejecting ambiguity.',
              [DocParam('filter', 'QueryFilter', 'Component query rules.')],
              returns: 'Nil for no match or the unique entity.',
              returnType: 'integer|nil',
            ),
          ),
          'query_row_single': (
            callback: (args) =>
                _singleLuaQuery(args, rows: true, allowEmpty: false),
            doc: doc(
              'Returns the unique packed component row matching a query.',
              [DocParam('filter', 'QueryFilter', 'Query with fetch names.')],
              returns: 'The unique row; zero or many matches fail.',
              returnType: 'QueryRow',
            ),
          ),
          'query_row_single_or_nil': (
            callback: (args) =>
                _singleLuaQuery(args, rows: true, allowEmpty: true),
            doc: doc(
              'Returns zero or one packed row while rejecting ambiguity.',
              [DocParam('filter', 'QueryFilter', 'Query with fetch names.')],
              returns: 'Nil for no match or the unique row.',
              returnType: 'QueryRow|nil',
            ),
          ),
          'query_pairs': (
            callback: (args) => _luaQueryPairs(args, rows: false),
            doc: doc(
              'Returns every unique unordered entity pair matching a query.',
              [
                DocParam('filter', 'QueryFilter', 'Component query rules.'),
                DocParam(
                  'max_pairs',
                  'integer|nil',
                  'Optional upper bound that rejects an oversized result.',
                  optional: true,
                ),
              ],
              returns: 'Pairs with no self-pairs or reversed duplicates.',
              returnType: 'QueryEntityPair[]',
            ),
          ),
          'query_row_pairs': (
            callback: (args) => _luaQueryPairs(args, rows: true),
            doc: doc(
              'Returns every unique unordered packed-row pair matching a query.',
              [
                DocParam('filter', 'QueryFilter', 'Query with fetch names.'),
                DocParam(
                  'max_pairs',
                  'integer|nil',
                  'Optional upper bound that rejects an oversized result.',
                  optional: true,
                ),
              ],
              returns: 'Packed row pairs without self-pairs or duplicates.',
              returnType: 'QueryRowPair[]',
            ),
          ),
          'query_changes': (
            callback: native('query_components_since'),
            doc: doc(
              'Queries component lifecycle changes and advances a reusable cursor.',
              [
                DocParam(
                  'filter',
                  'QueryFilter',
                  'Component and change rules.',
                ),
                DocParam(
                  'cursor',
                  'QueryCursor|nil',
                  'Previous cursor.',
                  optional: true,
                ),
              ],
              returns: 'Matching entities and the next cursor.',
              returnType: 'QueryChangeResult',
            ),
          ),
          'query_cache': (
            callback: native('query_cache_diagnostics'),
            doc: doc(
              'Reports prepared archetype-query cache usage for this Lua VM.',
              const [],
              returns: 'Plan count and aggregate archetype cache statistics.',
              returnType: 'QueryCacheDiagnostics',
            ),
          ),
          'exists': (
            callback: native('entity_is_alive'),
            doc: doc(
              'Tests whether an entity identifier currently refers to a live entity.',
              [DocParam('entity', 'integer', 'Entity identifier.')],
              returns: 'True while the entity is alive.',
              returnType: 'boolean',
            ),
          ),
          'components': (
            callback: native('entity_component_names'),
            doc: doc(
              'Returns every Lua-visible component attached to an entity.',
              [DocParam('entity', 'integer', 'Entity identifier.')],
              returns: 'Sorted reflected-native and script component names.',
              returnType: 'string[]',
            ),
          ),
          'inspect': (
            callback: native('entity_inspect'),
            doc: doc(
              'Captures all Lua-visible component data attached to an entity.',
              [DocParam('entity', 'integer', 'Entity identifier.')],
              returns: 'A component-name keyed snapshot, or nil when dead.',
              returnType: 'table<string|any>|nil',
            ),
          ),
          'archetypes': (
            callback: native('world_archetypes'),
            doc: doc(
              'Returns stable native and Lua ECS layouts with live entity counts.',
              const [],
              returns: 'Every archetype encountered by this world.',
              returnType: 'WorldArchetypeInfo[]',
            ),
          ),
          'diagnostics': (
            callback: native('world_diagnostics'),
            doc: doc(
              'Validates packed ECS storage and returns its current shape.',
              const [],
              returns: 'Validated world storage diagnostics.',
              returnType: 'WorldStorageDiagnostics',
            ),
          ),
          'location': (
            callback: native('world_entity_location'),
            doc: doc(
              'Returns an entity current dense archetype row.',
              [DocParam('entity', 'integer', 'Entity identifier.')],
              returns: 'Current location, or nil when the entity is not live.',
              returnType: 'WorldEntityLocation|nil',
            ),
          ),
          'get': (
            callback: native('get_component'),
            doc: doc(
              'Returns a component table for an entity.',
              [
                DocParam('entity', 'integer', 'Entity identifier.'),
                DocParam('component', 'string', 'Component name.'),
              ],
              returns: 'Live component data, or nil.',
              returnType: 'table|nil',
            ),
          ),
          'has': (
            callback: native('entity_has_component'),
            doc: doc(
              'Tests whether an entity contains a component.',
              [
                DocParam('entity', 'integer', 'Entity identifier.'),
                DocParam('component', 'string', 'Component name.'),
              ],
              returns: 'True when the component exists.',
              returnType: 'boolean',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Scene',
        summary: 'Backend-neutral Flutter Scene authoring API.',
        functions: {
          'mesh': (
            callback: native('scene_set_mesh'),
            doc: doc('Creates or updates an entity mesh.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'SceneMeshOptions', 'Mesh definition.'),
            ]),
          ),
          'procedural_mesh': (
            callback: native('scene_set_procedural_mesh'),
            doc: doc('Creates or rebuilds an arbitrary vertex-array mesh.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneProceduralMeshOptions',
                'Vertex and topology data.',
              ),
            ]),
          ),
          'remove_procedural_mesh': (
            callback: native('scene_remove_procedural_mesh'),
            doc: doc('Removes an arbitrary procedural mesh.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'render_policy': (
            callback: native('scene_set_render_policy'),
            doc: doc('Configures culling, light channels, and shadow policy.', [
              DocParam('entity', 'integer', 'Visual entity identifier.'),
              DocParam(
                'options',
                'SceneRenderPolicyOptions',
                'Renderer scheduling policy.',
              ),
            ]),
          ),
          'material': (
            callback: native('scene_set_material'),
            doc: doc('Creates or updates an entity material.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneMaterialOptions',
                'Material definition.',
              ),
            ]),
          ),
          'light': (
            callback: native('scene_set_light'),
            doc: doc('Creates or updates an entity light.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'SceneLightOptions', 'Light definition.'),
            ]),
          ),
          'remove_mesh': (
            callback: native('scene_remove_mesh'),
            doc: doc('Removes an entity mesh.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'remove_light': (
            callback: native('scene_remove_light'),
            doc: doc('Removes an entity light.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'semantics': (
            callback: native('scene_set_semantics'),
            doc: doc('Adds projected 3D accessibility metadata.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneSemanticsOptions',
                'Labels, bounds, and supported actions.',
              ),
            ]),
          ),
          'remove_semantics': (
            callback: native('scene_remove_semantics'),
            doc: doc('Removes projected accessibility metadata.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'camera': (
            callback: native('scene_set_camera'),
            doc: doc('Creates or updates an entity camera.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneCameraOptions',
                'Camera lens definition.',
              ),
            ]),
          ),
          'physical_camera_exposure': (
            callback: native('scene_physical_camera_exposure'),
            doc: doc(
              'Computes physical pinhole-camera exposure from photographic settings.',
              [
                DocParam(
                  'options',
                  'ScenePhysicalCameraOptions',
                  'Exposure settings.',
                ),
              ],
              returnType: 'number',
            ),
          ),
          'pick': (
            callback: native('scene_pick'),
            doc: doc(
              'Raycasts against realized render geometry rather than colliders.',
              [
                DocParam('origin', 'Vec3', 'World-space ray origin.'),
                DocParam('direction', 'Vec3', 'Ray direction.'),
                DocParam(
                  'options',
                  'ScenePickOptions',
                  'Render query filters.',
                  optional: true,
                ),
              ],
              returnType: 'ScenePickHit|nil',
            ),
          ),
          'model': (
            callback: native('scene_set_asset'),
            doc: doc('Loads an animated 3D model on an entity.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneModelOptions',
                'Model asset and animation settings.',
              ),
            ]),
          ),
          'animation': (
            callback: native('scene_control_animation'),
            doc: doc('Creates or updates a model animation clip.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam(
                'name',
                'string',
                'Imported or authored animation name.',
              ),
              DocParam(
                'options',
                'SceneAnimationControlOptions',
                'Playback, blending, and seek controls.',
              ),
            ], returnType: 'SceneAnimationState'),
          ),
          'define_animation': (
            callback: native('scene_define_animation'),
            doc: doc('Defines or hot-reloads a script-authored model clip.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam(
                'options',
                'SceneAuthoredAnimationOptions',
                'Named transform or morph timelines.',
              ),
            ]),
          ),
          'remove_defined_animation': (
            callback: native('scene_remove_defined_animation'),
            doc: doc('Removes a script-authored animation definition.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam('name', 'string', 'Authored animation name.'),
            ]),
          ),
          'remove_animation': (
            callback: native('scene_remove_animation'),
            doc: doc('Stops and removes a model animation playback request.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam(
                'name',
                'string',
                'Imported or authored animation name.',
              ),
            ]),
          ),
          'animation_state': (
            callback: native('scene_animation_state'),
            doc: doc('Returns the requested playback state for a model clip.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam('name', 'string', 'Imported animation name.'),
            ], returnType: 'SceneAnimationState|nil'),
          ),
          'model_node': (
            callback: native('scene_set_model_node'),
            doc: doc('Overrides a named node inside a loaded model.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam(
                'selector',
                'string',
                'Node name, name path, index path, or dot for the root.',
              ),
              DocParam(
                'options',
                'SceneModelNodeOverrideOptions',
                'Partial local transform, visibility, and morph state.',
              ),
            ]),
          ),
          'remove_model_node_override': (
            callback: native('scene_remove_model_node_override'),
            doc: doc('Restores a model node to its pre-override state.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam('selector', 'string', 'Node selector.'),
            ]),
          ),
          'model_nodes': (
            callback: native('scene_model_nodes'),
            doc: doc('Lists the latest realized imported-node inventory.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
            ], returnType: 'SceneModelNodeState[]'),
          ),
          'model_node_state': (
            callback: native('scene_model_node_state'),
            doc: doc('Finds one realized imported node.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam('selector', 'string', 'Path or node name.'),
            ], returnType: 'SceneModelNodeState|nil'),
          ),
          'material_variant': (
            callback: native('scene_set_material_variant'),
            doc: doc('Selects a named material variant on a loaded model.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
              DocParam('name', 'string', 'KHR_materials_variants name.'),
            ], returnType: 'SceneModelVariantState'),
          ),
          'reset_material_variant': (
            callback: native('scene_reset_material_variant'),
            doc: doc('Restores the source materials on a loaded model.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
            ], returnType: 'SceneModelVariantState'),
          ),
          'material_variant_state': (
            callback: native('scene_material_variant_state'),
            doc: doc('Returns the realized material-variant inventory.', [
              DocParam('entity', 'integer', 'Model entity identifier.'),
            ], returnType: 'SceneModelVariantState'),
          ),
          'widget_surface': (
            callback: native('scene_set_widget_surface'),
            doc: doc('Places a host-registered Flutter widget in 3D.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneWidgetSurfaceOptions',
                'Host slot and capture settings.',
              ),
            ]),
          ),
          'remove_widget_surface': (
            callback: native('scene_remove_widget_surface'),
            doc: doc('Removes a world-space widget surface.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'splat': (
            callback: native('scene_set_splat'),
            doc: doc('Places a registered Gaussian-splat scene asset.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'SceneSplatOptions', 'Splat controls.'),
            ]),
          ),
          'remove_splat': (
            callback: native('scene_remove_splat'),
            doc: doc('Removes a Gaussian-splat component.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'line_segments': (
            callback: native('scene_set_line_segments'),
            doc: doc('Creates a GPU-expanded line-segment batch.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'SceneLineSegmentsOptions', 'Line settings.'),
            ]),
          ),
          'update_line_segments': (
            callback: native('scene_update_line_segments'),
            doc: doc('Replaces a retained line batch.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('segments', 'SceneLineSegment[]', 'New segments.'),
            ]),
          ),
          'polyline': (
            callback: native('scene_set_polyline'),
            doc: doc('Creates a native continuous camera-facing polyline.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'ScenePolylineOptions', 'Polyline settings.'),
            ]),
          ),
          'update_polyline': (
            callback: native('scene_update_polyline'),
            doc: doc('Updates retained polyline points or draw range.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'ScenePolylineUpdate', 'Mutable values.'),
            ]),
          ),
          'highlight': (
            callback: native('scene_set_highlight'),
            doc: doc('Sets a selection-outline color on an entity.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('color', 'Vec4', 'Linear RGBA outline color.'),
            ]),
          ),
          'remove_highlight': (
            callback: native('scene_remove_highlight'),
            doc: doc('Removes an entity selection outline.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'render_view': (
            callback: native('scene_set_render_view'),
            doc: doc('Configures an ECS camera as a render view.', [
              DocParam('entity', 'integer', 'Camera entity identifier.'),
              DocParam('options', 'SceneRenderViewOptions', 'View settings.'),
            ]),
          ),
          'renderer': (
            callback: native('scene_set_renderer'),
            doc: doc('Configures root Flutter Scene rendering policy.', [
              DocParam('entity', 'integer', 'Settings entity identifier.'),
              DocParam('options', 'SceneRendererOptions', 'Renderer settings.'),
            ]),
          ),
          'remove_renderer': (
            callback: native('scene_remove_renderer'),
            doc: doc('Removes root rendering policy from an entity.', [
              DocParam('entity', 'integer', 'Settings entity identifier.'),
            ]),
          ),
          'request_render_target': (
            callback: native('scene_request_render_target'),
            doc: doc('Requests the next frame for a manual render target.', [
              DocParam('entity', 'integer', 'Camera entity identifier.'),
            ]),
          ),
          'particles': (
            callback: native('scene_set_particles'),
            doc: doc('Creates or updates a Flutter Scene particle emitter.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'table', 'Emitter and module settings.'),
            ]),
          ),
          'mesh_particles': (
            callback: native('scene_set_mesh_particles'),
            doc: doc('Creates particles rendered as instanced 3D meshes.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneMeshParticleOptions',
                'Simulation and mesh settings.',
              ),
            ]),
          ),
          'mesh_particles_paused': (
            callback: native('scene_set_mesh_particles_paused'),
            doc: doc('Pauses or resumes a retained mesh-particle simulation.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('paused', 'boolean', 'Whether simulation is held.'),
            ]),
          ),
          'trail': (
            callback: native('scene_set_trail'),
            doc: doc('Adds or updates a world-space ribbon trail.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'SceneTrailOptions', 'Trail settings.'),
            ]),
          ),
          'trail_emitting': (
            callback: native('scene_set_trail_emitting'),
            doc: doc('Starts or stops recording new trail points.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('emitting', 'boolean', 'Whether to record points.'),
            ]),
          ),
          'clear_trail': (
            callback: native('scene_clear_trail'),
            doc: doc('Immediately clears an entity trail history.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'instances': (
            callback: native('scene_set_instances'),
            doc: doc('Creates or replaces a GPU-instanced primitive batch.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneInstancedMeshOptions',
                'Batch and instance settings.',
              ),
            ]),
          ),
          'update_instances': (
            callback: native('scene_update_instances'),
            doc: doc(
              'Replaces transforms and colors in an existing instance batch.',
              [
                DocParam('entity', 'integer', 'Entity identifier.'),
                DocParam(
                  'instances',
                  'SceneInstanceOptions[]',
                  'New instance records.',
                ),
              ],
            ),
          ),
          'environment': (
            callback: native('scene_set_environment'),
            doc: doc('Configures scene lighting and post-processing.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneEnvironmentOptions',
                'Environment effect settings.',
              ),
            ]),
          ),
          'reset_auto_exposure': (
            callback: native('scene_reset_auto_exposure'),
            doc: doc('Clears temporal automatic-exposure adaptation.', [
              DocParam('entity', 'integer', 'Environment entity identifier.'),
            ]),
          ),
          'invalidate_sky': (
            callback: native('scene_invalidate_sky'),
            doc: doc('Requests a procedural-sky lighting rebake.', [
              DocParam('entity', 'integer', 'Environment entity identifier.'),
            ]),
          ),
          'lod': (
            callback: native('scene_set_lod'),
            doc: doc('Creates screen-size-selected geometry levels.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'SceneLodOptions', 'LOD levels and policy.'),
            ]),
          ),
          'lod_settings': (
            callback: native('scene_set_lod_settings'),
            doc: doc('Updates mutable LOD selection settings.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('lod_bias', 'number', 'Projected-size multiplier.'),
              DocParam('blend_range', 'number', 'Cross-fade band half-width.'),
            ]),
          ),
          'billboards': (
            callback: native('scene_set_billboards'),
            doc: doc('Creates a camera-facing billboard/flipbook batch.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneBillboardBatchOptions',
                'Batch and sprite settings.',
              ),
            ]),
          ),
          'update_billboards': (
            callback: native('scene_update_billboards'),
            doc: doc('Replaces live instances in a billboard batch.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'instances',
                'SceneBillboardInstanceOptions[]',
                'New sprite records.',
              ),
            ]),
          ),
          'swept': (
            callback: native('scene_set_swept'),
            doc: doc('Sweeps a ribbon, tube, or profile along a 3D path.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneSweptGeometryOptions',
                'Path and topology settings.',
              ),
            ]),
          ),
          'update_swept_path': (
            callback: native('scene_update_swept_path'),
            doc: doc('Re-sweeps retained geometry along replacement points.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('points', 'Vec3[]', 'Replacement path/control points.'),
            ]),
          ),
          'define_path': (
            callback: native('scene_define_path'),
            doc: doc(
              'Defines or hot-reloads a named reusable 3D path.',
              [
                DocParam('name', 'string', 'Stable path name.'),
                DocParam(
                  'options',
                  'ScenePathOptions',
                  'Curve and control points.',
                ),
              ],
              returns: 'Path summary.',
              returnType: 'ScenePathState',
            ),
          ),
          'remove_path': (
            callback: native('scene_remove_path'),
            doc: doc(
              'Removes a named reusable path.',
              [DocParam('name', 'string', 'Path name.')],
              returns: 'Whether a path was removed.',
              returnType: 'boolean',
            ),
          ),
          'paths': (
            callback: native('scene_paths'),
            doc: doc(
              'Lists defined reusable path names.',
              const [],
              returns: 'Sorted path names.',
              returnType: 'string[]',
            ),
          ),
          'path_state': (
            callback: native('scene_path_state'),
            doc: doc(
              'Inspects a named reusable path.',
              [DocParam('name', 'string', 'Path name.')],
              returns: 'Path summary.',
              returnType: 'ScenePathState',
            ),
          ),
          'path_position': (
            callback: native('scene_path_position'),
            doc: doc(
              'Evaluates a position on a named path.',
              [
                DocParam('name', 'string', 'Path name.'),
                DocParam(
                  'value',
                  'number',
                  'Normalized parameter or distance.',
                ),
                DocParam(
                  'by_distance',
                  'boolean',
                  'Treat value as world distance.',
                  optional: true,
                ),
              ],
              returns: 'World-space path position.',
              returnType: 'Vec3',
            ),
          ),
          'path_frame': (
            callback: native('scene_path_frame'),
            doc: doc(
              'Evaluates an oriented frame on a named path.',
              [
                DocParam('name', 'string', 'Path name.'),
                DocParam(
                  'value',
                  'number',
                  'Normalized parameter or distance.',
                ),
                DocParam(
                  'by_distance',
                  'boolean',
                  'Treat value as world distance.',
                  optional: true,
                ),
              ],
              returns: 'Position and rotation-minimizing axes.',
              returnType: 'ScenePathFrame',
            ),
          ),
          'sample_path': (
            callback: native('scene_sample_path'),
            doc: doc(
              'Samples points from a named path.',
              [
                DocParam('name', 'string', 'Path name.'),
                DocParam(
                  'count',
                  'integer',
                  'Number of samples, at least two.',
                ),
                DocParam(
                  'evenly_spaced',
                  'boolean',
                  'Use equal arc-length spacing.',
                  optional: true,
                ),
              ],
              returns: 'Sampled world-space positions.',
              returnType: 'Vec3[]',
            ),
          ),
          'environment_volume': (
            callback: native('scene_set_environment_volume'),
            doc: doc('Adds a blended local lighting environment.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneEnvironmentVolumeOptions',
                'Volume and environment settings.',
              ),
            ]),
          ),
          'reflection_probe': (
            callback: native('scene_set_reflection_probe'),
            doc: doc('Adds a local cubemap reflection probe.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneReflectionProbeOptions',
                'Probe settings.',
              ),
            ]),
          ),
          'request_reflection_capture': (
            callback: native('scene_request_reflection_capture'),
            doc: doc('Requests a new reflection capture on the next render.', [
              DocParam('entity', 'integer', 'Probe entity identifier.'),
            ]),
          ),
          'planar_reflector': (
            callback: native('scene_set_planar_reflector'),
            doc: doc('Adds a planar mirror or water reflection surface.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'ScenePlanarReflectorOptions',
                'Reflector settings.',
              ),
            ]),
          ),
          'irradiance_volume': (
            callback: native('scene_set_irradiance_volume'),
            doc: doc('Adds a dynamic diffuse-light irradiance volume.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'SceneIrradianceVolumeOptions',
                'Volume settings.',
              ),
            ]),
          ),
          'invalidate_irradiance': (
            callback: native('scene_invalidate_irradiance'),
            doc: doc('Invalidates cached irradiance data for an entity.', [
              DocParam('entity', 'integer', 'Volume entity identifier.'),
            ]),
          ),
          'evaluate_diffuse_sh': (
            callback: native('scene_evaluate_diffuse_sh'),
            doc: doc(
              'Evaluates Flutter Scene diffuse spherical harmonics for a normal.',
              [
                DocParam(
                  'coefficients',
                  'Vec3[]',
                  'Exactly nine RGB coefficients.',
                ),
                DocParam('direction', 'Vec3', 'Surface normal direction.'),
              ],
              returns: 'Linear reflected RGB radiance.',
              returnType: 'Vec3',
            ),
          ),
          'describe_diffuse_sh': (
            callback: native('scene_describe_diffuse_sh'),
            doc: doc(
              'Checks a Flutter Scene diffuse SH field for range and ringing.',
              [
                DocParam(
                  'coefficients',
                  'Vec3[]',
                  'Exactly nine RGB coefficients.',
                ),
                DocParam(
                  'direction_count',
                  'integer',
                  'Sphere samples.',
                  optional: true,
                ),
              ],
              returns: 'Diagnostic summary.',
              returnType: 'SceneDiffuseShSummary',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Node',
        summary: 'Godot-style entity and scene-tree operations.',
        functions: {
          'get': (
            callback: native('get_node'),
            doc: doc('Finds an entity by path.', [
              DocParam('path', 'string', 'Scene-tree path.'),
            ], returnType: 'integer'),
          ),
          'has': (
            callback: native('has_node'),
            doc: doc('Tests whether a path exists.', [
              DocParam('path', 'string', 'Scene-tree path.'),
            ], returnType: 'boolean'),
          ),
          'path': (
            callback: native('get_node_path'),
            doc: doc('Returns an entity scene path.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ], returnType: 'string'),
          ),
          'queue_free': (
            callback: native('entity_destroy'),
            doc: doc('Queues an entity for destruction.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'queue_free_recursive': (
            callback: native('entity_destroy_recursive'),
            doc: doc('Queues an entity and all descendants for destruction.', [
              DocParam('entity', 'integer', 'Root entity identifier.'),
            ]),
          ),
          'set_parent': (
            callback: native('entity_set_parent'),
            doc: doc('Queues a hierarchy reparent or detaches with nil.', [
              DocParam('entity', 'integer', 'Child entity identifier.'),
              DocParam(
                'parent',
                'integer|nil',
                'New parent, or nil to detach.',
              ),
            ]),
          ),
          'parent': (
            callback: native('entity_get_parent'),
            doc: doc('Returns the current parent entity.', [
              DocParam('entity', 'integer', 'Child entity identifier.'),
            ], returnType: 'integer|nil'),
          ),
          'children': (
            callback: native('entity_get_children'),
            doc: doc('Returns direct children in stable entity order.', [
              DocParam('entity', 'integer', 'Parent entity identifier.'),
            ], returnType: 'integer[]'),
          ),
          'add_to_group': (
            callback: native('entity_add_to_group'),
            doc: doc('Adds an entity to a group.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('group', 'string', 'Group name.'),
            ]),
          ),
          'remove_from_group': (
            callback: native('entity_remove_from_group'),
            doc: doc('Removes an entity from a group.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('group', 'string', 'Group name.'),
            ]),
          ),
          'is_in_group': (
            callback: native('entity_is_in_group'),
            doc: doc('Tests entity group membership.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('group', 'string', 'Group name.'),
            ], returnType: 'boolean'),
          ),
          'remove_component': (
            callback: native('remove_component'),
            doc: doc('Removes a dynamic component.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('component', 'string', 'Component name.'),
            ]),
          ),
          'has_component': (
            callback: native('entity_has_component'),
            doc: doc('Tests component membership.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('component', 'string', 'Component name.'),
            ], returnType: 'boolean'),
          ),
          'get_component': (
            callback: native('get_component'),
            doc: doc('Returns component data.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('component', 'string', 'Component name.'),
            ], returnType: 'table|nil'),
          ),
          'add_component': (
            callback: native('add_component'),
            doc: doc(
              'Immediately adds or replaces a reflected ECS component.',
              [
                DocParam('entity', 'integer', 'Entity identifier.'),
                DocParam('component', 'string', 'Component name.'),
                DocParam(
                  'data',
                  'table|nil',
                  'Component fields.',
                  optional: true,
                ),
              ],
              returns: 'Target entity identifier.',
              returnType: 'integer',
            ),
          ),
          'get_value': (
            callback: native('get_component_value'),
            doc: doc('Reads a component field.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('component', 'string', 'Component name.'),
              DocParam('key', 'string', 'Field name.'),
            ], returnType: 'any'),
          ),
          'set_value': (
            callback: native('set_component_value'),
            doc: doc('Writes a component field.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('component', 'string', 'Component name.'),
              DocParam('key', 'string', 'Field name.'),
              DocParam('value', 'any', 'New value.'),
            ]),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'SceneTree',
        summary: 'Queries over paths, groups, and dynamic components.',
        functions: {
          'get_nodes_in_group': (
            callback: native('get_nodes_in_group'),
            doc: doc('Returns entities in a group.', [
              DocParam('group', 'string', 'Group name.'),
            ], returnType: 'integer[]'),
          ),
          'get_nodes_with_component': (
            callback: native('get_nodes_with_component'),
            doc: doc('Returns entities with a component.', [
              DocParam('component', 'string', 'Component name.'),
            ], returnType: 'integer[]'),
          ),
          'node_count': (
            callback: (_) => sceneTree?.paths.length ?? 0,
            doc: doc(
              'Returns registered scene node count.',
              const [],
              returnType: 'integer',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'RenderDiagnostics',
        summary: 'One-frame Flutter Scene render-graph diagnostics.',
        functions: {
          'capture': (
            callback: native('render_capture_graph'),
            doc: doc(
              'Captures the next rendered frame and returns portable metadata.',
              [
                DocParam(
                  'options',
                  'RenderGraphCaptureOptions',
                  'Capture limits and target view.',
                  optional: true,
                ),
              ],
              returns: 'Pass timings, dependencies, and resource metadata.',
              returnType: 'RenderGraphCapture',
              async: true,
            ),
          ),
          'latest': (
            callback: native('render_latest_capture'),
            doc: doc(
              'Returns the most recent completed capture.',
              const [],
              returns: 'Latest capture, or nil.',
              returnType: 'RenderGraphCapture|nil',
            ),
          ),
          'state': (
            callback: native('render_capture_state'),
            doc: doc(
              'Returns capture progress, revision, and last error.',
              const [],
              returns: 'Current diagnostics state.',
              returnType: 'RenderGraphCaptureState',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'RenderEffects',
        summary:
            'Shader-bundle post effects and depth-aware custom render passes.',
        functions: {
          'post_effect': (
            callback: native('render_set_post_effect'),
            doc: doc(
              'Creates or replaces a full-screen post effect.',
              [DocParam('options', 'PostEffectOptions', 'Effect definition.')],
              returnType: 'boolean',
              async: true,
            ),
          ),
          'custom_pass': (
            callback: native('render_set_custom_pass'),
            doc: doc(
              'Creates or replaces a custom pipeline pass.',
              [
                DocParam(
                  'options',
                  'CustomRenderPassOptions',
                  'Pass definition.',
                ),
              ],
              returnType: 'boolean',
              async: true,
            ),
          ),
          'remove_post_effect': (
            callback: native('render_remove_post_effect'),
            doc: doc('Removes a post effect.', [
              DocParam('id', 'string', 'Effect identifier.'),
            ], returnType: 'boolean'),
          ),
          'remove_custom_pass': (
            callback: native('render_remove_custom_pass'),
            doc: doc('Removes a custom pass.', [
              DocParam('id', 'string', 'Pass identifier.'),
            ], returnType: 'boolean'),
          ),
          'set_enabled': (
            callback: native('render_effect_set_enabled'),
            doc: doc('Enables or disables an effect or pass.', [
              DocParam('id', 'string', 'Effect or pass identifier.'),
              DocParam('enabled', 'boolean', 'New enabled state.'),
            ]),
          ),
          'state': (
            callback: native('render_effect_state'),
            doc: doc(
              'Returns registered, loading, and failed effects.',
              const [],
              returnType: 'RenderEffectsState',
            ),
          ),
          'clear': (
            callback: native('render_effect_clear'),
            doc: doc('Removes every custom effect and pass.', const []),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'GpuResources',
        summary:
            'Named Flutter Scene asset scopes and resident-memory diagnostics.',
        functions: {
          'group': (
            callback: native('gpu_resource_group_create'),
            doc: doc('Creates or reuses a named ownership scope.', [
              DocParam('name', 'string', 'Stable scope name.'),
            ], returnType: 'string'),
          ),
          'preload': (
            callback: native('gpu_resource_preload'),
            doc: doc(
              'Loads an asset and assigns its cache claim to a scope.',
              [
                DocParam('group', 'string', 'Existing scope name.'),
                DocParam('kind', 'GpuAssetKind', 'Asset loader kind.'),
                DocParam('asset', 'string', 'Flutter asset path.'),
              ],
              returnType: 'boolean',
              async: true,
            ),
          ),
          'wait': (
            callback: native('gpu_resource_wait'),
            doc: doc(
              'Waits for every load currently tracked by a scope.',
              [DocParam('group', 'string', 'Existing scope name.')],
              returnType: 'boolean',
              async: true,
            ),
          ),
          'status': (
            callback: native('gpu_resource_group_status'),
            doc: doc('Returns loading progress and failures for a scope.', [
              DocParam('group', 'string', 'Existing scope name.'),
            ], returnType: 'GpuResourceGroupStatus'),
          ),
          'release': (
            callback: native('gpu_resource_group_release'),
            doc: doc(
              'Returns every cache claim owned by a scope.',
              [DocParam('group', 'string', 'Scope name.')],
              returnType: 'boolean',
              async: true,
            ),
          ),
          'memory_report': (
            callback: native('gpu_memory_report'),
            doc: doc(
              'Returns a snapshot of shared GPU cache residency.',
              const [],
              returnType: 'GpuMemoryReport',
            ),
          ),
          'clear_caches': (
            callback: native('gpu_resource_clear_caches'),
            doc: doc(
              'Releases all scopes and force-clears shared scene caches.',
              const [],
              returnType: 'boolean',
              async: true,
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Physics',
        summary: 'Backend-neutral rigid bodies, colliders, and scene queries.',
        functions: {
          'body': (
            callback: native('physics_set_body'),
            doc: doc('Creates or replaces an entity rigid body.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'PhysicsBodyOptions', 'Body configuration.'),
            ]),
          ),
          'collider': (
            callback: native('physics_set_collider'),
            doc: doc('Creates or replaces an entity collider.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam(
                'options',
                'PhysicsColliderOptions',
                'Shape, material, and filter configuration.',
              ),
            ]),
          ),
          'remove': (
            callback: native('physics_remove'),
            doc: doc('Removes physics components from an entity.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'raycast': (
            callback: native('physics_raycast'),
            doc: doc(
              'Returns the closest collider along a ray.',
              [
                DocParam('origin', 'Vec3', 'World-space ray origin.'),
                DocParam('direction', 'Vec3', 'Ray direction.'),
                DocParam(
                  'options',
                  'PhysicsQueryOptions',
                  'Query filters.',
                  optional: true,
                ),
              ],
              returns: 'Closest hit, or nil.',
              returnType: 'PhysicsRayHit|nil',
            ),
          ),
          'overlap_sphere': (
            callback: native('physics_overlap_sphere'),
            doc: doc(
              'Returns entities overlapping a sphere.',
              [
                DocParam('center', 'Vec3', 'World-space sphere center.'),
                DocParam('radius', 'number', 'Sphere radius.'),
                DocParam(
                  'options',
                  'PhysicsQueryOptions',
                  'Query filters.',
                  optional: true,
                ),
              ],
              returns: 'Unique overlapping entity identifiers.',
              returnType: 'integer[]',
            ),
          ),
          'overlap_box': (
            callback: native('physics_overlap_box'),
            doc: doc('Returns entities overlapping an oriented box.', [
              DocParam('center', 'Vec3', 'World-space box center.'),
              DocParam('half_extents', 'Vec3', 'Box half-size.'),
              DocParam(
                'options',
                'PhysicsQueryOptions',
                'Query filters.',
                optional: true,
              ),
            ], returnType: 'integer[]'),
          ),
          'shape_cast': (
            callback: native('physics_shape_cast'),
            doc: doc('Sweeps a collision shape and returns its closest hit.', [
              DocParam('shape', 'PhysicsShapeOptions', 'Shape to sweep.'),
              DocParam('origin', 'Vec3', 'Starting world position.'),
              DocParam('direction', 'Vec3', 'Sweep direction.'),
              DocParam('distance', 'number', 'Maximum sweep distance.'),
              DocParam(
                'options',
                'PhysicsQueryOptions',
                'Query filters.',
                optional: true,
              ),
            ], returnType: 'PhysicsRayHit|nil'),
          ),
          'joint': (
            callback: native('physics_set_joint'),
            doc: doc('Creates or replaces a constraint on an entity body.', [
              DocParam('entity', 'integer', 'Owning body entity.'),
              DocParam('options', 'PhysicsJointOptions', 'Joint definition.'),
            ]),
          ),
          'character': (
            callback: native('physics_set_character'),
            doc: doc(
              'Creates or replaces a kinematic move-and-slide controller.',
              [
                DocParam('entity', 'integer', 'Character entity.'),
                DocParam(
                  'options',
                  'PhysicsCharacterOptions',
                  'Controller settings.',
                ),
              ],
            ),
          ),
          'move_character': (
            callback: native('physics_move_character'),
            doc: doc(
              'Queues desired movement for the next fixed physics step.',
              [
                DocParam('entity', 'integer', 'Character entity.'),
                DocParam('translation', 'Vec3', 'Desired translation.'),
              ],
            ),
          ),
          'character_state': (
            callback: native('physics_character_state'),
            doc: doc('Returns the latest character grounding result.', [
              DocParam('entity', 'integer', 'Character entity.'),
            ], returnType: 'PhysicsCharacterState'),
          ),
          'contact_events': (
            callback: native('physics_contact_events'),
            doc: doc(
              'Returns collision events not yet read by this Lua VM.',
              const [],
              returnType: 'PhysicsContactEvent[]',
            ),
          ),
          'set_velocity': (
            callback: native('physics_set_velocity'),
            doc: doc('Sets a registered body linear velocity.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('velocity', 'Vec3', 'World-space velocity.'),
            ]),
          ),
          'apply_impulse': (
            callback: native('physics_apply_impulse'),
            doc: doc('Applies an instantaneous impulse to a body.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('impulse', 'Vec3', 'World-space impulse.'),
            ]),
          ),
          'apply_force': (
            callback: native('physics_apply_force'),
            doc: doc('Applies a continuous force to a body.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('force', 'Vec3', 'World-space force.'),
            ]),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Camera',
        summary: 'Intent-driven portable orbit, fly, and follow cameras.',
        functions: {
          'controller': (
            callback: native('camera_set_controller'),
            doc: doc('Creates or replaces a camera controller.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam(
                'options',
                'CameraControllerOptions',
                'Controller settings.',
              ),
            ]),
          ),
          'action_map': (
            callback: native('camera_set_action_map'),
            doc: doc('Maps named gameplay actions into camera intent.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam(
                'options',
                'CameraActionMapOptions',
                'Action names and response speeds.',
              ),
            ]),
          ),
          'look': (
            callback: native('camera_look'),
            doc: doc('Adds yaw and pitch intent in radians.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam('yaw', 'number', 'Yaw delta.'),
              DocParam('pitch', 'number', 'Pitch delta.'),
            ]),
          ),
          'move': (
            callback: native('camera_move'),
            doc: doc('Adds local fly-camera movement intent.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam('motion', 'Vec3', 'Right, up, and forward intent.'),
              DocParam('boost', 'boolean', 'Uses boost speed.', optional: true),
            ]),
          ),
          'dolly': (
            callback: native('camera_dolly'),
            doc: doc('Adds proportional orbit/follow dolly intent.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam('amount', 'number', 'Positive moves closer.'),
            ]),
          ),
          'pan': (
            callback: native('camera_pan'),
            doc: doc('Adds normalized orbit-target pan intent.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam('x', 'number', 'Horizontal fraction.'),
              DocParam('y', 'number', 'Vertical fraction.'),
            ]),
          ),
          'target': (
            callback: native('camera_set_target'),
            doc: doc('Changes a controller target point or followed entity.', [
              DocParam('entity', 'integer', 'Camera entity.'),
              DocParam(
                'target',
                'Vec3|integer',
                'World point or entity identifier.',
              ),
            ]),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Pointer',
        summary: 'Multi-pointer render picking and widget-surface interaction.',
        functions: {
          'point': (
            callback: native('pointer_point'),
            doc: doc('Moves a pointer along a world-space ray.', [
              DocParam('pointer', 'integer', 'Application pointer identifier.'),
              DocParam('origin', 'Vec3', 'World-space origin.'),
              DocParam('direction', 'Vec3', 'Ray direction.'),
              DocParam(
                'options',
                'ScenePointerOptions',
                'Picking and interaction filters.',
                optional: true,
              ),
            ], returnType: 'ScenePickHit|nil'),
          ),
          'press': (
            callback: native('pointer_press'),
            doc: doc(
              'Begins capture on the currently hovered widget surface.',
              [DocParam('pointer', 'integer', 'Pointer identifier.')],
            ),
          ),
          'release': (
            callback: native('pointer_release'),
            doc: doc('Releases the current pointer capture.', [
              DocParam('pointer', 'integer', 'Pointer identifier.'),
            ]),
          ),
          'cancel': (
            callback: native('pointer_cancel'),
            doc: doc('Cancels a pointer interaction.', [
              DocParam('pointer', 'integer', 'Pointer identifier.'),
            ]),
          ),
          'scroll': (
            callback: native('pointer_scroll'),
            doc: doc('Scrolls the currently hovered widget surface.', [
              DocParam('pointer', 'integer', 'Pointer identifier.'),
              DocParam('delta', 'Vec2', 'Logical-pixel scroll delta.'),
            ]),
          ),
          'remove': (
            callback: native('pointer_remove'),
            doc: doc('Disposes a pointer and emits a final hover exit.', [
              DocParam('pointer', 'integer', 'Pointer identifier.'),
            ]),
          ),
          'events': (
            callback: native('pointer_events'),
            doc: doc(
              'Returns pointer events not yet read by this Lua VM.',
              const [],
              returnType: 'ScenePointerEvent[]',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Assets',
        summary: 'Asynchronous typed asset loading and hot reload.',
        functions: {
          'load_text': (
            callback: native('asset_load_text'),
            doc: doc(
              'Starts loading a text asset and returns its stable handle.',
              [DocParam('path', 'string', 'Logical asset path.')],
              returns: 'Text asset handle.',
              returnType: 'integer',
            ),
          ),
          'state': (
            callback: native('asset_state'),
            doc: doc(
              'Returns the current state of a text asset handle.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returns: 'Current asynchronous load state.',
              returnType: 'AssetLoadState',
            ),
          ),
          'recursive_state': (
            callback: native('asset_recursive_state'),
            doc: doc(
              'Returns state across an asset and all transitive dependencies.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returnType: 'AssetLoadState',
            ),
          ),
          'text': (
            callback: native('asset_text'),
            doc: doc(
              'Waits for and returns a text asset.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returns: 'Loaded UTF-8 text.',
              returnType: 'string',
            ),
          ),
          'text_recursive': (
            callback: native('asset_text_recursive'),
            doc: doc(
              'Waits for an asset and its transitive dependencies.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returns: 'Loaded UTF-8 text.',
              returnType: 'string',
            ),
          ),
          'reload': (
            callback: native('asset_reload'),
            doc: doc(
              'Reloads an asset while preserving its handle.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returns: 'Reloaded UTF-8 text.',
              returnType: 'string',
            ),
          ),
          'error': (
            callback: native('asset_error'),
            doc: doc(
              'Returns the most recent load error for a text asset.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returns: 'Error text, or nil.',
              returnType: 'string|nil',
            ),
          ),
          'remove': (
            callback: native('asset_remove'),
            doc: doc('Removes an asset and cancels an in-flight load.', [
              DocParam('handle', 'integer', 'Text asset handle.'),
            ]),
          ),
          'events': (
            callback: native('asset_events'),
            doc: doc(
              'Returns text-asset lifecycle events not yet read by this VM.',
              const [],
              returnType: 'TextAssetEvent[]',
            ),
          ),
          'dependencies': (
            callback: native('asset_dependencies'),
            doc: doc('Returns direct assets requested by this asset loader.', [
              DocParam('handle', 'integer', 'Text asset handle.'),
            ], returnType: 'AssetDependency[]'),
          ),
          'dependents': (
            callback: native('asset_dependents'),
            doc: doc(
              'Returns loaded assets that directly depend on this asset.',
              [DocParam('handle', 'integer', 'Text asset handle.')],
              returnType: 'AssetDependency[]',
            ),
          ),
          'group': (
            callback: native('asset_group'),
            doc: doc(
              'Creates a recursive preload group from typed asset handles.',
              [
                DocParam(
                  'handles',
                  'integer[]|nil',
                  'Optional text or scene handles.',
                ),
              ],
              returns: 'VM-local asset group identifier.',
              returnType: 'integer',
            ),
          ),
          'group_add': (
            callback: native('asset_group_add'),
            doc: doc('Adds a typed asset to an existing preload group.', [
              DocParam('group', 'integer', 'Asset group identifier.'),
              DocParam('handle', 'integer', 'Text or scene asset handle.'),
            ]),
          ),
          'group_progress': (
            callback: native('asset_group_progress'),
            doc: doc(
              'Returns deduplicated recursive readiness for a preload group.',
              [DocParam('group', 'integer', 'Asset group identifier.')],
              returnType: 'AssetGroupProgress',
            ),
          ),
          'group_wait': (
            callback: native('asset_group_wait'),
            doc: doc(
              'Waits for all current group members and their dependencies.',
              [DocParam('group', 'integer', 'Asset group identifier.')],
              returnType: 'boolean',
            ),
          ),
          'group_release': (
            callback: native('asset_group_release'),
            doc: doc('Releases a VM-local preload group.', [
              DocParam('group', 'integer', 'Asset group identifier.'),
            ]),
          ),
          'scope': (
            callback: native('asset_scope'),
            doc: doc(
              'Creates an asset-retention scope owned by this Lua VM.',
              [DocParam('label', 'string|nil', 'Diagnostic scope label.')],
              returns: 'VM-local retention scope identifier.',
              returnType: 'integer',
            ),
          ),
          'retain': (
            callback: native('asset_retain'),
            doc: doc(
              'Retains an asset and its dependency graph during collection.',
              [
                DocParam('scope', 'integer', 'Retention scope identifier.'),
                DocParam('handle', 'integer', 'Text or scene asset handle.'),
              ],
            ),
          ),
          'unretain': (
            callback: native('asset_unretain'),
            doc: doc('Removes one asset from a retention scope.', [
              DocParam('scope', 'integer', 'Retention scope identifier.'),
              DocParam('handle', 'integer', 'Text or scene asset handle.'),
            ], returnType: 'boolean'),
          ),
          'scope_members': (
            callback: native('asset_scope_members'),
            doc: doc('Lists explicitly retained roots in a scope.', [
              DocParam('scope', 'integer', 'Retention scope identifier.'),
            ], returnType: 'AssetDependency[]'),
          ),
          'scope_release': (
            callback: native('asset_scope_release'),
            doc: doc('Releases all ownership held by a retention scope.', [
              DocParam('scope', 'integer', 'Retention scope identifier.'),
            ]),
          ),
          'collect_unused': (
            callback: native('asset_collect_unused'),
            doc: doc(
              'Disposes assets outside every live retention-scope graph.',
              const [],
              returnType: 'AssetCollectionResult',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'HotReload',
        summary: 'Dependency-ordered application hot reload with rollback and diagnostics.',
        functions: {
          'path': (
            callback: native('hot_reload_path'),
            doc: doc(
              'Reloads an asset-backed script, scene, prefab, material, or shader.',
              [
                DocParam('kind', 'HotReloadKind', 'Reload target category.'),
                DocParam('path', 'string', 'Logical asset path.'),
              ],
              returnType: 'HotReloadResult',
            ),
          ),
          'revision': (
            callback: native('hot_reload_revision'),
            doc: doc(
              'Returns the latest application hot-reload revision.',
              const [],
              returnType: 'integer',
            ),
          ),
          'is_reloading': (
            callback: native('hot_reload_is_reloading'),
            doc: doc(
              'Reports whether the shared coordinator is applying a plan.',
              const [],
              returnType: 'boolean',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'EnvironmentAssets',
        summary: 'Asynchronous HDR, EXR, LDR, and KTX2 environment assets.',
        functions: {
          'preload': (
            callback: native('environment_asset_preload'),
            doc: doc(
              'Loads and GPU-prefilters an environment asset.',
              [
                DocParam('asset', 'string', 'Flutter asset path.'),
                DocParam(
                  'options',
                  'EnvironmentAssetOptions',
                  'Decode and bake settings.',
                  optional: true,
                ),
              ],
              returns: 'True when the environment is resident.',
              returnType: 'boolean',
              async: true,
            ),
          ),
          'state': (
            callback: native('environment_asset_state'),
            doc: doc(
              'Returns the load state for an environment asset.',
              [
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
            ),
          ),
          'error': (
            callback: native('environment_asset_error'),
            doc: doc(
              'Returns the most recent load failure message.',
              [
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
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Audio',
        summary: 'Spatial audio emitters, listeners, transport, and buses.',
        functions: {
          'source': (
            callback: native('audio_set_source'),
            doc: doc('Creates or replaces an entity audio source.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('options', 'AudioSourceOptions', 'Source settings.'),
            ]),
          ),
          'listener': (
            callback: native('audio_set_listener'),
            doc: doc('Makes an entity the spatial listener.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'play': (
            callback: native('audio_play'),
            doc: doc('Starts or resumes an entity audio source.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'pause': (
            callback: native('audio_pause'),
            doc: doc('Pauses an entity audio source.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'stop': (
            callback: native('audio_stop'),
            doc: doc('Stops and rewinds an entity audio source.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'bus_volume': (
            callback: native('audio_set_bus_volume'),
            doc: doc('Sets a named mix-bus volume.', [
              DocParam('name', 'string', 'Bus name or master.'),
              DocParam('volume', 'number', 'Linear gain.'),
            ]),
          ),
          'remove': (
            callback: native('audio_remove'),
            doc: doc('Removes audio components from an entity.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Input',
        summary: 'Named gameplay actions decoupled from host input devices.',
        functions: {
          'bind': (
            callback: native('input_bind'),
            doc: doc('Replaces the physical controls bound to an action.', [
              DocParam('action', 'string', 'Gameplay action name.'),
              DocParam('buttons', 'string|string[]', 'Host control names.'),
            ]),
          ),
          'bind_axis': (
            callback: native('input_bind_axis'),
            doc: doc('Binds a host analog axis to a gameplay action.', [
              DocParam('action', 'string', 'Gameplay action name.'),
              DocParam('axis', 'string', 'Host analog-axis name.'),
              DocParam(
                'scale',
                'number',
                'Optional signed sensitivity.',
                optional: true,
              ),
            ]),
          ),
          'unbind': (
            callback: native('input_unbind'),
            doc: doc('Removes an action and all of its bindings.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'boolean'),
          ),
          'unbind_axis': (
            callback: native('input_unbind_axis'),
            doc: doc('Removes one or every analog binding from an action.', [
              DocParam('action', 'string', 'Gameplay action name.'),
              DocParam(
                'axis',
                'string|nil',
                'Axis name; omit to clear every analog binding.',
                optional: true,
              ),
            ], returnType: 'boolean'),
          ),
          'actions': (
            callback: native('input_actions'),
            doc: doc(
              'Returns all registered action names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
          'bindings': (
            callback: native('input_bindings'),
            doc: doc('Returns the controls bound to an action.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'string[]'),
          ),
          'axis_bindings': (
            callback: native('input_axis_bindings'),
            doc: doc('Returns analog control scales bound to an action.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'table<string, number>'),
          ),
          'pressed': (
            callback: native('input_pressed'),
            doc: doc('Tests whether an action is currently active.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'boolean'),
          ),
          'just_pressed': (
            callback: native('input_just_pressed'),
            doc: doc('Tests whether an action became active this frame.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'boolean'),
          ),
          'just_released': (
            callback: native('input_just_released'),
            doc: doc('Tests whether an action became inactive this frame.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'boolean'),
          ),
          'axis': (
            callback: native('input_axis'),
            doc: doc('Combines two digital actions into a signed axis.', [
              DocParam('negative', 'string', 'Negative action name.'),
              DocParam('positive', 'string', 'Positive action name.'),
            ], returnType: 'number'),
          ),
          'value': (
            callback: native('input_value'),
            doc: doc('Returns combined digital and analog action strength.', [
              DocParam('action', 'string', 'Gameplay action name.'),
            ], returnType: 'number'),
          ),
          'axis_value': (
            callback: native('input_axis_value'),
            doc: doc('Returns one raw host analog axis.', [
              DocParam('axis', 'string', 'Host analog-axis name.'),
            ], returnType: 'number'),
          ),
          'axis2d': (
            callback: native('input_axis2d'),
            doc: doc(
              'Combines four digital actions into a normalized vector.',
              [
                DocParam('left', 'string', 'Negative X action.'),
                DocParam('right', 'string', 'Positive X action.'),
                DocParam('down', 'string', 'Negative Y action.'),
                DocParam('up', 'string', 'Positive Y action.'),
              ],
              returnType: 'Vec2',
            ),
          ),
          'button_pressed': (
            callback: native('input_button_pressed'),
            doc: doc('Tests a raw host control without action mapping.', [
              DocParam('button', 'string', 'Host control name.'),
            ], returnType: 'boolean'),
          ),
          'inject_press': (
            callback: native('input_inject_press'),
            doc: doc('Presses a virtual control for touch UI or tests.', [
              DocParam('button', 'string', 'Virtual control name.'),
            ]),
          ),
          'inject_release': (
            callback: native('input_inject_release'),
            doc: doc('Releases a virtual control for touch UI or tests.', [
              DocParam('button', 'string', 'Virtual control name.'),
            ]),
          ),
          'inject_axis': (
            callback: native('input_inject_axis'),
            doc: doc('Sets a virtual analog control for UI or tests.', [
              DocParam('axis', 'string', 'Virtual axis name.'),
              DocParam('value', 'number', 'Value clamped from -1 to 1.'),
            ]),
          ),
          'clear_axis': (
            callback: native('input_clear_axis'),
            doc: doc('Clears a virtual or host analog control.', [
              DocParam('axis', 'string', 'Analog axis name.'),
            ], returnType: 'boolean'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Time',
        summary: 'Scaled and unscaled frame and fixed-step clocks.',
        functions: {
          'delta': (
            callback: native('time_delta'),
            doc: doc(
              'Returns the current scaled frame delta.',
              const [],
              returnType: 'number',
            ),
          ),
          'elapsed': (
            callback: native('time_elapsed'),
            doc: doc(
              'Returns scaled frame time since script load.',
              const [],
              returnType: 'number',
            ),
          ),
          'unscaled_delta': (
            callback: native('time_unscaled_delta'),
            doc: doc(
              'Returns the current host frame delta.',
              const [],
              returnType: 'number',
            ),
          ),
          'unscaled_elapsed': (
            callback: native('time_unscaled_elapsed'),
            doc: doc(
              'Returns host time since script load.',
              const [],
              returnType: 'number',
            ),
          ),
          'frame': (
            callback: native('time_frame'),
            doc: doc(
              'Returns the frame counter.',
              const [],
              returnType: 'integer',
            ),
          ),
          'fixed_delta': (
            callback: native('time_fixed_delta'),
            doc: doc(
              'Returns the current scaled fixed delta.',
              const [],
              returnType: 'number',
            ),
          ),
          'fixed_elapsed': (
            callback: native('time_fixed_elapsed'),
            doc: doc(
              'Returns accumulated scaled fixed time.',
              const [],
              returnType: 'number',
            ),
          ),
          'fixed_tick': (
            callback: native('time_fixed_tick'),
            doc: doc(
              'Returns the fixed-tick counter.',
              const [],
              returnType: 'integer',
            ),
          ),
          'scale': (
            callback: native('time_scale'),
            doc: doc(
              'Returns the relative simulation speed.',
              const [],
              returnType: 'number',
            ),
          ),
          'set_scale': (
            callback: native('time_set_scale'),
            doc: doc('Sets a finite non-negative simulation speed.', [
              DocParam('scale', 'number', 'Relative speed.'),
            ]),
          ),
          'pause': (
            callback: native('time_pause'),
            doc: doc('Pauses scaled Lua clocks and timers.', const []),
          ),
          'resume': (
            callback: native('time_resume'),
            doc: doc('Resumes scaled Lua clocks and timers.', const []),
          ),
          'is_paused': (
            callback: native('time_is_paused'),
            doc: doc(
              'Tests whether scaled time is paused.',
              const [],
              returnType: 'boolean',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Timer',
        summary: 'Named deterministic frame or fixed-clock timers.',
        functions: {
          'start': (
            callback: native('timer_start'),
            doc: doc('Starts or replaces a named timer.', [
              DocParam('name', 'string', 'Timer name.'),
              DocParam('duration', 'number', 'Positive duration in seconds.'),
              DocParam(
                'options',
                'TimerOptions|nil',
                'Timer behavior.',
                optional: true,
              ),
            ], returnType: 'string'),
          ),
          'cancel': (
            callback: native('timer_cancel'),
            doc: doc('Cancels a named timer.', [
              DocParam('name', 'string', 'Timer name.'),
            ]),
          ),
          'has': (
            callback: native('timer_has'),
            doc: doc('Tests whether a timer exists.', [
              DocParam('name', 'string', 'Timer name.'),
            ], returnType: 'boolean'),
          ),
          'remaining': (
            callback: native('timer_remaining'),
            doc: doc('Returns remaining seconds, or nil.', [
              DocParam('name', 'string', 'Timer name.'),
            ], returnType: 'number|nil'),
          ),
          'pause': (
            callback: native('timer_pause'),
            doc: doc('Pauses one timer.', [
              DocParam('name', 'string', 'Timer name.'),
            ]),
          ),
          'resume': (
            callback: native('timer_resume'),
            doc: doc('Resumes one timer.', [
              DocParam('name', 'string', 'Timer name.'),
            ]),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Random',
        summary: 'Named deterministic random streams safe for rollback.',
        functions: {
          'integer': (
            callback: native('random_integer'),
            doc: doc(
              'Returns an integer in the range zero (inclusive) to max (exclusive).',
              [
                DocParam('stream', 'string', 'Independent stream name.'),
                DocParam('max', 'integer', 'Exclusive positive upper bound.'),
              ],
              returnType: 'integer',
            ),
          ),
          'number': (
            callback: native('random_number'),
            doc: doc(
              'Returns a number in the range zero (inclusive) to one (exclusive).',
              [DocParam('stream', 'string', 'Independent stream name.')],
              returnType: 'number',
            ),
          ),
          'boolean': (
            callback: native('random_boolean'),
            doc: doc('Returns a deterministic boolean from a named stream.', [
              DocParam('stream', 'string', 'Independent stream name.'),
            ], returnType: 'boolean'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Event',
        summary: 'Buffered game events with independent serializable cursors.',
        functions: {
          'send': (
            callback: native('script_event_send'),
            doc: doc('Sends a named event through the shared engine bus.', [
              DocParam('name', 'string', 'Event name.'),
              DocParam('payload', 'any', 'Event payload.', optional: true),
              DocParam(
                'source',
                'integer|nil',
                'Source entity.',
                optional: true,
              ),
            ]),
          ),
          'send_to': (
            callback: native('script_event_send_to'),
            doc: doc('Sends a named event addressed to one entity.', [
              DocParam('name', 'string', 'Event name.'),
              DocParam('target', 'integer', 'Target entity.'),
              DocParam('payload', 'any', 'Event payload.', optional: true),
              DocParam(
                'source',
                'integer|nil',
                'Optional source entity.',
                optional: true,
              ),
            ]),
          ),
          'read': (
            callback: native('script_event_read'),
            doc: doc('Reads unseen events of one name after a cursor.', [
              DocParam('name', 'string', 'Event name.'),
              DocParam(
                'cursor',
                'integer|nil',
                'Previous sequence.',
                optional: true,
              ),
              DocParam(
                'target',
                'integer|nil',
                'Optional entity routing filter.',
                optional: true,
              ),
              DocParam(
                'include_broadcast',
                'boolean|nil',
                'Include untargeted events with a target filter.',
                optional: true,
              ),
            ], returnType: 'EventReadResult'),
          ),
          'read_all': (
            callback: native('script_event_read_all'),
            doc: doc('Reads multiple named event streams in send order.', [
              DocParam('names', 'string|string[]', 'Event names.'),
              DocParam(
                'cursors',
                '{[string]:integer}|nil',
                'Per-name cursors.',
                optional: true,
              ),
              DocParam(
                'target',
                'integer|nil',
                'Optional entity routing filter.',
                optional: true,
              ),
              DocParam(
                'include_broadcast',
                'boolean|nil',
                'Include untargeted events with a target filter.',
                optional: true,
              ),
            ], returnType: 'EventReadAllResult'),
          ),
          'schema': (
            callback: native('native_event_schema'),
            doc: doc('Returns reflected metadata for a native event.', [
              DocParam('name', 'string', 'Registered event name.'),
            ], returnType: 'ReflectedComponentSchema|nil'),
          ),
          'registered': (
            callback: native('native_event_names'),
            doc: doc(
              'Returns registered native event names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
        },
      ),
    );
    final bootstrapOnly = <String, NodeLuaCallback>{};
    NodeLuaCallback placeholder(String name) => bootstrapOnly.putIfAbsent(
      name,
      () =>
          (arguments) => null,
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Condition',
        summary: 'Composable and stateful system run conditions.',
        functions: {
          'all': (
            callback: placeholder('Condition.all'),
            doc: doc('Combines conditions with short-circuiting AND.', [
              DocParam(
                'conditions',
                'RunCondition[]',
                'Conditions to combine.',
              ),
            ], returnType: 'RunCondition'),
          ),
          'any': (
            callback: placeholder('Condition.any'),
            doc: doc('Combines conditions with short-circuiting OR.', [
              DocParam(
                'conditions',
                'RunCondition[]',
                'Conditions to combine.',
              ),
            ], returnType: 'RunCondition'),
          ),
          'negate': (
            callback: placeholder('Condition.negate'),
            doc: doc('Inverts one condition.', [
              DocParam('condition', 'RunCondition', 'Condition to invert.'),
            ], returnType: 'RunCondition'),
          ),
          'once': (
            callback: placeholder('Condition.once'),
            doc: doc(
              'Creates a condition that passes only its first evaluation.',
              const [],
              returnType: 'RunCondition',
            ),
          ),
          'every': (
            callback: placeholder('Condition.every'),
            doc: doc('Passes every N evaluations, starting at an offset.', [
              DocParam('interval', 'integer', 'Positive evaluation interval.'),
              DocParam(
                'offset',
                'integer?',
                'Zero-based passing offset; defaults to zero.',
              ),
            ], returnType: 'RunCondition'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'State',
        summary: 'Deferred script-local application state machines.',
        functions: {
          'define': (
            callback: placeholder('State.define'),
            doc: doc('Defines a named state machine and its initial value.', [
              DocParam('name', 'string', 'State-machine name.'),
              DocParam('initial', 'StateValue', 'Initial state.'),
            ]),
          ),
          'has': (
            callback: placeholder('State.has'),
            doc: doc('Tests whether a state machine is defined.', [
              DocParam('name', 'string', 'State-machine name.'),
            ], returnType: 'boolean'),
          ),
          'get': (
            callback: placeholder('State.get'),
            doc: doc('Returns the current state.', [
              DocParam('name', 'string', 'State-machine name.'),
            ], returnType: 'StateValue'),
          ),
          'next': (
            callback: placeholder('State.next'),
            doc: doc('Returns the pending state, or nil.', [
              DocParam('name', 'string', 'State-machine name.'),
            ], returnType: 'StateValue|nil'),
          ),
          'set': (
            callback: placeholder('State.set'),
            doc: doc('Queues a state transition for the schedule boundary.', [
              DocParam('name', 'string', 'State-machine name.'),
              DocParam('value', 'StateValue', 'Next state.'),
            ]),
          ),
          'scope': (
            callback: placeholder('State.scope'),
            doc: doc(
              'Marks an entity for recursive despawn when a state value exits.',
              [
                DocParam('entity', 'integer', 'Entity identifier.'),
                DocParam('name', 'string', 'State-machine name.'),
                DocParam('value', 'StateValue', 'Owning state value.'),
              ],
              returnType: 'integer',
            ),
          ),
          'spawn': (
            callback: placeholder('State.spawn'),
            doc: doc('Spawns a component bundle owned by one state value.', [
              DocParam('name', 'string', 'State-machine name.'),
              DocParam('value', 'StateValue', 'Owning state value.'),
              DocParam('components', 'ComponentBundle', 'Spawn bundle.'),
            ], returnType: 'integer'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Observer',
        summary: 'Change-filtered reactions to component lifecycles.',
        functions: {
          'add': (
            callback: placeholder('Observer.add'),
            doc: doc('Registers a component lifecycle observer system.', [
              DocParam('name', 'string', 'Unique system name.'),
              DocParam('component', 'string', 'Component name.'),
              DocParam('lifecycle', 'ComponentLifecycle', 'Lifecycle filter.'),
              DocParam('schedule', 'SystemSchedule', 'Execution schedule.'),
              DocParam('handler', 'SystemHandler', 'Observer callback.'),
            ]),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Component',
        summary: 'Schemas and values for Lua-defined ECS components.',
        functions: {
          'define': (
            callback: placeholder('Component.define'),
            doc: doc(
              'Defines defaults and optional reflected field metadata.',
              [
                DocParam('name', 'string', 'Component name.'),
                DocParam(
                  'defaults',
                  'table|nil',
                  'Default fields.',
                  optional: true,
                ),
                DocParam(
                  'schema',
                  'ComponentSchemaOptions|nil',
                  'Editor and validation metadata.',
                  optional: true,
                ),
              ],
            ),
          ),
          'has': (
            callback: placeholder('Component.has'),
            doc: doc('Tests whether a component schema is defined.', [
              DocParam('name', 'string', 'Component name.'),
            ], returnType: 'boolean'),
          ),
          'new': (
            callback: placeholder('Component.new'),
            doc: doc('Creates component data merged with schema defaults.', [
              DocParam('name', 'string', 'Component name.'),
              DocParam(
                'values',
                'table|nil',
                'Field overrides.',
                optional: true,
              ),
            ], returnType: 'table'),
          ),
          'schema': (
            callback: placeholder('Component.schema'),
            doc: doc('Returns a copy of reflected component metadata.', [
              DocParam('name', 'string', 'Component name.'),
            ], returnType: 'ReflectedComponentSchema|nil'),
          ),
          'names': (
            callback: placeholder('Component.names'),
            doc: doc(
              'Returns defined component schema names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
          'validate': (
            callback: placeholder('Component.validate'),
            doc: doc(
              'Validates component data without adding it to an entity.',
              [
                DocParam('name', 'string', 'Component name.'),
                DocParam('values', 'table|nil', 'Candidate component fields.'),
              ],
              returns: 'Validity followed by an optional error.',
              returnType: 'boolean, string|nil',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Resource',
        summary: 'Named resources shared by every Lua VM in an ECS world.',
        functions: {
          'insert': (
            callback: native('resource_insert'),
            doc: doc('Inserts or replaces a named resource.', [
              DocParam('name', 'string', 'Resource name.'),
              DocParam('value', 'any', 'Resource value.'),
            ]),
          ),
          'has': (
            callback: native('resource_has'),
            doc: doc('Tests whether a named resource exists.', [
              DocParam('name', 'string', 'Resource name.'),
            ], returnType: 'boolean'),
          ),
          'get': (
            callback: native('resource_get'),
            doc: doc('Returns a world-shared named resource.', [
              DocParam('name', 'string', 'Resource name.'),
            ], returnType: 'any'),
          ),
          'remove': (
            callback: native('resource_remove'),
            doc: doc('Removes and returns a named resource.', [
              DocParam('name', 'string', 'Resource name.'),
            ], returnType: 'any'),
          ),
          'init': (
            callback: native('resource_init'),
            doc: doc(
              'Initializes an absent resource and returns its current value.',
              [
                DocParam('name', 'string', 'Resource name.'),
                DocParam('default', 'any', 'Value used only when absent.'),
              ],
              returnType: 'any',
            ),
          ),
          'names': (
            callback: native('resource_names'),
            doc: doc(
              'Returns world-shared resource names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
          'schema': (
            callback: native('native_resource_schema'),
            doc: doc('Returns reflected metadata for a native resource.', [
              DocParam('name', 'string', 'Registered resource name.'),
            ], returnType: 'ReflectedComponentSchema|nil'),
          ),
          'registered': (
            callback: native('native_resource_names'),
            doc: doc(
              'Returns registered native resource names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
          'changes': (
            callback: native('resource_changes'),
            doc: doc(
              'Reads one named resource lifecycle without consuming other readers.',
              [
                DocParam('name', 'string', 'Resource name.'),
                DocParam(
                  'cursor',
                  'ResourceChangeCursor|nil',
                  'Previous cursor, or nil for the full history.',
                  optional: true,
                ),
              ],
              returnType: 'ResourceChangeResult',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Reflect',
        summary: 'Unified metadata for native ECS components, resources, and events.',
        functions: {
          'catalog': (
            callback: native('reflection_catalog'),
            doc: doc(
              'Returns every registered reflected native type.',
              const [],
              returnType: 'ReflectedTypeInfo[]',
            ),
          ),
          'names': (
            callback: native('reflection_names'),
            doc: doc(
              'Returns reflected names, optionally limited to one kind.',
              [
                DocParam(
                  'kind',
                  "'component'|'resource'|'event'|nil",
                  'Optional reflected type kind.',
                  optional: true,
                ),
              ],
              returnType: 'string[]',
            ),
          ),
          'schema': (
            callback: native('reflection_schema'),
            doc: doc('Returns a reflected schema by kind and name.', [
              DocParam(
                'kind',
                "'component'|'resource'|'event'",
                'Reflected type kind.',
              ),
              DocParam('name', 'string', 'Registered type name.'),
            ], returnType: 'ReflectedComponentSchema|nil'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Json',
        summary: 'Portable JSON encoding for data-driven game content.',
        functions: {
          'encode': (
            callback: native('json_encode'),
            doc: doc('Encodes a portable Lua value as JSON.', [
              DocParam('value', 'any', 'JSON-compatible value.'),
            ], returnType: 'string'),
          ),
          'decode': (
            callback: native('json_decode'),
            doc: doc('Decodes JSON into portable Lua tables and scalars.', [
              DocParam('source', 'string', 'JSON source text.'),
            ], returnType: 'any'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Module',
        summary:
            'Engine-managed source modules loaded by standard Lua require.',
        functions: {
          'available': (
            callback: native('module_available'),
            doc: doc(
              'Returns registered module names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
          'path': (
            callback: native('module_path'),
            doc: doc('Returns the virtual source path for a module.', [
              DocParam('name', 'string', 'Dotted module name.'),
            ], returnType: 'string|nil'),
          ),
          'is_loaded': (
            callback: placeholder('Module.is_loaded'),
            doc: doc('Tests whether require has cached a module.', [
              DocParam('name', 'string', 'Dotted module name.'),
            ], returnType: 'boolean'),
          ),
          'unload': (
            callback: placeholder('Module.unload'),
            doc: doc('Evicts a module from require cache for the next load.', [
              DocParam('name', 'string', 'Dotted module name.'),
            ], returnType: 'boolean'),
          ),
          'reload': (
            callback: placeholder('Module.reload'),
            doc: doc(
              'Reloads a module and patches an existing returned table in place.',
              [DocParam('name', 'string', 'Dotted module name.')],
              returns: 'The refreshed module value.',
              returnType: 'any',
            ),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'SceneArchive',
        summary: 'Portable save states, editor copies, and scene restoration.',
        functions: {
          'load': (
            callback: native('scene_archive_load'),
            doc: doc(
              'Starts loading a reusable JSON scene archive asset.',
              [DocParam('path', 'string', 'Scene asset path.')],
              returns: 'Stable scene archive handle.',
              returnType: 'integer',
            ),
          ),
          'state': (
            callback: native('scene_archive_asset_state'),
            doc: doc('Returns the asynchronous scene asset state.', [
              DocParam('handle', 'integer', 'Scene archive handle.'),
            ], returnType: 'AssetLoadState'),
          ),
          'data': (
            callback: native('scene_archive_asset_data'),
            doc: doc('Waits for and returns immutable-template scene data.', [
              DocParam('handle', 'integer', 'Scene archive handle.'),
            ], returnType: 'SceneArchiveData'),
          ),
          'instantiate': (
            callback: native('scene_archive_instantiate'),
            doc: doc(
              'Waits for a scene asset and restores a new ECS instance.',
              [
                DocParam('handle', 'integer', 'Scene archive handle.'),
                DocParam(
                  'options',
                  'SceneArchiveRestoreOptions|nil',
                  'Path remapping options.',
                  optional: true,
                ),
              ],
              returns: 'Created entities in archive-local id order.',
              returnType: 'SceneArchiveInstance',
            ),
          ),
          'instance': (
            callback: native('scene_archive_instance'),
            doc: doc('Returns a live tracked scene instance.', [
              DocParam('instance', 'integer', 'Scene instance identifier.'),
            ], returnType: 'SceneArchiveInstance|nil'),
          ),
          'despawn': (
            callback: native('scene_archive_despawn'),
            doc: doc('Despawns only the entities owned by a scene instance.', [
              DocParam('instance', 'integer', 'Scene instance identifier.'),
            ], returnType: 'boolean'),
          ),
          'capture': (
            callback: native('scene_archive_capture'),
            doc: doc('Captures portable data for selected or all entities.', [
              DocParam(
                'entities',
                'integer[]|nil',
                'Entity ids; nil captures the whole world.',
                optional: true,
              ),
            ], returnType: 'SceneArchiveData'),
          ),
          'restore': (
            callback: native('scene_archive_restore'),
            doc: doc(
              'Restores a portable scene archive into the current world.',
              [
                DocParam('archive', 'SceneArchiveData', 'Captured scene data.'),
                DocParam(
                  'options',
                  'SceneArchiveRestoreOptions|nil',
                  'Path remapping options.',
                  optional: true,
                ),
              ],
              returnType: 'integer[]',
            ),
          ),
          'clone': (
            callback: native('scene_archive_clone'),
            doc: doc('Clones selected entities below a new path prefix.', [
              DocParam('entities', 'integer[]', 'Entities to clone.'),
              DocParam('path_prefix', 'string', 'Destination scene path.'),
            ], returnType: 'integer[]'),
          ),
          'encode': (
            callback: native('scene_archive_encode'),
            doc: doc('Encodes an archive as portable JSON.', [
              DocParam('archive', 'SceneArchiveData', 'Captured scene data.'),
            ], returnType: 'string'),
          ),
          'decode': (
            callback: native('scene_archive_decode'),
            doc: doc('Decodes a JSON scene archive table.', [
              DocParam('source', 'string', 'JSON archive source.'),
            ], returnType: 'SceneArchiveData'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'SaveGame',
        summary: 'Versioned incremental save slots owned by the ECS engine.',
        functions: {
          'save': (
            callback: native('save_game_save'),
            doc: doc('Captures the world into a named incremental slot.', [
              DocParam('slot', 'string', 'Save slot name.'),
              DocParam(
                'entities',
                'integer[]|nil',
                'Optional entity selection.',
                optional: true,
              ),
            ], returnType: 'SaveGameSlotInfo'),
          ),
          'restore': (
            callback: native('save_game_restore'),
            doc: doc('Restores a named slot into the current world.', [
              DocParam('slot', 'string', 'Save slot name.'),
              DocParam(
                'options',
                'SceneArchiveRestoreOptions|nil',
                'Optional path remapping.',
                optional: true,
              ),
            ], returnType: 'integer[]'),
          ),
          'data': (
            callback: native('save_game_data'),
            doc: doc('Materializes the current archive for a slot.', [
              DocParam('slot', 'string', 'Save slot name.'),
            ], returnType: 'SceneArchiveData'),
          ),
          'slots': (
            callback: native('save_game_slots'),
            doc: doc(
              'Lists save slots and incremental storage diagnostics.',
              const [],
              returnType: 'SaveGameSlotInfo[]',
            ),
          ),
          'remove': (
            callback: native('save_game_remove'),
            doc: doc('Deletes a named save slot.', [
              DocParam('slot', 'string', 'Save slot name.'),
            ], returnType: 'boolean'),
          ),
          'export': (
            callback: native('save_game_export'),
            doc: doc('Exports a portable checkpoint-and-delta slot.', [
              DocParam('slot', 'string', 'Save slot name.'),
            ], returnType: 'table'),
          ),
          'import': (
            callback: native('save_game_import'),
            doc: doc('Imports and validates a portable save slot.', [
              DocParam('slot', 'string', 'Destination slot name.'),
              DocParam('data', 'table', 'Exported slot data.'),
            ], returnType: 'SaveGameSlotInfo'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Commands',
        summary: 'Structural ECS operations available to Lua systems.',
        functions: {
          'set_error_handler': (
            callback: placeholder('Commands.set_error_handler'),
            doc: doc(
              'Sets or clears the world fallback for deferred command failures.',
              [
                DocParam(
                  'handler',
                  '"continue"|nil',
                  'Continue policy, or nil to restore fail-fast behavior.',
                  optional: true,
                ),
              ],
            ),
          ),
          'apply_deferred': (
            callback: placeholder('Commands.apply_deferred'),
            doc: doc(
              'Immediately applies all queued structural commands.',
              const [],
            ),
          ),
          'apply_transactional': (
            callback: placeholder('Commands.apply_transactional'),
            doc: doc(
              'Atomically applies all queued structural commands and rolls the group back if any command or observer fails.',
              const [],
            ),
          ),
          'spawn': (
            callback: placeholder('Commands.spawn'),
            doc: doc(
              'Reserves an entity and queues materialization of its component bundle.',
              [
                DocParam(
                  'components',
                  'table|nil',
                  'Component names mapped to field values.',
                  optional: true,
                ),
              ],
              returns: 'Reserved entity identifier.',
              returnType: 'integer',
            ),
          ),
          'spawn_batch': (
            callback: placeholder('Commands.spawn_batch'),
            doc: doc(
              'Reserves many entities and queues one batch materialization.',
              [
                DocParam(
                  'bundles',
                  'ComponentBundle[]',
                  'Component bundles in deterministic spawn order.',
                ),
              ],
              returns: 'Reserved entity identifiers in matching order.',
              returnType: 'integer[]',
            ),
          ),
          'add_batch': (
            callback: placeholder('Commands.add_batch'),
            doc: doc(
              'Queues component bundles for many live entities as one command.',
              [
                DocParam(
                  'patches',
                  'ComponentBatchPatch[]',
                  'Entity patches in deterministic order.',
                ),
              ],
              returns: 'Updated entity identifiers in matching order.',
              returnType: 'integer[]',
            ),
          ),
          'remove_batch': (
            callback: placeholder('Commands.remove_batch'),
            doc: doc(
              'Queues named component-removal bundles as one command.',
              [
                DocParam(
                  'removals',
                  'ComponentBatchRemoval[]',
                  'Entity removals in deterministic order.',
                ),
              ],
              returns: 'Updated entity identifiers in matching order.',
              returnType: 'integer[]',
            ),
          ),
          'despawn': (
            callback: placeholder('Commands.despawn'),
            doc: doc('Queues an entity and its components for destruction.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
            ]),
          ),
          'despawn_batch': (
            callback: placeholder('Commands.despawn_batch'),
            doc: doc('Queues many entities for destruction as one command.', [
              DocParam('entities', 'integer[]', 'Entity identifiers.'),
            ]),
          ),
          'despawn_recursive': (
            callback: placeholder('Commands.despawn_recursive'),
            doc: doc('Queues an entity hierarchy for recursive destruction.', [
              DocParam('entity', 'integer', 'Root entity identifier.'),
            ]),
          ),
          'despawn_recursive_batch': (
            callback: placeholder('Commands.despawn_recursive_batch'),
            doc: doc(
              'Queues several hierarchies for child-first destruction as one command.',
              [DocParam('roots', 'integer[]', 'Root entity identifiers.')],
            ),
          ),
          'add': (
            callback: placeholder('Commands.add'),
            doc: doc(
              'Queues a reflected ECS component add or replacement.',
              [
                DocParam('entity', 'integer', 'Entity identifier.'),
                DocParam('component', 'string', 'Component name.'),
                DocParam(
                  'values',
                  'table|nil',
                  'Field overrides.',
                  optional: true,
                ),
              ],
              returns: 'Target entity identifier.',
              returnType: 'integer',
            ),
          ),
          'remove': (
            callback: placeholder('Commands.remove'),
            doc: doc('Queues removal of a reflected ECS component.', [
              DocParam('entity', 'integer', 'Entity identifier.'),
              DocParam('component', 'string', 'Component name.'),
            ]),
          ),
        },
      ),
    );
    for (final namespace in const ['System', 'App']) {
      _lua.register(
        NodeEngineFacadeLibrary(
          namespace: namespace,
          summary: namespace == 'App'
              ? 'Application schedules and ECS system registration.'
              : 'Named scheduled Lua ECS systems.',
          functions: {
            namespace == 'App' ? 'add_system' : 'add': (
              callback: placeholder('$namespace.add_system'),
              doc: doc('Registers a function in an engine schedule.', [
                DocParam('name', 'string', 'Unique system name.'),
                DocParam('schedule', 'SystemSchedule', 'Execution schedule.'),
                DocParam(
                  'query',
                  'QueryFilter|SystemOptions|SystemHandler',
                  'Query/options table, or the handler when unfiltered.',
                ),
                DocParam(
                  'handler',
                  'SystemHandler|nil',
                  'Filtered-system handler.',
                  optional: true,
                ),
              ]),
            ),
            'configure_set': (
              callback: placeholder('$namespace.configure_set'),
              doc: doc(
                'Configures ordering and a shared run condition for a system set.',
                [
                  DocParam('name', 'string', 'System-set name.'),
                  DocParam('schedule', 'SystemSchedule', 'Execution schedule.'),
                  DocParam('options', 'SystemSetOptions', 'Set configuration.'),
                ],
              ),
            ),
            if (namespace == 'App')
              'add_plugin': (
                callback: placeholder('App.add_plugin'),
                doc: doc(
                  'Installs an idempotent Lua composition plugin.',
                  [
                    DocParam('name', 'string', 'Stable plugin identity.'),
                    DocParam(
                      'plugin',
                      'fun()|LuaPlugin',
                      'Builder or full lifecycle definition.',
                    ),
                  ],
                  returns: 'True when installed; false when already present.',
                  returnType: 'boolean',
                ),
              ),
            if (namespace == 'App')
              'load_plugin': (
                callback: placeholder('App.load_plugin'),
                doc: doc(
                  'Loads a plugin at runtime and immediately runs its finish hook.',
                  [
                    DocParam('name', 'string', 'Stable plugin identity.'),
                    DocParam(
                      'plugin',
                      'fun()|LuaPlugin',
                      'Builder or full lifecycle definition.',
                    ),
                  ],
                  returnType: 'boolean',
                ),
              ),
            if (namespace == 'App')
              'unload_plugin': (
                callback: placeholder('App.unload_plugin'),
                doc: doc(
                  'Cleans up a plugin and removes its owned systems, sets, schedules, components, and modules.',
                  [
                    DocParam('name', 'string', 'Installed plugin identity.'),
                    DocParam(
                      'cascade',
                      'boolean|nil',
                      'Also unload dependent plugins.',
                      optional: true,
                    ),
                  ],
                  returnType: 'string[]',
                ),
              ),
            if (namespace == 'App')
              'reload_plugin': (
                callback: placeholder('App.reload_plugin'),
                doc: doc('Unloads and replaces an installed plugin.', [
                  DocParam('name', 'string', 'Stable plugin identity.'),
                  DocParam('plugin', 'fun()|LuaPlugin', 'Replacement plugin.'),
                  DocParam(
                    'cascade',
                    'boolean|nil',
                    'Also unload dependent plugins.',
                    optional: true,
                  ),
                ], returnType: 'boolean'),
              ),
            if (namespace == 'App')
              'has_plugin': (
                callback: placeholder('App.has_plugin'),
                doc: doc('Tests whether a Lua plugin is installed.', [
                  DocParam('name', 'string', 'Stable plugin identity.'),
                ], returnType: 'boolean'),
              ),
            if (namespace == 'App')
              'plugins': (
                callback: placeholder('App.plugins'),
                doc: doc(
                  'Returns installed Lua plugins in completion order.',
                  const [],
                  returnType: 'string[]',
                ),
              ),
            if (namespace == 'App')
              'add_plugin_group': (
                callback: placeholder('App.add_plugin_group'),
                doc: doc(
                  'Installs enabled members of a configured Lua plugin group.',
                  [
                    DocParam(
                      'group',
                      'LuaPluginGroup',
                      'Configured immutable plugin group.',
                    ),
                  ],
                  returns: 'True when installed; false when already present.',
                  returnType: 'boolean',
                ),
              ),
            if (namespace == 'App')
              'add_apply_deferred': (
                callback: placeholder('App.add_apply_deferred'),
                doc: doc(
                  'Registers an exclusive deferred-command synchronization point.',
                  [
                    DocParam('name', 'string', 'Unique synchronization name.'),
                    DocParam(
                      'schedule',
                      'SystemSchedule',
                      'Execution schedule.',
                    ),
                    DocParam(
                      'options',
                      'SystemOptions|nil',
                      'Ordering, sets, and conditions.',
                      optional: true,
                    ),
                  ],
                ),
              ),
            if (namespace == 'App')
              'set_error_handler': (
                callback: placeholder('App.set_error_handler'),
                doc: doc(
                  'Sets or clears the fallback handler for Lua systems without an on_error override.',
                  [
                    DocParam(
                      'handler',
                      '"continue"|SystemErrorHandler|nil',
                      'Fallback handler, or nil to restore fail-fast behavior.',
                      optional: true,
                    ),
                  ],
                ),
              ),
            if (namespace == 'App')
              'add_schedule': (
                callback: placeholder('App.add_schedule'),
                doc: doc('Registers an explicitly-run custom schedule.', [
                  DocParam('name', 'string', 'Unique schedule name.'),
                ]),
              ),
            if (namespace == 'App')
              'run_schedule': (
                callback: placeholder('App.run_schedule'),
                doc: doc('Runs a registered schedule immediately.', [
                  DocParam('name', 'SystemSchedule', 'Registered schedule.'),
                  DocParam('entity', 'integer', 'Host entity context.'),
                  DocParam('delta', 'number', 'Schedule delta in seconds.'),
                ]),
              ),
            if (namespace == 'App')
              'schedules': (
                callback: placeholder('App.schedules'),
                doc: doc(
                  'Returns every registered Lua schedule in stable order.',
                  const [],
                  returnType: 'string[]',
                ),
              ),
            if (namespace == 'App')
              'schedule_plan': (
                callback: placeholder('App.schedule_plan'),
                doc: doc(
                  'Returns deterministic conflict-free system batches.',
                  [DocParam('name', 'SystemSchedule', 'Registered schedule.')],
                  returns: 'Parallel-ready batches of system names.',
                  returnType: 'string[][]',
                ),
              ),
            if (namespace == 'App')
              'schedule_diagnostics': (
                callback: placeholder('App.schedule_diagnostics'),
                doc: doc(
                  'Returns retained schedule and per-system execution measurements.',
                  [DocParam('name', 'SystemSchedule', 'Registered schedule.')],
                  returns:
                      'Run, skip, failure, and microsecond timing counters.',
                  returnType: 'ScheduleDiagnostic',
                ),
              ),
            if (namespace == 'App')
              'clear_schedule_diagnostics': (
                callback: placeholder('App.clear_schedule_diagnostics'),
                doc: doc('Clears retained execution measurements.', [
                  DocParam(
                    'name',
                    'SystemSchedule|nil',
                    'One schedule, or nil for every schedule.',
                    optional: true,
                  ),
                ]),
              ),
            if (namespace == 'App')
              'request_exit': (
                callback: placeholder('App.request_exit'),
                doc: doc(
                  'Requests that the embedding host end the current game.',
                  [
                    DocParam(
                      'code',
                      'integer|nil',
                      'Process-style result code; zero means success.',
                      optional: true,
                    ),
                    DocParam(
                      'reason',
                      'string|nil',
                      'Optional host-facing explanation.',
                      optional: true,
                    ),
                  ],
                  returns: 'True only when this is the first pending request.',
                  returnType: 'boolean',
                ),
              ),
            if (namespace == 'App')
              'exit_requested': (
                callback: placeholder('App.exit_requested'),
                doc: doc(
                  'Tests whether the host has a pending exit request.',
                  const [],
                  returnType: 'boolean',
                ),
              ),
            if (namespace == 'App')
              'exit_info': (
                callback: placeholder('App.exit_info'),
                doc: doc(
                  'Returns the pending host exit request.',
                  const [],
                  returnType: '{code:integer,reason:string|nil}|nil',
                ),
              ),
          },
        ),
      );
    }
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'PluginGroup',
        summary: 'Immutable configurable bundles of Lua composition plugins.',
        functions: {
          'new': (
            callback: placeholder('PluginGroup.new'),
            doc: doc('Creates a validated plugin group.', [
              DocParam('name', 'string', 'Stable group identity.'),
              DocParam('members', 'LuaPlugin[]', 'Ordered plugin definitions.'),
            ], returnType: 'LuaPluginGroup'),
          ),
          for (final operation in const ['disable', 'enable'])
            operation: (
              callback: placeholder('PluginGroup.$operation'),
              doc: doc(
                '${operation == 'disable' ? 'Disables' : 'Enables'} one member in a copied group.',
                [
                  DocParam('group', 'LuaPluginGroup', 'Source group.'),
                  DocParam('name', 'string', 'Existing member identity.'),
                ],
                returnType: 'LuaPluginGroup',
              ),
            ),
          'set': (
            callback: placeholder('PluginGroup.set'),
            doc: doc('Replaces a member while preserving position and state.', [
              DocParam('group', 'LuaPluginGroup', 'Source group.'),
              DocParam(
                'plugin',
                'LuaPlugin',
                'Replacement with matching name.',
              ),
            ], returnType: 'LuaPluginGroup'),
          ),
          'add': (
            callback: placeholder('PluginGroup.add'),
            doc: doc('Appends a uniquely named member.', [
              DocParam('group', 'LuaPluginGroup', 'Source group.'),
              DocParam('plugin', 'LuaPlugin', 'New member.'),
            ], returnType: 'LuaPluginGroup'),
          ),
          for (final operation in const ['add_before', 'add_after'])
            operation: (
              callback: placeholder('PluginGroup.$operation'),
              doc: doc(
                'Inserts a uniquely named member ${operation == 'add_before' ? 'before' : 'after'} a target.',
                [
                  DocParam('group', 'LuaPluginGroup', 'Source group.'),
                  DocParam('target', 'string', 'Existing member identity.'),
                  DocParam('plugin', 'LuaPlugin', 'New member.'),
                ],
                returnType: 'LuaPluginGroup',
              ),
            ),
          'members': (
            callback: placeholder('PluginGroup.members'),
            doc: doc('Returns ordered member identities and enabled states.', [
              DocParam('group', 'LuaPluginGroup', 'Configured group.'),
            ], returnType: 'LuaPluginMemberState[]'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Relation',
        summary: 'Directed many-to-many entity relationships with payloads.',
        functions: {
          'set': (
            callback: native('relation_set'),
            doc: doc('Creates or replaces a directed relation edge.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Live source entity.'),
              DocParam('target', 'integer', 'Live target entity.'),
              DocParam('value', 'any', 'Edge payload.'),
            ], returnType: 'any'),
          ),
          'remove': (
            callback: native('relation_remove'),
            doc: doc('Removes a directed relation edge.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Source entity.'),
              DocParam('target', 'integer', 'Target entity.'),
            ], returnType: 'any'),
          ),
          'has': (
            callback: native('relation_has'),
            doc: doc('Tests whether a directed edge exists.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Source entity.'),
              DocParam('target', 'integer', 'Target entity.'),
            ], returnType: 'boolean'),
          ),
          'get': (
            callback: native('relation_get'),
            doc: doc('Reads an edge payload, or nil when absent.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Source entity.'),
              DocParam('target', 'integer', 'Target entity.'),
            ], returnType: 'any'),
          ),
          'targets': (
            callback: native('relation_targets'),
            doc: doc('Returns stable outgoing targets.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Source entity.'),
            ], returnType: 'integer[]'),
          ),
          'sources': (
            callback: native('relation_sources'),
            doc: doc('Returns stable incoming sources.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('target', 'integer', 'Target entity.'),
            ], returnType: 'integer[]'),
          ),
          'edges': (
            callback: native('relation_edges'),
            doc: doc('Returns stable source, target, and value edge records.', [
              DocParam('name', 'string', 'Relation type name.'),
            ], returnType: 'RelationEdge[]'),
          ),
          'reachable': (
            callback: native('relation_reachable'),
            doc: doc('Traverses outgoing edges breadth-first.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Traversal origin.'),
              DocParam(
                'max_depth',
                'integer|nil',
                'Optional depth limit.',
                optional: true,
              ),
            ], returnType: 'integer[]'),
          ),
          'path': (
            callback: native('relation_path'),
            doc: doc('Returns a shortest directed path or nil.', [
              DocParam('name', 'string', 'Relation type name.'),
              DocParam('source', 'integer', 'Path origin.'),
              DocParam('target', 'integer', 'Path destination.'),
            ], returnType: 'integer[]|nil'),
          ),
        },
      ),
    );
    _lua.register(
      NodeEngineFacadeLibrary(
        namespace: 'Prefab',
        summary: 'Reusable Lua factories and inspectable data templates.',
        functions: {
          'define': (
            callback: placeholder('Prefab.define'),
            doc: doc('Registers a named prefab factory or data template.', [
              DocParam('name', 'string', 'Prefab name.'),
              DocParam(
                'definition',
                'PrefabFactory|PrefabDefinition',
                'Factory function or inspectable component template.',
              ),
            ]),
          ),
          'has': (
            callback: placeholder('Prefab.has'),
            doc: doc('Tests whether a prefab is registered.', [
              DocParam('name', 'string', 'Prefab name.'),
            ], returnType: 'boolean'),
          ),
          'define_variant': (
            callback: placeholder('Prefab.define_variant'),
            doc: doc('Defines a named variant inheriting from a base prefab.', [
              DocParam('name', 'string', 'New variant name.'),
              DocParam('base', 'string', 'Existing base prefab.'),
              DocParam('definition', 'PrefabDefinition', 'Variant overrides.'),
            ]),
          ),
          'instantiate': (
            callback: placeholder('Prefab.instantiate'),
            doc: doc('Instantiates a prefab under a scene path.', [
              DocParam('name', 'string', 'Prefab name.'),
              DocParam('path', 'string', 'New entity scene path.'),
              DocParam('x', 'number', 'World X coordinate.'),
              DocParam('y', 'number', 'World Y coordinate.'),
              DocParam('z', 'number', 'World Z coordinate.'),
              DocParam(
                'overrides',
                'ComponentBundle',
                'Per-instance component overrides.',
                optional: true,
              ),
            ], returnType: 'integer'),
          ),
          'names': (
            callback: placeholder('Prefab.names'),
            doc: doc(
              'Returns registered prefab names in stable order.',
              const [],
              returnType: 'string[]',
            ),
          ),
          'inspect': (
            callback: placeholder('Prefab.inspect'),
            doc: doc('Returns an immutable copy of a data template.', [
              DocParam('name', 'string', 'Prefab name.'),
            ], returnType: 'PrefabDefinition|nil'),
          ),
          'variants': (
            callback: placeholder('Prefab.variants'),
            doc: doc('Returns every direct or inherited variant.', [
              DocParam('name', 'string', 'Base prefab name.'),
            ], returnType: 'string[]'),
          ),
          'instance': (
            callback: placeholder('Prefab.instance'),
            doc: doc('Returns tracked provenance for a live prefab instance.', [
              DocParam('entity', 'integer', 'Live prefab entity.'),
            ], returnType: 'PrefabInstanceInfo|nil'),
          ),
          'instances': (
            callback: placeholder('Prefab.instances'),
            doc: doc('Returns tracked live prefab entities.', [
              DocParam(
                'name',
                'string',
                'Optional exact prefab name.',
                optional: true,
              ),
            ], returnType: 'integer[]'),
          ),
          'diff': (
            callback: placeholder('Prefab.diff'),
            doc: doc('Compares a live instance with its current prefab.', [
              DocParam('entity', 'integer', 'Live prefab entity.'),
            ], returnType: 'PrefabInstanceDiff|nil'),
          ),
          'propagate': (
            callback: placeholder('Prefab.propagate'),
            doc: doc(
              'Three-way merges a prefab revision into tracked instances.',
              [DocParam('name', 'string', 'Changed base or variant name.')],
              returnType: 'integer[]',
            ),
          ),
          'define_all': (
            callback: placeholder('Prefab.define_all'),
            doc: doc('Atomically registers a named table of data prefabs.', [
              DocParam(
                'definitions',
                '{[string]:PrefabDefinition}',
                'Prefab definitions keyed by name.',
              ),
            ], returnType: 'string[]'),
          ),
          'load': (
            callback: placeholder('Prefab.load'),
            doc: doc('Loads and atomically registers a JSON prefab catalog.', [
              DocParam('path', 'string', 'Text asset path.'),
            ], returnType: 'PrefabCatalogLoadResult'),
          ),
          'reload': (
            callback: placeholder('Prefab.reload'),
            doc: doc('Reloads a previously loaded JSON prefab catalog.', [
              DocParam(
                'handle',
                'integer',
                'Text asset handle returned by load.',
              ),
              DocParam(
                'propagate',
                'boolean',
                'Live-update tracked instances after validation.',
                optional: true,
              ),
            ], returnType: 'PrefabCatalogLoadResult'),
          ),
          'spawn': (
            callback: placeholder('Prefab.spawn'),
            doc: doc(
              'Reserves and command-buffers a data-prefab hierarchy.',
              [
                DocParam('name', 'string', 'Data prefab name.'),
                DocParam('path', 'string', 'Root scene path.'),
                DocParam('x', 'number', 'World X coordinate.'),
                DocParam('y', 'number', 'World Y coordinate.'),
                DocParam('z', 'number', 'World Z coordinate.'),
                DocParam(
                  'overrides',
                  'ComponentBundle',
                  'Per-instance component overrides.',
                  optional: true,
                ),
              ],
              returns: 'Reserved entity identifier, live after deferred commands apply.',
              returnType: 'integer',
            ),
          ),
          'spawn_batch': (
            callback: placeholder('Prefab.spawn_batch'),
            doc: doc(
              'Reserves many prefab hierarchies through one ECS batch command.',
              [
                DocParam(
                  'requests',
                  'PrefabSpawnRequest[]',
                  'Root prefab requests in deterministic order.',
                ),
              ],
              returns: 'Reserved root entity identifiers in request order.',
              returnType: 'integer[]',
            ),
          ),
        },
      ),
    );
  }

  void _registerApi() {
    _expose('diagnostic_now', (_) => _diagnosticClock.elapsedMicroseconds);
    _expose('relation_set', (args) {
      final key = _luaRelation(_string(args, 0));
      return engine.world.setRelation<Object?>(
        key,
        _entity(args, 1),
        _entity(args, 2),
        _deepUnwrap(_argument(args, 3)),
      );
    });
    _expose(
      'relation_remove',
      (args) => engine.world.removeRelation<Object?>(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
        _entity(args, 2),
      ),
    );
    _expose(
      'relation_has',
      (args) => engine.world.hasRelation<Object?>(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
        _entity(args, 2),
      ),
    );
    _expose(
      'relation_get',
      (args) => engine.world.getRelation<Object?>(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
        _entity(args, 2),
      ),
    );
    _expose(
      'relation_targets',
      (args) => engine.world.relationTargets(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
      ),
    );
    _expose(
      'relation_sources',
      (args) => engine.world.relationSources(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
      ),
    );
    _expose(
      'relation_edges',
      (args) => <Map<String, Object?>>[
        for (final edge in engine.world.relationEdges(
          _luaRelation(_string(args, 0)),
        ))
          {
            'source': edge.source.id,
            'target': edge.target.id,
            'value': edge.value,
          },
      ],
    );
    _expose('relation_reachable', (args) {
      final depth = args.length > 2 && _argument(args, 2) != null
          ? (_number(args, 2)).toInt()
          : null;
      return engine.world.relationReachable(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
        maxDepth: depth,
      );
    });
    _expose(
      'relation_path',
      (args) => engine.world.relationPath(
        _luaRelation(_string(args, 0)),
        _entity(args, 1),
        _entity(args, 2),
      ),
    );
    _expose('random_integer', (args) {
      final stream = engine.resources.get<DeterministicRandomStreams>().stream(
        _string(args, 0),
      );
      return stream.nextInt((_number(args, 1)).toInt());
    });
    _expose(
      'random_number',
      (args) => engine.resources
          .get<DeterministicRandomStreams>()
          .stream(_string(args, 0))
          .nextDouble(),
    );
    _expose(
      'random_boolean',
      (args) => engine.resources
          .get<DeterministicRandomStreams>()
          .stream(_string(args, 0))
          .nextBool(),
    );
    _expose('app_request_exit', (args) {
      final lifecycle = _appLifecycle;
      final rawCode = _argument(args, 0);
      final rawReason = _argument(args, 1);
      final code = rawCode == null ? 0 : (rawCode as num).toInt();
      final reason = rawReason?.toString();
      return lifecycle.requestExit(AppExit(code: code, reason: reason));
    });
    _expose('app_exit_requested', (_) => _appLifecycle.exitRequested);
    _expose('app_exit_info', (_) {
      final exit = _appLifecycle.exit;
      if (exit == null) return null;
      return {'code': exit.code, 'reason': exit.reason};
    });
    _expose(
      'json_encode',
      (args) => jsonEncode(_deepUnwrap(_argument(args, 0))),
    );
    _expose(
      'json_decode',
      (args) => _portableScriptValue(jsonDecode(_string(args, 0))),
    );
    _expose(
      'native_component_has',
      (args) => _nativeBindings.byName(_string(args, 0)) != null,
    );
    _expose('native_component_schema', (args) {
      final binding = _nativeBindings.byName(_string(args, 0));
      return binding == null ? null : _deepUnwrap(binding.schema);
    });
    _expose(
      'native_component_names',
      (args) => [for (final binding in _nativeBindings.bindings) binding.name],
    );
    _expose('runtime_component_define', (args) {
      final name = _string(args, 0);
      final schema = _stringObjectMap(_argument(args, 1));
      final requires = <RuntimeComponentKey, Object?>{};
      final rawRequires = schema['requires'];
      if (rawRequires is Map) {
        for (final entry in rawRequires.entries) {
          final requiredName = entry.key.toString();
          if (_nativeBindings.byName(requiredName) == null) {
            requires[_scriptComponentKey(requiredName)] = _portableScriptValue(
              entry.value,
            );
          }
        }
      }
      final loading = _loadingRuntimeComponents;
      final descriptor = RuntimeComponentDescriptor(
        _scriptComponentKey(name),
        defaults: _portableScriptValue(schema['defaults']),
        metadata: _portableScriptValue(schema),
        requires: requires,
      );
      if (loading != null) {
        loading.register(
          descriptor.key,
          defaults: descriptor.defaults,
          metadata: descriptor.metadata,
          requires: descriptor.requires,
        );
      } else {
        engine.world.runtimeComponentRegistry.registerAll([descriptor]);
      }
      return null;
    });
    _expose('runtime_component_undefine', (args) {
      final key = _scriptComponentKey(_string(args, 0));
      final live = engine.world.entities.where(
        (entity) => engine.world.hasRuntime(entity, key),
      );
      if (live.isNotEmpty) {
        throw StateError(
          'Cannot unregister runtime component $key while live entities use it',
        );
      }
      return engine.world.runtimeComponentRegistry.unregister(key);
    });
    _expose('get_node', (args) {
      final entity = sceneTree?.getNode(_string(args, 0));
      return entity?.id ?? 0;
    });
    _expose(
      'has_node',
      (args) => sceneTree?.hasNode(_string(args, 0)) ?? false,
    );
    _expose('get_node_path', (args) => sceneTree?.pathOf(_entity(args)) ?? '');
    _expose('resource_insert', (args) {
      final name = _string(args, 0);
      final native = _nativeResourceBindings.byName(name);
      if (native != null) {
        final resource = native.decode(
          _portableScriptValue(args.length > 1 ? args[1] : null),
        );
        engine.resources.insertType(native.resourceType, resource);
        return null;
      }
      _scriptResources.insert(
        name,
        _portableScriptValue(args.length > 1 ? args[1] : null),
      );
      return null;
    });
    _expose('resource_has', (args) {
      final name = _string(args, 0);
      final native = _nativeResourceBindings.byName(name);
      return native == null
          ? _scriptResources.contains(name)
          : engine.resources.containsType(native.resourceType);
    });
    _expose('resource_get', (args) {
      final name = _string(args, 0);
      final native = _nativeResourceBindings.byName(name);
      if (native == null) return _scriptResources.get(name);
      final resource = engine.resources.maybeGetType(native.resourceType);
      return resource == null ? null : _deepUnwrap(native.encode(resource));
    });
    _expose('resource_remove', (args) {
      final name = _string(args, 0);
      final native = _nativeResourceBindings.byName(name);
      if (native == null) return _scriptResources.remove(name);
      final resource = engine.resources.removeType(native.resourceType);
      return resource == null ? null : _deepUnwrap(native.encode(resource));
    });
    _expose('resource_init', (args) {
      final name = _string(args, 0);
      final native = _nativeResourceBindings.byName(name);
      final fallback = _portableScriptValue(args.length > 1 ? args[1] : null);
      if (native == null) return _scriptResources.init(name, fallback);
      var resource = engine.resources.maybeGetType(native.resourceType);
      if (resource == null) {
        resource = native.decode(fallback);
        engine.resources.insertType(native.resourceType, resource);
      }
      return _deepUnwrap(native.encode(resource));
    });
    _expose('resource_names', (_) {
      final names = _scriptResources.names.toSet();
      for (final binding in _nativeResourceBindings.bindings) {
        if (engine.resources.containsType(binding.resourceType)) {
          names.add(binding.name);
        }
      }
      return names.toList(growable: false)..sort();
    });
    _expose('resource_changes', (args) {
      final name = _string(args, 0);
      final cursor = args.length > 1 && _argument(args, 1) != null
          ? _stringObjectMap(_argument(args, 1))
          : const <String, Object?>{};
      final nativeTick = (cursor['native_tick'] as num?)?.toInt() ?? 0;
      final scriptTick = (cursor['script_tick'] as num?)?.toInt() ?? 0;
      final native = _nativeResourceBindings.byName(name);
      final added = native == null
          ? _scriptResources.wasAddedSince(name, scriptTick)
          : engine.resources.wasAddedSince(native.resourceType, nativeTick);
      final changed = native == null
          ? _scriptResources.wasChangedSince(name, scriptTick)
          : engine.resources.wasChangedSince(native.resourceType, nativeTick);
      final removed = native == null
          ? _scriptResources.wasRemovedSince(name, scriptTick)
          : engine.resources.wasRemovedSince(native.resourceType, nativeTick);
      final exists = native == null
          ? _scriptResources.contains(name)
          : engine.resources.containsType(native.resourceType);
      return {
        'exists': exists,
        'added': added,
        'changed': changed,
        'removed': removed,
        'cursor': {
          'native_tick': engine.resources.changeTick,
          'script_tick': _scriptResources.changeTick,
        },
      };
    });
    _expose('native_resource_schema', (args) {
      final binding = _nativeResourceBindings.byName(_string(args, 0));
      return binding == null ? null : _deepUnwrap(binding.schema);
    });
    _expose(
      'native_resource_names',
      (_) => [
        for (final binding in _nativeResourceBindings.bindings) binding.name,
      ],
    );
    _expose('reflection_catalog', (_) => _reflectionCatalog());
    _expose('reflection_names', (args) {
      final kind = args.isEmpty || _argument(args, 0) == null
          ? null
          : _string(args, 0);
      return _reflectionCatalog(kind: kind)
          .map((entry) => entry['name']! as String)
          .toList(growable: false);
    });
    _expose('reflection_schema', (args) {
      final kind = _string(args, 0);
      final name = _string(args, 1);
      return _deepUnwrap(_reflectedSchema(kind, name));
    });
    _expose('module_available', (_) => moduleNames);
    _expose('module_path', (args) => modulePath(_string(args, 0)));
    _expose('scene_archive_load', (args) {
      final handle = _assets.load<SceneArchiveAsset>(_string(args, 0));
      _luaSceneAssets[handle.id] = handle;
      return handle.id;
    });
    _expose('scene_archive_asset_state', (args) {
      return _assetStateName(_assets.state(_sceneAssetHandle(args)));
    });
    _expose('scene_archive_asset_data', (args) async {
      final asset = await _assets.waitRecursive(_sceneAssetHandle(args));
      return _deepUnwrap(asset.archive);
    });
    _expose('scene_archive_instantiate', (args) async {
      final tree = sceneTree;
      if (tree == null) throw StateError('SceneArchive requires a SceneTree');
      final asset = await _assets.waitRecursive(_sceneAssetHandle(args));
      final options = args.length > 1
          ? _stringObjectMap(_argument(args, 1))
          : const <String, Object?>{};
      final instance = _sceneSpawner.spawn(
        asset,
        pathPrefix: options['path_prefix']?.toString(),
        tree: tree,
      );
      return _sceneInstanceTable(instance);
    });
    _expose('scene_archive_instance', (args) {
      final id = SceneArchiveInstanceId((_argument(args, 0) as num).toInt());
      final instance = _sceneSpawner.instance(id);
      return instance == null ? null : _sceneInstanceTable(instance);
    });
    _expose('scene_archive_despawn', (args) {
      return _sceneSpawner.despawn(
        SceneArchiveInstanceId((_argument(args, 0) as num).toInt()),
      );
    });
    _expose('scene_archive_capture', (args) {
      final tree = sceneTree;
      if (tree == null) throw StateError('SceneArchive requires a SceneTree');
      final entities = args.isEmpty || _argument(args, 0) == null
          ? null
          : _archiveEntities(_argument(args, 0));
      return _sceneArchive.capture(engine.world, tree, entities: entities);
    });
    _expose('scene_archive_restore', (args) {
      final tree = sceneTree;
      if (tree == null) throw StateError('SceneArchive requires a SceneTree');
      final archive = _stringObjectMap(_argument(args, 0));
      final options = args.length > 1
          ? _stringObjectMap(_argument(args, 1))
          : const <String, Object?>{};
      return _sceneArchive
          .restore(
            engine.world,
            tree,
            archive,
            pathPrefix: options['path_prefix']?.toString(),
          )
          .entities
          .map((entity) => entity.id)
          .toList(growable: false);
    });
    _expose('scene_archive_clone', (args) {
      final tree = sceneTree;
      if (tree == null) throw StateError('SceneArchive requires a SceneTree');
      final codec = _sceneArchive;
      final archive = codec.capture(
        engine.world,
        tree,
        entities: _archiveEntities(_argument(args, 0)),
      );
      return codec
          .restore(engine.world, tree, archive, pathPrefix: _string(args, 1))
          .entities
          .map((entity) => entity.id)
          .toList(growable: false);
    });
    _expose(
      'scene_archive_encode',
      (args) => jsonEncode(_deepUnwrap(_argument(args, 0))),
    );
    _expose('scene_archive_decode', (args) {
      final decoded = jsonDecode(_string(args, 0));
      if (decoded is! Map) {
        throw const FormatException(
          'Scene archive JSON must contain an object',
        );
      }
      return decoded;
    });
    _expose('save_game_save', (args) {
      final tree = sceneTree;
      if (tree == null) throw StateError('SaveGame requires a SceneTree');
      final entities = args.length < 2 || _argument(args, 1) == null
          ? null
          : _archiveEntities(_argument(args, 1));
      return _saveSlotInfo(
        _saveSlots.save(
          _string(args, 0),
          engine.world,
          tree,
          entities: entities,
        ),
      );
    });
    _expose('save_game_restore', (args) {
      final tree = sceneTree;
      if (tree == null) throw StateError('SaveGame requires a SceneTree');
      final options = args.length > 1 && _argument(args, 1) != null
          ? _stringObjectMap(_argument(args, 1))
          : const <String, Object?>{};
      return _saveSlots
          .restore(
            _string(args, 0),
            engine.world,
            tree,
            pathPrefix: options['path_prefix']?.toString(),
          )
          .entities
          .map((entity) => entity.id)
          .toList(growable: false);
    });
    _expose('save_game_data', (args) => _saveSlots.load(_string(args, 0)));
    _expose(
      'save_game_slots',
      (_) => _saveSlots.slots.map(_saveSlotInfo).toList(growable: false),
    );
    _expose('save_game_remove', (args) => _saveSlots.remove(_string(args, 0)));
    _expose(
      'save_game_export',
      (args) => _saveSlots.exportSlot(_string(args, 0)),
    );
    _expose('save_game_import', (args) {
      return _saveSlotInfo(
        _saveSlots.importSlot(
          _string(args, 0),
          _stringObjectMap(_argument(args, 1)),
        ),
      );
    });
    _expose('entity_get_parent', (args) {
      final parent = engine.world.maybeGet<Parent>(_entity(args))?.entity;
      return parent?.id;
    });
    _expose('entity_get_children', (args) {
      final parent = _entity(args);
      final children = <int>[
        for (final (entity, relationship) in engine.world.query<Parent>())
          if (relationship.entity == parent) entity.id,
      ]..sort();
      return children;
    });
    _expose('entity_set_parent', (args) {
      final child = _entity(args);
      final rawParent = _argument(args, 1);
      final parent = rawParent == null
          ? null
          : Entity((rawParent as num).toInt());
      engine.world.defer((world) => setParentInWorld(world, child, parent));
      return null;
    });
    _expose('get_scene_paths', (args) => sceneTree?.paths.toList() ?? const []);
    _expose('get_nodes_in_group', (args) {
      final name = _string(args, 0);
      return [
        for (final entity in engine.world.entities)
          if (engine.world
                  .maybeGet<ScriptGroups>(entity)
                  ?.values
                  .contains(name) ??
              false)
            entity.id,
      ];
    });
    _expose('_engine_instantiate_empty', (args) {
      final prefab = _string(args, 0);
      final path = _string(args, 1);
      final entity = engine.world.create([
        Transform3(_number(args, 2), _number(args, 3), _number(args, 4)),
        ScriptProperties({'prefab': prefab}),
        ScriptGroups(['script_spawned', prefab]),
        ScriptComponents(),
        ScriptDrawings(),
      ]);
      sceneTree?.register(path, entity);
      return entity.id;
    });
    _expose('_engine_instantiate_bundle', (args) {
      final prefab = _string(args, 0);
      final path = _string(args, 1);
      final x = _number(args, 2);
      final y = _number(args, 3);
      final z = _number(args, 4);
      final bundle = _stringObjectMap(_portableScriptValue(_argument(args, 5)));
      final components = _decodeNamedComponentBundle(bundle);

      final properties = components.whereType<ScriptProperties>().firstOrNull;
      components.removeWhere((component) => component is ScriptProperties);
      final groups = components.whereType<ScriptGroups>().firstOrNull;
      components.removeWhere((component) => component is ScriptGroups);
      components.removeWhere((component) => component is Transform3);

      final entity = engine.world.create([
        Transform3(x, y, z),
        ScriptProperties({...?properties?.values, 'prefab': prefab}),
        ScriptGroups({...?groups?.values, 'script_spawned', prefab}),
        if (!components.any((component) => component is ScriptComponents))
          ScriptComponents(),
        ScriptDrawings(),
        ...components,
      ]);
      _synchronizeScriptRuntimeEntity(entity);
      sceneTree?.register(path, entity);
      return entity.id;
    });
    _expose('entity_set_path', (args) {
      sceneTree?.register(_string(args, 1), _entity(args));
      return null;
    });
    _expose('command_set_path', (args) {
      final entity = _entity(args);
      final path = _string(args, 1);
      engine.world.defer(
        (_) => sceneTree?.register(path, entity),
        name: 'lua register path $path for $entity',
      );
      return entity.id;
    });
    _expose('entity_set_velocity', (args) {
      final entity = _entity(args);
      if (engine.world.has<ScriptVelocity>(entity)) {
        engine.world.remove<ScriptVelocity>(entity);
      }
      engine.world.add(
        entity,
        ScriptVelocity(
          _number(args, 1),
          _number(args, 2),
          _number(args, 3),
          remainingSeconds: _number(args, 4),
        ),
      );
      return null;
    });
    _expose('entity_is_alive', (args) => engine.world.isAlive(_entity(args)));
    _expose('entity_component_names', (args) {
      final entity = _entity(args);
      return _namedComponentNames(entity);
    });
    _expose('entity_inspect', (args) {
      final entity = _entity(args);
      if (!engine.world.isAlive(entity)) return null;
      return {
        for (final name in _namedComponentNames(entity))
          name: _portableScriptValue(_getNamedComponent(entity, name)),
      };
    });
    _expose('world_archetypes', (args) {
      return [
        for (final archetype in engine.world.archetypes)
          {
            'id': archetype.id,
            'components': [
              for (final key in archetype.componentKeys)
                switch (key) {
                  RuntimeComponentKey(:final namespace, :final name)
                      when namespace == _scriptComponentNamespace =>
                    name,
                  Type type =>
                    _nativeBindings.byType(type)?.name ?? type.toString(),
                  _ => key.toString(),
                },
            ]..sort(),
            'entities': archetype.entityCount,
            'active': archetype.entityCount > 0,
            'cached_add_transitions': archetype.cachedAddTransitions,
            'cached_remove_transitions': archetype.cachedRemoveTransitions,
            'cached_transitions': archetype.cachedTransitionCount,
          },
      ];
    });
    _expose('world_diagnostics', (args) {
      final value = engine.world.validateStorage();
      return {
        'entities': value.entities,
        'reserved_entities': value.reservedEntities,
        'archetypes': value.archetypes,
        'active_archetypes': value.activeArchetypes,
        'packed_rows': value.packedRows,
        'packed_columns': value.packedColumns,
        'packed_values': value.packedValues,
        'component_keys': value.componentKeys,
        'cached_transitions': value.cachedTransitions,
        'pending_commands': value.pendingCommands,
        'change_tick': value.changeTick,
      };
    });
    _expose('world_entity_location', (args) {
      final entity = _entity(args);
      final location = engine.world.locationOf(entity);
      return location == null
          ? null
          : {'archetype': location.archetypeId, 'row': location.row};
    });
    _expose('entity_has_component', (args) {
      final entity = _entity(args);
      return _hasNamedComponent(entity, _string(args, 1));
    });
    _expose('add_component', (args) {
      final entity = _entity(args);
      final type = _string(args, 1);
      final rawData = args.length > 2 ? _deepUnwrap(_argument(args, 2)) : null;
      return _addNamedComponent(entity, type, rawData);
    });
    _expose('add_component_bundle', (args) {
      final entity = _entity(args);
      final bundle = _stringObjectMap(_portableScriptValue(_argument(args, 1)));
      final order = _stringList(_argument(args, 2));
      final roots = _stringList(_argument(args, 3)).toSet();
      final selected = <String, Object?>{};
      for (final name in order) {
        if (roots.contains(name) || !_hasNamedComponent(entity, name)) {
          selected[name] = bundle[name];
        }
      }
      _patchNamedComponents(entity, upsert: selected);
      return entity.id;
    });
    _expose('command_add_component', (args) {
      final entity = _entity(args);
      final type = _string(args, 1);
      final data = _portableScriptValue(
        args.length > 2 ? _argument(args, 2) : null,
      );
      engine.world.defer(
        (_) => _addNamedComponent(entity, type, data),
        name: 'lua add $type to $entity',
      );
      return entity.id;
    });
    _expose('command_add_bundle', (args) {
      final entity = _entity(args);
      final bundle = _stringObjectMap(_portableScriptValue(_argument(args, 1)));
      final order = _stringList(_argument(args, 2));
      final root = _string(args, 3);
      engine.world.defer((_) {
        final selected = <String, Object?>{};
        for (final name in order) {
          if (name == root || !_hasNamedComponent(entity, name)) {
            selected[name] = bundle[name];
          }
        }
        _patchNamedComponents(entity, upsert: selected);
      }, name: 'lua add bundle to $entity');
      return entity.id;
    });
    _expose('command_spawn', (args) {
      final bundle = args.isEmpty || _argument(args, 0) == null
          ? const <String, Object?>{}
          : _stringObjectMap(_portableScriptValue(_argument(args, 0)));
      final components = _decodeNamedComponentBundle(bundle);
      final entity = engine.commands.spawn(components);
      engine.world.defer(
        (_) => _synchronizeScriptRuntimeEntity(entity),
        name: 'lua synchronize $entity',
      );
      return entity.id;
    });
    _expose('command_spawn_batch', (args) {
      final rawBundles = _objectList(_argument(args, 0));
      final bundles = <List<Object>>[
        for (final raw in rawBundles)
          _decodeNamedComponentBundle(
            _stringObjectMap(_portableScriptValue(raw)),
          ),
      ];
      final entities = engine.commands.spawnBatch(bundles);
      engine.world.defer((_) {
        for (final entity in entities) {
          _synchronizeScriptRuntimeEntity(entity);
        }
      }, name: 'lua synchronize spawn batch');
      return [for (final entity in entities) entity.id];
    });
    _expose('command_add_batch', (args) {
      final rawPatches = _objectList(_argument(args, 0));
      final patches =
          <
            ({
              Entity entity,
              Map<String, Object?> bundle,
              List<String> order,
              Set<String> roots,
            })
          >[];
      for (final raw in rawPatches) {
        final patch = _stringObjectMap(_portableScriptValue(raw));
        final entity = Entity((patch['entity'] as num).toInt());
        if (!engine.world.isAlive(entity)) {
          throw StateError('Batch patch entity $entity is not alive');
        }
        final bundle = _stringObjectMap(patch['bundle']);
        final order = _stringList(patch['order']);
        final roots = _stringList(patch['roots']).toSet();
        patches.add((
          entity: entity,
          bundle: bundle,
          order: order,
          roots: roots,
        ));
      }
      if (patches.map((patch) => patch.entity).toSet().length !=
          patches.length) {
        throw ArgumentError('Lua component batch contains duplicate entities');
      }
      engine.world.defer((_) {
        final entities = <Entity>[];
        final updates = <Map<Object, Object?>>[];
        for (final patch in patches) {
          final selected = <String, Object?>{};
          for (final name in patch.order) {
            if (patch.roots.contains(name) ||
                !_hasNamedComponent(patch.entity, name)) {
              selected[name] = patch.bundle[name];
            }
          }
          final prepared = _namedComponentPatch(patch.entity, upsert: selected);
          entities.add(patch.entity);
          updates.add(prepared.upsert);
        }
        engine.world.patchComponentKeysBatch(entities, upsert: updates);
      }, name: 'lua add component batch (${patches.length} entities)');
      return [for (final patch in patches) patch.entity.id];
    });
    _expose('command_remove_batch', (args) {
      final rawRemovals = _objectList(_argument(args, 0));
      final removals =
          <
            ({
              Entity entity,
              List<String> order,
              Map<String, List<String>> blockers,
            })
          >[];
      for (final raw in rawRemovals) {
        final request = _stringObjectMap(_portableScriptValue(raw));
        final entity = Entity((request['entity'] as num).toInt());
        if (!engine.world.isAlive(entity)) {
          throw StateError('Batch removal entity $entity is not alive');
        }
        final order = _stringList(request['order']);
        final rawBlockers = _stringObjectMap(request['blockers']);
        removals.add((
          entity: entity,
          order: order,
          blockers: {
            for (final name in order) name: _stringList(rawBlockers[name]),
          },
        ));
      }
      if (removals.map((request) => request.entity).toSet().length !=
          removals.length) {
        throw ArgumentError('Lua removal batch contains duplicate entities');
      }
      engine.world.defer((_) {
        final patches =
            <({Map<Object, Object?> upsert, List<Object> remove})>[];
        for (final request in removals) {
          final removing = request.order.toSet();
          for (final name in request.order) {
            final active = request.blockers[name]!
                .where(
                  (blocker) =>
                      !removing.contains(blocker) &&
                      _hasNamedComponent(request.entity, blocker),
                )
                .toList(growable: false);
            if (active.isNotEmpty) {
              throw StateError(
                'Cannot remove component $name; required by ${active.join(', ')}',
              );
            }
          }
        }
        for (final request in removals) {
          final prepared = _namedComponentPatch(
            request.entity,
            remove: request.order,
          );
          patches.add(prepared);
        }
        engine.world.patchComponentKeysBatch(
          [for (final request in removals) request.entity],
          upsert: [for (final patch in patches) patch.upsert],
          remove: [for (final patch in patches) patch.remove],
        );
      }, name: 'lua remove component batch (${removals.length} entities)');
      return [for (final request in removals) request.entity.id];
    });
    _expose('remove_component', (args) {
      final entity = _entity(args);
      final type = _string(args, 1);
      _removeNamedComponent(entity, type);
      return null;
    });
    _expose('command_remove_component', (args) {
      final entity = _entity(args);
      final type = _string(args, 1);
      final blockers = args.length > 2
          ? _stringList(_argument(args, 2))
          : const <String>[];
      engine.world.defer((_) {
        final active = blockers
            .where((name) => _hasNamedComponent(entity, name))
            .toList(growable: false);
        if (active.isNotEmpty) {
          throw StateError(
            'Cannot remove component $type; required by ${active.join(', ')}',
          );
        }
        _removeNamedComponent(entity, type);
      }, name: 'lua remove $type from $entity');
      return null;
    });
    _expose('command_set_error_handler', (args) {
      final policy = args.isEmpty || _argument(args, 0) == null
          ? null
          : _string(args, 0);
      if (policy != null && policy != 'continue') {
        throw ArgumentError.value(
          policy,
          'handler',
          "must be 'continue' or nil",
        );
      }
      if (policy == null) {
        engine.commands.setErrorHandler(null);
        _installedCommandErrorHandler = null;
      } else {
        final handler = _installedCommandErrorHandler ??= (failure) {
          engine.events.emit(
            LuaScriptEvent(
              name: 'command_error',
              payload: {
                'command': failure.name,
                'error': failure.error.toString(),
              },
            ),
          );
          return CommandErrorDirective.continueFlushing;
        };
        engine.commands.setErrorHandler(handler);
      }
      return null;
    });
    _expose('command_flush', (_) {
      engine.world.flush();
      return null;
    });
    _expose('command_flush_transactional', (_) {
      engine.world.flushTransactional();
      return null;
    });
    _expose('has_component', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      return _hasNamedComponent(entity, name);
    });
    _expose('get_component', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      return _getNamedComponent(entity, name);
    });
    _expose('get_component_value', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      final native = _nativeBindings.byName(name);
      if (native != null) {
        final value = engine.world.maybeGetType(entity, native.componentType);
        final encoded = value == null ? null : native.encode(value);
        return encoded is Map ? encoded[_string(args, 2)] : null;
      }
      return _scriptComponents(entity).values[name]?[_string(args, 2)];
    });
    _expose('set_component_value', (args) {
      final entity = _entity(args);
      final type = _string(args, 1);
      final native = _nativeBindings.byName(type);
      if (native != null) {
        final previous = engine.world.maybeGetType(
          entity,
          native.componentType,
        );
        final encoded = previous == null
            ? <String, Object?>{}
            : native.encode(previous);
        if (encoded is! Map) {
          throw StateError('Native component `$type` is not field-addressable');
        }
        final data = _stringObjectMap(encoded);
        data[_string(args, 2)] = _deepUnwrap(_argument(args, 3));
        engine.world.addObject(entity, native.decode(data));
        return null;
      }
      final components = _scriptComponents(entity);
      final data = components.values.putIfAbsent(type, () => {});
      data[_string(args, 2)] = _deepUnwrap(_argument(args, 3));
      engine.world.addRuntime(entity, _scriptComponentKey(type), data);
      engine.world.markChanged<ScriptComponents>(entity);
      return null;
    });
    _expose('get_nodes_with_component', (args) {
      final type = _string(args, 0);
      return [
        for (final entity in _namedQueryCandidates([type])) entity.id,
      ];
    });
    _expose('query_components', (args) {
      final withComponents = _stringList(_argument(args, 0));
      final withoutComponents = args.length > 1
          ? _stringList(_argument(args, 1))
          : const <String>[];
      return [
        for (final entity in _namedQueryCandidates(
          withComponents,
          withoutComponents: withoutComponents,
        ))
          if (_matchesScriptQuery(entity, withComponents, withoutComponents))
            entity.id,
      ];
    });
    _expose('query_components_since', (args) {
      final filter = _stringObjectMap(_argument(args, 0));
      final cursor = args.length > 1
          ? _stringObjectMap(_argument(args, 1))
          : const <String, Object?>{};
      return _queryComponentChanges(filter, cursor);
    });
    _expose('query_cache_diagnostics', (args) {
      var scanned = 0;
      var matched = 0;
      var refreshes = 0;
      var archetypeChecks = 0;
      for (final plan in _namedQueryPlans.values) {
        scanned += plan.scannedArchetypes;
        matched += plan.matchedArchetypes;
        refreshes += plan.refreshes;
        archetypeChecks += plan.archetypeChecks;
      }
      return <String, Object?>{
        'plans': _namedQueryPlans.length,
        'scanned_archetypes': scanned,
        'matched_archetypes': matched,
        'refreshes': refreshes,
        'archetype_checks': archetypeChecks,
      };
    });
    _expose('commit_query_rows', (args) {
      final rows = _objectList(_argument(args, 0));
      final names = _stringList(_argument(args, 1));
      final commits = <({Entity entity, Map<String, Object?> values})>[];
      for (final rawRow in rows) {
        final row = _stringObjectMap(rawRow);
        final entity = Entity((row['entity'] as num).toInt());
        if (!engine.world.isAlive(entity)) {
          throw StateError('Cannot commit query row for dead entity $entity');
        }
        final values = _stringObjectMap(row['components']);
        final selected = <String, Object?>{};
        for (final name in names) {
          if (!values.containsKey(name) || !_hasNamedComponent(entity, name)) {
            throw StateError(
              'Writable query row for $entity is missing component `$name`',
            );
          }
          final binding = _nativeBindings.byName(name);
          if (binding != null) {
            binding.decode(_deepUnwrap(values[name]));
          } else {
            _stringObjectMap(values[name]);
          }
          selected[name] = _deepUnwrap(values[name]);
        }
        commits.add((entity: entity, values: selected));
      }
      for (final commit in commits) {
        _patchNamedComponents(commit.entity, upsert: commit.values);
      }
      return rows.length;
    });
    _expose('script_event_send', (args) {
      final name = _string(args, 0);
      final source = _argument(args, 2);
      final sourceId = source is num ? source.toInt() : null;
      final native = _nativeEventBindings.byName(name);
      if (native != null) {
        engine.events.emitType(
          native.eventType,
          native.decode(
            args.length > 1 ? _deepUnwrap(_argument(args, 1)) : null,
            sourceId,
          ),
        );
        return null;
      }
      engine.events.emit(
        LuaScriptEvent(
          name: name,
          payload: args.length > 1 ? _deepUnwrap(_argument(args, 1)) : null,
          source: sourceId,
        ),
      );
      return null;
    });
    _expose('script_event_send_to', (args) {
      final name = _string(args, 0);
      final target = Entity((_argument(args, 1) as num).toInt());
      final source = args.length > 3 ? _argument(args, 3) : null;
      final sourceId = source is num ? source.toInt() : null;
      final payload = args.length > 2 ? _deepUnwrap(_argument(args, 2)) : null;
      final native = _nativeEventBindings.byName(name);
      if (native != null) {
        engine.events.emitTypeTo(
          native.eventType,
          target,
          native.decode(payload, sourceId),
        );
        return null;
      }
      engine.events.emitTo(
        target,
        LuaScriptEvent(name: name, payload: payload, source: sourceId),
      );
      return null;
    });
    _expose('script_event_read', (args) {
      final name = _string(args, 0);
      final cursor = (_argument(args, 1) as num?)?.toInt() ?? 0;
      final targetValue = args.length > 2 ? _argument(args, 2) : null;
      final target = targetValue is num ? Entity(targetValue.toInt()) : null;
      final includeBroadcast = args.length > 3 && _argument(args, 3) == true;
      final native = _nativeEventBindings.byName(name);
      if (native != null) {
        final batch = target == null
            ? engine.events.readSinceType(native.eventType, cursor)
            : engine.events.readSinceTypeTarget(
                native.eventType,
                cursor,
                target,
                includeBroadcast: includeBroadcast,
              );
        return {
          'events': [
            for (final record in batch.records)
              _nativeEventMap(name, native, record),
          ],
          'cursor': batch.throughSequence,
          'missed': batch.missedEvents,
        };
      }
      final batch = target == null
          ? engine.events.readSince<LuaScriptEvent>(cursor)
          : engine.events.readSinceTarget<LuaScriptEvent>(
              cursor,
              target,
              includeBroadcast: includeBroadcast,
            );
      return {
        'events': [
          for (final record in batch.records)
            if (record.event.name == name) _scriptEventMap(record),
        ],
        'cursor': batch.throughSequence,
        'missed': batch.missedEvents,
      };
    });
    _expose('script_event_read_all', (args) {
      final names = _stringList(_argument(args, 0));
      final cursors = args.length > 1
          ? _stringObjectMap(_argument(args, 1))
          : const <String, Object?>{};
      final targetValue = args.length > 2 ? _argument(args, 2) : null;
      final target = targetValue is num ? Entity(targetValue.toInt()) : null;
      final includeBroadcast = args.length > 3 && _argument(args, 3) == true;
      final records = <({int order, Map<String, Object?> value})>[];
      final next = <String, Object?>{};
      final missed = <String, Object?>{};
      for (final name in names) {
        final cursor = (cursors[name] as num?)?.toInt() ?? 0;
        final native = _nativeEventBindings.byName(name);
        if (native != null) {
          final batch = target == null
              ? engine.events.readSinceType(native.eventType, cursor)
              : engine.events.readSinceTypeTarget(
                  native.eventType,
                  cursor,
                  target,
                  includeBroadcast: includeBroadcast,
                );
          records.addAll(
            batch.records.map(
              (record) => (
                order: record.order,
                value: _nativeEventMap(name, native, record),
              ),
            ),
          );
          next[name] = batch.throughSequence;
          missed[name] = batch.missedEvents;
          continue;
        }
        final batch = target == null
            ? engine.events.readSince<LuaScriptEvent>(cursor)
            : engine.events.readSinceTarget<LuaScriptEvent>(
                cursor,
                target,
                includeBroadcast: includeBroadcast,
              );
        records.addAll(
          batch.records
              .where((record) => record.event.name == name)
              .map(
                (record) =>
                    (order: record.order, value: _scriptEventMap(record)),
              ),
        );
        next[name] = batch.throughSequence;
        missed[name] = batch.missedEvents;
      }
      records.sort((a, b) => a.order.compareTo(b.order));
      return {
        'events': records.map((record) => record.value).toList(growable: false),
        'cursors': next,
        'missed': missed,
      };
    });
    _expose('native_event_schema', (args) {
      final binding = _nativeEventBindings.byName(_string(args, 0));
      return binding == null ? null : _deepUnwrap(binding.schema);
    });
    _expose(
      'native_event_names',
      (_) => [
        for (final binding in _nativeEventBindings.bindings) binding.name,
      ],
    );
    _expose('scene_set_mesh', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _removePrimaryGeometry(entity);
      _replaceComponent(
        entity,
        SceneMesh3d(
          primitive: _scenePrimitive(data['primitive']?.toString()),
          material: data['material']?.toString() ?? 'default',
          width: _mapNumber(data, 'width', 1),
          height: _mapNumber(data, 'height', 1),
          depth: _mapNumber(data, 'depth', 1),
          visible: data['visible'] != false,
          replacesDefault: data['replaces_default'] != false,
          castShadows: data['cast_shadows'] != false,
          receiveShadows: data['receive_shadows'] != false,
          renderLayer: _mapNumber(data, 'render_layer', 1).toInt(),
          raycastable: data['raycastable'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_set_render_policy', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneRenderPolicy3d(
          frustumCulled: data['frustum_culled'] != false,
          lightChannelMask: _mapNumber(
            data,
            'light_channel_mask',
            0xFF,
          ).toInt(),
          shadowStatic: data['shadow_static'] == true,
          castsShadows: data['casts_shadows'] != false,
          recursive: data['recursive'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_set_procedural_mesh', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      final previous = engine.world.maybeGet<SceneProceduralMesh3d>(entity);
      _removePrimaryGeometry(entity);
      final attributes = <String, SceneVertexAttribute3d>{};
      for (final entry in _stringObjectMap(data['attributes']).entries) {
        final attribute = _stringObjectMap(entry.value);
        attributes[entry.key] = SceneVertexAttribute3d(
          components: _mapNumber(attribute, 'components', 1).round(),
          data: _numberList(attribute['data']),
        );
      }
      _replaceComponent(
        entity,
        SceneProceduralMesh3d(
          positions: _numberList(data['positions']),
          normals: data['normals'] == null
              ? null
              : _numberList(data['normals']),
          texCoords: data['tex_coords'] == null
              ? null
              : _numberList(data['tex_coords']),
          texCoords1: data['tex_coords_1'] == null
              ? null
              : _numberList(data['tex_coords_1']),
          colors: data['colors'] == null ? null : _numberList(data['colors']),
          tangents: data['tangents'] == null
              ? null
              : _numberList(data['tangents']),
          indices: data['indices'] == null
              ? null
              : _numberList(data['indices'])
                    .map((value) => value.round())
                    .toList(),
          topology: switch (data['topology']?.toString()) {
            'triangle_strip' => SceneMeshTopology.triangleStrip,
            'lines' => SceneMeshTopology.lines,
            'line_strip' => SceneMeshTopology.lineStrip,
            'points' => SceneMeshTopology.points,
            _ => SceneMeshTopology.triangles,
          },
          dynamic: data['dynamic'] == true,
          visible: data['visible'] != false,
          renderLayer: _mapNumber(data, 'render_layer', 1).round(),
          raycastable: data['raycastable'] != false,
          attributes: attributes,
          morphTargets: [
            for (final value in _objectList(data['morph_targets']))
              _sceneMorphTarget(value),
          ],
          morphWeights: data['morph_weights'] == null
              ? null
              : _numberList(data['morph_weights']),
          revision: (previous?.revision ?? -1) + 1,
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_procedural_mesh', (args) {
      engine.world.remove<SceneProceduralMesh3d>(_entity(args));
      return null;
    });
    _expose('scene_set_material', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneMaterial3d(
          kind: _sceneMaterialKind(data['kind']?.toString()),
          color: data['color']?.toString() ?? '#ffffff',
          asset: data['asset']?.toString(),
          metallic: _mapNumber(data, 'metallic', 0),
          roughness: _mapNumber(data, 'roughness', 1),
          emissive: _mapNumber(data, 'emissive', 0),
          emissiveColor: data['emissive_color']?.toString() ?? '#ffffff',
          opacity: _mapNumber(data, 'opacity', 1),
          alphaMode: _sceneAlphaMode(data['alpha_mode']?.toString()),
          alphaCutoff: _mapNumber(data, 'alpha_cutoff', .5),
          vertexColorWeight: _mapNumber(data, 'vertex_color_weight', 1),
          normalScale: _mapNumber(data, 'normal_scale', 1),
          occlusionStrength: _mapNumber(data, 'occlusion_strength', 1),
          specular: _mapNumber(data, 'specular', 1),
          specularColor: data['specular_color']?.toString() ?? '#ffffff',
          ior: _mapNumber(data, 'ior', 1.5),
          clearcoat: _mapNumber(data, 'clearcoat', 0),
          clearcoatRoughness: _mapNumber(data, 'clearcoat_roughness', 0),
          clearcoatNormalScale: _vector2(
            data['clearcoat_normal_scale'],
            Vector2.all(1),
          ),
          sheenColor: data['sheen_color']?.toString() ?? '#000000',
          sheenRoughness: _mapNumber(data, 'sheen_roughness', 0),
          transmission: _mapNumber(data, 'transmission', 0),
          diffuseTransmission: _mapNumber(data, 'diffuse_transmission', 0),
          diffuseTransmissionColor:
              data['diffuse_transmission_color']?.toString() ?? '#ffffff',
          thickness: _mapNumber(data, 'thickness', 0),
          attenuationDistance: _mapNumber(
            data,
            'attenuation_distance',
            double.infinity,
          ),
          attenuationColor: data['attenuation_color']?.toString() ?? '#ffffff',
          dispersion: _mapNumber(data, 'dispersion', 0),
          iridescence: _mapNumber(data, 'iridescence', 0),
          iridescenceIor: _mapNumber(data, 'iridescence_ior', 1.3),
          iridescenceThicknessMinimum: _mapNumber(
            data,
            'iridescence_thickness_minimum',
            100,
          ),
          iridescenceThicknessMaximum: _mapNumber(
            data,
            'iridescence_thickness_maximum',
            400,
          ),
          anisotropy: _mapNumber(data, 'anisotropy', 0),
          anisotropyRotation: _mapNumber(data, 'anisotropy_rotation', 0),
          lightmapIntensity: _mapNumber(data, 'lightmap_intensity', 1),
          lightmapRgbm: data['lightmap_rgbm'] == true,
          spriteBlendMode: _sceneSpriteBlendMode(
            data['sprite_blend_mode']?.toString(),
          ),
          softDepthFade: _mapNumber(data, 'soft_depth_fade', 0),
          cameraNearFade: _mapNumber(data, 'camera_near_fade', 0),
          shadowCatcherMode: _sceneShadowCatcherMode(
            data['shadow_catcher_mode']?.toString(),
          ),
          shadowIntensity: _mapNumber(data, 'shadow_intensity', .8),
          ambientOcclusionStrength: _mapNumber(data, 'ao_strength', .5),
          shadowSoftness: _mapNumber(data, 'shadow_softness', 0),
          shadowFadeStart: _mapNumber(data, 'shadow_fade_start', 0),
          shadowFadeEnd: _mapNumber(data, 'shadow_fade_end', 0),
          shaderEntry: data['shader_entry']?.toString(),
          radianceCubeShaderEntry: data['radiance_cube_shader_entry']
              ?.toString(),
          vertexShaderEntry: data['vertex_shader_entry']?.toString(),
          skinnedVertexShaderEntry: data['skinned_vertex_shader_entry']
              ?.toString(),
          depthVertexShaderEntry: data['depth_vertex_shader_entry']?.toString(),
          shaderPackage: data['shader_package']?.toString(),
          useEnvironment: data['use_environment'] == true,
          isOpaque: data['is_opaque'] != false,
          doubleSided: data['double_sided'] == true,
          depthBias: _mapNumber(data, 'depth_bias', 0),
          cullingMode: switch (data['culling_mode']?.toString()) {
            'none' => SceneCullMode3d.none,
            'front_face' => SceneCullMode3d.frontFace,
            _ => SceneCullMode3d.backFace,
          },
          windingOrder: data['winding_order']?.toString() == 'counter_clockwise'
              ? SceneWindingOrder3d.counterClockwise
              : SceneWindingOrder3d.clockwise,
          sceneInputs: _stringList(data['scene_inputs']).toSet(),
          uniformBlocks: _shaderUniforms(data['uniform_blocks']),
          textures: _sceneTextures(data['textures']),
          parameters: _stringObjectMap(data['parameters']),
          instanceAttributes: _sceneShaderInstanceAttributes(
            data['instance_attributes'],
          ),
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_mesh', (args) {
      engine.world.remove<SceneMesh3d>(_entity(args));
      return null;
    });
    _expose('scene_set_light', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneLight3d(
          kind: _sceneLightKind(data['kind']?.toString()),
          color: data['color']?.toString() ?? '#ffffff',
          intensity: _mapNumber(data, 'intensity', 1),
          range: _mapNumber(data, 'range', 10),
          innerAngle: _mapNumber(data, 'inner_angle', .35),
          outerAngle: _mapNumber(data, 'outer_angle', .65),
          castShadows: data['cast_shadows'] == true,
          width: _mapNumber(data, 'width', 1),
          height: _mapNumber(data, 'height', 1),
          localDirection: _vector3(data['direction'], Vector3(0, 0, 1)),
          falloffExponent: _mapNumber(data, 'falloff_exponent', 2),
          priority: _mapNumber(data, 'priority', 0).toInt(),
          channelMask: _mapNumber(data, 'channel_mask', 0xFF).toInt(),
          shadowCasterChannelMask: _mapNumber(
            data,
            'shadow_caster_channel_mask',
            0xFF,
          ).toInt(),
          cacheStaticShadows: data['cache_static_shadows'] != false,
          shadowFadeRange: _mapNumber(data, 'shadow_fade_range', 2),
          shadowSoftness: _mapNumber(data, 'shadow_softness', .08),
          shadowCascadeCount: _mapNumber(
            data,
            'shadow_cascade_count',
            4,
          ).toInt(),
          shadowMaxDistance: _mapNumber(data, 'shadow_max_distance', 150),
          shadowCascadeSplitLambda: _mapNumber(
            data,
            'shadow_cascade_split_lambda',
            .6,
          ),
          firstCascadeFarBound: (data['first_cascade_far_bound'] as num?)
              ?.toDouble(),
          cascadeOverlap: _mapNumber(data, 'cascade_overlap', 0),
          shadowMapResolution: _mapNumber(
            data,
            'shadow_map_resolution',
            1024,
          ).toInt(),
          shadowNear: _mapNumber(data, 'shadow_near', .1),
          shadowDepthBias: _mapNumber(data, 'shadow_depth_bias', .02),
          shadowNormalBias: _mapNumber(data, 'shadow_normal_bias', .02),
          shadowAmbientStrength: _mapNumber(data, 'shadow_ambient_strength', 0),
          shadowFilter: switch (data['shadow_filter']?.toString()) {
            'fixed_pcf' => SceneDirectionalShadowFilter.fixedPcf,
            'pcss' => SceneDirectionalShadowFilter.pcss,
            'bilinear_pcf' => SceneDirectionalShadowFilter.bilinearPcf,
            _ => SceneDirectionalShadowFilter.rotatedPoisson,
          },
          shadowCasterFaces: switch (data['shadow_caster_faces']?.toString()) {
            'back' => SceneShadowCasterFaces.back,
            'both' => SceneShadowCasterFaces.both,
            _ => SceneShadowCasterFaces.front,
          },
          contactShadows: data['contact_shadows'] == true,
          contactShadowDistance: _mapNumber(
            data,
            'contact_shadow_distance',
            .3,
          ),
          angularRadius: _mapNumber(data, 'angular_radius', .005),
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_light', (args) {
      engine.world.remove<SceneLight3d>(_entity(args));
      return null;
    });
    _expose('scene_set_semantics', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      final actionNames = _stringList(data['actions']);
      _replaceComponent(
        entity,
        SceneSemantics3d(
          label: data['label']?.toString(),
          value: data['value']?.toString(),
          hint: data['hint']?.toString(),
          button: data['button'] == true,
          sortOrder: data['sort_order'] is num
              ? (data['sort_order'] as num).toDouble()
              : null,
          textDirection: switch (data['text_direction']?.toString()) {
            'ltr' => SceneTextDirection.leftToRight,
            'rtl' => SceneTextDirection.rightToLeft,
            _ => SceneTextDirection.ambient,
          },
          occlusionHiding: data['occlusion_hiding'] != false,
          boundsMin: data['bounds_min'] == null
              ? null
              : _vector3(data['bounds_min']),
          boundsMax: data['bounds_max'] == null
              ? null
              : _vector3(data['bounds_max']),
          actions: _sceneSemanticActions(actionNames),
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_semantics', (args) {
      engine.world.remove<SceneSemantics3d>(_entity(args));
      return null;
    });
    _expose('scene_set_camera', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneCamera3d(
          active: data['active'] == true,
          projection: data['projection']?.toString() == 'orthographic'
              ? SceneCameraProjection3d.orthographic
              : SceneCameraProjection3d.perspective,
          fovRadians: _mapNumber(data, 'fov', 1),
          orthographicHeight: _mapNumber(data, 'orthographic_height', 10),
          near: _mapNumber(data, 'near', .05),
          far: _mapNumber(data, 'far', 500),
        ),
      );
      return entity.id;
    });
    _expose('scene_physical_camera_exposure', (args) {
      final data = _stringObjectMap(_argument(args, 0));
      return physicalCameraExposure3d(
        aperture: _mapNumber(data, 'aperture', 16),
        shutterSpeed: _mapNumber(data, 'shutter_speed', 1 / 125),
        iso: _mapNumber(data, 'iso', 100),
      );
    });
    _expose('scene_pick', (args) {
      final options = args.length > 2
          ? _stringObjectMap(_argument(args, 2))
          : const <String, Object?>{};
      final hit = _picking.raycast(
        _vector3(_argument(args, 0)),
        _vector3(_argument(args, 1), Vector3(0, 0, 1)),
        maxDistance: _mapNumber(options, 'max_distance', double.infinity),
        layerMask: _mapNumber(options, 'layer_mask', 0xFFFFFFFF).toInt(),
        includeInvisible: options['include_invisible'] == true,
      );
      return hit == null ? null : _scenePickTable(hit);
    });
    _expose('scene_set_asset', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneAsset3d(
          data['path']?.toString() ?? '',
          kind: data['kind']?.toString() == 'fscene'
              ? SceneAssetKind3d.fscene
              : SceneAssetKind3d.model,
          assetPackage: data['package']?.toString(),
          applyStage: data['apply_stage'] == true,
          streamAllLazySubtrees: data['stream_all_lazy_subtrees'] == true,
          lazySubtrees: [
            for (final value in _objectList(data['lazy_subtrees']))
              value.toString(),
          ],
          modelSource: data['source']?.toString(),
          subtree: data['subtree']?.toString(),
          materialVariant:
              data['material_variant']?.toString() ??
              data['variant']?.toString(),
          animation: data['animation']?.toString(),
          autoPlay: data['auto_play'] != false,
          renderLayer: _mapNumber(data, 'render_layer', 1).toInt(),
          raycastable: data['raycastable'] != false,
          animations: [
            for (final raw in _objectList(data['animations']))
              if (_stringObjectMap(raw) case final animation)
                SceneAnimation3d(
                  animation['name']?.toString() ?? '',
                  playing: animation['playing'] != false,
                  loop: animation['loop'] != false,
                  weight: _mapNumber(animation, 'weight', 1),
                  speed: _mapNumber(animation, 'speed', 1),
                  seekTime: _mapNumber(animation, 'time', 0),
                  seekRevision: animation.containsKey('time') ? 1 : 0,
                ),
          ],
          authoredAnimations: [
            for (final raw in _objectList(data['authored_animations']))
              _sceneAuthoredAnimation(raw),
          ],
          nodeOverrides: _sceneModelNodeOverrides(data['node_overrides']),
        ),
      );
      return entity.id;
    });
    _expose('scene_control_animation', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      final options = _stringObjectMap(_argument(args, 2));
      final asset = engine.world.get<SceneAsset3d>(entity);
      SceneAnimation3d? animation;
      for (final candidate in asset.animations) {
        if (candidate.name == name) animation = candidate;
      }
      animation ??= SceneAnimation3d(name);
      if (!asset.animations.contains(animation)) {
        asset.animations.add(animation);
      }
      if (options.containsKey('playing')) {
        animation.playing = options['playing'] == true;
      }
      if (options.containsKey('loop')) {
        animation.loop = options['loop'] == true;
      }
      if (options.containsKey('weight')) {
        animation.weight = _mapNumber(options, 'weight', animation.weight);
      }
      if (options.containsKey('speed')) {
        animation.speed = _mapNumber(options, 'speed', animation.speed);
      }
      if (options.containsKey('time')) {
        animation.seek(_mapNumber(options, 'time', 0));
      }
      if (options['replay'] == true) animation.replay();
      return _sceneAnimationState(animation);
    });
    _expose('scene_define_animation', (args) {
      final asset = engine.world.get<SceneAsset3d>(_entity(args));
      final data = _stringObjectMap(_argument(args, 1));
      final name = data['name']?.toString() ?? '';
      final previous = asset.authoredAnimations
          .where((animation) => animation.name == name)
          .firstOrNull;
      final definition = _sceneAuthoredAnimation(
        data,
        revision: (previous?.revision ?? -1) + 1,
      );
      asset.authoredAnimations.removeWhere(
        (animation) => animation.name == definition.name,
      );
      asset.authoredAnimations.add(definition);
      return definition.name;
    });
    _expose('scene_remove_defined_animation', (args) {
      final asset = engine.world.get<SceneAsset3d>(_entity(args));
      final name = _string(args, 1);
      asset.authoredAnimations.removeWhere(
        (animation) => animation.name == name,
      );
      return null;
    });
    _expose('scene_remove_animation', (args) {
      final asset = engine.world.get<SceneAsset3d>(_entity(args));
      final name = _string(args, 1);
      asset.animations.removeWhere((animation) => animation.name == name);
      return null;
    });
    _expose('scene_animation_state', (args) {
      final asset = engine.world.get<SceneAsset3d>(_entity(args));
      final name = _string(args, 1);
      for (final animation in asset.animations) {
        if (animation.name == name) return _sceneAnimationState(animation);
      }
      return null;
    });
    _expose('scene_set_model_node', (args) {
      final asset = engine.world.get<SceneAsset3d>(_entity(args));
      final selector = _string(args, 1);
      asset.nodeOverrides[selector] = _sceneModelNodeOverride(
        _stringObjectMap(_argument(args, 2)),
      );
      return selector;
    });
    _expose('scene_remove_model_node_override', (args) {
      final asset = engine.world.get<SceneAsset3d>(_entity(args));
      asset.nodeOverrides.remove(_string(args, 1));
      return null;
    });
    _expose('scene_model_nodes', (args) {
      final registry = engine.resources.maybeGet<SceneModelNodeRegistry>();
      if (registry == null) return const <Object?>[];
      return [
        for (final node in registry.nodes(_entity(args).id))
          _sceneModelNodeState(node),
      ];
    });
    _expose('scene_model_node_state', (args) {
      final registry = engine.resources.maybeGet<SceneModelNodeRegistry>();
      final node = registry?.find(_entity(args).id, _string(args, 1));
      return node == null ? null : _sceneModelNodeState(node);
    });
    _expose('scene_set_material_variant', (args) {
      final entity = _entity(args);
      final asset = engine.world.get<SceneAsset3d>(entity);
      asset.materialVariant = _string(args, 1);
      return _sceneModelVariantState(entity, asset);
    });
    _expose('scene_reset_material_variant', (args) {
      final entity = _entity(args);
      final asset = engine.world.get<SceneAsset3d>(entity);
      asset.materialVariant = null;
      return _sceneModelVariantState(entity, asset);
    });
    _expose('scene_material_variant_state', (args) {
      final entity = _entity(args);
      return _sceneModelVariantState(
        entity,
        engine.world.get<SceneAsset3d>(entity),
      );
    });
    _expose('scene_set_widget_surface', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        SceneWidgetSurface3d(
          slot: data['slot']?.toString() ?? '',
          width: _mapNumber(data, 'width', 320),
          height: _mapNumber(data, 'height', 180),
          pixelRatio: _mapNumber(data, 'pixel_ratio', 1),
          worldHeight: _mapNumber(data, 'world_height', 1),
          updatePolicy: switch (data['update']?.toString()) {
            'manual' => SceneWidgetUpdatePolicy.manual,
            'interval' => SceneWidgetUpdatePolicy.interval,
            _ => SceneWidgetUpdatePolicy.everyFrame,
          },
          updateInterval: Duration(
            milliseconds: (_mapNumber(data, 'interval_seconds', .1) * 1000)
                .round()
                .clamp(1, 3600000),
          ),
          input: data['input']?.toString() == 'manual'
              ? SceneWidgetInput.manual
              : SceneWidgetInput.automatic,
          occlusionHiding: data['occlusion_hiding'] == true,
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_widget_surface', (args) {
      engine.world.remove<SceneWidgetSurface3d>(_entity(args));
      return null;
    });
    _expose('scene_set_splat', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        SceneSplat3d(
          asset: data['asset']?.toString() ?? '',
          opacity: _mapNumber(data, 'opacity', 1),
          scale: _mapNumber(data, 'splat_scale', 1),
          tint: _vector4(data['tint'], Vector4.all(1)),
          shDegree: _mapNumber(data, 'sh_degree', 2).round().clamp(0, 3),
          antialiased: data['antialiased'] != false,
          cropTransform: data['crop'] == null
              ? null
              : _sceneTransform(data['crop']),
          cropMode: data['crop_mode']?.toString() == 'exclude'
              ? SceneSplatCropMode.exclude
              : SceneSplatCropMode.include,
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_splat', (args) {
      engine.world.remove<SceneSplat3d>(_entity(args));
      return null;
    });
    _expose('scene_set_line_segments', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        SceneLineSegments3d(
          segments: _sceneLineSegments(data['segments']),
          width: _mapNumber(data, 'width', .02),
          normalOffset: _mapNumber(data, 'normal_offset', 0),
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_update_line_segments', (args) {
      final entity = _entity(args);
      engine.world
          .get<SceneLineSegments3d>(entity)
          .replaceSegments(_sceneLineSegments(_argument(args, 1)));
      return entity.id;
    });
    _expose('scene_set_polyline', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      final widths = data['vertex_widths'] == null
          ? null
          : [
              for (final value in _objectList(data['vertex_widths']))
                (value as num).toDouble(),
            ];
      final colors = data['vertex_colors'] == null
          ? null
          : [
              for (final value in _objectList(data['vertex_colors']))
                _vector4(value),
            ];
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        ScenePolyline3d(
          points: [
            for (final value in _objectList(data['points'])) _vector3(value),
          ],
          width: _mapNumber(data, 'width', 8),
          widthMode: data['width_mode']?.toString() == 'world_units'
              ? ScenePolylineWidthMode.worldUnits
              : ScenePolylineWidthMode.screenPixels,
          cap: data['cap']?.toString() == 'round'
              ? ScenePolylineCap.round
              : ScenePolylineCap.butt,
          dashLength: (data['dash_length'] as num?)?.toDouble(),
          gapLength: (data['gap_length'] as num?)?.toDouble(),
          dashCap: data['dash_cap']?.toString() == 'round'
              ? ScenePolylineCap.round
              : ScenePolylineCap.butt,
          vertexWidths: widths,
          vertexColors: colors,
          drawStart: _mapNumber(data, 'draw_start', 0),
          drawEnd: _mapNumber(data, 'draw_end', 1),
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_update_polyline', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      final polyline = engine.world.get<ScenePolyline3d>(entity);
      if (data['points'] != null) {
        polyline.replacePoints(
          [for (final value in _objectList(data['points'])) _vector3(value)],
          widths: data['vertex_widths'] == null
              ? null
              : [
                  for (final value in _objectList(data['vertex_widths']))
                    (value as num).toDouble(),
                ],
          colors: data['vertex_colors'] == null
              ? null
              : [
                  for (final value in _objectList(data['vertex_colors']))
                    _vector4(value),
                ],
        );
      }
      if (data['draw_start'] case final num value) {
        polyline.drawStart = value.toDouble();
      }
      if (data['draw_end'] case final num value) {
        polyline.drawEnd = value.toDouble();
      }
      if (data['visible'] case final bool value) polyline.visible = value;
      return entity.id;
    });
    _expose('scene_set_highlight', (args) {
      final entity = _entity(args);
      final color = _vector4(_argument(args, 1), Vector4(0, 1, 1, 1));
      _replaceComponent(entity, SceneHighlight3d(color: color.storage));
      return entity.id;
    });
    _expose('scene_remove_highlight', (args) {
      engine.world.remove<SceneHighlight3d>(_entity(args));
      return null;
    });
    _expose('scene_set_render_view', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      final view = SceneRenderView3d(
        target: data['target']?.toString(),
        targetWidth: _mapNumber(data, 'target_width', 512).round(),
        targetHeight: _mapNumber(data, 'target_height', 512).round(),
        targetFilter: data['target_filter']?.toString() == 'nearest'
            ? SceneTextureFilter3d.nearest
            : SceneTextureFilter3d.linear,
        targetAddressMode: switch (data['target_wrap']?.toString()) {
          'repeat' => SceneTextureAddressMode3d.repeat,
          'mirror' => SceneTextureAddressMode3d.mirrorRepeat,
          _ => SceneTextureAddressMode3d.clampToEdge,
        },
        updatePolicy: switch (data['update']?.toString()) {
          'manual' => SceneRenderUpdatePolicy.manual,
          'interval' => SceneRenderUpdatePolicy.interval,
          _ => SceneRenderUpdatePolicy.everyFrame,
        },
        updateInterval: Duration(
          milliseconds: (_mapNumber(data, 'interval_seconds', .1) * 1000)
              .round()
              .clamp(1, 3600000),
        ),
        viewportX: _mapNumber(data, 'viewport_x', 0),
        viewportY: _mapNumber(data, 'viewport_y', 0),
        viewportWidth: _mapNumber(data, 'viewport_width', 1),
        viewportHeight: _mapNumber(data, 'viewport_height', 1),
        layerMask: _mapNumber(data, 'layer_mask', -1).round(),
        order: _mapNumber(data, 'order', 0).round(),
        antiAliasing: _sceneAntiAliasing(data['anti_aliasing']?.toString()),
        renderScale: data['render_scale'] is num
            ? (data['render_scale'] as num).toDouble()
            : null,
        filterQuality: _sceneFilterQuality(data['filter_quality']?.toString()),
        cullingPlanes: _sceneCullingPlanes(data['culling_planes']),
      );
      view.requestRevision =
          engine.world.maybeGet<SceneRenderView3d>(entity)?.requestRevision ??
          0;
      _replaceComponent(entity, view);
      return entity.id;
    });
    _expose('scene_set_renderer', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneRenderer3d(
          antiAliasing: _sceneAntiAliasing(data['anti_aliasing']?.toString()),
          renderScale: _mapNumber(data, 'render_scale', 1),
          filterQuality: _sceneFilterQuality(
            data['filter_quality']?.toString(),
          ),
        ),
      );
      return entity.id;
    });
    _expose('scene_remove_renderer', (args) {
      engine.world.remove<SceneRenderer3d>(_entity(args));
      return null;
    });
    _expose('scene_request_render_target', (args) {
      final entity = _entity(args);
      engine.world.get<SceneRenderView3d>(entity).requestRevision++;
      return entity.id;
    });
    _expose('render_capture_graph', (args) async {
      final diagnostics = engine.resources.get<SceneRenderDiagnostics>();
      final data = _stringObjectMap(_argument(args, 0));
      final thumbnail = data['thumbnail_max_dimension'];
      final keys = data['only_keys'] == null
          ? null
          : _stringList(data['only_keys']).toSet();
      final capture = await diagnostics.capture(
        SceneRenderGraphRequest(
          viewIndex: _mapNumber(data, 'view_index', 0).round(),
          captureImages: data['capture_images'] == true,
          thumbnailMaxDimension: thumbnail is num
              ? (thumbnail <= 0 ? null : thumbnail.round())
              : 256,
          fullResolution: data['full_resolution'] == true,
          onlyKeys: keys,
          timeout: Duration(
            milliseconds: (_mapNumber(data, 'timeout_seconds', 5) * 1000)
                .round(),
          ),
        ),
      );
      return Value.wrap(_renderGraphCaptureValue(capture));
    });
    _expose('render_latest_capture', (args) {
      final capture = engine.resources
          .maybeGet<SceneRenderDiagnostics>()
          ?.latest;
      return capture == null
          ? null
          : Value.wrap(_renderGraphCaptureValue(capture));
    });
    _expose('render_capture_state', (args) {
      final diagnostics = engine.resources.maybeGet<SceneRenderDiagnostics>();
      return Value.wrap(<String, Object?>{
        'available': diagnostics != null,
        'capturing': diagnostics?.capturing ?? false,
        'revision': diagnostics?.revision ?? 0,
        'has_capture': diagnostics?.latest != null,
        'error': diagnostics?.lastError?.toString(),
      });
    });
    _expose('scene_set_particles', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      if (engine.world.has<SceneMeshParticle3d>(entity)) {
        engine.world.remove<SceneMeshParticle3d>(entity);
      }
      _replaceComponent(entity, _sceneParticle(data));
      return entity.id;
    });
    _expose('scene_set_mesh_particles', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      if (engine.world.has<SceneParticle3d>(entity)) {
        engine.world.remove<SceneParticle3d>(entity);
      }
      final geometryNames = _stringList(data['geometries']);
      _replaceComponent(
        entity,
        SceneMeshParticle3d(
          particle: _sceneParticle(data),
          geometries: [
            if (geometryNames.isEmpty)
              ScenePrimitive.icosphere
            else
              for (final primitive in geometryNames) _scenePrimitive(primitive),
          ],
          facing: data['facing']?.toString() == 'velocity_aligned'
              ? SceneMeshParticleFacing.velocityAligned
              : SceneMeshParticleFacing.tumble,
          paused: data['paused'] == true,
        ),
      );
      return entity.id;
    });
    _expose('scene_set_mesh_particles_paused', (args) {
      final entity = _entity(args);
      engine.world.get<SceneMeshParticle3d>(entity).paused =
          _argument(args, 1) == true;
      return entity.id;
    });
    _expose('scene_set_trail', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      final previous = engine.world.maybeGet<SceneTrail3d>(entity);
      final trail = SceneTrail3d(
        width: _mapNumber(data, 'width', .25),
        lifetime: _mapNumber(data, 'lifetime', .6),
        minVertexDistance: _mapNumber(data, 'min_vertex_distance', .05),
        maxPoints: _mapNumber(data, 'max_points', 48).toInt().clamp(2, 4096),
        emitting: data['emitting'] != false,
      );
      trail.clearRevision = previous?.clearRevision ?? 0;
      _replaceComponent(entity, trail);
      return entity.id;
    });
    _expose('scene_set_trail_emitting', (args) {
      final entity = _entity(args);
      engine.world.get<SceneTrail3d>(entity).emitting =
          _argument(args, 1) == true;
      return entity.id;
    });
    _expose('scene_clear_trail', (args) {
      final entity = _entity(args);
      engine.world.get<SceneTrail3d>(entity).clearRevision++;
      return entity.id;
    });
    _expose('scene_set_instances', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _removePrimaryGeometry(entity);
      final batch = SceneInstancedMesh3d(
        mesh: SceneMesh3d(
          primitive: _scenePrimitive(data['primitive']?.toString()),
          width: _mapNumber(data, 'width', 1),
          height: _mapNumber(data, 'height', 1),
          depth: _mapNumber(data, 'depth', 1),
          visible: data['visible'] != false,
          castShadows: data['cast_shadows'] != false,
          receiveShadows: data['receive_shadows'] != false,
          renderLayer: _mapNumber(data, 'render_layer', 1).toInt(),
        ),
        instances: _sceneInstances(data['instances']),
        cullInstances: data['cull_instances'] == true,
        sortTransparentInstances: data['sort_transparent_instances'] != false,
      );
      _replaceComponent(entity, batch);
      return entity.id;
    });
    _expose('scene_set_lod', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _removePrimaryGeometry(entity);
      final levels = <SceneLodLevel3d>[
        for (final raw in _objectList(data['levels']))
          () {
            final level = _stringObjectMap(raw);
            return SceneLodLevel3d(
              primitive: _scenePrimitive(level['primitive']?.toString()),
              screenSize: _mapNumber(level, 'screen_size', 0),
            );
          }(),
      ];
      _replaceComponent(
        entity,
        SceneLod3d(
          levels: levels,
          width: _mapNumber(data, 'width', 1),
          height: _mapNumber(data, 'height', 1),
          depth: _mapNumber(data, 'depth', 1),
          lodBias: _mapNumber(data, 'lod_bias', 1),
          hysteresis: _mapNumber(data, 'hysteresis', .1),
          blendRange: _mapNumber(data, 'blend_range', 0),
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_set_lod_settings', (args) {
      final entity = _entity(args);
      final lod = engine.world.get<SceneLod3d>(entity);
      lod
        ..lodBias = (_argument(args, 1) as num).toDouble()
        ..blendRange = (_argument(args, 2) as num).toDouble();
      return entity.id;
    });
    _expose('scene_set_billboards', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _removePrimaryGeometry(entity);
      final instances = _sceneBillboardInstances(data['instances']);
      final requestedCapacity = _mapNumber(
        data,
        'max_instances',
        instances.length > 256 ? instances.length.toDouble() : 256,
      ).toInt();
      _replaceComponent(
        entity,
        SceneBillboardBatch3d(
          instances: instances,
          capacity: requestedCapacity,
          facing: switch (data['facing']?.toString()) {
            'axis_locked' => SceneBillboardFacing.axisLocked,
            'velocity_stretched' => SceneBillboardFacing.velocityStretched,
            _ => SceneBillboardFacing.spherical,
          },
          worldUp: _vector3(data['world_up'], Vector3(0, 1, 0)),
          flipbookColumns: _mapNumber(data, 'flipbook_columns', 1).toInt(),
          flipbookRows: _mapNumber(data, 'flipbook_rows', 1).toInt(),
          flipbookBlend: data['flipbook_blend'] == true,
          velocityStretch: _mapNumber(data, 'velocity_stretch', 0),
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_update_billboards', (args) {
      final entity = _entity(args);
      engine.world
          .get<SceneBillboardBatch3d>(entity)
          .replaceInstances(_sceneBillboardInstances(_argument(args, 1)));
      return entity.id;
    });
    _expose('scene_set_swept', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _removePrimaryGeometry(entity);
      _replaceComponent(
        entity,
        SceneSweptGeometry3d(
          kind: switch (data['kind']?.toString()) {
            'tube' => SceneSweptGeometryKind.tube,
            'extrude' => SceneSweptGeometryKind.extrude,
            _ => SceneSweptGeometryKind.ribbon,
          },
          pathKind: switch (data['path_kind']?.toString()) {
            'catmull_rom' => ScenePathKind.catmullRom,
            'bezier' => ScenePathKind.bezier,
            _ => ScenePathKind.polyline,
          },
          points: _scenePoints(data['points']),
          width: _mapNumber(data, 'width', 1),
          radius: _mapNumber(data, 'radius', .5),
          profile: _sceneProfile(data['profile']),
          stations: _mapNumber(data, 'stations', 64).toInt(),
          radialSegments: _mapNumber(data, 'radial_segments', 12).toInt(),
          caps: data['caps'] != false,
          ribbonAlignment: data['alignment']?.toString() == 'path'
              ? SceneRibbonAlignment.path
              : SceneRibbonAlignment.ground,
          up: _vector3(data['up'], Vector3(0, 1, 0)),
          visible: data['visible'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_update_swept_path', (args) {
      final entity = _entity(args);
      engine.world
          .get<SceneSweptGeometry3d>(entity)
          .replacePath(_scenePoints(_argument(args, 1)));
      return entity.id;
    });
    _expose('scene_define_path', (args) {
      final name = _argument(args, 0).toString();
      final data = _stringObjectMap(_argument(args, 1));
      return _pathState(
        _paths.define(name, switch (data['kind']?.toString()) {
          'catmull_rom' => ScenePathKind.catmullRom,
          'bezier' => ScenePathKind.bezier,
          _ => ScenePathKind.polyline,
        }, _scenePoints(data['points'])),
      );
    });
    _expose('scene_remove_path', (args) {
      return _paths.remove(_argument(args, 0).toString());
    });
    _expose('scene_paths', (args) {
      return _paths.names.toList()..sort();
    });
    _expose('scene_path_state', (args) {
      return _pathState(_paths.get(_argument(args, 0).toString()));
    });
    _expose('scene_path_position', (args) {
      final path = _paths.get(_argument(args, 0).toString()).path;
      final value = (_argument(args, 1) as num).toDouble();
      final byDistance = args.length > 2 && args[2] == true;
      return _vectorTable(
        byDistance ? path.positionAtDistance(value) : path.positionAt(value),
      );
    });
    _expose('scene_path_frame', (args) {
      final path = _paths.get(_argument(args, 0).toString()).path;
      final value = (_argument(args, 1) as num).toDouble();
      final byDistance = args.length > 2 && args[2] == true;
      final frame = byDistance
          ? path.frameAtDistance(value)
          : path.frameAt(value);
      return {
        'position': _vectorTable(frame.position),
        'tangent': _vectorTable(frame.tangent),
        'normal': _vectorTable(frame.normal),
        'binormal': _vectorTable(frame.binormal),
      };
    });
    _expose('scene_sample_path', (args) {
      final path = _paths.get(_argument(args, 0).toString()).path;
      final count = (_argument(args, 1) as num).toInt();
      final evenlySpaced = args.length <= 2 || args[2] != false;
      return [
        for (final point in path.sample(count, evenlySpaced: evenlySpaced))
          _vectorTable(point),
      ];
    });
    _expose('scene_update_instances', (args) {
      final entity = _entity(args);
      engine.world
          .get<SceneInstancedMesh3d>(entity)
          .replaceInstances(_sceneInstances(_argument(args, 1)));
      return entity.id;
    });
    _expose('scene_set_environment', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(entity, _sceneEnvironment(data));
      return entity.id;
    });
    _expose('scene_reset_auto_exposure', (args) {
      final entity = _entity(args);
      engine.world
          .get<SceneEnvironment3d>(entity)
          .autoExposureSettings
          .resetRevision++;
      return entity.id;
    });
    _expose('scene_invalidate_sky', (args) {
      final entity = _entity(args);
      engine.world
          .get<SceneEnvironment3d>(entity)
          .skySettings
          .invalidationRevision++;
      return entity.id;
    });
    _expose('scene_set_environment_volume', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      final settings = _stringObjectMap(data['settings'] ?? data);
      _replaceComponent(
        entity,
        SceneEnvironmentVolume3d(
          settings: _sceneEnvironment(settings),
          shape: data['shape']?.toString() == 'sphere'
              ? SceneVolumeShape.sphere
              : SceneVolumeShape.box,
          extents: _vector3(data['extents'], Vector3.all(5)),
          radius: _mapNumber(data, 'radius', 5),
          blendDistance: _mapNumber(data, 'blend_distance', 1),
          priority: _mapNumber(data, 'priority', 0),
          weight: _mapNumber(data, 'weight', 1),
        ),
      );
      return entity.id;
    });
    _expose('scene_set_reflection_probe', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        SceneReflectionProbe3d(
          extents: _vector3(data['extents'], Vector3.all(5)),
          blendDistance: _mapNumber(data, 'blend_distance', 1),
          priority: _mapNumber(data, 'priority', 10),
          weight: _mapNumber(data, 'weight', 1),
          faceResolution: _mapNumber(data, 'face_resolution', 128).toInt(),
          captureOnActivate: data['capture_on_activate'] != false,
        ),
      );
      return entity.id;
    });
    _expose('scene_request_reflection_capture', (args) {
      final entity = _entity(args);
      engine.world.get<SceneReflectionProbe3d>(entity).captureRevision++;
      return entity.id;
    });
    _expose('scene_set_planar_reflector', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        ScenePlanarReflector3d(
          resolutionScale: _mapNumber(data, 'resolution_scale', .5),
          layerMask: _mapNumber(data, 'layer_mask', 0xFFFFFFFF).toInt(),
          reflectionGroupId: _mapNumber(
            data,
            'reflection_group_id',
            -1,
          ).toInt(),
          clipBias: _mapNumber(data, 'clip_bias', .001),
          localNormal: _vector3(data['local_normal'], Vector3(0, 1, 0)),
        ),
      );
      return entity.id;
    });
    _expose('scene_set_irradiance_volume', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        SceneIrradianceVolume3d(
          extents: _vector3(data['extents'], Vector3.all(10)),
          resolution: _vector3(data['resolution'], Vector3(16, 8, 16)),
          priority: _mapNumber(data, 'priority', 0),
          intensity: (data['intensity'] as num?)?.toDouble(),
          hysteresis: (data['hysteresis'] as num?)?.toDouble(),
          visibility: (data['visibility'] as num?)?.toDouble(),
          bakeSource: data['bake_source']?.toString(),
        ),
      );
      return entity.id;
    });
    _expose('scene_invalidate_irradiance', (args) {
      final entity = _entity(args);
      engine.world.get<SceneIrradianceVolume3d>(entity).invalidationRevision++;
      return entity.id;
    });
    _expose('scene_evaluate_diffuse_sh', (args) {
      final coefficients = [
        for (final value in _objectList(_argument(args, 0))) _vector3(value),
      ];
      return _vectorTable(
        flutter_scene.evaluateDiffuseSphericalHarmonics(
          coefficients,
          _vector3(_argument(args, 1)),
        ),
      );
    });
    _expose('scene_describe_diffuse_sh', (args) {
      final coefficients = [
        for (final value in _objectList(_argument(args, 0))) _vector3(value),
      ];
      final summary = flutter_scene.describeDiffuseSphericalHarmonics(
        coefficients,
        directionCount: args.length > 1 ? _number(args, 1).round() : 512,
      );
      return <String, Object?>{
        'mean': _vectorTable(summary.mean),
        'minimum': _vectorTable(summary.minimum),
        'maximum': _vectorTable(summary.maximum),
        'negative_fraction': summary.negativeFraction,
        'constant_deviation': summary.constantDeviation,
      };
    });
    _expose('physics_set_body', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        PhysicsBody3d(
          kind: switch (data['kind']?.toString()) {
            'dynamic' => scene_physics.BodyType.dynamic_,
            'kinematic' => scene_physics.BodyType.kinematic,
            _ => scene_physics.BodyType.fixed,
          },
          mass: data['mass'] is num ? (data['mass'] as num).toDouble() : null,
          linearVelocity: _vector3(data['velocity']),
          angularVelocity: _vector3(data['angular_velocity']),
          linearDamping: _mapNumber(data, 'linear_damping', 0),
          angularDamping: _mapNumber(data, 'angular_damping', 0),
          gravityScale: _mapNumber(data, 'gravity_scale', 1),
          continuousCollisionDetection: data['ccd'] == true,
          linearAxisFactor: _vector3(
            data['linear_axis_factor'],
            Vector3.all(1),
          ),
          angularAxisFactor: _vector3(
            data['angular_axis_factor'],
            Vector3.all(1),
          ),
        ),
      );
      return entity.id;
    });
    _expose('physics_set_collider', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      final shape = _physicsShape(
        data['geometry'] == null ? data : _stringObjectMap(data['geometry']),
      );
      final offset = _vector3(data['offset']);
      final rotation = _vector3(data['rotation']);
      _replaceComponent(
        entity,
        PhysicsCollider3d(
          shape: shape,
          material: scene_physics.PhysicsMaterial(
            friction: _mapNumber(data, 'friction', .5),
            restitution: _mapNumber(data, 'restitution', 0),
            density: _mapNumber(data, 'density', 1),
            frictionCombine: _physicsCombineRule(data['friction_combine']),
            restitutionCombine: _physicsCombineRule(
              data['restitution_combine'],
            ),
          ),
          isTrigger: data['trigger'] == true,
          localPose: Matrix4.compose(
            offset,
            Quaternion.euler(rotation.y, rotation.x, rotation.z),
            Vector3.all(1),
          ),
          layer: _mapNumber(data, 'layer', 0xFFFFFFFF).toInt(),
          mask: _mapNumber(data, 'mask', 0xFFFFFFFF).toInt(),
        ),
      );
      return entity.id;
    });
    _expose('physics_remove', (args) {
      final entity = _entity(args);
      engine.world
        ..remove<PhysicsCollider3d>(entity)
        ..remove<PhysicsBody3d>(entity)
        ..remove<PhysicsJoint3d>(entity)
        ..remove<PhysicsCharacterController3d>(entity);
      return null;
    });
    _expose('physics_raycast', (args) {
      final options = args.length > 2
          ? _stringObjectMap(_argument(args, 2))
          : const <String, Object?>{};
      final hit = _physics.raycast(
        _vector3(_argument(args, 0)),
        _vector3(_argument(args, 1), Vector3(0, 0, 1)),
        maxDistance: _mapNumber(options, 'max_distance', double.infinity),
        layerMask: _mapNumber(options, 'layer_mask', 0xFFFFFFFF).toInt(),
        includeTriggers: options['include_triggers'] == true,
      );
      if (hit == null) return null;
      return {
        'entity': hit.entity.id,
        'point': _vectorTable(hit.point),
        'normal': _vectorTable(hit.normal),
        'distance': hit.distance,
      };
    });
    _expose('physics_overlap_sphere', (args) {
      final options = args.length > 2
          ? _stringObjectMap(_argument(args, 2))
          : const <String, Object?>{};
      return _physics
          .overlapSphere(
            _vector3(_argument(args, 0)),
            _number(args, 1),
            layerMask: _mapNumber(options, 'layer_mask', 0xFFFFFFFF).toInt(),
            includeTriggers: options['include_triggers'] == true,
          )
          .map((entity) => entity.id)
          .toList(growable: false);
    });
    _expose('physics_overlap_box', (args) {
      final options = args.length > 2
          ? _stringObjectMap(_argument(args, 2))
          : const <String, Object?>{};
      return _physics
          .overlapBox(
            _vector3(_argument(args, 0)),
            _vector3(_argument(args, 1), Vector3.all(.5)),
            rotation: _quaternion(options['rotation']),
            layerMask: _mapNumber(options, 'layer_mask', 0xFFFFFFFF).toInt(),
            includeTriggers: options['include_triggers'] == true,
          )
          .map((entity) => entity.id)
          .toList(growable: false);
    });
    _expose('physics_shape_cast', (args) {
      final options = args.length > 4
          ? _stringObjectMap(_argument(args, 4))
          : const <String, Object?>{};
      final hit = _physics.shapeCast(
        _physicsShape(_stringObjectMap(_argument(args, 0))),
        Matrix4.translation(_vector3(_argument(args, 1))),
        _vector3(_argument(args, 2), Vector3(0, 0, 1)),
        _number(args, 3),
        layerMask: _mapNumber(options, 'layer_mask', 0xFFFFFFFF).toInt(),
        includeTriggers: options['include_triggers'] == true,
      );
      return hit == null ? null : _physicsHitTable(hit);
    });
    _expose('physics_set_joint', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      final connected = data['connected_entity'];
      _replaceComponent(
        entity,
        PhysicsJoint3d(
          kind: switch (data['kind']?.toString()) {
            'spherical' => PhysicsJointKind.spherical,
            'revolute' => PhysicsJointKind.revolute,
            'prismatic' => PhysicsJointKind.prismatic,
            'generic' => PhysicsJointKind.generic,
            _ => PhysicsJointKind.fixed,
          },
          connectedEntity: connected is num ? Entity(connected.toInt()) : null,
          localAnchor: _vector3(data['local_anchor']),
          connectedAnchor: _vector3(data['connected_anchor']),
          axis: _vector3(data['axis'], Vector3(1, 0, 0)),
          localBasis: _quaternion(data['local_basis']),
          connectedBasis: _quaternion(data['connected_basis']),
          axes: _physicsJointAxes(data['axes']),
          lowerLimit: (data['lower_limit'] as num?)?.toDouble(),
          upperLimit: (data['upper_limit'] as num?)?.toDouble(),
          motorTargetVelocity: (data['motor_velocity'] as num?)?.toDouble(),
          motorMaxForce: (data['motor_max_force'] as num?)?.toDouble(),
          collisionsEnabled: data['collisions_enabled'] == true,
        ),
      );
      return entity.id;
    });
    _expose('physics_set_character', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        PhysicsCharacterController3d(
          up: _vector3(data['up'], Vector3(0, 1, 0)),
          offset: _mapNumber(data, 'offset', .01),
          slide: data['slide'] != false,
          maxSlopeClimbAngle: _mapNumber(
            data,
            'max_slope_climb_angle',
            .7853981633974483,
          ),
          minSlopeSlideAngle: _mapNumber(
            data,
            'min_slope_slide_angle',
            .7853981633974483,
          ),
          snapToGround: data['snap_to_ground'] == false
              ? null
              : _mapNumber(data, 'snap_to_ground', .1),
          autostep: data['autostep'] == true,
          autostepMaxHeight: _mapNumber(data, 'autostep_max_height', .3),
          autostepMinWidth: _mapNumber(data, 'autostep_min_width', .1),
          autostepIncludeDynamicBodies: data['autostep_dynamic'] != false,
          mass: _mapNumber(data, 'mass', 0),
        ),
      );
      return entity.id;
    });
    _expose('physics_move_character', (args) {
      engine.world
          .get<PhysicsCharacterController3d>(_entity(args))
          .desiredTranslation
          .add(_vector3(_argument(args, 1)));
      return null;
    });
    _expose('physics_character_state', (args) {
      final controller = engine.world.get<PhysicsCharacterController3d>(
        _entity(args),
      );
      return {
        'grounded': controller.grounded,
        'sliding_down_slope': controller.slidingDownSlope,
      };
    });
    _expose('physics_contact_events', (args) {
      final records = _physics.contactsSince(_physicsContactCursor);
      if (records.isNotEmpty) _physicsContactCursor = records.last.sequence;
      return records
          .map(
            (record) => {
              'sequence': record.sequence,
              'phase': record.event.phase.name,
              'entity_a': record.event.entityA.id,
              'entity_b': record.event.entityB.id,
              'contacts': [
                for (final contact in record.event.contacts)
                  {
                    'position': _vectorTable(contact.worldPosition),
                    'normal': _vectorTable(contact.worldNormal),
                    'impulse': contact.impulse,
                    'separation': contact.separation,
                  },
              ],
            },
          )
          .toList(growable: false);
    });
    _expose('physics_set_velocity', (args) {
      _physics.setLinearVelocity(_entity(args), _vector3(_argument(args, 1)));
      return null;
    });
    _expose('physics_apply_impulse', (args) {
      _physics.applyImpulse(_entity(args), _vector3(_argument(args, 1)));
      return null;
    });
    _expose('physics_apply_force', (args) {
      _physics.applyForce(_entity(args), _vector3(_argument(args, 1)));
      return null;
    });
    _expose('camera_set_controller', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      final targetEntity = data['target_entity'];
      _replaceComponent(
        entity,
        SceneCameraController3d(
          kind: switch (data['kind']?.toString()) {
            'fly' => SceneCameraControllerKind.fly,
            'follow' => SceneCameraControllerKind.follow,
            _ => SceneCameraControllerKind.orbit,
          },
          targetEntity: targetEntity is num
              ? Entity(targetEntity.toInt())
              : null,
          target: _vector3(data['target']),
          distance: _mapNumber(data, 'distance', 6),
          yaw: _mapNumber(data, 'yaw', 0),
          pitch: _mapNumber(data, 'pitch', .3),
          minDistance: _mapNumber(data, 'min_distance', .1),
          maxDistance: _mapNumber(data, 'max_distance', double.infinity),
          minPitch: _mapNumber(data, 'min_pitch', -1.5),
          maxPitch: _mapNumber(data, 'max_pitch', 1.5),
          lookHeight: _mapNumber(data, 'look_height', 0),
          moveSpeed: _mapNumber(data, 'move_speed', 5),
          boostMultiplier: _mapNumber(data, 'boost_multiplier', 4),
          smoothing: _mapNumber(data, 'smoothing', .12),
          movementSmoothing: _mapNumber(data, 'movement_smoothing', 0),
          moveVertical: data['move_vertical'] != false,
          enabled: data['enabled'] != false,
        ),
      );
      return entity.id;
    });
    _expose('camera_set_action_map', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _replaceComponent(
        entity,
        SceneCameraActionMap3d(
          moveLeft: data['move_left']?.toString() ?? 'camera_left',
          moveRight: data['move_right']?.toString() ?? 'camera_right',
          moveDown: data['move_down']?.toString() ?? 'camera_down',
          moveUp: data['move_up']?.toString() ?? 'camera_up',
          moveForward: data['move_forward']?.toString() ?? 'camera_forward',
          moveBack: data['move_back']?.toString() ?? 'camera_back',
          lookHorizontal:
              data['look_horizontal']?.toString() ?? 'camera_look_x',
          lookVertical: data['look_vertical']?.toString() ?? 'camera_look_y',
          panHorizontal: data['pan_horizontal']?.toString() ?? 'camera_pan_x',
          panVertical: data['pan_vertical']?.toString() ?? 'camera_pan_y',
          dollyIn: data['dolly_in']?.toString() ?? 'camera_dolly_in',
          dollyOut: data['dolly_out']?.toString() ?? 'camera_dolly_out',
          dollyAnalog: data['dolly']?.toString() ?? 'camera_dolly',
          boost: data['boost']?.toString() ?? 'camera_boost',
          lookSpeed: _mapNumber(data, 'look_speed', 2.4),
          panSpeed: _mapNumber(data, 'pan_speed', 1),
          dollySpeed: _mapNumber(data, 'dolly_speed', 2),
          enabled: data['enabled'] != false,
        ),
      );
      return entity.id;
    });
    _expose('camera_look', (args) {
      engine.world
          .get<SceneCameraController3d>(_entity(args))
          .lookIntent
          .add(Vector2(_number(args, 1), _number(args, 2)));
      return null;
    });
    _expose('camera_move', (args) {
      final controller = engine.world.get<SceneCameraController3d>(
        _entity(args),
      );
      controller
        ..moveIntent.add(_vector3(_argument(args, 1)))
        ..boost = args.length > 2 && _argument(args, 2) == true;
      return null;
    });
    _expose('camera_dolly', (args) {
      engine.world.get<SceneCameraController3d>(_entity(args)).dollyIntent +=
          _number(args, 1);
      return null;
    });
    _expose('camera_pan', (args) {
      engine.world
          .get<SceneCameraController3d>(_entity(args))
          .panIntent
          .add(Vector2(_number(args, 1), _number(args, 2)));
      return null;
    });
    _expose('camera_set_target', (args) {
      final controller = engine.world.get<SceneCameraController3d>(
        _entity(args),
      );
      final target = _deepUnwrap(_argument(args, 1));
      if (target is num) {
        controller.targetEntity = Entity(target.toInt());
      } else {
        controller
          ..targetEntity = null
          ..target.setFrom(_vector3(target));
      }
      return null;
    });
    _expose('pointer_point', (args) {
      final options = args.length > 3
          ? _stringObjectMap(_argument(args, 3))
          : const <String, Object?>{};
      final hit = _pointers.pointAlong(
        (_argument(args, 0) as num).toInt(),
        _vector3(_argument(args, 1)),
        _vector3(_argument(args, 2), Vector3(0, 0, 1)),
        layerMask: _mapNumber(options, 'layer_mask', 0xFFFFFFFF).toInt(),
        interactionMask: _mapNumber(
          options,
          'interaction_mask',
          0xFFFFFFFF,
        ).toInt(),
        maxDistance: _mapNumber(options, 'max_distance', double.infinity),
      );
      return hit == null ? null : _scenePickTable(hit);
    });
    _expose('pointer_press', (args) {
      _pointers.press((_argument(args, 0) as num).toInt());
      return null;
    });
    _expose('pointer_release', (args) {
      _pointers.release((_argument(args, 0) as num).toInt());
      return null;
    });
    _expose('pointer_cancel', (args) {
      _pointers.cancel((_argument(args, 0) as num).toInt());
      return null;
    });
    _expose('pointer_scroll', (args) {
      _pointers.scroll(
        (_argument(args, 0) as num).toInt(),
        _vector2(_argument(args, 1)),
      );
      return null;
    });
    _expose('pointer_remove', (args) {
      _pointers.remove((_argument(args, 0) as num).toInt());
      return null;
    });
    _expose('pointer_events', (args) {
      final events = _pointers.eventsSince(_pointerEventCursor);
      if (events.isNotEmpty) _pointerEventCursor = events.last.sequence;
      return [
        for (final event in events)
          {
            'sequence': event.sequence,
            'pointer': event.pointer,
            'phase': event.phase.name,
            'hit': event.hit == null ? null : _scenePickTable(event.hit!),
            'scroll': {'x': event.scroll.x, 'y': event.scroll.y},
          },
      ];
    });
    _expose('asset_load_text', (args) {
      final handle = _assets.load<TextAsset>(_string(args, 0));
      _luaTextAssets[handle.id] = handle;
      return handle.id;
    });
    _expose('asset_state', (args) {
      final handle = _textAssetHandle(args);
      return switch (_assets.state(handle)) {
        AssetLoadState.notLoaded => 'not_loaded',
        AssetLoadState.loading => 'loading',
        AssetLoadState.loaded => 'loaded',
        AssetLoadState.failed => 'failed',
      };
    });
    _expose('asset_recursive_state', (args) {
      final handle = _textAssetHandle(args);
      return switch (_assets.recursiveState(handle)) {
        AssetLoadState.notLoaded => 'not_loaded',
        AssetLoadState.loading => 'loading',
        AssetLoadState.loaded => 'loaded',
        AssetLoadState.failed => 'failed',
      };
    });
    _expose('asset_text', (args) async {
      final asset = await _assets.wait(_textAssetHandle(args));
      return asset.text;
    });
    _expose('asset_text_recursive', (args) async {
      final asset = await _assets.waitRecursive(_textAssetHandle(args));
      return asset.text;
    });
    _expose('asset_reload', (args) async {
      final asset = await _assets.reload(_textAssetHandle(args));
      return asset.text;
    });
    _expose('hot_reload_path', (args) async {
      final coordinator = engine.resources.maybeGet<HotReloadCoordinator>();
      if (coordinator == null) {
        throw StateError('HotReloadPlugin is not installed');
      }
      final kind = _string(args, 0);
      if (!const {
        HotReloadKind.asset,
        HotReloadKind.scene,
        HotReloadKind.prefab,
        HotReloadKind.script,
        HotReloadKind.material,
        HotReloadKind.shader,
      }.contains(kind)) {
        throw ArgumentError.value(kind, 'kind', 'unsupported path reload kind');
      }
      final report = await coordinator.reload([
        HotReloadTarget.asset(_string(args, 1), kind: kind),
      ]);
      return {
        'revision': report.revision,
        'targets': [for (final target in report.targets) target.id],
        'microseconds': report.elapsed.inMicroseconds,
      };
    });
    _expose(
      'hot_reload_revision',
      (_) => engine.resources.maybeGet<HotReloadCoordinator>()?.revision ?? 0,
    );
    _expose(
      'hot_reload_is_reloading',
      (_) =>
          engine.resources.maybeGet<HotReloadCoordinator>()?.isReloading ??
          false,
    );
    _expose(
      'asset_error',
      (args) => _assets.error(_textAssetHandle(args))?.toString(),
    );
    _expose('asset_remove', (args) async {
      await _assets.remove(_textAssetHandle(args));
      return null;
    });
    _expose('asset_events', (_) {
      final records = engine.events.read<AssetEvent<TextAsset>>(
        _textAssetEvents,
      );
      return [
        for (final event in records)
          {
            'kind': event.kind.name,
            'handle': event.handle.id,
            'path': event.handle.path,
            'error': event.error?.toString(),
          },
      ];
    });
    Map<String, Object?> assetReference(AssetReference reference) => {
      'handle': reference.id,
      'path': reference.path,
      'type': reference.type.toString(),
    };
    _expose('asset_dependencies', (args) {
      return [
        for (final reference in _assets.dependencies(_textAssetHandle(args)))
          assetReference(reference),
      ];
    });
    _expose('asset_dependents', (args) {
      return [
        for (final reference in _assets.dependents(_textAssetHandle(args)))
          assetReference(reference),
      ];
    });
    _expose('asset_group', (args) {
      final group = _assets.createGroup();
      for (final raw in _objectList(_argument(args, 0))) {
        final id = (raw as num).toInt();
        _addLuaAssetToGroup(group, id);
      }
      final id = _nextLuaAssetGroup++;
      _luaAssetGroups[id] = group;
      return id;
    });
    _expose('asset_group_add', (args) {
      final group = _assetGroup(args);
      final handleId = (_argument(args, 1) as num).toInt();
      _addLuaAssetToGroup(group, handleId);
      return null;
    });
    _expose('asset_group_progress', (args) {
      final progress = _assetGroup(args).progress;
      return {
        'state': progress.state.name == 'notLoaded'
            ? 'not_loaded'
            : progress.state.name,
        'fraction': progress.fraction,
        'total': progress.total,
        'loaded': progress.loaded,
        'loading': progress.loading,
        'not_loaded': progress.notLoaded,
        'failed': progress.failed,
      };
    });
    _expose('asset_group_wait', (args) async {
      await _assetGroup(args).wait();
      return true;
    });
    _expose('asset_group_release', (args) {
      final id = (_argument(args, 0) as num).toInt();
      if (_luaAssetGroups.remove(id) == null) {
        throw StateError('Unknown Lua asset group $id');
      }
      return null;
    });
    _expose('asset_scope', (args) {
      final scope = _assets.createRetentionScope(
        label: _argument(args, 0)?.toString(),
      );
      _luaAssetScopes[scope.id] = scope;
      return scope.id;
    });
    _expose('asset_retain', (args) {
      final scope = _assetScope(args);
      final handleId = (_argument(args, 1) as num).toInt();
      _retainLuaAsset(scope, handleId);
      return null;
    });
    _expose('asset_unretain', (args) {
      final scope = _assetScope(args);
      final handleId = (_argument(args, 1) as num).toInt();
      return _unretainLuaAsset(scope, handleId);
    });
    _expose('asset_scope_members', (args) {
      return [
        for (final reference in _assetScope(args).members)
          assetReference(reference),
      ];
    });
    _expose('asset_scope_release', (args) {
      final id = (_argument(args, 0) as num).toInt();
      final scope = _luaAssetScopes.remove(id);
      if (scope == null) throw StateError('Unknown Lua asset scope $id');
      scope.release();
      return null;
    });
    _expose('asset_collect_unused', (args) async {
      final report = await _assets.collectUnused();
      return {
        'removed': [
          for (final reference in report.removed) assetReference(reference),
        ],
        'retained': report.retained,
      };
    });
    _expose('environment_asset_preload', (args) async {
      final assets = engine.resources.get<SceneEnvironmentAssets>();
      await assets.load(_environmentAssetRequest(args));
      return true;
    });
    _expose('environment_asset_state', (args) {
      final assets = engine.resources.maybeGet<SceneEnvironmentAssets>();
      if (assets == null) return 'not_loaded';
      return switch (assets.state(_environmentAssetRequest(args))) {
        SceneEnvironmentAssetState.notLoaded => 'not_loaded',
        SceneEnvironmentAssetState.loading => 'loading',
        SceneEnvironmentAssetState.loaded => 'loaded',
        SceneEnvironmentAssetState.failed => 'failed',
      };
    });
    _expose(
      'environment_asset_error',
      (args) => engine.resources
          .maybeGet<SceneEnvironmentAssets>()
          ?.error(_environmentAssetRequest(args))
          ?.toString(),
    );
    _expose('render_set_post_effect', (args) async {
      final data = _stringObjectMap(_argument(args, 0));
      await engine.resources.get<SceneCustomEffects>().setPostEffect(
        ScenePostEffectSpec(
          id: data['id']?.toString() ?? '',
          shader: _sceneShaderAsset(data),
          insertion: data['insertion']?.toString() == 'after_tone_mapping'
              ? ScenePostInsertion.afterToneMapping
              : ScenePostInsertion.beforeToneMapping,
          enabled: data['enabled'] != false,
          useFrameInfo: data['use_frame_info'] == true,
          uniforms: _shaderUniforms(data['uniforms']),
        ),
      );
      return true;
    });
    _expose('render_set_custom_pass', (args) async {
      final data = _stringObjectMap(_argument(args, 0));
      final inputNames = _stringList(data['inputs']);
      await engine.resources.get<SceneCustomEffects>().setCustomPass(
        SceneCustomPassSpec(
          id: data['id']?.toString() ?? '',
          shader: _sceneShaderAsset(data),
          stage: switch (data['stage']?.toString()) {
            'before_tone_mapping' => SceneCustomRenderStage.beforeToneMapping,
            'after_tone_mapping' => SceneCustomRenderStage.afterToneMapping,
            'after_anti_aliasing' => SceneCustomRenderStage.afterAntiAliasing,
            _ => SceneCustomRenderStage.afterScene,
          },
          enabled: data['enabled'] != false,
          useFrameInfo: data['use_frame_info'] == true,
          inputs: {
            if (inputNames.contains('depth')) SceneCustomRenderInput.depth,
            if (inputNames.contains('normals')) SceneCustomRenderInput.normals,
            if (inputNames.contains('shadow_map'))
              SceneCustomRenderInput.shadowMap,
          },
          uniforms: _shaderUniforms(data['uniforms']),
          maskLayer: data['mask_layer'] is num
              ? (data['mask_layer'] as num).round()
              : null,
          maskSampler: data['mask_sampler']?.toString() ?? 'object_mask',
          maskColor: _numberList(data['mask_color'], const [1, 1, 1, 1]),
        ),
      );
      return true;
    });
    _expose(
      'render_remove_post_effect',
      (args) => engine.resources.get<SceneCustomEffects>().removePostEffect(
        _string(args, 0),
      ),
    );
    _expose(
      'render_remove_custom_pass',
      (args) => engine.resources.get<SceneCustomEffects>().removeCustomPass(
        _string(args, 0),
      ),
    );
    _expose('render_effect_set_enabled', (args) {
      engine.resources.get<SceneCustomEffects>().setEnabled(
        _string(args, 0),
        _argument(args, 1) == true,
      );
      return null;
    });
    _expose('render_effect_state', (args) {
      final state = engine.resources.get<SceneCustomEffects>().state();
      return Value.wrap(<String, Object?>{
        'post_effects': state.postEffects,
        'custom_passes': state.customPasses,
        'loading': state.loading,
        'errors': state.errors,
      });
    });
    _expose('render_effect_clear', (args) {
      engine.resources.get<SceneCustomEffects>().clear();
      return null;
    });
    _expose('gpu_resource_group_create', (args) {
      final name = _string(args, 0);
      engine.resources.get<SceneResources>().createGroup(name);
      return name;
    });
    _expose('gpu_resource_preload', (args) async {
      final resources = engine.resources.get<SceneResources>();
      final kind = switch (_string(args, 1)) {
        'texture' => SceneGpuAssetKind.texture,
        'scene' => SceneGpuAssetKind.scene,
        final value => throw ArgumentError('Unknown GPU asset kind: $value'),
      };
      await resources.preload(_string(args, 0), kind, _string(args, 2));
      return true;
    });
    _expose('gpu_resource_wait', (args) async {
      await engine.resources.get<SceneResources>().wait(_string(args, 0));
      return true;
    });
    _expose('gpu_resource_group_status', (args) {
      final status = engine.resources.get<SceneResources>().status(
        _string(args, 0),
      );
      return Value.wrap(<String, Object?>{
        'total': status.total,
        'completed': status.completed,
        'progress': status.progress,
        'is_ready': status.isReady,
        'has_failures': status.failures.isNotEmpty,
        'failures': status.failures,
      });
    });
    _expose(
      'gpu_resource_group_release',
      (args) =>
          engine.resources.get<SceneResources>().release(_string(args, 0)),
    );
    _expose('gpu_memory_report', (args) {
      final report = engine.resources.get<SceneResources>().memoryReport();
      return Value.wrap(<String, Object?>{
        'total_bytes': report.totalBytes,
        'categories': [
          for (final category in report.categories)
            {
              'name': category.name,
              'bytes': category.bytes,
              'count': category.count,
            },
        ],
      });
    });
    _expose('gpu_resource_clear_caches', (args) async {
      await engine.resources.get<SceneResources>().clearCaches();
      return true;
    });
    _expose('audio_set_source', (args) {
      final entity = _entity(args);
      final data = _stringObjectMap(_argument(args, 1));
      _ensureLocalTransform(entity);
      _replaceComponent(
        entity,
        AudioSource3d(
          asset: data['asset']?.toString() ?? '',
          playback: switch (data['playback']?.toString()) {
            'playing' => AudioPlayback.playing,
            'paused' => AudioPlayback.paused,
            _ => AudioPlayback.stopped,
          },
          autoplay: data['autoplay'] == true,
          looping: data['looping'] == true,
          volume: _mapNumber(data, 'volume', 1),
          pitch: _mapNumber(data, 'pitch', 1),
          positional: data['positional'] != false,
          bus: data['bus']?.toString() ?? 'master',
          minDistance: _mapNumber(data, 'min_distance', 1),
          maxDistance: _mapNumber(data, 'max_distance', 500),
          rolloff: switch (data['rolloff']?.toString()) {
            'none' => AudioRolloff3d.none,
            'linear' => AudioRolloff3d.linear,
            'exponential' => AudioRolloff3d.exponential,
            _ => AudioRolloff3d.inverse,
          },
          rolloffFactor: _mapNumber(data, 'rolloff_factor', 1),
          dopplerFactor: _mapNumber(data, 'doppler_factor', 1),
        ),
      );
      return entity.id;
    });
    _expose('audio_set_listener', (args) {
      final entity = _entity(args);
      _ensureLocalTransform(entity);
      _replaceComponent(entity, const AudioListener3d());
      return entity.id;
    });
    _expose('audio_play', (args) {
      playAudio(engine, _entity(args));
      return null;
    });
    _expose('audio_pause', (args) {
      pauseAudio(engine, _entity(args));
      return null;
    });
    _expose('audio_stop', (args) {
      stopAudio(engine, _entity(args));
      return null;
    });
    _expose('audio_set_bus_volume', (args) {
      final settings = engine.resources.get<AudioBusSettings>();
      final name = _string(args, 0);
      final volume = _number(args, 1);
      if (name == 'master') {
        settings.masterVolume = volume;
      } else {
        settings.volumes[name] = volume;
      }
      return null;
    });
    _expose('audio_remove', (args) {
      final entity = _entity(args);
      engine.world
        ..remove<AudioSource3d>(entity)
        ..remove<AudioListener3d>(entity);
      return null;
    });
    _expose('entity_add_component', (args) {
      final entity = _entity(args);
      switch (_string(args, 1)) {
        case 'properties':
          _properties(entity);
        case 'groups':
          _groups(entity);
        case 'drawings':
          _drawings(entity);
        case 'particles':
          _particles(entity);
        case 'hud':
          _hud(entity);
      }
      return null;
    });
    _expose('entity_remove_component', (args) {
      final entity = _entity(args);
      switch (_string(args, 1)) {
        case 'properties':
          engine.world.remove<ScriptProperties>(entity);
        case 'groups':
          engine.world.remove<ScriptGroups>(entity);
        case 'drawings':
          engine.world.remove<ScriptDrawings>(entity);
        case 'particles':
          engine.world.remove<ScriptParticleEmitters>(entity);
        case 'hud':
          engine.world.remove<ScriptHud>(entity);
      }
      return null;
    });
    _expose(
      'entity_get_x',
      (args) => engine.world.get<Transform3>(_entity(args)).x,
    );
    _expose(
      'entity_get_y',
      (args) => engine.world.get<Transform3>(_entity(args)).y,
    );
    _expose(
      'entity_get_z',
      (args) => engine.world.get<Transform3>(_entity(args)).z,
    );
    _expose('entity_set_position', (args) {
      final transform = engine.world.getMut<Transform3>(_entity(args));
      transform
        ..x = _number(args, 1)
        ..y = _number(args, 2)
        ..z = _number(args, 3);
      return null;
    });
    _expose('game_add_score', (args) {
      final states = engine.world.query<GameState>().toList();
      if (states.isEmpty) return 0;
      final state = states.first.$2;
      state.score += _number(args, 0).toInt();
      engine.events.emit(ScoreChanged(state.score));
      return state.score;
    });
    _expose('game_damage_player', (args) {
      final states = engine.world.query<GameState>().toList();
      if (states.isEmpty) return 0;
      final state = states.first.$2;
      final damage = args.isEmpty ? 1 : _number(args, 0).toInt();
      state.lives = (state.lives - damage).clamp(0, 999);
      state
        ..announcement = args.length > 1 ? _string(args, 1) : 'THE VOID BITES'
        ..announcementSeconds = 2;
      engine.events.emit(LivesChanged(state.lives));
      if (state.lives == 0) state.phase = GamePhase.gameOver;
      return state.lives;
    });
    _expose('game_get_lives', (args) {
      final states = engine.world.query<GameState>().toList();
      return states.isEmpty ? 0 : states.first.$2.lives;
    });
    _expose('platformer_set_checkpoint', (args) {
      final entity = _entity(args);
      final body = engine.world.maybeGet<PlatformerBody>(entity);
      if (body == null) return false;
      body
        ..checkpointX = _number(args, 1)
        ..checkpointY = _number(args, 2);
      return true;
    });
    _expose('platformer_launch', (args) {
      final body = engine.world.maybeGet<PlatformerBody>(_entity(args));
      if (body == null) return false;
      body
        ..velocityY = _number(args, 1)
        ..grounded = false;
      return true;
    });
    _expose('game_complete_level', (args) {
      final states = engine.world.query<GameState>().toList();
      if (states.isEmpty) return false;
      final state = states.first.$2;
      if (state.phase != GamePhase.playing) return false;
      state
        ..phase = GamePhase.won
        ..announcement = args.isEmpty ? 'LEVEL COMPLETE' : _string(args, 0)
        ..announcementSeconds = 4;
      engine.events.emit(const LevelCompleted());
      return true;
    });
    _expose('door_set_open', (args) {
      final entity = _entity(args);
      final open = _scalar(args, 1) == true;
      engine.world.get<DoorTag>(entity).open = open;
      _properties(entity).values['open'] = open;
      return null;
    });
    _expose('platformer_move_platform', (args) {
      final platform = _entity(args);
      movePlatformAndRiders(
        engine,
        platform,
        _number(args, 1),
        _number(args, 2),
        _number(args, 3),
      );
      return null;
    });
    _expose(
      'door_is_open',
      (args) => engine.world.get<DoorTag>(_entity(args)).open,
    );
    _expose('trap_set_active', (args) {
      final entity = _entity(args);
      final active = _scalar(args, 1) == true;
      engine.world.get<TrapTag>(entity).active = active;
      _properties(entity).values['active'] = active;
      return null;
    });
    _expose('entity_destroy', (args) {
      final entity = _entity(args);
      engine.world.defer((world) {
        sceneTree?.unregister(entity);
        world.destroy(entity);
      });
      return null;
    });
    _expose('entity_destroy_recursive', (args) {
      final root = _entity(args);
      engine.world.defer((world) {
        final hierarchy = hierarchyPostOrder(world, root);
        for (final entity in hierarchy) {
          sceneTree?.unregister(entity);
        }
        despawnHierarchy(world, root);
      });
      return null;
    });
    _expose('entity_destroy_batch', (args) {
      final entities = [
        for (final value in _objectList(_argument(args, 0)))
          Entity((value as num).toInt()),
      ];
      final recursive = args.length > 1 && _scalar(args, 1) == true;
      if (entities.toSet().length != entities.length) {
        throw ArgumentError('Despawn batch contains duplicate entity ids');
      }
      engine.world.defer(
        (world) {
          final ordered = <Entity>[];
          final seen = <Entity>{};
          for (final entity in entities) {
            final candidates = recursive
                ? hierarchyPostOrder(world, entity)
                : <Entity>[entity];
            for (final candidate in candidates) {
              if (seen.add(candidate)) ordered.add(candidate);
            }
          }
          for (final entity in ordered) {
            sceneTree?.unregister(entity);
          }
          world.destroyBatch(ordered);
        },
        name: recursive
            ? 'lua despawn hierarchy batch (${entities.length} roots)'
            : 'lua despawn batch (${entities.length} entities)',
      );
      return null;
    });
    _expose('draw_sphere', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      final radius = _number(args, 5);
      _drawings(entity).values[name] = ScriptDrawing(
        name: name,
        shape: ScriptPrimitiveShape.sphere,
        x: _number(args, 2),
        y: _number(args, 3),
        z: _number(args, 4),
        scaleX: radius,
        scaleY: radius,
        scaleZ: radius,
        color: _string(args, 6),
      );
      return null;
    });
    _expose('draw_box', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      _drawings(entity).values[name] = ScriptDrawing(
        name: name,
        shape: ScriptPrimitiveShape.box,
        x: _number(args, 2),
        y: _number(args, 3),
        z: _number(args, 4),
        scaleX: _number(args, 5),
        scaleY: _number(args, 6),
        scaleZ: _number(args, 7),
        color: _string(args, 8),
      );
      return null;
    });
    _expose('drawing_set_animation', (args) {
      final drawing = _drawings(_entity(args)).values[_string(args, 1)];
      if (drawing != null) {
        drawing
          ..animation = _string(args, 2)
          ..animationSpeed = _number(args, 3)
          ..animationAmount = _number(args, 4);
      }
      return null;
    });
    _expose('drawing_remove', (args) {
      _drawings(_entity(args)).values.remove(_string(args, 1));
      return null;
    });
    _expose('drawing_clear', (args) {
      _drawings(_entity(args)).values.clear();
      return null;
    });
    _expose('particle_emitter', (args) {
      final entity = _entity(args);
      final name = _string(args, 1);
      _particles(entity).values[name] = ScriptParticleEmitter(
        name: name,
        count: _number(args, 2).round().clamp(1, 64),
        radius: _number(args, 3),
        speed: _number(args, 4),
        size: _number(args, 5),
        color: _string(args, 6),
        pattern: _string(args, 7),
        remainingSeconds: _optionalNumber(args, 8),
      );
      return null;
    });
    _expose('particle_remove', (args) {
      _particles(_entity(args)).values.remove(_string(args, 1));
      return null;
    });
    _expose('particle_clear', (args) {
      _particles(_entity(args)).values.clear();
      return null;
    });
    _expose('hud_label', (args) {
      final hud = _hud(_entity(args));
      final name = _string(args, 1);
      hud.elements[name] = ScriptHudElement(
        name: name,
        type: ScriptHudElementType.label,
        text: _string(args, 2),
        anchor: _string(args, 3),
        x: _number(args, 4),
        y: _number(args, 5),
        color: _string(args, 6),
        fontSize: _number(args, 7),
      );
      return null;
    });
    _expose('hud_bar', (args) {
      final hud = _hud(_entity(args));
      final name = _string(args, 1);
      hud.elements[name] = ScriptHudElement(
        name: name,
        type: ScriptHudElementType.bar,
        value: _number(args, 2),
        maximum: _number(args, 3),
        anchor: _string(args, 4),
        x: _number(args, 5),
        y: _number(args, 6),
        color: _string(args, 7),
        width: _number(args, 8),
        height: _number(args, 9),
      );
      return null;
    });
    _expose('hud_remove', (args) {
      _hud(_entity(args)).elements.remove(_string(args, 1));
      return null;
    });
    _expose('hud_clear', (args) {
      _hud(_entity(args)).elements.clear();
      return null;
    });
    _expose(
      'entity_get_property',
      (args) => _properties(_entity(args)).values[_string(args, 1)],
    );
    _expose('entity_set_property', (args) {
      _properties(_entity(args)).values[_string(args, 1)] = _scalar(args, 2);
      return null;
    });
    _expose('entity_add_to_group', (args) {
      _groups(_entity(args)).values.add(_string(args, 1));
      return null;
    });
    _expose('entity_remove_from_group', (args) {
      _groups(_entity(args)).values.remove(_string(args, 1));
      return null;
    });
    _expose(
      'entity_is_in_group',
      (args) => _groups(_entity(args)).values.contains(_string(args, 1)),
    );
    _expose('group_count', (args) {
      final name = _string(args, 0);
      return engine.world.entities
          .where(
            (entity) =>
                engine.world
                    .maybeGet<ScriptGroups>(entity)
                    ?.values
                    .contains(name) ??
                false,
          )
          .length;
    });
    _expose('group_nearest', (args) {
      final name = _string(args, 0);
      final x = _number(args, 1);
      final z = _number(args, 2);
      Entity? nearest;
      var bestDistance = double.infinity;
      for (final entity in engine.world.entities) {
        final groups = engine.world.maybeGet<ScriptGroups>(entity);
        if (groups == null || !groups.values.contains(name)) continue;
        final transform = engine.world.maybeGet<Transform3>(entity);
        if (transform == null) continue;
        final distance = (transform.x - x).abs() + (transform.z - z).abs();
        if (distance < bestDistance) {
          bestDistance = distance;
          nearest = entity;
        }
      }
      return nearest?.id ?? 0;
    });
    _expose('emit_signal', (args) {
      emitSignal?.call(
        LuaSignal(
          name: _string(args, 1),
          source: _entity(args).id,
          payload: args.length > 2 ? _scalar(args, 2) : null,
        ),
      );
      return null;
    });
    _expose('input_bind', (args) {
      _changeInput(
        (input) =>
            input.bind(_string(args, 0), _stringList(_argument(args, 1))),
      );
      return null;
    });
    _expose('input_bind_axis', (args) {
      _changeInput(
        (input) => input.bindAxis(
          _string(args, 0),
          _string(args, 1),
          scale: args.length > 2 ? _number(args, 2) : 1,
        ),
      );
      return null;
    });
    _expose(
      'input_unbind',
      (args) => _changeInput((input) => input.unbind(_string(args, 0))),
    );
    _expose(
      'input_unbind_axis',
      (args) => _changeInput(
        (input) => input.unbindAxis(
          _string(args, 0),
          args.length > 1 && args[1] != null ? _string(args, 1) : null,
        ),
      ),
    );
    _expose('input_actions', (args) => _actionInput.actions.toList()..sort());
    _expose(
      'input_bindings',
      (args) => _actionInput.bindingsFor(_string(args, 0)).toList()..sort(),
    );
    _expose(
      'input_axis_bindings',
      (args) => _actionInput.axisBindingsFor(_string(args, 0)),
    );
    _expose('input_pressed', (args) => _actionInput.pressed(_string(args, 0)));
    _expose(
      'input_just_pressed',
      (args) => _actionInput.justPressed(_string(args, 0)),
    );
    _expose(
      'input_just_released',
      (args) => _actionInput.justReleased(_string(args, 0)),
    );
    _expose(
      'input_axis',
      (args) => _actionInput.axis(_string(args, 0), _string(args, 1)),
    );
    _expose('input_value', (args) => _actionInput.value(_string(args, 0)));
    _expose('input_axis_value', (args) => _axisInput.value(_string(args, 0)));
    _expose('input_axis2d', (args) {
      final x = _actionInput.axis(_string(args, 0), _string(args, 1));
      final y = _actionInput.axis(_string(args, 2), _string(args, 3));
      final length = x == 0 && y == 0 ? 1.0 : math.sqrt(x * x + y * y);
      return <String, Object?>{'x': x / length, 'y': y / length};
    });
    _expose(
      'input_button_pressed',
      (args) => _buttonInput.pressed(_string(args, 0)),
    );
    _expose('input_inject_press', (args) {
      _changeInput((input) => input.buttons.press(_string(args, 0)));
      return null;
    });
    _expose('input_inject_release', (args) {
      _changeInput((input) => input.buttons.release(_string(args, 0)));
      return null;
    });
    _expose('input_inject_axis', (args) {
      _changeInput(
        (input) => input.axes.set(_string(args, 0), _number(args, 1)),
      );
      return null;
    });
    _expose(
      'input_clear_axis',
      (args) => _changeInput((input) => input.axes.remove(_string(args, 0))),
    );
    _expose('time_delta', (args) => _time.delta);
    _expose('time_elapsed', (args) => _time.elapsed);
    _expose('time_unscaled_delta', (args) => _time.unscaledDelta);
    _expose('time_unscaled_elapsed', (args) => _time.unscaledElapsed);
    _expose('time_frame', (args) => _time.frame);
    _expose('time_fixed_delta', (args) => _time.fixedDelta);
    _expose('time_fixed_elapsed', (args) => _time.fixedElapsed);
    _expose('time_fixed_tick', (args) => _time.fixedTick);
    _expose('time_scale', (args) => _time.scale);
    _expose('time_set_scale', (args) {
      _time.setScale(_number(args, 0));
      return null;
    });
    _expose('time_pause', (args) {
      _time.paused = true;
      return null;
    });
    _expose('time_resume', (args) {
      _time.paused = false;
      return null;
    });
    _expose('time_is_paused', (args) => _time.paused);
    _expose('timer_start', (args) {
      final name = _string(args, 0);
      final duration = _number(args, 1);
      if (!duration.isFinite || duration <= 0) {
        throw ArgumentError.value(duration, 'duration', 'must be positive');
      }
      final options = args.length > 2
          ? _stringObjectMap(_argument(args, 2))
          : const <String, Object?>{};
      _timers[name] = _ScriptTimer(
        duration,
        options['repeating'] == true,
        clock: options['clock']?.toString() == 'frame'
            ? _ScriptTimerClock.frame
            : _ScriptTimerClock.fixed,
        paused: options['paused'] == true,
      );
      return name;
    });
    _expose('timer_cancel', (args) {
      _timers.remove(_string(args, 0));
      return null;
    });
    _expose('timer_has', (args) => _timers.containsKey(_string(args, 0)));
    _expose('timer_remaining', (args) => _timers[_string(args, 0)]?.remaining);
    _expose('timer_pause', (args) {
      final timer = _timers[_string(args, 0)];
      if (timer != null) timer.paused = true;
      return null;
    });
    _expose('timer_resume', (args) {
      final timer = _timers[_string(args, 0)];
      if (timer != null) timer.paused = false;
      return null;
    });
    _expose('set_timer', (args) {
      final name = _string(args, 0);
      _timers[name] = _ScriptTimer(
        _number(args, 1),
        args.length > 2 && _scalar(args, 2) == true,
      );
      return null;
    });
    _expose('cancel_timer', (args) {
      if (args.isNotEmpty) _timers.remove(_string(args, 0));
      return null;
    });
    _expose('entity_request_move', (args) {
      engine.world.get<GridMover>(_entity(args)).requested = _direction(
        _string(args, 1),
      );
      return null;
    });
    _expose('entity_can_move', (args) {
      final entity = _entity(args);
      return canMove?.call(entity, _direction(_string(args, 1))) ?? false;
    });
    _expose(
      'ghost_personality',
      (args) => personality?.call(_entity(args)) ?? 'chaser',
    );
    _expose('player_get_x', (args) => _playerTransform.x);
    _expose('player_get_z', (args) => _playerTransform.z);
    _expose('player_get_dx', (args) => _playerMover.direction.dx);
    _expose('player_get_dz', (args) => _playerMover.direction.dy);
    _expose('power_active', (args) => isPowerActive?.call() ?? false);
    _expose('entity_request_target', (args) {
      final entity = _entity(args);
      final direction = chooseDirection?.call(
        entity,
        _number(args, 1),
        _number(args, 2),
        _string(args, 3) == 'flee',
      );
      if (direction != null) {
        engine.world.get<GridMover>(entity).requested = direction;
      }
      return null;
    });
  }

  void _expose(
    String name,
    Object? Function(List<Object?> arguments) callback,
  ) => _bindings[name] = callback;

  Object? _singleLuaQuery(
    List<Object?> arguments, {
    required bool rows,
    required bool allowEmpty,
  }) {
    final result = _bindings['query_components_since']!([
      arguments.isEmpty ? const <String, Object?>{} : arguments.first,
      const <String, Object?>{},
    ]) as Map;
    final values = (result[rows ? 'rows' : 'entities']! as List);
    if (values.length > 1) {
      throw StateError(
        'Query expected ${allowEmpty ? 'at most one' : 'exactly one'} '
        'result, found ${values.length}',
      );
    }
    if (values.isEmpty) {
      if (allowEmpty) return null;
      throw StateError('Query expected exactly one result, found 0');
    }
    return values.single;
  }

  List<Map<String, Object?>> _luaQueryPairs(
    List<Object?> arguments, {
    required bool rows,
  }) {
    final result = _bindings['query_components_since']!([
      arguments.isEmpty ? const <String, Object?>{} : arguments.first,
      const <String, Object?>{},
    ]) as Map;
    final values = result[rows ? 'rows' : 'entities']! as List;
    final count = values.length * (values.length - 1) ~/ 2;
    final limit = arguments.length > 1 && arguments[1] != null
        ? _number(arguments, 1).toInt()
        : null;
    if (limit != null && limit < 0) {
      throw ArgumentError.value(limit, 'max_pairs', 'must not be negative');
    }
    if (limit != null && count > limit) {
      throw StateError('Query produced $count pairs, exceeding limit $limit');
    }
    return [
      for (var first = 0; first < values.length - 1; first++)
        for (var second = first + 1; second < values.length; second++)
          <String, Object?>{'first': values[first], 'second': values[second]},
    ];
  }

  List<Object?> _luaQueryMany(List<Object?> arguments, {required bool rows}) {
    final entities = _objectList(_argument(arguments, 0))
        .map((value) => Entity((value as num).toInt()));
    final filter = arguments.length > 1
        ? _stringObjectMap(_argument(arguments, 1))
        : const <String, Object?>{};
    if (_filterNames(filter, 'removed').isNotEmpty) {
      throw ArgumentError(
        'Targeted queries cannot use removed because removed entities may no longer be live',
      );
    }
    final result = _queryComponentChanges(
      filter,
      const <String, Object?>{},
      candidates: entities,
    );
    return (result[rows ? 'rows' : 'entities']! as List).cast<Object?>();
  }

  ActionInput? _dispatchInput;

  T _changeInput<T>(T Function(ActionInput) change) {
    final result = change(engine.resources.get<ActionInput>());
    if (_dispatchInput case final snapshot?) change(snapshot);
    return result;
  }

  /// Runs one scheduler dispatch against the input captured at submission.
  /// The override is VM-local and never replaces the host's live resources.
  Future<void> dispatchWithInput(
    ActionInput input,
    Future<void> Function() dispatch,
  ) async {
    final previous = _dispatchInput;
    _dispatchInput = input;
    try {
      await dispatch();
    } finally {
      _dispatchInput = previous;
    }
  }

  ButtonInput<String> get _buttonInput =>
      _dispatchInput?.buttons ?? engine.resources.get<ButtonInput<String>>();

  AxisInput<String> get _axisInput =>
      _dispatchInput?.axes ?? engine.resources.get<AxisInput<String>>();

  ActionInput get _actionInput =>
      _dispatchInput ?? engine.resources.get<ActionInput>();

  AppLifecycle get _appLifecycle {
    final existing = engine.resources.maybeGet<AppLifecycle>();
    if (existing != null) return existing;
    final lifecycle = AppLifecycle();
    engine.resources.insert(lifecycle);
    return lifecycle;
  }

  SceneArchive get _sceneArchive => SceneArchive(
    engine.resources.get<SceneArchiveCodecRegistry>(),
    engine.resources.get<SceneArchiveMigrationRegistry>(),
  );

  SceneSaveSlotStore get _saveSlots =>
      engine.resources.get<SceneSaveSlotStore>();

  static Map<String, Object?> _saveSlotInfo(SceneSaveSlotInfo info) => {
    'name': info.name,
    'revision': info.revision,
    'increment_count': info.incrementCount,
    'stored_entity_records': info.storedEntityRecords,
  };

  List<Entity> _archiveEntities(Object? value) {
    final raw = _deepUnwrap(value);
    final values = switch (raw) {
      final List list => list,
      final Map map => map.values.toList(),
      _ => throw ArgumentError.value(
        value,
        'entities',
        'Expected entity array',
      ),
    };
    return [
      for (final item in values)
        if (item case final num id)
          Entity(id.toInt())
        else
          throw ArgumentError.value(item, 'entities', 'Expected entity id'),
    ];
  }

  /// LuaLS annotations for the exact API installed in this runtime.
  String renderLuaLanguageServerAnnotations() =>
      renderLuaLsAnnotations(_engineLibraries, packageName: 'node_engine');

  /// Machine-readable API metadata for editor integrations.
  String renderLuaApiJson() =>
      renderDocsJson(_engineLibraries, packageName: 'node_engine');

  List<Library> get _engineLibraries =>
      documentedLibrariesForRuntime(_lua.vm)
          .whereType<NodeEngineDocumentedLibrary>()
          .toList(growable: false);

  Object? _argument(List<Object?> arguments, int index) {
    if (index >= arguments.length) return null;
    final value = arguments[index];
    return value is Value ? value.unwrap() : value;
  }

  Entity _entity(List<Object?> arguments, [int index = 0]) =>
      Entity((_argument(arguments, index) as num).toInt());

  RelationKey<Object?> _luaRelation(String name) {
    if (name.trim().isEmpty || name != name.trim()) {
      throw ArgumentError.value(
        name,
        'name',
        'must be non-empty without surrounding whitespace',
      );
    }
    return _luaRelations.putIfAbsent(name, () => RelationKey<Object?>(name));
  }

  double _number(List<Object?> arguments, int index) =>
      (_argument(arguments, index) as num).toDouble();

  double? _optionalNumber(List<Object?> arguments, int index) {
    final value = _argument(arguments, index);
    return value is num ? value.toDouble() : null;
  }

  String _string(List<Object?> arguments, int index) =>
      _argument(arguments, index).toString();

  Object? _scalar(List<Object?> arguments, int index) =>
      _unwrapScalar(_argument(arguments, index));

  Transform3 get _playerTransform {
    final entity = player;
    if (entity == null) return Transform3(0, 0, 0);
    return engine.world.get<Transform3>(entity);
  }

  GridMover get _playerMover {
    final entity = player;
    if (entity == null) return GridMover(speed: 0);
    return engine.world.get<GridMover>(entity);
  }

  Future<void> load(String source, {String? scriptPath}) async {
    _modulesSealed = true;
    final loading = RuntimeComponentRegistry();
    _loadingRuntimeComponents = loading;
    try {
      await _lua.execute('''
local __node_prefabs = {}
local __node_prefab_asset_scope = nil
local __node_prefab_catalog_handles = {}
local __node_prefab_instances = {}
local __node_prefab_revision = 0
local __node_prefab_revisions = {}
local __node_component_schemas = {}
local __node_states = {}
local __node_state_scopes = {}
local __node_systems = {
  startup = {}, pre_update = {}, fixed_update = {}, update = {},
  post_update = {}, shutdown = {}
}
local __node_fallback_system_error_handler = nil
local __node_system_sets = {
  startup = {}, pre_update = {}, fixed_update = {}, update = {},
  post_update = {}, shutdown = {}
}
local __node_active_schedules = {}
local __node_schedule_diagnostics = {}
local __node_plugins = {}
local __node_plugin_definitions = {}
local __node_plugin_order = {}
local __node_plugin_stack = {}
local __node_plugin_contributions = {}
local __node_schedule_owners = {}
local __node_plugins_sealed = false
local __node_plugins_cleaned = false

local function __node_diagnostic(name)
  local diagnostic = __node_schedule_diagnostics[name]
  if diagnostic == nil then
    diagnostic = {
      runs = 0, last_microseconds = 0, total_microseconds = 0,
      max_microseconds = 0, systems = {}
    }
    __node_schedule_diagnostics[name] = diagnostic
  end
  return diagnostic
end

local function __node_system_diagnostic(schedule, name)
  local diagnostic = __node_diagnostic(schedule)
  local system = diagnostic.systems[name]
  if system == nil then
    system = {
      runs = 0, skips = 0, failures = 0, last_microseconds = 0,
      total_microseconds = 0, max_microseconds = 0
    }
    diagnostic.systems[name] = system
  end
  return system
end

local function __node_record_system(schedule, name, started, failed)
  local system = __node_system_diagnostic(schedule, name)
  local elapsed = diagnostic_now() - started
  system.runs = system.runs + 1
  if failed then system.failures = system.failures + 1 end
  system.last_microseconds = elapsed
  system.total_microseconds = system.total_microseconds + elapsed
  if elapsed > system.max_microseconds then system.max_microseconds = elapsed end
end

local function __node_record_schedule(schedule, started)
  local diagnostic = __node_diagnostic(schedule)
  local elapsed = diagnostic_now() - started
  diagnostic.runs = diagnostic.runs + 1
  diagnostic.last_microseconds = elapsed
  diagnostic.total_microseconds = diagnostic.total_microseconds + elapsed
  if elapsed > diagnostic.max_microseconds then
    diagnostic.max_microseconds = elapsed
  end
end

__node_builtin_require = __node_builtin_require or require
local __node_require_stack = {}
local __node_require_active = {}

function require(name)
  local owner = __node_plugin_stack[#__node_plugin_stack]
  if owner ~= nil then
    local modules = __node_plugin_contributions[owner].modules
    local present = false
    for _, module_name in ipairs(modules) do
      if module_name == name then present = true break end
    end
    if not present then table.insert(modules, name) end
  end
  if __node_require_active[name] ~= nil then
    local chain = {}
    for index = __node_require_active[name], #__node_require_stack do
      table.insert(chain, __node_require_stack[index])
    end
    table.insert(chain, name)
    error('Circular module dependency: ' .. table.concat(chain, ' -> '))
  end
  if package.loaded[name] ~= nil and package.loaded[name] ~= false then
    return __node_builtin_require(name)
  end
  __node_require_active[name] = #__node_require_stack + 1
  table.insert(__node_require_stack, name)
  local results = table.pack(pcall(__node_builtin_require, name))
  table.remove(__node_require_stack)
  __node_require_active[name] = nil
  if not results[1] then error(results[2]) end
  return table.unpack(results, 2, results.n)
end

Module = {}
function Module.available() return module_available() end
function Module.path(name) return module_path(name) end
function Module.is_loaded(name)
  return package.loaded[name] ~= nil and package.loaded[name] ~= false
end
function Module.unload(name)
  if __node_require_active[name] ~= nil then return false end
  local loaded = package.loaded[name] ~= nil
  package.loaded[name] = nil
  return loaded
end
function Module.reload(name)
  if __node_require_active[name] ~= nil then
    error('Cannot reload active module ' .. name)
  end
  local previous = package.loaded[name]
  package.loaded[name] = nil
  local results = table.pack(pcall(require, name))
  if not results[1] then
    package.loaded[name] = previous
    error(results[2])
  end
  local refreshed = results[2]
  if type(previous) == 'table' and type(refreshed) == 'table' and previous ~= refreshed then
    for key in pairs(previous) do previous[key] = nil end
    for key, value in pairs(refreshed) do previous[key] = value end
    package.loaded[name] = previous
    return previous
  end
  return refreshed
end
function __node_reload_module(name) return Module.reload(name) end

local function __node_copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = __node_copy(item) end
  return result
end

local function __node_merge(defaults, values)
  local result = __node_copy(defaults or {})
  for key, value in pairs(values or {}) do result[key] = __node_copy(value) end
  return result
end

Component = {}
local __node_component_types = {
  any = true, boolean = true, entity = true, integer = true,
  number = true, string = true, table = true
}
local function __node_field_type(value)
  local kind = type(value)
  if kind == 'number' and math.type(value) == 'integer' then return 'integer' end
  return kind
end
local function __node_validate_component(name, values, allow_missing)
  local schema = __node_component_schemas[name]
  if schema == nil then return true end
  values = values or {}
  if type(values) ~= 'table' then return false, 'Component ' .. name .. ' must be a table' end
  for field, descriptor in pairs(schema.fields) do
    local value = values[field]
    if descriptor.required and value == nil and not allow_missing then
      return false, 'Component ' .. name .. ' requires field ' .. field
    end
    if value ~= nil and descriptor.type ~= 'any' then
      local actual = __node_field_type(value)
      local matches = actual == descriptor.type or
        (descriptor.type == 'number' and actual == 'integer') or
        (descriptor.type == 'entity' and actual == 'integer' and value >= 0)
      if not matches then
        return false, 'Component ' .. name .. '.' .. field .. ' expected ' ..
          descriptor.type .. ', got ' .. actual
      end
      if descriptor.min ~= nil and value < descriptor.min then
        return false, 'Component ' .. name .. '.' .. field .. ' is below min'
      end
      if descriptor.max ~= nil and value > descriptor.max then
        return false, 'Component ' .. name .. '.' .. field .. ' is above max'
      end
      if descriptor.one_of ~= nil then
        local found = false
        for _, candidate in ipairs(descriptor.one_of) do
          if candidate == value then found = true break end
        end
        if not found then return false, 'Component ' .. name .. '.' .. field .. ' is not an allowed value' end
      end
    end
  end
  if not schema.allow_extra then
    for field in pairs(values) do
      if schema.fields[field] == nil then
        return false, 'Component ' .. name .. ' has unknown field ' .. tostring(field)
      end
    end
  end
  return true
end
function Component.define(name, defaults, options)
  if native_component_has(name) then
    error('Component ' .. tostring(name) .. ' is provided by a native plugin')
  end
  defaults, options = __node_copy(defaults or {}), __node_copy(options or {})
  local fields = options.fields or {}
  for field, value in pairs(defaults) do
    if fields[field] == nil then fields[field] = { type = __node_field_type(value) } end
  end
  for field, descriptor in pairs(fields) do
    if type(descriptor) == 'string' then descriptor = { type = descriptor } fields[field] = descriptor end
    descriptor.type = descriptor.type or 'any'
    if not __node_component_types[descriptor.type] then
      error('Unknown component field type: ' .. tostring(descriptor.type))
    end
    if defaults[field] == nil and descriptor.default ~= nil then
      defaults[field] = __node_copy(descriptor.default)
    end
  end
  local requires = options.requires or {}
  if type(requires) ~= 'table' then
    error('Component ' .. tostring(name) .. ' requires must be a table')
  end
  for required, values in pairs(requires) do
    if type(required) ~= 'string' or required == '' then
      error('Component requirement names must be non-empty strings')
    end
    if values == true then
      requires[required] = {}
    elseif type(values) ~= 'table' then
      error('Required component ' .. required .. ' defaults must be a table or true')
    end
  end
  local previous_schema = __node_component_schemas[name]
  __node_component_schemas[name] = {
    defaults = defaults,
    fields = fields,
    allow_extra = options.allow_extra ~= false,
    requires = requires,
  }
  local valid, message = __node_validate_component(name, defaults, true)
  if not valid then
    __node_component_schemas[name] = previous_schema
    error(message)
  end
  local registered, registration_error = pcall(
    runtime_component_define, name, __node_component_schemas[name]
  )
  if not registered then
    __node_component_schemas[name] = previous_schema
    error(registration_error)
  end
  local owner = __node_plugin_stack[#__node_plugin_stack]
  if owner ~= nil then
    table.insert(__node_plugin_contributions[owner].components, name)
  end
end
function Component.has(name)
  return __node_component_schemas[name] ~= nil or native_component_has(name)
end
function Component.schema(name)
  return __node_copy(__node_component_schemas[name] or native_component_schema(name))
end
function Component.names()
  local names, seen = {}, {}
  for name in pairs(__node_component_schemas) do
    table.insert(names, name)
    seen[name] = true
  end
  for _, name in ipairs(native_component_names()) do
    if not seen[name] then table.insert(names, name) end
  end
  table.sort(names)
  return names
end
function Component.validate(name, values)
  local native_schema = native_component_schema(name)
  if native_schema ~= nil then
    local previous = __node_component_schemas[name]
    __node_component_schemas[name] = native_schema
    local valid, message = __node_validate_component(name, __node_merge(native_schema.defaults, values))
    __node_component_schemas[name] = previous
    return valid, message
  end
  return __node_validate_component(name, __node_merge(
    __node_component_schemas[name] and __node_component_schemas[name].defaults,
    values
  ))
end
function Component.new(name, values)
  local schema = __node_component_schemas[name] or native_component_schema(name)
  local result = __node_merge(schema and schema.defaults, values)
  local previous = __node_component_schemas[name]
  if previous == nil and schema ~= nil then __node_component_schemas[name] = schema end
  local valid, message = __node_validate_component(name, result)
  if previous == nil and native_component_has(name) then __node_component_schemas[name] = nil end
  if not valid then error(message) end
  return result
end
function __node_component_schema_snapshot()
  local result = __node_copy(__node_component_schemas)
  for _, name in ipairs(native_component_names()) do
    result[name] = __node_copy(native_component_schema(name))
  end
  return result
end

local function __node_expand_component(bundle, order, expanded, visiting, name, values)
  if visiting[name] then
    error('Required component cycle contains ' .. tostring(name))
  end
  if expanded[name] then return end
  visiting[name] = true
  local schema = __node_component_schemas[name] or native_component_schema(name)
  for required, defaults in pairs(schema and schema.requires or {}) do
    if not Component.has(required) then
      error('Component ' .. tostring(name) .. ' requires unknown component ' .. required)
    end
    local native_edge = native_component_has(name) and native_component_has(required)
    if not native_edge then
      if bundle[required] == nil then
        bundle[required] = Component.new(required, defaults)
      end
      __node_expand_component(
        bundle, order, expanded, visiting, required, bundle[required]
      )
    end
  end
  visiting[name] = nil
  expanded[name] = true
  if bundle[name] == nil then bundle[name] = Component.new(name, values) end
  table.insert(order, name)
end

local function __node_expand_bundle(components)
  local bundle, roots = {}, {}
  for name, values in pairs(components or {}) do
    bundle[name] = Component.new(name, values)
    table.insert(roots, name)
  end
  table.sort(roots)
  local order, expanded, visiting = {}, {}, {}
  for _, name in ipairs(roots) do
    __node_expand_component(bundle, order, expanded, visiting, name, bundle[name])
  end
  return bundle, order
end

local function __node_requirement_blockers(component, include_native)
  local blockers = {}
  for _, candidate in ipairs(Component.names()) do
    local schema = __node_component_schemas[candidate] or native_component_schema(candidate)
    if schema ~= nil and schema.requires ~= nil and
      schema.requires[component] ~= nil and
      (include_native or
        not (native_component_has(candidate) and native_component_has(component))) then
      table.insert(blockers, candidate)
    end
  end
  table.sort(blockers)
  return blockers
end
local function __node_removal_bundle(components)
  local pending, names, blockers = {}, {}, {}
  for _, name in ipairs(components or {}) do
    if type(name) ~= 'string' or name == '' then
      error('Component removal names must be non-empty strings')
    end
    if pending[name] then error('Duplicate component removal: ' .. name) end
    pending[name] = true
    table.insert(names, name)
    blockers[name] = __node_requirement_blockers(name, true)
  end
  table.sort(names)
  local order = {}
  while #order < #names do
    local selected = nil
    for _, name in ipairs(names) do
      if pending[name] then
        local blocked = false
        for _, blocker in ipairs(blockers[name]) do
          if pending[blocker] then blocked = true end
        end
        if not blocked then selected = name break end
      end
    end
    if selected == nil then error('Component removal dependencies contain a cycle') end
    pending[selected] = nil
    table.insert(order, selected)
  end
  return order, blockers
end

Resource = {}
local function __node_native_resource_value(name, value)
  local schema = native_resource_schema(name)
  if schema == nil then return value end
  local result = __node_merge(schema.defaults, value)
  local previous = __node_component_schemas[name]
  __node_component_schemas[name] = schema
  local valid, message = __node_validate_component(name, result)
  __node_component_schemas[name] = previous
  if not valid then error((message:gsub('^Component ', 'Resource '))) end
  return result
end
function Resource.insert(name, value)
  return resource_insert(name, __node_native_resource_value(name, value))
end
function Resource.has(name) return resource_has(name) end
function Resource.get(name) return resource_get(name) end
function Resource.remove(name) return resource_remove(name) end
function Resource.init(name, default)
  if resource_has(name) then return resource_get(name) end
  return resource_init(name, __node_native_resource_value(name, default))
end
function Resource.names() return resource_names() end
function Resource.schema(name) return native_resource_schema(name) end
function Resource.registered() return native_resource_names() end
function Resource.changes(name, cursor) return resource_changes(name, cursor) end

local __node_event_send = Event.send
local function __node_validated_event_payload(name, payload)
  local schema = native_event_schema(name)
  if schema ~= nil then
    local value = __node_merge(schema.defaults, payload)
    local previous = __node_component_schemas[name]
    __node_component_schemas[name] = schema
    local valid, message = __node_validate_component(name, value)
    __node_component_schemas[name] = previous
    if not valid then error((message:gsub('^Component ', 'Event '))) end
    payload = value
  end
  return payload
end
function Event.send(name, payload, source)
  return __node_event_send(
    name, __node_validated_event_payload(name, payload), source
  )
end
function Event.send_to(name, target, payload, source)
  return script_event_send_to(
    name, target, __node_validated_event_payload(name, payload), source
  )
end

Condition = {}
local function __node_condition_list(conditions)
  if type(conditions) ~= "table" then error("Conditions must be an array") end
  local result = {}
  for index, condition in ipairs(conditions) do
    if type(condition) ~= "function" then
      error("Condition " .. tostring(index) .. " must be a function")
    end
    table.insert(result, condition)
  end
  return result
end
function Condition.all(conditions)
  local values = __node_condition_list(conditions)
  return function(entity, delta)
    for _, condition in ipairs(values) do
      if not condition(entity, delta) then return false end
    end
    return true
  end
end
function Condition.any(conditions)
  local values = __node_condition_list(conditions)
  return function(entity, delta)
    for _, condition in ipairs(values) do
      if condition(entity, delta) then return true end
    end
    return false
  end
end
function Condition.negate(condition)
  if type(condition) ~= "function" then error("Condition must be a function") end
  return function(entity, delta) return not condition(entity, delta) end
end
function Condition.once()
  local pending = true
  return function(entity, delta)
    if not pending then return false end
    pending = false
    return true
  end
end
function Condition.every(interval, offset)
  offset = offset or 0
  if type(interval) ~= "number" or interval < 1 or interval % 1 ~= 0 then
    error("Condition interval must be a positive integer")
  end
  if type(offset) ~= "number" or offset < 0 or
      offset >= interval or offset % 1 ~= 0 then
    error("Condition offset must be an integer between 0 and interval - 1")
  end
  local evaluation = 0
  return function(entity, delta)
    local result = evaluation % interval == offset
    evaluation = evaluation + 1
    return result
  end
end

State = {}
local function __node_state_value(value)
  local kind = type(value)
  if kind ~= "string" and kind ~= "number" and kind ~= "boolean" then
    error("State values must be strings, numbers, or booleans")
  end
  return value
end
function State.define(name, initial)
  if __node_states[name] ~= nil then
    error("Duplicate state machine: " .. tostring(name))
  end
  __node_states[name] = { current = __node_state_value(initial) }
end
function State.has(name) return __node_states[name] ~= nil end
function State.get(name)
  local state = __node_states[name]
  if state == nil then error("Unknown state machine: " .. tostring(name)) end
  return state.current
end
function State.next(name)
  local state = __node_states[name]
  if state == nil then error("Unknown state machine: " .. tostring(name)) end
  return state.next
end
function State.set(name, value)
  local state = __node_states[name]
  if state == nil then error("Unknown state machine: " .. tostring(name)) end
  state.next = __node_state_value(value)
end
function State.scope(entity, name, value)
  local state = __node_states[name]
  if state == nil then error("Unknown state machine: " .. tostring(name)) end
  local scoped_value = __node_state_value(value)
  __node_state_scopes[entity] = { name = name, value = scoped_value }
  return entity
end
function State.spawn(name, value, components)
  local bundle = __node_expand_bundle(components or {})
  local entity = command_spawn(bundle)
  return State.scope(entity, name, value)
end

Commands = {}
function Commands.set_error_handler(handler)
  return command_set_error_handler(handler)
end
function Commands.apply_deferred() return command_flush() end
function Commands.apply_transactional() return command_flush_transactional() end
function Commands.spawn(components)
  local bundle = __node_expand_bundle(components)
  return command_spawn(bundle)
end
function Commands.spawn_batch(bundles)
  local expanded = {}
  for index, components in ipairs(bundles or {}) do
    expanded[index] = __node_expand_bundle(components)
  end
  return command_spawn_batch(expanded)
end
function Commands.add_batch(patches)
  if type(patches) ~= 'table' then
    error('Commands.add_batch patches must be an array')
  end
  local expanded, entities = {}, {}
  for index, patch in ipairs(patches) do
    if type(patch) ~= 'table' or type(patch.entity) ~= 'number' or
      type(patch.components) ~= 'table' then
      error('Component batch patch ' .. index .. ' requires entity and components')
    end
    local roots = {}
    for name, _ in pairs(patch.components) do table.insert(roots, name) end
    table.sort(roots)
    local bundle, order = __node_expand_bundle(patch.components)
    expanded[index] = {
      entity = patch.entity, bundle = bundle, order = order, roots = roots,
    }
    entities[index] = patch.entity
  end
  command_add_batch(expanded)
  return entities
end
function Commands.remove_batch(removals)
  if type(removals) ~= 'table' then
    error('Commands.remove_batch removals must be an array')
  end
  local expanded, entities = {}, {}
  for index, removal in ipairs(removals) do
    if type(removal) ~= 'table' or type(removal.entity) ~= 'number' or
      type(removal.components) ~= 'table' then
      error('Component batch removal ' .. index .. ' requires entity and components')
    end
    local order, blockers = __node_removal_bundle(removal.components)
    expanded[index] = {
      entity = removal.entity, order = order, blockers = blockers,
    }
    entities[index] = removal.entity
  end
  command_remove_batch(expanded)
  return entities
end
function Commands.despawn(entity) return entity_destroy(entity) end
function Commands.despawn_batch(entities)
  return entity_destroy_batch(entities or {}, false)
end
function Commands.despawn_recursive(entity) return entity_destroy_recursive(entity) end
function Commands.despawn_recursive_batch(roots)
  return entity_destroy_batch(roots or {}, true)
end
function Commands.add(entity, component, values)
  local bundle, order = __node_expand_bundle({ [component] = values or {} })
  return command_add_bundle(entity, bundle, order, component)
end
function Commands.remove(entity, component)
  return command_remove_component(
    entity, component, __node_requirement_blockers(component)
  )
end

local function __node_names(value)
  if value == nil then return {} end
  if type(value) == "string" then return { value } end
  return value
end

local function __node_append_unique(target, values)
  for _, value in ipairs(__node_names(values)) do
    local present = false
    for _, existing in ipairs(target) do
      if existing == value then present = true end
    end
    if not present then table.insert(target, value) end
  end
end

System = {}
function System.add(name, schedule, query, handler)
  if handler == nil then handler, query = query, nil end
  local systems = __node_systems[schedule]
  if systems == nil then error("Unknown schedule: " .. tostring(schedule)) end
  for _, system in ipairs(systems) do
    if system.name == name then error("Duplicate system: " .. tostring(name)) end
  end
  local options = query or {}
  local has_system_options = options.query ~= nil or options.before ~= nil or
    options.after ~= nil or options.in_set ~= nil or options.in_sets ~= nil or
    options.run_if ~= nil or
    options.events ~= nil or options.event_target ~= nil or
    options.event_include_broadcast ~= nil or options.local_state ~= nil or
    options.on_error ~= nil or
    options.in_state ~= nil or
    options.on_enter ~= nil or options.on_exit ~= nil or
    options.reads ~= nil or options.writes ~= nil or
    options.resource_reads ~= nil or options.resource_writes ~= nil or
    options.exclusive ~= nil or options.allow_ambiguous_with ~= nil
  local system_query = query
  if has_system_options then system_query = options.query end
  if options.on_error ~= nil and options.on_error ~= "continue" and
      type(options.on_error) ~= "function" then
    error("System on_error must be 'continue' or a function")
  end
  local reads = __node_names(options.reads)
  if system_query ~= nil then
    __node_append_unique(reads, system_query.fetch)
    __node_append_unique(reads, system_query.fetch_optional)
    __node_append_unique(reads, system_query.has)
  end
  local writes = __node_names(options.writes)
  if system_query ~= nil then
    __node_append_unique(writes, system_query.write)
  end
  local memberships = __node_names(options.in_sets or options.in_set)
  local sets = __node_system_sets[schedule]
  for _, set_name in ipairs(memberships) do
    if sets[set_name] == nil then sets[set_name] = { __implicit = true } end
  end
  table.insert(systems, {
    name = name,
    query = system_query,
    before = options.before or {},
    after = options.after or {},
    in_sets = memberships,
    run_if = options.run_if,
    events = options.events,
    event_target = options.event_target,
    event_include_broadcast = options.event_include_broadcast == true,
    reads = reads,
    writes = writes,
    resource_reads = __node_names(options.resource_reads),
    resource_writes = __node_names(options.resource_writes),
    exclusive = options.exclusive == true,
    allow_ambiguous_with = __node_names(options.allow_ambiguous_with),
    event_cursors = {},
    local_state = __node_copy(options.local_state or {}),
    on_error = options.on_error,
    in_state = options.in_state,
    on_enter = options.on_enter,
    on_exit = options.on_exit,
    handler = handler,
    owner = __node_plugin_stack[#__node_plugin_stack],
    cursor = { world_tick = 0 }
  })
end

function System.configure_set(name, schedule, options)
  local sets = __node_system_sets[schedule]
  if sets == nil then error("Unknown schedule: " .. tostring(schedule)) end
  if sets[name] ~= nil and not sets[name].__implicit then
    error("Duplicate system set: " .. tostring(name))
  end
  sets[name] = __node_copy(options or {})
  sets[name].__owner = __node_plugin_stack[#__node_plugin_stack]
end

Observer = {}
function Observer.add(name, component, lifecycle, schedule, handler)
  if lifecycle ~= "added" and lifecycle ~= "changed" and lifecycle ~= "removed" then
    error("Unknown component lifecycle: " .. tostring(lifecycle))
  end
  local query = {}
  query[lifecycle] = { component }
  return System.add(name, schedule, { query = query }, handler)
end

local function __node_order_systems(schedule)
  local systems = __node_systems[schedule] or {}
  local sets = __node_system_sets[schedule] or {}
  local outgoing, indegree = {}, {}
  for index, system in ipairs(systems) do
    outgoing[index], indegree[index] = {}, 0
  end
  local function targets(label)
    local result = {}
    for index, system in ipairs(systems) do
      local member = false
      for _, set_name in ipairs(system.in_sets) do
        if set_name == label then member = true end
      end
      if system.name == label or member then
        table.insert(result, index)
      end
    end
    if #result == 0 and sets[label] == nil then
      error("Unknown Lua system or set dependency: " .. tostring(label))
    end
    return result
  end
  for _, system in ipairs(systems) do
    if sets[system.name] ~= nil then
      error("Lua system and set share a name: " .. tostring(system.name))
    end
  end
  local visiting_sets, complete_sets = {}, {}
  local function visit_set(name)
    if complete_sets[name] then return end
    if visiting_sets[name] then
      error("Lua system set ordering contains a dependency cycle")
    end
    visiting_sets[name] = true
    local config = sets[name]
    for _, target in ipairs(__node_names(config.before)) do
      if sets[target] ~= nil then visit_set(target) end
    end
    for dependency, candidate in pairs(sets) do
      for _, target in ipairs(__node_names(candidate.after)) do
        if target == name then visit_set(dependency) end
      end
    end
    visiting_sets[name], complete_sets[name] = nil, true
  end
  for name, _ in pairs(sets) do visit_set(name) end
  local function edge(from, to)
    if from == to or outgoing[from][to] then return end
    outgoing[from][to] = true
    indegree[to] = indegree[to] + 1
  end
  for index, system in ipairs(systems) do
    for _, label in ipairs(__node_names(system.after)) do
      for _, dependency in ipairs(targets(label)) do edge(dependency, index) end
    end
    for _, label in ipairs(__node_names(system.before)) do
      for _, dependency in ipairs(targets(label)) do edge(index, dependency) end
    end
  end
  for set_name, config in pairs(sets) do
    local members = targets(set_name)
    for _, label in ipairs(__node_names(config.after)) do
      for _, dependency in ipairs(targets(label)) do
        for _, member in ipairs(members) do edge(dependency, member) end
      end
    end
    for _, label in ipairs(__node_names(config.before)) do
      for _, dependency in ipairs(targets(label)) do
        for _, member in ipairs(members) do edge(member, dependency) end
      end
    end
  end
  local function contains(values, expected)
    for _, value in ipairs(values or {}) do
      if value == expected then return true end
    end
    return false
  end
  local function intersection(first, second)
    local values, seen = {}, {}
    for _, value in ipairs(first or {}) do
      if contains(second, value) and not seen[value] then
        seen[value] = true
        table.insert(values, value)
      end
    end
    table.sort(values)
    return values
  end
  local function access_conflict(first, second)
    if first.exclusive or second.exclusive then return "exclusive world access" end
    local components = intersection(first.writes, second.reads)
    for _, value in ipairs(intersection(first.writes, second.writes)) do
      if not contains(components, value) then table.insert(components, value) end
    end
    for _, value in ipairs(intersection(first.reads, second.writes)) do
      if not contains(components, value) then table.insert(components, value) end
    end
    table.sort(components)
    if #components > 0 then return "components " .. table.concat(components, ", ") end
    local resources = intersection(first.resource_writes, second.resource_reads)
    for _, value in ipairs(intersection(first.resource_writes, second.resource_writes)) do
      if not contains(resources, value) then table.insert(resources, value) end
    end
    for _, value in ipairs(intersection(first.resource_reads, second.resource_writes)) do
      if not contains(resources, value) then table.insert(resources, value) end
    end
    table.sort(resources)
    if #resources > 0 then return "resources " .. table.concat(resources, ", ") end
    return nil
  end
  local function reaches(from, target, visited)
    if from == target then return true end
    visited = visited or {}
    if visited[from] then return false end
    visited[from] = true
    for next, _ in pairs(outgoing[from]) do
      if reaches(next, target, visited) then return true end
    end
    return false
  end
  for first = 1, #systems do
    for second = first + 1, #systems do
      local left, right = systems[first], systems[second]
      local allowed = contains(left.allow_ambiguous_with, right.name) or
        contains(right.allow_ambiguous_with, left.name)
      local conflict = access_conflict(left, right)
      if conflict ~= nil and not allowed and
        not reaches(first, second) and not reaches(second, first) then
        error("Unordered Lua system ambiguity between " .. left.name ..
          " and " .. right.name .. ": " .. conflict)
      end
    end
  end
  local plan_indegree, remaining = {}, {}
  for index = 1, #systems do
    plan_indegree[index], remaining[index] = indegree[index], true
  end
  local plan, planned = {}, 0
  while planned < #systems do
    local ready = {}
    for index = 1, #systems do
      if remaining[index] and plan_indegree[index] == 0 then
        table.insert(ready, index)
      end
    end
    if #ready == 0 then error("Lua system ordering contains a dependency cycle") end
    local batch_indices, batch_names = {}, {}
    for _, candidate in ipairs(ready) do
      local compatible = true
      for _, member in ipairs(batch_indices) do
        if access_conflict(systems[member], systems[candidate]) ~= nil then
          compatible = false
        end
      end
      if compatible then
        table.insert(batch_indices, candidate)
        table.insert(batch_names, systems[candidate].name)
      end
    end
    table.insert(plan, batch_names)
    for _, selected in ipairs(batch_indices) do
      remaining[selected], planned = nil, planned + 1
      for target, _ in pairs(outgoing[selected]) do
        plan_indegree[target] = plan_indegree[target] - 1
      end
    end
  end
  local result, used = {}, {}
  while #result < #systems do
    local selected = nil
    for index, system in ipairs(systems) do
      if not used[index] and indegree[index] == 0 then
        selected = index
        break
      end
    end
    if selected == nil then error("Lua system ordering contains a dependency cycle") end
    used[selected] = true
    table.insert(result, systems[selected])
    for target, _ in pairs(outgoing[selected]) do
      indegree[target] = indegree[target] - 1
    end
  end
  return result, plan
end

local function __node_run_systems(schedule, entity, delta)
  local schedule_started = diagnostic_now()
  local sets = __node_system_sets[schedule] or {}
  local set_conditions = {}
  for set_name, set in pairs(sets) do
    set_conditions[set_name] = set.run_if == nil or set.run_if(entity, delta)
  end
  for _, system in ipairs(__node_order_systems(schedule)) do
    local should_run = system.run_if == nil or system.run_if(entity, delta)
    for _, set_name in ipairs(system.in_sets) do
      if should_run and set_conditions[set_name] == false then
        should_run = false
      end
    end
    local function state_matches(condition, transition_key)
      if condition == nil then return true end
      local state = __node_states[condition.name]
      if state == nil then
        error("Unknown state machine: " .. tostring(condition.name))
      end
      if transition_key == nil then return state.current == condition.value end
      return state.transition ~= nil and
        state.transition[transition_key] == condition.value
    end
    if should_run then should_run = state_matches(system.in_state, nil) end
    if should_run then should_run = state_matches(system.on_enter, "to") end
    if should_run then should_run = state_matches(system.on_exit, "from") end
    if should_run then
      local event_batch = {}
      if system.events ~= nil then
        local event_target = system.event_target
        if event_target == 'self' then event_target = entity end
        if event_target ~= nil and type(event_target) ~= 'number' then
          error("System event_target must be an entity id or 'self'")
        end
        local event_result = Event.read_all(
          system.events,
          system.event_cursors,
          event_target,
          system.event_include_broadcast
        )
        system.event_cursors = event_result.cursors
        event_batch = event_result.events
      end
      local function run_handler(context)
        local started = diagnostic_now()
        local result = table.pack(pcall(
          system.handler, context, delta, event_batch, system.local_state
        ))
        if result[1] then
          __node_record_system(schedule, system.name, started, false)
          return true
        end
        __node_record_system(schedule, system.name, started, true)
        local error_handler = system.on_error
        if error_handler == nil then
          error_handler = __node_fallback_system_error_handler
        end
        local handled = error_handler == "continue"
        if type(error_handler) == "function" then
          handled = error_handler(
            tostring(result[2]), system.name, schedule
          ) == true
        end
        if not handled then error(result[2]) end
        return false
      end
      if system.query == nil then
        run_handler(entity)
      else
        local result = World.query_changes(system.query, system.cursor)
        system.cursor = result.cursor
        local context = result.entities
        if system.query.fetch ~= nil or system.query.fetch_optional ~= nil or
            system.query.has ~= nil or
            system.query.write ~= nil then
          context = result.rows
        end
        local succeeded = run_handler(context)
        if succeeded and system.query.write ~= nil then
          local write_names = __node_names(system.query.write)
          for _, row in ipairs(context) do
            for _, name in ipairs(write_names) do
              local valid, message = Component.validate(
                name, row.components[name]
              )
              if not valid then error(message) end
            end
          end
          commit_query_rows(context, write_names)
        end
      end
    else
      local diagnostic = __node_system_diagnostic(schedule, system.name)
      diagnostic.skips = diagnostic.skips + 1
    end
  end
  __node_record_schedule(schedule, schedule_started)
end

local function __node_apply_states()
  for name, state in pairs(__node_states) do
    if state.transition ~= nil then
      local expired = {}
      for entity, scope in pairs(__node_state_scopes) do
        if scope.name == name and scope.value == state.transition.from then
          table.insert(expired, entity)
        end
      end
      for _, entity in ipairs(expired) do
        __node_state_scopes[entity] = nil
        entity_destroy_recursive(entity)
      end
    end
    state.transition = nil
  end
  for name, state in pairs(__node_states) do
    local target = state.next
    state.next = nil
    if target ~= nil and target ~= state.current then
      local previous = state.current
      state.current = target
      state.transition = { name = name, from = previous, to = target }
      Event.send("state_changed", state.transition)
      Event.send("state_changed:" .. name, state.transition)
    end
  end
end

local function __node_plugin_definition(plugin, explicit_name)
  if type(plugin) == "function" then
    plugin = { name = explicit_name, build = plugin }
  end
  if type(plugin) ~= "table" or type(plugin.name) ~= "string" or
      plugin.name == "" or type(plugin.build) ~= "function" then
    error("Plugin group members require non-empty name and build function")
  end
  if plugin.finish ~= nil and type(plugin.finish) ~= "function" then
    error("Plugin finish hook must be a function: " .. plugin.name)
  end
  if plugin.cleanup ~= nil and type(plugin.cleanup) ~= "function" then
    error("Plugin cleanup hook must be a function: " .. plugin.name)
  end
  if plugin.dependencies ~= nil and type(plugin.dependencies) ~= "table" then
    error("Plugin dependencies must be a table: " .. plugin.name)
  end
  return {
    name = plugin.name, build = plugin.build, finish = plugin.finish,
    cleanup = plugin.cleanup, dependencies = plugin.dependencies or {},
    enabled = plugin.enabled ~= false,
  }
end

local function __node_plugin_group(name, members)
  if type(name) ~= "string" or name == "" then
    error("Plugin group name must be a non-empty string")
  end
  local result, names = { name = name, members = {} }, {}
  for _, raw in ipairs(members or {}) do
    local plugin = __node_plugin_definition(raw)
    if plugin.name == name then
      error("Plugin group " .. name .. " cannot contain itself")
    end
    if names[plugin.name] then
      error("Plugin group " .. name .. " contains " .. plugin.name .. " twice")
    end
    names[plugin.name] = true
    table.insert(result.members, plugin)
  end
  return result
end

local function __node_plugin_group_index(group, name)
  for index, plugin in ipairs(group.members) do
    if plugin.name == name then return index end
  end
  error("Plugin group " .. group.name .. " has no member " .. tostring(name))
end

local function __node_plugin_group_copy(group)
  return __node_plugin_group(group.name, group.members)
end

local function __node_plugin_group_new_member(group, plugin)
  plugin = __node_plugin_definition(plugin)
  for _, member in ipairs(group.members) do
    if member.name == plugin.name then
      error("Plugin group " .. group.name .. " already contains " .. plugin.name)
    end
  end
  return plugin
end

PluginGroup = {}
function PluginGroup.new(name, members)
  return __node_plugin_group(name, members)
end
function PluginGroup.disable(group, name)
  local result = __node_plugin_group_copy(group)
  result.members[__node_plugin_group_index(result, name)].enabled = false
  return result
end
function PluginGroup.enable(group, name)
  local result = __node_plugin_group_copy(group)
  result.members[__node_plugin_group_index(result, name)].enabled = true
  return result
end
function PluginGroup.set(group, plugin)
  local result = __node_plugin_group_copy(group)
  local replacement = __node_plugin_definition(plugin)
  local index = __node_plugin_group_index(result, replacement.name)
  local enabled = result.members[index].enabled
  result.members[index] = replacement
  result.members[index].enabled = enabled
  return result
end
function PluginGroup.add(group, plugin)
  local result = __node_plugin_group_copy(group)
  table.insert(result.members, __node_plugin_group_new_member(result, plugin))
  return result
end
function PluginGroup.add_before(group, target, plugin)
  local result = __node_plugin_group_copy(group)
  local index = __node_plugin_group_index(result, target)
  table.insert(result.members, index,
    __node_plugin_group_new_member(result, plugin))
  return result
end
function PluginGroup.add_after(group, target, plugin)
  local result = __node_plugin_group_copy(group)
  local index = __node_plugin_group_index(result, target)
  table.insert(result.members, index + 1,
    __node_plugin_group_new_member(result, plugin))
  return result
end
function PluginGroup.members(group)
  local result = {}
  for index, plugin in ipairs(group.members) do
    result[index] = { name = plugin.name, enabled = plugin.enabled }
  end
  return result
end

App = { api_version = 2 }
local function __node_remove_plugin_contributions(name)
  local contribution = __node_plugin_contributions[name]
  if contribution == nil then return end
  for schedule, systems in pairs(__node_systems) do
    for index = #systems, 1, -1 do
      if systems[index].owner == name then
        local diagnostic = __node_schedule_diagnostics[schedule]
        if diagnostic ~= nil then diagnostic.systems[systems[index].name] = nil end
        table.remove(systems, index)
      end
    end
    local sets = __node_system_sets[schedule] or {}
    for set_name, set in pairs(sets) do
      if set.__owner == name then sets[set_name] = nil end
    end
  end
  for index = #contribution.components, 1, -1 do
    local component = contribution.components[index]
    runtime_component_undefine(component)
    __node_component_schemas[component] = nil
  end
  for index = #contribution.schedules, 1, -1 do
    local schedule = contribution.schedules[index]
    if __node_active_schedules[schedule] then
      error('Cannot unload active Lua schedule ' .. schedule)
    end
    __node_systems[schedule], __node_system_sets[schedule] = nil, nil
    __node_schedule_diagnostics[schedule] = nil
    __node_schedule_owners[schedule] = nil
  end
  for index = #contribution.modules, 1, -1 do
    local module_name, shared = contribution.modules[index], false
    for owner, other in pairs(__node_plugin_contributions) do
      if owner ~= name and __node_plugins[owner] == 'installed' then
        for _, candidate in ipairs(other.modules) do
          if candidate == module_name then shared = true break end
        end
      end
      if shared then break end
    end
    if not shared then Module.unload(module_name) end
  end
  __node_plugin_contributions[name] = nil
end

local function __node_preflight_plugin_removal(name)
  local owned_labels, owned_sets = {}, {}
  for schedule, systems in pairs(__node_systems) do
    for _, system in ipairs(systems) do
      if system.owner == name then
        if __node_active_schedules[schedule] then
          error('Cannot unload Lua plugin ' .. name ..
            '; schedule ' .. schedule .. ' is active')
        end
        owned_labels[system.name] = true
        for _, set_name in ipairs(system.in_sets or {}) do
          local set = (__node_system_sets[schedule] or {})[set_name]
          if set ~= nil and set.__owner == name then owned_sets[set_name] = true end
        end
      end
    end
    for set_name, set in pairs(__node_system_sets[schedule] or {}) do
      if set.__owner == name then owned_sets[set_name] = true end
    end
  end
  for _, systems in pairs(__node_systems) do
    for _, system in ipairs(systems) do
      if system.owner ~= name then
        for _, dependency in ipairs(system.before or {}) do
          if owned_labels[dependency] or owned_sets[dependency] then
            error('Cannot unload Lua plugin ' .. name ..
              '; system ' .. system.name .. ' references ' .. dependency)
          end
        end
        for _, dependency in ipairs(system.after or {}) do
          if owned_labels[dependency] or owned_sets[dependency] then
            error('Cannot unload Lua plugin ' .. name ..
              '; system ' .. system.name .. ' references ' .. dependency)
          end
        end
        for _, membership in ipairs(system.in_sets or {}) do
          if owned_sets[membership] then
            error('Cannot unload Lua plugin ' .. name ..
              '; system ' .. system.name .. ' belongs to ' .. membership)
          end
        end
      end
    end
  end
end

local function __node_plugin_dependency_names(definition)
  local result = {}
  for _, raw in ipairs(definition.dependencies or {}) do
    result[__node_plugin_definition(raw).name] = true
  end
  return result
end

function App.add_plugin(name, plugin)
  if type(name) ~= "string" or name == "" then
    error("Plugin name must be a non-empty string")
  end
  local definition = __node_plugin_definition(plugin, name)
  if definition.name ~= name then
    error("Plugin definition name does not match " .. name)
  end
  local state = __node_plugins[name]
  if state == "installed" then return false end
  if state == "installing" then
    local chain = {}
    for _, value in ipairs(__node_plugin_stack) do
      table.insert(chain, value)
    end
    table.insert(chain, name)
    error("Lua plugin dependency cycle: " .. table.concat(chain, " -> "))
  end
  __node_plugins[name] = "installing"
  __node_plugin_contributions[name] = {
    components = {}, schedules = {}, modules = {}
  }
  table.insert(__node_plugin_stack, name)
  local ok, failure = pcall(function()
    local dependencies, ordered_dependencies = {}, {}
    for _, raw_dependency in ipairs(definition.dependencies) do
      local dependency = __node_plugin_definition(raw_dependency)
      if dependencies[dependency.name] then
        error("Plugin " .. name .. " declares duplicate dependency " ..
          dependency.name)
      end
      dependencies[dependency.name] = true
      table.insert(ordered_dependencies, dependency)
    end
    for _, dependency in ipairs(ordered_dependencies) do
      App.add_plugin(dependency.name, dependency)
    end
    definition.build()
  end)
  table.remove(__node_plugin_stack)
  if not ok then
    local rollback_ok, rollback_failure = pcall(
      __node_remove_plugin_contributions, name
    )
    __node_plugins[name] = nil
    if not rollback_ok then
      error("Failed to install Lua plugin '" .. name .. "': " ..
        tostring(failure) .. "; rollback failed: " .. tostring(rollback_failure))
    end
    error("Failed to install Lua plugin '" .. name .. "': " .. tostring(failure))
  end
  __node_plugins[name] = "installed"
  __node_plugin_definitions[name] = definition
  table.insert(__node_plugin_order, name)
  if __node_plugins_sealed and definition.finish ~= nil then
    local finished, finish_failure = pcall(definition.finish)
    if not finished then
      pcall(definition.cleanup or function() end)
      __node_remove_plugin_contributions(name)
      __node_plugins[name], __node_plugin_definitions[name] = nil, nil
      table.remove(__node_plugin_order)
      error("Failed to finish Lua plugin '" .. name .. "': " ..
        tostring(finish_failure))
    end
  end
  __node_plugins_cleaned = false
  return true
end
App.load_plugin = App.add_plugin
function App.has_plugin(name)
  return __node_plugins[name] == "installed"
end
function App.plugins()
  local result = {}
  for index, name in ipairs(__node_plugin_order) do result[index] = name end
  return result
end
function App.add_plugin_group(group)
  local validated = __node_plugin_group(group.name, group.members)
  return App.add_plugin(validated.name, function()
    for _, plugin in ipairs(validated.members) do
      if plugin.enabled then App.add_plugin(plugin.name, plugin) end
    end
  end)
end

function App.unload_plugin(name, cascade)
  if __node_plugins[name] ~= 'installed' then return {} end
  local removed = {}
  local function unload(target)
    for index = #__node_plugin_order, 1, -1 do
      local candidate = __node_plugin_order[index]
      if candidate ~= target and __node_plugins[candidate] == 'installed' then
        local dependencies = __node_plugin_dependency_names(
          __node_plugin_definitions[candidate]
        )
        if dependencies[target] then
          if not cascade then
            error('Cannot unload Lua plugin ' .. target ..
              '; required by ' .. candidate)
          end
          unload(candidate)
        end
      end
    end
    __node_preflight_plugin_removal(target)
    local definition = __node_plugin_definitions[target]
    if definition.cleanup ~= nil then definition.cleanup() end
    __node_remove_plugin_contributions(target)
    __node_plugins[target], __node_plugin_definitions[target] = nil, nil
    for index = #__node_plugin_order, 1, -1 do
      if __node_plugin_order[index] == target then
        table.remove(__node_plugin_order, index)
        break
      end
    end
    table.insert(removed, target)
  end
  unload(name)
  return removed
end

function App.reload_plugin(name, plugin, cascade)
  local definitions = {}
  for installed, definition in pairs(__node_plugin_definitions) do
    definitions[installed] = definition
  end
  local removed = App.unload_plugin(name, cascade)
  App.load_plugin(name, plugin)
  if cascade then
    for index = #removed, 1, -1 do
      local dependent = removed[index]
      if dependent ~= name and definitions[dependent] ~= nil then
        App.load_plugin(dependent, definitions[dependent])
      end
    end
  end
  return true
end

local function __node_finish_plugins()
  if __node_plugins_sealed then return end
  __node_plugins_sealed = true
  for _, name in ipairs(__node_plugin_order) do
    local finish = __node_plugin_definitions[name].finish
    if finish ~= nil then finish() end
  end
end

local function __node_cleanup_plugins()
  if __node_plugins_cleaned then return end
  __node_plugins_cleaned = true
  local first_failure = nil
  for index = #__node_plugin_order, 1, -1 do
    local cleanup = __node_plugin_definitions[__node_plugin_order[index]].cleanup
    if cleanup ~= nil then
      local ok, failure = pcall(cleanup)
      if not ok and first_failure == nil then first_failure = failure end
    end
  end
  if first_failure ~= nil then error(first_failure) end
end
function App.set_error_handler(handler)
  if handler ~= nil and handler ~= "continue" and type(handler) ~= "function" then
    error("App error handler must be nil, 'continue', or a function")
  end
  __node_fallback_system_error_handler = handler
end
function App.add_system(name, schedule, query, handler)
  return System.add(name, schedule, query, handler)
end
function App.add_apply_deferred(name, schedule, options)
  local config = __node_copy(options or {})
  config.exclusive = true
  return System.add(name, schedule, config, function()
    Commands.apply_deferred()
  end)
end
function App.configure_set(name, schedule, options)
  return System.configure_set(name, schedule, options)
end
function App.add_schedule(name)
  if type(name) ~= 'string' or name == '' then
    error('Schedule name must be a non-empty string')
  end
  if __node_systems[name] ~= nil then
    error('Duplicate schedule: ' .. tostring(name))
  end
  __node_systems[name], __node_system_sets[name] = {}, {}
  local owner = __node_plugin_stack[#__node_plugin_stack]
  __node_schedule_owners[name] = owner
  if owner ~= nil then
    table.insert(__node_plugin_contributions[owner].schedules, name)
  end
end
function App.schedules()
  local names = {}
  for name in pairs(__node_systems) do table.insert(names, name) end
  table.sort(names)
  return names
end
function App.schedule_plan(name)
  if __node_systems[name] == nil then
    error('Unknown schedule: ' .. tostring(name))
  end
  local _, plan = __node_order_systems(name)
  return plan
end
function App.schedule_diagnostics(name)
  if __node_systems[name] == nil then
    error('Unknown schedule: ' .. tostring(name))
  end
  local source = __node_diagnostic(name)
  local result = {
    name = name, runs = source.runs,
    last_microseconds = source.last_microseconds,
    total_microseconds = source.total_microseconds,
    max_microseconds = source.max_microseconds,
    systems = {}
  }
  for _, registered in ipairs(__node_systems[name]) do
    local system = __node_system_diagnostic(name, registered.name)
    table.insert(result.systems, {
      name = registered.name, runs = system.runs, skips = system.skips,
      failures = system.failures, last_microseconds = system.last_microseconds,
      total_microseconds = system.total_microseconds,
      max_microseconds = system.max_microseconds
    })
  end
  return result
end
function App.clear_schedule_diagnostics(name)
  if name == nil then
    __node_schedule_diagnostics = {}
    return
  end
  if __node_systems[name] == nil then
    error('Unknown schedule: ' .. tostring(name))
  end
  __node_schedule_diagnostics[name] = nil
end
function App.run_schedule(name, entity, delta)
  if __node_systems[name] == nil then
    error('Unknown schedule: ' .. tostring(name))
  end
  if __node_active_schedules[name] then
    error('Recursive schedule execution: ' .. tostring(name))
  end
  __node_active_schedules[name] = true
  local results = table.pack(pcall(__node_run_systems, name, entity, delta or 0))
  __node_active_schedules[name] = nil
  if not results[1] then error(results[2]) end
end
function App.request_exit(code, reason)
  return app_request_exit(code, reason)
end
function App.exit_requested()
  return app_exit_requested()
end
function App.exit_info()
  return app_exit_info()
end

function Node.add_component(entity, component, data)
  local bundle, order = __node_expand_bundle({ [component] = data or {} })
  return add_component_bundle(entity, bundle, order, { component })
end
function Node.remove_component(entity, component)
  local active = {}
  for _, candidate in ipairs(__node_requirement_blockers(component)) do
    if entity_has_component(entity, candidate) then table.insert(active, candidate) end
  end
  if #active > 0 then
    error('Cannot remove component ' .. component .. '; required by ' .. table.concat(active, ', '))
  end
  return remove_component(entity, component)
end
function Node.set_value(entity, component, key, value)
  local data = __node_copy(get_component(entity, component) or {})
  data[key] = value
  return add_component(entity, component, Component.new(component, data))
end

Prefab = {}
local function __node_validate_prefab_definition(name, definition)
  if type(name) ~= 'string' or name == '' then
    error('Prefab name must be a non-empty string')
  end
  local kind = type(definition)
  if kind ~= 'function' and kind ~= 'table' then
    error('Prefab ' .. name .. ' must be a factory function or definition table')
  end
  if kind == 'table' then
    if definition.extends ~= nil and
      (type(definition.extends) ~= 'string' or definition.extends == '') then
      error('Prefab ' .. name .. ' extends must be a non-empty string')
    end
    if definition.components ~= nil and type(definition.components) ~= 'table' then
      error('Prefab ' .. name .. ' components must be a table')
    end
    if definition.children ~= nil and type(definition.children) ~= 'table' then
      error('Prefab ' .. name .. ' children must be an array')
    end
    if definition.setup ~= nil and type(definition.setup) ~= 'function' then
      error('Prefab ' .. name .. ' setup must be a function')
    end
  end
end
function Prefab.define(name, definition)
  __node_validate_prefab_definition(name, definition)
  __node_prefabs[name] = type(definition) == 'table' and
    __node_copy(definition) or definition
  __node_prefab_revision = __node_prefab_revision + 1
  __node_prefab_revisions[name] = (__node_prefab_revisions[name] or 0) + 1
end
function Prefab.define_variant(name, base, definition)
  if __node_prefabs[base] == nil then
    error('Unknown base prefab: ' .. tostring(base))
  end
  if type(definition) ~= 'table' then
    error('Prefab variant definition must be a table')
  end
  local variant = __node_copy(definition)
  if variant.extends ~= nil and variant.extends ~= base then
    error('Prefab variant extends conflicts with base ' .. base)
  end
  variant.extends = base
  Prefab.define(name, variant)
end
function Prefab.has(name) return __node_prefabs[name] ~= nil end
function Prefab.names()
  local result = {}
  for name in pairs(__node_prefabs) do table.insert(result, name) end
  table.sort(result)
  return result
end
function Prefab.inspect(name)
  local definition = __node_prefabs[name]
  if type(definition) ~= 'table' then return nil end
  return __node_copy(definition)
end
function Prefab.variants(name)
  if __node_prefabs[name] == nil then
    error('Unknown Lua prefab: ' .. tostring(name))
  end
  local result = {}
  for candidate, definition in pairs(__node_prefabs) do
    local cursor, visited = definition, {}
    while type(cursor) == 'table' and cursor.extends ~= nil do
      if cursor.extends == name then
        table.insert(result, candidate)
        break
      end
      if visited[cursor.extends] then break end
      visited[cursor.extends] = true
      cursor = __node_prefabs[cursor.extends]
    end
  end
  table.sort(result)
  return result
end
local function __node_resolve_prefab(name, visiting, result)
  local definition = __node_prefabs[name]
  if definition == nil then error('Unknown Lua prefab: ' .. tostring(name)) end
  if type(definition) == 'function' then
    table.insert(result.setups, definition)
    return
  end
  if visiting[name] then error('Prefab inheritance cycle contains ' .. name) end
  visiting[name] = true
  if definition.extends ~= nil then
    __node_resolve_prefab(definition.extends, visiting, result)
  end
  for component, values in pairs(definition.components or {}) do
    result.components[component] = __node_merge(result.components[component], values)
  end
  for _, child in ipairs(definition.children or {}) do
    table.insert(result.children, __node_copy(child))
  end
  if definition.setup ~= nil then table.insert(result.setups, definition.setup) end
  visiting[name] = nil
end
local function __node_prefab_stamp(name)
  local parts, visited, cursor = {}, {}, name
  while cursor ~= nil do
    if visited[cursor] then break end
    visited[cursor] = true
    table.insert(parts, cursor .. ':' .. tostring(__node_prefab_revisions[cursor] or 0))
    local definition = __node_prefabs[cursor]
    cursor = type(definition) == 'table' and definition.extends or nil
  end
  return table.concat(parts, '|')
end
local function __node_validate_prefab_graph(name, visiting, visited)
  if visited[name] then return end
  local definition = __node_prefabs[name]
  if definition == nil then error('Unknown Lua prefab: ' .. tostring(name)) end
  if type(definition) == 'function' then
    visited[name] = true
    return
  end
  if visiting[name] then error('Prefab composition cycle contains ' .. name) end
  visiting[name] = true
  if definition.extends ~= nil then
    __node_validate_prefab_graph(definition.extends, visiting, visited)
  end
  for index, child in ipairs(definition.children or {}) do
    if type(child) ~= 'table' or type(child.prefab) ~= 'string' or
      child.prefab == '' then
      error('Prefab ' .. name .. ' child ' .. index .. ' requires prefab')
    end
    __node_validate_prefab_graph(child.prefab, visiting, visited)
  end
  visiting[name] = nil
  visited[name] = true
end
local function __node_validate_prefab_data(name, overrides)
  local definition = __node_prefabs[name]
  if type(definition) == 'function' then return end
  local resolved = { components = {}, children = {}, setups = {} }
  __node_resolve_prefab(name, {}, resolved)
  for component, values in pairs(overrides or {}) do
    resolved.components[component] = __node_merge(
      resolved.components[component], values
    )
  end
  __node_expand_bundle(resolved.components)
  for _, child in ipairs(resolved.children) do
    __node_validate_prefab_data(child.prefab, child.components)
  end
end
function Prefab.define_all(definitions)
  if type(definitions) ~= 'table' then
    error('Prefab definitions must be a table')
  end
  local names, staged, previous, existed = {}, {}, {}, {}
  for name, definition in pairs(definitions) do
    __node_validate_prefab_definition(name, definition)
    table.insert(names, name)
    staged[name] = __node_copy(definition)
    previous[name] = __node_prefabs[name]
    existed[name] = __node_prefabs[name] ~= nil
  end
  table.sort(names)
  for _, name in ipairs(names) do __node_prefabs[name] = staged[name] end
  local valid, failure = pcall(function()
    local visited = {}
    for _, name in ipairs(names) do
      __node_validate_prefab_graph(name, {}, visited)
      __node_validate_prefab_data(name)
    end
  end)
  if not valid then
    for _, name in ipairs(names) do
      __node_prefabs[name] = existed[name] and previous[name] or nil
    end
    error(failure)
  end
  __node_prefab_revision = __node_prefab_revision + 1
  for _, name in ipairs(names) do
    __node_prefab_revisions[name] = (__node_prefab_revisions[name] or 0) + 1
  end
  return names
end
local function __node_register_prefab_catalog(source, handle)
  local catalog = Json.decode(source)
  if type(catalog) ~= 'table' then error('Prefab catalog must contain an object') end
  if catalog.version ~= 1 then
    error('Unsupported prefab catalog version: ' .. tostring(catalog.version))
  end
  if type(catalog.prefabs) ~= 'table' then
    error('Prefab catalog requires a prefabs object')
  end
  return {
    handle = handle,
    version = catalog.version,
    names = Prefab.define_all(catalog.prefabs),
  }
end
function Prefab.load(path)
  local handle = Assets.load_text(path)
  if __node_prefab_asset_scope == nil then
    __node_prefab_asset_scope = Assets.scope('lua-prefab-catalogs')
  end
  Assets.retain(__node_prefab_asset_scope, handle)
  __node_prefab_catalog_handles[path] = handle
  return __node_register_prefab_catalog(Assets.text_recursive(handle), handle)
end
function Prefab.reload(handle, propagate)
  local result = __node_register_prefab_catalog(Assets.reload(handle), handle)
  if propagate then
    for _, name in ipairs(result.names) do Prefab.propagate(name) end
  end
  return result
end
function __node_capture_prefab_state()
  return {
    prefabs = __node_copy(__node_prefabs),
    catalog_handles = __node_copy(__node_prefab_catalog_handles),
    instances = __node_copy(__node_prefab_instances),
    revision = __node_prefab_revision,
    revisions = __node_copy(__node_prefab_revisions),
  }
end
function __node_restore_prefab_state(snapshot)
  __node_prefabs = __node_copy(snapshot.prefabs)
  __node_prefab_catalog_handles = __node_copy(snapshot.catalog_handles)
  __node_prefab_instances = __node_copy(snapshot.instances)
  __node_prefab_revision = snapshot.revision
  __node_prefab_revisions = __node_copy(snapshot.revisions)
end
function __node_refresh_prefab_catalog(path, propagate)
  local handle = __node_prefab_catalog_handles[path]
  if handle == nil then return false end
  local result = __node_register_prefab_catalog(
    Assets.text_recursive(handle), handle
  )
  if propagate then
    for _, name in ipairs(result.names) do Prefab.propagate(name) end
  end
  return true
end
local function __node_validate_deferred_prefab(name)
  local definition = __node_prefabs[name]
  if type(definition) == 'function' then
    error('Prefab.spawn requires data prefabs without setup hooks: ' .. name)
  end
  local resolved = { components = {}, children = {}, setups = {} }
  __node_resolve_prefab(name, {}, resolved)
  if #resolved.setups > 0 then
    error('Prefab.spawn requires data prefabs without setup hooks: ' .. name)
  end
  for _, child in ipairs(resolved.children) do
    __node_validate_deferred_prefab(child.prefab)
  end
end
local function __node_prefab_bundle(name, x, y, z, overrides)
  local resolved = { components = {}, children = {}, setups = {} }
  __node_resolve_prefab(name, {}, resolved)
  for component, values in pairs(overrides or {}) do
    resolved.components[component] = __node_merge(
      resolved.components[component], values
    )
  end
  resolved.components.transform = __node_merge(
    resolved.components.transform, { x = x or 0, y = y or 0, z = z or 0 }
  )
  resolved.components.properties = __node_merge(
    resolved.components.properties, { prefab = name }
  )
  local groups, seen = {}, {}
  for _, group in ipairs(
    resolved.components.groups and resolved.components.groups.values or {}
  ) do
    if not seen[group] then table.insert(groups, group) seen[group] = true end
  end
  for _, group in ipairs({ 'script_spawned', name }) do
    if not seen[group] then table.insert(groups, group) seen[group] = true end
  end
  resolved.components.groups = { values = groups }
  return resolved.components, resolved.children
end
local function __node_collect_prefab_spawn(
  entries, bundles, name, path, x, y, z, overrides, parent
)
  local bundle, children = __node_prefab_bundle(name, x, y, z, overrides)
  local index = #entries + 1
  table.insert(entries, { path = path, parent = parent })
  table.insert(bundles, bundle)
  for child_index, child in ipairs(children) do
    local child_name = child.name or tostring(child_index)
    local child_path = child.path or (path .. '/' .. child_name)
    __node_collect_prefab_spawn(
      entries, bundles,
      child.prefab, child_path,
      (x or 0) + (child.x or 0),
      (y or 0) + (child.y or 0),
      (z or 0) + (child.z or 0),
      child.components, index
    )
  end
  return index
end
function Prefab.spawn(name, path, x, y, z, overrides)
  return Prefab.spawn_batch({{
    name = name, path = path, x = x, y = y, z = z,
    components = overrides,
  }})[1]
end
function Prefab.spawn_batch(requests)
  if type(requests) ~= 'table' then
    error('Prefab.spawn_batch requests must be an array')
  end
  for index, request in ipairs(requests) do
    if type(request) ~= 'table' or type(request.name) ~= 'string' or
      request.name == '' or type(request.path) ~= 'string' or
      request.path == '' then
      error('Prefab spawn request ' .. index .. ' requires name and path')
    end
    __node_validate_prefab_graph(request.name, {}, {})
    __node_validate_prefab_data(request.name, request.components)
    __node_validate_deferred_prefab(request.name)
  end
  local entries, bundles, roots = {}, {}, {}
  for _, request in ipairs(requests) do
    table.insert(roots, __node_collect_prefab_spawn(
      entries, bundles, request.name, request.path,
      request.x or 0, request.y or 0, request.z or 0,
      request.components, nil
    ))
  end
  local entities = Commands.spawn_batch(bundles)
  for index, entry in ipairs(entries) do
    command_set_path(entities[index], entry.path)
  end
  for index, entry in ipairs(entries) do
    if entry.parent ~= nil then
      Node.set_parent(entities[index], entities[entry.parent])
    end
  end
  local result = {}
  for _, index in ipairs(roots) do table.insert(result, entities[index]) end
  return result
end
function Prefab.instantiate(name, path, x, y, z, overrides)
  local definition = __node_prefabs[name]
  if definition == nil then error('Unknown Lua prefab: ' .. tostring(name)) end
  if type(definition) == 'function' then
    local entity = _engine_instantiate_empty(name, path, x or 0, y or 0, z or 0)
    definition(entity)
    for component, values in pairs(overrides or {}) do
      Node.add_component(entity, component, values)
    end
    return entity
  end
  __node_validate_prefab_graph(name, {}, {})
  local resolved = { components = {}, children = {}, setups = {} }
  __node_resolve_prefab(name, {}, resolved)
  for component, values in pairs(overrides or {}) do
    resolved.components[component] = __node_merge(resolved.components[component], values)
  end
  local bundle = __node_expand_bundle(resolved.components)
  local entity = _engine_instantiate_bundle(
    name, path, x or 0, y or 0, z or 0, bundle
  )
  for _, setup in ipairs(resolved.setups) do setup(entity) end
  local children = {}
  for index, child in ipairs(resolved.children) do
    if type(child) ~= 'table' or type(child.prefab) ~= 'string' then
      error('Prefab ' .. name .. ' child ' .. index .. ' requires prefab')
    end
    local child_name = child.name or tostring(index)
    local child_path = child.path or (path .. '/' .. child_name)
    local child_entity = Prefab.instantiate(
      child.prefab, child_path,
      (x or 0) + (child.x or 0),
      (y or 0) + (child.y or 0),
      (z or 0) + (child.z or 0),
      child.components
    )
    Node.set_parent(child_entity, entity)
    children[child.name or tostring(index)] = child_entity
  end
  __node_prefab_instances[entity] = {
    entity = entity, prefab = name, path = path,
    x = x or 0, y = y or 0, z = z or 0,
    overrides = __node_copy(overrides or {}),
    applied = __node_copy(bundle),
    children = children, revision = __node_prefab_revision,
    stamp = __node_prefab_stamp(name),
  }
  return entity
end

local function __node_prefab_equal(left, right, seen)
  if type(left) ~= type(right) then return false end
  if type(left) ~= 'table' then return left == right end
  if left == right then return true end
  seen = seen or {}
  if seen[left] == right then return true end
  seen[left] = right
  for key, value in pairs(left) do
    if not __node_prefab_equal(value, right[key], seen) then return false end
  end
  for key in pairs(right) do
    if left[key] == nil then return false end
  end
  return true
end

local function __node_prefab_three_way(previous, current, desired)
  if __node_prefab_equal(current, previous) then return __node_copy(desired) end
  if type(previous) ~= 'table' or type(current) ~= 'table' or
    type(desired) ~= 'table' then
    return __node_copy(current)
  end
  local result, keys = {}, {}
  for key in pairs(previous) do keys[key] = true end
  for key in pairs(current) do keys[key] = true end
  for key in pairs(desired) do keys[key] = true end
  for key in pairs(keys) do
    local value = __node_prefab_three_way(previous[key], current[key], desired[key])
    if value ~= nil then result[key] = value end
  end
  return result
end

local function __node_prefab_resolved_components(name, overrides)
  local resolved = { components = {}, children = {}, setups = {} }
  __node_resolve_prefab(name, {}, resolved)
  for component, values in pairs(overrides or {}) do
    resolved.components[component] = __node_merge(
      resolved.components[component], values
    )
  end
  local bundle = __node_expand_bundle(resolved.components)
  return bundle
end

function Prefab.instance(entity)
  local record = __node_prefab_instances[entity]
  if record == nil then return nil end
  if not World.exists(entity) then
    __node_prefab_instances[entity] = nil
    return nil
  end
  return {
    entity = entity, prefab = record.prefab, path = record.path,
    revision = record.revision, current_revision = __node_prefab_revision,
    stale = record.stamp ~= __node_prefab_stamp(record.prefab),
    overrides = __node_copy(record.overrides),
    children = __node_copy(record.children),
  }
end

function Prefab.instances(name)
  local result = {}
  for entity, record in pairs(__node_prefab_instances) do
    if not World.exists(entity) then
      __node_prefab_instances[entity] = nil
    elseif name == nil or record.prefab == name then
      table.insert(result, entity)
    end
  end
  table.sort(result)
  return result
end

function Prefab.diff(entity)
  local record = __node_prefab_instances[entity]
  if record == nil or not World.exists(entity) then return nil end
  local desired = __node_prefab_resolved_components(
    record.prefab, record.overrides
  )
  local changed = {}
  local keys = {}
  for component in pairs(record.applied) do keys[component] = true end
  for component in pairs(desired) do keys[component] = true end
  for component in pairs(keys) do
    local current = get_component(entity, component)
    if not __node_prefab_equal(current, desired[component]) then
      changed[component] = {
        previous = __node_copy(record.applied[component]),
        current = __node_copy(current),
        prefab = __node_copy(desired[component]),
      }
    end
  end
  return {
    entity = entity, prefab = record.prefab,
    stale = record.stamp ~= __node_prefab_stamp(record.prefab),
    components = changed,
  }
end

local function __node_prefab_inherits(candidate, base)
  if candidate == base then return true end
  local definition, visited = __node_prefabs[candidate], {}
  while type(definition) == 'table' and definition.extends ~= nil do
    if definition.extends == base then return true end
    if visited[definition.extends] then return false end
    visited[definition.extends] = true
    definition = __node_prefabs[definition.extends]
  end
  return false
end

local function __node_refresh_prefab_instance(record)
  local desired = __node_prefab_resolved_components(
    record.prefab, record.overrides
  )
  local keys = {}
  for component in pairs(record.applied) do keys[component] = true end
  for component in pairs(desired) do keys[component] = true end
  for component in pairs(keys) do
    if component ~= 'transform' then
      local previous = record.applied[component]
      local current = get_component(record.entity, component)
      local value = __node_prefab_three_way(previous, current, desired[component])
      if value == nil then
        if current ~= nil then Node.remove_component(record.entity, component) end
      else
        Node.add_component(record.entity, component, value)
      end
    end
  end
  record.applied = __node_copy(desired)
  record.revision = __node_prefab_revision
  record.stamp = __node_prefab_stamp(record.prefab)
end

function Prefab.propagate(name)
  if __node_prefabs[name] == nil then
    error('Unknown Lua prefab: ' .. tostring(name))
  end
  local updated = {}
  for entity, record in pairs(__node_prefab_instances) do
    if not World.exists(entity) then
      __node_prefab_instances[entity] = nil
    elseif __node_prefab_inherits(record.prefab, name) then
      __node_refresh_prefab_instance(record)
      table.insert(updated, entity)
    end
  end
  table.sort(updated)
  return updated
end
function instantiate(name, path, x, y, z, overrides)
  return Prefab.instantiate(name, path, x, y, z, overrides)
end

$source

function __node_dispatch(callback, entity, delta)
  local handler = _G[callback]
  if handler ~= nil then
    return handler(entity, delta)
  end
end

function __node_ready(entity)
  __node_finish_plugins()
  __node_run_systems("startup", entity, 0)
  local result = __node_dispatch("ready", entity, 0)
  __node_apply_states()
  return result
end

function __node_tick(schedule, entity, delta)
  if schedule == "update" then __node_run_systems("pre_update", entity, delta) end
  __node_run_systems(schedule, entity, delta)
  local result = __node_dispatch(schedule, entity, delta)
  if schedule == "update" then __node_run_systems("post_update", entity, delta) end
  __node_apply_states()
  return result
end

function __node_run_schedule(schedule, entity, delta)
  local result = App.run_schedule(schedule, entity, delta)
  __node_apply_states()
  return result
end

function __node_exit(entity)
  local first_failure = nil
  local result = nil
  local ok, failure = pcall(__node_run_systems, "shutdown", entity, 0)
  if not ok then first_failure = failure end
  ok, result = pcall(__node_dispatch, "exit", entity, 0)
  if not ok and first_failure == nil then first_failure = result end
  ok, failure = pcall(__node_apply_states)
  if not ok and first_failure == nil then first_failure = failure end
  ok, failure = pcall(__node_cleanup_plugins)
  if not ok and first_failure == nil then first_failure = failure end
  if first_failure ~= nil then error(first_failure) end
  return result
end

function __node_signal(entity, name, source, payload)
  if signal_received ~= nil then
    return signal_received(entity, name, source, payload)
  end
end

function __node_timeout(entity, name)
  if timeout ~= nil then return timeout(entity, name) end
end
''', scriptPath: scriptPath);
      engine.world.runtimeComponentRegistry.registerAll(loading.descriptors);
    } finally {
      _loadingRuntimeComponents = null;
    }
  }

  Future<Object?> ready(Entity entity) =>
      _lua.call('__node_ready', [entity.id]);
  Future<Object?> update(Entity entity, double delta) async {
    final scaledDelta = _time.advanceFrame(delta);
    await _advanceTimers(entity, _ScriptTimerClock.frame, scaledDelta);
    return _lua.call('__node_tick', ['update', entity.id, scaledDelta]);
  }

  Future<Object?> fixedUpdate(Entity entity, double delta) async {
    final scaledDelta = _time.advanceFixed(delta);
    await _advanceTimers(entity, _ScriptTimerClock.fixed, scaledDelta);
    return _lua.call('__node_tick', ['fixed_update', entity.id, scaledDelta]);
  }

  /// Explicitly runs a built-in or custom schedule registered by this script.
  Future<Object?> runSchedule(String schedule, Entity entity, double delta) =>
      _lua.call('__node_run_schedule', [schedule, entity.id, delta]);

  /// Runs scripted shutdown systems and the optional `exit(entity)` callback.
  Future<Object?> exit(Entity entity) async {
    try {
      return await _lua.call('__node_exit', [entity.id]);
    } finally {
      for (final scope in _luaAssetScopes.values) {
        scope.release();
      }
      _luaAssetScopes.clear();
      final handler = _installedCommandErrorHandler;
      if (handler != null &&
          identical(engine.world.commandErrorHandler, handler)) {
        engine.commands.setErrorHandler(null);
      }
      _installedCommandErrorHandler = null;
    }
  }

  Future<void> _advanceTimers(
    Entity entity,
    _ScriptTimerClock clock,
    double delta,
  ) async {
    if (delta <= 0) return;
    final expired = <String>[];
    for (final entry in _timers.entries.toList()) {
      final timer = entry.value;
      if (timer.clock != clock || timer.paused) continue;
      timer.remaining -= delta;
      if (timer.remaining > 1e-12) continue;
      expired.add(entry.key);
      if (timer.repeating) {
        while (timer.remaining <= 1e-12) {
          timer.remaining += timer.duration;
        }
      } else {
        _timers.remove(entry.key);
      }
    }
    for (final name in expired) {
      final event = LuaScriptEvent(
        name: 'timer_finished',
        source: entity.id,
        payload: {'name': name, 'clock': clock.name},
      );
      engine.events.emit(event);
      engine.events.emit(
        LuaScriptEvent(
          name: 'timer_finished:$name',
          source: entity.id,
          payload: event.payload,
        ),
      );
      await _lua.call('__node_timeout', [entity.id, name]);
    }
  }

  Future<Object?> signalReceived(Entity entity, LuaSignal signal) => _lua.call(
    '__node_signal',
    [entity.id, signal.name, signal.source, signal.payload],
  );

  MoveDirection _direction(String value) => switch (value) {
    'left' => MoveDirection.left,
    'right' => MoveDirection.right,
    'up' => MoveDirection.up,
    'down' => MoveDirection.down,
    _ => MoveDirection.none,
  };

  Object? _unwrapScalar(Object? value) {
    final raw = value is Value ? value.unwrap() : value;
    return raw is num || raw is String || raw is bool || raw == null
        ? raw
        : raw.toString();
  }

  Object? _deepUnwrap(Object? value) {
    final raw = value is Value ? value.unwrap() : value;
    if (raw is Map) {
      return {
        for (final entry in raw.entries)
          entry.key.toString(): _deepUnwrap(entry.value),
      };
    }
    if (raw is List) return raw.map(_deepUnwrap).toList();
    return raw;
  }

  Object? _portableScriptValue(Object? value, [Set<Object>? ancestors]) {
    final wrappedRaw = value is Value ? value.rawObject : value;
    if (wrappedRaw is List || wrappedRaw is Map) {
      final active = ancestors ?? HashSet<Object>.identity();
      if (!active.add(wrappedRaw as Object)) {
        throw ArgumentError('Lua resources cannot contain cyclic tables');
      }
      try {
        if (wrappedRaw is List) {
          return wrappedRaw
              .map((entry) => _portableScriptValue(entry, active))
              .toList(growable: false);
        }
        return <Object, Object?>{
          for (final entry in (wrappedRaw as Map).entries)
            _portableScriptKey(entry.key): _portableScriptValue(
              entry.value,
              active,
            ),
        };
      } finally {
        active.remove(wrappedRaw);
      }
    }
    final raw = value is Value ? value.unwrap() : value;
    if (raw == null || raw is num || raw is String || raw is bool) return raw;
    throw ArgumentError.value(
      value,
      'value',
      'Lua resources support scalars, lists, and tables',
    );
  }

  Object _portableScriptKey(Object? value) {
    final raw = value is Value ? value.unwrap() : value;
    if (raw is String || raw is num || raw is bool) return raw;
    throw ArgumentError.value(value, 'key', 'Lua resource table key');
  }

  ScriptResources get _scriptResources =>
      engine.resources.get<ScriptResources>();

  Map<String, Object?> _stringObjectMap(Object? value) {
    final raw = _deepUnwrap(value);
    if (raw == null) return {};
    if (raw is! Map) {
      throw ArgumentError.value(
        value,
        'data',
        'Component data must be a table',
      );
    }
    return {for (final entry in raw.entries) entry.key.toString(): entry.value};
  }

  List<String> _stringList(Object? value) {
    final raw = _deepUnwrap(value);
    if (raw == null) return const <String>[];
    if (raw is List) return raw.map((item) => item.toString()).toList();
    if (raw is Map) {
      final entries = raw.entries.toList()
        ..sort((a, b) {
          final ai = int.tryParse(a.key.toString()) ?? 0;
          final bi = int.tryParse(b.key.toString()) ?? 0;
          return ai.compareTo(bi);
        });
      return entries.map((entry) => entry.value.toString()).toList();
    }
    return <String>[raw.toString()];
  }

  List<double> _numberList(Object? value, [List<double> fallback = const []]) {
    final values = _objectList(value);
    if (values.isEmpty) return List<double>.from(fallback);
    return [
      for (final value in values)
        if (value is num) value.toDouble(),
    ];
  }

  Map<String, List<double>> _shaderUniforms(Object? value) {
    final data = _stringObjectMap(value);
    return {
      for (final entry in data.entries) entry.key: _numberList(entry.value),
    };
  }

  SceneShaderAsset _sceneShaderAsset(Map<String, Object?> data) =>
      SceneShaderAsset(
        bundle: data['bundle']?.toString() ?? '',
        entry: data['entry']?.toString() ?? '',
        package: data['package']?.toString(),
      );

  SceneMorphTarget3d _sceneMorphTarget(Object? value) {
    final target = _stringObjectMap(value);
    return SceneMorphTarget3d(
      name: target['name']?.toString() ?? '',
      positionDeltas: _numberList(target['position_deltas']),
      normalDeltas: target['normal_deltas'] == null
          ? null
          : _numberList(target['normal_deltas']),
      tangentDeltas: target['tangent_deltas'] == null
          ? null
          : _numberList(target['tangent_deltas']),
      defaultWeight: _mapNumber(target, 'default_weight', 0),
    );
  }

  List<Object?> _objectList(Object? value) {
    final raw = _deepUnwrap(value);
    if (raw == null) return const [];
    if (raw is List) return raw.cast<Object?>();
    if (raw is Map) {
      final entries = raw.entries.toList()
        ..sort((a, b) {
          final ai = int.tryParse(a.key.toString()) ?? 0;
          final bi = int.tryParse(b.key.toString()) ?? 0;
          return ai.compareTo(bi);
        });
      return [for (final entry in entries) entry.value];
    }
    throw ArgumentError.value(value, 'value', 'Expected an array table');
  }

  List<SceneInstance3d> _sceneInstances(Object? value) => [
    for (final raw in _objectList(value)) _sceneInstance(raw),
  ];

  SceneInstance3d _sceneInstance(Object? value) {
    final data = _stringObjectMap(value);
    final position = _vector3(data['position']);
    final rotation = _vector3(data['rotation']);
    final scale = _vector3(data['scale'], Vector3.all(1));
    final color = _vector4(data['color'], Vector4.all(1));
    return SceneInstance3d(
      Matrix4.compose(
        position,
        Quaternion.euler(rotation.y, rotation.x, rotation.z),
        scale,
      ),
      color: color,
      attributes: _sceneInstanceAttributes(data['attributes']),
    );
  }

  Map<String, Object?> _sceneAnimationState(SceneAnimation3d animation) => {
    'name': animation.name,
    'playing': animation.playing,
    'loop': animation.loop,
    'weight': animation.weight,
    'speed': animation.speed,
    'time': animation.seekTime,
    'seek_revision': animation.seekRevision,
  };

  SceneAuthoredAnimation3d _sceneAuthoredAnimation(
    Object? value, {
    int revision = 0,
  }) {
    final data = _stringObjectMap(value);
    return SceneAuthoredAnimation3d(
      data['name']?.toString() ?? '',
      revision: revision,
      channels: [
        for (final rawChannel in _objectList(data['channels']))
          if (_stringObjectMap(rawChannel) case final channel)
            SceneAnimationChannel3d(
              node: channel['node']?.toString() ?? '',
              property: switch (channel['property']?.toString()) {
                'rotation' => SceneAnimationProperty3d.rotation,
                'scale' => SceneAnimationProperty3d.scale,
                'weights' => SceneAnimationProperty3d.weights,
                _ => SceneAnimationProperty3d.translation,
              },
              times: [
                for (final rawKey in _objectList(channel['keys']))
                  _mapNumber(_stringObjectMap(rawKey), 'time', 0),
              ],
              values: [
                for (final rawKey in _objectList(channel['keys']))
                  _numberList(_stringObjectMap(rawKey)['value']),
              ],
            ),
      ],
    );
  }

  Map<String, SceneModelNodeOverride3d> _sceneModelNodeOverrides(
    Object? value,
  ) => {
    for (final entry in _stringObjectMap(value).entries)
      entry.key: _sceneModelNodeOverride(_stringObjectMap(entry.value)),
  };

  SceneModelNodeOverride3d _sceneModelNodeOverride(Map<String, Object?> data) {
    Quaternion? rotation;
    if (data['rotation'] != null) {
      final values = _numberList(data['rotation']);
      if (values.length != 4) {
        throw ArgumentError.value(
          data['rotation'],
          'rotation',
          'Expected an XYZW quaternion',
        );
      }
      rotation = Quaternion(values[0], values[1], values[2], values[3]);
      if (rotation.length2 <= 1e-12) {
        throw ArgumentError.value(
          data['rotation'],
          'rotation',
          'Cannot be zero',
        );
      }
      rotation.normalize();
    } else if (data['rotation_euler'] != null) {
      final euler = _vector3(data['rotation_euler']);
      rotation = Quaternion.euler(euler.y, euler.x, euler.z);
    }
    return SceneModelNodeOverride3d(
      visible: data.containsKey('visible') ? data['visible'] == true : null,
      position: data['position'] == null ? null : _vector3(data['position']),
      rotation: rotation,
      scale: data['scale'] == null ? null : _vector3(data['scale']),
      morphWeights: data['morph_weights'] == null
          ? null
          : _numberList(data['morph_weights']),
    );
  }

  Map<String, Object?> _sceneModelNodeState(SceneModelNodeState3d node) => {
    'path': node.path,
    'name_path': node.namePath,
    'name': node.name,
    'parent_path': node.parentPath,
    'visible': node.visible,
    'position': _vectorTable(node.position),
    'rotation': {
      'x': node.rotation.x,
      'y': node.rotation.y,
      'z': node.rotation.z,
      'w': node.rotation.w,
    },
    'scale': _vectorTable(node.scale),
    'world_position': _vectorTable(node.worldPosition),
    'morph_target_names': node.morphTargetNames,
    'morph_weights': node.morphWeights,
  };

  Map<String, Object?> _sceneModelVariantState(
    Entity entity,
    SceneAsset3d asset,
  ) {
    final realized = engine.resources
        .maybeGet<SceneModelVariantRegistry>()
        ?.state(entity.id);
    return {
      'requested': asset.materialVariant,
      'selected': realized?.selected,
      'available': realized?.available ?? const <String>[],
      'loaded': realized != null,
      'error': realized?.error,
    };
  }

  Map<String, List<double>> _sceneInstanceAttributes(Object? value) {
    final data = _stringObjectMap(value);
    return {
      for (final entry in data.entries)
        entry.key: _deepUnwrap(entry.value) is num
            ? [(_deepUnwrap(entry.value) as num).toDouble()]
            : _numberList(entry.value),
    };
  }

  Matrix4 _sceneTransform(Object? value) {
    final data = _stringObjectMap(value);
    final position = _vector3(data['position']);
    final rotation = _vector3(data['rotation']);
    final scale = _vector3(data['scale'], Vector3.all(1));
    return Matrix4.compose(
      position,
      Quaternion.euler(rotation.y, rotation.x, rotation.z),
      scale,
    );
  }

  List<SceneBillboardInstance3d> _sceneBillboardInstances(Object? value) => [
    for (final raw in _objectList(value)) _sceneBillboardInstance(raw),
  ];

  List<SceneLineSegment3d> _sceneLineSegments(Object? value) => [
    for (final raw in _objectList(value))
      SceneLineSegment3d(
        _vector3(_stringObjectMap(raw)['start']),
        _vector3(_stringObjectMap(raw)['end']),
        startNormal: _stringObjectMap(raw)['start_normal'] == null
            ? null
            : _vector3(_stringObjectMap(raw)['start_normal']),
        endNormal: _stringObjectMap(raw)['end_normal'] == null
            ? null
            : _vector3(_stringObjectMap(raw)['end_normal']),
      ),
  ];

  List<SceneCullingPlane3d> _sceneCullingPlanes(Object? value) => [
    for (final raw in _objectList(value))
      SceneCullingPlane3d(
        _vector3(_stringObjectMap(raw)['normal'], Vector3(0, 1, 0)),
        _mapNumber(_stringObjectMap(raw), 'constant', 0),
      ),
  ];

  SceneAntiAliasing _sceneAntiAliasing(String? value) => switch (value) {
    'none' => SceneAntiAliasing.none,
    'msaa' => SceneAntiAliasing.msaa,
    'fxaa' => SceneAntiAliasing.fxaa,
    'smaa' => SceneAntiAliasing.smaa,
    'taa' => SceneAntiAliasing.taa,
    'auto' => SceneAntiAliasing.auto,
    _ => SceneAntiAliasing.inherit,
  };

  SceneFilterQuality _sceneFilterQuality(String? value) => switch (value) {
    'none' => SceneFilterQuality.none,
    'low' => SceneFilterQuality.low,
    'medium' => SceneFilterQuality.medium,
    'high' => SceneFilterQuality.high,
    _ => SceneFilterQuality.inherit,
  };

  SceneBillboardInstance3d _sceneBillboardInstance(Object? value) {
    final data = _stringObjectMap(value);
    return SceneBillboardInstance3d(
      center: _vector3(data['center'] ?? data['position']),
      width: _mapNumber(data, 'width', 1),
      height: _mapNumber(data, 'height', 1),
      rotation: _mapNumber(data, 'rotation', 0),
      color: _vector4(data['color'], Vector4.all(1)),
      frame: _mapNumber(data, 'frame', 0),
      velocity: _vector3(data['velocity']),
    );
  }

  List<Vector3> _scenePoints(Object? value) => [
    for (final raw in _objectList(value)) _vector3(raw),
  ];

  List<Vector2> _sceneProfile(Object? value) => [
    for (final raw in _objectList(value)) _vector2(raw),
  ];

  Vector2 _vector2(Object? value, [Vector2? fallback]) {
    final raw = _deepUnwrap(value);
    if (raw is List && raw.length >= 2) {
      return Vector2((raw[0] as num).toDouble(), (raw[1] as num).toDouble());
    }
    if (raw is Map) {
      num coordinate(String key, int index, num fallbackValue) =>
          raw[key] as num? ?? raw['${index + 1}'] as num? ?? fallbackValue;
      return Vector2(
        coordinate('x', 0, fallback?.x ?? 0).toDouble(),
        coordinate('y', 1, fallback?.y ?? 0).toDouble(),
      );
    }
    return fallback?.clone() ?? Vector2.zero();
  }

  Map<String, double> _vec3Map(Vector3 value) => {
    'x': value.x,
    'y': value.y,
    'z': value.z,
  };

  Vector4 _vector4(Object? value, [Vector4? fallback]) {
    final raw = _deepUnwrap(value);
    if (raw is List && raw.length >= 4) {
      return Vector4(
        (raw[0] as num).toDouble(),
        (raw[1] as num).toDouble(),
        (raw[2] as num).toDouble(),
        (raw[3] as num).toDouble(),
      );
    }
    if (raw is Map) {
      num coordinate(String key, int index, num fallbackValue) =>
          raw[key] as num? ?? raw['${index + 1}'] as num? ?? fallbackValue;
      return Vector4(
        coordinate('x', 0, fallback?.x ?? 0).toDouble(),
        coordinate('y', 1, fallback?.y ?? 0).toDouble(),
        coordinate('z', 2, fallback?.z ?? 0).toDouble(),
        coordinate('w', 3, fallback?.w ?? 1).toDouble(),
      );
    }
    return fallback?.clone() ?? Vector4.zero();
  }

  bool _matchesScriptQuery(
    Entity entity,
    List<String> withComponents,
    List<String> withoutComponents,
  ) {
    return withComponents.every((name) => _hasNamedComponent(entity, name)) &&
        !withoutComponents.any((name) => _hasNamedComponent(entity, name));
  }

  List<Map<String, Object?>> _queryAnyOf(Map<String, Object?> filter) {
    const allowed = <String>{'with', 'all', 'any', 'without', 'none', 'groups'};
    return [
      for (final raw in _objectList(filter['any_of']))
        () {
          final clause = _stringObjectMap(raw);
          final unknown = clause.keys.where((key) => !allowed.contains(key));
          if (unknown.isNotEmpty) {
            throw ArgumentError(
              'Query any_of clauses are structural; unsupported keys: '
              '${unknown.join(', ')}',
            );
          }
          final required = <String>{
            ..._filterNames(clause, 'with'),
            ..._filterNames(clause, 'all'),
          };
          final excluded = <String>{
            ..._filterNames(clause, 'without'),
            ..._filterNames(clause, 'none'),
          };
          final impossible = required.intersection(excluded);
          if (impossible.isNotEmpty) {
            throw ArgumentError(
              'Query any_of clause requires and excludes: '
              '${impossible.join(', ')}',
            );
          }
          return clause;
        }(),
    ];
  }

  bool _matchesScriptClause(Entity entity, Map<String, Object?> clause) {
    final required = <String>{
      ..._filterNames(clause, 'with'),
      ..._filterNames(clause, 'all'),
    };
    final any = _filterNames(clause, 'any');
    final excluded = <String>{
      ..._filterNames(clause, 'without'),
      ..._filterNames(clause, 'none'),
    };
    final groups = _filterNames(clause, 'groups');
    return required.every((name) => _hasNamedComponent(entity, name)) &&
        (any.isEmpty || any.any((name) => _hasNamedComponent(entity, name))) &&
        !excluded.any((name) => _hasNamedComponent(entity, name)) &&
        groups.every(
          (group) =>
              engine.world
                  .maybeGet<ScriptGroups>(entity)
                  ?.values
                  .contains(group) ??
              false,
        );
  }

  static const _scriptComponentNamespace = 'node.lua';

  RuntimeComponentKey _scriptComponentKey(String name) =>
      RuntimeComponentKey(_scriptComponentNamespace, name);

  Object _namedComponentKey(String name) {
    final native = _nativeBindings.byName(name);
    if (native != null) return native.componentType;
    final runtime = _scriptComponentKey(name);
    if (engine.world.knowsRuntimeComponent(runtime)) return runtime;
    return _nativeComponentType(name) ?? runtime;
  }

  Iterable<Entity> _namedQueryCandidates(
    Iterable<String> withComponents, {
    Iterable<String> anyComponents = const <String>[],
    Iterable<String> withoutComponents = const <String>[],
    Iterable<Map<String, Object?>> anyOf = const <Map<String, Object?>>[],
    bool unordered = false,
  }) {
    _synchronizeScriptRuntimeComponents();
    final withNames = <String>{...withComponents}.toList()..sort();
    final anyNames = <String>{...anyComponents}.toList()..sort();
    final withoutNames = <String>{...withoutComponents}.toList()..sort();
    final clauses = [
      for (final clause in anyOf)
        (
          all: <String>{
            ..._filterNames(clause, 'with'),
            ..._filterNames(clause, 'all'),
          }.toList()..sort(),
          any: <String>{..._filterNames(clause, 'any')}.toList()..sort(),
          none: <String>{
            ..._filterNames(clause, 'without'),
            ..._filterNames(clause, 'none'),
          }.toList()..sort(),
        ),
    ];
    final clauseKeys = [
      for (final clause in clauses)
        ComponentQueryClause(
          all: clause.all.map(_namedComponentKey),
          any: clause.any.map(_namedComponentKey),
          none: clause.none.map(_namedComponentKey),
        ),
    ];
    final signature = <String>[
      'all:${withNames.join(',')}',
      'any:${anyNames.join(',')}',
      'none:${withoutNames.join(',')}',
      for (final clause in clauses)
        'or(all:${clause.all.join(',')};any:${clause.any.join(',')};none:${clause.none.join(',')})',
    ].join('|');
    final plan = _namedQueryPlans.putIfAbsent(
      signature,
      () => engine.world.prepareComponentQuery(
        withKeys: withNames.map(_namedComponentKey),
        anyKeys: anyNames.map(_namedComponentKey),
        withoutKeys: withoutNames.map(_namedComponentKey),
        anyOf: clauseKeys,
      ),
    );
    return unordered
        ? engine.world.queryPreparedUnordered(plan)
        : engine.world.queryPrepared(plan);
  }

  void _synchronizeScriptRuntimeComponents() {
    for (final (entity, _) in engine.world.query<ScriptComponents>()) {
      _synchronizeScriptRuntimeEntity(entity);
    }
  }

  void _synchronizeScriptRuntimeEntity(Entity entity) {
    if (!engine.world.isAlive(entity)) return;
    final values = engine.world.maybeGet<ScriptComponents>(entity)?.values;
    final expected = <RuntimeComponentKey>{
      for (final name in values?.keys ?? const <String>[])
        _scriptComponentKey(name),
    };
    final removed = <RuntimeComponentKey>[];
    for (final key in engine.world.runtimeComponentKeys(entity)) {
      if (key.namespace == _scriptComponentNamespace &&
          !expected.contains(key)) {
        removed.add(key);
      }
    }
    final upsert = <RuntimeComponentKey, Object?>{};
    if (values != null) {
      for (final entry in values.entries) {
        final key = _scriptComponentKey(entry.key);
        if (!engine.world.hasRuntime(entity, key) ||
            !identical(engine.world.getRuntime(entity, key), entry.value)) {
          upsert[key] = entry.value;
        }
      }
    }
    engine.world.patchRuntime(entity, upsert: upsert, remove: removed);
  }

  Map<String, Object?> _scriptEventMap(EventRecord<LuaScriptEvent> record) => {
    'name': record.event.name,
    'source': record.event.source,
    'target': record.target?.id,
    'payload': record.event.payload,
    'sequence': record.sequence,
  };

  Map<String, Object?> _nativeEventMap(
    String name,
    NativeEventBinding binding,
    EventRecord<Object> record,
  ) {
    final value = binding.encode(record.event);
    return {
      'name': name,
      'source': value.source,
      'target': record.target?.id,
      'payload': _deepUnwrap(value.payload),
      'sequence': record.sequence,
    };
  }

  List<Map<String, Object?>> _reflectionCatalog({String? kind}) {
    if (kind != null &&
        kind != 'component' &&
        kind != 'resource' &&
        kind != 'event') {
      throw ArgumentError.value(kind, 'kind', 'Unknown reflection kind');
    }
    final result = <Map<String, Object?>>[
      if (kind == null || kind == 'component')
        for (final binding in _nativeBindings.bindings)
          {
            'kind': 'component',
            'name': binding.name,
            'dart_type': binding.componentType.toString(),
            'schema': _deepUnwrap(binding.schema),
          },
      if (kind == null || kind == 'resource')
        for (final binding in _nativeResourceBindings.bindings)
          {
            'kind': 'resource',
            'name': binding.name,
            'dart_type': binding.resourceType.toString(),
            'schema': _deepUnwrap(binding.schema),
          },
      if (kind == null || kind == 'event')
        for (final binding in _nativeEventBindings.bindings)
          {
            'kind': 'event',
            'name': binding.name,
            'dart_type': binding.eventType.toString(),
            'schema': _deepUnwrap(binding.schema),
          },
    ];
    result.sort((a, b) {
      final byKind = (a['kind']! as String).compareTo(b['kind']! as String);
      return byKind != 0
          ? byKind
          : (a['name']! as String).compareTo(b['name']! as String);
    });
    return result;
  }

  Object? _reflectedSchema(String kind, String name) => switch (kind) {
    'component' => _nativeBindings.byName(name)?.schema,
    'resource' => _nativeResourceBindings.byName(name)?.schema,
    'event' => _nativeEventBindings.byName(name)?.schema,
    _ => throw ArgumentError.value(kind, 'kind', 'Unknown reflection kind'),
  };

  Map<String, Object?> _queryComponentChanges(
    Map<String, Object?> filter,
    Map<String, Object?> cursor, {
    Iterable<Entity>? candidates,
  }) {
    final withComponents = <String>{
      ..._filterNames(filter, 'with'),
      ..._filterNames(filter, 'all'),
    }.toList();
    final withoutComponents = <String>{
      ..._filterNames(filter, 'without'),
      ..._filterNames(filter, 'none'),
    }.toList();
    final anyComponents = _filterNames(filter, 'any');
    final groups = _filterNames(filter, 'groups');
    final anyOf = _queryAnyOf(filter);
    final fetch = _filterNames(filter, 'fetch');
    final optionalFetch = _filterNames(filter, 'fetch_optional');
    final presence = _filterNames(filter, 'has');
    final write = _filterNames(filter, 'write');
    final rowComponents = <String>{...fetch, ...write}.toList(growable: false);
    final allRowComponents = <String>{
      ...rowComponents,
      ...optionalFetch,
    }.toList(growable: false);
    final added = _filterNames(filter, 'added');
    final changed = _filterNames(filter, 'changed');
    final removed = _filterNames(filter, 'removed');
    if (removed.isNotEmpty && anyOf.isNotEmpty) {
      throw ArgumentError(
        'Query any_of cannot be combined with removed because removed '
        'entities no longer have a current structural layout',
      );
    }
    final worldSince = (cursor['world_tick'] as num?)?.toInt() ?? 0;
    final removalsTruncated = removed.any(
      (name) => _namedRemovalHistoryTruncated(name, worldSince),
    );
    Iterable<Entity> resolvedCandidates =
        candidates ??
        _namedQueryCandidates(
          <String>{...withComponents, ...rowComponents, ...added, ...changed},
          anyComponents: anyComponents,
          withoutComponents: withoutComponents,
          anyOf: anyOf,
          unordered: filter['unordered'] == true,
        );
    if (removed.isNotEmpty) {
      Set<Entity>? intersection;
      for (final name in removed) {
        final current = _removedNamed(name, worldSince);
        intersection = intersection == null
            ? current
            : intersection.intersection(current);
      }
      resolvedCandidates = intersection ?? const <Entity>{};
    }
    final entities = <int>[];
    final rows = <Map<String, Object?>>[];
    final requiredComponents = <String>{
      ...withComponents,
      ...rowComponents,
    }.toList(growable: false);
    for (final entity in resolvedCandidates) {
      final alive = engine.world.isAlive(entity);
      if (removed.isEmpty && !alive) continue;
      if (alive &&
          (!_matchesScriptQuery(
                entity,
                requiredComponents,
                withoutComponents,
              ) ||
              (anyComponents.isNotEmpty &&
                  !anyComponents.any(
                    (name) => _hasNamedComponent(entity, name),
                  )) ||
              groups.any(
                (group) =>
                    !(engine.world
                            .maybeGet<ScriptGroups>(entity)
                            ?.values
                            .contains(group) ??
                        false),
              ) ||
              (anyOf.isNotEmpty &&
                  !anyOf.any(
                    (clause) => _matchesScriptClause(entity, clause),
                  )) ||
              !added.every(
                (name) => _wasNamedAdded(entity, name, worldSince),
              ) ||
              !changed.every(
                (name) => _wasNamedChanged(entity, name, worldSince),
              ))) {
        continue;
      }
      entities.add(entity.id);
      if ((allRowComponents.isNotEmpty || presence.isNotEmpty) && alive) {
        rows.add({
          'entity': entity.id,
          'has': <String, Object?>{
            for (final name in presence) name: _hasNamedComponent(entity, name),
          },
          'components': <String, Object?>{
            for (final name in rowComponents)
              name: _portableScriptValue(_getNamedComponent(entity, name)),
            for (final name in optionalFetch)
              if (_hasNamedComponent(entity, name))
                name: _portableScriptValue(_getNamedComponent(entity, name)),
          },
        });
      }
    }
    return {
      'entities': entities,
      'rows': rows,
      'cursor': {'world_tick': engine.world.changeTick},
      'removals_truncated': removalsTruncated,
    };
  }

  List<String> _filterNames(Map<String, Object?> filter, String key) =>
      _stringList(filter[key]);

  int _addNamedComponent(Entity entity, String name, Object? rawData) {
    final native = _nativeBindings.byName(name);
    if (native != null) {
      engine.world.addObject(entity, native.decode(rawData));
      return entity.id;
    }
    final data = rawData == null
        ? <String, Object?>{}
        : _stringObjectMap(rawData);
    final components = _scriptComponents(entity);
    components.values[name] = data;
    engine.world.addRuntime(entity, _scriptComponentKey(name), data);
    engine.world.markChanged<ScriptComponents>(entity);
    return entity.id;
  }

  List<Object> _decodeNamedComponentBundle(Map<String, Object?> bundle) {
    final nativeComponents = <Object>[];
    final scriptComponents = <String, Map<String, Object?>>{};
    for (final entry in bundle.entries) {
      final binding = _nativeBindings.byName(entry.key);
      if (binding != null) {
        nativeComponents.add(binding.decode(entry.value));
      } else {
        scriptComponents[entry.key] = _stringObjectMap(entry.value);
      }
    }
    return [
      ...nativeComponents,
      if (scriptComponents.isNotEmpty) ScriptComponents(scriptComponents),
    ];
  }

  void _patchNamedComponents(
    Entity entity, {
    Map<String, Object?> upsert = const {},
    Iterable<String> remove = const [],
  }) {
    final patch = _namedComponentPatch(entity, upsert: upsert, remove: remove);
    engine.world.patchComponentKeys(
      entity,
      upsert: patch.upsert,
      remove: patch.remove,
    );
  }

  ({Map<Object, Object?> upsert, List<Object> remove}) _namedComponentPatch(
    Entity entity, {
    Map<String, Object?> upsert = const {},
    Iterable<String> remove = const [],
  }) {
    final removals = remove.toList(growable: false);
    final values = <Object, Object?>{};
    final removalKeys = <Object>[];
    final scriptValues = <String, Map<String, Object?>>{
      ...?engine.world.maybeGet<ScriptComponents>(entity)?.values,
    };
    var scriptMirrorChanged = false;
    for (final entry in upsert.entries) {
      final binding = _nativeBindings.byName(entry.key);
      if (binding != null) {
        values[binding.componentType] = binding.decode(entry.value);
      } else {
        final data = _stringObjectMap(entry.value);
        values[_scriptComponentKey(entry.key)] = data;
        scriptValues[entry.key] = data;
        scriptMirrorChanged = true;
      }
    }
    for (final name in removals) {
      final binding = _nativeBindings.byName(name);
      if (binding != null) {
        removalKeys.add(binding.componentType);
      } else {
        removalKeys.add(_scriptComponentKey(name));
        if (scriptValues.remove(name) != null) scriptMirrorChanged = true;
      }
    }
    if (scriptMirrorChanged) {
      values[ScriptComponents] = ScriptComponents(scriptValues);
    }
    return (upsert: values, remove: removalKeys);
  }

  void _removeNamedComponent(Entity entity, String name) {
    final native = _nativeBindings.byName(name);
    if (native != null) {
      engine.world.removeType(entity, native.componentType);
      return;
    }
    final components = engine.world.maybeGet<ScriptComponents>(entity);
    if (components?.values.remove(name) != null) {
      engine.world.removeRuntime(entity, _scriptComponentKey(name));
      engine.world.markChanged<ScriptComponents>(entity);
    }
  }

  bool _hasNamedComponent(Entity entity, String name) {
    final native = _nativeBindings.byName(name);
    if (native != null) {
      return engine.world.hasType(entity, native.componentType);
    }
    _synchronizeScriptRuntimeEntity(entity);
    if (engine.world.hasRuntime(entity, _scriptComponentKey(name))) {
      return true;
    }
    final compatibilityType = _nativeComponentType(name);
    return compatibilityType != null &&
        engine.world.hasType(entity, compatibilityType);
  }

  Object? _getNamedComponent(Entity entity, String name) {
    final native = _nativeBindings.byName(name);
    if (native != null) {
      final value = engine.world.maybeGetType(entity, native.componentType);
      return value == null ? null : native.encode(value);
    }
    _synchronizeScriptRuntimeEntity(entity);
    return engine.world.getRuntime(entity, _scriptComponentKey(name));
  }

  List<String> _namedComponentNames(Entity entity) {
    if (!engine.world.isAlive(entity)) return const [];
    _synchronizeScriptRuntimeEntity(entity);
    final names = <String>{
      ...?engine.world.maybeGet<ScriptComponents>(entity)?.values.keys,
      for (final binding in _nativeBindings.bindings)
        if (engine.world.hasType(entity, binding.componentType)) binding.name,
    }.toList(growable: false)..sort();
    return names;
  }

  bool _wasNamedAdded(Entity entity, String name, int worldSince) {
    final runtimeKey = _scriptComponentKey(name);
    if (engine.world.knowsRuntimeComponent(runtimeKey)) {
      return engine.world.wasRuntimeAddedSince(entity, runtimeKey, worldSince);
    }
    final type = _nativeComponentType(name);
    return type != null && engine.world.wasAddedSince(entity, type, worldSince);
  }

  bool _wasNamedChanged(Entity entity, String name, int worldSince) {
    final runtimeKey = _scriptComponentKey(name);
    if (engine.world.knowsRuntimeComponent(runtimeKey)) {
      return engine.world.wasRuntimeChangedSince(
        entity,
        runtimeKey,
        worldSince,
      );
    }
    final type = _nativeComponentType(name);
    return type != null &&
        engine.world.wasChangedSince(entity, type, worldSince);
  }

  Set<Entity> _removedNamed(String name, int worldSince) {
    final result = <Entity>{};
    final runtimeKey = _scriptComponentKey(name);
    if (engine.world.knowsRuntimeComponent(runtimeKey)) {
      result.addAll(engine.world.runtimeRemovedSince(runtimeKey, worldSince));
    }
    final type = _nativeComponentType(name);
    if (type != null) {
      result.addAll(engine.world.removedSince(type, worldSince));
    }
    return result;
  }

  bool _namedRemovalHistoryTruncated(String name, int worldSince) {
    final runtimeKey = _scriptComponentKey(name);
    if (engine.world.knowsRuntimeComponent(runtimeKey) &&
        engine.world.runtimeRemovalHistoryTruncatedSince(
          runtimeKey,
          worldSince,
        )) {
      return true;
    }
    final type = _nativeComponentType(name);
    return type != null &&
        engine.world.removalHistoryTruncatedSince(type, worldSince);
  }

  Type? _nativeComponentType(String name) {
    final binding = _nativeBindings.byName(name);
    if (binding != null) return binding.componentType;
    return switch (name) {
      'drawings' => ScriptDrawings,
      'particles' => ScriptParticleEmitters,
      'hud' => ScriptHud,
      'velocity' => ScriptVelocity,
      'projectile' => ScriptProjectileTag,
      // Dreamseed owns `boss` as a rich Lua component, so its native tag keeps
      // this compatibility-only query bridge until it gets a distinct name.
      'boss' => BossTag,
      _ => null,
    };
  }

  MoveDirection _moveDirection(Object? value) =>
      MoveDirection.values.firstWhere((direction) => direction.name == value);

  double _mapNumber(Map<String, Object?> values, String key, double fallback) =>
      switch (values[key]) {
        final num value => value.toDouble(),
        _ => fallback,
      };

  scene_physics.Shape _physicsShape(
    Map<String, Object?> data, [
    int depth = 0,
  ]) {
    if (depth > 8) {
      throw ArgumentError('Compound collider nesting exceeds eight levels');
    }
    final kind = data['shape']?.toString() ?? 'box';
    return switch (kind) {
      'sphere' => scene_physics.SphereShape(
        radius: _positiveNumber(data, 'radius', .5),
      ),
      'capsule' => scene_physics.CapsuleShape(
        radius: _positiveNumber(data, 'radius', .5),
        halfHeight: _positiveNumber(data, 'half_height', .5),
      ),
      'cylinder' => scene_physics.CylinderShape(
        radius: _positiveNumber(data, 'radius', .5),
        halfHeight: _positiveNumber(data, 'half_height', .5),
      ),
      'convex_hull' => scene_physics.ConvexHullShape(
        points: _physicsFloatTriplets(data['points'], 'points', minimum: 4),
      ),
      'triangle_mesh' => _physicsTriangleMesh(data),
      'height_field' => _physicsHeightField(data),
      'compound' => _physicsCompound(data, depth),
      'box' => scene_physics.BoxShape(
        halfExtents: _positiveVector3(
          data['half_extents'],
          'half_extents',
          Vector3.all(.5),
        ),
      ),
      _ => throw ArgumentError.value(kind, 'shape', 'Unknown physics shape'),
    };
  }

  scene_physics.TriMeshShape _physicsTriangleMesh(Map<String, Object?> data) {
    final vertices = _physicsFloatTriplets(
      data['vertices'],
      'vertices',
      minimum: 3,
    );
    final rawIndices = _numberList(data['indices']);
    if (rawIndices.isEmpty || rawIndices.length % 3 != 0) {
      throw ArgumentError.value(
        data['indices'],
        'indices',
        'Triangle indices must contain non-empty groups of three',
      );
    }
    final vertexCount = vertices.length ~/ 3;
    final indices = Uint32List(rawIndices.length);
    for (var index = 0; index < rawIndices.length; index++) {
      final value = rawIndices[index];
      if (!value.isFinite || value != value.truncateToDouble()) {
        throw ArgumentError.value(
          value,
          'indices[$index]',
          'Must be an integer',
        );
      }
      final integer = value.toInt();
      if (integer < 0 || integer >= vertexCount) {
        throw RangeError.range(integer, 0, vertexCount - 1, 'indices[$index]');
      }
      indices[index] = integer;
    }
    return scene_physics.TriMeshShape(vertices: vertices, indices: indices);
  }

  scene_physics.HeightFieldShape _physicsHeightField(
    Map<String, Object?> data,
  ) {
    final width = _positiveInteger(data, 'width');
    final depth = _positiveInteger(data, 'depth');
    if (width < 2 || depth < 2) {
      throw ArgumentError(
        'A height field width and depth must be at least two',
      );
    }
    final values = _numberList(data['heights']);
    if (values.length != width * depth ||
        values.any((value) => !value.isFinite)) {
      throw ArgumentError.value(
        data['heights'],
        'heights',
        'Expected exactly ${width * depth} finite row-major samples',
      );
    }
    return scene_physics.HeightFieldShape(
      width: width,
      depth: depth,
      heights: Float32List.fromList(values),
      scale: _positiveVector3(data['scale'], 'scale', Vector3.all(1)),
    );
  }

  scene_physics.CompoundShape _physicsCompound(
    Map<String, Object?> data,
    int depth,
  ) {
    final values = _objectList(data['children']);
    if (values.isEmpty) {
      throw ArgumentError.value(
        data['children'],
        'children',
        'Cannot be empty',
      );
    }
    return scene_physics.CompoundShape(
      children: [
        for (final raw in values)
          if (_stringObjectMap(raw) case final child)
            scene_physics.CompoundChild(
              shape: _physicsShape(
                child['geometry'] == null
                    ? child
                    : _stringObjectMap(child['geometry']),
                depth + 1,
              ),
              localPose: Matrix4.compose(
                _vector3(child['offset']),
                _quaternion(child['rotation']),
                Vector3.all(1),
              ),
            ),
      ],
    );
  }

  Float32List _physicsFloatTriplets(
    Object? raw,
    String name, {
    required int minimum,
  }) {
    final values = _objectList(raw);
    final flattened = <double>[];
    if (values.isNotEmpty && _deepUnwrap(values.first) is num) {
      for (var index = 0; index < values.length; index++) {
        final value = _deepUnwrap(values[index]);
        if (value is! num || !value.toDouble().isFinite) {
          throw ArgumentError.value(value, '$name[$index]', 'Must be finite');
        }
        flattened.add(value.toDouble());
      }
    } else {
      for (var index = 0; index < values.length; index++) {
        final point = _stringObjectMap(values[index]);
        final coordinates = [point['x'], point['y'], point['z']];
        if (coordinates.any(
          (value) => value is! num || !value.toDouble().isFinite,
        )) {
          throw ArgumentError.value(
            values[index],
            '$name[$index]',
            'Expected finite x, y, and z numbers',
          );
        }
        flattened.addAll([
          (coordinates[0] as num).toDouble(),
          (coordinates[1] as num).toDouble(),
          (coordinates[2] as num).toDouble(),
        ]);
      }
    }
    if (flattened.length < minimum * 3 ||
        flattened.length % 3 != 0 ||
        flattened.any((value) => !value.isFinite)) {
      throw ArgumentError.value(
        raw,
        name,
        'Expected at least $minimum finite xyz points',
      );
    }
    return Float32List.fromList(flattened);
  }

  double _positiveNumber(
    Map<String, Object?> data,
    String key,
    double fallback,
  ) {
    final value = _mapNumber(data, key, fallback);
    if (!value.isFinite || value <= 0) {
      throw ArgumentError.value(value, key, 'Must be finite and positive');
    }
    return value;
  }

  int _positiveInteger(Map<String, Object?> data, String key) {
    final raw = data[key];
    if (raw is! num ||
        !raw.toDouble().isFinite ||
        raw.toDouble() != raw.toDouble().truncateToDouble() ||
        raw <= 0) {
      throw ArgumentError.value(raw, key, 'Must be a positive integer');
    }
    return raw.toInt();
  }

  Vector3 _positiveVector3(Object? raw, String name, Vector3 fallback) {
    final value = _vector3(raw, fallback);
    if (!value.x.isFinite ||
        !value.y.isFinite ||
        !value.z.isFinite ||
        value.x <= 0 ||
        value.y <= 0 ||
        value.z <= 0) {
      throw ArgumentError.value(
        raw,
        name,
        'All axes must be finite and positive',
      );
    }
    return value;
  }

  scene_physics.CombineRule _physicsCombineRule(Object? value) =>
      switch (value?.toString()) {
        null || 'average' => scene_physics.CombineRule.average,
        'min' => scene_physics.CombineRule.min,
        'max' => scene_physics.CombineRule.max,
        'multiply' => scene_physics.CombineRule.multiply,
        final value => throw ArgumentError.value(
          value,
          'combine_rule',
          'Expected average, min, max, or multiply',
        ),
      };

  Map<PhysicsJointAxis, PhysicsJointAxis3d> _physicsJointAxes(Object? value) {
    final axes = <PhysicsJointAxis, PhysicsJointAxis3d>{};
    for (final entry in _stringObjectMap(value).entries) {
      final axis = switch (entry.key) {
        'linear_x' => PhysicsJointAxis.linearX,
        'linear_y' => PhysicsJointAxis.linearY,
        'linear_z' => PhysicsJointAxis.linearZ,
        'angular_x' => PhysicsJointAxis.angularX,
        'angular_y' => PhysicsJointAxis.angularY,
        'angular_z' => PhysicsJointAxis.angularZ,
        _ => null,
      };
      if (axis == null) continue;
      final data = _stringObjectMap(entry.value);
      final motorData = data['motor'] == null
          ? null
          : _stringObjectMap(data['motor']);
      axes[axis] = PhysicsJointAxis3d(
        motion: switch (data['motion']?.toString()) {
          'locked' => PhysicsJointMotion.locked,
          'limited' => PhysicsJointMotion.limited,
          _ => PhysicsJointMotion.free,
        },
        lowerLimit: _mapNumber(data, 'lower', 0),
        upperLimit: _mapNumber(data, 'upper', 0),
        motor: motorData == null
            ? null
            : PhysicsJointMotor3d(
                targetPosition: _mapNumber(motorData, 'target_position', 0),
                targetVelocity: _mapNumber(motorData, 'target_velocity', 0),
                stiffness: _mapNumber(motorData, 'stiffness', 0),
                damping: _mapNumber(motorData, 'damping', 0),
                maxForce: _mapNumber(motorData, 'max_force', double.infinity),
                model: motorData['model']?.toString() == 'force'
                    ? PhysicsJointMotorModel.force
                    : PhysicsJointMotorModel.acceleration,
              ),
      );
    }
    return axes;
  }

  Quaternion _quaternion(Object? value) {
    final euler = _vector3(value);
    return Quaternion.euler(euler.y, euler.x, euler.z);
  }

  Map<String, Object?> _physicsHitTable(PhysicsRayHit hit) => {
    'entity': hit.entity.id,
    'point': _vectorTable(hit.point),
    'normal': _vectorTable(hit.normal),
    'distance': hit.distance,
  };

  Map<String, Object?> _scenePickTable(ScenePickHit3d hit) => {
    'entity': hit.entity.id,
    'point': _vectorTable(hit.point),
    'normal': _vectorTable(hit.normal),
    'distance': hit.distance,
    'uv': hit.uv == null ? null : {'x': hit.uv!.x, 'y': hit.uv!.y},
    'barycentrics': _vectorTable(hit.barycentrics),
    'triangle_index': hit.triangleIndex,
    'primitive_index': hit.primitiveIndex,
  };

  PhysicsRuntime get _physics =>
      engine.resources.maybeGet<PhysicsRuntime>() ??
      (throw StateError(
        'PhysicsPlugin is not installed. Add PhysicsPlugin to GameApp before '
        'calling Physics queries or forces.',
      ));

  ScenePickingRuntime get _picking =>
      engine.resources.maybeGet<ScenePickingRuntime>() ??
      (throw StateError(
        'No ScenePickingRuntime is installed. The render host must provide '
        'one before calling Scene.pick.',
      ));

  ScenePointerRuntime get _pointers =>
      engine.resources.maybeGet<ScenePointerRuntime>() ??
      (throw StateError(
        'No ScenePointerRuntime is installed. The render host must provide '
        'one before calling Pointer APIs.',
      ));

  AssetServer get _assets =>
      engine.resources.maybeGet<AssetServer>() ??
      (throw StateError(
        'AssetPlugin is not installed. Add AssetPlugin or DefaultPlugins to '
        'GameApp before calling Assets.',
      ));

  SceneArchiveSpawner get _sceneSpawner =>
      engine.resources.maybeGet<SceneArchiveSpawner>() ??
      (throw StateError(
        'SceneArchiveAssetPlugin is not installed. Add it before loading or '
        'instantiating scene assets.',
      ));

  static Map<String, Object?> _sceneInstanceTable(
    SceneArchiveInstanceRecord instance,
  ) => {
    'id': instance.id.value,
    'entities': [for (final entity in instance.entities) entity.id],
    'path_prefix': instance.pathPrefix,
  };

  AssetHandle<TextAsset> _textAssetHandle(List<Object?> arguments) {
    final id = (_argument(arguments, 0) as num).toInt();
    return _luaTextAssets[id] ??
        (throw StateError('Unknown Lua text asset handle $id'));
  }

  AssetHandle<SceneArchiveAsset> _sceneAssetHandle(List<Object?> arguments) {
    final id = (_argument(arguments, 0) as num).toInt();
    return _luaSceneAssets[id] ??
        (throw StateError('Unknown Lua scene asset handle $id'));
  }

  static String _assetStateName(AssetLoadState state) => switch (state) {
    AssetLoadState.notLoaded => 'not_loaded',
    AssetLoadState.loading => 'loading',
    AssetLoadState.loaded => 'loaded',
    AssetLoadState.failed => 'failed',
  };

  void _addLuaAssetToGroup(AssetLoadGroup group, int id) {
    if (_luaTextAssets[id] case final handle?) {
      group.add(handle);
      return;
    }
    if (_luaSceneAssets[id] case final handle?) {
      group.add(handle);
      return;
    }
    throw StateError('Unknown Lua asset handle $id');
  }

  void _retainLuaAsset(AssetRetentionScope scope, int id) {
    if (_luaTextAssets[id] case final handle?) {
      scope.retain(handle);
      return;
    }
    if (_luaSceneAssets[id] case final handle?) {
      scope.retain(handle);
      return;
    }
    throw StateError('Unknown Lua asset handle $id');
  }

  bool _unretainLuaAsset(AssetRetentionScope scope, int id) {
    if (_luaTextAssets[id] case final handle?) return scope.unretain(handle);
    if (_luaSceneAssets[id] case final handle?) return scope.unretain(handle);
    throw StateError('Unknown Lua asset handle $id');
  }

  AssetLoadGroup _assetGroup(List<Object?> arguments) {
    final id = (_argument(arguments, 0) as num).toInt();
    return _luaAssetGroups[id] ??
        (throw StateError('Unknown Lua asset group $id'));
  }

  AssetRetentionScope _assetScope(List<Object?> arguments) {
    final id = (_argument(arguments, 0) as num).toInt();
    return _luaAssetScopes[id] ??
        (throw StateError('Unknown Lua asset scope $id'));
  }

  void _ensureLocalTransform(Entity entity) {
    if (engine.world.has<LocalTransform>(entity)) return;
    final gameplayTransform = engine.world.maybeGet<Transform3>(entity);
    engine.world.add(
      entity,
      LocalTransform(
        translation: Vector3(
          gameplayTransform?.x ?? 0,
          gameplayTransform?.y ?? 0,
          gameplayTransform?.z ?? 0,
        ),
      ),
    );
  }

  SceneParticle3d _sceneParticle(Map<String, Object?> data) {
    final modules = _stringList(data['modules']);
    final lifetime = _mapNumber(data, 'lifetime', 1);
    final size = _mapNumber(data, 'size', .1);
    return SceneParticle3d(
      maxParticles: _mapNumber(data, 'max_particles', 128).toInt(),
      rate: _mapNumber(data, 'rate', 10),
      lifetime: lifetime,
      shape: data['shape']?.toString() ?? 'point',
      color: data['color']?.toString() ?? '#ffffff',
      size: size,
      modules: modules,
      lifetimeDistribution: _particleFloat(
        data['lifetime_distribution'],
        lifetime,
      ),
      startSpeed: _particleFloat(data['start_speed'], 1),
      startSize: _particleFloat(data['start_size'], size),
      startRotation: _particleFloat(data['start_rotation'], 0),
      startAngularVelocity: _particleFloat(data['start_angular_velocity'], 0),
      gravity: data['gravity'] == null
          ? (modules.contains('gravity') ? Vector3(0, -9.8, 0) : Vector3.zero())
          : _vector3(data['gravity']),
      looping: data['looping'] != false,
      duration: _mapNumber(data, 'duration', 5),
      fixedStep: _mapNumber(data, 'fixed_step', 1 / 60),
      maxFrameTime: _mapNumber(data, 'max_frame_time', .25),
      seed: (data['seed'] as num?)?.toInt(),
      prewarm: _mapNumber(data, 'prewarm', 0),
      shapeDirection: _vector3(data['shape_direction'], Vector3(0, 1, 0)),
      shapeRadius: _mapNumber(data, 'shape_radius', .5),
      shapeAngle: _mapNumber(data, 'shape_angle', .5),
      shapeHalfExtents: _vector3(data['shape_half_extents'], Vector3.all(.5)),
      shapeSurfaceOnly: data['shape_surface_only'] == true,
      shapeHemisphere: data['shape_hemisphere'] == true,
      bursts: _particleBursts(data['bursts']),
      acceleration: data['acceleration'] == null
          ? null
          : _vector3(data['acceleration']),
      dragCoefficient: (data['drag_coefficient'] as num?)?.toDouble(),
      sizeOverLife: data['size_over_life'] == null
          ? null
          : _particleFloat(data['size_over_life'], 1),
      colorOverLife: _particleColorStops(data['color_over_life']),
      flipbookFrames: (data['flipbook_frames'] as num?)?.toInt(),
      flipbookFramesPerSecond: (data['flipbook_frames_per_second'] as num?)
          ?.toDouble(),
      flipbookRandomStart: data['flipbook_random_start'] == true,
      turbulenceStrength: _mapNumber(data, 'turbulence_strength', 1),
      turbulenceFrequency: _mapNumber(data, 'turbulence_frequency', 1),
      turbulenceScroll: _vector3(data['turbulence_scroll']),
      turbulenceSeed: _mapNumber(data, 'turbulence_seed', 1337).toInt(),
    );
  }

  SceneParticleFloat3d _particleFloat(Object? value, double fallback) {
    final raw = _deepUnwrap(value);
    if (raw is num) return SceneParticleFloat3d.constant(raw.toDouble());
    if (raw == null) return SceneParticleFloat3d.constant(fallback);
    final data = _stringObjectMap(raw);
    return switch (data['kind']?.toString()) {
      'uniform' => SceneParticleFloat3d.uniform(
        _mapNumber(data, 'min', fallback),
        _mapNumber(data, 'max', fallback),
      ),
      'curve' => SceneParticleFloat3d.curve(
        _particleCurve(data['keys']),
        scale: _mapNumber(data, 'scale', 1),
      ),
      'uniform_curve' => SceneParticleFloat3d.uniformCurve(
        _particleCurve(data['min_keys']),
        _particleCurve(data['max_keys']),
      ),
      _ => SceneParticleFloat3d.constant(_mapNumber(data, 'value', fallback)),
    };
  }

  SceneParticleCurve3d _particleCurve(Object? value) => SceneParticleCurve3d([
    for (final raw in _objectList(value))
      SceneParticleKeyframe3d(
        _mapNumber(_stringObjectMap(raw), 'time', 0),
        _mapNumber(_stringObjectMap(raw), 'value', 0),
      ),
  ]);

  List<SceneParticleBurst3d> _particleBursts(Object? value) => [
    for (final raw in _objectList(value))
      SceneParticleBurst3d(
        time: _mapNumber(_stringObjectMap(raw), 'time', 0),
        count: _mapNumber(_stringObjectMap(raw), 'count', 0).toInt(),
        interval: _mapNumber(_stringObjectMap(raw), 'interval', 0),
        cycles: (_stringObjectMap(raw)['cycles'] as num?)?.toInt(),
      ),
  ];

  List<SceneParticleColorStop3d> _particleColorStops(Object? value) => [
    for (final raw in _objectList(value))
      SceneParticleColorStop3d(
        _mapNumber(_stringObjectMap(raw), 'time', 0),
        _stringObjectMap(raw)['color']?.toString() ?? '#ffffff',
      ),
  ];

  Vector3 _vector3(Object? value, [Vector3? fallback]) {
    final raw = _deepUnwrap(value);
    if (raw is List && raw.length >= 3) {
      return Vector3(
        (raw[0] as num).toDouble(),
        (raw[1] as num).toDouble(),
        (raw[2] as num).toDouble(),
      );
    }
    if (raw is Map) {
      num coordinate(Object key, int index, num fallbackValue) =>
          raw[key] as num? ?? raw['${index + 1}'] as num? ?? fallbackValue;
      return Vector3(
        coordinate('x', 0, fallback?.x ?? 0).toDouble(),
        coordinate('y', 1, fallback?.y ?? 0).toDouble(),
        coordinate('z', 2, fallback?.z ?? 0).toDouble(),
      );
    }
    return fallback?.clone() ?? Vector3.zero();
  }

  Map<String, double> _vectorTable(Vector3 value) => {
    'x': value.x,
    'y': value.y,
    'z': value.z,
  };

  ScenePathRegistry3d get _paths {
    final installed = engine.resources.maybeGet<ScenePathRegistry3d>();
    if (installed != null) return installed;
    final paths = ScenePathRegistry3d();
    engine.resources.insert(paths);
    return paths;
  }

  Map<String, Object?> _pathState(ScenePathAsset3d asset) => {
    'name': asset.name,
    'kind': switch (asset.kind) {
      ScenePathKind.polyline => 'polyline',
      ScenePathKind.catmullRom => 'catmull_rom',
      ScenePathKind.bezier => 'bezier',
    },
    'point_count': asset.points.length,
    'length': asset.path.length,
  };

  ScenePrimitive _scenePrimitive(String? value) => switch (value) {
    'sphere' => ScenePrimitive.sphere,
    'icosphere' => ScenePrimitive.icosphere,
    'plane' => ScenePrimitive.plane,
    'cylinder' => ScenePrimitive.cylinder,
    'capsule' => ScenePrimitive.capsule,
    'torus' => ScenePrimitive.torus,
    'disc' => ScenePrimitive.disc,
    'ring' => ScenePrimitive.ring,
    'wedge' => ScenePrimitive.wedge,
    _ => ScenePrimitive.box,
  };

  SceneMaterialKind _sceneMaterialKind(String? value) => switch (value) {
    'pbr' || 'physically_based' => SceneMaterialKind.physicallyBased,
    'sprite' => SceneMaterialKind.sprite,
    'shadow_catcher' => SceneMaterialKind.shadowCatcher,
    'shader' => SceneMaterialKind.shader,
    'fmat' => SceneMaterialKind.fmat,
    _ => SceneMaterialKind.unlit,
  };

  List<SceneShaderInstanceAttribute3d> _sceneShaderInstanceAttributes(
    Object? value,
  ) => [
    for (final raw in _objectList(value))
      SceneShaderInstanceAttribute3d(
        name: _stringObjectMap(raw)['name']?.toString() ?? '',
        type: switch (_stringObjectMap(raw)['type']?.toString()) {
          'vec2' => SceneShaderInstanceAttributeType3d.vec2,
          'vec3' => SceneShaderInstanceAttributeType3d.vec3,
          'vec4' => SceneShaderInstanceAttributeType3d.vec4,
          _ => SceneShaderInstanceAttributeType3d.float,
        },
      ),
  ];

  SceneAlphaMode _sceneAlphaMode(String? value) => switch (value) {
    'mask' => SceneAlphaMode.mask,
    'blend' => SceneAlphaMode.blend,
    _ => SceneAlphaMode.opaque,
  };

  SceneSpriteBlendMode _sceneSpriteBlendMode(String? value) =>
      value == 'additive'
      ? SceneSpriteBlendMode.additive
      : SceneSpriteBlendMode.alpha;

  SceneShadowCatcherMode _sceneShadowCatcherMode(String? value) =>
      value == 'baked'
      ? SceneShadowCatcherMode.baked
      : SceneShadowCatcherMode.live;

  Map<String, SceneTexture3d> _sceneTextures(Object? value) {
    final textures = <String, SceneTexture3d>{};
    for (final entry in _stringObjectMap(value).entries) {
      final data = _stringObjectMap(entry.value);
      final sampling = _stringObjectMap(data['sampling']);
      final atlas = _stringObjectMap(data['atlas']);
      textures[entry.key] = SceneTexture3d(
        asset: data['asset']?.toString(),
        renderTarget: data['render_target']?.toString(),
        liveSource: data['live_source']?.toString(),
        sampling: SceneTextureSampling3d(
          mipmaps: sampling['mipmaps'] != false,
          minFilter: sampling['min_filter'] == 'nearest'
              ? SceneTextureFilter3d.nearest
              : SceneTextureFilter3d.linear,
          magFilter: sampling['mag_filter'] == 'nearest'
              ? SceneTextureFilter3d.nearest
              : SceneTextureFilter3d.linear,
          mipFilter: sampling['mip_filter'] == 'nearest'
              ? SceneTextureMipFilter3d.nearest
              : SceneTextureMipFilter3d.linear,
          maxAnisotropy: _mapNumber(sampling, 'max_anisotropy', 8).round(),
          addressMode: switch (sampling['address_mode']) {
            'clamp_to_edge' => SceneTextureAddressMode3d.clampToEdge,
            'mirror_repeat' => SceneTextureAddressMode3d.mirrorRepeat,
            _ => SceneTextureAddressMode3d.repeat,
          },
        ),
        atlas: atlas.isEmpty
            ? null
            : SceneTextureAtlasTile3d(
                columns: _mapNumber(atlas, 'columns', 1).round(),
                rows: _mapNumber(atlas, 'rows', 1).round(),
                tileSize: _mapNumber(atlas, 'tile_size', 1).round(),
                index: _mapNumber(atlas, 'index', 0).round(),
                padding: _mapNumber(atlas, 'padding', 0).round(),
              ),
        texCoord: _mapNumber(data, 'tex_coord', 0).toInt(),
        offset: _vector2(data['offset'], Vector2.zero()),
        scale: _vector2(data['scale'], Vector2.all(1)),
        rotation: _mapNumber(data, 'rotation', 0),
      );
    }
    return textures;
  }

  SceneLightKind _sceneLightKind(String? value) => switch (value) {
    'directional' => SceneLightKind.directional,
    'spot' => SceneLightKind.spot,
    'area' || 'rect_area' => SceneLightKind.area,
    _ => SceneLightKind.point,
  };

  SceneSemanticAction? _sceneSemanticAction(String value) => switch (value) {
    'tap' => SceneSemanticAction.tap,
    'long_press' => SceneSemanticAction.longPress,
    'increase' => SceneSemanticAction.increase,
    'decrease' => SceneSemanticAction.decrease,
    'focus_gained' => SceneSemanticAction.focusGained,
    'focus_lost' => SceneSemanticAction.focusLost,
    _ => null,
  };

  Set<SceneSemanticAction> _sceneSemanticActions(Iterable<String> names) {
    final actions = <SceneSemanticAction>{};
    for (final name in names) {
      final action = _sceneSemanticAction(name);
      if (action != null) actions.add(action);
    }
    return actions;
  }

  void _removePrimaryGeometry(Entity entity) {
    if (engine.world.has<SceneMesh3d>(entity)) {
      engine.world.remove<SceneMesh3d>(entity);
    }
    if (engine.world.has<SceneInstancedMesh3d>(entity)) {
      engine.world.remove<SceneInstancedMesh3d>(entity);
    }
    if (engine.world.has<SceneLod3d>(entity)) {
      engine.world.remove<SceneLod3d>(entity);
    }
    if (engine.world.has<SceneBillboardBatch3d>(entity)) {
      engine.world.remove<SceneBillboardBatch3d>(entity);
    }
    if (engine.world.has<SceneSweptGeometry3d>(entity)) {
      engine.world.remove<SceneSweptGeometry3d>(entity);
    }
    if (engine.world.has<SceneProceduralMesh3d>(entity)) {
      engine.world.remove<SceneProceduralMesh3d>(entity);
    }
  }

  SceneEnvironment3d _sceneEnvironment(Map<String, Object?> data) {
    final grading = _stringObjectMap(data['color_grading']);
    final bloom = _stringObjectMap(data['bloom_settings']);
    final flare = _stringObjectMap(data['lens_flare_settings']);
    final vignette = _stringObjectMap(data['vignette_settings']);
    final chromatic = _stringObjectMap(data['chromatic_aberration_settings']);
    final grain = _stringObjectMap(data['film_grain_settings']);
    final taa = _stringObjectMap(data['taa_settings']);
    final fog = _stringObjectMap(data['fog_settings']);
    final ao = _stringObjectMap(data['ambient_occlusion_settings']);
    final ssr = _stringObjectMap(data['screen_space_reflections_settings']);
    final gi = _stringObjectMap(data['global_illumination_settings']);
    final rays = _stringObjectMap(data['god_rays_settings']);
    final dof = _stringObjectMap(data['depth_of_field_settings']);
    final autoExposure = _stringObjectMap(data['auto_exposure_settings']);
    final sky = _stringObjectMap(data['sky_settings']);
    return SceneEnvironment3d(
      environmentAsset: data['environment_asset']?.toString(),
      skyAsset: data['sky_asset']?.toString(),
      environmentAssetKind: switch (data['environment_asset_kind']
          ?.toString()) {
        'equirectangular' => SceneEnvironmentAssetKind.equirectangular,
        'ktx2' => SceneEnvironmentAssetKind.ktx2,
        _ => SceneEnvironmentAssetKind.auto,
      },
      environmentMaxWidth: _mapNumber(
        data,
        'environment_max_width',
        4096,
      ).round(),
      environmentDiffuseShAsset: data['environment_diffuse_sh_asset']
          ?.toString(),
      environmentShowSkybox: data['environment_show_skybox'] != false,
      environmentSkyBlur: _mapNumber(data, 'environment_sky_blur', 0),
      environmentRotationY: _mapNumber(data, 'environment_rotation_y', 0),
      fog: data['fog'] == true,
      ambientOcclusion: data['ambient_occlusion'] == true,
      globalIllumination: data['global_illumination'] == true,
      screenSpaceReflections: data['screen_space_reflections'] == true,
      godRays: data['god_rays'] == true,
      depthOfField: data['depth_of_field'] == true,
      autoExposure: data['auto_exposure'] == true,
      temporalAntiAliasing: data['temporal_anti_aliasing'] == true,
      exposure: _mapNumber(data, 'exposure', 1),
      environmentIntensity: _mapNumber(data, 'environment_intensity', 1),
      bloom: data['bloom'] == true || bloom['enabled'] == true,
      bloomIntensity: bloom.containsKey('intensity')
          ? _mapNumber(bloom, 'intensity', .15)
          : _mapNumber(data, 'bloom_intensity', .15),
      lensFlare: data['lens_flare'] == true || flare['enabled'] == true,
      vignette: data['vignette'] == true || vignette['enabled'] == true,
      chromaticAberration:
          data['chromatic_aberration'] == true || chromatic['enabled'] == true,
      filmGrain: data['film_grain'] == true || grain['enabled'] == true,
      toneMapping: switch (data['tone_mapping']?.toString()) {
        'aces' => SceneToneMapping.aces,
        'reinhard' => SceneToneMapping.reinhard,
        'linear' => SceneToneMapping.linear,
        'agx' => SceneToneMapping.agx,
        _ => SceneToneMapping.pbrNeutral,
      },
      agxWhite: _mapNumber(data, 'agx_white', 16.29),
      agxContrast: _mapNumber(data, 'agx_contrast', 1.25),
      colorGrading: data['color_grading'] == true || grading['enabled'] == true,
      colorGradingLutAsset: grading['lut_asset']?.toString(),
      colorGradingLutBlend: _mapNumber(grading, 'lut_blend', 1),
      brightness: _mapNumber(grading, 'brightness', 1),
      contrast: _mapNumber(grading, 'contrast', 1),
      saturation: _mapNumber(grading, 'saturation', 1),
      temperature: _mapNumber(grading, 'temperature', 0),
      colorTint: _mapNumber(grading, 'tint', 0),
      lift: _vector3(grading['lift']),
      gamma: _vector3(grading['gamma'], Vector3.all(1)),
      gain: _vector3(grading['gain'], Vector3.all(1)),
      bloomThreshold: _mapNumber(bloom, 'threshold', 1),
      bloomScatter: _mapNumber(bloom, 'scatter', .7),
      lensFlareIntensity: _mapNumber(flare, 'intensity', 1),
      lensFlareGhostCount: _mapNumber(flare, 'ghost_count', 4).round(),
      lensFlareGhostSpacing: _mapNumber(flare, 'ghost_spacing', .3),
      lensFlareHaloRadius: _mapNumber(flare, 'halo_radius', .35),
      lensFlareHaloIntensity: _mapNumber(flare, 'halo_intensity', 1),
      lensFlareChromaticAberration: _mapNumber(
        flare,
        'chromatic_aberration',
        .005,
      ),
      vignetteIntensity: _mapNumber(vignette, 'intensity', .5),
      vignetteRadius: _mapNumber(vignette, 'radius', .75),
      vignetteSmoothness: _mapNumber(vignette, 'smoothness', .5),
      chromaticAberrationIntensity: _mapNumber(chromatic, 'intensity', .2),
      filmGrainIntensity: _mapNumber(grain, 'intensity', .3),
      taaJitterSequenceLength: _mapNumber(
        taa,
        'jitter_sequence_length',
        11,
      ).round(),
      taaJitterScale: _mapNumber(taa, 'jitter_scale', .46),
      taaMinimumCurrentWeight: _mapNumber(taa, 'minimum_current_weight', .15),
      taaVarianceGamma: _mapNumber(taa, 'variance_gamma', 1.2),
      taaSharpness: _mapNumber(taa, 'sharpness', .15),
      taaObjectMotion: taa['object_motion'] == true,
      taaSkinnedMotion: taa['skinned_motion'] == true,
      highlightThickness: _mapNumber(data, 'highlight_thickness', 3),
      fogSettings: SceneFogSettings3d(
        enabled: fog['enabled'] == true,
        mode: switch (fog['mode']?.toString()) {
          'linear' => SceneFogMode.linear,
          'exponential_squared' => SceneFogMode.exponentialSquared,
          _ => SceneFogMode.exponential,
        },
        color: _vector3(fog['color'], Vector3(.6, .7, .8)),
        skyColorInfluence: _mapNumber(fog, 'sky_color_influence', 0),
        density: _mapNumber(fog, 'density', .02),
        start: _mapNumber(fog, 'start', 0),
        end: _mapNumber(fog, 'end', 200),
        maxOpacity: _mapNumber(fog, 'max_opacity', 1),
        cutoffDistance: _mapNumber(fog, 'cutoff_distance', 0),
        height: _mapNumber(fog, 'height', 0),
        heightFalloff: _mapNumber(fog, 'height_falloff', 0),
        sunInScatter: _mapNumber(fog, 'sun_in_scatter', 0),
        sunInScatterExponent: _mapNumber(fog, 'sun_in_scatter_exponent', 8),
      ),
      ambientOcclusionSettings: SceneAmbientOcclusionSettings3d(
        enabled: ao['enabled'] == true,
        method: ao['method']?.toString() == 'ground_truth'
            ? SceneAoMethod.groundTruth
            : SceneAoMethod.obscurance,
        radius: _mapNumber(ao, 'radius', .33),
        intensity: _mapNumber(ao, 'intensity', 1),
        power: _mapNumber(ao, 'power', 1.5),
        detail: _mapNumber(ao, 'detail', .5),
        bias: _mapNumber(ao, 'bias', .07),
        horizonAngle: _mapNumber(ao, 'horizon_angle', .06),
        directLightAffect: _mapNumber(ao, 'direct_light_affect', 0),
        multiBounce: _mapNumber(ao, 'multi_bounce', 0),
        sampleCount: _mapNumber(ao, 'sample_count', 16).round(),
        sliceCount: _mapNumber(ao, 'slice_count', 3).round(),
        stepsPerSlice: _mapNumber(ao, 'steps_per_slice', 3).round(),
        indirectLight: _mapNumber(ao, 'indirect_light', 0),
        visibilityBitmask: ao['visibility_bitmask'] == true,
        thickness: _mapNumber(ao, 'thickness', .5),
        thicknessHeuristic: _mapNumber(ao, 'thickness_heuristic', .004),
        bentNormals: ao['bent_normals'] == true,
        halfResolution: ao['half_resolution'] != false,
        depthMipChain: ao['depth_mip_chain'] == true,
        specularMode: switch (ao['specular_mode']?.toString()) {
          'simple' => SceneSpecularAoMode.simple,
          'bent_cone' => SceneSpecularAoMode.bentCone,
          _ => SceneSpecularAoMode.none,
        },
      ),
      screenSpaceReflectionsSettings: SceneScreenSpaceReflectionsSettings3d(
        enabled: ssr['enabled'] == true,
        intensity: _mapNumber(ssr, 'intensity', 1),
        maxDistance: _mapNumber(ssr, 'max_distance', 24.4),
        thickness: _mapNumber(ssr, 'thickness', .46),
        stride: _mapNumber(ssr, 'stride', 9),
        maxSteps: _mapNumber(ssr, 'max_steps', 90).round(),
        blur: _mapNumber(ssr, 'blur', .3),
        distanceFadeStart: _mapNumber(ssr, 'distance_fade_start', 0),
        resolutionScale: _mapNumber(ssr, 'resolution_scale', 1),
        debugView: _sceneSsrDebugView(ssr['debug_view']?.toString()),
      ),
      globalIlluminationSettings: SceneGlobalIlluminationSettings3d(
        enabled: gi['enabled'] == true,
        volumeMode: switch (gi['volume_mode']?.toString()) {
          'fit_scene' => SceneGiVolumeMode.fitScene,
          'component' => SceneGiVolumeMode.component,
          _ => SceneGiVolumeMode.followCamera,
        },
        resolution: _vector3(gi['resolution'], Vector3(16, 8, 16)),
        extents: _vector3(gi['extents'], Vector3(20, 10, 20)),
        intensity: _mapNumber(gi, 'intensity', 1),
        hysteresis: _mapNumber(gi, 'hysteresis', .95),
        shadowBias: _mapNumber(gi, 'shadow_bias', .3),
        visibility: _mapNumber(gi, 'visibility', .7),
        visibilityBias: _mapNumber(gi, 'visibility_bias', .08),
        probeUpdateBudget: _mapNumber(gi, 'probe_update_budget', 0).round(),
        injectionResolution: _sceneGiInjectionResolution(
          gi['injection_resolution']?.toString(),
        ),
        fireflyClamp: _mapNumber(gi, 'firefly_clamp', 8),
        emissiveBoost: _mapNumber(gi, 'emissive_boost', 1),
        updateWhenIdleOnly: gi['update_when_idle_only'] == true,
        bakeOnly: gi['bake_only'] == true,
      ),
      godRaysSettings: SceneGodRaysSettings3d(
        enabled: rays['enabled'] == true,
        intensity: _mapNumber(rays, 'intensity', 1),
        density: _mapNumber(rays, 'density', .5),
        anisotropy: _mapNumber(rays, 'anisotropy', .7),
        stepCount: _mapNumber(rays, 'step_count', 24).round(),
        maxDistance: _mapNumber(rays, 'max_distance', 200),
        jitter: _mapNumber(rays, 'jitter', 1),
        color: _vector3(rays['color'], Vector3.all(1)),
      ),
      depthOfFieldSettings: SceneDepthOfFieldSettings3d(
        enabled: dof['enabled'] == true,
        focusDistance: _mapNumber(dof, 'focus_distance', 10),
        fStop: _mapNumber(dof, 'f_stop', 2.8),
        focalLength: _mapNumber(dof, 'focal_length', 0),
        sensorHeight: _mapNumber(dof, 'sensor_height', .024),
        blurScale: _mapNumber(dof, 'blur_scale', 1),
        maxForegroundBlur: _mapNumber(dof, 'max_foreground_blur', 24),
        maxBackgroundBlur: _mapNumber(dof, 'max_background_blur', 32),
        bladeCount: _mapNumber(dof, 'blade_count', 0).round(),
        bladeRotation: _mapNumber(dof, 'blade_rotation', 0),
        bladeCurvature: _mapNumber(dof, 'blade_curvature', 0),
        quality: switch (dof['quality']?.toString()) {
          'low' => SceneDofQuality.low,
          'high' => SceneDofQuality.high,
          _ => SceneDofQuality.medium,
        },
      ),
      autoExposureSettings: SceneAutoExposureSettings3d(
        enabled: autoExposure['enabled'] == true,
        strength: _mapNumber(autoExposure, 'strength', .55),
        compensation: _mapNumber(autoExposure, 'compensation', 0),
        minEv: _mapNumber(autoExposure, 'min_ev', -4),
        maxEv: _mapNumber(autoExposure, 'max_ev', 4),
        speedUp: _mapNumber(autoExposure, 'speed_up', 3),
        speedDown: _mapNumber(autoExposure, 'speed_down', 1),
      ),
      skySettings: SceneSkySettings3d(
        kind: switch (sky['kind']?.toString()) {
          'gradient' => SceneSkyKind.gradient,
          'physical' => SceneSkyKind.physical,
          _ => SceneSkyKind.none,
        },
        zenithColor: sky['zenith_color']?.toString() ?? '#0d2e8c',
        horizonColor: sky['horizon_color']?.toString() ?? '#739ee6',
        groundColor: sky['ground_color']?.toString() ?? '#29231f',
        sunDirection: _vector3(sky['sun_direction'], Vector3(.4, .5, .6)),
        sunColor: sky['sun_color']?.toString() ?? '#fff0cc',
        sunSharpness: _mapNumber(sky, 'sun_sharpness', 400),
        sunAngularRadius: _mapNumber(sky, 'sun_angular_radius', .0175),
        rayleighCoefficient: _mapNumber(sky, 'rayleigh_coefficient', 2),
        rayleighColor: sky['rayleigh_color']?.toString() ?? '#426994',
        mieCoefficient: _mapNumber(sky, 'mie_coefficient', .005),
        mieEccentricity: _mapNumber(sky, 'mie_eccentricity', .8),
        mieColor: sky['mie_color']?.toString() ?? '#b0bacf',
        turbidity: _mapNumber(sky, 'turbidity', 10),
        energy: _mapNumber(sky, 'energy', 1),
        visible: sky['visible'] != false,
        lightEnvironment: sky['light_environment'] != false,
        refresh: switch (sky['refresh']?.toString()) {
          'interval' => SceneSkyRefresh.interval,
          'every_frame' => SceneSkyRefresh.everyFrame,
          _ => SceneSkyRefresh.manual,
        },
        refreshInterval: Duration(
          milliseconds: (_mapNumber(sky, 'refresh_interval', 1) * 1000).round(),
        ),
        faceResolution: _mapNumber(sky, 'face_resolution', 128).round(),
        equirectWidth: _mapNumber(sky, 'equirect_width', 512).round(),
        sunLight: sky['sun_light'] != false,
        sunCastsShadows: sky['sun_casts_shadows'] != false,
        sunIntensityScale: _mapNumber(sky, 'sun_intensity_scale', 1),
        sunPriority: _mapNumber(sky, 'sun_priority', 0).round(),
        shadowSoftness: _mapNumber(sky, 'shadow_softness', .08),
        shadowMaxDistance: _mapNumber(sky, 'shadow_max_distance', 150),
        shadowCascadeCount: _mapNumber(sky, 'shadow_cascade_count', 4).round(),
        shadowMapResolution: _mapNumber(
          sky,
          'shadow_map_resolution',
          1024,
        ).round(),
        contactShadows: sky['contact_shadows'] == true,
        contactShadowDistance: _mapNumber(sky, 'contact_shadow_distance', .3),
      ),
    );
  }

  SceneSsrDebugView _sceneSsrDebugView(String? value) => switch (value) {
    'reflected_uv' => SceneSsrDebugView.reflectedUv,
    'hit_mask' => SceneSsrDebugView.hitMask,
    'normal' => SceneSsrDebugView.normal,
    'confidence' => SceneSsrDebugView.confidence,
    'depth' => SceneSsrDebugView.depth,
    _ => SceneSsrDebugView.composite,
  };

  SceneGiInjectionResolution _sceneGiInjectionResolution(String? value) =>
      switch (value) {
        'half' => SceneGiInjectionResolution.half,
        'quarter' => SceneGiInjectionResolution.quarter,
        'sixteenth' => SceneGiInjectionResolution.sixteenth,
        _ => SceneGiInjectionResolution.eighth,
      };

  Map<String, Object?> _renderGraphCaptureValue(
    SceneRenderGraphCapture capture,
  ) => <String, Object?>{
    'pixel_width': capture.pixelWidth,
    'pixel_height': capture.pixelHeight,
    'total_cpu_microseconds': capture.totalCpuMicroseconds,
    'passes': [
      for (final pass in capture.passes)
        <String, Object?>{
          'name': pass.name,
          'index': pass.index,
          'cpu_microseconds': pass.cpuMicroseconds,
          'reads': pass.reads,
          'writes': pass.writes,
        },
    ],
    'resources': [
      for (final resource in capture.resources)
        <String, Object?>{
          'key': resource.key,
          'pass_index': resource.passIndex,
          'debug_name': resource.debugName,
          'width': resource.width,
          'height': resource.height,
          'format': resource.format,
          'sample_count': resource.sampleCount,
          'storage_mode': resource.storageMode,
          'is_texture': resource.isTexture,
          'byte_length': resource.byteLength,
          'shader_readable': resource.shaderReadable,
          'snapshot_failed': resource.snapshotFailed,
          'has_snapshot': resource.hasSnapshot,
          'has_thumbnail': resource.hasThumbnail,
        },
    ],
  };

  SceneEnvironmentAssetRequest _environmentAssetRequest(List<Object?> args) {
    final data = _stringObjectMap(_argument(args, 1));
    return SceneEnvironmentAssetRequest(
      asset: _string(args, 0),
      kind: switch (data['kind']?.toString()) {
        'equirectangular' => SceneEnvironmentAssetKind.equirectangular,
        'ktx2' => SceneEnvironmentAssetKind.ktx2,
        _ => SceneEnvironmentAssetKind.auto,
      },
      maxWidth: _mapNumber(data, 'max_width', 4096).round(),
      diffuseSphericalHarmonicsAsset: data['diffuse_sh_asset']?.toString(),
    );
  }

  void _replaceComponent<T extends Object>(Entity entity, T component) {
    if (engine.world.has<T>(entity)) engine.world.remove<T>(entity);
    engine.world.add<T>(entity, component);
  }

  ScriptProperties _properties(Entity entity) {
    final existing = engine.world.maybeGet<ScriptProperties>(entity);
    if (existing != null) return existing;
    final created = ScriptProperties();
    engine.world.add(entity, created);
    return created;
  }

  ScriptGroups _groups(Entity entity) {
    final existing = engine.world.maybeGet<ScriptGroups>(entity);
    if (existing != null) return existing;
    final created = ScriptGroups();
    engine.world.add(entity, created);
    return created;
  }

  ScriptDrawings _drawings(Entity entity) {
    final existing = engine.world.maybeGet<ScriptDrawings>(entity);
    if (existing != null) return existing;
    final created = ScriptDrawings();
    engine.world.add(entity, created);
    return created;
  }

  ScriptHud _hud(Entity entity) {
    final existing = engine.world.maybeGet<ScriptHud>(entity);
    if (existing != null) return existing;
    final created = ScriptHud();
    engine.world.add(entity, created);
    return created;
  }

  ScriptParticleEmitters _particles(Entity entity) {
    final existing = engine.world.maybeGet<ScriptParticleEmitters>(entity);
    if (existing != null) return existing;
    final created = ScriptParticleEmitters();
    engine.world.add(entity, created);
    return created;
  }

  ScriptComponents _scriptComponents(Entity entity) {
    final existing = engine.world.maybeGet<ScriptComponents>(entity);
    if (existing != null) return existing;
    final created = ScriptComponents();
    engine.world.add(entity, created);
    return created;
  }
}

enum _ScriptTimerClock { frame, fixed }

class _ScriptTimer {
  _ScriptTimer(
    this.duration,
    this.repeating, {
    this.clock = _ScriptTimerClock.fixed,
    this.paused = false,
  }) : remaining = duration;

  final double duration;
  final bool repeating;
  final _ScriptTimerClock clock;
  bool paused;
  double remaining;
}

class _LuaTimeState {
  double scale = 1;
  bool paused = false;
  double delta = 0;
  double elapsed = 0;
  double unscaledDelta = 0;
  double unscaledElapsed = 0;
  int frame = 0;
  double fixedDelta = 0;
  double fixedElapsed = 0;
  double unscaledFixedElapsed = 0;
  int fixedTick = 0;

  void setScale(double value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError.value(
        value,
        'scale',
        'must be finite and non-negative',
      );
    }
    scale = value;
  }

  double advanceFrame(double value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError.value(
        value,
        'delta',
        'must be finite and non-negative',
      );
    }
    unscaledDelta = value;
    unscaledElapsed += value;
    delta = paused ? 0 : value * scale;
    elapsed += delta;
    frame++;
    return delta;
  }

  double advanceFixed(double value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError.value(
        value,
        'delta',
        'must be finite and non-negative',
      );
    }
    unscaledFixedElapsed += value;
    fixedDelta = paused ? 0 : value * scale;
    fixedElapsed += fixedDelta;
    fixedTick++;
    return fixedDelta;
  }
}
