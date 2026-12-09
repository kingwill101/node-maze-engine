import 'app.dart';
import 'entity.dart';
import 'memory.dart';
import 'plugin.dart';
import 'schedule.dart';
import 'time.dart';
import 'world.dart';

/// Read-only snapshot of one entity for inspectors and remote editor hosts.
final class EntityInspection {
  const EntityInspection({
    required this.entity,
    required this.location,
    required this.components,
    required this.memoryOwner,
  });

  final Entity entity;
  final WorldEntityLocation location;
  final Map<Object, Object?> components;
  final WorldMemoryOwner? memoryOwner;
}

/// Read-only snapshot of one installed resource.
final class ResourceInspection {
  const ResourceInspection({required this.type, required this.value});

  final Type type;
  final Object value;
}

/// Portable query description suitable for UI controls and JSON transports.
final class EditorQuery {
  const EditorQuery({
    this.withKeys = const <Object>{},
    this.anyKeys = const <Object>{},
    this.withoutKeys = const <Object>{},
    this.limit = 200,
  });

  final Set<Object> withKeys;
  final Set<Object> anyKeys;
  final Set<Object> withoutKeys;
  final int limit;
}

final class QueryInspection {
  const QueryInspection({
    required this.query,
    required this.entities,
    required this.truncated,
  });

  final EditorQuery query;
  final List<EntityInspection> entities;
  final bool truncated;
}

final class ScheduleGraphNode {
  const ScheduleGraphNode({
    required this.id,
    required this.order,
    required this.batch,
    required this.access,
    required this.sets,
  });

  final String id;
  final int order;
  final int batch;
  final SystemAccess access;
  final Set<String> sets;
}

final class ScheduleGraphEdge {
  const ScheduleGraphEdge(this.from, this.to);

  final String from;
  final String to;
}

/// UI-ready compiled schedule graph including concurrency layers.
final class ScheduleGraphInspection {
  const ScheduleGraphInspection({
    required this.schedule,
    required this.nodes,
    required this.edges,
    required this.ambiguities,
  });

  final String schedule;
  final List<ScheduleGraphNode> nodes;
  final List<ScheduleGraphEdge> edges;
  final List<SystemAmbiguity> ambiguities;
}

/// An editor-created rewind point. Resource state is intentionally not cloned.
final class EditorFrameCheckpoint {
  const EditorFrameCheckpoint._({
    required this.sequence,
    required this.label,
    required this.snapshot,
  });

  final int sequence;
  final String label;
  final WorldSnapshot snapshot;
}

/// Engine-level debugging surface shared by Flutter, web and remote editors.
///
/// It contains no widgets: hosts can render the same immutable inspections in
/// DevTools, an in-game overlay, or a browser editor without engine coupling.
final class EditorSession {
  EditorSession(this.app, {this.maxCheckpoints = 120}) {
    if (maxCheckpoints < 1) {
      throw ArgumentError.value(
        maxCheckpoints,
        'maxCheckpoints',
        'must be positive',
      );
    }
  }

  final GameApp app;
  final int maxCheckpoints;
  final List<EditorFrameCheckpoint> _checkpoints = [];
  int _nextCheckpoint = 1;

  List<EditorFrameCheckpoint> get checkpoints =>
      List<EditorFrameCheckpoint>.unmodifiable(_checkpoints);
  List<WorldCommandRecord> get commandHistory =>
      app.context.world.commandHistory;
  List<String> get pendingCommands => app.context.world.pendingCommandNames;

  EntityInspection? inspectEntity(Entity entity) {
    final world = app.context.world;
    final location = world.locationOf(entity);
    if (location == null) return null;
    return EntityInspection(
      entity: entity,
      location: location,
      components: world.componentValues(entity),
      memoryOwner: world.memoryOwnerOf(entity),
    );
  }

  List<EntityInspection> inspectEntities({int limit = 500}) {
    if (limit < 0) throw ArgumentError.value(limit, 'limit');
    final ids = app.context.world.entities.toList()..sort();
    return List<EntityInspection>.unmodifiable(
      ids.take(limit).map(inspectEntity).whereType<EntityInspection>(),
    );
  }

  List<ResourceInspection> inspectResources() {
    final resources = app.context.resources;
    final result = <ResourceInspection>[
      for (final type in resources.types)
        ResourceInspection(type: type, value: resources.getType(type)),
    ]..sort((a, b) => a.type.toString().compareTo(b.type.toString()));
    return List<ResourceInspection>.unmodifiable(result);
  }

  QueryInspection inspectQuery(EditorQuery query) {
    if (query.limit < 0) throw ArgumentError.value(query.limit, 'query.limit');
    final world = app.context.world;
    final matches = world
        .queryComponentKeys(
          withKeys: query.withKeys,
          anyKeys: query.anyKeys,
          withoutKeys: query.withoutKeys,
        )
        .toList();
    final truncated = matches.length > query.limit;
    return QueryInspection(
      query: query,
      entities: List<EntityInspection>.unmodifiable(
        matches
            .take(query.limit)
            .map(inspectEntity)
            .whereType<EntityInspection>(),
      ),
      truncated: truncated,
    );
  }

