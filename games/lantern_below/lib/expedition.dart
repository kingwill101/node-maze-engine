import 'dart:convert';
import 'dart:math' as math;

import 'package:node/node_engine.dart';
import 'package:vector_math/vector_math.dart';

class SeedSpec {
  SeedSpec(Map data)
    : id = data['id'] as String,
      name = data['name'] as String,
      x = (data['x'] as num).toDouble(),
      z = (data['z'] as num).toDouble(),
      color = data['color'] as String;
  final String id, name, color;
  final double x, z;
}

class GardenLevel {
  GardenLevel(Map data)
    : rows = List<String>.from(luaSequence(data['rows'])),
      seeds = [
        for (final seed in luaSequence(data['seeds'])) SeedSpec(seed as Map),
      ],
      creatures = [
        for (final c in luaSequence(data['creatures'])) Map.of(c as Map),
      ],
      startX = (data['start_x'] as num).toDouble(),
      startZ = (data['start_z'] as num).toDouble(),
      relayX = (data['relay_x'] as num).toDouble(),
      relayZ = (data['relay_z'] as num).toDouble(),
      capacity = (data['charge_capacity'] as num).toDouble(),
      drain = (data['drain_per_second'] as num).toDouble(),
      speed = (data['move_speed'] as num).toDouble() {
    if (rows.isEmpty || rows.any((row) => row.length != rows.first.length)) {
      throw FormatException('Garden rows must form a rectangle');
    }
    if (capacity <= 0 || drain <= 0 || speed <= 0) {
      throw FormatException('Garden tuning must be positive');
    }
  }
  final List<String> rows;
  final List<SeedSpec> seeds;
  final List<Map> creatures;
  final double startX, startZ, relayX, relayZ, capacity, drain, speed;
  int get width => rows.first.length;
  int get height => rows.length;
  String tile(int x, int z) =>
      x < 0 || z < 0 || x >= width || z >= height ? '#' : rows[z][x];
  bool walkable(double x, double z, bool gateOpen) {
    for (final dx in const [-.23, .23]) {
      for (final dz in const [-.23, .23]) {
        final cell = tile((x + dx).round(), (z + dz).round());
        if (cell == '#' || (cell == 'G' && !gateOpen)) return false;
      }
    }
    return true;
  }
}

// Lua tables cross the resource bridge as one-based maps, including arrays.
List<Object?> luaSequence(Object? value) {
  if (value is List) return List<Object?>.of(value);
  if (value is Map) {
    final result = <Object?>[];
    for (var i = 1; i <= value.length; i++) {
      if (!value.containsKey(i)) {
        throw const FormatException('Expected a dense Lua sequence');
      }
      result.add(value[i]);
    }
    return result;
  }
  throw const FormatException('Expected a Lua sequence');
}

class GardenProgress {
  GardenProgress({Set<String>? planted, this.gateOpen = false})
    : planted = planted ?? {};
  final Set<String> planted;
  bool gateOpen;
  int revision = 0;
  String encode() => jsonEncode({
    'version': 1,
    'planted': planted.toList()..sort(),
    'gate_open': gateOpen,
  });
  static GardenProgress decode(String? raw) {
    if (raw == null) return GardenProgress();
    try {
      final data = jsonDecode(raw) as Map;
      if (data['version'] != 1) return GardenProgress();
      return GardenProgress(
        planted: (data['planted'] as List).cast<String>().toSet(),
        gateOpen: data['gate_open'] == true,
      );
    } catch (_) {
      return GardenProgress();
    }
  }
}

