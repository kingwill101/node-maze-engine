import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../engine/app.dart';
import '../engine/events.dart';
import '../engine/plugin.dart';
import '../engine/resources.dart';
import '../engine/tasks.dart';

enum AssetLoadState { notLoaded, loading, loaded, failed }

/// Stable, typed identity for one cached asset.
class AssetHandle<T extends Object> {
  const AssetHandle._(this.id, this.path);

  final int id;
  final String path;

  @override
  bool operator ==(Object other) =>
      other is AssetHandle<T> && other.id == id && other.path == path;

  @override
  int get hashCode => Object.hash(T, id, path);

  @override
  String toString() => 'AssetHandle<$T>($id, $path)';
}

/// Type-erased asset identity used by dependency inspectors and tooling.
class AssetReference {
  const AssetReference({
    required this.id,
    required this.path,
    required this.type,
  });

  final int id;
  final String path;
  final Type type;
}

/// Aggregate readiness for a heterogeneous set of assets and dependencies.
class AssetGroupProgress {
  const AssetGroupProgress({
    required this.total,
    required this.loaded,
    required this.loading,
    required this.notLoaded,
    required this.failed,
  });

  final int total;
  final int loaded;
  final int loading;
  final int notLoaded;
  final int failed;

  double get fraction => total == 0 ? 1 : loaded / total;

  AssetLoadState get state {
    if (failed > 0) return AssetLoadState.failed;
    if (notLoaded > 0) return AssetLoadState.notLoaded;
    if (loading > 0) return AssetLoadState.loading;
    return AssetLoadState.loaded;
  }
}

/// Mutable scene/package preload set which may contain different asset types.
///
/// Progress and waiting include the transitive dependency closure of every
/// member. Adding a member while [wait] is active extends that same wait.
class AssetLoadGroup {
  AssetLoadGroup._(this._server);

  final AssetServer _server;
  final Map<_AssetKey, int> _members = {};
  int _revision = 0;

  int get length => _members.length;
  bool get isEmpty => _members.isEmpty;
  AssetGroupProgress get progress => _server._groupProgress(this);
  List<AssetReference> get members => _server._groupMembers(this);

  void add<T extends Object>(AssetHandle<T> handle) {
    _server._addToGroup(this, handle);
  }

  bool remove<T extends Object>(AssetHandle<T> handle) {
    _server._checkAlive();
    final removed = _members.remove(_AssetKey(T, handle.path)) != null;
    if (removed) _revision++;
    return removed;
  }

  void clear() {
    _server._checkAlive();
    if (_members.isEmpty) return;
    _members.clear();
    _revision++;
  }

  Future<void> wait() => _server._waitGroup(this);
}

/// Result of one dependency-aware unused-asset collection pass.
class AssetCollectionReport {
  const AssetCollectionReport({required this.removed, required this.retained});

  final List<AssetReference> removed;
  final int retained;
}

/// Explicit ownership domain for assets used by a scene, package, or system.
///
/// Retaining a root protects its current transitive dependency graph during
/// [AssetServer.collectUnused]. Releasing the scope does not synchronously
/// dispose assets; callers choose the safe collection boundary.
class AssetRetentionScope {
  AssetRetentionScope._(this._server, this.id, this.label);

  final AssetServer _server;
  final int id;
  final String label;
  final Map<_AssetKey, int> _members = {};
  bool _released = false;

  bool get isReleased => _released;
  int get length => _members.length;
  List<AssetReference> get members => _server._retentionMembers(this);

  void retain<T extends Object>(AssetHandle<T> handle) {
    _server._retain(this, handle);
  }

  bool unretain<T extends Object>(AssetHandle<T> handle) =>
      _server._unretain(this, handle);

  void release() => _server._releaseScope(this);
}

enum AssetEventKind { added, loaded, modified, failed, removed }

/// Delivered to waiters when an in-flight load cannot complete because its
/// asset was removed or the owning server shut down.
class AssetLoadCancelledException implements Exception {
  const AssetLoadCancelledException(this.handle, this.reason);

  final Object handle;
  final String reason;

  @override
  String toString() => 'Asset load cancelled for $handle: $reason';
}

