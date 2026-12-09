import 'dart:math' as math;

import 'app.dart';
import 'entity.dart';
import 'plugin.dart';
import 'schedule.dart';
import 'system.dart';
import 'world.dart';

/// A finite point in an indexed two-dimensional simulation plane.
extension type const SpatialPoint2(({double x, double y}) value) {
  SpatialPoint2.xy(double x, double y) : this((x: x, y: y));
  double get x => value.x;
  double get y => value.y;
}

/// Axis-aligned bounds used by [SpatialHashGrid].
final class SpatialBounds2 {
  SpatialBounds2({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  }) {
    if (![minX, minY, maxX, maxY].every((value) => value.isFinite)) {
      throw ArgumentError('Spatial bounds must be finite');
    }
    if (minX > maxX || minY > maxY) {
      throw ArgumentError('Spatial bounds minimum must not exceed maximum');
    }
  }

  factory SpatialBounds2.point(double x, double y) =>
      SpatialBounds2(minX: x, minY: y, maxX: x, maxY: y);

  factory SpatialBounds2.centered({
    required double x,
    required double y,
    required double halfWidth,
    required double halfHeight,
  }) {
    if (halfWidth < 0 || halfHeight < 0) {
      throw ArgumentError('Spatial half extents must not be negative');
    }
    return SpatialBounds2(
      minX: x - halfWidth,
      minY: y - halfHeight,
      maxX: x + halfWidth,
      maxY: y + halfHeight,
    );
  }

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  bool intersects(SpatialBounds2 other) =>
      minX <= other.maxX &&
      maxX >= other.minX &&
      minY <= other.maxY &&
      maxY >= other.minY;

  double distanceSquaredTo(SpatialPoint2 point) {
    final dx = point.x < minX
        ? minX - point.x
        : point.x > maxX
        ? point.x - maxX
        : 0.0;
    final dy = point.y < minY
        ? minY - point.y
        : point.y > maxY
        ? point.y - maxY
        : 0.0;
    return dx * dx + dy * dy;
  }
}

typedef _SpatialCell = ({int x, int y});

/// Diagnostics for the current spatial hash allocation.
final class SpatialIndexDiagnostics {
  const SpatialIndexDiagnostics({
    required this.entities,
    required this.occupiedCells,
    required this.cellReferences,
    required this.cellSize,
  });

  final int entities;
  final int occupiedCells;
  final int cellReferences;
  final double cellSize;
}

/// Generic broad-phase ECS index for proximity and interest-management work.
///
/// Entities spanning multiple cells are stored in each cell and deduplicated
/// during queries. Results are ordered by entity id for deterministic systems.
final class SpatialHashGrid<C extends Object> {
  SpatialHashGrid({this.cellSize = 8}) {
    if (!cellSize.isFinite || cellSize <= 0) {
      throw ArgumentError.value(cellSize, 'cellSize', 'must be positive');
    }
  }

  final double cellSize;
  final Map<Entity, SpatialBounds2> _bounds = {};
  final Map<Entity, Set<_SpatialCell>> _entityCells = {};
  final Map<_SpatialCell, Set<Entity>> _cells = {};

  int get length => _bounds.length;
  bool contains(Entity entity) => _bounds.containsKey(entity);
  SpatialBounds2? boundsOf(Entity entity) => _bounds[entity];

  SpatialIndexDiagnostics get diagnostics => SpatialIndexDiagnostics(
    entities: _bounds.length,
    occupiedCells: _cells.length,
    cellReferences: _cells.values.fold(0, (total, cell) => total + cell.length),
    cellSize: cellSize,
  );

  void upsert(Entity entity, SpatialBounds2 bounds) {
    remove(entity);
    final cells = _cellsFor(bounds).toSet();
    _bounds[entity] = bounds;
    _entityCells[entity] = cells;
    for (final cell in cells) {
      (_cells[cell] ??= <Entity>{}).add(entity);
    }
  }

  bool remove(Entity entity) {
    final cells = _entityCells.remove(entity);
    final existed = _bounds.remove(entity) != null;
    if (cells == null) return existed;
    for (final cell in cells) {
      final bucket = _cells[cell];
      bucket?.remove(entity);
      if (bucket?.isEmpty ?? false) _cells.remove(cell);
    }
    return existed;
  }

  void clear() {
    _bounds.clear();
    _entityCells.clear();
    _cells.clear();
  }

  List<Entity> queryBounds(SpatialBounds2 area) {
    final candidates = <Entity>{};
    for (final cell in _cellsFor(area)) {
      candidates.addAll(_cells[cell] ?? const <Entity>{});
    }
    final result = <Entity>[
      for (final entity in candidates)
        if (_bounds[entity]!.intersects(area)) entity,
    ]..sort((a, b) => a.id.compareTo(b.id));
    return List<Entity>.unmodifiable(result);
  }

