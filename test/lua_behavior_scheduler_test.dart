import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/system.dart';
import 'package:node/game/components.dart';
import 'package:node/scripting/lua_behavior_plugin.dart';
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
    await scheduler.idle;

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
      await scheduler.idle;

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
      await scheduler.idle;

      expect(
        engine.world.get<ScriptComponents>(entity).values,
        isNot(contains('temporary')),
      );
    },
  );

  test(
    'frame and fixed ticks stay ordered and accumulate independently',
    () async {
      final engine = EngineContext();
      final scheduler = LuaBehaviorScheduler();
      final entity = engine.world.create([ScriptProperties()]);

      scheduler.update(10);
      scheduler.fixedUpdate(10);

      await scheduler.attach(
        entity: entity,
        runtime: LuaBehaviorRuntime(engine),
        source: '''
        function ready(entity)
          entity_set_property(entity, 'order', '')
          entity_set_property(entity, 'frame_total', 0)
          entity_set_property(entity, 'frame_runs', 0)
          entity_set_property(entity, 'fixed_total', 0)
        end
        function update(entity, delta)
          local order = entity_get_property(entity, 'order')
          entity_set_property(entity, 'order', order .. 'frame,')
          entity_set_property(
            entity,
            'frame_total',
            entity_get_property(entity, 'frame_total') + delta
          )
          entity_set_property(
            entity,
            'frame_runs',
            entity_get_property(entity, 'frame_runs') + 1
          )
        end
        function fixed_update(entity, delta)
          local order = entity_get_property(entity, 'order')
          entity_set_property(entity, 'order', order .. 'fixed,')
          entity_set_property(
            entity,
            'fixed_total',
            entity_get_property(entity, 'fixed_total') + delta
          )
        end
      ''',
      );

      scheduler.fixedUpdate(.02);
      scheduler.update(.01);
      scheduler.update(.02);
      scheduler.update(.03);
      await scheduler.idle;

      final values = engine.world.get<ScriptProperties>(entity).values;
      expect(values['order'], 'fixed,frame,');
      expect(values['fixed_total'], closeTo(.02, 1e-9));
      expect(values['frame_total'], closeTo(.06, 1e-9));
      expect(values['frame_runs'], 1);
      final diagnostics = scheduler.diagnostics;
      expect(diagnostics.behaviors, 1);
      expect(diagnostics.busy, isFalse);
      expect(diagnostics.pendingBatches, 0);
      expect(diagnostics.fixed.requests, 1);
      expect(diagnostics.fixed.coalescedRequests, 0);
      expect(diagnostics.fixed.batches, 1);
      expect(diagnostics.fixed.dispatchedSeconds, closeTo(.02, 1e-9));
      expect(diagnostics.frame.requests, 3);
      expect(diagnostics.frame.coalescedRequests, 2);
      expect(diagnostics.frame.batches, 1);
      expect(diagnostics.frame.submittedSeconds, closeTo(.06, 1e-9));
      expect(diagnostics.frame.dispatchedSeconds, closeTo(.06, 1e-9));
      expect(diagnostics.frame.failures, 0);

      scheduler.clearDiagnostics();
      expect(scheduler.diagnostics.frame.requests, 0);
      expect(scheduler.diagnostics.fixed.batches, 0);
    },
  );

  test('scheduler diagnostics retain failed behavior batches', () async {
    final engine = EngineContext();
    final scheduler = LuaBehaviorScheduler();
    final entity = engine.world.create();
    await scheduler.attach(
      entity: entity,
      runtime: LuaBehaviorRuntime(engine),
      source: '''
        function update(entity, delta)
          error('frame exploded')
        end
      ''',
    );

    scheduler.update(.25);
    await expectLater(scheduler.idle, throwsA(anything));

    final frame = scheduler.diagnostics.frame;
    expect(frame.requests, 1);
    expect(frame.batches, 1);
    expect(frame.failures, 1);
    expect(frame.dispatchedSeconds, .25);
  });

  test('Lua behavior plugin owns both clocks and teardown', () async {
    final scheduler = LuaBehaviorScheduler();
    final app = GameApp(fixedDelta: .05)
      ..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
    final entity = app.context.world.create([ScriptProperties()]);

    await scheduler.attach(
      entity: entity,
      runtime: LuaBehaviorRuntime(app.context),
      source: '''
        function ready(entity)
          entity_set_property(entity, 'frame_total', 0)
          entity_set_property(entity, 'fixed_total', 0)
        end
        function update(entity, delta)
          entity_set_property(
            entity,
            'frame_total',
            entity_get_property(entity, 'frame_total') + delta
          )
        end
        function fixed_update(entity, delta)
          entity_set_property(
            entity,
            'fixed_total',
            entity_get_property(entity, 'fixed_total') + delta
          )
        end
        function exit(entity)
          entity_set_property(entity, 'exited', true)
        end
      ''',
    );

    app.update(.1);
    await scheduler.idle;
    final values = app.context.world.get<ScriptProperties>(entity).values;
    expect(values['frame_total'], closeTo(.1, 1e-9));
    expect(values['fixed_total'], closeTo(.1, 1e-9));
    expect(
      app
          .executionPlan(ScheduleLabel.update)
          .expand((batch) => batch)
          .single
          .label,
      'lua_behavior.frame',
    );
    expect(
      app
          .executionPlan(ScheduleLabel.fixedUpdate)
          .expand((batch) => batch)
          .single
          .label,
      'lua_behavior.fixed',
    );

    await app.dispose();
    expect(values['exited'], isTrue);
    expect(scheduler.length, 0);
  });
}