class AssetEvent<T extends Object> {
  const AssetEvent(this.kind, this.handle, {this.error});

  final AssetEventKind kind;
  final AssetHandle<T> handle;
  final Object? error;
}

/// Optional lifecycle hook for assets owning native or external resources.
abstract interface class DisposableAsset {
  FutureOr<void> dispose();
}

/// Abstract byte source, allowing Flutter bundles, files, HTTP, and memory.
abstract interface class AssetSource {
  Future<Uint8List> read(String path);
}

class CallbackAssetSource implements AssetSource {
  const CallbackAssetSource(this.callback);

  final FutureOr<Uint8List> Function(String path) callback;

  @override
  Future<Uint8List> read(String path) async => callback(path);
}

class MemoryAssetSource implements AssetSource {
  MemoryAssetSource([Map<String, List<int>> assets = const {}])
    : assets = {
        for (final entry in assets.entries)
          entry.key: Uint8List.fromList(entry.value),
      };

  final Map<String, Uint8List> assets;

  @override
  Future<Uint8List> read(String path) async =>
      assets[path] ?? (throw StateError('Asset "$path" does not exist'));
}

class MissingAssetSource implements AssetSource {
  const MissingAssetSource();

  @override
  Future<Uint8List> read(String path) =>
      Future.error(StateError('No AssetSource is installed for "$path"'));
}

abstract interface class AssetLoader<T extends Object> {
  bool canLoad(String path);
  FutureOr<T> load(String path, AssetLoadContext context);
}

class AssetLoadContext {
  const AssetLoadContext(this.server, this.source) : _owner = null;
  const AssetLoadContext._(this.server, this.source, this._owner);

  final AssetServer server;
  final AssetSource source;
  final _AssetKey? _owner;

  Future<Uint8List> read(String path) => source.read(path);
  AssetHandle<T> load<T extends Object>(String path) =>
      server._loadDependency<T>(_owner, path);
  Future<T> wait<T extends Object>(AssetHandle<T> handle) =>
      server.wait(handle);
}

class BinaryAsset {
  const BinaryAsset(this.bytes);
  final Uint8List bytes;
}

class TextAsset {
  const TextAsset(this.text);
  final String text;
}

class BinaryAssetLoader implements AssetLoader<BinaryAsset> {
  const BinaryAssetLoader();

  @override
  bool canLoad(String path) => true;

  @override
  Future<BinaryAsset> load(String path, AssetLoadContext context) async =>
      BinaryAsset(await context.read(path));
}

class TextAssetLoader implements AssetLoader<TextAsset> {
  const TextAssetLoader({this.extensions = const {'.txt', '.json', '.lua'}});

  final Set<String> extensions;

  @override
  bool canLoad(String path) =>
      extensions.any((extension) => path.toLowerCase().endsWith(extension));

  @override
  Future<TextAsset> load(String path, AssetLoadContext context) async =>
      TextAsset(utf8.decode(await context.read(path)));
}

/// Typed bridge from asset completion into the ECS task synchronization point.
extension AssetTaskTracking on EcsTaskPool {
  EcsTaskHandle<T> trackAsset<T extends Object>(
    String label,
    AssetHandle<T> handle, {
    EcsTaskScope? scope,
    EcsTaskApply<T>? apply,
  }) {
    final assets = context.resources.get<AssetServer>();
    return track(
      label,
      assets.waitRecursive(handle),
      scope: scope,
      apply: apply,
    );
  }
}

/// Bevy-style typed asset cache with asynchronous loaders and stable handles.
class AssetServer implements DisposableResource {
  AssetServer(this.events, {this.source = const MissingAssetSource()});

  final EventBus events;
  final AssetSource source;
  final Map<Type, List<Object>> _loaders = {};
  final Map<_AssetKey, _AssetRecord<Object>> _records = {};
  final Map<_AssetKey, Set<_AssetKey>> _dependencies = {};
  final Map<_AssetKey, Set<_AssetKey>> _dependents = {};
  final Map<_AssetKey, int> _retainers = {};
  final Set<AssetRetentionScope> _retentionScopes = {};
  int _nextId = 1;
  int _nextRetentionScopeId = 1;
  bool _disposed = false;
  AssetReloadTransaction? _reloadTransaction;

