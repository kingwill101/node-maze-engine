import 'dart:io';

import 'package:flutter_lualike/hooks.dart';
import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    // lualike_hooks 0.2.1 does not create nested output directories before
    // writing bytecode. Mirror them here so packaged game modules compile.
    final luaOutput = input.packageRoot.resolve('build/lua/');
    for (final sourcePath in const ['assets/lua/', 'assets/games/']) {
      final sourceRoot = input.packageRoot.resolve(sourcePath);
      final sourceDirectory = Directory.fromUri(sourceRoot);
      if (!await sourceDirectory.exists()) continue;
      await for (final entry in sourceDirectory.list(recursive: true)) {
        if (entry is! Directory) continue;
        final relative = entry.uri.path.substring(sourceRoot.path.length);
        await Directory.fromUri(luaOutput.resolve(relative))
            .create(recursive: true);
      }
    }
    const lua = LuaBuilder(
      sources: ['assets/lua/', 'assets/games/'],
      mode: CompileMode.bytecode,
      outputDirName: 'lua',
    );
    await lua.run(input: input, output: output, logger: null);

    // flutter_scene:init:start
    // Import .glb and .fscene sources under assets/, loadable by source path
    // with loadScene (and hot-reloadable). A no-op when there are no scenes.
    buildScenes(buildInput: input, buildOutput: output);
    // Compile .fmat materials under assets/, loadable by source path with
    // loadFmatMaterial (and hot-reloadable). A no-op when there are none.
    await buildMaterials(buildInput: input, buildOutput: output);
    // flutter_scene:init:end
  });
}
