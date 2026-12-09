---@meta _
---Generated LuaLS annotations for node_engine.
---Do not execute this file; add it to LuaLS as a library.
---Generator: lualike.docs
---Schema: 2

---@alias HotReloadKind "asset"|"scene"|"prefab"|"script"|"material"|"shader" Asset-backed category accepted by HotReload.path.

---@alias ComponentBundle {[string]:table} Component names mapped to reflected field values.

---@alias TimerClock "frame"|"fixed" Scaled clock driving a Lua timer.

---@alias StateValue string|number|boolean Comparable scalar value stored by a Lua state machine.

---@alias ComponentLifecycle "added"|"changed"|"removed" Component transition observed by a Lua observer system.

---@alias SystemSchedule "startup"|"pre_update"|"fixed_update"|"update"|"post_update"|"shutdown"|string Built-in stage or a custom schedule registered with App.add_schedule.

---@alias SystemHandler fun(context: integer|integer[]|QueryRow[], delta: number, events: ScriptEvent[], local_state: table) Unfiltered systems receive the host entity; queried systems receive entity identifiers or fetched rows. Local state is isolated per registration.

---@alias RunCondition fun(entity: integer, delta: number): boolean Predicate controlling whether a Lua system or set runs.

---@alias SystemErrorHandler fun(error: string, system: string, schedule: SystemSchedule): boolean Handles one Lua system failure; return true to continue the schedule.

---@alias PrefabFactory fun(entity: integer) Imperative setup function receiving the new entity.

---@alias FmatParameterValue number|Vec2|Vec3|Vec4|number[]|string Typed FMAT value; hex strings target source-color-aware vec4 parameters and 16-number arrays target mat4.

---@alias PhysicsCombineRule "average"|"min"|"max"|"multiply" How two collider material values combine at contact.

---@alias SceneMeshTopology "triangles"|"triangle_strip"|"lines"|"line_strip"|"points" GPU primitive assembly for procedural geometry.

---@alias ShaderMaterialSceneInput "opaque_scene_color"|"filtered_scene_color"|"depth" Engine texture produced for a custom material.

---@alias PostEffectInsertion "before_tone_mapping"|"after_tone_mapping" Post-effect color-chain insertion point.

---@alias CustomRenderStage "after_scene"|"before_tone_mapping"|"after_tone_mapping"|"after_anti_aliasing" Stable custom-pass pipeline anchor.

---@alias CustomRenderInput "depth"|"normals"|"shadow_map" Optional engine geometry input requested by a pass.

---@alias GpuAssetKind "texture"|"scene" Shared-cache loader used by GpuResources.preload.

---@alias EnvironmentAssetState "not_loaded"|"loading"|"loaded"|"failed" Asynchronous HDR environment residency state.

---@alias AssetEventKind "added"|"loaded"|"modified"|"failed"|"removed" Lifecycle transition emitted by the typed asset cache.

---@alias AssetLoadState "not_loaded"|"loading"|"loaded"|"failed" Asynchronous state returned by Assets.state.

---@class ReflectedTypeInfo
---One native ECS type exposed through engine reflection.
---
---@field kind? 'component'|'resource'|'event' # Registry containing this type.
---@field name? string # Stable scripting name.
---@field dart_type? string # Native Dart runtime type name.
---@field schema? ReflectedComponentSchema # Defaults and field validation metadata.

---@class TransformComponent
---Reflected `transform` value used by grid and world gameplay.
---
---@field x? number # World X position.
---@field y? number # World Y position.
---@field z? number # World Z position.

---@class LocalTransformComponent
---Reflected `local_transform` value consumed by renderer hierarchy propagation.
---
---@field translation? Vec3 # Translation relative to the parent.
---@field rotation? Vec4 # Quaternion rotation as x, y, z, w.
---@field scale? Vec3 # Scale relative to the parent.

---@class GroupsComponent
---Reflected `groups` value used by scene/group queries.
---
---@field values? string[] # Unique group names.

---@class MoverComponent
---Reflected `mover` component for grid-based movement.
---
---@field speed? number # Movement speed in world units per second.
---@field direction? 'none'|'left'|'right'|'up'|'down' # Current movement direction.
---@field requested? 'none'|'left'|'right'|'up'|'down' # Buffered direction requested by input or AI.

---@class DoorComponent
---Reflected `door` state.
---
---@field open? boolean # Whether actors may pass through the door.

---@class TrapComponent
---Reflected `trap` state.
---
---@field active? boolean # Whether the trap can currently trigger.
---@field cooldown? number # Remaining cooldown in seconds.

---@class SceneArchiveRestoreOptions
---Controls path remapping while restoring portable scenes.
---
---@field path_prefix? string # Destination root prepended to archived /root paths.

---@class SceneArchiveInstance
---Entities created from one reusable scene asset.
---
---@field id integer # Stable tracked scene instance identifier.
---@field entities integer[] # Created entities in archive-local id order.
---@field path_prefix? string # Normalized path prefix used for this instance.

---@class SceneArchiveRuntimeComponent
---One independently stored Lua/runtime ECS component.
---
---@field namespace string # Stable component namespace.
---@field name string # Component name within the namespace.
---@field value? any # JSON-compatible component value, including nil.

---@class SceneArchiveEntity
---One backend-neutral entity in a versioned scene archive.
---
---@field id integer # Archive-local id.
---@field parent? integer # Archive-local parent id.
---@field path? string # Stable scene-tree path.
---@field transform? Vec3 # Legacy gameplay position.
---@field local_transform? table # Translation, quaternion rotation, and scale.
---@field properties? table<string|any> # Portable exported properties.
---@field groups? string[] # Sorted scene groups.
---@field components? table<string|table> # Compatibility aggregate script components.
---@field runtime_components? SceneArchiveRuntimeComponent[] # Independent Lua/runtime components with structural identities.
---@field native_components? table<string|any> # Plugin components encoded by registered native codecs.

---@class SceneArchiveData
---JSON-compatible Node scene archive.
---
---@field format "node.scene" # Archive format identifier.
---@field version integer # Archive schema version.
---@field entities SceneArchiveEntity[] # Portable entity records.

---@class ComponentFieldSchema
---Reflected validation and editor metadata for a script or native component field.
---
---@field type? "any"|"boolean"|"entity"|"integer"|"number"|"string"|"table" # Expected Lua value type.
---@field default? any # Default used when the defaults table omits this field.
---@field required? boolean # Rejects nil values when true.
---@field description? string # Inspector tooltip and generated documentation.
---@field min? number # Inclusive numeric lower bound.
---@field max? number # Inclusive numeric upper bound.
---@field one_of? any[] # Finite set of permitted values.
---@field step? number # Suggested numeric inspector increment.
---@field editor? "default"|"slider"|"color"|"entity"|"asset" # Preferred editor control.

---@class ComponentSchemaOptions
---Optional reflection settings passed to Component.define.
---
---@field fields? table<string|ComponentFieldSchema|string> # Field descriptors or shorthand type strings.
---@field allow_extra? boolean # Whether undeclared fields are accepted; defaults to true.
---@field requires? {[string]:table|boolean} # Required component names mapped to defaults, or true for defaults.

---@class ReflectedComponentSchema
---Normalized schema returned by Component.schema.
---
---@field defaults table # Merged component defaults.
---@field fields table<string|ComponentFieldSchema> # Normalized field descriptors.
---@field allow_extra boolean # Whether undeclared fields are accepted.
---@field requires? {[string]:table} # Components automatically installed with this one.

---@class ResourceChangeCursor
---Serializable cursor for named resource lifecycle reads.
---
---@field native_tick? integer # Last observed typed-resource tick.
---@field script_tick? integer # Last observed Lua-resource tick.

---@class ResourceChangeResult
---Lifecycle state for one named resource.
---
---@field exists boolean # Whether the resource currently exists.
---@field added boolean # Added since the supplied cursor.
---@field changed boolean # Added or replaced since the supplied cursor.
---@field removed boolean # Removed since the supplied cursor.
---@field cursor ResourceChangeCursor # Cursor to provide to the next read.

---@class AssetDependency
---Type-erased identity in the asset dependency graph.
---
---@field handle integer # Stable asset identifier.
---@field path string # Normalized logical path.
---@field type string # Registered Dart asset type name.

---@class AssetGroupProgress
---Deduplicated readiness across a preload group graph.
---
---@field state AssetLoadState # Aggregate state with failures taking precedence.
---@field fraction number # Loaded assets divided by all unique assets.
---@field total integer # Unique members and transitive dependencies.
---@field loaded integer # Loaded unique assets.
---@field loading integer # Unique assets currently loading.
---@field not_loaded integer # Unique assets no longer present in the server.
---@field failed integer # Unique assets whose loader failed.

---@class AssetCollectionResult
---Result of dependency-aware unused-asset collection.
---
---@field removed AssetDependency[] # Assets disposed in dependent-first order.
---@field retained integer # Assets protected by live scope dependency graphs.

---@class TextAssetEvent
---One retained text-asset lifecycle transition.
---
---@field kind AssetEventKind # Lifecycle transition kind.
---@field handle integer # Stable text-asset handle.
---@field path string # Normalized logical asset path.
---@field error? string # Failure text when kind is failed.

---@class LuaModuleAsset
---Named Lua source module preloaded from a game package asset.
---
---@field name string # Dotted module name passed to require().
---@field path string # Relative Flutter asset path ending in .lua.

---@class GamePackageDefinition
---Lua-first game metadata and script dependency graph.
---
---@field id string # Stable game id.
---@field name string # Player-facing game name.
---@field tagline? string # Short launcher description.
---@field campaign? string # Campaign display name.
---@field autoload? string # Lua lifecycle entry-point asset.
---@field behavior? string|false # Per-actor behavior asset, or false to disable it.
---@field prefabs? string # Prefab registration module asset.
---@field prefab_module? string # Module name exported by the prefab asset.
---@field modules? LuaModuleAsset[] # Additional modules available through require().
---@field player_renderer? "native"|"script" # Player rendering ownership.
---@field platform_environment? string # Platformer environment theme.
---@field controls? string # Control hint shown by the game HUD.
---@field icon? string # Launcher icon style.
---@field accent_color? string # Hex package accent color.
---@field background_color? string # Hex package background color.

---@class GameCatalogManifest
---Manifest returned by a Lua game package.
---
---@field catalog_name? string # Optional catalog display name.
---@field games GamePackageDefinition[] # Games exported by this package.
---@field levels table[] # Lua-authored campaign levels.

---@class GamePackageIndex
---Root catalog listing independently loadable manifests.
---
---@field name string # Game-center display name.
---@field manifests string[] # Relative Lua manifest asset paths.

---@class TimerOptions
---Configuration for a named Lua timer.
---
---@field repeating? boolean # Restarts while preserving overshoot after expiration.
---@field clock? TimerClock # Clock advanced by update or fixed_update.
---@field paused? boolean # Starts this timer paused.

---@class SystemExecutionDiagnostic
---Retained execution measurements for one Lua system.
---
---@field name string # System name.
---@field runs integer # Executed handler count.
---@field skips integer # Condition-skipped count.
---@field failures integer # Caught handler failure count.
---@field last_microseconds integer # Most recent handler duration.
---@field total_microseconds integer # Accumulated handler duration.
---@field max_microseconds integer # Longest handler duration.

---@class ScheduleDiagnostic
---Retained schedule and per-system execution measurements.
---
---@field name string # Schedule name.
---@field runs integer # Completed schedule count.
---@field last_microseconds integer # Most recent schedule duration.
---@field total_microseconds integer # Accumulated schedule duration.
---@field max_microseconds integer # Longest schedule duration.
---@field systems SystemExecutionDiagnostic[] # Systems in registration order.

---@class LuaBehaviorOptions
---Reflected lua_behavior component; provide exactly one of source or asset.
---
---@field source? string # Inline Lua source for generated behaviors and tests.
---@field asset? string # Text asset path loaded through AssetServer.
---@field script_path? string # Optional diagnostic/module-resolution source path.
---@field enabled? boolean # Whether the VM should be attached; defaults to true.

---@class LuaPlugin
---Named reusable Lua application feature.
---
---@field name string # Stable plugin identity.
---@field build fun() # Composition builder executed at most once.
---@field dependencies? LuaPlugin[] # Plugins installed before this plugin builds.
---@field finish? fun() # Optional hook run after the full plugin graph builds.
---@field cleanup? fun() # Optional reverse-order shutdown hook.

---@class LuaPluginGroup
---Immutable ordered and configurable Lua plugin bundle.
---
---@field name string # Stable group identity.
---@field members LuaPlugin[] # Internal ordered plugin members.

---@class LuaPluginMemberState
---Inspectable plugin-group member state.
---
---@field name string # Plugin identity.
---@field enabled boolean # Whether installation includes this member.

---@class PrefabChild
---Child prefab composed beneath a data-driven prefab.
---
---@field prefab string # Registered prefab to instantiate.
---@field name? string # Relative path segment; defaults to the array index.
---@field path? string # Explicit scene path overriding the relative path.
---@field x? number # X offset from the parent instance.
---@field y? number # Y offset from the parent instance.
---@field z? number # Z offset from the parent instance.
---@field components? ComponentBundle # Per-child component overrides.

---@class RelationEdge
---One directed entity relation and its optional payload.
---
---@field source integer # Source entity identifier.
---@field target integer # Target entity identifier.
---@field value any # Relation payload.

---@class PrefabDefinition
---Inspectable entity template with inheritance and child composition.
---
---@field extends? string # Base prefab whose component fields are inherited.
---@field components? ComponentBundle # Reflected native and Lua component fields.
---@field children? PrefabChild[] # Child instances parented to the created entity.
---@field setup? PrefabFactory # Optional imperative setup after component insertion.

---@class PrefabSpawnRequest
---One root hierarchy requested through a deferred prefab batch.
---
---@field name string # Registered data prefab to spawn.
---@field path string # Absolute scene path assigned after materialization.
---@field x? number # Root X position.
---@field y? number # Root Y position.
---@field z? number # Root Z position.
---@field components? ComponentBundle # Per-root component overrides.

---@class PrefabInstanceInfo
---Tracked provenance for one live data-prefab instance.
---
---@field entity integer # Live entity id.
---@field prefab string # Instantiated prefab name.
---@field path string # Registered scene path.
---@field revision integer # Last applied registry revision.
---@field current_revision integer # Current registry revision.
---@field stale boolean # Whether this prefab or an ancestor changed.
---@field overrides ComponentBundle # Explicit per-instance overrides.
---@field children {[string]:integer} # Tracked composed child entities.

---@class PrefabComponentDiff
---Three-way editor values for one changed component.
---
---@field previous? table|nil # Previously applied prefab value.
---@field current? table|nil # Current live component value.
---@field prefab? table|nil # Value resolved from the current prefab.

---@class PrefabInstanceDiff
---Inspectable differences between a live entity and its prefab.
---
---@field entity integer # Live entity id.
---@field prefab string # Prefab name.
---@field stale boolean # Whether a relevant definition changed.
---@field components {[string]:PrefabComponentDiff} # Changed components by reflected name.

---@class ComponentBatchPatch
---One entity and component bundle in a deferred batch patch.
---
---@field entity integer # Live entity to update.
---@field components ComponentBundle # Components to add or replace.

---@class ComponentBatchRemoval
---Named component removals for one entity in a batch.
---
---@field entity integer # Live entity to update.
---@field components string[] # Component names removed together.

---@class PrefabCatalogLoadResult
---Result of loading or reloading a versioned prefab catalog.
---
---@field handle integer # Typed text-asset handle used for later reloads.
---@field version integer # Validated prefab catalog format version.
---@field names string[] # Registered prefab names in stable order.

---@class SystemOptions
---Query, ordering, set membership, and condition for a Lua system.
---
---@field query? QueryFilter # Entity query passed to the system handler.
---@field before? string|string[] # Systems or sets that must execute later.
---@field after? string|string[] # Systems or sets that must execute earlier.
---@field in_set? string # Legacy singular named set this system belongs to.
---@field in_sets? string|string[] # Named sets this system belongs to.
---@field run_if? RunCondition # Condition evaluated before each scheduled run.
---@field events? string|string[] # Named buffered events passed as the handler third argument.
---@field event_target? integer|'self' # Optional entity routing filter; self is the behavior entity.
---@field event_include_broadcast? boolean # Includes untargeted broadcasts when event_target is set.
---@field local_state? table # Initial state copied for this registration and passed as the handler fourth argument.
---@field on_error? "continue"|SystemErrorHandler # Continues the schedule after a failed handler, optionally after invoking a callback.
---@field reads? string|string[] # Components read directly by this system.
---@field writes? string|string[] # Components mutated directly by this system.
---@field resource_reads? string|string[] # Named resources read directly by this system.
---@field resource_writes? string|string[] # Named resources mutated directly by this system.
---@field exclusive? boolean # Declares unrestricted world access.
---@field allow_ambiguous_with? string|string[] # Systems allowed to remain unordered despite an access conflict.
---@field in_state? StateCondition # Runs only while the named state has this value.
---@field on_enter? StateCondition # Runs once on entry to the specified state.
---@field on_exit? StateCondition # Runs once on exit from the specified state.

---@class SystemSetOptions
---Shared ordering and condition applied to a named system set.
---
---@field before? string|string[] # Systems or sets that must execute later.
---@field after? string|string[] # Systems or sets that must execute earlier.
---@field run_if? RunCondition # Condition shared by every member of the set.

---@class StateCondition
---A named Lua state machine and one matching value.
---
---@field name? string # State-machine name.
---@field value? StateValue # State value to match.

---@class ScriptStateTransition
---Payload emitted when a deferred Lua state change applies.
---
---@field name? string # State-machine name.
---@field from? StateValue # Previous state.
---@field to? StateValue # New state.

---@class ScriptEvent
---One named Lua event retained by the shared engine event bus.
---
---@field name? string # Event name.
---@field source? integer|nil # Optional source entity identifier.
---@field target? integer|nil # Optional target entity identifier.
---@field payload? any # Event payload.
---@field sequence? integer # Monotonic event-bus sequence.

---@class EventReadResult
---One named event stream and its advanced cursor.
---
---@field events? ScriptEvent[] # Unseen matching events.
---@field cursor? integer # Cursor for the next read.
---@field missed? integer # Events lost because the reader exceeded retention.

---@class EventReadAllResult
---Merged named event streams and their independent cursors.
---
---@field events? ScriptEvent[] # Unseen events sorted by send sequence.
---@field cursors? {[string]:integer} # Per-name cursors for the next read.
---@field missed? {[string]:integer} # Per-name retention-overflow counts.

---@class StructuralQueryClause
---One structural branch used inside QueryFilter.any_of.
---
---@field with? string[] # Components that must all be present.
---@field all? string[] # Alias for with.
---@field any? string[] # At least one component must be present.
---@field without? string[] # Components that must be absent.
---@field none? string[] # Alias for without.
---@field groups? string[] # Scene groups that must all be present.