  /// Starts an atomic cache transaction used by coordinated hot reload.
  AssetReloadTransaction beginReloadTransaction() {
    _checkAlive();
    if (_reloadTransaction != null) {
      throw StateError('An asset reload transaction is already active');
    }
    if (_records.values.any(
      (record) => record.state == AssetLoadState.loading,
    )) {
      throw StateError('Wait for active asset loads before hot reload');
    }
    final transaction = AssetReloadTransaction._(
      this,
      <_AssetKey, _AssetRecordSnapshot>{
        for (final entry in _records.entries)
          entry.key: _AssetRecordSnapshot(
            state: entry.value.state,
            value: entry.value.value,
            error: entry.value.error,
          ),
      },
      <_AssetKey, Set<_AssetKey>>{
        for (final entry in _dependencies.entries)
          entry.key: Set.of(entry.value),
      },
      <_AssetKey, Set<_AssetKey>>{
        for (final entry in _dependents.entries) entry.key: Set.of(entry.value),
      },
    );
    _reloadTransaction = transaction;
    return transaction;
  }

  void registerLoader<T extends Object>(AssetLoader<T> loader) =>
      (_loaders[T] ??= <Object>[]).add(loader);

  /// Creates a heterogeneous preload group owned by this server.
  AssetLoadGroup createGroup() {
    _checkAlive();
    return AssetLoadGroup._(this);
  }

  /// Creates an explicit ownership domain for dependency-aware collection.
  AssetRetentionScope createRetentionScope({String? label}) {
    _checkAlive();
    final id = _nextRetentionScopeId++;
    final normalizedLabel = label?.trim();
    final scope = AssetRetentionScope._(
      this,
      id,
      normalizedLabel?.isNotEmpty == true ? normalizedLabel! : 'scope-$id',
    );
    _retentionScopes.add(scope);
    return scope;
  }

  AssetHandle<T> load<T extends Object>(String path) {
    _checkAlive();
    final normalized = _normalize(path);
    final key = _AssetKey(T, normalized);
    final existing = _records[key];
    if (existing != null) return existing.handle as AssetHandle<T>;
    final handle = AssetHandle<T>._(_nextId++, normalized);
    final record = _AssetRecord<T>(handle);
    record.reload = () async => reload<T>(handle);
    record.remove = () async => remove<T>(handle);
    _records[key] = record as _AssetRecord<Object>;
    _start(record, modified: false);
    return handle;
  }

  AssetHandle<T> add<T extends Object>(T asset, {String? label}) {
    _checkAlive();
    final path = label ?? 'memory://${T.toString()}/$_nextId';
    final key = _AssetKey(T, path);
    final existing = _records[key];
    if (existing != null) {
      final typed = existing as _AssetRecord<T>;
      typed.generation++;
      _disposeReplacedValue(typed.value);
      typed
        ..value = asset
        ..state = AssetLoadState.loaded
        ..error = null;
      if (!typed.completer.isCompleted) typed.completer.complete(asset);
      events.emit(AssetEvent<T>(AssetEventKind.modified, typed.handle));
      return typed.handle;
    }
    final handle = AssetHandle<T>._(_nextId++, path);
    final record = _AssetRecord<T>(handle)
      ..value = asset
      ..state = AssetLoadState.loaded;
    record.remove = () async => remove<T>(handle);
    _records[key] = record as _AssetRecord<Object>;
    events.emit(AssetEvent<T>(AssetEventKind.added, handle));
    return handle;
  }

  AssetLoadState state<T extends Object>(AssetHandle<T> handle) =>
      _record(handle)?.state ?? AssetLoadState.notLoaded;

