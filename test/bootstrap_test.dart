import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test(
    'bootstrap installs configurable standard services and game plugins',
    () {
      final source = MemoryAssetSource();
      final scheduler = LuaBehaviorScheduler();
      final app = createNodeApp(
        assetSource: source,
        luaScheduler: scheduler,
        input: false,
        luaFixedAfter: const {'game.physics'},
        plugins: const [_ExamplePlugin()],
      );

      expect(
        app.plugins,
        containsAll(<String>{
          'node.assets',
          'node.lua_behavior',
          'node.scene_render',
          'test.game',
        }),
      );
      expect(app.plugins, isNot(contains('node.input')));
      expect(app.context.resources.get<AssetServer>().source, same(source));
      expect(
        app.context.resources.get<LuaBehaviorScheduler>(),
        same(scheduler),
      );
      expect(app.pluginOrder.last, 'test.game');
    },
  );

  test('Flutter bundle asset source returns the exact byte window', () async {
    final source = FlutterBundleAssetSource(
      bundle: _TestBundle(Uint8List.fromList([10, 20, 30, 40])),
    );

    expect(await source.read('demo.bin'), [20, 30]);
  });
}

class _ExamplePlugin implements GamePlugin {
  const _ExamplePlugin();

  @override
  String get name => 'test.game';

  @override
  void build(GameApp app) {}
}

class _TestBundle extends CachingAssetBundle {
  _TestBundle(this.bytes);

  final Uint8List bytes;

  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(bytes, 1, 3);
}