---@class QueryFilter
---Declarative ECS filters used by World queries and systems.
---
---@field with? string[] # Components that must all be present.
---@field all? string[] # Alias for with.
---@field any? string[] # At least one component must be present.
---@field without? string[] # Components that must be absent.
---@field none? string[] # Alias for without.
---@field groups? string[] # Required scene groups.
---@field any_of? StructuralQueryClause[] # Matches when at least one complete structural clause matches, in addition to the outer filter.
---@field fetch? string|string[] # Components copied into query rows; fetched components are implicitly required.
---@field fetch_optional? string|string[] # Components copied when present without restricting which entities match.
---@field has? string|string[] # Component names reported as booleans in QueryRow.has without fetching their values or restricting matches.
---@field write? string|string[] # Writable components copied into system rows and committed after a successful handler.
---@field added? string|string[] # Components added since this system or cursor last ran.
---@field changed? string|string[] # Components added or mutated since the previous run.
---@field removed? string|string[] # Components removed since the previous run.
---@field unordered? boolean # Streams packed archetype rows without sorting; use only when iteration order is irrelevant.

---@class WorldArchetypeInfo
---Stable native and runtime ECS component layout retained by one world.
---
---@field id integer # World-local stable archetype identifier.
---@field components string[] # Sorted reflected, Lua-defined, or Dart type names in the layout.
---@field has table<string|boolean> # Presence booleans requested through QueryFilter.has.
---@field entities integer # Number of live entities currently in the layout.
---@field active boolean # Whether the layout currently contains entities.

---@class WorldStorageDiagnostics
---Validated packed ECS storage shape for profiling and tools.
---
---@field entities integer # Live entities.
---@field reserved_entities integer # Reserved but not yet materialized entities.
---@field archetypes integer # Stable layouts retained by the world.
---@field active_archetypes integer # Layouts containing live rows.
---@field packed_rows integer # Dense entity rows across all layouts.
---@field packed_columns integer # Packed component columns across all layouts.
---@field packed_values integer # Component values stored across all packed columns.
---@field component_keys integer # Native and runtime component identities known to the world.
---@field cached_transitions integer # Reciprocal archetype transition edges.
---@field pending_commands integer # Deferred structural commands awaiting flush.
---@field change_tick integer # Current world change-detection tick.

---@class WorldEntityLocation
---Ephemeral dense row occupied by an entity in its current archetype.
---
---@field archetype integer # Stable world-local archetype identifier.
---@field row integer # Dense row, which may change after structural mutation.

---@class QueryRow
---One live entity and its component snapshots; fields declared by QueryFilter.write are mutable in system handlers.
---
---@field entity integer # Matching entity identifier.
---@field components table<string|any> # Values keyed by requested fetch/write names; absent optional names are omitted.

---@class QueryEntityPair
---One unique unordered pair from World.query_pairs.
---
---@field first integer # First entity identifier.
---@field second integer # Second entity identifier.

---@class QueryRowPair
---One unique unordered pair from World.query_row_pairs.
---
---@field first QueryRow # First packed row.
---@field second QueryRow # Second packed row.

---@class QueryCursor
---Opaque lifecycle position returned by World.query_changes.
---
---@field world_tick? integer # Unified native and Lua component lifecycle tick.

---@class QueryCacheDiagnostics
---Aggregate prepared-query cache statistics for one Lua VM.
---
---@field plans integer # Distinct structural query plans.
---@field scanned_archetypes integer # Total layouts examined across plans.
---@field matched_archetypes integer # Total matching layouts retained across plans.
---@field refreshes integer # Incremental cache refresh passes.
---@field archetype_checks integer # Actual layout predicate evaluations across all refreshes.

---@class QueryChangeResult
---Incremental query result and its next cursor.
---
---@field entities? integer[] # Entities matching the query.
---@field rows? QueryRow[] # Data rows when the query declares fetch or write names.
---@field cursor? QueryCursor # Cursor to pass to the next query.
---@field removals_truncated? boolean # True when this cursor lagged behind bounded removal history.

---@class SceneMeshOptions
---Backend-neutral primitive mesh definition.
---
---@field primitive? "box"|"sphere"|"plane"|"cylinder"|"capsule" # Primitive shape.
---@field width? number # Width in world units.
---@field height? number # Height in world units.
---@field depth? number # Depth in world units.
---@field radius? number # Radius for rounded primitives.
---@field render_layer? integer # Render and picking layer mask.
---@field raycastable? boolean # Whether render-geometry picking tests this mesh.

---@class SceneRenderPolicyOptions
---Per-entity renderer scheduling and lighting policy.
---
---@field frustum_culled? boolean # Skips bounded subtrees outside the camera frustum.
---@field light_channel_mask? integer # Eight-bit mask selecting lights that affect meshes.
---@field shadow_static? boolean # Caches stable shadow casters across frames.
---@field casts_shadows? boolean # Whether meshes render into shadow maps.
---@field recursive? boolean # Applies policy to imported descendants.

---@class SceneVertexAttribute
---One named custom per-vertex float stream.
---
---@field components? integer # Values per vertex, from one through four.
---@field data? number[] # Tightly packed attribute values.

---@class SceneProceduralMeshOptions
---Structure-of-arrays data for arbitrary GPU geometry.
---
---@field positions? number[] # XYZ positions.
---@field normals? number[] # Optional XYZ normals; generated for triangles when absent.
---@field tex_coords? number[] # Optional primary UV pairs.
---@field tex_coords_1? number[] # Optional secondary UV pairs.
---@field colors? number[] # Optional linear RGBA colors.
---@field tangents? number[] # Optional XYZW tangents.
---@field indices? integer[] # Optional vertex indices.
---@field topology? SceneMeshTopology # Primitive assembly mode.
---@field dynamic? boolean # Use reusable updatable GPU buffers.
---@field attributes? {[string]:SceneVertexAttribute} # Custom shader vertex streams.
---@field morph_targets? SceneMorphTarget[] # Additive blend-shape deltas.
---@field morph_weights? number[] # Per-entity live blend-shape weights.
---@field visible? boolean # Whether the mesh draws.
---@field render_layer? integer # Render and picking layer mask.
---@field raycastable? boolean # Retain CPU data for triangle picking.

---@class SceneMorphTarget
---One additive morph target aligned to the base vertices.
---
---@field name? string # Target name.
---@field position_deltas? number[] # XYZ position deltas.
---@field normal_deltas? number[] # Optional XYZ normal deltas.
---@field tangent_deltas? number[] # Optional XYZ tangent deltas.
---@field default_weight? number # Initial weight when live weights are absent.

---@class SceneSemanticsOptions
---Projected accessibility metadata for a 3D entity.
---
---@field label? string # Spoken label.
---@field value? string # Spoken value.
---@field hint? string # Interaction hint.
---@field button? boolean # Whether the entity behaves as a button.
---@field sort_order? number # Accessibility traversal order.
---@field text_direction? "ambient"|"ltr"|"rtl" # Direction used to read semantic text.
---@field occlusion_hiding? boolean # Hides semantics while scene geometry occludes it.
---@field bounds_min? Vec3 # Optional local focus bounds minimum.
---@field bounds_max? Vec3 # Optional local focus bounds maximum.
---@field actions? ("tap"|"long_press"|"increase"|"decrease"|"focus_gained"|"focus_lost")[] # Actions dispatched to the host action handler.

---@class SceneAnimationOptions
---One concurrently blendable model animation clip.
---
---@field name string # Imported or script-authored clip name.
---@field playing? boolean # Whether playback advances.
---@field loop? boolean # Whether playback wraps.
---@field weight? number # Blend weight from 0 to 1.
---@field speed? number # Playback rate; negative reverses.
---@field time? number # Initial playback position in seconds.

---@class SceneAnimationKeyframe
---One key in a script-authored animation timeline.
---
---@field time number # Non-negative time in seconds.
---@field value number[] # XYZ, XYZW quaternion, or a vector of morph weights.

---@class SceneAnimationChannelOptions
---A named-node property timeline.
---
---@field node? string # Target node name; empty targets the model root.
---@field property "translation"|"rotation"|"scale"|"weights" # Animated local property.
---@field keys SceneAnimationKeyframe[] # Ordered keyframes.

---@class SceneAuthoredAnimationOptions
---A reusable animation authored entirely in Lua.
---
---@field name string # Unique clip name.
---@field channels SceneAnimationChannelOptions[] # Transform and morph timelines.

---@class SceneModelNodeOverrideOptions
---Partial override for a node inside an imported model.
---
---@field visible? boolean # Node and subtree visibility.
---@field position? Vec3 # Local translation.
---@field rotation? Vec4 # Normalized local XYZW quaternion.
---@field rotation_euler? Vec3 # Local XYZ Euler rotation in radians.
---@field scale? Vec3 # Local scale.
---@field morph_weights? number[] # Facial or mesh morph weights in imported target order.

---@class SceneModelNodeState
---Latest model-load or reconciliation snapshot of one imported model node.
---
---@field path string # Stable child-index path.
---@field name_path string # Readable hierarchy path.
---@field name string # Imported node name.
---@field parent_path string|nil # Parent index path.
---@field visible boolean # Current visibility.
---@field position Vec3 # Current local position.
---@field rotation Vec4 # Current local XYZW rotation.
---@field scale Vec3 # Current local scale.
---@field world_position Vec3 # Current world position.
---@field morph_target_names string[] # Imported morph names.
---@field morph_weights number[]|nil # Current morph weights.

---@class SceneAnimationControlOptions
---Partial update for an imported animation clip.
---
---@field playing? boolean # Pause or resume.
---@field loop? boolean # Wrap at clip boundaries.
---@field weight? number # Blend weight from 0 to 1.
---@field speed? number # Rate multiplier; negative reverses.
---@field time? number # Seek position in seconds.
---@field replay? boolean # Seek to zero and start playback.

---@class SceneAnimationState
---Requested ECS playback state for a model clip.
---
---@field name string # Imported or script-authored clip name.
---@field playing boolean # Whether playback advances.
---@field loop boolean # Whether playback wraps.
---@field weight number # Blend weight.
---@field speed number # Playback rate.
---@field time number # Most recently requested seek position.
---@field seek_revision integer # Monotonic seek command revision.

---@class SceneModelOptions
---Imported Flutter Scene model and playback settings.
---
---@field path? string # Asset path.
---@field kind? "model"|"fscene" # GLB/runtime model source or generated Flutter Scene document.
---@field package? string # Optional package used to disambiguate fscene assets.
---@field apply_stage? boolean # Applies the fscene environment, exposure, sky, and stage settings to the active renderer.
---@field lazy_subtrees? string[] # Named lazy prefab placeholders to stream when the fscene loads.
---@field stream_all_lazy_subtrees? boolean # Streams every lazy prefab placeholder in the fscene.
---@field source? string # Host-registered runtime model source for downloaded, generated, or multi-file content.
---@field subtree? string # Optional imported subtree selector.
---@field material_variant? string # KHR_materials_variants name.
---@field animation? string # Animation clip name.
---@field auto_play? boolean # Starts the selected animation automatically.
---@field animations? SceneAnimationOptions[] # Concurrent clips blended by weight.
---@field authored_animations? SceneAuthoredAnimationOptions[] # Reusable transform and morph clips defined in Lua.
---@field node_overrides? {[string]:SceneModelNodeOverrideOptions} # Initial node overrides keyed by name, hierarchy, or index path.
---@field render_layer? integer # Render and picking layer mask.
---@field raycastable? boolean # Whether picking tests this imported subtree.

---@class SceneModelVariantState
---Requested and renderer-discovered KHR_materials_variants state.
---
---@field requested string|nil # Variant requested in ECS, or nil for source defaults.
---@field selected string|nil # Variant applied by the loaded Flutter Scene model.
---@field available string[] # Variant names discovered across the model subtree.
---@field loaded boolean # Whether renderer inventory is available.
---@field error string|nil # Selection error, such as an unknown variant.

---@class SceneWidgetSurfaceOptions
---Host-registered Flutter widget capture in world space.
---
---@field slot? string # Name registered by the Flutter host.
---@field width? number # Logical width.
---@field height? number # Logical height.
---@field pixel_ratio? number # Texture pixels per logical pixel.
---@field world_height? number # Surface height in world units.
---@field update? "every_frame"|"interval"|"manual" # Widget texture capture policy.
---@field interval_seconds? number # Capture interval for interval mode.
---@field input? "automatic"|"manual" # Pointer forwarding mode.
---@field occlusion_hiding? boolean # Hides hosted semantics while occluded.
---@field visible? boolean # Visibility.

---@class SceneSplatOptions
---Gaussian-splat asset and live rendering controls.
---
---@field asset? string # Registered .ply or .splat asset path.
---@field opacity? number # Opacity 0..1.
---@field splat_scale? number # Footprint scale multiplier.
---@field tint? Vec4 # Linear RGBA tint.
---@field sh_degree? integer # Spherical-harmonic degree.
---@field antialiased? boolean # Small-footprint opacity compensation.
---@field crop? SceneInstanceOptions # Optional unit-cube crop transform.
---@field crop_mode? "include"|"exclude" # Whether crop keeps or rejects contained splats.
---@field visible? boolean # Visibility.

---@class SceneLineSegment
---Two endpoints in line-batch local space.
---
---@field start? Vec3 # Start endpoint.
---@field end? Vec3 # End endpoint.
---@field start_normal? Vec3 # Optional source-surface normal at the start.
---@field end_normal? Vec3 # Optional source-surface normal at the end.

---@class SceneLineSegmentsOptions
---GPU-expanded camera-facing line segment batch.
---
---@field segments? SceneLineSegment[] # Disconnected endpoint pairs.
---@field width? number # World-space ribbon width.
---@field normal_offset? number # Optional surface offset for derived edges.
---@field visible? boolean # Visibility.

---@class ScenePolylineOptions
---Native continuous camera-facing Flutter Scene polyline.
---
---@field points? Vec3[] # At least two local-space control points.
---@field width? number # Default positive line width.
---@field width_mode? "screen_pixels"|"world_units" # Whether width remains fixed on screen or in the world.
---@field cap? "butt"|"round" # Polyline endpoint shape.
---@field dash_length? number # Optional positive dash length in scene units.
---@field gap_length? number # Optional positive gap length in scene units.
---@field dash_cap? "butt"|"round" # Cap used on individual dashes.
---@field vertex_widths? number[] # Optional taper width for every point.
---@field vertex_colors? Vec4[] # Optional linear RGBA color for every point.
---@field draw_start? number # Visible arc-length start fraction from zero to one.
---@field draw_end? number # Visible arc-length end fraction from zero to one.
---@field visible? boolean # Visibility.

---@class ScenePolylineUpdate
---Mutable retained-polyline values.
---
---@field points? Vec3[] # Replacement points.
---@field vertex_widths? number[] # Replacement taper widths.
---@field vertex_colors? Vec4[] # Replacement point colors.
---@field draw_start? number # Start fraction.
---@field draw_end? number # End fraction.
---@field visible? boolean # Visibility.

---@class SceneCullingPlane
---Additional world-space view culling half-space.
---
---@field normal? Vec3 # Half-space normal.
---@field constant? number # Plane constant in normal dot point + constant.

---@class SceneCameraOptions
---Portable perspective or orthographic camera lens.
---
---@field active? boolean # Makes this the first active camera in stable entity order.
---@field projection? "perspective"|"orthographic" # Lens projection mode.
---@field fov? number # Perspective vertical field of view in radians.
---@field orthographic_height? number # Orthographic vertical world-space span.
---@field near? number # Positive near clipping distance.
---@field far? number # Far clipping distance greater than near.

---@class ScenePhysicalCameraOptions
---Photographic exposure settings.
---
---@field aperture? number # Positive aperture in f-stops.
---@field shutter_speed? number # Positive shutter duration in seconds.
---@field iso? number # Positive sensor ISO.

---@class SceneRendererOptions
---Root renderer quality and resolution policy.
---
---@field anti_aliasing? "none"|"msaa"|"fxaa"|"smaa"|"taa"|"auto" # Root antialiasing mode; auto resolves against GPU support.
---@field render_scale? number # Positive display-relative screen rendering scale.
---@field filter_quality? "none"|"low"|"medium"|"high" # Screen-view composition sampling quality.

---@class SceneRenderViewOptions
---Screen viewport or named offscreen render target.
---
---@field target? string # Named offscreen texture; omit for screen.
---@field target_width? integer # Offscreen physical width.
---@field target_height? integer # Offscreen physical height.
---@field target_filter? "linear"|"nearest" # Sampling filter used by materials displaying the target.
---@field target_wrap? "clamp_to_edge"|"repeat"|"mirror" # UV addressing used by materials displaying the target.
---@field update? "every_frame"|"interval"|"manual" # Offscreen refresh policy.
---@field interval_seconds? number # Interval refresh period.
---@field viewport_x? number # Screen x.
---@field viewport_y? number # Screen y.
---@field viewport_width? number # Normalized screen width.
---@field viewport_height? number # Normalized screen height.
---@field layer_mask? integer # Visible render-layer bit mask.
---@field order? integer # View order.
---@field anti_aliasing? "inherit"|"none"|"msaa"|"fxaa"|"smaa"|"taa"|"auto" # Per-view antialiasing override.
---@field render_scale? number # Screen rendering resolution multiplier.
---@field filter_quality? "inherit"|"none"|"low"|"medium"|"high" # Screen composition sampling quality.
---@field culling_planes? SceneCullingPlane[] # Additional portal/horizon culling planes.

---@class RenderGraphCaptureOptions
---Limits for a one-frame Flutter Scene graph capture.
---
---@field view_index? integer # Zero-based screen render-view index.
---@field capture_images? boolean # Whether GPU texture copies should be captured.
---@field thumbnail_max_dimension? integer # Longest thumbnail edge; zero disables thumbnails.
---@field full_resolution? boolean # Also retain full-resolution GPU snapshots.
---@field only_keys? string[] # Optional resource-key image filter.
---@field timeout_seconds? number # Failure timeout when no matching frame renders.

---@class RenderGraphCapturedPass
---One measured render-graph pass.
---
---@field name? string # Pass name.
---@field index? integer # Graph index.
---@field cpu_microseconds? integer # CPU execution duration.
---@field reads? string[] # Read keys.
---@field writes? string[] # Written keys.

---@class RenderGraphCapturedResource
---Portable metadata for one captured resource write.
---
---@field key? string # Resource key.
---@field pass_index? integer # Writer pass.
---@field debug_name? string # Debug name.
---@field width? integer # Pixel width.
---@field height? integer # Pixel height.
---@field format? string # Pixel format.
---@field sample_count? integer # MSAA samples.
---@field storage_mode? string # GPU storage mode.
---@field is_texture? boolean # Texture flag.
---@field byte_length? integer # Packed-data bytes.
---@field shader_readable? boolean # Readable flag.
---@field snapshot_failed? boolean # Copy failure.
---@field has_snapshot? boolean # Full copy exists.
---@field has_thumbnail? boolean # Thumbnail exists.

---@class RenderGraphCapture
---Portable product of one captured render frame.
---
---@field pixel_width? integer # View width.
---@field pixel_height? integer # View height.
---@field total_cpu_microseconds? integer # Sum of measured pass CPU durations.
---@field passes? RenderGraphCapturedPass[] # Executed passes.
---@field resources? RenderGraphCapturedResource[] # Observed resource writes.

