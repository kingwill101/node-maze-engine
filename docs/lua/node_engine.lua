---@meta _
---Generated LuaLS annotations for node_engine.
---Do not execute this file; add it to LuaLS as a library.
---Generator: lualike.docs
---Schema: 2

---@alias SceneMeshTopology "triangles"|"triangle_strip"|"lines"|"line_strip"|"points" GPU primitive assembly for procedural geometry.

---@alias ShaderMaterialSceneInput "opaque_scene_color"|"filtered_scene_color"|"depth" Engine texture produced for a custom material.

---@alias PostEffectInsertion "before_tone_mapping"|"after_tone_mapping" Post-effect color-chain insertion point.

---@alias CustomRenderStage "after_scene"|"before_tone_mapping"|"after_tone_mapping"|"after_anti_aliasing" Stable custom-pass pipeline anchor.

---@alias CustomRenderInput "depth"|"normals"|"shadow_map" Optional engine geometry input requested by a pass.

---@alias GpuAssetKind "texture"|"scene" Shared-cache loader used by GpuResources.preload.

---@alias EnvironmentAssetState "not_loaded"|"loading"|"loaded"|"failed" Asynchronous HDR environment residency state.

---@alias AssetLoadState "not_loaded"|"loading"|"loaded"|"failed" Asynchronous state returned by Assets.state.

---@class QueryFilter
---Dynamic ECS query filters used by World.query.
---
---@field all? string[] # Components that must all be present.
---@field any? string[] # At least one component must be present.
---@field none? string[] # Components that must be absent.
---@field groups? string[] # Required scene groups.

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
---@field attributes? table<string|SceneVertexAttribute> # Custom shader vertex streams.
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
---One concurrently blendable imported animation clip.
---
---@field name string # Imported clip name.
---@field playing? boolean # Whether playback advances.
---@field loop? boolean # Whether playback wraps.
---@field weight? number # Blend weight from 0 to 1.
---@field speed? number # Playback rate; negative reverses.

---@class SceneModelOptions
---Imported Flutter Scene model and playback settings.
---
---@field path? string # Asset path.
---@field subtree? string # Optional imported subtree selector.
---@field material_variant? string # KHR_materials_variants name.
---@field animation? string # Animation clip name.
---@field auto_play? boolean # Starts the selected animation automatically.
---@field animations? SceneAnimationOptions[] # Concurrent clips blended by weight.
---@field render_layer? integer # Render and picking layer mask.
---@field raycastable? boolean # Whether picking tests this imported subtree.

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

---@class SceneRenderViewOptions
---Screen viewport or named offscreen render target.
---
---@field target? string # Named offscreen texture; omit for screen.
---@field target_width? integer # Offscreen physical width.
---@field target_height? integer # Offscreen physical height.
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

---@class SceneTextureOptions
---Texture asset or live render target plus glTF-style UV transform.
---
---@field asset? string # Texture asset path.
---@field render_target? string # Named Scene render target sampled live.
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
---@field color? integer # ARGB color value.
---@field metallic? number # Metallic response from 0 to 1.
---@field roughness? number # Surface roughness from 0 to 1.
---@field emissive? number # Emission strength.
---@field opacity? number # Surface opacity.
---@field alpha_mode? "opaque"|"mask"|"blend" # Alpha rendering mode.
---@field alpha_cutoff? number # Mask cutoff.
---@field vertex_color_weight? number # Vertex-color influence.
---@field normal_scale? number # Normal-map strength.
---@field occlusion_strength? number # Occlusion-map strength.
---@field specular? number # Dielectric specular strength.
---@field ior? number # Index of refraction.
---@field clearcoat? number # Clearcoat layer weight.
---@field clearcoat_roughness? number # Clearcoat roughness.
---@field sheen_color? string # Sheen color.
---@field sheen_roughness? number # Sheen roughness.
---@field transmission? number # Specular transmission.
---@field diffuse_transmission? number # Diffuse transmission.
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
---@field sprite_blend_mode? "alpha"|"additive" # Sprite compositing mode.
---@field soft_depth_fade? number # Soft-particle intersection fade.
---@field camera_near_fade? number # Near-camera sprite fade.
---@field shadow_catcher_mode? "live"|"baked" # Shadow catcher evaluation mode.
---@field shadow_intensity? number # Caught shadow strength.
---@field ao_strength? number # Caught ambient occlusion strength.
---@field shadow_softness? number # Baked shadow blur.
---@field shadow_fade_start? number # Radial fade start.
---@field shadow_fade_end? number # Radial fade end.
---@field textures? SceneMaterialTextures # Named slots such as base_color, normal, emissive, occlusion, lightmap, clearcoat, sheen, transmission, thickness, iridescence, and anisotropy.
---@field asset? string # Shader bundle name or FMAT asset path.
---@field shader_entry? string # Fragment entry for a shader-bundle material.
---@field shader_package? string # Optional package containing the shader bundle.
---@field use_environment? boolean # Bind standard image-based-lighting textures.
---@field is_opaque? boolean # Select opaque or translucent render scheduling.
---@field scene_inputs? ShaderMaterialSceneInput[] # Depth or accumulated scene-color inputs.
---@field uniform_blocks? table<string|number[]> # Fragment std140 uniform blocks packed from floats.