  /// Reports readiness across this asset and every transitive dependency.
  AssetLoadState recursiveState<T extends Object>(AssetHandle<T> handle) {
    final root = _AssetKey(T, handle.path);
    if (_record(handle) == null) return AssetLoadState.notLoaded;
    var sawLoading = false;
    var sawNotLoaded = false;
    var sawFailed = false;
    for (final key in _dependencyClosure(root)) {
      final state = _records[key]?.state ?? AssetLoadState.notLoaded;
      switch (state) {
        case AssetLoadState.failed:
          sawFailed = true;
        case AssetLoadState.notLoaded:
          sawNotLoaded = true;
        case AssetLoadState.loading:
          sawLoading = true;
        case AssetLoadState.loaded:
          break;
      }
    }
    if (sawFailed) return AssetLoadState.failed;
    if (sawNotLoaded) return AssetLoadState.notLoaded;
    return sawLoading ? AssetLoadState.loading : AssetLoadState.loaded;
  }

  T? get<T extends Object>(AssetHandle<T> handle) => _record(handle)?.value;

  Object? error<T extends Object>(AssetHandle<T> handle) =>
      _record(handle)?.error;

  Future<T> wait<T extends Object>(AssetHandle<T> handle) {
    final record = _record(handle);
    if (record == null) return Future.error(StateError('Unknown $handle'));
    if (record.value case final value?) return Future.value(value);
    if (record.state == AssetLoadState.failed) {
      return Future.error(record.error ?? StateError('Failed to load $handle'));
    }
    return record.completer.future;
  }

  /// Waits until [handle] and its complete live dependency graph are loaded.
  Future<T> waitRecursive<T extends Object>(AssetHandle<T> handle) async {
    _checkAlive();
    final root = _AssetKey(T, handle.path);
    final record = _record(handle);
    if (record == null) throw StateError('Unknown $handle');
    while (true) {
      final closure = _dependencyClosure(root);
      for (final key in closure) {
        final dependency = _records[key];
        if (dependency == null) {
          throw StateError('Dependency ${key.path} is not loaded');
        }
        if (dependency.state == AssetLoadState.failed) {
          throw dependency.error ?? StateError('Failed to load ${key.path}');
        }
        if (dependency.state == AssetLoadState.notLoaded) {
          throw StateError('Dependency ${key.path} is not loaded');
        }
        if (dependency.state == AssetLoadState.loading) {
          await dependency.completer.future;
        }
      }
      if (recursiveState(handle) == AssetLoadState.loaded) {
        return record.value ??
            (throw StateError('$handle completed without an asset value'));
      }
    }
  }

  Future<T> reload<T extends Object>(AssetHandle<T> handle) async {
    _checkAlive();
    final record = _record(handle);
    if (record == null) throw StateError('Unknown $handle');
    if (record.state == AssetLoadState.loading) {
      return record.completer.future;
    }
    record.resetCompleter();
    _start(record, modified: true);
    return record.completer.future;
  }

  Future<void> reloadPath(String path) async {
    final normalized = _normalize(path);
    var frontier = <_AssetKey>[
      for (final entry in _records.entries)
        if (entry.value.handle.path == normalized) entry.key,
    ];
    final visited = <_AssetKey>{};
    while (frontier.isNotEmpty) {
      frontier.sort(
        (first, second) =>
            _records[first]!.handle.id.compareTo(_records[second]!.handle.id),
      );
      for (final key in frontier) {
        if (visited.add(key)) await _reloadUntyped(_records[key]!);
      }
      final next = <_AssetKey>{};
      for (final key in frontier) {
        for (final dependent in _dependents[key] ?? const <_AssetKey>{}) {
          if (!visited.contains(dependent) && _records.containsKey(dependent)) {
            next.add(dependent);
          }
        }
      }
      frontier = next.toList();
    }
  }

  /// Returns direct dependencies captured during the handle's latest load.
  List<AssetReference> dependencies<T extends Object>(AssetHandle<T> handle) {
    final key = _AssetKey(T, handle.path);
    if (_record(handle) == null) return const [];
    return List.unmodifiable([
      for (final dependency in _dependencies[key] ?? const <_AssetKey>{})
        if (_records[dependency] case final record?)
          AssetReference(
            id: record.handle.id,
            path: record.handle.path,
            type: dependency.type,
          ),
    ]);
  }

