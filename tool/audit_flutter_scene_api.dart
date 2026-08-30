import 'dart:convert';
import 'dart:io';

const _barrels = ['scene.dart', 'physics.dart', 'audio.dart'];
const _outputPath = 'docs/flutter_scene_api.json';

void main(List<String> arguments) {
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
  var symbolCount = 0;
  for (final barrel in _barrels) {
    final file = File('${packageRoot.path}/lib/$barrel');
    if (!file.existsSync()) {
      throw StateError('Flutter Scene barrel is missing: ${file.path}');
    }
    final exports = _exports(file.readAsStringSync(), barrel);
    symbolCount += exports.fold<int>(
      0,
      (count, export) => count + (export['symbols'] as List).length,
    );
    barrels.add({'barrel': barrel, 'exports': exports});
  }

  final versionMatch = RegExp(r'flutter_scene-([0-9][^/]+)$')
      .firstMatch(packageRoot.path);
  return {
    'package': 'flutter_scene',
    'version': versionMatch?.group(1) ?? 'unknown',
    'generatedBy': 'tool/audit_flutter_scene_api.dart',
    'symbolCount': symbolCount,
    'coverageLegend': {
      'portable': 'Mapped through backend-neutral ECS/Lua state or imported asset behavior.',
      'host-extension': 'Concrete Flutter, GPU, callback, widget, or backend object stays host-owned.',
      'low-level': 'Renderer implementation utility intentionally below the gameplay API.',
    },
    'barrels': barrels,
  };
}

List<Map<String, Object>> _exports(String source, String barrel) {
  final directive = RegExp(
    r"export\s+'([^']+)'(?:\s+show\s+([\s\S]*?))?;",
    multiLine: true,
  );
  final exports = <Map<String, Object>>[];
  for (final match in directive.allMatches(source)) {
    final uri = match.group(1)!;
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
    exports.add({
      'source': uri,
      'area': classification.area,
      'coverage': classification.coverage,
      if (_coverageEvidence[uri] case final evidence?)
        'engineEvidence': [for (final item in evidence) _verifyEvidence(item)],
      'symbols': symbols,
    });
  }
  exports.sort(
    (a, b) => (a['source'] as String).compareTo(b['source'] as String),
  );
  return exports;
}

const _coverageEvidence = <String, List<({String path, String anchor})>>{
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