---@class RenderGraphCaptureState
---Current render diagnostics state.
---
---@field available? boolean # Backend exists.
---@field capturing? boolean # Capture pending.
---@field revision? integer # Result revision.
---@field has_capture? boolean # Result exists.
---@field error? string # Last failure message.

---@class SceneTextureSamplingOptions
---Sampling policy for a cooked static texture asset.
---
---@field mipmaps? boolean # Sample the cooked mip chain.
---@field min_filter? "nearest"|"linear" # Minification filter.
---@field mag_filter? "nearest"|"linear" # Magnification filter.
---@field mip_filter? "nearest"|"linear" # Mip-level filter.
---@field max_anisotropy? integer # Maximum anisotropy; one disables it.
---@field address_mode? "repeat"|"clamp_to_edge"|"mirror_repeat" # UV addressing outside zero to one.

---@class SceneTextureAtlasOptions
---One tile in a uniform padded texture atlas.
---
---@field columns? integer # Atlas columns.
---@field rows? integer # Atlas rows.
---@field tile_size? integer # Content edge length in texels.
---@field index? integer # Zero-based row-major tile index.
---@field padding? integer # Gutter texels around every tile.

---@class SceneTextureOptions
---One texture source plus a glTF-style UV transform.
---
---@field asset? string # Texture asset path.
---@field render_target? string # Named Scene render target sampled live.
---@field live_source? string # Host-registered camera, video, widget, or native texture source.
---@field sampling? SceneTextureSamplingOptions # Static asset sampling and mip policy.
---@field atlas? SceneTextureAtlasOptions # Optional uniform atlas tile selection.
---@field tex_coord? 0|1 # UV channel index.
---@field offset? Vec2 # UV offset.
---@field scale? Vec2 # UV scale.
---@field rotation? number # UV rotation in radians.

---@class SceneMaterialTextures
---Named Flutter Scene material texture slots.
---
---@field base_color? SceneTextureOptions # Albedo or unlit/sprite color.
---@field metallic_roughness? SceneTextureOptions # Blue metallic and green roughness channels.
---@field normal? SceneTextureOptions # Tangent-space normal map.
---@field emissive? SceneTextureOptions # Emissive color.
---@field occlusion? SceneTextureOptions # Ambient occlusion.
---@field lightmap? SceneTextureOptions # Baked lighting.
---@field specular? SceneTextureOptions # Specular strength.
---@field specular_color? SceneTextureOptions # Specular color.
---@field clearcoat? SceneTextureOptions # Clearcoat weight.
---@field clearcoat_roughness? SceneTextureOptions # Clearcoat roughness.
---@field clearcoat_normal? SceneTextureOptions # Clearcoat normal.
---@field sheen_color? SceneTextureOptions # Sheen color.
---@field sheen_roughness? SceneTextureOptions # Sheen roughness.
---@field transmission? SceneTextureOptions # Specular transmission.
---@field diffuse_transmission? SceneTextureOptions # Diffuse transmission.
---@field diffuse_transmission_color? SceneTextureOptions # Diffuse transmission color.
---@field thickness? SceneTextureOptions # Volume thickness.
---@field iridescence? SceneTextureOptions # Iridescence weight.
---@field iridescence_thickness? SceneTextureOptions # Iridescent film thickness.
---@field anisotropy? SceneTextureOptions # Anisotropy strength and direction.

---@class SceneMaterialOptions
---Portable unlit, PBR, sprite, shadow-catcher, or custom material.
---
---@field kind? "unlit"|"pbr"|"physically_based"|"sprite"|"shadow_catcher"|"shader"|"fmat" # Shading model.
---@field color? string # Hex base color such as #44ccff or #ff44ccff.
---@field metallic? number # Metallic response from 0 to 1.
---@field roughness? number # Surface roughness from 0 to 1.
---@field emissive? number # Emission strength.
---@field emissive_color? string # Linearized emissive color multiplied by strength.
---@field opacity? number # Surface opacity.
---@field alpha_mode? "opaque"|"mask"|"blend" # Alpha rendering mode.
---@field alpha_cutoff? number # Mask cutoff.
---@field vertex_color_weight? number # Vertex-color influence.
---@field normal_scale? number # Normal-map strength.
---@field occlusion_strength? number # Occlusion-map strength.
---@field specular? number # Dielectric specular strength.
---@field specular_color? string # Dielectric specular tint.
---@field ior? number # Index of refraction.
---@field clearcoat? number # Clearcoat layer weight.
---@field clearcoat_roughness? number # Clearcoat roughness.
---@field clearcoat_normal_scale? Vec2 # Clearcoat tangent-space normal XY strength.
---@field sheen_color? string # Sheen color.
---@field sheen_roughness? number # Sheen roughness.
---@field transmission? number # Specular transmission.
---@field diffuse_transmission? number # Diffuse transmission.
---@field diffuse_transmission_color? string # Diffuse transmission tint.
---@field thickness? number # Volume thickness.
---@field attenuation_distance? number # Volume attenuation distance.
---@field attenuation_color? string # Volume attenuation color.
---@field dispersion? number # Chromatic dispersion strength.
---@field iridescence? number # Iridescence strength.
---@field iridescence_ior? number # Iridescent film IOR.
---@field iridescence_thickness_minimum? number # Minimum film thickness.
---@field iridescence_thickness_maximum? number # Maximum film thickness.
---@field anisotropy? number # Anisotropic response.
---@field anisotropy_rotation? number # Anisotropy direction in radians.
---@field lightmap_intensity? number # Baked-light texture multiplier.
---@field lightmap_rgbm? boolean # Decode the lightmap as RGBM-encoded HDR.
---@field sprite_blend_mode? "alpha"|"additive" # Sprite compositing mode.
---@field soft_depth_fade? number # Soft-particle intersection fade.
---@field camera_near_fade? number # Near-camera sprite fade.
---@field shadow_catcher_mode? "live"|"baked" # Shadow catcher evaluation mode.
---@field shadow_intensity? number # Caught shadow strength.
---@field ao_strength? number # Caught ambient occlusion strength.
---@field shadow_softness? number # Baked shadow blur.
---@field shadow_fade_start? number # Radial fade start.
---@field shadow_fade_end? number # Radial fade end.
---@field textures? SceneMaterialTextures # Built-in PBR slots or reflected FMAT sampler names.
---@field parameters? {[string]:FmatParameterValue} # Reflected FMAT float, int, vector, color, and matrix values.
---@field asset? string # Shader bundle name or FMAT asset path.
---@field shader_entry? string # Fragment entry for a shader-bundle material.
---@field radiance_cube_shader_entry? string # Fragment variant used with cubemap environments.
---@field vertex_shader_entry? string # Vertex entry for custom deformation and instance attributes.
---@field skinned_vertex_shader_entry? string # Optional custom vertex entry for skinned meshes.
---@field depth_vertex_shader_entry? string # Optional custom vertex entry for depth and shadow passes.
---@field shader_package? string # Optional package containing the shader bundle.
---@field use_environment? boolean # Bind standard image-based-lighting textures.
---@field is_opaque? boolean # Select opaque or translucent render scheduling.
---@field double_sided? boolean # Disable back-face culling for opaque built-in materials.
---@field depth_bias? number # World-space camera-facing offset for coplanar detail.
---@field culling_mode? "none"|"front_face"|"back_face" # Face rejection for custom shader materials.
---@field winding_order? "clockwise"|"counter_clockwise" # Front-face winding for custom shader materials.
---@field scene_inputs? ShaderMaterialSceneInput[] # Depth or accumulated scene-color inputs.
---@field uniform_blocks? {[string]:number[]} # Fragment std140 uniform blocks packed from floats.
---@field instance_attributes? SceneShaderInstanceAttributeOptions[] # Typed values read as instance_<name> by the custom vertex shader.

---@class SceneShaderInstanceAttributeOptions
---One custom field in a GPU instance record.
---
---@field name string # Input suffix; the shader receives instance_<name>.
---@field type "float"|"vec2"|"vec3"|"vec4" # Scalar or vector storage type.

---@class SceneLightOptions
---Portable light definition realized by Flutter Scene.
---
---@field kind? "directional"|"point"|"spot"|"area" # Light shape.
---@field color? integer # ARGB light color.
---@field intensity? number # Light intensity.
---@field range? number # Maximum influence distance.
---@field inner_angle? number # Spot inner angle in radians.
---@field outer_angle? number # Spot outer angle in radians.
---@field direction? Vec3 # Local directional or spot-light aim vector.
---@field falloff_exponent? number # Point and spot distance falloff exponent.
---@field width? number # Area-light width.
---@field height? number # Area-light height.
---@field priority? integer # Directional-light shadow scheduling priority.
---@field channel_mask? integer # Eight-bit mask selecting illuminated meshes.
---@field cast_shadows? boolean # Enable directional or spot shadow maps.
---@field shadow_caster_channel_mask? integer # Directional-light mask selecting shadow casters.
---@field cache_static_shadows? boolean # Cache the static portion of directional shadows.
---@field shadow_fade_range? number # Directional-shadow fade distance.
---@field shadow_softness? number # Directional or spot shadow softness.
---@field shadow_cascade_count? integer # Directional cascade count from one through four.
---@field shadow_max_distance? number # Maximum directional-shadow distance.
---@field shadow_cascade_split_lambda? number # Directional cascade split distribution.
---@field first_cascade_far_bound? number # Optional explicit first-cascade far distance.
---@field cascade_overlap? number # Directional cascade blend overlap.
---@field shadow_map_resolution? integer # Directional or spot shadow-map edge resolution.
---@field shadow_near? number # Spot shadow-camera near plane.
---@field shadow_depth_bias? number # Directional or spot shadow depth bias.
---@field shadow_normal_bias? number # Directional or spot shadow normal bias.
---@field shadow_ambient_strength? number # Ambient contribution inside directional shadows.
---@field shadow_filter? "rotated_poisson"|"fixed_pcf"|"pcss"|"bilinear_pcf" # Directional shadow filtering algorithm.
---@field shadow_caster_faces? "front"|"back"|"both" # Directional or spot faces rendered into shadows.
---@field contact_shadows? boolean # Enable directional screen-space contact shadows.
---@field contact_shadow_distance? number # Directional contact-shadow ray distance.
---@field angular_radius? number # Directional source angular radius in radians.

---@class SceneTrailOptions
---World-space ribbon trail rendered behind a moving entity.
---
---@field width? number # Ribbon width in world units.
---@field lifetime? number # Seconds before recorded points expire.
---@field min_vertex_distance? number # Distance traveled before anchoring another point.
---@field max_points? integer # Maximum recorded points, from 2 to 4096.
---@field emitting? boolean # Whether new trail points are recorded.

---@class Vec4
---Four-dimensional vector, commonly linear RGBA color.
---
---@field x? number # X or red component.
---@field y? number # Y or green component.
---@field z? number # Z or blue component.
---@field w? number # W or alpha component.

---@class SceneInstanceOptions
---One transform and color in an instanced mesh batch.
---
---@field position? Vec3 # Local translation.
---@field rotation? Vec3 # Euler rotation in radians.
---@field scale? Vec3 # Local scale.
---@field color? Vec4 # Linear RGBA multiplier.
---@field attributes? {[string]:number|number[]} # Custom scalar/vector values declared by the material.

---@class SceneInstancedMeshOptions
---One primitive and material rendered many times in one draw item.
---
---@field primitive? "box"|"sphere"|"icosphere"|"plane"|"cylinder"|"capsule"|"torus"|"disc"|"ring"|"wedge" # Shared geometry primitive.
---@field width? number # Prototype width.
---@field height? number # Prototype height.
---@field depth? number # Prototype depth.
---@field instances? SceneInstanceOptions[] # Transforms and color multipliers.
---@field cull_instances? boolean # Enables per-instance frustum culling.
---@field sort_transparent_instances? boolean # Sorts translucent instances back to front.
---@field visible? boolean # Batch visibility.
---@field cast_shadows? boolean # Whether instances cast shadows.
---@field receive_shadows? boolean # Whether instances receive shadows.
---@field render_layer? integer # Render layer mask.

---@class SceneLodLevelOptions
---One geometry variant and its minimum projected size.
---
---@field primitive? "box"|"sphere"|"icosphere"|"plane"|"cylinder"|"capsule"|"torus"|"disc"|"ring"|"wedge" # Geometry used at this detail level.
---@field screen_size? number # Minimum fraction of viewport height; levels must strictly descend.

---@class SceneLodOptions
---Screen-size level-of-detail geometry and selection policy.
---
---@field levels? SceneLodLevelOptions[] # Highest detail first with descending thresholds.
---@field width? number # Shared prototype width.
---@field height? number # Shared prototype height.
---@field depth? number # Shared prototype depth.
---@field lod_bias? number # Projected-size multiplier; larger retains detail farther away.
---@field hysteresis? number # Boundary dead-band preventing level oscillation.
---@field blend_range? number # Dithered cross-fade band half-width; zero switches immediately.
---@field visible? boolean # LOD node visibility.

---@class SceneBillboardInstanceOptions
---One sprite, impostor, spark, or speed-line instance.
---
---@field center? Vec3 # Local-space center; position is accepted as an alias.
---@field width? number # Quad width in world units.
---@field height? number # Quad height in world units.
---@field rotation? number # In-plane rotation in radians.
---@field color? Vec4 # Linear RGBA multiplier.
---@field frame? number # Flipbook cell; fractional values blend when enabled.
---@field velocity? Vec3 # Velocity used by stretched facing.

---@class SceneBillboardBatchOptions
---One-draw camera-facing quad batch.
---
---@field instances? SceneBillboardInstanceOptions[] # Live billboard records.
---@field max_instances? integer # Fixed backing-buffer capacity.
---@field facing? "spherical"|"axis_locked"|"velocity_stretched" # How quads orient to the view.
---@field world_up? Vec3 # Locked/up reference axis.
---@field flipbook_columns? integer # Texture atlas columns.
---@field flipbook_rows? integer # Texture atlas rows.
---@field flipbook_blend? boolean # Cross-fades adjacent fractional frames.
---@field velocity_stretch? number # Extra length per unit speed.
---@field visible? boolean # Batch visibility.

---@class Vec2
---Two-dimensional vector used by extrusion profiles.
---
---@field x? number # X component.
---@field y? number # Y component.

---@class ScenePathOptions
---A reusable Flutter Scene curve definition.
---
---@field kind? "polyline"|"catmull_rom"|"bezier" # Curve interpolation. Bezier needs 3n+1 points.
---@field points? Vec3[] # Path vertices or cubic Bezier control points.

---@class ScenePathState
---Metadata for one named reusable path.
---
---@field name? string # Stable path name.
---@field kind? "polyline"|"catmull_rom"|"bezier" # Curve interpolation.
---@field point_count? integer # Source or control-point count.
---@field length? number # Baked approximate arc length in world units.

---@class ScenePathFrame
---Rotation-minimizing coordinate frame along a path.
---
---@field position? Vec3 # Path position.
---@field tangent? Vec3 # Forward unit axis.
---@field normal? Vec3 # Stable normal unit axis.
---@field binormal? Vec3 # Third unit axis.

---@class SceneSweptGeometryOptions
---A ribbon, tube, or arbitrary profile swept along a curve.
---
---@field kind? "ribbon"|"tube"|"extrude" # Generated geometry family.
---@field path_kind? "polyline"|"catmull_rom"|"bezier" # Curve interpolation. Bezier needs 3n+1 points.
---@field points? Vec3[] # Path or control points.
---@field width? number # Ribbon width.
---@field radius? number # Tube radius.
---@field profile? Vec2[] # Closed extrusion profile of at least three points.
---@field stations? integer # Cross-sections sampled along the curve.
---@field radial_segments? integer # Tube circumference segments.
---@field caps? boolean # Closes tube or extrusion ends.
---@field alignment? "ground"|"path" # Ribbon orientation across the path.
---@field up? Vec3 # Ground ribbon reference up direction.
---@field visible? boolean # Geometry visibility.

---@class SceneParticleKeyframe
---Scalar curve key at normalized particle age.
---
---@field time? number # Normalized time from zero through one.
---@field value? number # Value at this key.

---@class SceneParticleFloat
---Constant, random range, curve, or random curve-envelope distribution.
---
---@field kind? "constant"|"uniform"|"curve"|"uniform_curve" # Distribution mode.
---@field value? number # Constant value.
---@field min? number # Uniform lower bound.
---@field max? number # Uniform upper bound.
---@field keys? SceneParticleKeyframe[] # Curve keys.
---@field scale? number # Curve result multiplier.
---@field min_keys? SceneParticleKeyframe[] # Random envelope lower curve.
---@field max_keys? SceneParticleKeyframe[] # Random envelope upper curve.

---@class SceneParticleBurst
---Scheduled one-shot or repeating particle burst.
---
---@field time? number # First burst time in seconds.
---@field count? integer # Particles emitted per occurrence.
---@field interval? number # Repeat interval; zero means one shot.
---@field cycles? integer # Optional repeat count; omit for endless repeats.

---@class SceneParticleColorStop
---Color gradient stop at normalized particle age.
---
---@field time? number # Normalized time from zero through one.
---@field color? string # Hexadecimal color at this stop.

---@class SceneParticleOptions
---Deterministic Flutter Scene particle simulation.
---
---@field max_particles? integer # Fixed simulation and storage capacity.
---@field rate? number # Steady particles spawned per second.
---@field lifetime? number # Legacy constant lifetime in seconds.
---@field lifetime_distribution? SceneParticleFloat # Per-particle lifetime distribution.
---@field start_speed? SceneParticleFloat # Initial emission speed distribution.
---@field size? number # Legacy constant starting scale.
---@field start_size? SceneParticleFloat # Initial size distribution.
---@field start_rotation? SceneParticleFloat # Initial rotation in radians.
---@field start_angular_velocity? SceneParticleFloat # Initial angular velocity distribution.
---@field color? string # Initial hexadecimal color.
---@field shape? "point"|"sphere"|"box"|"cone" # Emitter shape.
---@field shape_direction? Vec3 # Point or box emission direction.
---@field shape_radius? number # Sphere radius or cone base radius.
---@field shape_angle? number # Cone half-angle in radians.
---@field shape_half_extents? Vec3 # Box emitter half extents.
---@field shape_surface_only? boolean # Spawn sphere particles on its shell.
---@field shape_hemisphere? boolean # Restrict sphere emission to the positive-Y hemisphere.
---@field gravity? Vec3 # Constant simulation gravity.
---@field looping? boolean # Whether emission repeats after duration.
---@field duration? number # Non-looping emission duration in seconds.
---@field fixed_step? number # Deterministic simulation timestep.
---@field max_frame_time? number # Maximum frame delta admitted to simulation.
---@field seed? integer # Optional deterministic random seed.
---@field prewarm? number # Seconds simulated before first display.
---@field bursts? SceneParticleBurst[] # One-shot or repeating scheduled bursts.
---@field modules? string[] # Compatibility flags: gravity, turbulence, rotation, and drag.
---@field acceleration? Vec3 # Additional constant acceleration module.
---@field drag_coefficient? number # Linear velocity drag per second.
---@field size_over_life? SceneParticleFloat # Size multiplier sampled over normalized life.
---@field color_over_life? SceneParticleColorStop[] # Linear color gradient over normalized life.
---@field flipbook_frames? integer # Number of animation cells in a texture atlas.
---@field flipbook_frames_per_second? number # Optional looping flipbook rate; omit for once over life.
---@field flipbook_random_start? boolean # Randomize each particle flipbook start frame.
---@field turbulence_strength? number # Curl-noise acceleration strength.
---@field turbulence_frequency? number # Curl-noise spatial frequency.
---@field turbulence_scroll? Vec3 # Curl-noise field scroll velocity.
---@field turbulence_seed? integer # Curl-noise field seed.

