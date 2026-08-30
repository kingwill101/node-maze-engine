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

  test('every public LibraryBuilder function has editor metadata', () {
    final runtime = LuaBehaviorRuntime(EngineContext());
    final metadata =
        jsonDecode(runtime.renderLuaApiJson()) as Map<String, Object?>;
    final libraries = (metadata['libraries'] as List<Object?>)
        .cast<Map<String, Object?>>();

    for (final library in libraries.where(
      (library) => library['name'] != 'base',
    )) {
      final functions = (library['functions'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        functions,
        isNotEmpty,
        reason: '${library['name']} must expose documented Lua functions.',
      );
      for (final function in functions) {
        final qualifiedName = function['qualifiedName'];
        expect(
          (function['summary'] as String?)?.trim(),
          isNotEmpty,
          reason: '$qualifiedName needs a FunctionDoc summary.',
        );
        for (final parameter
            in (function['params'] as List<Object?>)
                .cast<Map<String, Object?>>()) {
          expect(
            (parameter['type'] as String?)?.trim(),
            isNotEmpty,
            reason:
                '$qualifiedName parameter ${parameter['name']} needs a type.',
          );
          expect(
            (parameter['description'] as String?)?.trim(),
            isNotEmpty,
            reason:
                '$qualifiedName parameter ${parameter['name']} needs editor help.',
          );
        }
      }
    }
  });
}