class ExpeditionState {
  ExpeditionState(this.level, this.progress)
    : x = level.startX,
      z = level.startZ,
      charge = level.capacity;
  final GardenLevel level;
  final GardenProgress progress;
  final Set<String> carried = {};
  final Set<int> discovered = {};
  double x, z, charge;
  double elapsed = 0, pulse = 0, invulnerable = 0;
  bool dimmed = false, active = false;
  bool interactRequested = false, pulseRequested = false, dimRequested = false;
  String message = 'Three seeds still dream beneath the stone.';
  double messageTime = 6;
  late Entity player, lantern, camera, relay;
  final Map<String, Entity> seedEntities = {};
  final List<Entity> gates = [];
  bool get atHome => distance(x, z, level.startX, level.startZ) < 2.2;
  bool get won =>
      level.seeds.every((seed) => progress.planted.contains(seed.id));
  String get region => z >= 20
      ? 'The sanctuary'
      : z < 10
      ? 'The crown garden'
      : x < 13
      ? 'Whisper beds'
      : x > 20
      ? 'Moth conservatory'
      : 'The irrigation spine';
  String get prompt {
    if (atHome) {
      return carried.isEmpty
          ? 'E · Rest & refill lantern'
          : 'E · Plant ${carried.length} recovered seeds';
    }
    if (!progress.gateOpen &&
        distance(x, z, level.relayX, level.relayZ) < 1.7) {
      return 'E · Wake the sun-lock · 25 light';
    }
    for (final seed in level.seeds) {
      if (!carried.contains(seed.id) &&
          !progress.planted.contains(seed.id) &&
          distance(x, z, seed.x, seed.z) < 1.3) {
        return 'E · Gather ${seed.name}';
      }
    }
    return dimmed
        ? 'Lantern shuttered · shades can approach'
        : 'Space · Lantern flare · 8 light';
  }

  void say(String text) {
    message = text;
    messageTime = 5;
  }

  void rescue() {
    carried.clear();
    x = level.startX;
    z = level.startZ;
    charge = level.capacity;
    dimmed = false;
    invulnerable = 3;
    say('The roots brought you home. Unplanted seeds returned to their beds.');
  }
}

double distance(double x, double z, double a, double b) =>
    math.sqrt((x - a) * (x - a) + (z - b) * (z - b));

class GardenCreature {
  GardenCreature(this.kind, this.homeX, this.homeZ);
  final String kind;
  final double homeX, homeZ;
  double fear = 0;
}

Future<GameApp> createLanternBelow(
  String source, {
  GardenProgress? progress,
}) async {
  final app = createNodeApp();
  final authoring = LuaBehaviorRuntime(app.context);
  try {
    // Author content before startup; fixed simulation never waits on Lua.
    await authoring.load(source, scriptPath: 'assets/first_descent.lua');
    final level = GardenLevel(
      app.context.resources.get<ScriptResources>().get('lantern_below.level')
          as Map,
    );
    app.addPlugin(LanternBelowPlugin(level, progress ?? GardenProgress()));
    return app..start();
  } catch (_) {
    await app.dispose();
    rethrow;
  }
}

class LanternBelowPlugin implements GamePlugin {
  LanternBelowPlugin(this.level, this.progress);
  final GardenLevel level;
  final GardenProgress progress;
  @override
  String get name => 'lantern_below.expedition';
  @override
  void build(GameApp app) {
    progress.planted.removeWhere((id) => !level.seeds.any((s) => s.id == id));
    app.insertResource(ExpeditionState(level, progress));
    app.context.resources.get<ActionInput>()
      ..bind('left', ['KeyA', 'ArrowLeft'])
      ..bind('right', ['KeyD', 'ArrowRight'])
      ..bind('up', ['KeyW', 'ArrowUp'])
      ..bind('down', ['KeyS', 'ArrowDown'])
      ..bind('interact', ['KeyE'])
      ..bind('flare', ['Space'])
      ..bind('dim', ['KeyQ']);
    app
      ..addSystem(
        ScheduleLabel.startup,
        const BuildGarden(),
        label: 'garden.build',
      )
      ..addSystem(
        ScheduleLabel.preUpdate,
        const GardenActions(),
        label: 'garden.actions',
      )
      ..addSystem(
        ScheduleLabel.fixedUpdate,
        const ExpeditionSystem(),
        label: 'garden.simulation',
      );
  }
}

class GardenActions implements EngineSystem {
  const GardenActions();
  @override
  void update(EngineContext context, double deltaSeconds) {
    final s = context.resources.get<ExpeditionState>();
    if (!s.active) return;
    final input = context.resources.get<ActionInput>();
    s.interactRequested |= input.justPressed('interact');
    s.pulseRequested |= input.justPressed('flare');
    s.dimRequested |= input.justPressed('dim');
  }
}