  /// Atomically applies component replacements/removals from a live editor.
  void editEntity(
    Entity entity, {
    Map<Object, Object?> upsert = const {},
    Iterable<Object> remove = const [],
    WorldSnapshotCloner? cloneComponent,
  }) {
    app.context.world.transaction<void>(
      (world) =>
          world.patchComponentKeys(entity, upsert: upsert, remove: remove),
      cloneComponent: cloneComponent,
    );
  }

  ScheduleGraphInspection inspectSchedule(ScheduleKey key) {
    final schedule = app.schedules.get(key);
    final plan = schedule.compile();
    final systems = schedule.systems.toList();
    final ids = <SystemConfig, String>{};
    for (var index = 0; index < systems.length; index++) {
      final config = systems[index];
      ids[config] = config.label ?? '${config.system.runtimeType}#$index';
    }
    final batches = <SystemConfig, int>{};
    for (var batch = 0; batch < plan.batches.length; batch++) {
      for (final system in plan.batches[batch]) {
        batches[system] = batch;
      }
    }
    final byLabel = <String, SystemConfig>{
      for (final system in systems) ?system.label: system,
    };
    final bySet = <String, List<SystemConfig>>{};
    for (final system in systems) {
      for (final set in system.inSets) {
        (bySet[set] ??= []).add(system);
      }
    }
    final edges = <(String, String)>{};
    void connect(SystemConfig from, SystemConfig to) {
      if (!identical(from, to)) edges.add((ids[from]!, ids[to]!));
    }

    for (final system in systems) {
      for (final target in system.before) {
        final direct = byLabel[target];
        if (direct != null) connect(system, direct);
        for (final member in bySet[target] ?? const <SystemConfig>[]) {
          connect(system, member);
        }
      }
      for (final dependency in system.after) {
        final direct = byLabel[dependency];
        if (direct != null) connect(direct, system);
        for (final member in bySet[dependency] ?? const <SystemConfig>[]) {
          connect(member, system);
        }
      }
    }
    for (final set in schedule.sets) {
      for (final target in set.before) {
        for (final from in bySet[set.name] ?? const <SystemConfig>[]) {
          for (final to in bySet[target] ?? const <SystemConfig>[]) {
            connect(from, to);
          }
        }
      }
      for (final dependency in set.after) {
        for (final from in bySet[dependency] ?? const <SystemConfig>[]) {
          for (final to in bySet[set.name] ?? const <SystemConfig>[]) {
            connect(from, to);
          }
        }
      }
    }
    return ScheduleGraphInspection(
      schedule: key.name,
      nodes: List<ScheduleGraphNode>.unmodifiable([
        for (var order = 0; order < plan.ordered.length; order++)
          ScheduleGraphNode(
            id: ids[plan.ordered[order]]!,
            order: order,
            batch: batches[plan.ordered[order]]!,
            access: plan.ordered[order].access,
            sets: plan.ordered[order].inSets,
          ),
      ]),
      edges: List<ScheduleGraphEdge>.unmodifiable(
        edges.map((edge) => ScheduleGraphEdge(edge.$1, edge.$2)),
      ),
      ambiguities: plan.ambiguities,
    );
  }

  EditorFrameCheckpoint capture({
    String label = 'checkpoint',
    WorldSnapshotCloner? cloneComponent,
  }) {
    final checkpoint = EditorFrameCheckpoint._(
      sequence: _nextCheckpoint++,
      label: label,
      snapshot: app.context.world.captureSnapshot(
        cloneComponent: cloneComponent,
      ),
    );
    _checkpoints.add(checkpoint);
    if (_checkpoints.length > maxCheckpoints) {
      _checkpoints.removeRange(0, _checkpoints.length - maxCheckpoints);
    }
    return checkpoint;
  }

  /// Captures the world and advances exactly one host frame while paused.
  EditorFrameCheckpoint stepFrame({
    double? delta,
    WorldSnapshotCloner? cloneComponent,
  }) {
    final checkpoint = capture(
      label: 'before frame ${_nextCheckpoint - 1}',
      cloneComponent: cloneComponent,
    );
    final time = app.context.resources.get<TimeControl>();
    final paused = time.paused;
    time.resume();
    try {
      app.update(delta ?? app.fixedDelta);
    } finally {
      if (paused) time.pause();
    }
    return checkpoint;
  }

  /// Restores a retained checkpoint and discards newer timeline branches.
  void rewind(EditorFrameCheckpoint checkpoint) {
    final index = _checkpoints.indexWhere(
      (candidate) => candidate.sequence == checkpoint.sequence,
    );
    if (index < 0) throw StateError('Editor checkpoint is no longer retained');
    app.context.world.restoreSnapshot(checkpoint.snapshot);
    if (index + 1 < _checkpoints.length) {
      _checkpoints.removeRange(index + 1, _checkpoints.length);
    }
  }

  void clearHistory() {
    _checkpoints.clear();
    app.context.world.clearCommandHistory();
  }
}

/// Opt-in plugin installing the backend-neutral editor session.
final class EditorPlugin implements GamePlugin {
  const EditorPlugin({this.maxCheckpoints = 120});

  final int maxCheckpoints;

  @override
  String get name => 'node.editor';

  @override
  void build(GameApp app) {
    app.insertResource(EditorSession(app, maxCheckpoints: maxCheckpoints));
  }
}
