import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/assets/assets.dart';
import 'package:node/assets/scene_archive_asset.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/core_plugins.dart';
import 'package:node/engine/events.dart';
import 'package:node/engine/event_binding.dart';
import 'package:node/engine/entity.dart';
import 'package:node/engine/schedule.dart';
import 'package:node/engine/scene_archive.dart';
import 'package:node/engine/scene_tree.dart';
import 'package:node/engine/system.dart';
import 'package:node/engine/world.dart';
import 'package:node/game/components.dart';
import 'package:node/scripting/lua_behavior_plugin.dart';
import 'package:node/scripting/lua_behavior_component.dart';
import 'package:node/scripting/lua_behavior_runtime.dart';
import 'package:node/scripting/lua_behavior_scheduler.dart';

void main() {
  test(
    'busy fixed callbacks preserve every delta, input edge, and batch boundary',
    () async {
      final engine = EngineContext();
      final scheduler = LuaBehaviorScheduler();
      final entity = engine.world.create([ScriptProperties()]);
      final runtime = _DelayedFixedRuntime(engine);
      await scheduler.attach(
        entity: entity,
        runtime: runtime,
        source: '''
      Input.bind('fire', {'Space'})
      function ready(entity)
        entity_set_property(entity, 'steps', 0)
        entity_set_property(entity, 'squared', 0)
        entity_set_property(entity, 'edges', '')
        entity_set_property(entity, 'order', '')
      end
      function fixed_update(entity, dt)
        entity_set_property(entity, 'steps', entity_get_property(entity, 'steps') + 1)
        entity_set_property(entity, 'squared', entity_get_property(entity, 'squared') + dt * dt)
        entity_set_property(entity, 'edges', entity_get_property(entity, 'edges') .. tostring(Input.just_pressed('fire')) .. ',')
        entity_set_property(entity, 'order', entity_get_property(entity, 'order') .. 'fixed,')
      end
      function update(entity, dt)
        entity_set_property(entity, 'order', entity_get_property(entity, 'order') .. 'frame,')
      end
    ''',
      );
      final buttons = engine.resources.get<ButtonInput<String>>();
      buttons.press('Space');
      scheduler.fixedUpdate(.01);
      await runtime.started.future;
      buttons.release('Space');
      buttons.clearTransitions();
      scheduler.update(.1);
      scheduler.fixedUpdate(.02);
      scheduler.update(.2);
      scheduler.update(.3);
      buttons.press('Space');
      scheduler.fixedUpdate(.03);
      buttons.releaseAll();
      buttons.clearTransitions();
      expect(scheduler.diagnostics.pendingBatches, 4);
      runtime.release.complete();
      await scheduler.idle;
      final values = engine.world.get<ScriptProperties>(entity).values;
      expect(values['steps'], 3);
      expect(values['squared'], closeTo(.0014, 1e-10));
      expect(values['edges'], 'true,false,true,');
      expect(values['order'], 'fixed,frame,fixed,frame,fixed,');
      expect(scheduler.diagnostics.fixed.coalescedRequests, 0);
      expect(scheduler.diagnostics.fixed.batches, 3);
      await scheduler.clear();
    },
  );

  test(
    'behaviors complete in attachment order even when the first awaits',
    () async {
      final engine = EngineContext();
      final scheduler = LuaBehaviorScheduler();
      final first = engine.world.create();
      final second = engine.world.create([ScriptProperties()]);
      final delayed = _DelayedFixedRuntime(engine);
      await scheduler.attach(entity: first, runtime: delayed, source: '');
      await scheduler.attach(
        entity: second,
        runtime: LuaBehaviorRuntime(engine),
        source: '''
      function fixed_update(entity, dt) entity_set_property(entity, 'ran', true) end
    ''',
      );
      scheduler.fixedUpdate(.02);
      await delayed.started.future;
      await Future<void>.delayed(Duration.zero);
      expect(engine.world.get<ScriptProperties>(second).values['ran'], isNull);
      delayed.release.complete();
      await scheduler.idle;
      expect(engine.world.get<ScriptProperties>(second).values['ran'], true);
      await scheduler.clear();
    },
  );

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
    final scheduler = LuaBehaviorScheduler(
      onError: LuaBehaviorErrorHandlers.propagate,
    );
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

  test('failed behaviors emit targeted events and detach safely', () async {
    final engine = EngineContext();
    final scheduler = LuaBehaviorScheduler();
    final entity = engine.world.create([ScriptProperties()]);
    await scheduler.attach(
      entity: entity,
      runtime: LuaBehaviorRuntime(engine),
      source: '''
        function update(entity, delta)
          error('detach me')
        end
        function exit(entity)
          entity_set_property(entity, 'shutdown_after_failure', true)
        end
      ''',
    );

    scheduler.update(.1);
    await scheduler.idle;

    expect(scheduler.length, 0);
    expect(
      engine.world
          .get<ScriptProperties>(entity)
          .values['shutdown_after_failure'],
      isTrue,
    );
    final failures = engine.events.readSince<LuaBehaviorFailure>(0);
    expect(failures.events, hasLength(1));
    expect(failures.records.single.target, entity);
    expect(failures.events.single.phase, LuaBehaviorFailurePhase.frame);
    expect(failures.events.single.error.toString(), contains('detach me'));
    expect(scheduler.diagnostics.frame.failures, 1);
  });

  test('continue policy keeps a failed behavior attached', () async {
    final engine = EngineContext();
    final scheduler = LuaBehaviorScheduler(
      onError: LuaBehaviorErrorHandlers.continueBehavior,
    );
    final entity = engine.world.create();
    await scheduler.attach(
      entity: entity,
      runtime: LuaBehaviorRuntime(engine),
      source: '''
        function fixed_update(entity, delta)
          error('recoverable')
        end
      ''',
    );

    scheduler.fixedUpdate(.1);
    await scheduler.idle;
    scheduler.fixedUpdate(.1);
    await scheduler.idle;

    expect(scheduler.length, 1);
    expect(scheduler.diagnostics.fixed.failures, 2);
    expect(engine.events.read(EventReader<LuaBehaviorFailure>()), hasLength(2));
    await scheduler.clear();
  });

  test('supervisory Lua behaviors consume reflected failure events', () async {
    final scheduler = LuaBehaviorScheduler();
    final app = GameApp()..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
    final supervisor = app.context.world.create([ScriptProperties()]);
    final faulty = app.context.world.create();
    await scheduler.attach(
      entity: supervisor,
      runtime: LuaBehaviorRuntime(app.context),
      source: '''
        App.add_system('watch_failures', 'update', {
          events = 'lua_behavior_failure',
        }, function(entity, delta, events)
          if #events == 0 then return end
          entity_set_property(entity, 'failed_entity', events[1].payload.entity)
          entity_set_property(entity, 'failed_phase', events[1].payload.phase)
          entity_set_property(entity, 'failure_text', events[1].payload.error)
        end)
      ''',
    );
    await scheduler.attach(
      entity: faulty,
      runtime: LuaBehaviorRuntime(app.context),
      source: '''
        function update(entity, delta)
          error('supervisor test')
        end
      ''',
    );

    scheduler.update(.1);
    await scheduler.idle;
    scheduler.update(.1);
    await scheduler.idle;

    final values = app.context.world.get<ScriptProperties>(supervisor).values;
    expect(values['failed_entity'], faulty.id);
    expect(values['failed_phase'], 'frame');
    expect(values['failure_text'].toString(), contains('supervisor test'));
    expect(scheduler.length, 1);
    await app.dispose();
  });

  test('Lua behavior plugin owns both clocks and teardown', () async {
    final scheduler = LuaBehaviorScheduler();
    final app = GameApp(fixedDelta: .05)
      ..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
    final entity = app.context.world.create([ScriptProperties()]);
    final failureBinding = app.context.resources
        .get<NativeEventBindingRegistry>()
        .byName('lua_behavior_failure');
    expect(failureBinding?.eventType, LuaBehaviorFailure);
    expect(failureBinding?.schema['allow_extra'], isFalse);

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

  test('lua_behavior components attach, hot replace, and detach VMs', () async {
    final scheduler = LuaBehaviorScheduler();
    final app = GameApp()..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
    final entity = app.context.world.create([
      ScriptProperties(),
      const LuaBehaviorScript.inline('''
        function ready(entity)
          entity_set_property(entity, 'version', 1)
        end
        function update(entity, delta)
          entity_set_property(entity, 'updated', true)
        end
        function exit(entity)
          entity_set_property(entity, 'exited_v1', true)
        end
      '''),
    ]);

    app.update(0);
    final attachments = app.context.resources.get<LuaBehaviorAttachments>();
    await attachments.idle;
    expect(scheduler.length, 1);
    expect(
      app.context.world.get<ScriptProperties>(entity).values['version'],
      1,
    );

    app.update(.01);
    await scheduler.idle;
    expect(
      app.context.world.get<ScriptProperties>(entity).values['updated'],
      isTrue,
    );

    app.context.world.add(
      entity,
      const LuaBehaviorScript.inline('''
        function ready(entity)
          entity_set_property(entity, 'version', 2)
        end
        function exit(entity)
          entity_set_property(entity, 'exited_v2', true)
        end
      '''),
    );
    app.update(0);
    await attachments.idle;
    final values = app.context.world.get<ScriptProperties>(entity).values;
    expect(values['exited_v1'], isTrue);
    expect(values['version'], 2);

    app.context.world.remove<LuaBehaviorScript>(entity);
    app.update(0);
    await attachments.idle;
    expect(values['exited_v2'], isTrue);
    expect(scheduler.length, 0);
    await app.dispose();
  });

  test(
    'attachment synchronization settles recursively added behaviors',
    () async {
      final scheduler = LuaBehaviorScheduler();
      final app = GameApp()..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
      final child = app.context.world.create([ScriptProperties()]);
      app.context.world.create([
        ScriptProperties({'child': child.id}),
        const LuaBehaviorScript.inline('''
        function ready(entity)
          local child = entity_get_property(entity, 'child')
          Commands.add(child, 'lua_behavior', {
            source = "function ready(entity) entity_set_property(entity, 'nested_ready', true) end",
          })
        end
      '''),
      ]);

      await app.context.resources.get<LuaBehaviorAttachments>().synchronize(
        app.context,
      );

      expect(scheduler.length, 2);
      expect(
        app.context.world.get<ScriptProperties>(child).values['nested_ready'],
        isTrue,
      );
      await app.dispose();
    },
  );

  test(
    'lua_behavior components load scripts through the asset server',
    () async {
      final scheduler = LuaBehaviorScheduler();
      final app = GameApp()
        ..addPlugin(
          AssetPlugin(
            source: MemoryAssetSource({
              'scripts/orbit.lua': utf8.encode('''
              function ready(entity)
                entity_set_property(entity, 'loaded_from_asset', true)
              end
            '''),
            }),
          ),
        )
        ..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
      final entity = app.context.world.create([
        ScriptProperties(),
        const LuaBehaviorScript.asset('scripts/orbit.lua'),
      ]);

      app.update(0);
      await app.context.resources.get<LuaBehaviorAttachments>().idle;

      expect(scheduler.length, 1);
      expect(
        app.context.world
            .get<ScriptProperties>(entity)
            .values['loaded_from_asset'],
        isTrue,
      );
      final assets = app.context.resources.get<AssetServer>();
      final whileAttached = await assets.collectUnused();
      expect(whileAttached.retained, 1);
      expect(whileAttached.removed, isEmpty);

      app.context.world.remove<LuaBehaviorScript>(entity);
      app.update(0);
      await app.context.resources.get<LuaBehaviorAttachments>().idle;
      final afterDetach = await assets.collectUnused();
      expect(afterDetach.retained, 0);
      expect(afterDetach.removed.map((asset) => asset.path), [
        'scripts/orbit.lua',
      ]);
      await app.dispose();
    },
  );

  test(
    'idle behavior reconciliation processes no unchanged entities',
    () async {
      final app = GameApp()..addPlugin(LuaBehaviorPlugin());
      for (var index = 0; index < 256; index++) {
        app.context.world.create([
          const LuaBehaviorScript.inline('', enabled: false),
        ]);
      }
      final attachments = app.context.resources.get<LuaBehaviorAttachments>();
      await attachments.synchronize(app.context);
      final settled = attachments.diagnostics;
      expect(settled.tracked, 256);
      expect(settled.processedChanges, 256);
      expect(settled.overflowScans, 0);

      for (var frame = 0; frame < 20; frame++) {
        app.update(0);
      }

      final idle = attachments.diagnostics;
      expect(idle.incrementalReads, settled.incrementalReads + 20);
      expect(idle.processedChanges, settled.processedChanges);
      expect(idle.overflowScans, 0);
      await app.dispose();
    },
  );

  test('behavior reconciliation recovers from truncated removals', () async {
    final context = EngineContext(world: World(maxRetainedRemovalsPerType: 1));
    final app = GameApp(context: context)..addPlugin(LuaBehaviorPlugin());
    for (var index = 0; index < 3; index++) {
      final entity = context.world.create([
        const LuaBehaviorScript.inline('', enabled: false),
      ]);
      context.world.destroy(entity);
    }
    final live = context.world.create([
      const LuaBehaviorScript.inline('', enabled: false),
    ]);
    final attachments = context.resources.get<LuaBehaviorAttachments>();

    await attachments.synchronize(context);

    expect(attachments.entities, {live});
    expect(attachments.diagnostics.overflowScans, 1);
    await app.dispose();
  });

  test('rapid behavior replacements serialize per entity', () async {
    final scheduler = _SerialProbeScheduler();
    final app = GameApp()..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
    final entity = app.context.world.create([
      ScriptProperties(),
      const LuaBehaviorScript.inline('''
        function ready(entity)
          entity_set_property(entity, 'serial_version', 1)
        end
      '''),
    ]);
    final attachments = app.context.resources.get<LuaBehaviorAttachments>();
    app.update(0);
    await scheduler.firstStarted.future;

    app.context.world.add(
      entity,
      const LuaBehaviorScript.inline('''
        function ready(entity)
          entity_set_property(entity, 'serial_version', 2)
        end
      '''),
    );
    app.update(0);
    await Future<void>.delayed(Duration.zero);
    expect(scheduler.attachCalls, 1);

    scheduler.releaseFirst.complete();
    await attachments.idle;

    expect(scheduler.attachCalls, 2);
    expect(scheduler.maxConcurrentAttaches, 1);
    expect(
      app.context.world.get<ScriptProperties>(entity).values['serial_version'],
      2,
    );
    await app.dispose();
  });

  test('modified behavior assets hot-replace their attached VM', () async {
    final source = MemoryAssetSource({
      'scripts/hot.lua': utf8.encode('''
        function ready(entity)
          entity_set_property(entity, 'asset_version', 1)
          entity_set_property(entity, 'asset_ticks', 0)
        end
        function update(entity, delta)
          entity_set_property(
            entity,
            'asset_ticks',
            entity_get_property(entity, 'asset_ticks') + 1
          )
        end
        function exit(entity)
          entity_set_property(entity, 'asset_v1_exited', true)
        end
      '''),
    });
    final scheduler = LuaBehaviorScheduler();
    final app = GameApp()
      ..addPlugin(AssetPlugin(source: source))
      ..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
    final entity = app.context.world.create([
      ScriptProperties(),
      const LuaBehaviorScript.asset('scripts/hot.lua'),
    ]);
    final attachments = app.context.resources.get<LuaBehaviorAttachments>();
    await attachments.synchronize(app.context);
    final values = app.context.world.get<ScriptProperties>(entity).values;
    expect(values['asset_version'], 1);

    final assets = app.context.resources.get<AssetServer>();
    final handle = assets.handles<TextAsset>().single;
    source.assets['scripts/hot.lua'] = Uint8List.fromList(
      utf8.encode('function ready('),
    );
    await assets.reload(handle);
    await attachments.synchronize(app.context);

    expect(values['asset_version'], 1);
    expect(values['asset_v1_exited'], isNull);
    expect(scheduler.length, 1);
    app.update(.01);
    await scheduler.idle;
    expect(values['asset_ticks'], 1);
    final failures = app.context.events.readSince<LuaBehaviorFailure>(0).events;
    expect(
      failures.where((event) => event.phase == LuaBehaviorFailurePhase.load),
      hasLength(1),
    );

    source.assets['scripts/hot.lua'] = Uint8List.fromList(
      utf8.encode('''
        function ready(entity)
          entity_set_property(entity, 'asset_version', 2)
        end
      '''),
    );
    await assets.reload(handle);
    await attachments.synchronize(app.context);

    expect(values['asset_v1_exited'], isTrue);
    expect(values['asset_version'], 2);
    expect(scheduler.length, 1);
    await app.dispose();
  });

  test(
    'scene archive instances automatically attach restored behaviors',
    () async {
      final source = MemoryAssetSource({
        'scripts/archived.lua': utf8.encode('''
        function ready(entity)
          entity_set_property(entity, 'archive_behavior_ready', true)
        end
      '''),
      });
      final scheduler = LuaBehaviorScheduler();
      final app = GameApp()
        ..addPlugin(AssetPlugin(source: source))
        ..addPlugin(const SceneArchiveAssetPlugin())
        ..addPlugin(LuaBehaviorPlugin(scheduler: scheduler));
      final authoredWorld = World();
      final authoredTree = SceneTree();
      final authored = authoredWorld.create([
        const LuaBehaviorScript.asset('scripts/archived.lua'),
      ]);
      authoredTree.register('/root/archived-agent', authored);
      final snapshot = SceneArchive(
        app.context.resources.get<SceneArchiveCodecRegistry>(),
      ).capture(authoredWorld, authoredTree);
      final entityRecord =
          (snapshot['entities']! as List<Object?>).single
              as Map<String, Object?>;
      expect(
        (entityRecord['native_components']! as Map)['lua_behavior'],
        containsPair('asset', 'scripts/archived.lua'),
      );

      final instance = app.context.resources.get<SceneArchiveSpawner>().spawn(
        SceneArchiveAsset(snapshot),
        pathPrefix: '/root/instance',
      );
      await app.context.resources.get<LuaBehaviorAttachments>().synchronize(
        app.context,
      );

      final restored = instance.entities.single;
      expect(scheduler.contains(restored), isTrue);
      expect(
        app.context.world
            .get<ScriptProperties>(restored)
            .values['archive_behavior_ready'],
        isTrue,
      );
      await app.dispose();
    },
  );
}

class _SerialProbeScheduler extends LuaBehaviorScheduler {
  final Completer<void> firstStarted = Completer<void>();
  final Completer<void> releaseFirst = Completer<void>();
  int attachCalls = 0;
  int _activeAttaches = 0;
  int maxConcurrentAttaches = 0;

  @override
  Future<void> attach({
    required Entity entity,
    required LuaBehaviorRuntime runtime,
    required String source,
    String? scriptPath,
  }) async {
    attachCalls++;
    _activeAttaches++;
    if (_activeAttaches > maxConcurrentAttaches) {
      maxConcurrentAttaches = _activeAttaches;
    }
    try {
      if (attachCalls == 1) {
        firstStarted.complete();
        await releaseFirst.future;
      }
      await super.attach(
        entity: entity,
        runtime: runtime,
        source: source,
        scriptPath: scriptPath,
      );
    } finally {
      _activeAttaches--;
    }
  }
}

class _DelayedFixedRuntime extends LuaBehaviorRuntime {
  _DelayedFixedRuntime(super.engine);
  final started = Completer<void>();
  final release = Completer<void>();
  @override
  Future<Object?> fixedUpdate(Entity entity, double delta) async {
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    return super.fixedUpdate(entity, delta);
  }
}