class BuildGarden implements EngineSystem {
  const BuildGarden();
  @override
  void update(EngineContext context, double deltaSeconds) {
    final s = context.resources.get<ExpeditionState>(), l = s.level;
    Entity mesh(
      double x,
      double y,
      double z,
      ScenePrimitive shape,
      String color,
      double w,
      double h,
      double d, {
      double glow = 0,
    }) => context.world.create([
      LocalTransform(translation: Vector3(x, y, z)),
      SceneMesh3d(primitive: shape, width: w, height: h, depth: d),
      SceneMaterial3d(
        kind: SceneMaterialKind.physicallyBased,
        color: color,
        roughness: .85,
        emissive: glow,
        emissiveColor: color,
      ),
    ]);
    for (var z = 0; z < l.height; z++) {
      for (var x = 0; x < l.width; x++) {
        final tile = l.tile(x, z);
        if (tile == '#') {
          if ([
            (x - 1, z),
            (x + 1, z),
            (x, z - 1),
            (x, z + 1),
          ].any((p) => l.tile(p.$1, p.$2) != '#')) {
            mesh(
              x.toDouble(),
              .25,
              z.toDouble(),
              ScenePrimitive.box,
              '#29464a',
              .98,
              .85,
              .98,
            );
            if ((x + z) % 3 == 0) {
              mesh(
                x.toDouble(),
                .72,
                z.toDouble(),
                ScenePrimitive.icosphere,
                '#557367',
                .55,
                .16,
                .45,
              );
            }
          }
          continue;
        }
        mesh(
          x.toDouble(),
          -.26,
          z.toDouble(),
          ScenePrimitive.box,
          z >= 20
              ? '#4d5b50'
              : (x + z) % 3 == 0
              ? '#263d42'
              : '#30494d',
          .98,
          .2,
          .98,
        );
        if (tile == 'G') {
          s.gates.add(
            mesh(
              x.toDouble(),
              .3,
              z.toDouble(),
              ScenePrimitive.box,
              '#bb9657',
              .9,
              1.1,
              .9,
            ),
          );
        }
        if ((x * 7 + z * 11) % 23 == 0 && tile != 'G') {
          mesh(
            x + .31,
            .05,
            z + .28,
            ScenePrimitive.icosphere,
            '#86bab4',
            .12,
            .28,
            .12,
            glow: .7,
          );
        }
      }
    }
    mesh(
      l.startX,
      -.02,
      l.startZ,
      ScenePrimitive.cylinder,
      '#9a8556',
      3.6,
      .25,
      3.6,
    );
    mesh(
      l.startX,
      .22,
      l.startZ + .9,
      ScenePrimitive.cylinder,
      '#d5b26c',
      .5,
      .7,
      .5,
      glow: .5,
    );
    context.world.create([
      LocalTransform(translation: Vector3(l.startX, 3, l.startZ)),
      SceneLight3d(
        kind: SceneLightKind.point,
        color: '#ffd792',
        intensity: 9,
        range: 8,
      ),
    ]);
    for (final seed in l.seeds) {
      s.seedEntities[seed.id] = mesh(
        seed.x,
        .35,
        seed.z,
        ScenePrimitive.icosphere,
        seed.color,
        .5,
        .8,
        .5,
        glow: 1.4,
      );
      mesh(
        seed.x,
        -.03,
        seed.z,
        ScenePrimitive.cylinder,
        '#56676a',
        1.2,
        .22,
        1.2,
      );
    }
    s.relay = mesh(
      l.relayX,
      .3,
      l.relayZ,
      ScenePrimitive.cylinder,
      '#e4b967',
      .65,
      .9,
      .65,
      glow: .7,
    );
    s.player = mesh(
      s.x,
      .4,
      s.z,
      ScenePrimitive.capsule,
      '#bbc9bb',
      .48,
      .9,
      .48,
    );
    final hat = mesh(
      0,
      .52,
      0,
      ScenePrimitive.cylinder,
      '#b79763',
      .83,
      .14,
      .83,
    );
    context.world.add(hat, Parent(s.player));
    final pack = mesh(
      -.3,
      .02,
      0,
      ScenePrimitive.box,
      '#75614a',
      .25,
      .38,
      .35,
    );
    context.world.add(pack, Parent(s.player));
    s.lantern = mesh(
      s.x + .4,
      .8,
      s.z,
      ScenePrimitive.icosphere,
      '#ffd68b',
      .23,
      .35,
      .23,
      glow: 2,
    );
    context.world.add(
      s.lantern,
      SceneLight3d(
        kind: SceneLightKind.point,
        color: '#ffca80',
        intensity: 12,
        range: 8,
      ),
    );
    context.world.create([
      LocalTransform(),
      SceneLight3d(
        kind: SceneLightKind.directional,
        color: '#a2c5cd',
        intensity: 1.6,
        localDirection: Vector3(-.4, -1, -.2),
      ),
    ]);
    for (final c in l.creatures) {
      final x = (c['x'] as num).toDouble(),
          z = (c['z'] as num).toDouble(),
          kind = c['kind'] as String;
      final e = mesh(
        x,
        .35,
        z,
        kind == 'moth' ? ScenePrimitive.icosphere : ScenePrimitive.capsule,
        kind == 'moth' ? '#daa9ba' : '#665b86',
        kind == 'moth' ? .8 : .55,
        .65,
        .55,
        glow: .25,
      );
      context.world.add(e, GardenCreature(kind, x, z));
    }
    final position = Vector3(s.x, 15, s.z + 10);
    final forward = (Vector3(s.x, 0, s.z) - position)..normalize();
    final right = Vector3(0, 1, 0).cross(forward)..normalize();
    final up = forward.cross(right)..normalize();
    s.camera = context.world.create([
      LocalTransform(
        translation: position,
        rotation: Quaternion.fromRotation(Matrix3.columns(right, up, forward)),
      ),
      SceneCamera3d(active: true, fovRadians: .85, near: .1, far: 100),
    ]);
    syncGarden(context, s);
  }
}

