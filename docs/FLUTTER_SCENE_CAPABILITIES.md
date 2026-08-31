# Flutter Scene capability matrix

This matrix tracks the public `package:flutter_scene/scene.dart` surface
against Node Engine's backend-neutral ECS components, Lua API, and concrete
adapter. It targets Flutter Scene `0.23.0` and should be updated when that
dependency changes.

The machine-readable [`flutter_scene_api.json`](flutter_scene_api.json)
inventories every explicitly exported symbol from `scene.dart`, `physics.dart`,
and `audio.dart`. CI regenerates it in check mode, so dependency upgrades fail
until additions, removals, and coverage classifications have been reviewed.
The audit uses an exact reviewed-export allowlist rather than treating unknown
files as portable by default. A new barrel export therefore fails generation
with an `Unreviewed Flutter Scene export` error until it is deliberately
classified; removed exports also fail while stale review entries remain. The
separate [`flutter_scene_reviewed_symbols.txt`](../tool/flutter_scene_reviewed_symbols.txt)
lock applies the same rule to every symbol inside those exports. The JSON
`symbolCoverage` ledger records each symbol's source, area, disposition, and
shared evidence reference. New, removed, or duplicate lock entries fail both
generation and CI rather than silently inheriting a file-level decision.
The current `0.23.0` inventory contains 353 symbols. “Portable” includes
capabilities realized through imported models or assets; it does not imply that
raw Flutter Scene objects cross into gameplay code.

Every portable and host-extension export carries machine-checked
`engineEvidence` anchors in the JSON inventory. The audit requires three
distinct layers for each capability area: an engine implementation file, a
LuaLike LibraryBuilder schema file, and a regression-test file. Missing areas,
stale areas, duplicate evidence paths, or deleted anchors fail generation.
Low-level exports remain explicitly classified because renderer utilities are
not gameplay APIs.

