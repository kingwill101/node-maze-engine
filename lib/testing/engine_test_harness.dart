import '../engine/app.dart';
import '../engine/core_plugins.dart';
import '../engine/context.dart';
import '../engine/entity.dart';
import '../engine/schedule.dart';
import '../engine/world.dart';
import '../scripting/lua_behavior_runtime.dart';

/// A deterministic, renderer-free harness for consumer game and plugin tests.
final class EngineTestHarness {
  EngineTestHarness({
    GameApp? app,
    this.frameDelta = 1 / 60,
    bool withInput = true,
    int rollbackCapacity = 120,
  }) : app = app ?? GameApp(fixedDelta: frameDelta),
       _rollbackCapacity = rollbackCapacity {
    if (!frameDelta.isFinite || frameDelta <= 0) {
      throw ArgumentError.value(frameDelta, 'frameDelta', 'must be positive');
    }
    if (withInput &&
        !this.app.context.resources.contains<ButtonInput<String>>()) {
      if (this.app.isStarted) {
        throw StateError(
          'Cannot install test input into an already-started GameApp',
        );
      }
      this.app.addPlugin(const InputPlugin());
    }
    snapshots = WorldSnapshotHistory(
      this.app.context.world,
      capacity: rollbackCapacity,
    );
  }

  final GameApp app;
  final double frameDelta;
  final int _rollbackCapacity;
  late final WorldSnapshotHistory snapshots;
  int frame = 0;

  World get world => app.context.world;
  EngineContext get context => app.context;
  int get rollbackCapacity => _rollbackCapacity;

  Entity spawn([Iterable<Object> components = const []]) =>
      world.create(components);

  List<Entity> spawnBatch(Iterable<Iterable<Object>> bundles) =>
      world.createBatch(bundles);

  /// Advances a complete application frame using a deterministic delta.
  void step([double? delta]) {
    app.update(delta ?? frameDelta);
    frame++;
  }

  void stepFrames(int count, {double? delta}) {
    if (count < 0) {
      throw ArgumentError.value(count, 'count', 'must not be negative');
    }
    for (var index = 0; index < count; index++) {
      step(delta);
    }
  }

  /// Runs exactly one schedule and flushes its deferred commands.
  void runSchedule(ScheduleKey schedule, {double? delta}) =>
      app.runSchedule(schedule, delta ?? frameDelta);

  WorldSnapshot checkpoint({WorldSnapshotCloner? cloneComponent}) =>
      snapshots.capture(frame, cloneComponent: cloneComponent);

  void rollbackTo(int targetFrame) {
    snapshots.rollbackTo(targetFrame);
    frame = targetFrame;
  }

  /// Applies held/released buttons and analog axes before the next step.
  void scriptInput({
    Iterable<String> press = const [],
    Iterable<String> release = const [],
    Map<String, double> axes = const {},
    Iterable<String> clearAxes = const [],
  }) {
    final buttons = context.resources.get<ButtonInput<String>>();
    final axisInput = context.resources.get<AxisInput<String>>();
    for (final button in press) {
      buttons.press(button);
    }
    for (final button in release) {
      buttons.release(button);
    }
    for (final entry in axes.entries) {
      axisInput.set(entry.key, entry.value);
    }
    for (final axis in clearAxes) {
      axisInput.remove(axis);
    }
  }

  /// Captures a deterministic structural signature for assertions or goldens.
  EngineWorldSignature signature() {
    final entities = world.entities.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return EngineWorldSignature(
      entityComponents: <int, List<String>>{
        for (final entity in entities)
          entity.id: <String>[
            ...world.componentTypes(entity).map((type) => type.toString()),
            ...world.runtimeComponentKeys(entity).map((key) => key.toString()),
          ]..sort(),
      },
      archetypes: world.archetypes
          .map(
            (value) =>
                '${value.id}:${value.entityCount}:'
                '${(value.componentKeys.map((key) => key.toString()).toList()..sort()).join(',')}',
          )
          .toList(growable: false),
      relationCount: world.relationCount,
      changeTick: world.changeTick,
    );
  }

  void requireSignature(EngineWorldSignature expected) {
    final actual = signature();
    if (actual != expected) {
      throw StateError(
        'World signature mismatch.\nExpected: $expected\nActual:   $actual',
      );
    }
  }

  /// Creates and loads an isolated Lua VM against this harness's ECS context.
  Future<LuaBehaviorRuntime> loadLua(
    String source, {
    int randomSeed = 0,
    Entity? player,
    Map<String, String> modules = const {},
    String? scriptPath,
  }) async {
    final runtime = LuaBehaviorRuntime(
      context,
      player: player,
      randomSeed: randomSeed,
    );
    for (final entry in modules.entries) {
      runtime.registerModule(entry.key, entry.value);
    }
    await runtime.load(source, scriptPath: scriptPath);
    return runtime;
  }

  Future<void> dispose() async => app.dispose();
}

/// Immutable structural world state used by [EngineTestHarness].
final class EngineWorldSignature {
  EngineWorldSignature({
    required Map<int, List<String>> entityComponents,
    required List<String> archetypes,
    required this.relationCount,
    required this.changeTick,
  }) : entityComponents = Map<int, List<String>>.unmodifiable({
         for (final entry in entityComponents.entries)
           entry.key: List<String>.unmodifiable(entry.value),
       }),
       archetypes = List<String>.unmodifiable(archetypes);

  final Map<int, List<String>> entityComponents;
  final List<String> archetypes;
  final int relationCount;
  final int changeTick;

  @override
  bool operator ==(Object other) =>
      other is EngineWorldSignature &&
      _mapsEqual(entityComponents, other.entityComponents) &&
      _listsEqual(archetypes, other.archetypes) &&
      relationCount == other.relationCount &&
      changeTick == other.changeTick;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(
      entityComponents.entries.map(
        (e) => Object.hash(e.key, Object.hashAll(e.value)),
      ),
    ),
    Object.hashAll(archetypes),
    relationCount,
    changeTick,
  );

  @override
  String toString() =>
      'EngineWorldSignature(entities: $entityComponents, archetypes: $archetypes, '
      'relations: $relationCount, tick: $changeTick)';
}

bool _listsEqual<T>(List<T> first, List<T> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}

bool _mapsEqual<K, V>(Map<K, List<V>> first, Map<K, List<V>> second) {
  if (first.length != second.length) return false;
  for (final entry in first.entries) {
    final other = second[entry.key];
    if (other == null || !_listsEqual(entry.value, other)) return false;
  }
  return true;
}
