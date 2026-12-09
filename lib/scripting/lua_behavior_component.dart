import 'dart:async';

import '../assets/assets.dart';
import '../engine/entity.dart';
import '../engine/events.dart';
import '../engine/system.dart';
import '../engine/world.dart';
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
class LuaBehaviorAttachmentDiagnostics {
  const LuaBehaviorAttachmentDiagnostics({
    required this.tracked,
    required this.pending,
    required this.incrementalReads,
    required this.processedChanges,
    required this.assetReloads,
    required this.overflowScans,
  });

  final int tracked;
  final int pending;
  final int incrementalReads;
  final int processedChanges;
  final int assetReloads;
  final int overflowScans;
}

class LuaBehaviorAttachments {
  final Map<Entity, LuaBehaviorScript> _seen = {};
  final Map<Entity, int> _revisions = {};
  final Map<Entity, Future<void>> _pending = {};
  final Map<Entity, AssetRetentionScope> _assetScopes = {};
  final EventReader<AssetEvent<TextAsset>> _assetEvents = EventReader();
  final EventReader<LuaBehaviorFailure> _failures = EventReader();
  final ComponentChangeCursor<LuaBehaviorScript> _changes =
      ComponentChangeCursor();
  int _incrementalReads = 0;
  int _processedChanges = 0;
  int _assetReloads = 0;
  int _overflowScans = 0;

  int get pending => _pending.length;
  Set<Entity> get entities => Set.unmodifiable(_seen.keys);
  LuaBehaviorAttachmentDiagnostics get diagnostics =>
      LuaBehaviorAttachmentDiagnostics(
        tracked: _seen.length,
        pending: _pending.length,
        incrementalReads: _incrementalReads,
        processedChanges: _processedChanges,
        assetReloads: _assetReloads,
        overflowScans: _overflowScans,
      );