| Flutter Scene area | Engine status | Portable surface |
|---|---|---|
| Scene graph and transforms | Supported | `LocalTransform`, `Parent`, `Children`, `SceneTree`, `SceneNode` realization |
| Cameras and projections | Supported | transform-driven perspective lenses plus portable orthographic `CameraProjection`, near/far clipping, physical-camera exposure helper, active-camera selection, ECS + Lua |
| Root renderer policy | Supported | independent ECS + Lua antialiasing (`none`, MSAA, FXAA, SMAA, TAA, auto), display-relative render scaling and composition filter quality; environment fallback retained |
| Per-node render policy | Supported | reusable `SceneRenderPolicy3d` component for frustum-culling overrides, 8-bit light channels, static shadow caching and shadow casting; recursive imported GLB/fscene application, ECS + Lua |
| Primitive geometry | Supported | box, sphere, icosphere, plane, cylinder, capsule, torus, disc, ring, wedge |
| Arbitrary procedural geometry | Supported | immutable or updatable structure-of-arrays meshes; triangle/strip/line/point topology, generated normals, indices, two UV sets, colors, tangents, custom shader attributes, raycasting, ECS + Lua |
| Morph targets | Supported | procedural additive position/normal/tangent targets with names/defaults and per-entity live weights; Flutter Scene selects its GPU path or CPU fallback |
| Imported models and subtrees | Supported | runtime asset GLB import, host-registered `SceneModelSource` transports for downloaded/generated GLB and custom multi-file glTF importers; Lua can inventory and override named/index-addressed descendant transforms, visibility, morph weights, and inspect/select/reset `KHR_materials_variants` without reloading; generated `.fscene/.fsceneb` documents retain package resolution, stage application, material-variant switching, selective/all lazy-prefab streaming, shared templates, balanced release claims and debug hot reload through `Scene.model` |
| Animation | Supported | imported or Lua-authored reusable translation/rotation/scale/morph timelines; retained concurrent play/pause, loop, normalized weight blending, speed/reverse playback, seek/replay, definition hot reload and model hot-reload rebinding |
| Unlit and PBR materials | Supported | alpha; independent UV set/transform on every core and extension texture; emissive color/strength; normal/occlusion/lightmap intensity and RGBM; specular color/IOR; clearcoat normal scaling; sheen; diffuse/specular transmission color; volume; dispersion; iridescence; anisotropy; double-sided rendering and depth bias; ECS + Lua |
| Sprite materials and billboards | Supported | alpha/additive sprites, fades, flipbooks, velocity stretching and facing modes |
| Shadow catcher | Supported | live/baked modes, AO, softness and radial fade |
| Texture sources | Supported | async cooked assets with mip/filter/anisotropy/address policies, uniform padded atlas tiles, live named render targets, and host-registered camera/video/widget/native `TextureSource` slots |
| Custom shader/FMAT materials | Supported | asynchronous shader-bundle entries and isolated FMAT instances; Lua/ECS controls reflected float/int/vector/matrix/source-color parameters, named FMAT samplers, environment binding, opacity scheduling, culling, winding, depth bias, scene color/depth inputs, named textures, and raw std140 float blocks; FMAT raster state remains asset-authored; hosts may still override resolution |
| Directional, point, spot and area lights | Supported | ECS + Lua direction/falloff/area sizing and 8-bit channels; directional priority, caster masks, static caching, cascades, PCF/PCSS filters, face selection and contact shadows; spot shadow maps and bias controls |
| Procedural skies | Supported | gradient and physical atmosphere sources |
| Sky image-based lighting | Supported | manual, interval and continuous time-sliced rebaking, explicit Lua invalidation |
| Sky-driven sun | Supported | synchronized direction/color/intensity, cascaded and contact shadows |
| HDR/equirectangular sky assets | Supported | deduplicated async HDR/EXR/LDR equirectangular and pre-baked KTX2 registry, SH sidecars, load state/errors, skybox blur/visibility/yaw, ECS + Lua |
| Fog | Supported | linear/exponential modes, height fog and sun scattering |
| Post processing | Supported | tone mapping, parametric grading, async `.cube` LUT assets/blending, bloom, flare, vignette, chromatic aberration, grain, DOF and auto exposure |
| Antialiasing | Supported | MSAA, FXAA, SMAA and TAA settings |
| AO, SSR and GI | Supported | detailed settings, debug modes, probes, irradiance volumes, host-registered `IrradianceFieldBake` seeds, and Flutter Scene diffuse-SH evaluation/diagnostics from Lua; progressive bake stepping remains renderer-owned |
| Reflection and planar probes | Supported | local captures, refresh requests and planar reflectors |
| Multiple views/render textures | Supported | viewports, layer masks, culling planes, update policies, explicit physical sizing, material-addressable named targets, linear/nearest filters and clamp/repeat/mirror sampling, ECS + Lua; hosts can display a retained named target with `FlutterSceneAdapter.renderTextureView` |
| Instancing and LOD | Supported | mutable GPU instance batches and screen-size LOD |
| Particles | Supported | billboard and instanced-mesh particles; deterministic seeds/fixed steps/prewarming, scalar ranges/curves, color gradients, bursts, detailed point/sphere/box/cone shapes, gravity/acceleration/drag/size/color/flipbook/turbulence/rotation modules, transport controls, ECS + Lua |
| Trails and swept geometry | Supported | ribbon/tube/extrude paths and mutable trail emitters |
| Reusable scene paths | Supported | named polyline, Catmull–Rom, and cubic Bézier resources; arc-length position/sample queries and rotation-minimizing frames from Lua for patrols, platforms, cameras, cinematics, and procedural geometry |
| Line segments | Supported | disconnected GPU-expanded lines |
| Continuous polylines | Supported | native `PolylineGeometry`; screen/world width, caps, dashes, taper/colors, animated draw range, local-transform-aware `preparePolylinesForView` hook, ECS + Lua |
| Gaussian splats | Supported | registered assets, crop, SH degree, tint and antialiasing |
| World-space Flutter widgets | Supported | capture policies, input and semantic occlusion |
| 3D semantics and highlighting | Supported | projected accessibility actions and selection outline style |
| Spatial audio | Supported | sources, listener, buses, attenuation and Doppler settings |
| Rigid bodies/colliders | Supported | bodies; primitive, convex-hull, triangle-mesh, height-field and recursively compound colliders; local poses; material combine rules; velocity, forces, impulses, raycasts and sphere/oriented-box overlaps; ECS + Lua |
| Joints | Supported | fixed, spherical, revolute, prismatic and generic six-axis ECS/Lua constraints, world anchors, bases, limits and acceleration/force motors |
| Shape casts and character controller | Supported | primitive sweeps plus fixed-step kinematic move-and-slide, slopes, ground snap and autostep |
| Collision/trigger event stream | Supported | typed ECS events plus per-Lua-VM sequenced polling with contact manifolds |
| Scene raycast and pointer routing | Supported | triangle-level picking, layers, UV/barycentric data, independent pointer capture, hover/move/press/release/cancel/scroll ECS events, widget forwarding and Lua polling |
| Camera controllers | Supported | scheduled, intent-driven orbit/fly/follow components with smoothing, targeting, pan, dolly, boost and Lua control |
| Custom render passes/post effects | Supported | shader-bundle post effects plus four-stage custom passes; Lua/ECS controls frame info, std140 float blocks, depth/normals/shadow inputs, camera/shadow blocks, and layer-filtered object masks |
| Render graph capture | Supported | metadata-first one-frame capture backend; pass timings/data flow/resource metadata, opt-in snapshots, ECS resource + async documented Lua/editor API |
| Memory reporting/resource groups | Supported | named ECS/Lua ownership scopes wrap `ResourceGroup`; texture/scene claims are released deterministically, with progress, failures, force-clear, and resident-memory reports |

“Host extension” is intentional for objects that inherently contain Dart or
GPU callbacks. The portable component should name a registered capability;
the host registry owns the concrete Flutter Scene object. “Pending” means the
public Flutter Scene capability has been audited but has no complete ECS,
LuaLike documentation, adapter, and regression-test path yet.