---@class SceneMeshParticleOptions
---Particle simulation rendered with instanced 3D geometry.
---
---@field max_particles? integer # Fixed simulation and storage capacity.
---@field rate? number # Steady particles spawned per second.
---@field lifetime? number # Legacy constant lifetime in seconds.
---@field lifetime_distribution? SceneParticleFloat # Per-particle lifetime distribution.
---@field start_speed? SceneParticleFloat # Initial emission speed distribution.
---@field size? number # Legacy constant starting scale.
---@field start_size? SceneParticleFloat # Initial size distribution.
---@field start_rotation? SceneParticleFloat # Initial rotation in radians.
---@field start_angular_velocity? SceneParticleFloat # Initial angular velocity distribution.
---@field color? string # Initial hexadecimal color.
---@field shape? "point"|"sphere"|"box"|"cone" # Emitter shape.
---@field shape_direction? Vec3 # Point or box emission direction.
---@field shape_radius? number # Sphere radius or cone base radius.
---@field shape_angle? number # Cone half-angle in radians.
---@field shape_half_extents? Vec3 # Box emitter half extents.
---@field shape_surface_only? boolean # Spawn sphere particles on its shell.
---@field shape_hemisphere? boolean # Restrict sphere emission to the positive-Y hemisphere.
---@field gravity? Vec3 # Constant simulation gravity.
---@field looping? boolean # Whether emission repeats after duration.
---@field duration? number # Non-looping emission duration in seconds.
---@field fixed_step? number # Deterministic simulation timestep.
---@field max_frame_time? number # Maximum frame delta admitted to simulation.
---@field seed? integer # Optional deterministic random seed.
---@field prewarm? number # Seconds simulated before first display.
---@field bursts? SceneParticleBurst[] # One-shot or repeating scheduled bursts.
---@field modules? string[] # Compatibility flags: gravity, turbulence, rotation, and drag.
---@field acceleration? Vec3 # Additional constant acceleration module.
---@field drag_coefficient? number # Linear velocity drag per second.
---@field size_over_life? SceneParticleFloat # Size multiplier sampled over normalized life.
---@field color_over_life? SceneParticleColorStop[] # Linear color gradient over normalized life.
---@field flipbook_frames? integer # Number of animation cells in a texture atlas.
---@field flipbook_frames_per_second? number # Optional looping flipbook rate; omit for once over life.
---@field flipbook_random_start? boolean # Randomize each particle flipbook start frame.
---@field turbulence_strength? number # Curl-noise acceleration strength.
---@field turbulence_frequency? number # Curl-noise spatial frequency.
---@field turbulence_scroll? Vec3 # Curl-noise field scroll velocity.
---@field turbulence_seed? integer # Curl-noise field seed.
---@field geometries? string[] # Primitive variants selected stably per particle.
---@field facing? "tumble"|"velocity_aligned" # Particle mesh orientation.
---@field paused? boolean # Holds simulation while keeping live particles visible.

---@class Vec3
---Three-dimensional vector accepted by engine APIs.
---
---@field x? number # X component.
---@field y? number # Y component.
---@field z? number # Z component.

---@class SceneColorGradingOptions
---Scene-wide color grading controls.
---
---@field enabled? boolean # Enabled.
---@field brightness? number # Brightness.
---@field contrast? number # Contrast.
---@field saturation? number # Saturation.
---@field temperature? number # Temperature.
---@field tint? number # Green-magenta tint.
---@field lift? Vec3 # Shadow lift.
---@field gamma? Vec3 # Midtone gamma.
---@field gain? Vec3 # Highlight gain.
---@field lut_asset? string # Adobe/IRIDAS .cube asset applied after tone mapping.
---@field lut_blend? number # Lookup-table blend strength from zero to one.

---@class SceneBloomOptions
---HDR bloom controls.
---
---@field enabled? boolean # Enabled.
---@field threshold? number # HDR threshold.
---@field intensity? number # Intensity.
---@field scatter? number # Mip scattering.

---@class SceneLensFlareOptions
---Bloom-derived lens flare controls.
---
---@field enabled? boolean # Enabled.
---@field intensity? number # Intensity.
---@field ghost_count? integer # Ghost count.
---@field ghost_spacing? number # Ghost spacing.
---@field halo_radius? number # Halo radius.
---@field halo_intensity? number # Halo strength.
---@field chromatic_aberration? number # RGB separation.

---@class SceneVignetteOptions
---Vignette controls.
---
---@field enabled? boolean # Enabled.
---@field intensity? number # Intensity.
---@field radius? number # Inner radius.
---@field smoothness? number # Edge softness.

---@class SceneEffectIntensityOptions
---Shared enabled/intensity post-effect settings.
---
---@field enabled? boolean # Enabled.
---@field intensity? number # Intensity.

---@class SceneTaaOptions
---Temporal antialiasing history and motion controls.
---
---@field jitter_sequence_length? integer # Halton sequence length.
---@field jitter_scale? number # Subpixel jitter scale.
---@field minimum_current_weight? number # Minimum current-frame contribution.
---@field variance_gamma? number # History clipping band.
---@field sharpness? number # Resolve sharpening.
---@field object_motion? boolean # Dynamic-object velocity buffer.
---@field skinned_motion? boolean # Skinned deformation velocity.

---@class SceneFogOptions
---Distance, height, sky, and sunlight fog controls.
---
---@field enabled? boolean # Enabled.
---@field mode? "linear"|"exponential"|"exponential_squared" # Density model.
---@field color? Vec3 # Linear RGB fog color.
---@field sky_color_influence? number # Sky-color blend.
---@field density? number # Fog density.
---@field start? number # Linear fog start.
---@field end? number # Linear fog end.
---@field max_opacity? number # Opacity ceiling.
---@field cutoff_distance? number # Far cutoff.
---@field height? number # Height reference.
---@field height_falloff? number # Vertical falloff.
---@field sun_in_scatter? number # Sun scattering.
---@field sun_in_scatter_exponent? number # Sun lobe exponent.

---@class SceneAmbientOcclusionOptions
---Obscurance or ground-truth ambient-occlusion controls.
---
---@field enabled? boolean # Enabled.
---@field method? "obscurance"|"ground_truth" # Estimator.
---@field radius? number # World-space radius.
---@field intensity? number # Strength.
---@field power? number # Contrast power.
---@field detail? number # Neighbour detail.
---@field bias? number # Self-occlusion bias.
---@field horizon_angle? number # Horizon rejection.
---@field direct_light_affect? number # Direct-light fraction.
---@field multi_bounce? number # Color-preserving bounce.
---@field sample_count? integer # Obscurance samples.
---@field slice_count? integer # Ground-truth slices.
---@field steps_per_slice? integer # Steps per slice.
---@field visibility_bitmask? boolean # Bitmask integration.
---@field thickness? number # Surface thickness.
---@field thickness_heuristic? number # Thickness heuristic.
---@field bent_normals? boolean # Produces bent normals.
---@field indirect_light? number # Indirect-light contribution.
---@field half_resolution? boolean # Half-resolution pass.
---@field depth_mip_chain? boolean # Depth mip acceleration.
---@field specular_mode? "none"|"simple"|"bent_cone" # Specular occlusion model.

---@class SceneSsrOptions
---Screen-space reflection tracing and diagnostics.
---
---@field enabled? boolean # Enabled.
---@field intensity? number # Strength.
---@field max_distance? number # Trace distance.
---@field thickness? number # Hit thickness.
---@field stride? number # Ray stride.
---@field max_steps? integer # Trace step limit.
---@field blur? number # Reflection blur.
---@field distance_fade_start? number # Fade start.
---@field resolution_scale? number # Trace resolution.
---@field debug_view? "composite"|"reflected_uv"|"hit_mask"|"normal"|"confidence"|"depth" # Diagnostic output.

---@class SceneGlobalIlluminationOptions
---Dynamic irradiance-grid global illumination.
---
---@field enabled? boolean # Enabled.
---@field volume_mode? "fit_scene"|"follow_camera"|"component" # Volume placement.
---@field resolution? Vec3 # Probe counts.
---@field extents? Vec3 # World size.
---@field intensity? number # Diffuse strength.
---@field hysteresis? number # History persistence.
---@field shadow_bias? number # Receiver offset.
---@field visibility? number # Visibility strength.
---@field visibility_bias? number # Visibility bias.
---@field probe_update_budget? integer # Probes updated per frame; zero means all.
---@field injection_resolution? "half"|"quarter"|"eighth"|"sixteenth" # Injection buffer scale.
---@field firefly_clamp? number # Radiance clamp.
---@field emissive_boost? number # Emissive injection multiplier.
---@field update_when_idle_only? boolean # Pauses during camera motion.
---@field bake_only? boolean # Uses baked field only.

---@class SceneGodRaysOptions
---Volumetric directional-light shaft controls.
---
---@field enabled? boolean # Enabled.
---@field intensity? number # Strength.
---@field density? number # Medium density.
---@field anisotropy? number # Scattering anisotropy.
---@field step_count? integer # Ray-march steps.
---@field max_distance? number # March distance.
---@field jitter? number # Sample jitter.
---@field color? Vec3 # Linear RGB tint.

---@class SceneDepthOfFieldOptions
---Physical camera and bokeh depth-of-field controls.
---
---@field enabled? boolean # Enabled.
---@field focus_distance? number # Focus plane distance.
---@field f_stop? number # Aperture f-stop.
---@field focal_length? number # Focal length; zero derives it.
---@field sensor_height? number # Sensor height.
---@field blur_scale? number # Blur multiplier.
---@field max_foreground_blur? number # Foreground blur cap.
---@field max_background_blur? number # Background blur cap.
---@field blade_count? integer # Aperture blades.
---@field blade_rotation? number # Aperture rotation.
---@field blade_curvature? number # Blade curvature.
---@field quality? "low"|"medium"|"high" # Sampling quality.

---@class SceneAutoExposureOptions
---Automatic exposure adaptation controls.
---
---@field enabled? boolean # Enabled.
---@field strength? number # Adaptation strength.
---@field compensation? number # Exposure compensation.
---@field min_ev? number # Minimum EV.
---@field max_ev? number # Maximum EV.
---@field speed_up? number # Brightening speed.
---@field speed_down? number # Darkening speed.

---@class SceneSkyOptions
---Procedural visible sky, image-based lighting bake, and synchronized sun.
---
---@field kind? "none"|"gradient"|"physical" # Sky model.
---@field zenith_color? string # Gradient zenith color.
---@field horizon_color? string # Gradient horizon color.
---@field ground_color? string # Below-horizon color.
---@field sun_direction? Vec3 # World direction toward the sun.
---@field sun_color? string # Gradient sky HDR sun color.
---@field sun_sharpness? number # Gradient sun-disk sharpness.
---@field sun_angular_radius? number # Physical sun angular radius.
---@field rayleigh_coefficient? number # Molecular scattering strength.
---@field rayleigh_color? string # Molecular scattering tint.
---@field mie_coefficient? number # Aerosol scattering strength.
---@field mie_eccentricity? number # Aerosol forward scattering.
---@field mie_color? string # Aerosol scattering tint.
---@field turbidity? number # Atmospheric haze density.
---@field energy? number # Physical sky energy.
---@field visible? boolean # Draws the sky background.
---@field light_environment? boolean # Bakes the sky into PBR lighting.
---@field refresh? "manual"|"interval"|"every_frame" # Lighting rebake policy.
---@field refresh_interval? number # Interval seconds.
---@field face_resolution? integer # Lighting cube-face resolution.
---@field equirect_width? integer # Lighting bake width.
---@field sun_light? boolean # Creates a synchronized directional sun.
---@field sun_casts_shadows? boolean # Enables sun cascaded shadows.
---@field sun_intensity_scale? number # Sun intensity multiplier.
---@field sun_priority? integer # Primary directional-light priority.
---@field shadow_softness? number # Sun penumbra size.
---@field shadow_max_distance? number # Sun shadow distance.
---@field shadow_cascade_count? integer # Sun shadow cascade count.
---@field shadow_map_resolution? integer # Per-cascade resolution.
---@field contact_shadows? boolean # Enables sun contact shadows.
---@field contact_shadow_distance? number # Contact-shadow march distance.

---@class SceneEnvironmentOptions
---Lighting, sky, and post-processing environment settings.
---
---@field environment_asset? string # HDR environment asset.
---@field sky_asset? string # Sky asset.
---@field environment_asset_kind? "auto"|"equirectangular"|"ktx2" # Loader selection; auto detects KTX2 by extension.
---@field environment_max_width? integer # HDR/EXR working-width cap before GPU prefiltering.
---@field environment_diffuse_sh_asset? string # Optional KTX2 diffuse spherical-harmonics sidecar.
---@field environment_show_skybox? boolean # Shows the loaded environment behind geometry.
---@field environment_sky_blur? number # Visible environment roughness from zero to one.
---@field environment_rotation_y? number # World-space environment yaw in radians.
---@field fog? boolean # Enables fog.
---@field ambient_occlusion? boolean # Enables ambient occlusion.
---@field global_illumination? boolean # Enables global illumination.
---@field screen_space_reflections? boolean # Enables screen-space reflections.
---@field god_rays? boolean # Enables volumetric light shafts.
---@field depth_of_field? boolean # Enables depth of field.
---@field auto_exposure? boolean # Enables automatic exposure.
---@field temporal_anti_aliasing? boolean # Enables temporal antialiasing.
---@field exposure? number # Scene exposure.
---@field environment_intensity? number # Image-based lighting intensity.
---@field bloom? boolean # Enables bloom.
---@field bloom_intensity? number # Bloom strength.
---@field lens_flare? boolean # Enables lens flare.
---@field vignette? boolean # Enables vignette.
---@field chromatic_aberration? boolean # Enables chromatic aberration.
---@field film_grain? boolean # Enables film grain.
---@field tone_mapping? "pbr_neutral"|"aces"|"reinhard"|"linear"|"agx" # HDR tone-mapping operator.
---@field agx_white? number # AgX white.
---@field agx_contrast? number # AgX contrast.
---@field color_grading? boolean|SceneColorGradingOptions # Color-grading toggle or detailed settings.
---@field bloom_settings? SceneBloomOptions # Detailed bloom settings.
---@field lens_flare_settings? SceneLensFlareOptions # Detailed lens-flare settings.
---@field vignette_settings? SceneVignetteOptions # Detailed vignette settings.
---@field chromatic_aberration_settings? SceneEffectIntensityOptions # Chromatic-aberration settings.
---@field film_grain_settings? SceneEffectIntensityOptions # Film-grain settings.
---@field taa_settings? SceneTaaOptions # Temporal antialiasing tuning.
---@field highlight_thickness? number # Selection-outline width in screen pixels.
---@field fog_settings? SceneFogOptions # Detailed fog controls.
---@field ambient_occlusion_settings? SceneAmbientOcclusionOptions # Detailed AO controls.
---@field screen_space_reflections_settings? SceneSsrOptions # Detailed SSR controls.
---@field global_illumination_settings? SceneGlobalIlluminationOptions # Detailed GI controls.
---@field god_rays_settings? SceneGodRaysOptions # Detailed volumetric shaft controls.
---@field depth_of_field_settings? SceneDepthOfFieldOptions # Detailed depth-of-field controls.
---@field auto_exposure_settings? SceneAutoExposureOptions # Detailed automatic-exposure controls.
---@field sky_settings? SceneSkyOptions # Procedural sky, IBL bake, and synchronized sun.

---@class EnvironmentAssetOptions
---Identity and decode settings for an environment asset.
---
---@field kind? "auto"|"equirectangular"|"ktx2" # Source format selection.
---@field max_width? integer # HDR/EXR working-width cap.
---@field diffuse_sh_asset? string # Optional KTX2 diffuse SH sidecar asset.

---@class GpuResourceGroupStatus
---Aggregate loading state for a named ownership scope.
---
---@field total? integer # Tracked loads.
---@field completed? integer # Settled loads, including failures.
---@field progress? number # Completion fraction from zero to one.
---@field is_ready? boolean # Whether every current load has settled.
---@field has_failures? boolean # Whether any tracked load failed.
---@field failures? string[] # Failure messages in completion order.

---@class PostEffectOptions
---A shader-bundle full-screen post effect.
---
---@field id? string # Stable identifier.
---@field bundle? string # Shader bundle name.
---@field entry? string # Fragment entry name.
---@field package? string # Optional package name.
---@field insertion? PostEffectInsertion # Color-chain insertion point.
---@field enabled? boolean # Initial enabled state.
---@field use_frame_info? boolean # Bind the PostFrameInfo block.
---@field uniforms? {[string]:number[]} # Std140 blocks packed from floats.

---@class CustomRenderPassOptions
---A shader pass inserted at a stable pipeline stage.
---
---@field id? string # Stable identifier.
---@field bundle? string # Shader bundle name.
---@field entry? string # Fragment entry name.
---@field package? string # Optional package name.
---@field stage? CustomRenderStage # Pipeline anchor.
---@field inputs? CustomRenderInput[] # Requested geometry buffers.
---@field enabled? boolean # Initial enabled state.
---@field use_frame_info? boolean # Bind the PostFrameInfo block.
---@field uniforms? {[string]:number[]} # Std140 blocks packed from floats.
---@field mask_layer? integer # Optional object-mask layer bits.
---@field mask_sampler? string # Object-mask sampler name.
---@field mask_color? number[] # Linear RGBA mask color.

---@class RenderEffectsState
---Custom effect registry state.
---
---@field post_effects? string[] # Resident post-effect identifiers.
---@field custom_passes? string[] # Resident pass identifiers.
---@field loading? string[] # Identifiers loading shaders.
---@field errors? {[string]:string} # Last load failure per identifier.

---@class GpuMemoryCategory
---One category of resident shared GPU resources.
---
---@field name? string # Category name.
---@field bytes? integer|nil # Known resident bytes, or nil when unavailable.
---@field count? integer # Resource count.

---@class GpuMemoryReport
---Snapshot of Flutter Scene shared-cache residency.
---
---@field total_bytes? integer # Total bytes across measurable categories.
---@field categories? GpuMemoryCategory[] # Stable memory categories.

---@class SceneEnvironmentVolumeOptions
---Blended local environment volume.
---
---@field settings? SceneEnvironmentOptions # Environment active inside the volume.
---@field shape? "box"|"sphere" # Volume shape.
---@field extents? Vec3 # Box half-extents.
---@field radius? number # Sphere radius.
---@field blend_distance? number # Boundary blend distance.
---@field priority? number # Overlap priority.
---@field weight? number # Blend weight.

