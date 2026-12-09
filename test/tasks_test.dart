import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';

int _isolatedAnswer() => 42;

Future<void> _waitForApply<T>(EcsTaskHandle<T> handle) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (handle.status == EcsTaskStatus.awaitingApply || handle.isTerminal) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  throw StateError('Task did not reach the apply boundary');
}

void main() {
  test('task results mutate the world only at the polling boundary', () async {
    final context = EngineContext();
    final pool = EcsTaskPool(context);
    final entity = context.world.create();
    final worker = Completer<int>();
    final handle = pool.spawn<int>(
      'load score',
      (_) => worker.future,
      apply: (context, value) => context.world.add(entity, _Score(value)),
    );

    worker.complete(7);
    await _waitForApply(handle);
    expect(context.world.has<_Score>(entity), isFalse);

    expect(pool.poll(), 1);
    expect(context.world.get<_Score>(entity).value, 7);
    expect(await handle.result, 7);
    expect(handle.status, EcsTaskStatus.succeeded);
    expect(
      context.events.read(EventReader<EcsTaskCompleted>()).single.id,
      handle.id,
    );
  });

  test('failed apply rolls back world changes and reports failure', () async {
    final context = EngineContext();
    final pool = EcsTaskPool(context);
    final entity = context.world.create();
    final handle = pool.spawn<int>(
      'invalid commit',
      (_) => 9,
      apply: (context, value) {
        context.world.add(entity, _Score(value));
        throw StateError('reject result');
      },
    );
    final failure = expectLater(handle.result, throwsStateError);
    await _waitForApply(handle);

    pool.poll();

    await failure;
    expect(context.world.has<_Score>(entity), isFalse);
    expect(handle.status, EcsTaskStatus.failed);
    expect(
      context.events.read(EventReader<EcsTaskFailed>()).single.label,
      'invalid commit',
    );
  });

  test('cancellation suppresses queued and completed work', () async {
    final context = EngineContext();
    final pool = EcsTaskPool(context, maxConcurrent: 1);
    final blocker = Completer<void>();
    final first = pool.spawn<void>('blocker', (_) => blocker.future);
    final second = pool.spawn<int>('queued', (_) => 2);
    final cancelled = expectLater(
      second.result,
      throwsA(isA<EcsTaskCancelledException>()),
    );

    expect(second.status, EcsTaskStatus.queued);
    expect(second.cancel('not needed'), isTrue);
    await cancelled;
    expect(second.status, EcsTaskStatus.cancelled);

    blocker.complete();
    await _waitForApply(first);
    pool.poll();
    await first.result;
  });

  test('entity scopes discard results after their owner despawns', () async {
    final context = EngineContext();
    final pool = EcsTaskPool(context);
    final owner = context.world.create();
    final scope = pool.createScope('level chunk', entity: owner);
    final worker = Completer<int>();
    final handle = pool.spawn<int>(
      'chunk mesh',
      (_) => worker.future,
      scope: scope,
      apply: (_, _) => fail('stale scoped result was applied'),
    );
    final cancelled = expectLater(
      handle.result,
      throwsA(isA<EcsTaskCancelledException>()),
    );

    context.world.destroy(owner);
    worker.complete(1);
    await _waitForApply(handle);
    pool.poll();

    await cancelled;
    expect(handle.status, EcsTaskStatus.cancelled);
  });

  test('sendable work runs through the isolate execution path', () async {
    final context = EngineContext();
    final pool = EcsTaskPool(context);
    final handle = pool.spawnIsolate<int>('pathfinding', _isolatedAnswer);

    await _waitForApply(handle);
    pool.poll();

    expect(await handle.result, 42);
    expect(pool.tasks.single.isolate, isTrue);
  });

  test('asset completion returns through the task apply boundary', () async {
    final context = EngineContext();
    final assets = AssetServer(
      context.events,
      source: MemoryAssetSource({'story.txt': utf8.encode('moon gate')}),
    )..registerLoader(const TextAssetLoader());
    context.resources.insert(assets);
    final pool = EcsTaskPool(context);
    final entity = context.world.create();
    final handle = pool.trackAsset<TextAsset>(
      'asset completion',
      assets.load<TextAsset>('story.txt'),
      apply: (context, value) =>
          context.world.add(entity, _AssetName(value.text)),
    );

    await _waitForApply(handle);
    pool.poll();

    expect(context.world.get<_AssetName>(entity).value, 'moon gate');
  });

  test(
    'async task plugin polls completions during the first schedule',
    () async {
      final app = GameApp()..addPlugin(const AsyncTaskPlugin());
      final entity = app.context.world.create();
      final handle = app.context.resources.get<EcsTaskPool>().spawn<int>(
        'plugin result',
        (_) => 5,
        apply: (context, value) => context.world.add(entity, _Score(value)),
      );
      await _waitForApply(handle);

      app.update(1 / 60);

      expect(app.context.world.get<_Score>(entity).value, 5);
      await app.dispose();
    },
  );
}

class _Score {
  const _Score(this.value);

  final int value;
}

class _AssetName {
  const _AssetName(this.value);

  final String value;
}
