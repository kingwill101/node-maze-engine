import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/editor.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/system.dart';
import 'package:node/engine/time.dart';
import 'package:node/engine/world.dart';

final class _Position {
  const _Position(this.x);
  final int x;
}

final class _Velocity {
  const _Velocity(this.x);
  final int x;
}

final class _Marker {
  const _Marker();
}

final class _IncrementPosition implements EngineSystem {
  const _IncrementPosition();

  @override
  void update(EngineContext context, double deltaSeconds) {
    for (final (entity, value) in context.world.query<_Position>()) {
      context.world.add(entity, _Position(value.x + 1));
    }
  }
}

final class _Noop implements EngineSystem {
  const _Noop();

  @override
  void update(EngineContext context, double deltaSeconds) {}
}

void main() {
  test('editor inspects entities, resources, and mixed query filters', () {
    final app = GameApp()..addPlugin(const EditorPlugin());
    final first = app.context.world.create([
      const _Position(2),
      const _Velocity(1),
    ]);
    app.context.world.create([const _Position(8), const _Marker()]);
    final editor = app.context.resources.get<EditorSession>();

    final entity = editor.inspectEntity(first)!;
    expect(entity.components[_Position], const TypeMatcher<_Position>());
    expect(entity.components[_Velocity], const TypeMatcher<_Velocity>());
    expect(
      editor.inspectResources().map((item) => item.type),
      contains(Schedules),
    );

    final query = editor.inspectQuery(
      const EditorQuery(withKeys: {_Position}, withoutKeys: {_Marker}),
    );
    expect(query.entities.map((item) => item.entity), [first]);
    expect(query.truncated, isFalse);
  });

  test('live edits are atomic and support replace, add, and remove', () {
    final app = GameApp()..addPlugin(const EditorPlugin());
    final entity = app.context.world.create([const _Position(1)]);
    final editor = app.context.resources.get<EditorSession>();

    editor.editEntity(
      entity,
      upsert: {_Position: const _Position(9), _Velocity: const _Velocity(3)},
    );
    expect(app.context.world.get<_Position>(entity).x, 9);
    expect(app.context.world.get<_Velocity>(entity).x, 3);

    editor.editEntity(entity, remove: {_Velocity});
    expect(app.context.world.has<_Velocity>(entity), isFalse);
  });

  test('schedule inspection exposes ordering edges and execution batches', () {
    final app = GameApp()
      ..addPlugin(const EditorPlugin())
      ..addSystem(
        ScheduleLabel.update,
        const _Noop(),
        label: 'read',
        before: {'write'},
        access: const SystemAccess(reads: {'position'}),
      )
      ..addSystem(
        ScheduleLabel.update,
        const _Noop(),
        label: 'write',
        access: const SystemAccess(writes: {'position'}),
      );
    final graph = app.context.resources.get<EditorSession>().inspectSchedule(
      ScheduleLabel.update,
    );

    expect(graph.nodes.map((node) => node.id), ['read', 'write']);
    expect(graph.nodes.map((node) => node.batch), [0, 1]);
    expect(
      graph.edges.any((edge) => edge.from == 'read' && edge.to == 'write'),
      isTrue,
    );
  });

  test('command history retains outcomes and obeys its bound', () {
    final world = World(maxCommandHistory: 2);
    world.defer((_) {}, name: 'first');
    world.defer(
      (_) => throw StateError('recoverable'),
      name: 'second',
      onError: (_) => CommandErrorDirective.continueFlushing,
    );
    world.defer((_) {}, name: 'third');
    expect(world.pendingCommandNames, ['first', 'second', 'third']);

    world.flush();

    expect(world.commandHistory.map((entry) => entry.name), [
      'second',
      'third',
    ]);
    expect(world.commandHistory.first.status, WorldCommandStatus.continued);
    expect(world.commandHistory.first.error, isA<StateError>());
    expect(world.commandHistory.last.status, WorldCommandStatus.succeeded);
  });

  test('paused editor single-step can rewind its world checkpoint', () {
    final app = GameApp()
      ..addPlugin(const EditorPlugin(maxCheckpoints: 2))
      ..addSystem(
        ScheduleLabel.update,
        const _IncrementPosition(),
        label: 'increment',
      );
    final entity = app.context.world.create([const _Position(0)]);
    final editor = app.context.resources.get<EditorSession>();
    final time = app.context.resources.get<TimeControl>()..pause();

    final checkpoint = editor.stepFrame();
    expect(app.context.world.get<_Position>(entity).x, 1);
    expect(time.paused, isTrue);

    editor.rewind(checkpoint);
    expect(app.context.world.get<_Position>(entity).x, 0);
  });
}