---@class SceneReflectionProbeOptions
---Local cubemap reflection capture settings.
---
---@field extents? Vec3 # Probe half-extents.
---@field blend_distance? number # Boundary blend distance.
---@field priority? number # Overlap priority.
---@field weight? number # Reflection weight.
---@field face_resolution? integer # Cubemap face resolution.
---@field capture_on_activate? boolean # Captures when first activated.

---@class ScenePlanarReflectorOptions
---Planar mirror or water reflection settings.
---
---@field resolution_scale? number # Reflection render scale.
---@field layer_mask? integer # Visible render layers.
---@field reflection_group_id? integer # Reflection grouping identifier.
---@field clip_bias? number # Reflection-plane clipping bias.
---@field local_normal? Vec3 # Local reflection-plane normal.

---@class SceneIrradianceVolumeOptions
---Dynamic diffuse-light grid settings.
---
---@field extents? Vec3 # Volume half-extents.
---@field resolution? Vec3 # Probe-grid resolution.
---@field priority? number # Overlap priority.
---@field intensity? number # Optional indirect-light intensity.
---@field hysteresis? number # Optional temporal retention.
---@field visibility? number # Optional visibility strength.
---@field bake_source? string # Host irradiance-bake registry name used to seed the volume.

---@class SceneDiffuseShSummary
---Diffuse spherical-harmonic quality diagnostics.
---
---@field mean? Vec3 # Mean linear radiance.
---@field minimum? Vec3 # Minimum sampled RGB.
---@field maximum? Vec3 # Maximum sampled RGB.
---@field negative_fraction? number # Fraction of samples with a negative channel.
---@field constant_deviation? number # Normalized deviation from a constant field.

---@class PhysicsBodyOptions
---Rigid-body configuration consumed by Physics.body.
---
---@field kind? "fixed"|"kinematic"|"dynamic" # How the body moves. Dynamic requires a solver backend.
---@field mass? number # Additional mass.
---@field velocity? Vec3 # Initial linear velocity.
---@field angular_velocity? Vec3 # Initial angular velocity.
---@field linear_damping? number # Linear damping coefficient.
---@field angular_damping? number # Angular damping coefficient.
---@field gravity_scale? number # Multiplier applied to world gravity.
---@field ccd? boolean # Enables continuous collision detection.
---@field linear_axis_factor? Vec3 # Per-axis linear motion factors from 0 to 1.
---@field angular_axis_factor? Vec3 # Per-axis angular motion factors from 0 to 1.

---@class PhysicsColliderOptions
---Collider shape, material, trigger, and filter values.
---
---@field shape? "box"|"sphere"|"capsule"|"cylinder" # Legacy inline primitive collision shape.
---@field geometry? PhysicsShapeOptions # Primitive, mesh, height-field, or compound geometry.
---@field half_extents? Vec3 # Box half-size on each axis.
---@field radius? number # Sphere, capsule, or cylinder radius.
---@field half_height? number # Capsule or cylinder half-height.
---@field offset? Vec3 # Local offset.
---@field rotation? Vec3 # Local Euler rotation in radians.
---@field trigger? boolean # Reports overlaps without solid contact.
---@field friction? number # Surface friction.
---@field restitution? number # Surface bounciness.
---@field density? number # Mass per unit volume.
---@field friction_combine? PhysicsCombineRule # Rule for combining friction at a contact.
---@field restitution_combine? PhysicsCombineRule # Rule for combining restitution at a contact.
---@field layer? integer # Collision membership bit mask.
---@field mask? integer # Layers this collider interacts with.

---@class PhysicsQueryOptions
---Shared filtering options for spatial queries.
---
---@field max_distance? number # Maximum ray distance.
---@field layer_mask? integer # Collider layers included by the query.
---@field include_triggers? boolean # Whether trigger volumes can be returned.

---@class PhysicsRayHit
---Entity-resolved scene-query result.
---
---@field entity? integer # Hit entity identifier.
---@field point? Vec3 # World hit point.
---@field normal? Vec3 # World surface normal.
---@field distance? number # Distance from query origin.

---@class PhysicsShapeOptions
---Any Flutter Scene physics shape accepted by casts and colliders.
---
---@field shape? "box"|"sphere"|"capsule"|"cylinder"|"convex_hull"|"triangle_mesh"|"height_field"|"compound" # Shape kind.
---@field half_extents? Vec3 # Box half-size.
---@field radius? number # Round shape radius.
---@field half_height? number # Capsule or cylinder half-height.
---@field points? Vec3[]|number[] # Convex-hull points as vectors or packed xyz values.
---@field vertices? Vec3[]|number[] # Triangle-mesh vertices as vectors or packed xyz values.
---@field indices? integer[] # Triangle vertex indices in groups of three.
---@field width? integer # Height-field sample columns.
---@field depth? integer # Height-field sample rows.
---@field heights? number[] # Row-major height-field samples.
---@field scale? Vec3 # Height-field local XYZ sample scale.
---@field children? PhysicsCompoundChildOptions[] # Nested shapes forming a compound collider.

---@class PhysicsCompoundChildOptions
---One locally transformed child of a compound shape.
---
---@field geometry? PhysicsShapeOptions # Child collision geometry.
---@field offset? Vec3 # Position relative to the compound origin.
---@field rotation? Vec3 # Euler rotation relative to the compound origin.

---@class PhysicsJointOptions
---Constraint between an entity body and another body or the world.
---
---@field kind? "fixed"|"spherical"|"revolute"|"prismatic"|"generic" # Constraint type.
---@field connected_entity? integer # Other body entity; omit to anchor to the world.
---@field local_anchor? Vec3 # Anchor in the owning body.
---@field connected_anchor? Vec3 # Anchor in the connected body.
---@field axis? Vec3 # Hinge or slider axis.
---@field local_basis? Vec3 # Owning-body generic-joint basis as Euler radians.
---@field connected_basis? Vec3 # Connected-body generic-joint basis as Euler radians.
---@field axes? PhysicsJointAxes # Per-axis generic-joint constraints.
---@field lower_limit? number # Optional lower motion limit.
---@field upper_limit? number # Optional upper motion limit.
---@field motor_velocity? number # Optional motor target velocity.
---@field motor_max_force? number # Optional motor force cap.
---@field collisions_enabled? boolean # Allows joined bodies to collide.

---@class PhysicsJointAxes
---Six optional generic-joint degree-of-freedom configs.
---
---@field linear_x? PhysicsJointAxisOptions # Local linear X axis.
---@field linear_y? PhysicsJointAxisOptions # Local linear Y axis.
---@field linear_z? PhysicsJointAxisOptions # Local linear Z axis.
---@field angular_x? PhysicsJointAxisOptions # Local angular X axis.
---@field angular_y? PhysicsJointAxisOptions # Local angular Y axis.
---@field angular_z? PhysicsJointAxisOptions # Local angular Z axis.

---@class PhysicsJointAxisOptions
---Motion allowance and optional motor for one joint axis.
---
---@field motion? "locked"|"free"|"limited" # Axis motion mode.
---@field lower? number # Lower limit for limited motion.
---@field upper? number # Upper limit for limited motion.
---@field motor? PhysicsJointMotorOptions # Optional position/velocity motor.

---@class PhysicsJointMotorOptions
---Generic-joint motor targets and strength model.
---
---@field target_position? number # Target axis position.
---@field target_velocity? number # Target axis velocity.
---@field stiffness? number # Position spring strength.
---@field damping? number # Velocity damping.
---@field max_force? number # Maximum motor force or acceleration.
---@field model? "acceleration"|"force" # How motor strength is interpreted.

---@class PhysicsCharacterOptions
---Kinematic character move-and-slide configuration.
---
---@field up? Vec3 # Character up direction.
---@field offset? number # Clearance retained around obstacles.
---@field slide? boolean # Slides along blocked surfaces.
---@field max_slope_climb_angle? number # Steepest climbable slope in radians.
---@field min_slope_slide_angle? number # Slope angle that begins sliding.
---@field snap_to_ground? number|boolean # Ground snap distance, or false to disable.
---@field autostep? boolean # Enables automatic step climbing.
---@field autostep_max_height? number # Maximum automatic step height.
---@field autostep_min_width? number # Minimum landing width.
---@field autostep_dynamic? boolean # Allows stepping on dynamic bodies.
---@field mass? number # Mass used when pushing dynamic bodies.

---@class PhysicsCharacterState
---Result of the most recent character movement.
---
---@field grounded? boolean # Whether the character is supported.
---@field sliding_down_slope? boolean # Whether slope rules forced a slide.

---@class PhysicsContactEvent
---A collision or trigger transition resolved to ECS entities.
---
---@field sequence? integer # Monotonic event sequence.
---@field phase? "began"|"ended"|"triggerEntered"|"triggerExited" # Contact transition.
---@field entity_a? integer # First entity.
---@field entity_b? integer # Second entity.
---@field contacts? PhysicsContactPoint[] # Contact manifold points for a began event.

---@class PhysicsContactPoint
---One point in a collision contact manifold.
---
---@field position? Vec3 # World position.
---@field normal? Vec3 # World normal.
---@field impulse? number # Resolved impulse.
---@field separation? number # Signed shape separation.

---@class CameraControllerOptions
---Portable orbit, follow, or fly camera configuration.
---
---@field kind? "orbit"|"follow"|"fly" # Controller behavior.
---@field target_entity? integer # Entity followed by follow/orbit modes.
---@field target? Vec3 # Fallback world-space target.
---@field distance? number # Orbit/follow distance.
---@field yaw? number # Initial azimuth in radians.
---@field pitch? number # Initial elevation in radians.
---@field min_distance? number # Closest dolly distance.
---@field max_distance? number # Farthest dolly distance.
---@field min_pitch? number # Minimum elevation.
---@field max_pitch? number # Maximum elevation.
---@field look_height? number # Vertical follow-target offset.
---@field move_speed? number # Fly speed in world units per second.
---@field boost_multiplier? number # Fly boost speed multiplier.
---@field smoothing? number # Look/position settling time in seconds.
---@field movement_smoothing? number # Fly velocity settling time.
---@field move_vertical? boolean # Allows vertical and pitched fly movement.
---@field enabled? boolean # Whether the controller updates.

---@class CameraActionMapOptions
---Named actions translated into camera-controller intent.
---
---@field move_left? string # Move-left action.
---@field move_right? string # Move-right action.
---@field move_down? string # Move-down action.
---@field move_up? string # Move-up action.
---@field move_forward? string # Move-forward action.
---@field move_back? string # Move-back action.
---@field look_horizontal? string # Signed horizontal-look action.
---@field look_vertical? string # Signed vertical-look action.
---@field pan_horizontal? string # Signed horizontal-pan action.
---@field pan_vertical? string # Signed vertical-pan action.
---@field dolly_in? string # Digital dolly-in action.
---@field dolly_out? string # Digital dolly-out action.
---@field dolly? string # Signed analog dolly action.
---@field boost? string # Fly-camera boost action.
---@field look_speed? number # Analog look radians per second.
---@field pan_speed? number # Analog target-pan units per second.
---@field dolly_speed? number # Proportional dolly units per second.
---@field enabled? boolean # Whether action input is consumed.

---@class ScenePickOptions
---Filtering options for render-geometry raycasts.
---
---@field max_distance? number # Maximum world-space ray distance.
---@field layer_mask? integer # Renderable node layers included.
---@field include_invisible? boolean # Tests invisible render nodes.

---@class ScenePickHit
---Triangle-level hit against realized Flutter Scene geometry.
---
---@field entity? integer # Resolved ECS entity.
---@field point? Vec3 # World hit position.
---@field normal? Vec3 # World geometric normal.
---@field distance? number # Distance along the ray.
---@field uv? Vec2 # Interpolated texture coordinate when present.
---@field barycentrics? Vec3 # Triangle barycentric weights.
---@field triangle_index? integer # Triangle index in the primitive.
---@field primitive_index? integer # Mesh primitive index.

---@class ScenePointerOptions
---Occlusion and interaction filtering for a scene pointer.
---
---@field max_distance? number # Pointer reach in world units.
---@field layer_mask? integer # Layers that can occlude the pointer.
---@field interaction_mask? integer # Widget-surface layers the pointer may drive.

---@class ScenePointerEvent
---Sequenced hover and interaction transition from one pointer.
---
---@field sequence? integer # Monotonic event sequence.
---@field pointer? integer # Application pointer identifier.
---@field phase? "hoverEntered"|"hoverExited"|"moved"|"pressed"|"released"|"cancelled"|"scrolled" # Lifecycle phase.
---@field hit? ScenePickHit # Current render hit when present.
---@field scroll? Vec2 # Scroll delta for scrolled events.

---@class AudioSourceOptions
---Flutter Scene compatible clip and spatialization settings.
---
---@field asset? string # Flutter audio asset key.
---@field playback? "stopped"|"playing"|"paused" # Initial transport state.
---@field autoplay? boolean # Starts after the source loads and mounts.
---@field looping? boolean # Repeats playback.
---@field volume? number # Linear source gain.
---@field pitch? number # Playback-rate multiplier.
---@field positional? boolean # Enables world-space spatialization.
---@field bus? string # Named output mix bus.
---@field min_distance? number # Distance where attenuation begins.
---@field max_distance? number # Maximum attenuation distance.
---@field rolloff? "none"|"inverse"|"linear"|"exponential" # Distance attenuation curve.
---@field rolloff_factor? number # Attenuation curve steepness.
---@field doppler_factor? number # Doppler strength; zero disables it.

---@class HotReloadResult
---Completed application hot-reload transaction.
---
---@field revision integer # Monotonic reload revision.
---@field targets string[] # Dependency-ordered target identifiers.
---@field microseconds integer # Total coordinator execution time.

---@type table
World = World or {}

---@nodiscard
---Returns entities containing every requested component.
---@param ... string # Required component names.
---@return integer[] # Matching entity identifiers.
function World.query(...) end

---@nodiscard
---Returns entities matching a declarative ECS query filter.
---@param filter QueryFilter # Component query rules.
---@return integer[] # Matching entity identifiers.
function World.query_filtered(filter) end

---@nodiscard
---Fetches named component values for entities matching a query.
---@param filter QueryFilter # Query with fetch names.
---@return QueryRow[] # Live entity and component-value rows.
function World.query_rows(filter) end

---@nodiscard
---Filters a supplied entity list without scanning the world.
---@param entities integer[] # Entity identifiers.
---@param filter QueryFilter # Component query rules.
---@return integer[] # Matching live identifiers in supplied order.
function World.query_many(entities, filter) end

---@nodiscard
---Fetches query rows for a supplied entity list without a world scan.
---@param entities integer[] # Entity identifiers.
---@param filter QueryFilter # Query with fetch names.
---@return QueryRow[] # Matching packed rows in supplied order.
function World.query_rows_many(entities, filter) end

---@nodiscard
---Returns the unique entity matching a declarative query.
---@param filter QueryFilter # Component query rules.
---@return integer # The unique matching entity; zero or many matches fail.
function World.query_single(filter) end

---@nodiscard
---Returns zero or one matching entity while rejecting ambiguity.
---@param filter QueryFilter # Component query rules.
---@return integer|nil # Nil for no match or the unique entity.
function World.query_single_or_nil(filter) end

---@nodiscard
---Returns the unique packed component row matching a query.
---@param filter QueryFilter # Query with fetch names.
---@return QueryRow # The unique row; zero or many matches fail.
function World.query_row_single(filter) end

---@nodiscard
---Returns zero or one packed row while rejecting ambiguity.
---@param filter QueryFilter # Query with fetch names.
---@return QueryRow|nil # Nil for no match or the unique row.
function World.query_row_single_or_nil(filter) end

---@nodiscard
---Returns every unique unordered entity pair matching a query.
---@param filter QueryFilter # Component query rules.
---@param max_pairs? integer|nil # Optional upper bound that rejects an oversized result.
---@return QueryEntityPair[] # Pairs with no self-pairs or reversed duplicates.
function World.query_pairs(filter, max_pairs) end

---@nodiscard
---Returns every unique unordered packed-row pair matching a query.
---@param filter QueryFilter # Query with fetch names.
---@param max_pairs? integer|nil # Optional upper bound that rejects an oversized result.
---@return QueryRowPair[] # Packed row pairs without self-pairs or duplicates.
function World.query_row_pairs(filter, max_pairs) end

---@nodiscard
---Queries component lifecycle changes and advances a reusable cursor.
---@param filter QueryFilter # Component and change rules.
---@param cursor? QueryCursor|nil # Previous cursor.
---@return QueryChangeResult # Matching entities and the next cursor.
function World.query_changes(filter, cursor) end

---@nodiscard
---Reports prepared archetype-query cache usage for this Lua VM.
---@return QueryCacheDiagnostics # Plan count and aggregate archetype cache statistics.
function World.query_cache() end

---@nodiscard
---Tests whether an entity identifier currently refers to a live entity.
---@param entity integer # Entity identifier.
---@return boolean # True while the entity is alive.
function World.exists(entity) end

---@nodiscard
---Returns every Lua-visible component attached to an entity.
---@param entity integer # Entity identifier.
---@return string[] # Sorted reflected-native and script component names.
function World.components(entity) end

---@nodiscard
---Captures all Lua-visible component data attached to an entity.
---@param entity integer # Entity identifier.
---@return table<string|any>|nil # A component-name keyed snapshot, or nil when dead.
function World.inspect(entity) end

---@nodiscard
---Returns stable native and Lua ECS layouts with live entity counts.
---@return WorldArchetypeInfo[] # Every archetype encountered by this world.
function World.archetypes() end

---@nodiscard
---Validates packed ECS storage and returns its current shape.
---@return WorldStorageDiagnostics # Validated world storage diagnostics.
function World.diagnostics() end

---@nodiscard
---Returns an entity current dense archetype row.
---@param entity integer # Entity identifier.
---@return WorldEntityLocation|nil # Current location, or nil when the entity is not live.
function World.location(entity) end

---@nodiscard
---Returns a component table for an entity.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@return table|nil # Live component data, or nil.
function World.get(entity, component) end

---@nodiscard
---Tests whether an entity contains a component.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@return boolean # True when the component exists.
function World.has(entity, component) end

---@type table
Scene = Scene or {}

---Creates or updates an entity mesh.
---@param entity integer # Entity identifier.
---@param options SceneMeshOptions # Mesh definition.
function Scene.mesh(entity, options) end

---Creates or rebuilds an arbitrary vertex-array mesh.
---@param entity integer # Entity identifier.
---@param options SceneProceduralMeshOptions # Vertex and topology data.
function Scene.procedural_mesh(entity, options) end

---Removes an arbitrary procedural mesh.
---@param entity integer # Entity identifier.
function Scene.remove_procedural_mesh(entity) end

---Configures culling, light channels, and shadow policy.
---@param entity integer # Visual entity identifier.
---@param options SceneRenderPolicyOptions # Renderer scheduling policy.
function Scene.render_policy(entity, options) end

---Creates or updates an entity material.
---@param entity integer # Entity identifier.
---@param options SceneMaterialOptions # Material definition.
function Scene.material(entity, options) end

