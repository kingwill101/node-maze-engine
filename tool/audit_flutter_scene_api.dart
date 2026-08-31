import 'dart:convert';
import 'dart:io';

const _barrels = ['scene.dart', 'physics.dart', 'audio.dart'];
const _outputPath = 'docs/flutter_scene_api.json';
const _reviewedSymbolsPath = 'tool/flutter_scene_reviewed_symbols.txt';

void main(List<String> arguments) {
  _verifyReviewGuard();
  final check = arguments.contains('--check');
  final packageRoot = _packageRoot('flutter_scene');
  final manifest = _buildManifest(packageRoot);
  final encoded = '${const JsonEncoder.withIndent('  ').convert(manifest)}\n';
  final output = File(_outputPath);

  if (check) {
    if (!output.existsSync() || output.readAsStringSync() != encoded) {
      stderr.writeln(
        'Flutter Scene API inventory is stale. Run '
        '`fvm dart run tool/audit_flutter_scene_api.dart` and review every '
        'added, removed, or reclassified public symbol.',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'Flutter Scene public API inventory is current '
      '(${manifest['symbolCount']} symbols).',
    );
    return;
  }

  output
    ..createSync(recursive: true)
    ..writeAsStringSync(encoded);
  stdout.writeln(
    'Generated $_outputPath with ${manifest['symbolCount']} public symbols.',
  );
}

void _verifyReviewGuard() {
  try {
    _exports(
      "export 'src/__unreviewed_audit_sentinel.dart' show Sentinel;",
      'scene.dart',
    );
  } on StateError catch (error) {
    if (error.toString().contains('Unreviewed Flutter Scene export')) {
      final delta = _symbolReviewDelta(
        {'barrel|source|New'},
        {'barrel|source|Old'},
      );
      if (delta.unreviewed.single == 'barrel|source|New' &&
          delta.stale.single == 'barrel|source|Old') {
        return;
      }
      throw StateError('Flutter Scene symbol review guard is not enforced.');
    }
    rethrow;
  }
  throw StateError('Flutter Scene export review guard is not enforced.');
}

Directory _packageRoot(String packageName) {
  final configFile = File('.dart_tool/package_config.json');
  if (!configFile.existsSync()) {
    throw StateError('Run `flutter pub get` before auditing package APIs.');
  }
  final config = jsonDecode(configFile.readAsStringSync()) as Map;
  final packages = config['packages'] as List;
  final package = packages.cast<Map>().firstWhere(
    (entry) => entry['name'] == packageName,
    orElse: () => throw StateError('Package $packageName is not resolved.'),
  );
  final rootUri = Uri.parse(package['rootUri'] as String);
  final resolved = rootUri.hasScheme
      ? rootUri
      : configFile.absolute.uri.resolveUri(rootUri);
  return Directory.fromUri(resolved);
}

Map<String, Object> _buildManifest(Directory packageRoot) {
  final barrels = <Map<String, Object>>[];
  final observedExports = <String>{};
  final observedSymbols = <String>{};
  final symbolCoverage = <Map<String, Object>>[];
  var symbolCount = 0;
  for (final barrel in _barrels) {
    final file = File('${packageRoot.path}/lib/$barrel');
    if (!file.existsSync()) {
      throw StateError('Flutter Scene barrel is missing: ${file.path}');
    }
    final exports = _exports(file.readAsStringSync(), barrel);
    observedExports.addAll(
      exports.map((export) => '$barrel|${export['source']}'),
    );
    for (final export in exports) {
      final source = export['source']! as String;
      final area = export['area']! as String;
      final coverage = export['coverage']! as String;
      final evidence = export['engineEvidence'];
      for (final symbol in export['symbols'] as List<String>) {
        final key = '$barrel|$source|$symbol';
        observedSymbols.add(key);
        symbolCoverage.add({
          'key': key,
          'symbol': symbol,
          'barrel': barrel,
          'source': source,
          'area': area,
          'coverage': coverage,
          if (evidence != null) 'evidenceRef': '$barrel|$source',
        });
      }
    }
    symbolCount += exports.fold<int>(
      0,
      (count, export) => count + (export['symbols'] as List).length,
    );
    barrels.add({'barrel': barrel, 'exports': exports});
  }
  final staleReviews = _reviewedExports.difference(observedExports);
  if (staleReviews.isNotEmpty) {
    throw StateError(
      'Flutter Scene reviewed exports no longer exist: '
      '${(staleReviews.toList()..sort()).join(', ')}',
    );
  }
  _verifyReviewedSymbols(observedSymbols);
  symbolCoverage.sort(
    (a, b) => (a['key'] as String).compareTo(b['key'] as String),
  );
  final coverageSummary = <String, int>{};
  for (final symbol in symbolCoverage) {
    final coverage = symbol['coverage']! as String;
    coverageSummary[coverage] = (coverageSummary[coverage] ?? 0) + 1;
  }
  final portableAreas = <String>{
    for (final barrel in barrels)
      for (final export in barrel['exports'] as List<Map<String, Object>>)
        if (export['coverage'] == 'portable') export['area']! as String,
  };
  final missingEvidence = portableAreas.difference(
    _portableAreaEvidence.keys.toSet(),
  );
  final staleEvidence = _portableAreaEvidence.keys.toSet().difference(
    portableAreas,
  );
  if (missingEvidence.isNotEmpty || staleEvidence.isNotEmpty) {
    throw StateError(
      'Flutter Scene portable evidence areas are out of sync. Missing: '
      '${missingEvidence.toList()..sort()}; stale: '
      '${staleEvidence.toList()..sort()}',
    );
  }

  final versionMatch = RegExp(r'flutter_scene-([0-9][^/]+)$')
      .firstMatch(packageRoot.path);
  return {
    'package': 'flutter_scene',
    'version': versionMatch?.group(1) ?? 'unknown',
    'generatedBy': 'tool/audit_flutter_scene_api.dart',
    'reviewPolicy': 'explicit-export-allowlist',
    'evidencePolicy': 'every-portable-and-host-extension-export-has-implementation-schema-test',
    'reviewedExportCount': observedExports.length,
    'reviewedSymbolCount': observedSymbols.length,
    'symbolCount': symbolCount,
    'symbolCoverageSummary': {
      for (final key in coverageSummary.keys.toList()..sort())
        key: coverageSummary[key]!,
    },
    'coverageLegend': {
      'portable': 'Mapped through backend-neutral ECS/Lua state or imported asset behavior.',
      'host-extension': 'Concrete Flutter, GPU, callback, widget, or backend object stays host-owned.',
      'low-level': 'Renderer implementation utility intentionally below the gameplay API.',
    },
    'barrels': barrels,
    'symbolCoverage': symbolCoverage,
  };
}

void _verifyReviewedSymbols(Set<String> observed) {
  final file = File(_reviewedSymbolsPath);
  if (!file.existsSync()) {
    throw StateError(
      'Flutter Scene symbol review lock is missing: $_reviewedSymbolsPath',
    );
  }
  final reviewed = file
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList(growable: false);
  final reviewedSet = reviewed.toSet();
  if (reviewed.length != reviewedSet.length) {
    throw StateError(
      'Flutter Scene symbol review lock contains duplicate entries: '
      '$_reviewedSymbolsPath',
    );
  }
  final delta = _symbolReviewDelta(observed, reviewedSet);
  final unreviewed = delta.unreviewed;
  final stale = delta.stale;
  if (unreviewed.isEmpty && stale.isEmpty) return;
  throw StateError(
    'Flutter Scene symbol review lock is stale. Review dependency changes '
    'symbol by symbol, then update $_reviewedSymbolsPath. '
    'Unreviewed: $unreviewed; removed: $stale',
  );
}

({List<String> unreviewed, List<String> stale}) _symbolReviewDelta(
  Set<String> observed,
  Set<String> reviewed,
) => (
  unreviewed: observed.difference(reviewed).toList()..sort(),
  stale: reviewed.difference(observed).toList()..sort(),
);

List<Map<String, Object>> _exports(String source, String barrel) {
  final directive = RegExp(
    r"export\s+'([^']+)'(?:\s+show\s+([\s\S]*?))?;",
    multiLine: true,
  );
  final exports = <Map<String, Object>>[];
  for (final match in directive.allMatches(source)) {
    final uri = match.group(1)!;
    final reviewKey = '$barrel|$uri';
    if (!_reviewedExports.contains(reviewKey)) {
      throw StateError(
        'Unreviewed Flutter Scene export `$reviewKey`. Classify its engine '
        'coverage and add it to _reviewedExports before regenerating.',
      );
    }
    final shown = match.group(2);
    if (shown == null) {
      throw StateError('$barrel exports $uri without an explicit show-list.');
    }
    final symbols =
        shown
            .split(',')
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList()
          ..sort();
    final classification = _classify(barrel, uri);
    final requiresEvidence = classification.coverage != 'low-level';
    final evidence =
        _coverageEvidence[uri] ??
        (classification.coverage == 'portable'
            ? _portableAreaEvidence[classification.area]
            : null);
    if (requiresEvidence && evidence == null) {
      throw StateError(
        '${classification.coverage} Flutter Scene export `$reviewKey` has no '
        'engine evidence.',
      );
    }
    exports.add({
      'source': uri,
      'area': classification.area,
      'coverage': classification.coverage,
      if (evidence != null)
        'engineEvidence': _verifyEvidenceSet(reviewKey, evidence),
      'symbols': symbols,
    });
  }
  exports.sort(
    (a, b) => (a['source'] as String).compareTo(b['source'] as String),
  );
  return exports;
}

// Every barrel export reviewed for the pinned Flutter Scene release. This is
// intentionally exact: a dependency update that adds a new public source must
// fail generation until its engine disposition is reviewed and added here.
const _reviewedExports = <String>{
  'scene.dart|src/ambient_occlusion.dart',
  'scene.dart|src/animation.dart',
  'scene.dart|src/asset_helpers.dart',
  'scene.dart|src/auto_exposure.dart',
  'scene.dart|src/camera.dart',
  'scene.dart|src/camera_controllers/camera_controller.dart',
  'scene.dart|src/camera_controllers/fly_camera_controller.dart',
  'scene.dart|src/camera_controllers/follow_camera_controller.dart',
  'scene.dart|src/camera_controllers/orbit_camera_controller.dart',
  'scene.dart|src/components/camera_component.dart',
  'scene.dart|src/components/component.dart',
  'scene.dart|src/components/directional_light_component.dart',
  'scene.dart|src/components/environment_volume_component.dart',
  'scene.dart|src/components/image_based_light_component.dart',
  'scene.dart|src/components/instanced_mesh_component.dart',
  'scene.dart|src/components/irradiance_volume_component.dart',
  'scene.dart|src/components/lod_component.dart',
  'scene.dart|src/components/materials_variants_component.dart',
  'scene.dart|src/components/mesh_component.dart',
  'scene.dart|src/components/mesh_particle_emitter_component.dart',
  'scene.dart|src/components/particle_emitter_component.dart',
  'scene.dart|src/components/planar_reflector_component.dart',
  'scene.dart|src/components/point_light_component.dart',
  'scene.dart|src/components/rect_area_light_component.dart',
  'scene.dart|src/components/reflection_probe_component.dart',
  'scene.dart|src/components/semantics_component.dart',
  'scene.dart|src/components/splat_component.dart',
  'scene.dart|src/components/spot_light_component.dart',
  'scene.dart|src/components/trail_component.dart',
  'scene.dart|src/components/widget_component.dart',
  'scene.dart|src/depth_of_field.dart',
  'scene.dart|src/environment_settings.dart',
  'scene.dart|src/environment_volume.dart',
  'scene.dart|src/fmat/material_registry.dart',
  'scene.dart|src/fog.dart',
  'scene.dart|src/geometry/billboard_geometry.dart',
  'scene.dart|src/geometry/geometry.dart',
  'scene.dart|src/geometry/line_segments_geometry.dart',
  'scene.dart|src/geometry/mesh_data.dart',
  'scene.dart|src/geometry/mesh_geometry.dart',
  'scene.dart|src/geometry/morph_targets.dart',
  'scene.dart|src/geometry/morphed_geometry.dart',
  'scene.dart|src/geometry/polyline_geometry.dart',
  'scene.dart|src/geometry/primitives.dart',
  'scene.dart|src/geometry/splat_geometry.dart',
  'scene.dart|src/geometry/swept_geometry.dart',
  'scene.dart|src/geometry/vertex_layout.dart',
  'scene.dart|src/global_illumination.dart',
  'scene.dart|src/god_rays.dart',
  'scene.dart|src/importer/gltf.dart',
  'scene.dart|src/importer/scene_registry.dart',
  'scene.dart|src/instanced_mesh.dart',
  'scene.dart|src/light.dart',
  'scene.dart|src/material/diffuse_sh.dart',
  'scene.dart|src/material/environment.dart',
  'scene.dart|src/material/equirect_image.dart',
  'scene.dart|src/material/exr_decoder.dart',
  'scene.dart|src/material/hdr_decoder.dart',
  'scene.dart|src/material/material.dart',
  'scene.dart|src/material/material_parameters.dart',
  'scene.dart|src/material/physically_based_material.dart',
  'scene.dart|src/material/preprocessed_material.dart',
  'scene.dart|src/material/preprocessed_sky.dart',
  'scene.dart|src/material/shader_material.dart',
  'scene.dart|src/material/shader_stage.dart',
  'scene.dart|src/material/shadow_catcher_material.dart',
  'scene.dart|src/material/sprite_material.dart',
  'scene.dart|src/material/unlit_material.dart',
  'scene.dart|src/math_extensions.dart',
  'scene.dart|src/memory_report.dart',
  'scene.dart|src/mesh.dart',
  'scene.dart|src/node.dart',
  'scene.dart|src/particles/distribution.dart',
  'scene.dart|src/particles/emitter_shape.dart',
  'scene.dart|src/particles/particle_module.dart',
  'scene.dart|src/particles/particle_storage.dart',
  'scene.dart|src/particles/particle_system.dart',
  'scene.dart|src/particles/spawner.dart',
  'scene.dart|src/post_process/color_lut.dart',
  'scene.dart|src/post_process/post_effect.dart',
  'scene.dart|src/post_process/post_process.dart',
  'scene.dart|src/raycast.dart',
  'scene.dart|src/render/custom_render_pass.dart',
  'scene.dart|src/render/env_prefilter.dart',
  'scene.dart|src/render/frame_transients.dart',
  'scene.dart|src/render/irradiance_bake.dart',
  'scene.dart|src/render/lod.dart',
  'scene.dart|src/render/object_filter.dart',
  'scene.dart|src/render/render_graph_capture.dart',
  'scene.dart|src/render/render_layers.dart',
  'scene.dart|src/render/selection_outline_pass.dart',
  'scene.dart|src/render/temporal_anti_aliasing.dart',
  'scene.dart|src/render_texture.dart',
  'scene.dart|src/render_view.dart',
  'scene.dart|src/resource_group.dart',
  'scene.dart|src/runtime_importer/gltf_resources.dart',
  'scene.dart|src/scene.dart',
  'scene.dart|src/scene_path.dart',
  'scene.dart|src/scene_pointer.dart',
  'scene.dart|src/screen_space_reflections.dart',
  'scene.dart|src/shaders.dart',
  'scene.dart|src/skin.dart',
  'scene.dart|src/sky_environment.dart',
  'scene.dart|src/sky_sources.dart',
  'scene.dart|src/skybox.dart',
  'scene.dart|src/splats/gaussian_splats.dart',
  'scene.dart|src/splats/splat_codec.dart',
  'scene.dart|src/splats/splat_data.dart',
  'scene.dart|src/sprite.dart',
  'scene.dart|src/sun_light.dart',
  'scene.dart|src/surface.dart',
  'scene.dart|src/texture/external_texture.dart',
  'scene.dart|src/texture/ktx2/ktx2.dart',
  'scene.dart|src/texture/mipmap.dart',
  'scene.dart|src/texture/texture2d.dart',
  'scene.dart|src/texture/texture_registry.dart',
  'scene.dart|src/texture_atlas.dart',
  'scene.dart|src/tone_mapping.dart',
  'scene.dart|src/widget_texture.dart',
  'scene.dart|src/widgets/camera_controls.dart',
  'scene.dart|src/widgets/declarative.dart',
  'scene.dart|src/widgets/render_texture_view.dart',
  'scene.dart|src/widgets/scene_view.dart',
  'physics.dart|package:scene/physics.dart',
  'physics.dart|src/physics/character_controller.dart',
  'physics.dart|src/physics/collider.dart',
  'physics.dart|src/physics/events.dart',
  'physics.dart|src/physics/joint.dart',
  'physics.dart|src/physics/physics_world.dart',
  'physics.dart|src/physics/queries.dart',
  'physics.dart|src/physics/rigid_body.dart',
  'audio.dart|src/audio/audio_attenuation.dart',
  'audio.dart|src/audio/audio_bus.dart',
  'audio.dart|src/audio/audio_clip.dart',
  'audio.dart|src/audio/audio_engine.dart',
  'audio.dart|src/audio/audio_listener.dart',
  'audio.dart|src/audio/audio_source.dart',
  'audio.dart|src/audio/audio_voice.dart',
  'audio.dart|src/audio/clip_audio_source.dart',
};

const _coverageEvidence = <String, List<({String path, String anchor})>>{
  'src/fmat/material_registry.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class SceneShaderMaterialRegistry',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneMaterialOptions'",
    ),
    (
      path: 'test/fscene_asset_options_test.dart',
      anchor: 'portable FMAT values honor reflected scalar and aggregate types',
    ),
  ],
  'src/material/preprocessed_material.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class SceneShaderMaterialRegistry',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: 'FmatParameterValue',
    ),
    (
      path: 'test/fscene_asset_options_test.dart',
      anchor: 'portable shader raster state maps to Flutter Scene GPU state',
    ),
  ],
  'src/material/preprocessed_sky.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class SceneShaderMaterialRegistry',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneEnvironmentOptions'",
    ),
    (
      path: 'test/render_plugin_test.dart',
      anchor:
          'scene plugin extracts an immutable backend-neutral render snapshot',
    ),
  ],
  'src/render/custom_render_pass.dart': [
    (
      path: 'lib/scene/custom_effects.dart',
      anchor: 'class SceneCustomPassSpec',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'CustomRenderPassOptions'",
    ),
    (
      path: 'test/lua_behavior_runtime_test.dart',
      anchor: 'Lua authors post effects and depth-aware custom passes',
    ),
  ],
  'src/texture/external_texture.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class SceneLiveTextureRegistry',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneTextureOptions'",
    ),
    (
      path: 'test/scene_texture_registry_test.dart',
      anchor: 'live texture slots can be replaced and removed by stable name',
    ),
  ],
  'src/texture/texture2d.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class SceneLiveTextureRegistry',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneTextureOptions'",
    ),
    (
      path: 'test/scene_texture_registry_test.dart',
      anchor: 'static texture cache distinguishes sampling policy',
    ),
  ],
  'src/widget_texture.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class SceneWidgetRegistry',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneWidgetSurfaceOptions'",
    ),
    (
      path: 'test/lua_behavior_runtime_test.dart',
      anchor: 'Lua authors widget surfaces, splats, and model variants',
    ),
  ],
  'src/widgets/camera_controls.dart': [
    (
      path: 'lib/scene/camera_plugin.dart',
      anchor: 'class SceneCameraController3d',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'CameraControllerOptions'",
    ),
    (
      path: 'test/lua_behavior_runtime_test.dart',
      anchor: 'Lua authors and drives a portable fly camera',
    ),
  ],
  'src/widgets/declarative.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'class FlutterSceneAdapter',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneMeshOptions'",
    ),
    (
      path: 'test/fscene_asset_options_test.dart',
      anchor: 'mesh transform uses either a matrix or decomposed fields',
    ),
  ],
  'src/widgets/render_texture_view.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'Widget? renderTextureView(',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneRenderViewOptions'",
    ),
    (
      path: 'test/fscene_asset_options_test.dart',
      anchor: 'named render texture views are absent until target realization',
    ),
  ],
  'src/widgets/scene_view.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'List<RenderView> views(ExtractedScene scene)',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: "name: 'SceneRendererOptions'",
    ),
    (
      path: 'test/render_plugin_test.dart',
      anchor:
          'scene plugin extracts an immutable backend-neutral render snapshot',
    ),
  ],
  'src/material/material_parameters.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'applyPortableFmatParameters',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: 'FmatParameterValue',
    ),
    (
      path: 'test/fscene_asset_options_test.dart',
      anchor: 'portable FMAT values honor reflected scalar and aggregate types',
    ),
  ],
  'src/components/materials_variants_component.dart': [
    (
      path: 'lib/scene/flutter_scene_adapter.dart',
      anchor: 'SceneModelVariantController',
    ),
    (
      path: 'lib/scripting/node_engine_lua_library.dart',
      anchor: 'SceneModelVariantState',
    ),
    (
      path: 'test/fscene_asset_options_test.dart',
      anchor: 'model material variant controller',
    ),
  ],
};