---@class SceneLightOptions
---Portable light definition realized by Flutter Scene.
---
---@field kind? "directional"|"point"|"spot"|"area" # Light shape.
---@field color? integer # ARGB light color.
---@field intensity? number # Light intensity.
---@field range? number # Maximum influence distance.
---@field inner_angle? number # Spot inner angle in radians.
---@field outer_angle? number # Spot outer angle in radians.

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

---@class SceneMeshParticleOptions
---Particle simulation rendered with instanced 3D geometry.
---
---@field max_particles? integer # Fixed simulation/storage capacity.
---@field rate? number # Particles spawned per second.
---@field lifetime? number # Particle lifetime in seconds.
---@field shape? "point"|"sphere"|"box"|"cone" # Emitter volume.
---@field size? number # Starting uniform mesh scale.
---@field color? string # Simulation start color; mesh color comes from material in Flutter Scene 0.23.
---@field modules? string[] # Optional gravity, turbulence, rotation, and drag modules.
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
---@field uniforms? table<string|number[]> # Std140 blocks packed from floats.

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
---@field uniforms? table<string|number[]> # Std140 blocks packed from floats.
---@field mask_layer? integer # Optional object-mask layer bits.
---@field mask_sampler? string # Object-mask sampler name.
---@field mask_color? number[] # Linear RGBA mask color.

---@class RenderEffectsState
---Custom effect registry state.
---
---@field post_effects? string[] # Resident post-effect identifiers.
---@field custom_passes? string[] # Resident pass identifiers.
---@field loading? string[] # Identifiers loading shaders.
---@field errors? table<string|string> # Last load failure per identifier.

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
---@field shape? "box"|"sphere"|"capsule"|"cylinder" # Primitive collision shape.
---@field half_extents? Vec3 # Box half-size on each axis.
---@field radius? number # Sphere, capsule, or cylinder radius.
---@field half_height? number # Capsule or cylinder half-height.
---@field offset? Vec3 # Local offset.
---@field trigger? boolean # Reports overlaps without solid contact.
---@field friction? number # Surface friction.
---@field restitution? number # Surface bounciness.
---@field density? number # Mass per unit volume.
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
---Primitive shape accepted by casts and colliders.
---
---@field shape? "box"|"sphere"|"capsule"|"cylinder" # Shape kind.
---@field half_extents? Vec3 # Box half-size.
---@field radius? number # Round shape radius.
---@field half_height? number # Capsule or cylinder half-height.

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

---@nodiscard
---Finds an entity by its scene-tree path.
---@param path string # Scene-tree path.
---@return integer # Entity identifier, or 0 when absent.
function get_node(path) end

---@private
---Internal Node Engine compatibility binding `has_node`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function has_node(...) end

---@private
---Internal Node Engine compatibility binding `get_node_path`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function get_node_path(...) end

---@private
---Internal Node Engine compatibility binding `get_scene_paths`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function get_scene_paths(...) end

---@private
---Internal Node Engine compatibility binding `get_nodes_in_group`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function get_nodes_in_group(...) end

---@private
---Internal Node Engine compatibility binding `_engine_instantiate_empty`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function _engine_instantiate_empty(...) end

---@private
---Internal Node Engine compatibility binding `entity_set_path`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_set_path(...) end