---Creates or updates an entity light.
---@param entity integer # Entity identifier.
---@param options SceneLightOptions # Light definition.
function Scene.light(entity, options) end

---Removes an entity mesh.
---@param entity integer # Entity identifier.
function Scene.remove_mesh(entity) end

---Removes an entity light.
---@param entity integer # Entity identifier.
function Scene.remove_light(entity) end

---Adds projected 3D accessibility metadata.
---@param entity integer # Entity identifier.
---@param options SceneSemanticsOptions # Labels, bounds, and supported actions.
function Scene.semantics(entity, options) end

---Removes projected accessibility metadata.
---@param entity integer # Entity identifier.
function Scene.remove_semantics(entity) end

---Creates or updates an entity camera.
---@param entity integer # Entity identifier.
---@param options SceneCameraOptions # Camera lens definition.
function Scene.camera(entity, options) end

---@nodiscard
---Computes physical pinhole-camera exposure from photographic settings.
---@param options ScenePhysicalCameraOptions # Exposure settings.
function Scene.physical_camera_exposure(options) end

---@nodiscard
---Raycasts against realized render geometry rather than colliders.
---@param origin Vec3 # World-space ray origin.
---@param direction Vec3 # Ray direction.
---@param options? ScenePickOptions # Render query filters.
function Scene.pick(origin, direction, options) end

---Loads an animated 3D model on an entity.
---@param entity integer # Entity identifier.
---@param options SceneModelOptions # Model asset and animation settings.
function Scene.model(entity, options) end

---@nodiscard
---Creates or updates a model animation clip.
---@param entity integer # Model entity identifier.
---@param name string # Imported or authored animation name.
---@param options SceneAnimationControlOptions # Playback, blending, and seek controls.
function Scene.animation(entity, name, options) end

---Defines or hot-reloads a script-authored model clip.
---@param entity integer # Model entity identifier.
---@param options SceneAuthoredAnimationOptions # Named transform or morph timelines.
function Scene.define_animation(entity, options) end

---Removes a script-authored animation definition.
---@param entity integer # Model entity identifier.
---@param name string # Authored animation name.
function Scene.remove_defined_animation(entity, name) end

---Stops and removes a model animation playback request.
---@param entity integer # Model entity identifier.
---@param name string # Imported or authored animation name.
function Scene.remove_animation(entity, name) end

---@nodiscard
---Returns the requested playback state for a model clip.
---@param entity integer # Model entity identifier.
---@param name string # Imported animation name.
function Scene.animation_state(entity, name) end

---Overrides a named node inside a loaded model.
---@param entity integer # Model entity identifier.
---@param selector string # Node name, name path, index path, or dot for the root.
---@param options SceneModelNodeOverrideOptions # Partial local transform, visibility, and morph state.
function Scene.model_node(entity, selector, options) end

---Restores a model node to its pre-override state.
---@param entity integer # Model entity identifier.
---@param selector string # Node selector.
function Scene.remove_model_node_override(entity, selector) end

---@nodiscard
---Lists the latest realized imported-node inventory.
---@param entity integer # Model entity identifier.
function Scene.model_nodes(entity) end

---@nodiscard
---Finds one realized imported node.
---@param entity integer # Model entity identifier.
---@param selector string # Path or node name.
function Scene.model_node_state(entity, selector) end

---@nodiscard
---Selects a named material variant on a loaded model.
---@param entity integer # Model entity identifier.
---@param name string # KHR_materials_variants name.
function Scene.material_variant(entity, name) end

---@nodiscard
---Restores the source materials on a loaded model.
---@param entity integer # Model entity identifier.
function Scene.reset_material_variant(entity) end

---@nodiscard
---Returns the realized material-variant inventory.
---@param entity integer # Model entity identifier.
function Scene.material_variant_state(entity) end

---Places a host-registered Flutter widget in 3D.
---@param entity integer # Entity identifier.
---@param options SceneWidgetSurfaceOptions # Host slot and capture settings.
function Scene.widget_surface(entity, options) end

---Removes a world-space widget surface.
---@param entity integer # Entity identifier.
function Scene.remove_widget_surface(entity) end

---Places a registered Gaussian-splat scene asset.
---@param entity integer # Entity identifier.
---@param options SceneSplatOptions # Splat controls.
function Scene.splat(entity, options) end

---Removes a Gaussian-splat component.
---@param entity integer # Entity identifier.
function Scene.remove_splat(entity) end

---Creates a GPU-expanded line-segment batch.
---@param entity integer # Entity identifier.
---@param options SceneLineSegmentsOptions # Line settings.
function Scene.line_segments(entity, options) end

---Replaces a retained line batch.
---@param entity integer # Entity identifier.
---@param segments SceneLineSegment[] # New segments.
function Scene.update_line_segments(entity, segments) end

---Creates a native continuous camera-facing polyline.
---@param entity integer # Entity identifier.
---@param options ScenePolylineOptions # Polyline settings.
function Scene.polyline(entity, options) end

---Updates retained polyline points or draw range.
---@param entity integer # Entity identifier.
---@param options ScenePolylineUpdate # Mutable values.
function Scene.update_polyline(entity, options) end

---Sets a selection-outline color on an entity.
---@param entity integer # Entity identifier.
---@param color Vec4 # Linear RGBA outline color.
function Scene.highlight(entity, color) end

---Removes an entity selection outline.
---@param entity integer # Entity identifier.
function Scene.remove_highlight(entity) end

---Configures an ECS camera as a render view.
---@param entity integer # Camera entity identifier.
---@param options SceneRenderViewOptions # View settings.
function Scene.render_view(entity, options) end

---Configures root Flutter Scene rendering policy.
---@param entity integer # Settings entity identifier.
---@param options SceneRendererOptions # Renderer settings.
function Scene.renderer(entity, options) end

---Removes root rendering policy from an entity.
---@param entity integer # Settings entity identifier.
function Scene.remove_renderer(entity) end

---Requests the next frame for a manual render target.
---@param entity integer # Camera entity identifier.
function Scene.request_render_target(entity) end

---Creates or updates a Flutter Scene particle emitter.
---@param entity integer # Entity identifier.
---@param options table # Emitter and module settings.
function Scene.particles(entity, options) end

---Creates particles rendered as instanced 3D meshes.
---@param entity integer # Entity identifier.
---@param options SceneMeshParticleOptions # Simulation and mesh settings.
function Scene.mesh_particles(entity, options) end

---Pauses or resumes a retained mesh-particle simulation.
---@param entity integer # Entity identifier.
---@param paused boolean # Whether simulation is held.
function Scene.mesh_particles_paused(entity, paused) end

---Adds or updates a world-space ribbon trail.
---@param entity integer # Entity identifier.
---@param options SceneTrailOptions # Trail settings.
function Scene.trail(entity, options) end

---Starts or stops recording new trail points.
---@param entity integer # Entity identifier.
---@param emitting boolean # Whether to record points.
function Scene.trail_emitting(entity, emitting) end

---Immediately clears an entity trail history.
---@param entity integer # Entity identifier.
function Scene.clear_trail(entity) end

---Creates or replaces a GPU-instanced primitive batch.
---@param entity integer # Entity identifier.
---@param options SceneInstancedMeshOptions # Batch and instance settings.
function Scene.instances(entity, options) end

---Replaces transforms and colors in an existing instance batch.
---@param entity integer # Entity identifier.
---@param instances SceneInstanceOptions[] # New instance records.
function Scene.update_instances(entity, instances) end

---Configures scene lighting and post-processing.
---@param entity integer # Entity identifier.
---@param options SceneEnvironmentOptions # Environment effect settings.
function Scene.environment(entity, options) end

---Clears temporal automatic-exposure adaptation.
---@param entity integer # Environment entity identifier.
function Scene.reset_auto_exposure(entity) end

---Requests a procedural-sky lighting rebake.
---@param entity integer # Environment entity identifier.
function Scene.invalidate_sky(entity) end

---Creates screen-size-selected geometry levels.
---@param entity integer # Entity identifier.
---@param options SceneLodOptions # LOD levels and policy.
function Scene.lod(entity, options) end

---Updates mutable LOD selection settings.
---@param entity integer # Entity identifier.
---@param lod_bias number # Projected-size multiplier.
---@param blend_range number # Cross-fade band half-width.
function Scene.lod_settings(entity, lod_bias, blend_range) end

---Creates a camera-facing billboard/flipbook batch.
---@param entity integer # Entity identifier.
---@param options SceneBillboardBatchOptions # Batch and sprite settings.
function Scene.billboards(entity, options) end

---Replaces live instances in a billboard batch.
---@param entity integer # Entity identifier.
---@param instances SceneBillboardInstanceOptions[] # New sprite records.
function Scene.update_billboards(entity, instances) end

---Sweeps a ribbon, tube, or profile along a 3D path.
---@param entity integer # Entity identifier.
---@param options SceneSweptGeometryOptions # Path and topology settings.
function Scene.swept(entity, options) end

---Re-sweeps retained geometry along replacement points.
---@param entity integer # Entity identifier.
---@param points Vec3[] # Replacement path/control points.
function Scene.update_swept_path(entity, points) end

---@nodiscard
---Defines or hot-reloads a named reusable 3D path.
---@param name string # Stable path name.
---@param options ScenePathOptions # Curve and control points.
---@return ScenePathState # Path summary.
function Scene.define_path(name, options) end

---@nodiscard
---Removes a named reusable path.
---@param name string # Path name.
---@return boolean # Whether a path was removed.
function Scene.remove_path(name) end

---@nodiscard
---Lists defined reusable path names.
---@return string[] # Sorted path names.
function Scene.paths() end

---@nodiscard
---Inspects a named reusable path.
---@param name string # Path name.
---@return ScenePathState # Path summary.
function Scene.path_state(name) end

---@nodiscard
---Evaluates a position on a named path.
---@param name string # Path name.
---@param value number # Normalized parameter or distance.
---@param by_distance? boolean # Treat value as world distance.
---@return Vec3 # World-space path position.
function Scene.path_position(name, value, by_distance) end

---@nodiscard
---Evaluates an oriented frame on a named path.
---@param name string # Path name.
---@param value number # Normalized parameter or distance.
---@param by_distance? boolean # Treat value as world distance.
---@return ScenePathFrame # Position and rotation-minimizing axes.
function Scene.path_frame(name, value, by_distance) end

---@nodiscard
---Samples points from a named path.
---@param name string # Path name.
---@param count integer # Number of samples, at least two.
---@param evenly_spaced? boolean # Use equal arc-length spacing.
---@return Vec3[] # Sampled world-space positions.
function Scene.sample_path(name, count, evenly_spaced) end

---Adds a blended local lighting environment.
---@param entity integer # Entity identifier.
---@param options SceneEnvironmentVolumeOptions # Volume and environment settings.
function Scene.environment_volume(entity, options) end

---Adds a local cubemap reflection probe.
---@param entity integer # Entity identifier.
---@param options SceneReflectionProbeOptions # Probe settings.
function Scene.reflection_probe(entity, options) end

---Requests a new reflection capture on the next render.
---@param entity integer # Probe entity identifier.
function Scene.request_reflection_capture(entity) end

---Adds a planar mirror or water reflection surface.
---@param entity integer # Entity identifier.
---@param options ScenePlanarReflectorOptions # Reflector settings.
function Scene.planar_reflector(entity, options) end

---Adds a dynamic diffuse-light irradiance volume.
---@param entity integer # Entity identifier.
---@param options SceneIrradianceVolumeOptions # Volume settings.
function Scene.irradiance_volume(entity, options) end

---Invalidates cached irradiance data for an entity.
---@param entity integer # Volume entity identifier.
function Scene.invalidate_irradiance(entity) end

---@nodiscard
---Evaluates Flutter Scene diffuse spherical harmonics for a normal.
---@param coefficients Vec3[] # Exactly nine RGB coefficients.
---@param direction Vec3 # Surface normal direction.
---@return Vec3 # Linear reflected RGB radiance.
function Scene.evaluate_diffuse_sh(coefficients, direction) end

---@nodiscard
---Checks a Flutter Scene diffuse SH field for range and ringing.
---@param coefficients Vec3[] # Exactly nine RGB coefficients.
---@param direction_count? integer # Sphere samples.
---@return SceneDiffuseShSummary # Diagnostic summary.
function Scene.describe_diffuse_sh(coefficients, direction_count) end

---@type table
Node = Node or {}

---@nodiscard
---Finds an entity by path.
---@param path string # Scene-tree path.
function Node.get(path) end

---@nodiscard
---Tests whether a path exists.
---@param path string # Scene-tree path.
function Node.has(path) end

---@nodiscard
---Returns an entity scene path.
---@param entity integer # Entity identifier.
function Node.path(entity) end

---Queues an entity for destruction.
---@param entity integer # Entity identifier.
function Node.queue_free(entity) end

---Queues an entity and all descendants for destruction.
---@param entity integer # Root entity identifier.
function Node.queue_free_recursive(entity) end

---Queues a hierarchy reparent or detaches with nil.
---@param entity integer # Child entity identifier.
---@param parent integer|nil # New parent, or nil to detach.
function Node.set_parent(entity, parent) end

---@nodiscard
---Returns the current parent entity.
---@param entity integer # Child entity identifier.
function Node.parent(entity) end

---@nodiscard
---Returns direct children in stable entity order.
---@param entity integer # Parent entity identifier.
function Node.children(entity) end

---Adds an entity to a group.
---@param entity integer # Entity identifier.
---@param group string # Group name.
function Node.add_to_group(entity, group) end

---Removes an entity from a group.
---@param entity integer # Entity identifier.
---@param group string # Group name.
function Node.remove_from_group(entity, group) end

---@nodiscard
---Tests entity group membership.
---@param entity integer # Entity identifier.
---@param group string # Group name.
function Node.is_in_group(entity, group) end

---Removes a dynamic component.
---@param entity integer # Entity identifier.
---@param component string # Component name.
function Node.remove_component(entity, component) end

---@nodiscard
---Tests component membership.
---@param entity integer # Entity identifier.
---@param component string # Component name.
function Node.has_component(entity, component) end

---@nodiscard
---Returns component data.
---@param entity integer # Entity identifier.
---@param component string # Component name.
function Node.get_component(entity, component) end

---@nodiscard
---Immediately adds or replaces a reflected ECS component.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@param data? table|nil # Component fields.
---@return integer # Target entity identifier.
function Node.add_component(entity, component, data) end

---@nodiscard
---Reads a component field.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@param key string # Field name.
function Node.get_value(entity, component, key) end

---Writes a component field.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@param key string # Field name.
---@param value any # New value.
function Node.set_value(entity, component, key, value) end

---@type table
SceneTree = SceneTree or {}

---@nodiscard
---Returns entities in a group.
---@param group string # Group name.
function SceneTree.get_nodes_in_group(group) end

---@nodiscard
---Returns entities with a component.
---@param component string # Component name.
function SceneTree.get_nodes_with_component(component) end

---@nodiscard
---Returns registered scene node count.
function SceneTree.node_count() end

---@type table
RenderDiagnostics = RenderDiagnostics or {}

---@async
---@nodiscard
---Captures the next rendered frame and returns portable metadata.
---@param options? RenderGraphCaptureOptions # Capture limits and target view.
---@return RenderGraphCapture # Pass timings, dependencies, and resource metadata.
function RenderDiagnostics.capture(options) end

---@nodiscard
---Returns the most recent completed capture.
---@return RenderGraphCapture|nil # Latest capture, or nil.
function RenderDiagnostics.latest() end

---@nodiscard
---Returns capture progress, revision, and last error.
---@return RenderGraphCaptureState # Current diagnostics state.
function RenderDiagnostics.state() end

---@type table
RenderEffects = RenderEffects or {}

---@async
---@nodiscard
---Creates or replaces a full-screen post effect.
---@param options PostEffectOptions # Effect definition.
function RenderEffects.post_effect(options) end

---@async
---@nodiscard
---Creates or replaces a custom pipeline pass.
---@param options CustomRenderPassOptions # Pass definition.
function RenderEffects.custom_pass(options) end

---@nodiscard
---Removes a post effect.
---@param id string # Effect identifier.
function RenderEffects.remove_post_effect(id) end

---@nodiscard
---Removes a custom pass.
---@param id string # Pass identifier.
function RenderEffects.remove_custom_pass(id) end

---Enables or disables an effect or pass.
---@param id string # Effect or pass identifier.
---@param enabled boolean # New enabled state.
function RenderEffects.set_enabled(id, enabled) end

---@nodiscard
---Returns registered, loading, and failed effects.
function RenderEffects.state() end

---Removes every custom effect and pass.
function RenderEffects.clear() end

---@type table
GpuResources = GpuResources or {}

---@nodiscard
---Creates or reuses a named ownership scope.
---@param name string # Stable scope name.
function GpuResources.group(name) end

---@async
---@nodiscard
---Loads an asset and assigns its cache claim to a scope.
---@param group string # Existing scope name.
---@param kind GpuAssetKind # Asset loader kind.
---@param asset string # Flutter asset path.
function GpuResources.preload(group, kind, asset) end

---@async
---@nodiscard
---Waits for every load currently tracked by a scope.
---@param group string # Existing scope name.
function GpuResources.wait(group) end

---@nodiscard
---Returns loading progress and failures for a scope.
---@param group string # Existing scope name.
function GpuResources.status(group) end

---@async
---@nodiscard
---Returns every cache claim owned by a scope.
---@param group string # Scope name.
function GpuResources.release(group) end

---@nodiscard
---Returns a snapshot of shared GPU cache residency.
function GpuResources.memory_report() end

---@async
---@nodiscard
---Releases all scopes and force-clears shared scene caches.
function GpuResources.clear_caches() end

---@type table
Physics = Physics or {}

---Creates or replaces an entity rigid body.
---@param entity integer # Entity identifier.
---@param options PhysicsBodyOptions # Body configuration.
function Physics.body(entity, options) end

---Creates or replaces an entity collider.
---@param entity integer # Entity identifier.
---@param options PhysicsColliderOptions # Shape, material, and filter configuration.
function Physics.collider(entity, options) end

---Removes physics components from an entity.
---@param entity integer # Entity identifier.
function Physics.remove(entity) end

---@nodiscard
---Returns the closest collider along a ray.
---@param origin Vec3 # World-space ray origin.
---@param direction Vec3 # Ray direction.
---@param options? PhysicsQueryOptions # Query filters.
---@return PhysicsRayHit|nil # Closest hit, or nil.
function Physics.raycast(origin, direction, options) end

---@nodiscard
---Returns entities overlapping a sphere.
---@param center Vec3 # World-space sphere center.
---@param radius number # Sphere radius.
---@param options? PhysicsQueryOptions # Query filters.
---@return integer[] # Unique overlapping entity identifiers.
function Physics.overlap_sphere(center, radius, options) end

---@nodiscard
---Returns entities overlapping an oriented box.
---@param center Vec3 # World-space box center.
---@param half_extents Vec3 # Box half-size.
---@param options? PhysicsQueryOptions # Query filters.
function Physics.overlap_box(center, half_extents, options) end