const _environmentEvidence = [
  (
    path: 'lib/scene/render_components.dart',
    anchor: 'class SceneEnvironment3d',
  ),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneEnvironmentOptions'",
  ),
  (
    path: 'test/render_plugin_test.dart',
    anchor:
        'scene plugin extracts an immutable backend-neutral render snapshot',
  ),
];
const _animationEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneAnimation3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneAnimationOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua controls imported animation clips as retained ECS state',
  ),
];
const _cameraEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneCamera3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneCameraOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors and drives a portable fly camera',
  ),
];
const _geometryEvidence = [
  (
    path: 'lib/scene/render_components.dart',
    anchor: 'class SceneProceduralMesh3d',
  ),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneProceduralMeshOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors arbitrary dynamic mesh buffers and attributes',
  ),
];
const _materialEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneMaterial3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneMaterialOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors backend-neutral scene meshes and materials',
  ),
];
const _lightEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneLight3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneLightOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors advanced Flutter Scene lights',
  ),
];
const _particleEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneParticle3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneParticleOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors instanced 3D mesh particles and transport state',
  ),
];
const _renderEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneRenderer3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneRendererOptions'",
  ),
  (
    path: 'test/render_plugin_test.dart',
    anchor:
        'scene plugin extracts an immutable backend-neutral render snapshot',
  ),
];
const _splatEvidence = [
  (path: 'lib/scene/render_components.dart', anchor: 'class SceneSplat3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'SceneSplatOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors widget surfaces, splats, and model variants',
  ),
];
const _pathEvidence = [
  (path: 'lib/scene/path_registry.dart', anchor: 'class ScenePathRegistry3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'ScenePathOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua defines and evaluates reusable Flutter Scene paths',
  ),
];
const _pointerEvidence = [
  (path: 'lib/scene/picking.dart', anchor: 'class ScenePointerEvent3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'ScenePointerEvent'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua resolves render-geometry picks to ECS entities',
  ),
];
const _physicsEvidence = [
  (path: 'lib/physics/physics_plugin.dart', anchor: 'class PhysicsBody3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'PhysicsBodyOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors and queries an ECS physics scene',
  ),
];
const _audioEvidence = [
  (path: 'lib/audio/audio_components.dart', anchor: 'class AudioSource3d'),
  (
    path: 'lib/scripting/node_engine_lua_library.dart',
    anchor: "name: 'AudioSourceOptions'",
  ),
  (
    path: 'test/lua_behavior_runtime_test.dart',
    anchor: 'Lua authors spatial audio sources, listeners, and buses',
  ),
];