---@private
---Internal Node Engine compatibility binding `entity_set_velocity`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_set_velocity(...) end

---@private
---Internal Node Engine compatibility binding `entity_is_alive`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_is_alive(...) end

---@private
---Internal Node Engine compatibility binding `entity_has_component`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_has_component(...) end

---@private
---Internal Node Engine compatibility binding `add_component`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function add_component(...) end

---@private
---Internal Node Engine compatibility binding `remove_component`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function remove_component(...) end

---@private
---Internal Node Engine compatibility binding `has_component`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function has_component(...) end

---@private
---Internal Node Engine compatibility binding `get_component`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function get_component(...) end

---@nodiscard
---Reads a script-defined component field.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@param field string # Field name.
---@return any # Stored value, or nil.
function get_component_value(entity, component, field) end

---Writes a script-defined component field.
---@param entity integer # Entity identifier.
---@param component string # Component name.
---@param field string # Field name.
---@param value any # New value.
function set_component_value(entity, component, field, value) end

---@private
---Internal Node Engine compatibility binding `get_nodes_with_component`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function get_nodes_with_component(...) end

---@nodiscard
---Queries entities using component and group filters.
---@param filter QueryFilter # Query selection rules.
---@return integer[] # Matching entity identifiers.
function query_components(filter) end

---Creates or updates a backend-neutral 3D mesh.
---@param entity integer # Entity identifier.
---@param options SceneMeshOptions # Primitive dimensions.
function scene_set_mesh(entity, options) end

---Creates or rebuilds an arbitrary vertex-array mesh.
---@param entity integer # Entity identifier.
---@param options SceneProceduralMeshOptions # Vertex and topology data.
function scene_set_procedural_mesh(entity, options) end

---Removes an arbitrary procedural mesh.
---@param entity integer # Entity identifier.
function scene_remove_procedural_mesh(entity) end

---Creates or updates a backend-neutral material.
---@param entity integer # Entity identifier.
---@param options SceneMaterialOptions # Material properties.
function scene_set_material(entity, options) end

---Removes the mesh from an entity.
---@param entity integer # Entity identifier.
function scene_remove_mesh(entity) end

---Creates or updates a backend-neutral scene light.
---@param entity integer # Entity identifier.
---@param options SceneLightOptions # Light properties.
function scene_set_light(entity, options) end

---Removes the light from an entity.
---@param entity integer # Entity identifier.
function scene_remove_light(entity) end

---Adds projected accessibility metadata to a 3D entity.
---@param entity integer # Entity identifier.
---@param options SceneSemanticsOptions # Semantic properties.
function scene_set_semantics(entity, options) end

---Removes projected accessibility metadata.
---@param entity integer # Entity identifier.
function scene_remove_semantics(entity) end

---@private
---Internal Node Engine compatibility binding `scene_set_camera`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_camera(...) end

---@private
---Internal Node Engine compatibility binding `scene_pick`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_pick(...) end

---@private
---Internal Node Engine compatibility binding `scene_set_asset`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_asset(...) end

---Places a named host Flutter widget on a world-space surface.
---@param entity integer # Entity identifier.
---@param options SceneWidgetSurfaceOptions # Capture settings.
function scene_set_widget_surface(entity, options) end

---Removes a world-space Flutter widget surface.
---@param entity integer # Entity identifier.
function scene_remove_widget_surface(entity) end

---Places a registered Gaussian-splat asset in the scene.
---@param entity integer # Entity identifier.
---@param options SceneSplatOptions # Splat rendering controls.
function scene_set_splat(entity, options) end

---Removes a Gaussian-splat scene component.
---@param entity integer # Entity identifier.
function scene_remove_splat(entity) end

---Creates a retained GPU-expanded line-segment batch.
---@param entity integer # Entity identifier.
---@param options SceneLineSegmentsOptions # Batch settings.
function scene_set_line_segments(entity, options) end

---Replaces endpoints in a retained line-segment batch.
---@param entity integer # Entity identifier.
---@param segments SceneLineSegment[] # New line segments.
function scene_update_line_segments(entity, segments) end

---Creates a native continuous Flutter Scene polyline.
---@param entity integer # Entity identifier.
---@param options ScenePolylineOptions # Polyline settings.
function scene_set_polyline(entity, options) end

