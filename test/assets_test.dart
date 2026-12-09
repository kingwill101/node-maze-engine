import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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
    final chapter = assets.handles<TextAsset>().single;
    expect(assets.dependencies(campaign).single.id, chapter.id);
    expect(assets.dependencies(campaign).single.path, 'chapter.txt');
    expect(assets.dependents(chapter).single.id, campaign.id);
    expect(assets.dependents(chapter).single.path, 'campaign.ref');

    source.assets['chapter.txt'] = utf8.encode('chapter two');
    await assets.reloadPath('chapter.txt');
    expect(assets.get(campaign)?.value, 'chapter two');
    await app.dispose();
  });

  test('asset dependency cycles fail instead of deadlocking', () async {
    final source = MemoryAssetSource({
      'a.cycle': utf8.encode('b.cycle'),
      'b.cycle': utf8.encode('a.cycle'),
    });
    final app = GameApp()..addPlugin(AssetPlugin(source: source));
    final assets = app.context.resources.get<AssetServer>()
      ..registerLoader(const _CyclicLoader());

    final handle = assets.load<_CyclicAsset>('a.cycle');
    await expectLater(
      assets.wait(handle),
      throwsA(
        predicate(
          (error) => error.toString().contains('Asset dependency cycle'),
        ),
      ),
    );
    await app.dispose();
  });

  test(
    'recursive state waits for dependencies not awaited by loaders',
    () async {
      final childBytes = Completer<Uint8List>();
      final app = GameApp()
        ..addPlugin(
          AssetPlugin(
            source: CallbackAssetSource((path) {
              if (path == 'bundle.lazy') return utf8.encode('child.txt');
              return childBytes.future;
            }),
          ),
        );
      final assets = app.context.resources.get<AssetServer>()
        ..registerLoader(const _LazyReferenceLoader());
      final bundle = assets.load<_LazyReferenceAsset>('bundle.lazy');

      await assets.wait(bundle);
      expect(assets.state(bundle), AssetLoadState.loaded);
      expect(assets.recursiveState(bundle), AssetLoadState.loading);
      final recursivelyLoaded = assets.waitRecursive(bundle);
      childBytes.complete(Uint8List.fromList(utf8.encode('ready')));

      expect((await recursivelyLoaded).dependencyPath, 'child.txt');
      expect(assets.recursiveState(bundle), AssetLoadState.loaded);
      await app.dispose();
    },
  );

  test(
    'load groups track heterogeneous recursive assets and live additions',
    () async {
      final childBytes = Completer<Uint8List>();
      final app = GameApp()
        ..addPlugin(
          AssetPlugin(
            source: CallbackAssetSource((path) {
              if (path == 'bundle.lazy') return utf8.encode('child.txt');
              if (path == 'mesh.bin') return Uint8List.fromList([1, 2, 3]);
              if (path == 'late.bin') return Uint8List.fromList([4, 5, 6]);
              return childBytes.future;
            }),
          ),
        );
      final assets = app.context.resources.get<AssetServer>()
        ..registerLoader(const _LazyReferenceLoader());
      final bundle = assets.load<_LazyReferenceAsset>('bundle.lazy');
      final mesh = assets.load<BinaryAsset>('mesh.bin');
      final group = assets.createGroup()
        ..add(bundle)
        ..add(mesh);

      await assets.wait(bundle);
      await assets.wait(mesh);
      expect(group.members.map((member) => member.path), [
        'bundle.lazy',
        'mesh.bin',
      ]);
      expect(group.progress.total, 3);
      expect(group.progress.loaded, 2);
      expect(group.progress.loading, 1);
      expect(group.progress.state, AssetLoadState.loading);

      final completed = group.wait();
      final late = assets.load<BinaryAsset>('late.bin');
      group.add(late);
      childBytes.complete(Uint8List.fromList(utf8.encode('ready')));
      await completed;

      expect(group.progress.total, 4);
      expect(group.progress.loaded, 4);
      expect(group.progress.fraction, 1);
      expect(group.progress.state, AssetLoadState.loaded);

      await assets.remove(mesh);
      expect(group.members.map((member) => member.path), [
        'bundle.lazy',
        'mesh.bin',
        'late.bin',
      ]);
      expect(group.progress.notLoaded, 1);
      expect(group.progress.state, AssetLoadState.notLoaded);
      await app.dispose();
    },
  );

  test('retention scopes protect dependency graphs until collection', () async {
    final source = MemoryAssetSource({
      'chapter.txt': utf8.encode('chapter one'),
      'campaign.ref': utf8.encode('chapter.txt'),
      'orphan.txt': utf8.encode('unused'),
    });
    final app = GameApp()..addPlugin(AssetPlugin(source: source));
    final assets = app.context.resources.get<AssetServer>()
      ..registerLoader(const _ReferenceLoader());
    final campaign = assets.load<_ReferenceAsset>('campaign.ref');
    final orphan = assets.load<TextAsset>('orphan.txt');
    await Future.wait([assets.wait(campaign), assets.wait(orphan)]);
    final firstOwner = assets.createRetentionScope(label: 'level')
      ..retain(campaign)
      ..retain(campaign);
    final secondOwner = assets.createRetentionScope(label: 'inspector')
      ..retain(campaign);

    final firstCollection = await assets.collectUnused();
    expect(firstCollection.removed.map((asset) => asset.path), ['orphan.txt']);
    expect(firstCollection.retained, 2);
    expect(firstOwner.length, 1);
    expect(secondOwner.members.single.path, 'campaign.ref');

    firstOwner.release();
    final sharedCollection = await assets.collectUnused();
    expect(sharedCollection.removed, isEmpty);
    expect(sharedCollection.retained, 2);

    expect(secondOwner.unretain(campaign), isTrue);
    final finalCollection = await assets.collectUnused();
    expect(finalCollection.removed.map((asset) => asset.path), [
      'campaign.ref',
      'chapter.txt',
    ]);
    expect(finalCollection.retained, 0);
    expect(assets.state(campaign), AssetLoadState.notLoaded);
    secondOwner.release();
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

  test(
    'removing an in-flight asset cancels waiters and suppresses load',
    () async {
      final bytes = Completer<Uint8List>();
      final app = GameApp()
        ..addPlugin(
          AssetPlugin(source: CallbackAssetSource((_) => bytes.future)),
        );
      final assets = app.context.resources.get<AssetServer>();
      final events = <AssetEvent<TextAsset>>[];
      app.context.events.on<AssetEvent<TextAsset>>(events.add);
      final handle = assets.load<TextAsset>('pending.txt');
      final pending = assets.wait(handle);
      final cancelled = expectLater(
        pending,
        throwsA(isA<AssetLoadCancelledException>()),
      );

      await assets.remove(handle);
      await cancelled;
      bytes.complete(Uint8List.fromList(utf8.encode('too late')));
      await Future<void>.delayed(Duration.zero);

      expect(assets.state(handle), AssetLoadState.notLoaded);
      expect(events.map((event) => event.kind), [AssetEventKind.removed]);
      await app.dispose();
    },
  );

  test('overlapping reloads share one in-flight generation', () async {
    var reads = 0;
    final reloadBytes = Completer<Uint8List>();
    final app = GameApp()
      ..addPlugin(
        AssetPlugin(
          source: CallbackAssetSource((_) {
            reads++;
            if (reads == 1) return utf8.encode('first');
            return reloadBytes.future;
          }),
        ),
      );
    final assets = app.context.resources.get<AssetServer>();
    final events = <AssetEvent<TextAsset>>[];
    app.context.events.on<AssetEvent<TextAsset>>(events.add);
    final handle = assets.load<TextAsset>('dialogue.txt');
    await assets.wait(handle);

    final firstReload = assets.reload(handle);
    final secondReload = assets.reloadPath('dialogue.txt');
    expect(reads, 2);
    reloadBytes.complete(Uint8List.fromList(utf8.encode('second')));

    expect((await firstReload).text, 'second');
    await secondReload;
    expect(assets.get(handle)?.text, 'second');
    expect(events.map((event) => event.kind), [
      AssetEventKind.loaded,
      AssetEventKind.modified,
    ]);
    await app.dispose();
  });

  test('failed hot reload preserves the last usable asset', () async {
    var fail = false;
    final app = GameApp()
      ..addPlugin(
        AssetPlugin(
          source: CallbackAssetSource((_) {
            if (fail) throw StateError('invalid edit');
            return utf8.encode('stable');
          }),
        ),
      );
    final assets = app.context.resources.get<AssetServer>();
    final handle = assets.load<TextAsset>('reload.txt');
    expect((await assets.wait(handle)).text, 'stable');

    fail = true;
    await expectLater(assets.reload(handle), throwsStateError);

    expect(assets.state(handle), AssetLoadState.loaded);
    expect(assets.error(handle), isNull);
    expect(assets.get(handle)?.text, 'stable');
    await app.dispose();
  });

  test(
    'manual replacement supersedes an in-flight loader generation',
    () async {
      final loaderBytes = Completer<Uint8List>();
      final app = GameApp()
        ..addPlugin(
          AssetPlugin(source: CallbackAssetSource((_) => loaderBytes.future)),
        );
      final assets = app.context.resources.get<AssetServer>();
      final events = <AssetEvent<TextAsset>>[];
      app.context.events.on<AssetEvent<TextAsset>>(events.add);
      final handle = assets.load<TextAsset>('replace.txt');
      final pending = assets.wait(handle);

      final replacement = assets.add(
        const TextAsset('replacement'),
        label: 'replace.txt',
      );
      expect(replacement, handle);
      expect((await pending).text, 'replacement');
      loaderBytes.complete(Uint8List.fromList(utf8.encode('stale loader')));
      await Future<void>.delayed(Duration.zero);

      expect(assets.get(handle)?.text, 'replacement');
      expect(events.map((event) => event.kind), [AssetEventKind.modified]);
      await app.dispose();
    },
  );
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

class _CyclicAsset {
  const _CyclicAsset();
}

class _CyclicLoader implements AssetLoader<_CyclicAsset> {
  const _CyclicLoader();

  @override
  bool canLoad(String path) => path.endsWith('.cycle');

  @override
  Future<_CyclicAsset> load(String path, AssetLoadContext context) async {
    final dependencyPath = utf8.decode(await context.read(path));
    final dependency = context.load<_CyclicAsset>(dependencyPath);
    await context.wait(dependency);
    return const _CyclicAsset();
  }
}

class _LazyReferenceAsset {
  const _LazyReferenceAsset(this.dependencyPath);
  final String dependencyPath;
}

class _LazyReferenceLoader implements AssetLoader<_LazyReferenceAsset> {
  const _LazyReferenceLoader();

  @override
  bool canLoad(String path) => path.endsWith('.lazy');

  @override
  Future<_LazyReferenceAsset> load(
    String path,
    AssetLoadContext context,
  ) async {
    final dependencyPath = utf8.decode(await context.read(path));
    context.load<TextAsset>(dependencyPath);
    return _LazyReferenceAsset(dependencyPath);
  }
}