const _portableAreaEvidence = <String, List<({String path, String anchor})>>{
  'ambient-occlusion': _environmentEvidence,
  'animation': _animationEvidence,
  'audio': _audioEvidence,
  'auto-exposure': _environmentEvidence,
  'camera': _cameraEvidence,
  'camera_controllers': _cameraEvidence,
  'components': _renderEvidence,
  'depth-of-field': _environmentEvidence,
  'environment-settings': _environmentEvidence,
  'environment-volume': _environmentEvidence,
  'fog': _environmentEvidence,
  'geometry': _geometryEvidence,
  'global-illumination': _environmentEvidence,
  'god-rays': _environmentEvidence,
  'importer': _animationEvidence,
  'instanced-mesh': _geometryEvidence,
  'light': _lightEvidence,
  'material': _materialEvidence,
  'math-extensions': _geometryEvidence,
  'memory-report': _renderEvidence,
  'mesh': _geometryEvidence,
  'node': _animationEvidence,
  'particles': _particleEvidence,
  'physics': _physicsEvidence,
  'post_process': _environmentEvidence,
  'raycast': _pointerEvidence,
  'render': _renderEvidence,
  'render-texture': _renderEvidence,
  'render-view': _renderEvidence,
  'resource-group': _renderEvidence,
  'runtime_importer': _animationEvidence,
  'scene': _animationEvidence,
  'scene-path': _pathEvidence,
  'scene-pointer': _pointerEvidence,
  'screen-space-reflections': _environmentEvidence,
  'skin': _animationEvidence,
  'sky-environment': _environmentEvidence,
  'sky-sources': _environmentEvidence,
  'skybox': _environmentEvidence,
  'splats': _splatEvidence,
  'sprite': _geometryEvidence,
  'sun-light': _lightEvidence,
  'texture': _materialEvidence,
  'texture-atlas': _geometryEvidence,
  'tone-mapping': _environmentEvidence,
};

