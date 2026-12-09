import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/node_engine.dart';
import 'package:lantern_below/expedition.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GameApp app;
  late ExpeditionState state;
  setUp(() async {
    app = await createLanternBelow(
      File('assets/first_descent.lua').readAsStringSync(),
    );
    state = app.context.resources.get<ExpeditionState>()..active = true;
  });
  tearDown(() async => app.dispose());
  test('movement keys follow the camera screen directions', () {
    final pose = app.context.world.get<LocalTransform>(state.camera);
    final rotation = pose.rotation.asRotationMatrix();
    final view = realizeSceneCameraViewMatrix(
      position: pose.translation,
      forward: rotation.transform(Vector3(0, 0, 1)),
      up: rotation.transform(Vector3(0, 1, 0)),
    );
    final buttons = app.context.resources.get<ButtonInput<String>>();
    for (final (key, axis, sign) in [
      ('KeyA', 0, -1),
      ('ArrowLeft', 0, -1),
      ('KeyD', 0, 1),
      ('ArrowRight', 0, 1),
      ('KeyW', 1, 1),
      ('ArrowUp', 1, 1),
      ('KeyS', 1, -1),
      ('ArrowDown', 1, -1),
    ]) {
      final before = Vector3(state.x, 0, state.z);
      buttons.press(key);
      app.update(1 / 60);
      buttons.releaseAll();
      final screenDelta = view.rotate3(Vector3(state.x, 0, state.z) - before);
      expect(screenDelta[axis] * sign, greaterThan(0), reason: key);
    }
  });
  test('Lua level builds a valid world and sealed garden', () {
    expect(state.level.seeds.length, 3);
    expect(app.context.world.validateStorage().entities, greaterThan(100));
    expect(state.level.walkable(16, 10, false), false);
    expect(state.level.walkable(16, 10, true), true);
  });
  test('seeds become permanent only after returning and planting', () {
    final seed = state.level.seeds.first;
    state.x = seed.x;
    state.z = seed.z;
    const ExpeditionSystem().interact(state);
    expect(state.carried, {seed.id});
    expect(state.progress.planted, isEmpty);
    state.x = state.level.startX;
    state.z = state.level.startZ;
    const ExpeditionSystem().interact(state);
    expect(state.carried, isEmpty);
    expect(state.progress.planted, {seed.id});
    expect(GardenProgress.decode(state.progress.encode()).planted, {seed.id});
  });
  test('light exhaustion rescues player and restores unbanked seeds', () {
    state.carried.add('whisper');
    state.x = 16;
    state.z = 17;
    state.charge = .001;
    app.update(1 / 60);
    expect(state.atHome, true);
    expect(state.carried, isEmpty);
    expect(state.charge, state.level.capacity);
    expect(app.context.world.validateStorage().entities, greaterThan(100));
  });
  test('sun lock rejects insufficient charge and saves its opened state', () {
    state.x = state.level.relayX;
    state.z = state.level.relayZ;
    state.charge = 24;
    const ExpeditionSystem().interact(state);
    expect(state.progress.gateOpen, false);
    state.charge = 50;
    const ExpeditionSystem().interact(state);
    expect(state.progress.gateOpen, true);
    expect(state.charge, 25);
    expect(GardenProgress.decode(state.progress.encode()).gateOpen, true);
  });
  test('all seeds can be planted to finish and malformed saves recover', () {
    for (final seed in state.level.seeds) {
      state.x = seed.x;
      state.z = seed.z;
      const ExpeditionSystem().interact(state);
    }
    state.x = state.level.startX;
    state.z = state.level.startZ;
    const ExpeditionSystem().interact(state);
    expect(state.won, true);
    expect(GardenProgress.decode('{broken').planted, isEmpty);
  });
  test(
    'a complete expedition is reachable through collision using movement input',
    () {
      final buttons = app.context.resources.get<ButtonInput<String>>();
      void walkTo(int targetX, int targetZ) {
        final start = (state.x.round(), state.z.round()),
            target = (targetX, targetZ);
        final previous = <(int, int), (int, int)?>{start: null};
        final queue = [start];
        for (
          var i = 0;
          i < queue.length && !previous.containsKey(target);
          i++
        ) {
          final p = queue[i];
          for (final next in [
            (p.$1 - 1, p.$2),
            (p.$1 + 1, p.$2),
            (p.$1, p.$2 - 1),
            (p.$1, p.$2 + 1),
          ]) {
            if (previous.containsKey(next) ||
                !state.level.walkable(
                  next.$1.toDouble(),
                  next.$2.toDouble(),
                  state.progress.gateOpen,
                )) {
              continue;
            }
            previous[next] = p;
            queue.add(next);
          }
        }
        expect(
          previous.containsKey(target),
          true,
          reason: 'Destination $target must be reachable',
        );
        final path = <(int, int)>[];
        for (var p = target; p != start; p = previous[p]!) {
          path.add(p);
        }
        for (final next in path.reversed) {
          final dx = next.$1 - state.x.round(), dz = next.$2 - state.z.round();
          final key = dx < 0
              ? 'KeyD'
              : dx > 0
              ? 'KeyA'
              : dz < 0
              ? 'KeyW'
              : 'KeyS';
          buttons.press(key);
          for (var tick = 0; tick < 20; tick++) {
            const ExpeditionSystem().update(app.context, 1 / 60);
          }
          buttons.releaseAll();
          expect(state.x, closeTo(next.$1, .001));
          expect(state.z, closeTo(next.$2, .001));
        }
      }

      for (final seed in state.level.seeds) {
        if (seed.id == 'moon') {
          walkTo(16, 12);
          const ExpeditionSystem().interact(state);
          expect(state.progress.gateOpen, true);
        }
        walkTo(seed.x.toInt(), seed.z.toInt());
        const ExpeditionSystem().interact(state);
        expect(state.carried, contains(seed.id));
        walkTo(16, 23);
        const ExpeditionSystem().interact(state);
        expect(state.progress.planted, contains(seed.id));
      }
      expect(state.won, true);
    },
  );
  test('pause freezes movement and charge; shutter lowers drain', () {
    state.x = 16;
    state.z = 17;
    state.active = false;
    app.context.resources.get<ButtonInput<String>>().press('KeyW');
    app.update(.1);
    expect(state.z, 17);
    expect(state.charge, 100);
    app.context.resources.get<ButtonInput<String>>().releaseAll();
    state.active = true;
    const ExpeditionSystem().update(app.context, 1);
    final openCost = 100 - state.charge;
    state.charge = 100;
    state.dimmed = true;
    const ExpeditionSystem().update(app.context, 1);
    expect(100 - state.charge, closeTo(openCost * .28, .0001));
  });
}