---Updates points or animated draw range on a retained polyline.
---@param entity integer # Entity identifier.
---@param options ScenePolylineUpdate # Mutable values.
function scene_update_polyline(entity, options) end

---Sets a Flutter Scene selection-outline color.
---@param entity integer # Entity identifier.
---@param color Vec4 # Linear RGBA color.
function scene_set_highlight(entity, color) end

---Removes a selection outline.
---@param entity integer # Entity identifier.
function scene_remove_highlight(entity) end

---Configures a camera as a screen or offscreen render view.
---@param entity integer # Camera entity identifier.
---@param options SceneRenderViewOptions # View settings.
function scene_set_render_view(entity, options) end

---Requests an update from a manual render target.
---@param entity integer # Camera entity identifier.
function scene_request_render_target(entity) end

---@async
---@nodiscard
---Captures portable metadata from the next rendered frame.
---@param options? RenderGraphCaptureOptions # Capture limits and target view.
---@return RenderGraphCapture # Pass timings, dependencies, and resource metadata.
function render_capture_graph(options) end

---@nodiscard
---Returns the most recent completed render-graph capture.
---@return RenderGraphCapture|nil # Latest capture, or nil.
function render_latest_capture() end

---@nodiscard
---Returns render-capture availability and progress.
---@return RenderGraphCaptureState # Current diagnostics state.
function render_capture_state() end

---@private
---Internal Node Engine compatibility binding `scene_set_particles`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_particles(...) end

---Creates Flutter Scene particles drawn as instanced 3D meshes.
---@param entity integer # Entity identifier.
---@param options SceneMeshParticleOptions # Emitter settings.
function scene_set_mesh_particles(entity, options) end

---@private
---Internal Node Engine compatibility binding `scene_set_mesh_particles_paused`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_mesh_particles_paused(...) end

---Creates or updates a world-space Flutter Scene ribbon trail.
---@param entity integer # Entity identifier.
---@param options SceneTrailOptions # Trail settings.
function scene_set_trail(entity, options) end

---@private
---Internal Node Engine compatibility binding `scene_set_trail_emitting`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_trail_emitting(...) end

---@private
---Internal Node Engine compatibility binding `scene_clear_trail`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_clear_trail(...) end

---Creates or replaces a Flutter Scene GPU-instanced mesh batch.
---@param entity integer # Entity identifier.
---@param options SceneInstancedMeshOptions # Batch settings.
function scene_set_instances(entity, options) end

---Creates a Flutter Scene screen-size LOD component.
---@param entity integer # Entity identifier.
---@param options SceneLodOptions # LOD levels and policy.
function scene_set_lod(entity, options) end

---@private
---Internal Node Engine compatibility binding `scene_set_lod_settings`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_lod_settings(...) end

---Creates a Flutter Scene camera-facing billboard batch.
---@param entity integer # Entity identifier.
---@param options SceneBillboardBatchOptions # Batch settings.
function scene_set_billboards(entity, options) end

---@private
---Internal Node Engine compatibility binding `scene_update_billboards`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_update_billboards(...) end

---Creates Flutter Scene ribbon, tube, or extrusion geometry.
---@param entity integer # Entity identifier.
---@param options SceneSweptGeometryOptions # Sweep settings.
function scene_set_swept(entity, options) end

---@private
---Internal Node Engine compatibility binding `scene_update_swept_path`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_update_swept_path(...) end

---@private
---Internal Node Engine compatibility binding `scene_update_instances`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_update_instances(...) end

---@private
---Internal Node Engine compatibility binding `scene_set_environment`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_environment(...) end

---Clears automatic-exposure temporal adaptation.
---@param entity integer # Environment entity identifier.
function scene_reset_auto_exposure(entity) end

---@private
---Internal Node Engine compatibility binding `scene_invalidate_sky`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_invalidate_sky(...) end

---@private
---Internal Node Engine compatibility binding `scene_set_environment_volume`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_environment_volume(...) end

---@private
---Internal Node Engine compatibility binding `scene_set_reflection_probe`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_reflection_probe(...) end

---@private
---Internal Node Engine compatibility binding `scene_request_reflection_capture`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_request_reflection_capture(...) end

---@private
---Internal Node Engine compatibility binding `scene_set_planar_reflector`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_planar_reflector(...) end

---@private
---Internal Node Engine compatibility binding `scene_set_irradiance_volume`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_set_irradiance_volume(...) end