  /// Returns direct loaded assets whose loaders requested [handle].
  List<AssetReference> dependents<T extends Object>(AssetHandle<T> handle) {
    final key = _AssetKey(T, handle.path);
    if (_record(handle) == null) return const [];
    return List.unmodifiable([
      for (final dependent in _dependents[key] ?? const <_AssetKey>{})
        if (_records[dependent] case final record?)
          AssetReference(
            id: record.handle.id,
            path: record.handle.path,
            type: dependent.type,
          ),
    ]);
  }

  Future<void> remove<T extends Object>(AssetHandle<T> handle) async {
    final key = _AssetKey(T, handle.path);
    final record = _records.remove(key) as _AssetRecord<T>?;
    if (record == null || record.handle.id != handle.id) return;
    _forgetRetentions(key);
    _clearDependencies(key);
    record.generation++;
    if (!record.completer.isCompleted) {
      record.completer.completeError(
        AssetLoadCancelledException(record.handle, 'asset removed'),
      );
    }
    await _disposeReplacedValue(record.value);
    events.emit(AssetEvent<T>(AssetEventKind.removed, handle));
  }

  Iterable<AssetHandle<T>> handles<T extends Object>() sync* {
    for (final entry in _records.entries) {
      if (entry.key.type == T) yield entry.value.handle as AssetHandle<T>;
    }
  }

  /// Removes every asset not protected by a live retention scope.
  ///
  /// Retained roots protect their complete current dependency closure. Assets
  /// are disposed dependent-first and in stable handle order within a layer.
  Future<AssetCollectionReport> collectUnused() async {
    _checkAlive();
    final protected = <_AssetKey>{};
    for (final key in _retainers.keys) {
      if (_records.containsKey(key)) {
        protected.addAll(_dependencyClosure(key).where(_records.containsKey));
      }
    }
    final remaining = <_AssetKey>{
      for (final key in _records.keys)
        if (!protected.contains(key)) key,
    };
    final removed = <AssetReference>[];
    while (remaining.isNotEmpty) {
      final layer =
          [
            for (final key in remaining)
              if ((_dependents[key] ?? const <_AssetKey>{}).every(
                (dependent) => !remaining.contains(dependent),
              ))
                key,
          ]..sort(
            (first, second) => _records[first]!.handle.id.compareTo(
              _records[second]!.handle.id,
            ),
          );
      if (layer.isEmpty) {
        throw StateError('Asset dependency graph contains a collection cycle');
      }
      for (final key in layer) {
        final record = _records[key]!;
        removed.add(
          AssetReference(
            id: record.handle.id,
            path: record.handle.path,
            type: key.type,
          ),
        );
        await record.remove();
        remaining.remove(key);
      }
    }
    return AssetCollectionReport(
      removed: List.unmodifiable(removed),
      retained: protected.length,
    );
  }

  _AssetRecord<T>? _record<T extends Object>(AssetHandle<T> handle) {
    final record = _records[_AssetKey(T, handle.path)];
    if (record == null || record.handle.id != handle.id) return null;
    return record as _AssetRecord<T>;
  }

