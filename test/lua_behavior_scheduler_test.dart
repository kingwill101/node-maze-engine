import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/runtime.dart';
import 'package:node/game/components.dart';
import 'package:node/scripting/lua_behavior_runtime.dart';
import 'package:node/scripting/lua_behavior_scheduler.dart';

void main() {
  test('signals cross isolated entity Lua VMs on the next safe tick', () async {
    final engine = EngineContext();
    final scheduler = LuaBehaviorScheduler();
    final sender = engine.world.create([ScriptProperties()]);
    final receiver = engine.world.create([ScriptProperties()]);

    await scheduler.attach(
      entity: sender,
      runtime: LuaBehaviorRuntime(engine, emitSignal: scheduler.emitSignal),
      source: '''
        function ready(entity)
          emit_signal(entity, 'alarm', 'moon_gate')
        end
      ''',
    );
    await scheduler.attach(
      entity: receiver,
      runtime: LuaBehaviorRuntime(engine, emitSignal: scheduler.emitSignal),
      source: '''
        function signal_received(entity, name, source, payload)
          entity_set_property(entity, 'signal_name', name)
          entity_set_property(entity, 'signal_source', source)
          entity_set_property(entity, 'signal_payload', payload)
        end
      ''',
    );

    scheduler.fixedUpdate(1 / 60);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final values = engine.world.get<ScriptProperties>(receiver).values;
    expect(values['signal_name'], 'alarm');
    expect(values['signal_source'], sender.id);
    expect(values['signal_payload'], 'moon_gate');
  });

  test(
    'destroyed entities are detached before their next Lua callback',
    () async {
      final engine = EngineContext();
      final scheduler = LuaBehaviorScheduler();
      final entity = engine.world.create([ScriptProperties()]);

      await scheduler.attach(
        entity: entity,
        runtime: LuaBehaviorRuntime(engine),
        source: '''
        function fixed_update(entity, delta)
          entity_set_property(entity, 'should_not_run', true)
        end
      ''',
      );
      engine.world.destroy(entity);

      scheduler.fixedUpdate(1 / 60);
      await Future<void>.delayed(Duration.zero);

      expect(scheduler.length, 0);
    },
  );

  test('clear drains behaviors through their Lua exit lifecycle', () async {
    final engine = EngineContext();
    final scheduler = LuaBehaviorScheduler();
    final entity = engine.world.create([ScriptProperties()]);

    await scheduler.attach(
      entity: entity,
      runtime: LuaBehaviorRuntime(engine),
      source: '''
        function exit(entity)
          entity_set_property(entity, 'exited', true)
        end
      ''',
    );

    await scheduler.clear();
    await scheduler.clear();

    expect(scheduler.length, 0);
    expect(engine.world.get<ScriptProperties>(entity).values['exited'], isTrue);
  });

  test(
    'behavior batches flush deferred Lua commands at their boundary',
    () async {
      final engine = EngineContext();
      final scheduler = LuaBehaviorScheduler();
      final entity = engine.world.create();

      await scheduler.attach(
        entity: entity,
        runtime: LuaBehaviorRuntime(engine),
        source: '''
        Component.define('temporary', { value = 1 })
        function ready(entity)
          Commands.add(entity, 'temporary', { value = 2 })
          assert(not World.has(entity, 'temporary'))
        end
        function fixed_update(entity, delta)
          assert(World.has(entity, 'temporary'))
          Commands.remove(entity, 'temporary')
          assert(World.has(entity, 'temporary'))
        end
      ''',
      );
      expect(
        engine.world.get<ScriptComponents>(entity).values['temporary'],
        containsPair('value', 2),
      );

      scheduler.fixedUpdate(1 / 60);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(
        engine.world.get<ScriptComponents>(entity).values,
        isNot(contains('temporary')),
      );
    },
  );
}