---@private
---Internal Node Engine compatibility binding `scene_invalidate_irradiance`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function scene_invalidate_irradiance(...) end

---@private
---Internal Node Engine compatibility binding `physics_set_body`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_set_body(...) end

---@private
---Internal Node Engine compatibility binding `physics_set_collider`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_set_collider(...) end

---@private
---Internal Node Engine compatibility binding `physics_remove`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_remove(...) end

---@private
---Internal Node Engine compatibility binding `physics_raycast`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_raycast(...) end

---@private
---Internal Node Engine compatibility binding `physics_overlap_sphere`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_overlap_sphere(...) end

---@private
---Internal Node Engine compatibility binding `physics_overlap_box`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_overlap_box(...) end

---@private
---Internal Node Engine compatibility binding `physics_shape_cast`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_shape_cast(...) end

---@private
---Internal Node Engine compatibility binding `physics_set_joint`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_set_joint(...) end

---@private
---Internal Node Engine compatibility binding `physics_set_character`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_set_character(...) end

---@private
---Internal Node Engine compatibility binding `physics_move_character`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_move_character(...) end

---@private
---Internal Node Engine compatibility binding `physics_character_state`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_character_state(...) end

---@private
---Internal Node Engine compatibility binding `physics_contact_events`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_contact_events(...) end

---@private
---Internal Node Engine compatibility binding `physics_set_velocity`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_set_velocity(...) end

---@private
---Internal Node Engine compatibility binding `physics_apply_impulse`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_apply_impulse(...) end

---@private
---Internal Node Engine compatibility binding `physics_apply_force`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function physics_apply_force(...) end

---@private
---Internal Node Engine compatibility binding `camera_set_controller`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function camera_set_controller(...) end

---@private
---Internal Node Engine compatibility binding `camera_look`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function camera_look(...) end

---@private
---Internal Node Engine compatibility binding `camera_move`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function camera_move(...) end

---@private
---Internal Node Engine compatibility binding `camera_dolly`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function camera_dolly(...) end

---@private
---Internal Node Engine compatibility binding `camera_pan`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function camera_pan(...) end

---@private
---Internal Node Engine compatibility binding `camera_set_target`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function camera_set_target(...) end

---@private
---Internal Node Engine compatibility binding `pointer_point`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_point(...) end

---@private
---Internal Node Engine compatibility binding `pointer_press`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_press(...) end

---@private
---Internal Node Engine compatibility binding `pointer_release`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_release(...) end

---@private
---Internal Node Engine compatibility binding `pointer_cancel`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_cancel(...) end

---@private
---Internal Node Engine compatibility binding `pointer_scroll`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_scroll(...) end

---@private
---Internal Node Engine compatibility binding `pointer_remove`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_remove(...) end

---@private
---Internal Node Engine compatibility binding `pointer_events`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function pointer_events(...) end

---@private
---Internal Node Engine compatibility binding `asset_load_text`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function asset_load_text(...) end

---@private
---Internal Node Engine compatibility binding `asset_state`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function asset_state(...) end

---@private
---Internal Node Engine compatibility binding `asset_text`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function asset_text(...) end

---@private
---Internal Node Engine compatibility binding `asset_reload`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function asset_reload(...) end

---@async
---@nodiscard
---Loads and GPU-prefilters an environment asset.
---@param asset string # Flutter asset path.
---@param options? EnvironmentAssetOptions # Decode and bake settings.
---@return boolean # True after the environment becomes resident.
function environment_asset_preload(asset, options) end

---@nodiscard
---Returns an environment asset load state.
---@param asset string # Flutter asset path.
---@param options? EnvironmentAssetOptions # Load identity.
---@return EnvironmentAssetState # Current asynchronous state.
function environment_asset_state(asset, options) end

---@nodiscard
---Returns an environment asset failure message.
---@param asset string # Flutter asset path.
---@param options? EnvironmentAssetOptions # Load identity.
---@return string|nil # Failure message, or nil.
function environment_asset_error(asset, options) end

---@async
---@nodiscard
---Creates or replaces a shader-bundle post effect.
---@param options PostEffectOptions # Effect definition.
function render_set_post_effect(options) end

---@async
---@nodiscard
---Creates or replaces a custom render-pipeline pass.
---@param options CustomRenderPassOptions # Pass definition.
function render_set_custom_pass(options) end