Map<String, String> _verifyEvidence(({String path, String anchor}) evidence) {
  final file = File(evidence.path);
  if (!file.existsSync() ||
      !file.readAsStringSync().contains(evidence.anchor)) {
    throw StateError(
      'Flutter Scene coverage evidence is stale: '
      '${evidence.path} no longer contains "${evidence.anchor}".',
    );
  }
  return {'path': evidence.path, 'anchor': evidence.anchor};
}

List<Map<String, String>> _verifyEvidenceSet(
  String reviewKey,
  List<({String path, String anchor})> evidence,
) {
  final paths = evidence.map((item) => item.path).toSet();
  final hasImplementation = paths.any(
    (path) => path.startsWith('lib/') && !path.startsWith('lib/scripting/'),
  );
  final hasSchema = paths.any((path) => path.startsWith('lib/scripting/'));
  final hasTest = paths.any((path) => path.startsWith('test/'));
  if (paths.length != evidence.length ||
      !hasImplementation ||
      !hasSchema ||
      !hasTest) {
    throw StateError(
      'Flutter Scene evidence for `$reviewKey` must use distinct engine '
      'implementation, Lua/editor schema, and regression-test files.',
    );
  }
  return [for (final item in evidence) _verifyEvidence(item)];
}

({String area, String coverage}) _classify(String barrel, String uri) {
  if (barrel == 'physics.dart') {
    return (area: 'physics', coverage: 'portable');
  }
  if (barrel == 'audio.dart') {
    return (area: 'audio', coverage: 'portable');
  }

  const lowLevel = {
    'src/asset_helpers.dart',
    'src/material/diffuse_sh.dart',
    'src/material/equirect_image.dart',
    'src/material/exr_decoder.dart',
    'src/material/hdr_decoder.dart',
    'src/render/frame_transients.dart',
    'src/shaders.dart',
    'src/surface.dart',
    'src/texture/mipmap.dart',
  };
  const hostExtension = {
    'src/fmat/material_registry.dart',
    'src/material/preprocessed_material.dart',
    'src/material/preprocessed_sky.dart',
    'src/render/custom_render_pass.dart',
    'src/texture/external_texture.dart',
    'src/texture/texture2d.dart',
    'src/widget_texture.dart',
    'src/widgets/camera_controls.dart',
    'src/widgets/declarative.dart',
    'src/widgets/render_texture_view.dart',
    'src/widgets/scene_view.dart',
  };
  final coverage = lowLevel.contains(uri)
      ? 'low-level'
      : hostExtension.contains(uri)
      ? 'host-extension'
      : 'portable';
  final segments = uri.replaceFirst('src/', '').split('/');
  final area = segments.length > 1
      ? segments.first
      : segments.single.replaceFirst('.dart', '').replaceAll('_', '-');
  return (area: area, coverage: coverage);
}
