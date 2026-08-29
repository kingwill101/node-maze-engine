import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

void main() {
  test('typed asset handles deduplicate loads and expose load state', () async {
    final source = MemoryAssetSource({
      'assets/story.txt': utf8.encode('moon gate'),
    });
    final app = GameApp()..addPlugin(AssetPlugin(source: source));
    final assets = app.context.resources.get<AssetServer>();
    final events = <AssetEvent<TextAsset>>[];
    app.context.events.on<AssetEvent<TextAsset>>(events.add);

    final first = assets.load<TextAsset>('assets/./story.txt');
    final duplicate = assets.load<TextAsset>('assets/story.txt');

    expect(duplicate, first);
    expect(assets.state(first), AssetLoadState.loading);
    expect((await assets.wait(first)).text, 'moon gate');
    expect(assets.state(first), AssetLoadState.loaded);
    expect(assets.get(first)?.text, 'moon gate');
    expect(events.single.kind, AssetEventKind.loaded);
    await app.dispose();
  });

  test('reload preserves handles and emits modified event', () async {
    final source = MemoryAssetSource({'dialogue.lua': utf8.encode('return 1')});
    final app = GameApp()..addPlugin(AssetPlugin(source: source));
    final assets = app.context.resources.get<AssetServer>();
    final events = <AssetEvent<TextAsset>>[];
    app.context.events.on<AssetEvent<TextAsset>>(events.add);
    final handle = assets.load<TextAsset>('dialogue.lua');
    await assets.wait(handle);

    source.assets['dialogue.lua'] = utf8.encode('return 2');
    await assets.reloadPath('dialogue.lua');

    expect(assets.get(handle)?.text, 'return 2');
    expect(events.map((event) => event.kind), [
      AssetEventKind.loaded,
      AssetEventKind.modified,
    ]);
    await app.dispose();
  });

  test('dependencies can be loaded through an asset load context', () async {
    final source = MemoryAssetSource({
      'chapter.txt': utf8.encode('chapter one'),
      'campaign.ref': utf8.encode('chapter.txt'),
    });
    final app = GameApp()..addPlugin(AssetPlugin(source: source));
    final assets = app.context.resources.get<AssetServer>()
      ..registerLoader(const _ReferenceLoader());

    final campaign = assets.load<_ReferenceAsset>('campaign.ref');
    expect((await assets.wait(campaign)).value, 'chapter one');
    expect(assets.handles<TextAsset>(), hasLength(1));
    await app.dispose();
  });

  test('failed loads retain their error and emit failure', () async {
    final app = GameApp()..addPlugin(AssetPlugin(source: MemoryAssetSource()));
    final assets = app.context.resources.get<AssetServer>();
    final events = <AssetEvent<TextAsset>>[];
    app.context.events.on<AssetEvent<TextAsset>>(events.add);
    final handle = assets.load<TextAsset>('missing.txt');

    await expectLater(assets.wait(handle), throwsStateError);
    expect(assets.state(handle), AssetLoadState.failed);
    expect(assets.error(handle), isA<StateError>());
    expect(events.single.kind, AssetEventKind.failed);
    await app.dispose();
  });
}

class _ReferenceAsset {
  const _ReferenceAsset(this.value);
  final String value;
}

class _ReferenceLoader implements AssetLoader<_ReferenceAsset> {
  const _ReferenceLoader();

  @override
  bool canLoad(String path) => path.endsWith('.ref');

  @override
  Future<_ReferenceAsset> load(String path, AssetLoadContext context) async {
    final dependencyPath = utf8.decode(await context.read(path));
    final dependency = context.load<TextAsset>(dependencyPath);
    return _ReferenceAsset((await context.wait(dependency)).text);
  }
}