---@nodiscard
---Sweeps a collision shape and returns its closest hit.
---@param shape PhysicsShapeOptions # Shape to sweep.
---@param origin Vec3 # Starting world position.
---@param direction Vec3 # Sweep direction.
---@param distance number # Maximum sweep distance.
---@param options? PhysicsQueryOptions # Query filters.
function Physics.shape_cast(shape, origin, direction, distance, options) end

---Creates or replaces a constraint on an entity body.
---@param entity integer # Owning body entity.
---@param options PhysicsJointOptions # Joint definition.
function Physics.joint(entity, options) end

---Creates or replaces a kinematic move-and-slide controller.
---@param entity integer # Character entity.
---@param options PhysicsCharacterOptions # Controller settings.
function Physics.character(entity, options) end

---Queues desired movement for the next fixed physics step.
---@param entity integer # Character entity.
---@param translation Vec3 # Desired translation.
function Physics.move_character(entity, translation) end

---@nodiscard
---Returns the latest character grounding result.
---@param entity integer # Character entity.
function Physics.character_state(entity) end

---@nodiscard
---Returns collision events not yet read by this Lua VM.
function Physics.contact_events() end

---Sets a registered body linear velocity.
---@param entity integer # Entity identifier.
---@param velocity Vec3 # World-space velocity.
function Physics.set_velocity(entity, velocity) end

---Applies an instantaneous impulse to a body.
---@param entity integer # Entity identifier.
---@param impulse Vec3 # World-space impulse.
function Physics.apply_impulse(entity, impulse) end

---Applies a continuous force to a body.
---@param entity integer # Entity identifier.
---@param force Vec3 # World-space force.
function Physics.apply_force(entity, force) end

---@type table
Camera = Camera or {}

---Creates or replaces a camera controller.
---@param entity integer # Camera entity.
---@param options CameraControllerOptions # Controller settings.
function Camera.controller(entity, options) end

---Maps named gameplay actions into camera intent.
---@param entity integer # Camera entity.
---@param options CameraActionMapOptions # Action names and response speeds.
function Camera.action_map(entity, options) end

---Adds yaw and pitch intent in radians.
---@param entity integer # Camera entity.
---@param yaw number # Yaw delta.
---@param pitch number # Pitch delta.
function Camera.look(entity, yaw, pitch) end

---Adds local fly-camera movement intent.
---@param entity integer # Camera entity.
---@param motion Vec3 # Right, up, and forward intent.
---@param boost? boolean # Uses boost speed.
function Camera.move(entity, motion, boost) end

---Adds proportional orbit/follow dolly intent.
---@param entity integer # Camera entity.
---@param amount number # Positive moves closer.
function Camera.dolly(entity, amount) end

---Adds normalized orbit-target pan intent.
---@param entity integer # Camera entity.
---@param x number # Horizontal fraction.
---@param y number # Vertical fraction.
function Camera.pan(entity, x, y) end

---Changes a controller target point or followed entity.
---@param entity integer # Camera entity.
---@param target Vec3|integer # World point or entity identifier.
function Camera.target(entity, target) end

---@type table
Pointer = Pointer or {}

---@nodiscard
---Moves a pointer along a world-space ray.
---@param pointer integer # Application pointer identifier.
---@param origin Vec3 # World-space origin.
---@param direction Vec3 # Ray direction.
---@param options? ScenePointerOptions # Picking and interaction filters.
function Pointer.point(pointer, origin, direction, options) end

---Begins capture on the currently hovered widget surface.
---@param pointer integer # Pointer identifier.
function Pointer.press(pointer) end

---Releases the current pointer capture.
---@param pointer integer # Pointer identifier.
function Pointer.release(pointer) end

---Cancels a pointer interaction.
---@param pointer integer # Pointer identifier.
function Pointer.cancel(pointer) end

---Scrolls the currently hovered widget surface.
---@param pointer integer # Pointer identifier.
---@param delta Vec2 # Logical-pixel scroll delta.
function Pointer.scroll(pointer, delta) end

---Disposes a pointer and emits a final hover exit.
---@param pointer integer # Pointer identifier.
function Pointer.remove(pointer) end

---@nodiscard
---Returns pointer events not yet read by this Lua VM.
function Pointer.events() end

---@type table
Assets = Assets or {}

---@nodiscard
---Starts loading a text asset and returns its stable handle.
---@param path string # Logical asset path.
---@return integer # Text asset handle.
function Assets.load_text(path) end

---@nodiscard
---Returns the current state of a text asset handle.
---@param handle integer # Text asset handle.
---@return AssetLoadState # Current asynchronous load state.
function Assets.state(handle) end

---@nodiscard
---Returns state across an asset and all transitive dependencies.
---@param handle integer # Text asset handle.
function Assets.recursive_state(handle) end

---@nodiscard
---Waits for and returns a text asset.
---@param handle integer # Text asset handle.
---@return string # Loaded UTF-8 text.
function Assets.text(handle) end

---@nodiscard
---Waits for an asset and its transitive dependencies.
---@param handle integer # Text asset handle.
---@return string # Loaded UTF-8 text.
function Assets.text_recursive(handle) end

---@nodiscard
---Reloads an asset while preserving its handle.
---@param handle integer # Text asset handle.
---@return string # Reloaded UTF-8 text.
function Assets.reload(handle) end

---@nodiscard
---Returns the most recent load error for a text asset.
---@param handle integer # Text asset handle.
---@return string|nil # Error text, or nil.
function Assets.error(handle) end

---Removes an asset and cancels an in-flight load.
---@param handle integer # Text asset handle.
function Assets.remove(handle) end

---@nodiscard
---Returns text-asset lifecycle events not yet read by this VM.
function Assets.events() end

---@nodiscard
---Returns direct assets requested by this asset loader.
---@param handle integer # Text asset handle.
function Assets.dependencies(handle) end

---@nodiscard
---Returns loaded assets that directly depend on this asset.
---@param handle integer # Text asset handle.
function Assets.dependents(handle) end

---@nodiscard
---Creates a recursive preload group from typed asset handles.
---@param handles integer[]|nil # Optional text or scene handles.
---@return integer # VM-local asset group identifier.
function Assets.group(handles) end

---Adds a typed asset to an existing preload group.
---@param group integer # Asset group identifier.
---@param handle integer # Text or scene asset handle.
function Assets.group_add(group, handle) end

---@nodiscard
---Returns deduplicated recursive readiness for a preload group.
---@param group integer # Asset group identifier.
function Assets.group_progress(group) end

---@nodiscard
---Waits for all current group members and their dependencies.
---@param group integer # Asset group identifier.
function Assets.group_wait(group) end

---Releases a VM-local preload group.
---@param group integer # Asset group identifier.
function Assets.group_release(group) end

---@nodiscard
---Creates an asset-retention scope owned by this Lua VM.
---@param label string|nil # Diagnostic scope label.
---@return integer # VM-local retention scope identifier.
function Assets.scope(label) end

---Retains an asset and its dependency graph during collection.
---@param scope integer # Retention scope identifier.
---@param handle integer # Text or scene asset handle.
function Assets.retain(scope, handle) end

---@nodiscard
---Removes one asset from a retention scope.
---@param scope integer # Retention scope identifier.
---@param handle integer # Text or scene asset handle.
function Assets.unretain(scope, handle) end

---@nodiscard
---Lists explicitly retained roots in a scope.
---@param scope integer # Retention scope identifier.
function Assets.scope_members(scope) end

---Releases all ownership held by a retention scope.
---@param scope integer # Retention scope identifier.
function Assets.scope_release(scope) end

---@nodiscard
---Disposes assets outside every live retention-scope graph.
function Assets.collect_unused() end

---@type table
HotReload = HotReload or {}

---@nodiscard
---Reloads an asset-backed script, scene, prefab, material, or shader.
---@param kind HotReloadKind # Reload target category.
---@param path string # Logical asset path.
function HotReload.path(kind, path) end

---@nodiscard
---Returns the latest application hot-reload revision.
function HotReload.revision() end

---@nodiscard
---Reports whether the shared coordinator is applying a plan.
function HotReload.is_reloading() end

---@type table
EnvironmentAssets = EnvironmentAssets or {}

---@async
---@nodiscard
---Loads and GPU-prefilters an environment asset.
---@param asset string # Flutter asset path.
---@param options? EnvironmentAssetOptions # Decode and bake settings.
---@return boolean # True when the environment is resident.
function EnvironmentAssets.preload(asset, options) end

---@nodiscard
---Returns the load state for an environment asset.
---@param asset string # Flutter asset path.
---@param options? EnvironmentAssetOptions # Load identity.
---@return EnvironmentAssetState # Current asynchronous state.
function EnvironmentAssets.state(asset, options) end

---@nodiscard
---Returns the most recent load failure message.
---@param asset string # Flutter asset path.
---@param options? EnvironmentAssetOptions # Load identity.
---@return string|nil # Failure message, or nil.
function EnvironmentAssets.error(asset, options) end

---@type table
Audio = Audio or {}

---Creates or replaces an entity audio source.
---@param entity integer # Entity identifier.
---@param options AudioSourceOptions # Source settings.
function Audio.source(entity, options) end

---Makes an entity the spatial listener.
---@param entity integer # Entity identifier.
function Audio.listener(entity) end

---Starts or resumes an entity audio source.
---@param entity integer # Entity identifier.
function Audio.play(entity) end

---Pauses an entity audio source.
---@param entity integer # Entity identifier.
function Audio.pause(entity) end

---Stops and rewinds an entity audio source.
---@param entity integer # Entity identifier.
function Audio.stop(entity) end

---Sets a named mix-bus volume.
---@param name string # Bus name or master.
---@param volume number # Linear gain.
function Audio.bus_volume(name, volume) end

---Removes audio components from an entity.
---@param entity integer # Entity identifier.
function Audio.remove(entity) end

---@type table
Input = Input or {}

---Replaces the physical controls bound to an action.
---@param action string # Gameplay action name.
---@param buttons string|string[] # Host control names.
function Input.bind(action, buttons) end

---Binds a host analog axis to a gameplay action.
---@param action string # Gameplay action name.
---@param axis string # Host analog-axis name.
---@param scale? number # Optional signed sensitivity.
function Input.bind_axis(action, axis, scale) end

---@nodiscard
---Removes an action and all of its bindings.
---@param action string # Gameplay action name.
function Input.unbind(action) end

---@nodiscard
---Removes one or every analog binding from an action.
---@param action string # Gameplay action name.
---@param axis? string|nil # Axis name; omit to clear every analog binding.
function Input.unbind_axis(action, axis) end

---@nodiscard
---Returns all registered action names in stable order.
function Input.actions() end

---@nodiscard
---Returns the controls bound to an action.
---@param action string # Gameplay action name.
function Input.bindings(action) end

---@nodiscard
---Returns analog control scales bound to an action.
---@param action string # Gameplay action name.
function Input.axis_bindings(action) end

---@nodiscard
---Tests whether an action is currently active.
---@param action string # Gameplay action name.
function Input.pressed(action) end

---@nodiscard
---Tests whether an action became active this frame.
---@param action string # Gameplay action name.
function Input.just_pressed(action) end

---@nodiscard
---Tests whether an action became inactive this frame.
---@param action string # Gameplay action name.
function Input.just_released(action) end

---@nodiscard
---Combines two digital actions into a signed axis.
---@param negative string # Negative action name.
---@param positive string # Positive action name.
function Input.axis(negative, positive) end

---@nodiscard
---Returns combined digital and analog action strength.
---@param action string # Gameplay action name.
function Input.value(action) end

---@nodiscard
---Returns one raw host analog axis.
---@param axis string # Host analog-axis name.
function Input.axis_value(axis) end

---@nodiscard
---Combines four digital actions into a normalized vector.
---@param left string # Negative X action.
---@param right string # Positive X action.
---@param down string # Negative Y action.
---@param up string # Positive Y action.
function Input.axis2d(left, right, down, up) end

---@nodiscard
---Tests a raw host control without action mapping.
---@param button string # Host control name.
function Input.button_pressed(button) end

---Presses a virtual control for touch UI or tests.
---@param button string # Virtual control name.
function Input.inject_press(button) end

---Releases a virtual control for touch UI or tests.
---@param button string # Virtual control name.
function Input.inject_release(button) end

---Sets a virtual analog control for UI or tests.
---@param axis string # Virtual axis name.
---@param value number # Value clamped from -1 to 1.
function Input.inject_axis(axis, value) end

---@nodiscard
---Clears a virtual or host analog control.
---@param axis string # Analog axis name.
function Input.clear_axis(axis) end

---@type table
Time = Time or {}

---@nodiscard
---Returns the current scaled frame delta.
function Time.delta() end

---@nodiscard
---Returns scaled frame time since script load.
function Time.elapsed() end

---@nodiscard
---Returns the current host frame delta.
function Time.unscaled_delta() end

---@nodiscard
---Returns host time since script load.
function Time.unscaled_elapsed() end

---@nodiscard
---Returns the frame counter.
function Time.frame() end

---@nodiscard
---Returns the current scaled fixed delta.
function Time.fixed_delta() end

---@nodiscard
---Returns accumulated scaled fixed time.
function Time.fixed_elapsed() end

---@nodiscard
---Returns the fixed-tick counter.
function Time.fixed_tick() end

---@nodiscard
---Returns the relative simulation speed.
function Time.scale() end

---Sets a finite non-negative simulation speed.
---@param scale number # Relative speed.
function Time.set_scale(scale) end

---Pauses scaled Lua clocks and timers.
function Time.pause() end

---Resumes scaled Lua clocks and timers.
function Time.resume() end

---@nodiscard
---Tests whether scaled time is paused.
function Time.is_paused() end

---@type table
Timer = Timer or {}

---@nodiscard
---Starts or replaces a named timer.
---@param name string # Timer name.
---@param duration number # Positive duration in seconds.
---@param options? TimerOptions|nil # Timer behavior.
function Timer.start(name, duration, options) end

---Cancels a named timer.
---@param name string # Timer name.
function Timer.cancel(name) end

---@nodiscard
---Tests whether a timer exists.
---@param name string # Timer name.
function Timer.has(name) end

---@nodiscard
---Returns remaining seconds, or nil.
---@param name string # Timer name.
function Timer.remaining(name) end

---Pauses one timer.
---@param name string # Timer name.
function Timer.pause(name) end

---Resumes one timer.
---@param name string # Timer name.
function Timer.resume(name) end

---@type table
Random = Random or {}

---@nodiscard
---Returns an integer in the range zero (inclusive) to max (exclusive).
---@param stream string # Independent stream name.
---@param max integer # Exclusive positive upper bound.
function Random.integer(stream, max) end

---@nodiscard
---Returns a number in the range zero (inclusive) to one (exclusive).
---@param stream string # Independent stream name.
function Random.number(stream) end

---@nodiscard
---Returns a deterministic boolean from a named stream.
---@param stream string # Independent stream name.
function Random.boolean(stream) end

---@type table
Event = Event or {}

---Sends a named event through the shared engine bus.
---@param name string # Event name.
---@param payload? any # Event payload.
---@param source? integer|nil # Source entity.
function Event.send(name, payload, source) end

---Sends a named event addressed to one entity.
---@param name string # Event name.
---@param target integer # Target entity.
---@param payload? any # Event payload.
---@param source? integer|nil # Optional source entity.
function Event.send_to(name, target, payload, source) end

---@nodiscard
---Reads unseen events of one name after a cursor.
---@param name string # Event name.
---@param cursor? integer|nil # Previous sequence.
---@param target? integer|nil # Optional entity routing filter.
---@param include_broadcast? boolean|nil # Include untargeted events with a target filter.
function Event.read(name, cursor, target, include_broadcast) end

---@nodiscard
---Reads multiple named event streams in send order.
---@param names string|string[] # Event names.
---@param cursors? {[string]:integer}|nil # Per-name cursors.
---@param target? integer|nil # Optional entity routing filter.
---@param include_broadcast? boolean|nil # Include untargeted events with a target filter.
function Event.read_all(names, cursors, target, include_broadcast) end

---@nodiscard
---Returns reflected metadata for a native event.
---@param name string # Registered event name.
function Event.schema(name) end

---@nodiscard
---Returns registered native event names in stable order.
function Event.registered() end

---@type table
Condition = Condition or {}

---@nodiscard
---Combines conditions with short-circuiting AND.
---@param conditions RunCondition[] # Conditions to combine.
function Condition.all(conditions) end

---@nodiscard
---Combines conditions with short-circuiting OR.
---@param conditions RunCondition[] # Conditions to combine.
function Condition.any(conditions) end

---@nodiscard
---Inverts one condition.
---@param condition RunCondition # Condition to invert.
function Condition.negate(condition) end

---@nodiscard
---Creates a condition that passes only its first evaluation.
function Condition.once() end

---@nodiscard
---Passes every N evaluations, starting at an offset.
---@param interval integer # Positive evaluation interval.
---@param offset integer? # Zero-based passing offset; defaults to zero.
function Condition.every(interval, offset) end

---@type table
State = State or {}

---Defines a named state machine and its initial value.
---@param name string # State-machine name.
---@param initial StateValue # Initial state.
function State.define(name, initial) end

---@nodiscard
---Tests whether a state machine is defined.
---@param name string # State-machine name.
function State.has(name) end

---@nodiscard
---Returns the current state.
---@param name string # State-machine name.
function State.get(name) end

---@nodiscard
---Returns the pending state, or nil.
---@param name string # State-machine name.
function State.next(name) end

---Queues a state transition for the schedule boundary.
---@param name string # State-machine name.
---@param value StateValue # Next state.
function State.set(name, value) end

---@nodiscard
---Marks an entity for recursive despawn when a state value exits.
---@param entity integer # Entity identifier.
---@param name string # State-machine name.
---@param value StateValue # Owning state value.
function State.scope(entity, name, value) end

---@nodiscard
---Spawns a component bundle owned by one state value.
---@param name string # State-machine name.
---@param value StateValue # Owning state value.
---@param components ComponentBundle # Spawn bundle.
function State.spawn(name, value, components) end

---@type table
Observer = Observer or {}

---Registers a component lifecycle observer system.
---@param name string # Unique system name.
---@param component string # Component name.
---@param lifecycle ComponentLifecycle # Lifecycle filter.
---@param schedule SystemSchedule # Execution schedule.
---@param handler SystemHandler # Observer callback.
function Observer.add(name, component, lifecycle, schedule, handler) end

---@type table
Component = Component or {}

---Defines defaults and optional reflected field metadata.
---@param name string # Component name.
---@param defaults? table|nil # Default fields.
---@param schema? ComponentSchemaOptions|nil # Editor and validation metadata.
function Component.define(name, defaults, schema) end

---@nodiscard
---Tests whether a component schema is defined.
---@param name string # Component name.
function Component.has(name) end

---@nodiscard
---Creates component data merged with schema defaults.
---@param name string # Component name.
---@param values? table|nil # Field overrides.
function Component.new(name, values) end

---@nodiscard
---Returns a copy of reflected component metadata.
---@param name string # Component name.
function Component.schema(name) end

---@nodiscard
---Returns defined component schema names in stable order.
function Component.names() end