---@nodiscard
---Removes a custom post effect.
---@param id string # Effect identifier.
function render_remove_post_effect(id) end

---@nodiscard
---Removes a custom render pass.
---@param id string # Pass identifier.
function render_remove_custom_pass(id) end

---Enables or disables a custom effect or pass.
---@param id string # Effect or pass identifier.
---@param enabled boolean # New enabled state.
function render_effect_set_enabled(id, enabled) end

---@nodiscard
---Returns registered, loading, and failed render effects.
function render_effect_state() end

---Removes every custom post effect and render pass.
function render_effect_clear() end

---@nodiscard
---Creates or reuses a named GPU asset ownership scope.
---@param name string # Stable scope name.
---@return string # The scope name.
function gpu_resource_group_create(name) end

---@async
---@nodiscard
---Loads an asset and assigns its cache claim to a scope.
---@param group string # Existing scope name.
---@param kind GpuAssetKind # Asset loader kind.
---@param asset string # Flutter asset path.
---@return boolean # True when ready to render.
function gpu_resource_preload(group, kind, asset) end

---@async
---@nodiscard
---Waits for all current loads in a GPU resource scope.
---@param group string # Existing scope name.
function gpu_resource_wait(group) end

---@nodiscard
---Returns progress and failures for a GPU resource scope.
---@param group string # Existing scope name.
function gpu_resource_group_status(group) end

---@async
---@nodiscard
---Returns every shared-cache claim owned by a scope.
---@param group string # Scope name.
function gpu_resource_group_release(group) end

---@nodiscard
---Reports shared Flutter Scene GPU cache residency.
function gpu_memory_report() end

---@async
---@nodiscard
---Releases all scopes and force-clears shared scene caches.
function gpu_resource_clear_caches() end

---@private
---Internal Node Engine compatibility binding `audio_set_source`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_set_source(...) end

---@private
---Internal Node Engine compatibility binding `audio_set_listener`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_set_listener(...) end

---@private
---Internal Node Engine compatibility binding `audio_play`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_play(...) end

---@private
---Internal Node Engine compatibility binding `audio_pause`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_pause(...) end

---@private
---Internal Node Engine compatibility binding `audio_stop`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_stop(...) end

---@private
---Internal Node Engine compatibility binding `audio_set_bus_volume`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_set_bus_volume(...) end

---@private
---Internal Node Engine compatibility binding `audio_remove`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function audio_remove(...) end

---Adds or replaces a script-defined component.
---@param entity integer # Entity identifier.
---@param component string # Registered component name.
---@param data? table # Component fields.
function entity_add_component(entity, component, data) end

---Removes a script-defined component.
---@param entity integer # Entity identifier.
---@param component string # Registered component name.
function entity_remove_component(entity, component) end

---@private
---Internal Node Engine compatibility binding `entity_get_x`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_get_x(...) end

---@private
---Internal Node Engine compatibility binding `entity_get_y`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_get_y(...) end

---@private
---Internal Node Engine compatibility binding `entity_get_z`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_get_z(...) end

---Sets an entity world position.
---@param entity integer # Entity identifier.
---@param x number # World X coordinate.
---@param y number # World Y coordinate.
---@param z number # World Z coordinate.
function entity_set_position(entity, x, y, z) end

---@private
---Internal Node Engine compatibility binding `game_add_score`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function game_add_score(...) end

---@private
---Internal Node Engine compatibility binding `game_damage_player`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function game_damage_player(...) end

---@private
---Internal Node Engine compatibility binding `game_get_lives`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function game_get_lives(...) end

---@private
---Internal Node Engine compatibility binding `platformer_set_checkpoint`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function platformer_set_checkpoint(...) end

---@private
---Internal Node Engine compatibility binding `platformer_launch`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function platformer_launch(...) end

---@private
---Internal Node Engine compatibility binding `game_complete_level`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function game_complete_level(...) end

---@private
---Internal Node Engine compatibility binding `door_set_open`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function door_set_open(...) end

---@private
---Internal Node Engine compatibility binding `platformer_move_platform`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function platformer_move_platform(...) end

---@private
---Internal Node Engine compatibility binding `door_is_open`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function door_is_open(...) end

