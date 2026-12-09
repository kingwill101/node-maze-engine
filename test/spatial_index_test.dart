import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/spatial_index.dart';

final class Position2 {
  Position2(this.x, this.y);
  double x;
  double y;
}

SpatialBounds2 positionBounds(Position2 value) =>
    SpatialBounds2.point(value.x, value.y);

void main() {
  test('bounds queries deduplicate multi-cell entities and order ids', () {
    final grid = SpatialHashGrid<Object>(cellSize: 10);
    const later = Entity(9);
    const earlier = Entity(2);
    grid.upsert(later, SpatialBounds2(minX: -5, minY: -5, maxX: 15, maxY: 15));
    grid.upsert(earlier, SpatialBounds2.point(-2, -2));

    expect(
      grid.queryBounds(
        SpatialBounds2(minX: -10, minY: -10, maxX: 20, maxY: 20),
      ),
      [earlier, later],
    );
    expect(grid.diagnostics.cellReferences, 10);
  });

  test('radius queries use exact bounds distance rather than square only', () {
    final grid = SpatialHashGrid<Object>(cellSize: 4);
    grid.upsert(const Entity(1), SpatialBounds2.point(3, 4));
    grid.upsert(const Entity(2), SpatialBounds2.point(4, 4));
    grid.upsert(
      const Entity(3),
      SpatialBounds2(minX: 4.5, minY: -.5, maxX: 6, maxY: .5),
    );

    expect(grid.queryRadius(SpatialPoint2.xy(0, 0), 5), const [
      Entity(1),
      Entity(3),
    ]);
    expect(grid.interestAround(SpatialPoint2.xy(0, 0), 5), const [
      Entity(1),
      Entity(3),
    ]);
  });

  test('nearest sorts by distance then stable entity id', () {
    final grid = SpatialHashGrid<Object>();
    grid.upsert(const Entity(8), SpatialBounds2.point(1, 0));
    grid.upsert(const Entity(3), SpatialBounds2.point(-1, 0));
    grid.upsert(const Entity(4), SpatialBounds2.point(10, 0));

    expect(grid.nearest(SpatialPoint2.xy(0, 0), limit: 2), const [
      Entity(3),
      Entity(8),
    ]);
    expect(grid.nearest(SpatialPoint2.xy(0, 0), limit: 5, maxRadius: 2), const [
      Entity(3),
      Entity(8),
    ]);
  });

  test('ECS system tracks moves, component removal, and despawn', () {
    final app = GameApp(fixedDelta: .1)
      ..addPlugin(
        SpatialIndexPlugin<Position2>(cellSize: 2, boundsOf: positionBounds),
      );
    final world = app.context.world;
    final entity = world.create([Position2(0, 0)]);
    app.update(.1);
    final grid = app.context.resources.get<SpatialHashGrid<Position2>>();
    expect(grid.queryRadius(SpatialPoint2.xy(0, 0), .1), [entity]);

    final position = world.getMut<Position2>(entity)..x = 8;
    expect(position.x, 8);
    app.update(.1);
    expect(grid.queryRadius(SpatialPoint2.xy(0, 0), .1), isEmpty);
    expect(grid.queryRadius(SpatialPoint2.xy(8, 0), .1), [entity]);

    world.remove<Position2>(entity);
    app.update(.1);
    expect(grid.contains(entity), isFalse);
    world.add(entity, Position2(2, 2));
    app.update(.1);
    expect(grid.contains(entity), isTrue);
    world.destroy(entity);
    app.update(.1);
    expect(grid.contains(entity), isFalse);
  });

  test('ECS index rebuilds after world rollback rewinds its change tick', () {
    final app = GameApp(fixedDelta: .1)
      ..addPlugin(SpatialIndexPlugin<Position2>(boundsOf: positionBounds));
    final world = app.context.world;
    final entity = world.create([Position2(1, 1)]);
    final snapshot = world.captureSnapshot(
      cloneComponent: (_, value) =>
          value is Position2 ? Position2(value.x, value.y) : value,
    );
    app.update(.1);
    world.getMut<Position2>(entity).x = 50;
    app.update(.1);
    final grid = app.context.resources.get<SpatialHashGrid<Position2>>();
    expect(grid.boundsOf(entity)?.minX, 50);

    world.restoreSnapshot(snapshot);
    app.update(.1);

    expect(grid.boundsOf(entity)?.minX, 1);
    expect(world.validateStorage().entities, 1);
  });

  test('multiple component indexes coexist as typed resources', () {
    final app = GameApp()
      ..addPlugin(SpatialIndexPlugin<Position2>(boundsOf: positionBounds))
      ..addPlugin(
        SpatialIndexPlugin<_TargetPosition>(
          boundsOf: (value) => SpatialBounds2.point(value.x, value.y),
        ),
      );
    app.start();
    expect(
      app.context.resources.contains<SpatialHashGrid<Position2>>(),
      isTrue,
    );
    expect(
      app.context.resources.contains<SpatialHashGrid<_TargetPosition>>(),
      isTrue,
    );
  });
}

final class _TargetPosition {
  _TargetPosition(this.x, this.y);
  final double x;
  final double y;
}