  void _start<T extends Object>(
    _AssetRecord<T> record, {
    required bool modified,
  }) {
    final completer = record.completer;
    final owner = _AssetKey(T, record.handle.path);
    final previousDependencies = Set<_AssetKey>.of(
      _dependencies[owner] ?? const <_AssetKey>{},
    );
    _clearDependencies(owner);
    final loaders = (_loaders[T] ?? const <Object>[]).cast<AssetLoader<T>>();
    final loader = loaders
        .where((candidate) => candidate.canLoad(record.handle.path))
        .firstOrNull;
    if (loader == null) {
      final error = StateError(
        'No AssetLoader<$T> accepts "${record.handle.path}"',
      );
      record
        ..state = AssetLoadState.failed
        ..error = error;
      completer.completeError(error);
      events.emit(
        AssetEvent<T>(AssetEventKind.failed, record.handle, error: error),
      );
      return;
    }
    record
      ..state = AssetLoadState.loading
      ..error = null;
    final generation = ++record.generation;
    Future<T>.sync(
      () => loader.load(
        record.handle.path,
        AssetLoadContext._(this, source, owner),
      ),
    ).then(
      (asset) async {
        if (_disposed || record.generation != generation) {
          await _disposeValue(asset);
          return;
        }
        final previous = record.value;
        record
          ..value = asset
          ..state = AssetLoadState.loaded;
        await _disposeReplacedValue(previous);
        events.emit(
          AssetEvent<T>(
            modified ? AssetEventKind.modified : AssetEventKind.loaded,
            record.handle,
          ),
        );
        if (!completer.isCompleted) completer.complete(asset);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_disposed || record.generation != generation) return;
        if (modified && record.value != null) {
          _clearDependencies(owner);
          if (previousDependencies.isNotEmpty) {
            _dependencies[owner] = previousDependencies;
            for (final dependency in previousDependencies) {
              (_dependents[dependency] ??= <_AssetKey>{}).add(owner);
            }
          }
          record
            ..state = AssetLoadState.loaded
            ..error = null;
        } else {
          record
            ..state = AssetLoadState.failed
            ..error = error;
        }
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
        events.emit(
          AssetEvent<T>(AssetEventKind.failed, record.handle, error: error),
        );
      },
    );
  }

  Future<void> _reloadUntyped(_AssetRecord<Object> record) async {
    await record.reload();
  }

  AssetHandle<T> _loadDependency<T extends Object>(
    _AssetKey? owner,
    String path,
  ) {
    final handle = load<T>(path);
    if (owner != null) {
      _linkDependency(owner, _AssetKey(T, handle.path));
    }
    return handle;
  }

  void _linkDependency(_AssetKey owner, _AssetKey dependency) {
    if (owner == dependency || _reaches(dependency, owner)) {
      throw StateError(
        'Asset dependency cycle: ${owner.path} -> ${dependency.path}',
      );
    }
    (_dependencies[owner] ??= {}).add(dependency);
    (_dependents[dependency] ??= {}).add(owner);
  }

  bool _reaches(_AssetKey from, _AssetKey target) {
    final pending = <_AssetKey>[from];
    final visited = <_AssetKey>{};
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!visited.add(current)) continue;
      if (current == target) return true;
      pending.addAll(_dependencies[current] ?? const <_AssetKey>{});
    }
    return false;
  }

  List<_AssetKey> _dependencyClosure(_AssetKey root) {
    final result = <_AssetKey>[];
    final pending = <_AssetKey>[root];
    final visited = <_AssetKey>{};
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!visited.add(current)) continue;
      result.add(current);
      final dependencies =
          (_dependencies[current] ?? const <_AssetKey>{}).toList()
            ..sort((first, second) {
              final firstId = _records[first]?.handle.id ?? 0;
              final secondId = _records[second]?.handle.id ?? 0;
              return secondId.compareTo(firstId);
            });
      pending.addAll(dependencies);
    }
    return result;
  }

  void _addToGroup<T extends Object>(
    AssetLoadGroup group,
    AssetHandle<T> handle,
  ) {
    _checkAlive();
    final key = _AssetKey(T, handle.path);
    final record = _records[key];
    if (record == null || record.handle.id != handle.id) {
      throw StateError('Unknown $handle');
    }
    if (!group._members.containsKey(key)) {
      group._members[key] = handle.id;
      group._revision++;
    }
  }

  Set<_AssetKey> _groupClosure(AssetLoadGroup group) {
    final closure = <_AssetKey>{};
    for (final member in group._members.keys) {
      closure.addAll(_dependencyClosure(member));
    }
    return closure;
  }

  AssetGroupProgress _groupProgress(AssetLoadGroup group) {
    _checkAlive();
    var loaded = 0;
    var loading = 0;
    var notLoaded = 0;
    var failed = 0;
    for (final key in _groupClosure(group)) {
      switch (_records[key]?.state ?? AssetLoadState.notLoaded) {
        case AssetLoadState.loaded:
          loaded++;
        case AssetLoadState.loading:
          loading++;
        case AssetLoadState.notLoaded:
          notLoaded++;
        case AssetLoadState.failed:
          failed++;
      }
    }
    return AssetGroupProgress(
      total: loaded + loading + notLoaded + failed,
      loaded: loaded,
      loading: loading,
      notLoaded: notLoaded,
      failed: failed,
    );
  }

  List<AssetReference> _groupMembers(AssetLoadGroup group) {
    _checkAlive();
    return List.unmodifiable([
      for (final entry in group._members.entries)
        AssetReference(
          id: entry.value,
          path: entry.key.path,
          type: entry.key.type,
        ),
    ]);
  }

  Future<void> _waitGroup(AssetLoadGroup group) async {
    _checkAlive();
    while (true) {
      final revision = group._revision;
      final closure = _groupClosure(group).toList()
        ..sort(
          (first, second) => (_records[first]?.handle.id ?? 0).compareTo(
            _records[second]?.handle.id ?? 0,
          ),
        );
      for (final key in closure) {
        final record = _records[key];
        if (record == null || record.state == AssetLoadState.notLoaded) {
          throw StateError('Asset ${key.path} is not loaded');
        }
        if (record.state == AssetLoadState.failed) {
          throw record.error ?? StateError('Failed to load ${key.path}');
        }
        if (record.state == AssetLoadState.loading) {
          await record.completer.future;
        }
      }
      if (revision == group._revision &&
          group.progress.state == AssetLoadState.loaded) {
        return;
      }
    }
  }

  void _retain<T extends Object>(
    AssetRetentionScope scope,
    AssetHandle<T> handle,
  ) {
    _checkAlive();
    if (scope._released || !_retentionScopes.contains(scope)) {
      throw StateError('Asset retention scope ${scope.label} is released');
    }
    final key = _AssetKey(T, handle.path);
    final record = _records[key];
    if (record == null || record.handle.id != handle.id) {
      throw StateError('Unknown $handle');
    }
    if (!scope._members.containsKey(key)) {
      scope._members[key] = handle.id;
      _retainers[key] = (_retainers[key] ?? 0) + 1;
    }
  }

  bool _unretain<T extends Object>(
    AssetRetentionScope scope,
    AssetHandle<T> handle,
  ) {
    _checkAlive();
    if (scope._released || !_retentionScopes.contains(scope)) return false;
    final key = _AssetKey(T, handle.path);
    if (scope._members.remove(key) == null) return false;
    _decrementRetainer(key);
    return true;
  }

  void _releaseScope(AssetRetentionScope scope) {
    if (scope._released) return;
    scope._released = true;
    _retentionScopes.remove(scope);
    for (final key in scope._members.keys) {
      _decrementRetainer(key);
    }
    scope._members.clear();
  }

  void _decrementRetainer(_AssetKey key) {
    final count = _retainers[key];
    if (count == null || count <= 1) {
      _retainers.remove(key);
    } else {
      _retainers[key] = count - 1;
    }
  }

  void _forgetRetentions(_AssetKey key) {
    _retainers.remove(key);
    for (final scope in _retentionScopes) {
      scope._members.remove(key);
    }
  }

  List<AssetReference> _retentionMembers(AssetRetentionScope scope) {
    if (scope._released) return const [];
    _checkAlive();
    return List.unmodifiable([
      for (final entry in scope._members.entries)
        AssetReference(
          id: entry.value,
          path: entry.key.path,
          type: entry.key.type,
        ),
    ]);
  }

  void _clearDependencies(_AssetKey owner) {
    final dependencies = _dependencies.remove(owner);
    if (dependencies == null) return;
    for (final dependency in dependencies) {
      final dependents = _dependents[dependency];
      dependents?.remove(owner);
      if (dependents?.isEmpty ?? false) _dependents.remove(dependency);
    }
  }

  static String _normalize(String path) {
    final parts = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..' && parts.isNotEmpty) {
        parts.removeLast();
      } else if (part != '..') {
        parts.add(part);
      }
    }
    return parts.join('/');
  }

  void _checkAlive() {
    if (_disposed) throw StateError('AssetServer is disposed');
  }

  static Future<void> _disposeValue(Object? value) async {
    if (value is DisposableAsset) await value.dispose();
  }

  Future<void> _disposeReplacedValue(Object? value) async {
    if (value == null) return;
    final transaction = _reloadTransaction;
    if (transaction != null) {
      transaction._retained.add(value);
      return;
    }
    await _disposeValue(value);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final scope in _retentionScopes.toList()) {
      _releaseScope(scope);
    }
    for (final record in _records.values) {
      record.generation++;
      if (!record.completer.isCompleted) {
        record.completer.completeError(
          AssetLoadCancelledException(record.handle, 'asset server disposed'),
        );
      }
      await _disposeValue(record.value);
    }
    _records.clear();
    _loaders.clear();
    _dependencies.clear();
    _dependents.clear();
    _retainers.clear();
  }
}

