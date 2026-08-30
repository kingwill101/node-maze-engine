import 'dart:io';

import 'package:node/engine/context.dart';
import 'package:node/scripting/lua_behavior_runtime.dart';

void main(List<String> arguments) {
  final check = arguments.contains('--check');
  final runtime = LuaBehaviorRuntime(EngineContext());
  final output = Directory('docs/lua')..createSync(recursive: true);
  final generated = <String, String>{
    '${output.path}/node_engine.lua': runtime
        .renderLuaLanguageServerAnnotations(),
    '${output.path}/node_engine.json': runtime.renderLuaApiJson(),
  };

  if (check) {
    final stale = <String>[];
    for (final entry in generated.entries) {
      final file = File(entry.key);
      if (!file.existsSync() || file.readAsStringSync() != entry.value) {
        stale.add(entry.key);
      }
    }
    if (stale.isNotEmpty) {
      stderr.writeln(
        'Lua editor metadata is stale: ${stale.join(', ')}\n'
        'Run `fvm dart run tool/generate_lua_api_docs.dart` and commit the result.',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln('Lua API metadata is current.');
    return;
  }

  for (final entry in generated.entries) {
    File(entry.key).writeAsStringSync(entry.value);
  }
  stdout.writeln('Generated Lua API metadata in ${output.path}.');
}
