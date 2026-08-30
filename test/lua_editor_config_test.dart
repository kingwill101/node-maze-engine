import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/runtime.dart';
import 'package:node/scripting/lua_behavior_runtime.dart';

void main() {
  test('LuaLS indexes every LibraryBuilder namespace', () {
    final runtime = LuaBehaviorRuntime(EngineContext());
    final metadata =
        jsonDecode(runtime.renderLuaApiJson()) as Map<String, Object?>;
    final libraries = (metadata['libraries'] as List<Object?>)
        .cast<Map<String, Object?>>()
        .map((library) => library['name']! as String)
        .where((name) => name != 'base')
        .toSet();
    final config = jsonDecode(
      File('.luarc.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final globals = (config['diagnostics.globals'] as List<Object?>)
        .cast<String>()
        .toSet();

    expect(
      globals,
      containsAll(libraries),
      reason:
          'Every public LuaLike Library must be discoverable by Lua Language '
          'Server. Add new LibraryBuilder namespaces to .luarc.json.',
    );
  });
}
