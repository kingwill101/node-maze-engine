import 'dart:async';

import '../assets/assets.dart';
import '../engine/entity.dart';
import '../engine/system.dart';
import 'lua_behavior_runtime.dart';
import 'lua_behavior_scheduler.dart';

/// Data-driven script attachment authored by Lua, prefabs, or scene archives.
class LuaBehaviorScript {
  const LuaBehaviorScript.inline(
    this.source, {
    this.scriptPath,
    this.enabled = true,
  }) : assetPath = null;

  const LuaBehaviorScript.asset(
    this.assetPath, {
    this.scriptPath,
    this.enabled = true,
  }) : source = null;

  final String? source;
  final String? assetPath;
  final String? scriptPath;
  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is LuaBehaviorScript &&
      source == other.source &&
      assetPath == other.assetPath &&
      scriptPath == other.scriptPath &&
      enabled == other.enabled;

  @override
  int get hashCode => Object.hash(source, assetPath, scriptPath, enabled);
}

/// Tracks asynchronous component-driven loads and hot replacements.
class LuaBehaviorAttachments {
  final Map<Entity, LuaBehaviorScript> _seen = {};
  final Map<Entity, int> _revisions = {};
  final Map<Entity, Future<void>> _pending = {};

  int get pending => _pending.length;
  Set<Entity> get entities => Set.unmodifiable(_seen.keys);

  Future<void> get idle async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.values.toList(growable: false));
    }
  }

  void reconcile(EngineContext context) {
    final scheduler = context.resources.get<LuaBehaviorScheduler>();
    final current = <Entity, LuaBehaviorScript>{
      for (final (entity, script) in context.world.query<LuaBehaviorScript>())
        entity: script,
    };
    for (final entity in _seen.keys.toList(growable: false)) {
      if (current.containsKey(entity)) continue;
      _seen.remove(entity);
      _revisions[entity] = (_revisions[entity] ?? 0) + 1;
      _replaceTask(entity, _detach(context, scheduler, entity));
    }
    for (final entry in current.entries) {
      if (_seen[entry.key] == entry.value) continue;
      _seen[entry.key] = entry.value;
      final revision = (_revisions[entry.key] ?? 0) + 1;
      _revisions[entry.key] = revision;
      final task = entry.value.enabled
          ? _attach(context, scheduler, entry.key, entry.value, revision)
          : _detach(context, scheduler, entry.key);
      _replaceTask(entry.key, task);
    }
  }

  void _replaceTask(Entity entity, Future<void> task) {
    _pending[entity] = task;
    unawaited(
      task.whenComplete(() {
        if (identical(_pending[entity], task)) _pending.remove(entity);
      }),
    );
  }

  Future<void> _attach(
    EngineContext context,
    LuaBehaviorScheduler scheduler,
    Entity entity,
    LuaBehaviorScript script,
    int revision,
  ) async {
    try {
      final source = script.source ?? await _load(context, script.assetPath!);
      if (_revisions[entity] != revision || _seen[entity] != script) return;
      await scheduler.attach(
        entity: entity,
        runtime: LuaBehaviorRuntime(context, emitSignal: scheduler.emitSignal),
        source: source,
        scriptPath: script.scriptPath ?? script.assetPath,
      );
      if (_revisions[entity] != revision || _seen[entity] != script) {
        await scheduler.detach(entity);
      }
    } catch (error, stackTrace) {
      context.events.emitTo(
        entity,
        LuaBehaviorFailure(
          entity: entity,
          phase: LuaBehaviorFailurePhase.load,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  Future<String> _load(EngineContext context, String path) async {
    final assets = context.resources.maybeGet<AssetServer>();
    if (assets == null) {
      throw StateError('Asset-backed Lua behavior requires AssetPlugin');
    }
    return (await assets.wait(assets.load<TextAsset>(path))).text;
  }

  Future<void> _detach(
    EngineContext context,
    LuaBehaviorScheduler scheduler,
    Entity entity,
  ) async {
    try {
      await scheduler.detach(entity);
    } catch (error, stackTrace) {
      context.events.emitTo(
        entity,
        LuaBehaviorFailure(
          entity: entity,
          phase: LuaBehaviorFailurePhase.shutdown,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }
}

class LuaBehaviorAttachmentSystem implements EngineSystem {
  const LuaBehaviorAttachmentSystem();

  @override
  void update(EngineContext context, double deltaSeconds) =>
      context.resources.get<LuaBehaviorAttachments>().reconcile(context);
}