final class _AssetRecordSnapshot {
  const _AssetRecordSnapshot({
    required this.state,
    required this.value,
    required this.error,
  });
  final AssetLoadState state;
  final Object? value;
  final Object? error;
}

/// Atomic boundary for one coordinated group of asset replacements.
final class AssetReloadTransaction {
  AssetReloadTransaction._(
    this._server,
    this._records,
    this._dependencies,
    this._dependents,
  );

  final AssetServer _server;
  final Map<_AssetKey, _AssetRecordSnapshot> _records;
  final Map<_AssetKey, Set<_AssetKey>> _dependencies;
  final Map<_AssetKey, Set<_AssetKey>> _dependents;
  final Set<Object> _retained = LinkedHashSet<Object>.identity();
  bool _finished = false;

  bool get isFinished => _finished;

  Future<void> commit() async {
    _requireActive();
    _finished = true;
    _server._reloadTransaction = null;
    for (final value in _retained) {
      try {
        await AssetServer._disposeValue(value);
      } catch (_) {
        // The replacement is committed; disposal cannot safely resurrect it.
      }
    }
    _retained.clear();
  }

  Future<void> rollback() async {
    _requireActive();
    _finished = true;
    _server._reloadTransaction = null;
    final currentEntries = _server._records.entries.toList(growable: false);
    for (final entry in currentEntries) {
      final previous = _records[entry.key];
      if (previous == null) {
        _server._records.remove(entry.key);
        await AssetServer._disposeValue(entry.value.value);
        continue;
      }
      final record = entry.value;
      if (!identical(record.value, previous.value)) {
        await AssetServer._disposeValue(record.value);
      }
      record.generation++;
      record
        ..state = previous.state
        ..value = previous.value
        ..error = previous.error
        ..resetCompleter();
      if (previous.value != null) {
        record.completer.complete(previous.value);
      } else if (previous.state == AssetLoadState.failed) {
        record.completer.completeError(
          previous.error ?? StateError('Asset load failed before reload'),
        );
      }
    }
    _server._dependencies
      ..clear()
      ..addAll({
        for (final entry in _dependencies.entries)
          entry.key: Set.of(entry.value),
      });
    _server._dependents
      ..clear()
      ..addAll({
        for (final entry in _dependents.entries) entry.key: Set.of(entry.value),
      });
    _retained.clear();
  }