  List<Entity> queryRadius(SpatialPoint2 center, double radius) {
    if (!radius.isFinite || radius < 0) {
      throw ArgumentError.value(radius, 'radius', 'must not be negative');
    }
    final radiusSquared = radius * radius;
    final candidates = queryBounds(
      SpatialBounds2.centered(
        x: center.x,
        y: center.y,
        halfWidth: radius,
        halfHeight: radius,
      ),
    );
    return List<Entity>.unmodifiable(<Entity>[
      for (final entity in candidates)
        if (_bounds[entity]!.distanceSquaredTo(center) <= radiusSquared) entity,
    ]);
  }

  /// Returns the closest indexed entities, then entity id for equal distances.
  List<Entity> nearest(
    SpatialPoint2 point, {
    int limit = 1,
    double? maxRadius,
  }) {
    if (limit < 0) {
      throw ArgumentError.value(limit, 'limit', 'must not be negative');
    }
    if (limit == 0 || _bounds.isEmpty) return const <Entity>[];
    if (maxRadius != null && (!maxRadius.isFinite || maxRadius < 0)) {
      throw ArgumentError.value(maxRadius, 'maxRadius', 'must not be negative');
    }
    final maxDistanceSquared = maxRadius == null
        ? double.infinity
        : maxRadius * maxRadius;
    final ranked =
        <({Entity entity, double distance})>[
          for (final entry in _bounds.entries)
            if (entry.value.distanceSquaredTo(point) <= maxDistanceSquared)
              (
                entity: entry.key,
                distance: entry.value.distanceSquaredTo(point),
              ),
        ]..sort((a, b) {
          final distance = a.distance.compareTo(b.distance);
          return distance != 0 ? distance : a.entity.id.compareTo(b.entity.id);
        });
    return List<Entity>.unmodifiable(
      ranked.take(math.min(limit, ranked.length)).map((entry) => entry.entity),
    );
  }

  /// Alias describing the common networking/streaming use of a radius query.
  List<Entity> interestAround(SpatialPoint2 center, double radius) =>
      queryRadius(center, radius);

  Iterable<_SpatialCell> _cellsFor(SpatialBounds2 bounds) sync* {
    final minCellX = (bounds.minX / cellSize).floor();
    final maxCellX = (bounds.maxX / cellSize).floor();
    final minCellY = (bounds.minY / cellSize).floor();
    final maxCellY = (bounds.maxY / cellSize).floor();
    for (var x = minCellX; x <= maxCellX; x++) {
      for (var y = minCellY; y <= maxCellY; y++) {
        yield (x: x, y: y);
      }
    }
  }
}

typedef SpatialBoundsMapper<C extends Object> = SpatialBounds2 Function(
  C value,
);

/// Maintains a [SpatialHashGrid] from one native ECS component type.
final class SpatialIndexSystem<C extends Object> implements EngineSystem {
  SpatialIndexSystem(this.index, this.boundsOf);

  final SpatialHashGrid<C> index;
  final SpatialBoundsMapper<C> boundsOf;
  final ComponentChangeCursor<C> _cursor = ComponentChangeCursor<C>();

  void rebuild(World world) {
    index.clear();
    for (final (entity, component) in world.query<C>()) {
      index.upsert(entity, boundsOf(component));
    }
    _cursor.reset();
    world.readChanges(_cursor);
  }

  @override
  void update(EngineContext context, double deltaSeconds) {
    final world = context.world;
    if (world.changeTick < _cursor.tick) {
      rebuild(world);
      return;
    }
    final changes = world.readChanges(_cursor);
    if (changes.missedRemovals > 0) {
      rebuild(world);
      return;
    }
    for (final entity in changes.removed) {
      index.remove(entity);
    }
    for (final (entity, component) in changes.changed) {
      index.upsert(entity, boundsOf(component));
    }
  }
}

/// Installs an automatically maintained spatial grid as an ECS resource.
final class SpatialIndexPlugin<C extends Object> implements GamePlugin {
  SpatialIndexPlugin({
    required this.boundsOf,
    this.cellSize = 8,
    this.schedule = ScheduleLabel.fixedPostUpdate,
    this.label,
  });

  final SpatialBoundsMapper<C> boundsOf;
  final double cellSize;
  final ScheduleLabel schedule;
  final String? label;

  @override
  String get name => 'node.spatial_index.$C';

  @override
  void build(GameApp app) {
    if (app.context.resources.contains<SpatialHashGrid<C>>()) {
      throw StateError('A SpatialHashGrid<$C> resource is already installed');
    }
    final index = SpatialHashGrid<C>(cellSize: cellSize);
    app
      ..insertResource(index)
      ..addSystem(
        schedule,
        SpatialIndexSystem<C>(index, boundsOf),
        label: label ?? 'spatial_index.$C',
        access: SystemAccess(
          reads: <String>{'$C'},
          resourceWrites: <String>{'SpatialHashGrid<$C>'},
        ),
      );
  }
}
