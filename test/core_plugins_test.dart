import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/core_plugins.dart';
import 'package:node/engine/entity.dart';
import 'package:node/scripting/lua_behavior_scheduler.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('default plugins install deterministic frame and fixed clocks', () {
    final app = GameApp(fixedDelta: .1)..addPlugin(DefaultPlugins());

    app.update(.25);

    final frame = app.context.resources.get<FrameTime>();
    final fixed = app.context.resources.get<FixedTime>();
    expect(frame.delta, .25);
    expect(frame.elapsed, .25);
    expect(frame.frame, 1);
    expect(fixed.tick, 2);
    expect(fixed.elapsed, closeTo(.2, 1e-10));
    expect(app.plugins, contains('node.lua_behavior'));
    expect(app.context.resources.contains<LuaBehaviorScheduler>(), isTrue);
  });

  test('input actions preserve transitions for one application frame', () {
    final app = GameApp()..addPlugin(const InputPlugin());
    final buttons = app.context.resources.get<ButtonInput<String>>();
    final actions = app.context.resources.get<ActionInput>()
      ..bind('move_left', ['KeyA', 'ArrowLeft']);

    buttons.press('KeyA');
    expect(actions.pressed('move_left'), isTrue);
    expect(actions.justPressed('move_left'), isTrue);
    app.update(1 / 60);
    expect(actions.pressed('move_left'), isTrue);
    expect(actions.justPressed('move_left'), isFalse);

    buttons.release('KeyA');
    expect(actions.justReleased('move_left'), isTrue);
    app.update(1 / 60);
    expect(actions.justReleased('move_left'), isFalse);
  });

  test('an action remains active while any bound button is held', () {
    final buttons = ButtonInput<String>();
    final actions = ActionInput(buttons)
      ..bind('jump', ['Space', 'GamepadSouth']);

    buttons
      ..press('Space')
      ..press('GamepadSouth')
      ..clearTransitions()
      ..release('Space');

    expect(actions.pressed('jump'), isTrue);
    expect(actions.justReleased('jump'), isFalse);
    buttons.release('GamepadSouth');
    expect(actions.pressed('jump'), isFalse);
    expect(actions.justReleased('jump'), isTrue);
  });

  test('analog axes compose into scaled gameplay action values', () {
    final buttons = ButtonInput<String>();
    final axes = AxisInput<String>();
    final actions = ActionInput(buttons, axes)
      ..bindAxis('move', 'GamepadLeftX')
      ..bindAxis('move', 'TiltX', scale: .5);

    axes
      ..set('GamepadLeftX', .6)
      ..set('TiltX', -.4);
    expect(actions.analog('move'), closeTo(.4, 1e-10));
    expect(actions.value('move'), closeTo(.4, 1e-10));
    expect(actions.axisBindingsFor('move'), {'GamepadLeftX': 1, 'TiltX': .5});
    expect(actions.actions, contains('move'));

    axes.set('GamepadLeftX', 8);
    expect(axes.value('GamepadLeftX'), 1, reason: 'host values are clamped');
    expect(() => axes.set('broken', double.nan), throwsArgumentError);
    expect(actions.unbindAxis('move', 'TiltX'), isTrue);
    expect(actions.unbind('move'), isTrue);
    expect(actions.actions, isEmpty);
  });

  test('input plugin adopts matching host button and axis resources', () {
    final buttons = ButtonInput<String>();
    final axes = AxisInput<String>();
    final actions = ActionInput(buttons, axes);
    final app = GameApp();
    app.context.resources
      ..insert(buttons)
      ..insert(axes)
      ..insert(actions);

    app.addPlugin(const InputPlugin());

    expect(app.context.resources.get<ButtonInput<String>>(), same(buttons));
    expect(app.context.resources.get<AxisInput<String>>(), same(axes));
    expect(app.context.resources.get<ActionInput>(), same(actions));
  });

  test('input plugin preserves resources installed by host adapters', () {
    final app = GameApp();
    final buttons = ButtonInput<String>()..press('TouchJump');
    final actions = ActionInput(buttons)..bind('jump', ['TouchJump']);
    app.context.resources
      ..insert(buttons)
      ..insert(actions);

    app.addPlugin(const InputPlugin());

    expect(app.context.resources.get<ButtonInput<String>>(), same(buttons));
    expect(app.context.resources.get<ActionInput>(), same(actions));
    expect(actions.pressed('jump'), isTrue);
  });

  test('transform plugin propagates arbitrary-depth hierarchy', () {
    final app = GameApp()..addPlugin(const TransformPlugin());
    final root = app.context.world.create([
      LocalTransform(translation: Vector3(10, 0, 0)),
    ]);
    final child = app.context.world.create([
      LocalTransform(translation: Vector3(0, 3, 0)),
    ]);
    final grandchild = app.context.world.create([
      LocalTransform(translation: Vector3(0, 0, 2)),
    ]);
    setParent(app.context, child, root);
    setParent(app.context, grandchild, child);

    app.update(1 / 60);

    final position = app.context.world
        .get<GlobalTransform>(grandchild)
        .matrix
        .getTranslation();
    expect(position.x, closeTo(10, 1e-6));
    expect(position.y, closeTo(3, 1e-6));
    expect(position.z, closeTo(2, 1e-6));
    expect(app.context.world.get<Children>(root).values, contains(child));
  });

  test('transform propagation rejects hierarchy cycles', () {
    final app = GameApp()..addPlugin(const TransformPlugin());
    final a = app.context.world.create([LocalTransform()]);
    final b = app.context.world.create([LocalTransform()]);
    setParent(app.context, b, a);
    setParent(app.context, a, b);

    expect(() => app.update(1 / 60), throwsStateError);
  });

  test('hierarchy maintenance reconciles directly authored parents', () {
    final app = GameApp()..addPlugin(const TransformPlugin());
    final first = app.context.world.create([LocalTransform()]);
    final second = app.context.world.create([LocalTransform()]);
    final child = app.context.world.create([LocalTransform(), Parent(first)]);

    app.update(1 / 60);
    expect(app.context.world.get<Children>(first).values, [child]);

    app.context.world.add(child, Parent(second));
    app.update(1 / 60);

    expect(app.context.world.get<Children>(first).values, isEmpty);
    expect(app.context.world.get<Children>(second).values, [child]);
  });

  test('hierarchy maintenance orphans children of destroyed parents', () {
    final app = GameApp()..addPlugin(const TransformPlugin());
    final parent = app.context.world.create([LocalTransform()]);
    final child = app.context.world.create([
      LocalTransform(translation: Vector3(2, 0, 0)),
      Parent(parent),
    ]);
    app.context.world.destroy(parent);

    app.update(1 / 60);

    expect(app.context.world.has<Parent>(child), isFalse);
    expect(
      app.context.world.get<GlobalTransform>(child).matrix.getTranslation().x,
      closeTo(2, 1e-6),
    );
  });

  test('recursive hierarchy despawn removes descendants but not siblings', () {
    final world = GameApp().context.world;
    final root = world.create();
    final child = world.create([Parent(root)]);
    final grandchild = world.create([Parent(child)]);
    final sibling = world.create();

    despawnHierarchy(world, root);

    expect(world.isAlive(root), isFalse);
    expect(world.isAlive(child), isFalse);
    expect(world.isAlive(grandchild), isFalse);
    expect(world.isAlive(sibling), isTrue);
  });

  test('recursive despawn command is deferred and destroys child first', () {
    final app = GameApp();
    final world = app.context.world;
    final root = world.create();
    final first = world.create([Parent(root)]);
    final second = world.create([Parent(root)]);
    final grandchild = world.create([Parent(first)]);
    final despawned = <Entity>[];
    world.observeEntities(onDespawn: (_, entity) => despawned.add(entity));

    app.context.commands.despawnRecursive(root);

    expect(world.isAlive(root), isTrue);
    world.flush();
    expect(despawned, [grandchild, first, second, root]);
  });

  test('recursive hierarchy batches deduplicate overlapping roots', () {
    final app = GameApp();
    final world = app.context.world;
    final root = world.create();
    final child = world.create([Parent(root)]);
    final grandchild = world.create([Parent(child)]);
    final other = world.create();
    final despawned = <Entity>[];
    world.observeEntities(onDespawn: (_, entity) => despawned.add(entity));

    app.context.commands.despawnRecursiveBatch([child, root, other]);

    expect(world.validateStorage().pendingCommands, 1);
    world.flush();
    expect(despawned, [grandchild, child, root, other]);
    expect(world.validateStorage().entities, 0);
  });

  test('hierarchy traversal rejects cycles without partial destruction', () {
    final world = GameApp().context.world;
    final a = world.create();
    final b = world.create([Parent(a)]);
    world.add(a, Parent(b));

    expect(() => despawnHierarchy(world, a), throwsStateError);
    expect(world.isAlive(a), isTrue);
    expect(world.isAlive(b), isTrue);
  });
}