  void _requireActive() {
    if (_finished || !identical(_server._reloadTransaction, this)) {
      throw StateError('Asset reload transaction is no longer active');
    }
  }
}

class AssetPlugin implements GamePlugin {
  const AssetPlugin({this.source = const MissingAssetSource()});

  final AssetSource source;

  @override
  String get name => 'node.assets';

  @override
  void build(GameApp app) {
    final server = AssetServer(app.context.events, source: source)
      ..registerLoader(const BinaryAssetLoader())
      ..registerLoader(const TextAssetLoader());
    app.insertResource(server);
  }
}

class _AssetKey {
  const _AssetKey(this.type, this.path);
  final Type type;
  final String path;

  @override
  bool operator ==(Object other) =>
      other is _AssetKey && other.type == type && other.path == path;

  @override
  int get hashCode => Object.hash(type, path);
}

class _AssetRecord<T extends Object> {
  _AssetRecord(this.handle) {
    _observeErrors(completer.future);
  }

  final AssetHandle<T> handle;
  AssetLoadState state = AssetLoadState.loading;
  T? value;
  Object? error;
  int generation = 0;
  Completer<T> completer = Completer<T>();
  late Future<void> Function() reload;
  late Future<void> Function() remove;

  void resetCompleter() {
    completer = Completer<T>();
    _observeErrors(completer.future);
  }

  static void _observeErrors<T>(Future<T> future) {
    future.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }
}