  Future<void> get idle async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.values.toList(growable: false));
    }
  }

  /// Reattaches every tracked behavior backed by one of [paths].
  Future<void> reloadPaths(
    EngineContext context,
    Iterable<String> paths,
  ) async {
    final requested = paths.toSet();
    if (requested.isEmpty) return;
    final scheduler = context.resources.get<LuaBehaviorScheduler>();
    final tasks = <Future<void>>[];
    for (final entry in _seen.entries.toList(growable: false)) {
      final path = entry.value.assetPath;
      if (path != null && requested.contains(path)) {
        _assetReloads++;
        final revision = (_revisions[entry.key] ?? 0) + 1;
        _revisions[entry.key] = revision;
        tasks.add(
          _replaceTask(
            entry.key,
            () => _attach(
              context,
              scheduler,
              entry.key,
              entry.value,
              revision,
              propagateErrors: true,
            ),
          ),
        );
      }
    }
    await Future.wait(tasks);
  }

  /// Reconciles until behaviors spawned by other behavior `ready` hooks have
  /// also loaded. Useful at explicit loading and scene-transition boundaries.
  Future<void> synchronize(EngineContext context) async {
    while (true) {
      reconcile(context);
      await idle;
      final current = <Entity, LuaBehaviorScript>{
        for (final (entity, script) in context.world.query<LuaBehaviorScript>())
          entity: script,
      };
      if (current.length == _seen.length &&
          current.entries.every((entry) => _seen[entry.key] == entry.value)) {
        return;
      }
    }
  }

  void reconcile(EngineContext context) {
    final scheduler = context.resources.get<LuaBehaviorScheduler>();
    for (final failure in context.events.read(_failures)) {
      if (!scheduler.contains(failure.entity)) {
        _releaseAssetScope(failure.entity);
      }
    }
    final modifiedAssets = {
      for (final event in context.events.read(_assetEvents))
        if (event.kind == AssetEventKind.modified) event.handle.path,
    };
    final changes = context.world.readChanges(_changes);
    _incrementalReads++;
    if (changes.missedRemovals > 0) {
      _overflowScans++;
      _fullReconcile(context, scheduler, modifiedAssets);
      return;
    }

    for (final entity in changes.removed) {
      _processedChanges++;
      _remove(context, scheduler, entity);
    }
    final desired = <Entity, LuaBehaviorScript>{
      for (final entry in changes.changed) entry.$1: entry.$2,
    };
    if (modifiedAssets.isNotEmpty) {
      for (final entry in _seen.entries) {
        final path = entry.value.assetPath;
        if (path == null || !modifiedAssets.contains(path)) continue;
        final current = context.world.maybeGet<LuaBehaviorScript>(entry.key);
        if (current != null) {
          desired[entry.key] = current;
          _assetReloads++;
        }
      }
    }
    for (final entry in desired.entries) {
      _processedChanges++;
      _apply(context, scheduler, entry.key, entry.value);
    }
  }

  void _fullReconcile(
    EngineContext context,
    LuaBehaviorScheduler scheduler,
    Set<String> modifiedAssets,
  ) {
    final current = <Entity, LuaBehaviorScript>{
      for (final (entity, script) in context.world.query<LuaBehaviorScript>())
        entity: script,
    };
    for (final entity in _seen.keys.toList(growable: false)) {
      if (!current.containsKey(entity)) {
        _processedChanges++;
        _remove(context, scheduler, entity);
      }
    }
    for (final entry in current.entries) {
      final path = entry.value.assetPath;
      if (_seen[entry.key] != entry.value ||
          (path != null && modifiedAssets.contains(path))) {
        _processedChanges++;
        _apply(context, scheduler, entry.key, entry.value);
      }
    }
  }

  void _remove(
    EngineContext context,
    LuaBehaviorScheduler scheduler,
    Entity entity,
  ) {
    _seen.remove(entity);
    _revisions[entity] = (_revisions[entity] ?? 0) + 1;
    _replaceTask(entity, () => _detach(context, scheduler, entity));
  }

  void _apply(
    EngineContext context,
    LuaBehaviorScheduler scheduler,
    Entity entity,
    LuaBehaviorScript script,
  ) {
    _seen[entity] = script;
    final revision = (_revisions[entity] ?? 0) + 1;
    _revisions[entity] = revision;
    _replaceTask(
      entity,
      () => script.enabled
          ? _attach(context, scheduler, entity, script, revision)
          : _detach(context, scheduler, entity),
    );
  }

  Future<void> _replaceTask(Entity entity, Future<void> Function() operation) {
    final previous = _pending[entity];
    late final Future<void> task;
    task = (previous ?? Future<void>.value()).then((_) => operation());
    _pending[entity] = task;
    void clear() {
      if (identical(_pending[entity], task)) _pending.remove(entity);
    }

    unawaited(
      task.then<void>(
        (_) => clear(),
        onError: (Object _, StackTrace _) => clear(),
      ),
    );
    return task;
  }

  Future<void> _attach(
    EngineContext context,
    LuaBehaviorScheduler scheduler,
    Entity entity,
    LuaBehaviorScript script,
    int revision, {
    bool propagateErrors = false,
  }) async {
    AssetRetentionScope? candidateScope;
    try {
      final source = script.source;
      final resolvedSource =
          source ??
          await () async {
            final assets = context.resources.maybeGet<AssetServer>();
            if (assets == null) {
              throw StateError(
                'Asset-backed Lua behavior requires AssetPlugin',
              );
            }
            final handle = assets.load<TextAsset>(script.assetPath!);
            candidateScope = assets.createRetentionScope(
              label: 'lua_behavior:${entity.id}',
            )..retain(handle);
            return (await assets.wait(handle)).text;
          }();
      if (_revisions[entity] != revision || _seen[entity] != script) {
        candidateScope?.release();
        return;
      }
      await scheduler.attach(
        entity: entity,
        runtime: LuaBehaviorRuntime(context, emitSignal: scheduler.emitSignal),
        source: resolvedSource,
        scriptPath: script.scriptPath ?? script.assetPath,
      );
      if (_revisions[entity] != revision || _seen[entity] != script) {
        await scheduler.detach(entity);
        candidateScope?.release();
      } else {
        final previousScope = _assetScopes.remove(entity);
        if (candidateScope != null) _assetScopes[entity] = candidateScope!;
        previousScope?.release();
      }
    } catch (error, stackTrace) {
      candidateScope?.release();
      if (!scheduler.contains(entity)) _releaseAssetScope(entity);
      context.events.emitTo(
        entity,
        LuaBehaviorFailure(
          entity: entity,
          phase: LuaBehaviorFailurePhase.load,
          error: error,
          stackTrace: stackTrace,
        ),
      );
      if (propagateErrors) Error.throwWithStackTrace(error, stackTrace);
    }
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
    } finally {
      _releaseAssetScope(entity);
    }
  }

  void _releaseAssetScope(Entity entity) =>
      _assetScopes.remove(entity)?.release();
}

class LuaBehaviorAttachmentSystem implements EngineSystem {
  const LuaBehaviorAttachmentSystem();

  @override
  void update(EngineContext context, double deltaSeconds) =>
      context.resources.get<LuaBehaviorAttachments>().reconcile(context);
}