class ExpeditionSystem implements EngineSystem {
  const ExpeditionSystem();
  @override
  void update(EngineContext context, double dt) {
    final s = context.resources.get<ExpeditionState>();
    if (!s.active || s.won) return;
    final l = s.level;
    s.elapsed += dt;
    s.messageTime -= dt;
    s.pulse = math.max(0, s.pulse - dt);
    s.invulnerable = math.max(0, s.invulnerable - dt);
    if (s.dimRequested) {
      s.dimmed = !s.dimmed;
      s.dimRequested = false;
    }
    final input = context.resources.get<ActionInput>();
    // This north-facing, positive-Z camera maps world -X to screen right.
    var dx = -input.axis('left', 'right'), dz = input.axis('up', 'down');
    final length = math.sqrt(dx * dx + dz * dz);
    if (length > 1) {
      dx /= length;
      dz /= length;
    }
    final nx = s.x + dx * l.speed * dt, nz = s.z + dz * l.speed * dt;
    if (l.walkable(nx, s.z, s.progress.gateOpen)) s.x = nx;
    if (l.walkable(s.x, nz, s.progress.gateOpen)) s.z = nz;
    if (!s.atHome) s.charge -= dt * l.drain * (s.dimmed ? .28 : 1);
    if (s.pulseRequested) {
      s.pulseRequested = false;
      if (s.charge >= 8 && s.pulse == 0) {
        s.charge -= 8;
        s.pulse = .8;
        s.say('The lantern sings. Nearby creatures retreat.');
      } else if (s.charge < 8) {
        s.say('A flare needs 8 light. Return to the sanctuary.');
      }
    }
    if (s.interactRequested) {
      s.interactRequested = false;
      interact(s);
    }
    for (final (entity, c) in context.world.query<GardenCreature>()) {
      final p = context.world.getMut<LocalTransform>(entity).translation;
      final dist = distance(s.x, s.z, p.x, p.z);
      if (s.pulse > 0 && dist < 4.5) c.fear = 3;
      c.fear = math.max(0, c.fear - dt);
      var tx = c.homeX + math.sin(s.elapsed * .6) * 1.6,
          tz = c.homeZ + math.cos(s.elapsed * .5) * 1.4,
          speed = .6;
      if (!s.atHome && dist < 5) {
        final repelled =
            c.fear > 0 || (c.kind == 'shade' && !s.dimmed && dist < 3.1);
        if (repelled) {
          tx = p.x + (p.x - s.x);
          tz = p.z + (p.z - s.z);
          speed = 1.8;
        } else if (c.kind == 'shade' || !s.dimmed) {
          tx = s.x;
          tz = s.z;
          speed = 1.25;
        }
      }
      final d = distance(p.x, p.z, tx, tz);
      if (d > .05) {
        final x = p.x + (tx - p.x) / d * dt * speed,
            z = p.z + (tz - p.z) / d * dt * speed;
        if (l.walkable(x, p.z, s.progress.gateOpen)) p.x = x;
        if (l.walkable(p.x, z, s.progress.gateOpen)) p.z = z;
      }
      if (dist < .7 && !s.atHome && s.invulnerable <= 0 && c.fear <= 0) {
        s.charge -= 15;
        s.invulnerable = 2.5;
        s.say(
          c.kind == 'moth'
              ? 'A moth drank your light. Shutter it with Q, or flare.'
              : 'A shade touched the lantern. Open its shutter with Q.',
        );
      }
    }
    if (s.charge <= 0) s.rescue();
    final radius = s.dimmed ? 2.6 : 6.0;
    for (var z = 0; z < l.height; z++) {
      for (var x = 0; x < l.width; x++) {
        if (distance(s.x, s.z, x.toDouble(), z.toDouble()) < radius) {
          s.discovered.add(z * l.width + x);
        }
      }
    }
    syncGarden(context, s);
  }