---@private
---Internal Node Engine compatibility binding `trap_set_active`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function trap_set_active(...) end

---@private
---Internal Node Engine compatibility binding `entity_destroy`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_destroy(...) end

---@private
---Internal Node Engine compatibility binding `draw_sphere`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function draw_sphere(...) end

---@private
---Internal Node Engine compatibility binding `draw_box`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function draw_box(...) end

---@private
---Internal Node Engine compatibility binding `drawing_set_animation`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function drawing_set_animation(...) end

---@private
---Internal Node Engine compatibility binding `drawing_remove`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function drawing_remove(...) end

---@private
---Internal Node Engine compatibility binding `drawing_clear`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function drawing_clear(...) end

---@private
---Internal Node Engine compatibility binding `particle_emitter`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function particle_emitter(...) end

---@private
---Internal Node Engine compatibility binding `particle_remove`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function particle_remove(...) end

---@private
---Internal Node Engine compatibility binding `particle_clear`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function particle_clear(...) end

---@private
---Internal Node Engine compatibility binding `hud_label`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function hud_label(...) end

---@private
---Internal Node Engine compatibility binding `hud_bar`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function hud_bar(...) end

---@private
---Internal Node Engine compatibility binding `hud_remove`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function hud_remove(...) end

---@private
---Internal Node Engine compatibility binding `hud_clear`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function hud_clear(...) end

---@private
---Internal Node Engine compatibility binding `entity_get_property`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_get_property(...) end

---@private
---Internal Node Engine compatibility binding `entity_set_property`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_set_property(...) end

---@private
---Internal Node Engine compatibility binding `entity_add_to_group`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_add_to_group(...) end

---@private
---Internal Node Engine compatibility binding `entity_remove_from_group`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_remove_from_group(...) end

---@private
---Internal Node Engine compatibility binding `entity_is_in_group`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_is_in_group(...) end

---@private
---Internal Node Engine compatibility binding `group_count`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function group_count(...) end

---@private
---Internal Node Engine compatibility binding `group_nearest`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function group_nearest(...) end

---Emits an engine signal with an optional payload.
---@param name string # Signal name.
---@param payload? any # Signal payload.
function emit_signal(name, payload) end

---@nodiscard
---Schedules a Lua callback after a delay.
---@param seconds number # Delay in seconds.
---@param callback fun() # Function to invoke.
---@return integer # Timer identifier.
function set_timer(seconds, callback) end

---@private
---Internal Node Engine compatibility binding `cancel_timer`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function cancel_timer(...) end

---@private
---Internal Node Engine compatibility binding `entity_request_move`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_request_move(...) end

---@private
---Internal Node Engine compatibility binding `entity_can_move`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_can_move(...) end

---@private
---Internal Node Engine compatibility binding `ghost_personality`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function ghost_personality(...) end

---@private
---Internal Node Engine compatibility binding `player_get_x`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function player_get_x(...) end

---@private
---Internal Node Engine compatibility binding `player_get_z`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function player_get_z(...) end

---@private
---Internal Node Engine compatibility binding `player_get_dx`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function player_get_dx(...) end

---@private
---Internal Node Engine compatibility binding `player_get_dz`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function player_get_dz(...) end

---@private
---Internal Node Engine compatibility binding `power_active`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function power_active(...) end

---@private
---Internal Node Engine compatibility binding `entity_request_target`.
---@param ... any # Native function arguments.
---@return any # The operation result, or nil.
function entity_request_target(...) end

---@type table
World = World or {}

---@nodiscard
---Returns entities containing every requested component.
---@param ... string # Required component names.
---@return integer[] # Matching entity identifiers.
function World.query(...) end

---@nodiscard
---Returns entities matching include and exclude component lists.
---@param with_components string[] # Required components.
---@param without_components string[] # Excluded components.
---@return integer[] # Matching entity identifiers.
function World.query_filtered(with_components, without_components) end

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
---@param options table # Perspective camera definition.
function Scene.camera(entity, options) end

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
---Waits for and returns a text asset.
---@param handle integer # Text asset handle.
---@return string # Loaded UTF-8 text.
function Assets.text(handle) end

---@nodiscard
---Reloads an asset while preserving its handle.
---@param handle integer # Text asset handle.
---@return string # Reloaded UTF-8 text.
function Assets.reload(handle) end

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