---@nodiscard
---Validates component data without adding it to an entity.
---@param name string # Component name.
---@param values table|nil # Candidate component fields.
---@return boolean # Validity followed by an optional error.
---@return string|nil
function Component.validate(name, values) end

---@type table
Resource = Resource or {}

---Inserts or replaces a named resource.
---@param name string # Resource name.
---@param value any # Resource value.
function Resource.insert(name, value) end

---@nodiscard
---Tests whether a named resource exists.
---@param name string # Resource name.
function Resource.has(name) end

---@nodiscard
---Returns a world-shared named resource.
---@param name string # Resource name.
function Resource.get(name) end

---@nodiscard
---Removes and returns a named resource.
---@param name string # Resource name.
function Resource.remove(name) end

---@nodiscard
---Initializes an absent resource and returns its current value.
---@param name string # Resource name.
---@param default any # Value used only when absent.
function Resource.init(name, default) end

---@nodiscard
---Returns world-shared resource names in stable order.
function Resource.names() end

---@nodiscard
---Returns reflected metadata for a native resource.
---@param name string # Registered resource name.
function Resource.schema(name) end

---@nodiscard
---Returns registered native resource names in stable order.
function Resource.registered() end

---@nodiscard
---Reads one named resource lifecycle without consuming other readers.
---@param name string # Resource name.
---@param cursor? ResourceChangeCursor|nil # Previous cursor, or nil for the full history.
function Resource.changes(name, cursor) end

---@type table
Reflect = Reflect or {}

---@nodiscard
---Returns every registered reflected native type.
function Reflect.catalog() end

---@nodiscard
---Returns reflected names, optionally limited to one kind.
---@param kind? 'component'|'resource'|'event'|nil # Optional reflected type kind.
function Reflect.names(kind) end

---@nodiscard
---Returns a reflected schema by kind and name.
---@param kind 'component'|'resource'|'event' # Reflected type kind.
---@param name string # Registered type name.
function Reflect.schema(kind, name) end

---@type table
Json = Json or {}

---@nodiscard
---Encodes a portable Lua value as JSON.
---@param value any # JSON-compatible value.
function Json.encode(value) end

---@nodiscard
---Decodes JSON into portable Lua tables and scalars.
---@param source string # JSON source text.
function Json.decode(source) end

---@type table
Module = Module or {}

---@nodiscard
---Returns registered module names in stable order.
function Module.available() end

---@nodiscard
---Returns the virtual source path for a module.
---@param name string # Dotted module name.
function Module.path(name) end

---@nodiscard
---Tests whether require has cached a module.
---@param name string # Dotted module name.
function Module.is_loaded(name) end

---@nodiscard
---Evicts a module from require cache for the next load.
---@param name string # Dotted module name.
function Module.unload(name) end

---@nodiscard
---Reloads a module and patches an existing returned table in place.
---@param name string # Dotted module name.
---@return any # The refreshed module value.
function Module.reload(name) end

---@type table
SceneArchive = SceneArchive or {}

---@nodiscard
---Starts loading a reusable JSON scene archive asset.
---@param path string # Scene asset path.
---@return integer # Stable scene archive handle.
function SceneArchive.load(path) end

---@nodiscard
---Returns the asynchronous scene asset state.
---@param handle integer # Scene archive handle.
function SceneArchive.state(handle) end

---@nodiscard
---Waits for and returns immutable-template scene data.
---@param handle integer # Scene archive handle.
function SceneArchive.data(handle) end

---@nodiscard
---Waits for a scene asset and restores a new ECS instance.
---@param handle integer # Scene archive handle.
---@param options? SceneArchiveRestoreOptions|nil # Path remapping options.
---@return SceneArchiveInstance # Created entities in archive-local id order.
function SceneArchive.instantiate(handle, options) end

---@nodiscard
---Returns a live tracked scene instance.
---@param instance integer # Scene instance identifier.
function SceneArchive.instance(instance) end

---@nodiscard
---Despawns only the entities owned by a scene instance.
---@param instance integer # Scene instance identifier.
function SceneArchive.despawn(instance) end

---@nodiscard
---Captures portable data for selected or all entities.
---@param entities? integer[]|nil # Entity ids; nil captures the whole world.
function SceneArchive.capture(entities) end

---@nodiscard
---Restores a portable scene archive into the current world.
---@param archive SceneArchiveData # Captured scene data.
---@param options? SceneArchiveRestoreOptions|nil # Path remapping options.
function SceneArchive.restore(archive, options) end

---@nodiscard
---Clones selected entities below a new path prefix.
---@param entities integer[] # Entities to clone.
---@param path_prefix string # Destination scene path.
function SceneArchive.clone(entities, path_prefix) end

---@nodiscard
---Encodes an archive as portable JSON.
---@param archive SceneArchiveData # Captured scene data.
function SceneArchive.encode(archive) end

---@nodiscard
---Decodes a JSON scene archive table.
---@param source string # JSON archive source.
function SceneArchive.decode(source) end

---@type table
SaveGame = SaveGame or {}

---@nodiscard
---Captures the world into a named incremental slot.
---@param slot string # Save slot name.
---@param entities? integer[]|nil # Optional entity selection.
function SaveGame.save(slot, entities) end

---@nodiscard
---Restores a named slot into the current world.
---@param slot string # Save slot name.
---@param options? SceneArchiveRestoreOptions|nil # Optional path remapping.
function SaveGame.restore(slot, options) end

---@nodiscard
---Materializes the current archive for a slot.
---@param slot string # Save slot name.
function SaveGame.data(slot) end

---@nodiscard
---Lists save slots and incremental storage diagnostics.
function SaveGame.slots() end

---@nodiscard
---Deletes a named save slot.
---@param slot string # Save slot name.
function SaveGame.remove(slot) end

---@nodiscard
---Exports a portable checkpoint-and-delta slot.
---@param slot string # Save slot name.
function SaveGame.export(slot) end

---@nodiscard
---Imports and validates a portable save slot.
---@param slot string # Destination slot name.
---@param data table # Exported slot data.
function SaveGame.import(slot, data) end

---@type table
Commands = Commands or {}

---Sets or clears the world fallback for deferred command failures.
---@param handler? "continue"|nil # Continue policy, or nil to restore fail-fast behavior.
function Commands.set_error_handler(handler) end

---Immediately applies all queued structural commands.
function Commands.apply_deferred() end

---Atomically applies all queued structural commands and rolls the group back if any command or observer fails.
function Commands.apply_transactional() end

---@nodiscard
---Reserves an entity and queues materialization of its component bundle.
---@param components? table|nil # Component names mapped to field values.
---@return integer # Reserved entity identifier.
function Commands.spawn(components) end

---@nodiscard
---Reserves many entities and queues one batch materialization.
---@param bundles ComponentBundle[] # Component bundles in deterministic spawn order.
---@return integer[] # Reserved entity identifiers in matching order.
function Commands.spawn_batch(bundles) end

---@nodiscard
---Queues component bundles for many live entities as one command.
---@param patches ComponentBatchPatch[] # Entity patches in deterministic order.
---@return integer[] # Updated entity identifiers in matching order.
function Commands.add_batch(patches) end

---@nodiscard
---Queues named component-removal bundles as one command.
---@param removals ComponentBatchRemoval[] # Entity removals in deterministic order.
---@return integer[] # Updated entity identifiers in matching order.
function Commands.remove_batch(removals) end

---Queues an entity and its components for destruction.
---@param entity integer # Entity identifier.
function Commands.despawn(entity) end

---Queues many entities for destruction as one command.
---@param entities integer[] # Entity identifiers.
function Commands.despawn_batch(entities) end

---Queues an entity hierarchy for recursive destruction.
---@param entity integer # Root entity identifier.
function Commands.despawn_recursive(entity) end

---Queues several hierarchies for child-first destruction as one command.
---@param roots integer[] # Root entity identifiers.
function Commands.despawn_recursive_batch(roots) end

---@nodiscard
---Queues a reflected ECS component add or replacement.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@param values? table|nil # Field overrides.
---@return integer # Target entity identifier.
function Commands.add(entity, component, values) end

---Queues removal of a reflected ECS component.
---@param entity integer # Entity identifier.
---@param component string # Component name.
function Commands.remove(entity, component) end

---@type table
System = System or {}

---Registers a function in an engine schedule.
---@param name string # Unique system name.
---@param schedule SystemSchedule # Execution schedule.
---@param query QueryFilter|SystemOptions|SystemHandler # Query/options table, or the handler when unfiltered.
---@param handler? SystemHandler|nil # Filtered-system handler.
function System.add(name, schedule, query, handler) end

---Configures ordering and a shared run condition for a system set.
---@param name string # System-set name.
---@param schedule SystemSchedule # Execution schedule.
---@param options SystemSetOptions # Set configuration.
function System.configure_set(name, schedule, options) end

---@type table
App = App or {}

---Registers a function in an engine schedule.
---@param name string # Unique system name.
---@param schedule SystemSchedule # Execution schedule.
---@param query QueryFilter|SystemOptions|SystemHandler # Query/options table, or the handler when unfiltered.
---@param handler? SystemHandler|nil # Filtered-system handler.
function App.add_system(name, schedule, query, handler) end

---Configures ordering and a shared run condition for a system set.
---@param name string # System-set name.
---@param schedule SystemSchedule # Execution schedule.
---@param options SystemSetOptions # Set configuration.
function App.configure_set(name, schedule, options) end

---@nodiscard
---Installs an idempotent Lua composition plugin.
---@param name string # Stable plugin identity.
---@param plugin fun()|LuaPlugin # Builder or full lifecycle definition.
---@return boolean # True when installed; false when already present.
function App.add_plugin(name, plugin) end

---@nodiscard
---Loads a plugin at runtime and immediately runs its finish hook.
---@param name string # Stable plugin identity.
---@param plugin fun()|LuaPlugin # Builder or full lifecycle definition.
function App.load_plugin(name, plugin) end

---@nodiscard
---Cleans up a plugin and removes its owned systems, sets, schedules, components, and modules.
---@param name string # Installed plugin identity.
---@param cascade? boolean|nil # Also unload dependent plugins.
function App.unload_plugin(name, cascade) end

---@nodiscard
---Unloads and replaces an installed plugin.
---@param name string # Stable plugin identity.
---@param plugin fun()|LuaPlugin # Replacement plugin.
---@param cascade? boolean|nil # Also unload dependent plugins.
function App.reload_plugin(name, plugin, cascade) end

---@nodiscard
---Tests whether a Lua plugin is installed.
---@param name string # Stable plugin identity.
function App.has_plugin(name) end

---@nodiscard
---Returns installed Lua plugins in completion order.
function App.plugins() end

---@nodiscard
---Installs enabled members of a configured Lua plugin group.
---@param group LuaPluginGroup # Configured immutable plugin group.
---@return boolean # True when installed; false when already present.
function App.add_plugin_group(group) end

---Registers an exclusive deferred-command synchronization point.
---@param name string # Unique synchronization name.
---@param schedule SystemSchedule # Execution schedule.
---@param options? SystemOptions|nil # Ordering, sets, and conditions.
function App.add_apply_deferred(name, schedule, options) end

---Sets or clears the fallback handler for Lua systems without an on_error override.
---@param handler? "continue"|SystemErrorHandler|nil # Fallback handler, or nil to restore fail-fast behavior.
function App.set_error_handler(handler) end

---Registers an explicitly-run custom schedule.
---@param name string # Unique schedule name.
function App.add_schedule(name) end

---Runs a registered schedule immediately.
---@param name SystemSchedule # Registered schedule.
---@param entity integer # Host entity context.
---@param delta number # Schedule delta in seconds.
function App.run_schedule(name, entity, delta) end

---@nodiscard
---Returns every registered Lua schedule in stable order.
function App.schedules() end

---@nodiscard
---Returns deterministic conflict-free system batches.
---@param name SystemSchedule # Registered schedule.
---@return string[][] # Parallel-ready batches of system names.
function App.schedule_plan(name) end

---@nodiscard
---Returns retained schedule and per-system execution measurements.
---@param name SystemSchedule # Registered schedule.
---@return ScheduleDiagnostic # Run, skip, failure, and microsecond timing counters.
function App.schedule_diagnostics(name) end

---Clears retained execution measurements.
---@param name? SystemSchedule|nil # One schedule, or nil for every schedule.
function App.clear_schedule_diagnostics(name) end

---@nodiscard
---Requests that the embedding host end the current game.
---@param code? integer|nil # Process-style result code; zero means success.
---@param reason? string|nil # Optional host-facing explanation.
---@return boolean # True only when this is the first pending request.
function App.request_exit(code, reason) end

---@nodiscard
---Tests whether the host has a pending exit request.
function App.exit_requested() end

---@nodiscard
---Returns the pending host exit request.
function App.exit_info() end

---@type table
PluginGroup = PluginGroup or {}

---@nodiscard
---Creates a validated plugin group.
---@param name string # Stable group identity.
---@param members LuaPlugin[] # Ordered plugin definitions.
function PluginGroup.new(name, members) end

---@nodiscard
---Disables one member in a copied group.
---@param group LuaPluginGroup # Source group.
---@param name string # Existing member identity.
function PluginGroup.disable(group, name) end

---@nodiscard
---Enables one member in a copied group.
---@param group LuaPluginGroup # Source group.
---@param name string # Existing member identity.
function PluginGroup.enable(group, name) end

---@nodiscard
---Replaces a member while preserving position and state.
---@param group LuaPluginGroup # Source group.
---@param plugin LuaPlugin # Replacement with matching name.
function PluginGroup.set(group, plugin) end

---@nodiscard
---Appends a uniquely named member.
---@param group LuaPluginGroup # Source group.
---@param plugin LuaPlugin # New member.
function PluginGroup.add(group, plugin) end

---@nodiscard
---Inserts a uniquely named member before a target.
---@param group LuaPluginGroup # Source group.
---@param target string # Existing member identity.
---@param plugin LuaPlugin # New member.
function PluginGroup.add_before(group, target, plugin) end

---@nodiscard
---Inserts a uniquely named member after a target.
---@param group LuaPluginGroup # Source group.
---@param target string # Existing member identity.
---@param plugin LuaPlugin # New member.
function PluginGroup.add_after(group, target, plugin) end

---@nodiscard
---Returns ordered member identities and enabled states.
---@param group LuaPluginGroup # Configured group.
function PluginGroup.members(group) end

---@type table
Relation = Relation or {}

---@nodiscard
---Creates or replaces a directed relation edge.
---@param name string # Relation type name.
---@param source integer # Live source entity.
---@param target integer # Live target entity.
---@param value any # Edge payload.
function Relation.set(name, source, target, value) end

---@nodiscard
---Removes a directed relation edge.
---@param name string # Relation type name.
---@param source integer # Source entity.
---@param target integer # Target entity.
function Relation.remove(name, source, target) end

---@nodiscard
---Tests whether a directed edge exists.
---@param name string # Relation type name.
---@param source integer # Source entity.
---@param target integer # Target entity.
function Relation.has(name, source, target) end

---@nodiscard
---Reads an edge payload, or nil when absent.
---@param name string # Relation type name.
---@param source integer # Source entity.
---@param target integer # Target entity.
function Relation.get(name, source, target) end

---@nodiscard
---Returns stable outgoing targets.
---@param name string # Relation type name.
---@param source integer # Source entity.
function Relation.targets(name, source) end

---@nodiscard
---Returns stable incoming sources.
---@param name string # Relation type name.
---@param target integer # Target entity.
function Relation.sources(name, target) end

---@nodiscard
---Returns stable source, target, and value edge records.
---@param name string # Relation type name.
function Relation.edges(name) end

---@nodiscard
---Traverses outgoing edges breadth-first.
---@param name string # Relation type name.
---@param source integer # Traversal origin.
---@param max_depth? integer|nil # Optional depth limit.
function Relation.reachable(name, source, max_depth) end

---@nodiscard
---Returns a shortest directed path or nil.
---@param name string # Relation type name.
---@param source integer # Path origin.
---@param target integer # Path destination.
function Relation.path(name, source, target) end

---@type table
Prefab = Prefab or {}

---Registers a named prefab factory or data template.
---@param name string # Prefab name.
---@param definition PrefabFactory|PrefabDefinition # Factory function or inspectable component template.
function Prefab.define(name, definition) end

---@nodiscard
---Tests whether a prefab is registered.
---@param name string # Prefab name.
function Prefab.has(name) end

---Defines a named variant inheriting from a base prefab.
---@param name string # New variant name.
---@param base string # Existing base prefab.
---@param definition PrefabDefinition # Variant overrides.
function Prefab.define_variant(name, base, definition) end

---@nodiscard
---Instantiates a prefab under a scene path.
---@param name string # Prefab name.
---@param path string # New entity scene path.
---@param x number # World X coordinate.
---@param y number # World Y coordinate.
---@param z number # World Z coordinate.
---@param overrides? ComponentBundle # Per-instance component overrides.
function Prefab.instantiate(name, path, x, y, z, overrides) end

---@nodiscard
---Returns registered prefab names in stable order.
function Prefab.names() end

---@nodiscard
---Returns an immutable copy of a data template.
---@param name string # Prefab name.
function Prefab.inspect(name) end

---@nodiscard
---Returns every direct or inherited variant.
---@param name string # Base prefab name.
function Prefab.variants(name) end

---@nodiscard
---Returns tracked provenance for a live prefab instance.
---@param entity integer # Live prefab entity.
function Prefab.instance(entity) end

---@nodiscard
---Returns tracked live prefab entities.
---@param name? string # Optional exact prefab name.
function Prefab.instances(name) end

---@nodiscard
---Compares a live instance with its current prefab.
---@param entity integer # Live prefab entity.
function Prefab.diff(entity) end

---@nodiscard
---Three-way merges a prefab revision into tracked instances.
---@param name string # Changed base or variant name.
function Prefab.propagate(name) end

---@nodiscard
---Atomically registers a named table of data prefabs.
---@param definitions {[string]:PrefabDefinition} # Prefab definitions keyed by name.
function Prefab.define_all(definitions) end

---@nodiscard
---Loads and atomically registers a JSON prefab catalog.
---@param path string # Text asset path.
function Prefab.load(path) end

---@nodiscard
---Reloads a previously loaded JSON prefab catalog.
---@param handle integer # Text asset handle returned by load.
---@param propagate? boolean # Live-update tracked instances after validation.
function Prefab.reload(handle, propagate) end

---@nodiscard
---Reserves and command-buffers a data-prefab hierarchy.
---@param name string # Data prefab name.
---@param path string # Root scene path.
---@param x number # World X coordinate.
---@param y number # World Y coordinate.
---@param z number # World Z coordinate.
---@param overrides? ComponentBundle # Per-instance component overrides.
---@return integer # Reserved entity identifier, live after deferred commands apply.
function Prefab.spawn(name, path, x, y, z, overrides) end

---@nodiscard
---Reserves many prefab hierarchies through one ECS batch command.
---@param requests PrefabSpawnRequest[] # Root prefab requests in deterministic order.
---@return integer[] # Reserved root entity identifiers in request order.
function Prefab.spawn_batch(requests) end