  void interact(ExpeditionState s) {
    final l = s.level;
    if (s.atHome) {
      final count = s.carried.length;
      s.progress.planted.addAll(s.carried);
      s.carried.clear();
      s.charge = l.capacity;
      if (count > 0) s.progress.revision++;
      s.say(
        s.won
            ? 'All three roots have awakened. The sanctuary lives again.'
            : count > 0
            ? '$count seeds planted. The garden remembers.'
            : 'Lantern refilled. Follow the northern path into the gardens.',
      );
      return;
    }
    if (!s.progress.gateOpen && distance(s.x, s.z, l.relayX, l.relayZ) < 1.7) {
      if (s.charge < 25) {
        s.say('The sun-lock needs 25 light. Refill at the sanctuary.');
        return;
      }
      s.charge -= 25;
      s.progress.gateOpen = true;
      s.progress.revision++;
      s.say('The sun-lock opens. The moon orchid waits beyond.');
      return;
    }
    for (final seed in l.seeds) {
      if (!s.carried.contains(seed.id) &&
          !s.progress.planted.contains(seed.id) &&
          distance(s.x, s.z, seed.x, seed.z) < 1.3) {
        s.carried.add(seed.id);
        s.say('${seed.name} gathered. Bring it home to make it safe.');
        return;
      }
    }
  }
}

void syncGarden(EngineContext context, ExpeditionState s) {
  context.world
      .getMut<LocalTransform>(s.player)
      .translation
      .setValues(s.x, .4, s.z);
  context.world
      .getMut<LocalTransform>(s.lantern)
      .translation
      .setValues(s.x + .4, .8, s.z - .1);
  context.world
      .getMut<LocalTransform>(s.camera)
      .translation
      .setValues(s.x, 15, s.z + 10);
  final light = context.world.getMut<SceneLight3d>(s.lantern);
  light.intensity = s.pulse > 0
      ? 30
      : s.dimmed
      ? 2
      : 8 + 4 * s.charge / s.level.capacity;
  light.range = s.pulse > 0
      ? 11
      : s.dimmed
      ? 3
      : 8;
  for (final e in s.gates) {
    context.world.getMut<LocalTransform>(e).translation.y = s.progress.gateOpen
        ? -2
        : .3;
  }
  for (var i = 0; i < s.level.seeds.length; i++) {
    final seed = s.level.seeds[i],
        t = context.world.getMut<LocalTransform>(s.seedEntities[seed.id]!);
    if (s.progress.planted.contains(seed.id)) {
      t.translation.setValues(
        s.level.startX - 1.1 + i * 1.1,
        .4,
        s.level.startZ - 1,
      );
      t.scale.setValues(1.4, 1.8, 1.4);
    } else if (s.carried.contains(seed.id)) {
      t.translation.y = -3;
    } else {
      t.translation.setValues(seed.x, .4, seed.z);
      t.scale.setValues(1, 1, 1);
    }
  }
}
