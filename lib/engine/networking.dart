import 'dart:async';

import 'app.dart';
import 'component_binding.dart';
import 'context.dart';
import 'entity.dart';
import 'plugin.dart';
import 'world.dart';

extension type const NetworkPeerId(String value) implements String {
  static const server = NetworkPeerId('server');
}

extension type const NetworkEntityId(String value) implements String {}

/// Stable replicated identity and authority metadata attached to an entity.
final class NetworkIdentity {
  const NetworkIdentity({
    required this.id,
    required this.authority,
    this.owner,
    this.predicted = false,
  });

  final NetworkEntityId id;
  final NetworkPeerId authority;
  final NetworkPeerId? owner;
  final bool predicted;
}

typedef ReplicationEncode<T> = Object? Function(T value);
typedef ReplicationDecode<T> = T Function(Object? value);
typedef ReplicationInterpolate<T> = T Function(T a, T b, double alpha);

/// Type-erased component serializer used for network deltas.
final class ReplicatedComponentCodec<T> {
  const ReplicatedComponentCodec({
    required this.name,
    required this.key,
    required this.encode,
    required this.decode,
    this.interpolate,
  });

  final String name;
  final Object key;
  final ReplicationEncode<T> encode;
  final ReplicationDecode<T> decode;
  final ReplicationInterpolate<T>? interpolate;

  Object? encodeObject(Object? value) => encode(value as T);
  Object? decodeObject(Object? value) => decode(value);
}

final class ReplicationRegistry {
  final Map<String, ReplicatedComponentCodec<Object?>> _byName = {};
  final Map<Object, ReplicatedComponentCodec<Object?>> _byKey = {};
  final Set<RuntimeComponentKey> _automaticRuntimeKeys = {};

  Iterable<ReplicatedComponentCodec<Object?>> get codecs => _byName.values;

  void register<T>(ReplicatedComponentCodec<T> codec) {
    if (codec.name.trim().isEmpty) {
      throw ArgumentError.value(codec.name, 'codec.name');
    }
    if (_byName.containsKey(codec.name)) {
      throw StateError('Replication codec ${codec.name} is already registered');
    }
    if (_byKey.containsKey(codec.key)) {
      throw StateError(
        'Component ${codec.key} already has a replication codec',
      );
    }
    final erased = ReplicatedComponentCodec<Object?>(
      name: codec.name,
      key: codec.key,
      encode: codec.encodeObject,
      decode: codec.decodeObject,
      interpolate: codec.interpolate == null
          ? null
          : (a, b, alpha) => codec.interpolate!(a as T, b as T, alpha),
    );
    _byName[codec.name] = erased;
    _byKey[codec.key] = erased;
  }

  bool unregister(String name) {
    final codec = _byName.remove(name);
    if (codec == null) return false;
    _byKey.remove(codec.key);
    return true;
  }

  ReplicatedComponentCodec<Object?> codecNamed(String name) =>
      _byName[name] ??
      (throw StateError('Unknown replication component $name'));

  ReplicatedComponentCodec<Object?>? codecForKey(Object key) => _byKey[key];

  /// Discovers Lua/runtime components declared with `{ replicate = true }`.
  void synchronizeRuntimeComponents(RuntimeComponentRegistry components) {
    final desired = <RuntimeComponentKey>{
      for (final descriptor in components.descriptors)
        if (descriptor.metadata case final Map metadata
            when metadata['replicate'] == true)
          descriptor.key,
    };
    for (final key in _automaticRuntimeKeys.difference(desired).toList()) {
      final codec = _byKey[key];
      if (codec != null) unregister(codec.name);
      _automaticRuntimeKeys.remove(key);
    }
    for (final key in desired.difference(_automaticRuntimeKeys)) {
      if (_byKey.containsKey(key)) continue;
      register<Object?>(
        ReplicatedComponentCodec(
          name: 'runtime:$key',
          key: key,
          encode: _deepCopy,
          decode: _deepCopy,
        ),
      );
      _automaticRuntimeKeys.add(key);
    }
  }
}

final class ReplicatedEntityDelta {
  const ReplicatedEntityDelta({
    required this.id,
    required this.authority,
    required this.owner,
    this.spawn = false,
    this.despawn = false,
    this.components = const {},
    this.removedComponents = const [],
  });

  final NetworkEntityId id;
  final NetworkPeerId authority;
  final NetworkPeerId? owner;
  final bool spawn;
  final bool despawn;
  final Map<String, Object?> components;
  final List<String> removedComponents;
}

sealed class NetworkMessage {
  const NetworkMessage();
}

final class ReplicationPacket extends NetworkMessage {
  const ReplicationPacket({
    required this.sender,
    required this.sequence,
    required this.tick,
    required this.entities,
    this.acknowledges,
  });

  final NetworkPeerId sender;
  final int sequence;
  final int tick;
  final int? acknowledges;
  final List<ReplicatedEntityDelta> entities;
}

final class RpcPacket extends NetworkMessage {
  const RpcPacket({
    required this.sender,
    required this.sequence,
    required this.name,
    required this.payload,
    this.target,
    this.reliable = true,
  });

  final NetworkPeerId sender;
  final int sequence;
  final String name;
  final Object? payload;
  final NetworkEntityId? target;
  final bool reliable;
}

final class NetworkEnvelope {
  const NetworkEnvelope(this.sender, this.message);

  final NetworkPeerId sender;
  final NetworkMessage message;
}

/// Pluggable message transport. Implementations may use WebSocket, WebRTC,
/// datagrams, platform channels, or an in-memory test link.
abstract interface class NetworkTransport {
  NetworkPeerId get localPeer;
  Stream<NetworkEnvelope> get messages;
  FutureOr<void> send(NetworkPeerId peer, NetworkMessage message);
}

/// Deterministic in-memory transport useful for tests and local multiplayer.
final class InMemoryNetworkHub {
  final Map<NetworkPeerId, _InMemoryNetworkTransport> _peers = {};

  NetworkTransport connect(NetworkPeerId peer) {
    if (_peers.containsKey(peer)) {
      throw StateError('Network peer $peer is already connected');
    }
    final transport = _InMemoryNetworkTransport(this, peer);
    _peers[peer] = transport;
    return transport;
  }

  Future<void> disconnect(NetworkPeerId peer) async {
    final transport = _peers.remove(peer);
    await transport?._controller.close();
  }
}

final class _InMemoryNetworkTransport implements NetworkTransport {
  _InMemoryNetworkTransport(this.hub, this.localPeer);

  final InMemoryNetworkHub hub;
  @override
  final NetworkPeerId localPeer;
  final StreamController<NetworkEnvelope> _controller =
      StreamController<NetworkEnvelope>.broadcast(sync: true);

  @override
  Stream<NetworkEnvelope> get messages => _controller.stream;

  @override
  void send(NetworkPeerId peer, NetworkMessage message) {
    final target = hub._peers[peer];
    if (target == null) throw StateError('Network peer $peer is not connected');
    target._controller.add(NetworkEnvelope(localPeer, message));
  }
}

typedef ReplicationInterest = bool Function(
  NetworkPeerId peer,
  Entity entity,
  NetworkIdentity identity,
);

enum NetworkAuthorityPolicy { authorityOnly, authorityOrOwner, acceptAll }

final class NetworkEntitySpawned {
  const NetworkEntitySpawned(this.entity, this.identity);
  final Entity entity;
  final NetworkIdentity identity;
}

final class NetworkEntityDespawned {
  const NetworkEntityDespawned(this.id);
  final NetworkEntityId id;
}

final class NetworkComponentApplied {
  const NetworkComponentApplied(this.entity, this.component);
  final Entity entity;
  final String component;
}

final class NetworkPacketRejected {
  const NetworkPacketRejected(this.sender, this.entity, this.reason);
  final NetworkPeerId sender;
  final NetworkEntityId entity;
  final String reason;
}

final class _EntityBaseline {
  const _EntityBaseline(this.authority, this.owner, this.components);
  final NetworkPeerId authority;
  final NetworkPeerId? owner;
  final Map<String, Object?> components;
}

/// Produces and applies per-peer entity/component deltas.
final class NetworkReplicator {
  NetworkReplicator(
    this.context,
    this.registry, {
    this.localPeer = NetworkPeerId.server,
    this.authorityPolicy = NetworkAuthorityPolicy.authorityOnly,
  });

  final EngineContext context;
  final ReplicationRegistry registry;
  final NetworkPeerId localPeer;
  final NetworkAuthorityPolicy authorityPolicy;
  final Map<NetworkPeerId, Map<NetworkEntityId, _EntityBaseline>> _baselines =
      {};
  int _sequence = 0;

  ReplicationPacket captureDelta(
    NetworkPeerId peer, {
    required int tick,
    ReplicationInterest? interest,
    int? acknowledges,
  }) {
    final previous = _baselines[peer] ?? const {};
    final current = <NetworkEntityId, _EntityBaseline>{};
    final deltas = <ReplicatedEntityDelta>[];
    for (final (entity, identity) in context.world.query<NetworkIdentity>()) {
      if (!(interest?.call(peer, entity, identity) ?? true)) continue;
      final encoded = <String, Object?>{};
      final values = context.world.componentValues(entity);
      for (final entry in values.entries) {
        final codec = registry.codecForKey(entry.key);
        if (codec != null) {
          encoded[codec.name] = codec.encodeObject(entry.value);
        }
      }
      final baseline = _EntityBaseline(
        identity.authority,
        identity.owner,
        _deepCopyMap(encoded),
      );
      current[identity.id] = baseline;
      final old = previous[identity.id];
      final changed = <String, Object?>{};
      final removed = <String>[];
      if (old == null) {
        changed.addAll(encoded);
      } else {
        for (final entry in encoded.entries) {
          if (!_networkValueEquals(entry.value, old.components[entry.key])) {
            changed[entry.key] = entry.value;
          }
        }
        removed.addAll(
          old.components.keys.where((name) => !encoded.containsKey(name)),
        );
      }
      if (old == null ||
          changed.isNotEmpty ||
          removed.isNotEmpty ||
          old.authority != identity.authority ||
          old.owner != identity.owner) {
        deltas.add(
          ReplicatedEntityDelta(
            id: identity.id,
            authority: identity.authority,
            owner: identity.owner,
            spawn: old == null,
            components: Map.unmodifiable(changed),
            removedComponents: List.unmodifiable(removed),
          ),
        );
      }
    }
    for (final entry in previous.entries) {
      if (!current.containsKey(entry.key)) {
        deltas.add(
          ReplicatedEntityDelta(
            id: entry.key,
            authority: entry.value.authority,
            owner: entry.value.owner,
            despawn: true,
          ),
        );
      }
    }
    deltas.sort((a, b) => a.id.compareTo(b.id));
    _baselines[peer] = current;
    return ReplicationPacket(
      sender: localPeer,
      sequence: ++_sequence,
      tick: tick,
      acknowledges: acknowledges,
      entities: List.unmodifiable(deltas),
    );
  }

  void resetPeer(NetworkPeerId peer) => _baselines.remove(peer);

  void apply(ReplicationPacket packet) {
    final emitted = <Object>[];
    context.world.transaction<void>((world) {
      final entities = <NetworkEntityId, Entity>{
        for (final (entity, identity) in world.query<NetworkIdentity>())
          identity.id: entity,
      };
      for (final delta in packet.entities) {
        var entity = entities[delta.id];
        if (delta.despawn) {
          if (entity != null) {
            if (_authorized(packet.sender, world.get(entity))) {
              world.destroy(entity);
              entities.remove(delta.id);
              emitted.add(NetworkEntityDespawned(delta.id));
            } else {
              emitted.add(
                NetworkPacketRejected(
                  packet.sender,
                  delta.id,
                  'sender is not authoritative for despawn',
                ),
              );
            }
          }
          continue;
        }
        late final Entity resolvedEntity;
        if (entity == null) {
          if (!delta.spawn) continue;
          final identity = NetworkIdentity(
            id: delta.id,
            authority: delta.authority,
            owner: delta.owner,
          );
          if (!_authorized(packet.sender, identity)) {
            emitted.add(
              NetworkPacketRejected(
                packet.sender,
                delta.id,
                'sender does not own spawn authority',
              ),
            );
            continue;
          }
          resolvedEntity = world.create([identity]);
          entities[delta.id] = resolvedEntity;
          emitted.add(NetworkEntitySpawned(resolvedEntity, identity));
        } else {
          resolvedEntity = entity;
          final identity = world.get<NetworkIdentity>(entity);
          if (!_authorized(packet.sender, identity)) {
            emitted.add(
              NetworkPacketRejected(
                packet.sender,
                delta.id,
                'sender is not authoritative',
              ),
            );
            continue;
          }
          if (identity.authority != delta.authority ||
              identity.owner != delta.owner) {
            world.add(
              entity,
              NetworkIdentity(
                id: identity.id,
                authority: delta.authority,
                owner: delta.owner,
                predicted: identity.predicted,
              ),
            );
          }
        }
        final upsert = <Object, Object?>{};
        for (final entry in delta.components.entries) {
          final codec = registry.codecNamed(entry.key);
          upsert[codec.key] = codec.decodeObject(entry.value);
        }
        final remove = <Object>[
          for (final name in delta.removedComponents)
            registry.codecNamed(name).key,
        ];
        world.patchComponentKeys(
          resolvedEntity,
          upsert: upsert,
          remove: remove,
        );
        for (final name in delta.components.keys) {
          emitted.add(NetworkComponentApplied(resolvedEntity, name));
        }
      }
    });
    for (final event in emitted) {
      context.events.emitType(event.runtimeType, event);
    }
  }

  bool _authorized(NetworkPeerId sender, NetworkIdentity identity) =>
      switch (authorityPolicy) {
        NetworkAuthorityPolicy.authorityOnly => sender == identity.authority,
        NetworkAuthorityPolicy.authorityOrOwner =>
          sender == identity.authority || sender == identity.owner,
        NetworkAuthorityPolicy.acceptAll => true,
      };
}

typedef NetworkRpcHandler = FutureOr<void> Function(
  NetworkRpcContext context,
  Object? payload,
);

final class NetworkRpcContext {
  const NetworkRpcContext({
    required this.engine,
    required this.sender,
    required this.target,
  });
  final EngineContext engine;
  final NetworkPeerId sender;
  final Entity? target;
}

final class NetworkRpcRegistry {
  final Map<String, NetworkRpcHandler> _handlers = {};

  void register(String name, NetworkRpcHandler handler) {
    if (name.trim().isEmpty) throw ArgumentError.value(name, 'name');
    if (_handlers.containsKey(name)) {
      throw StateError('RPC $name is already registered');
    }
    _handlers[name] = handler;
  }

  bool unregister(String name) => _handlers.remove(name) != null;

  Future<void> dispatch(
    EngineContext engine,
    RpcPacket packet,
    Entity? target,
  ) async {
    final handler = _handlers[packet.name];
    if (handler == null) throw StateError('Unknown RPC ${packet.name}');
    await handler(
      NetworkRpcContext(engine: engine, sender: packet.sender, target: target),
      packet.payload,
    );
  }
}

final class NetworkRpcReceived {
  const NetworkRpcReceived(this.packet, this.target);
  final RpcPacket packet;
  final Entity? target;
}

final class NetworkEnvelopeRejected {
  const NetworkEnvelopeRejected(this.sender, this.claimedSender);
  final NetworkPeerId sender;
  final NetworkPeerId claimedSender;
}

/// Coordinates transport, replication and RPC delivery for one app.
final class NetworkRuntime {
  NetworkRuntime({
    required this.context,
    required this.localPeer,
    ReplicationRegistry? registry,
    NetworkRpcRegistry? rpc,
    NetworkAuthorityPolicy authorityPolicy =
        NetworkAuthorityPolicy.authorityOnly,
  }) : registry = registry ?? ReplicationRegistry(),
       rpc = rpc ?? NetworkRpcRegistry() {
    replicator = NetworkReplicator(
      context,
      this.registry,
      localPeer: localPeer,
      authorityPolicy: authorityPolicy,
    );
  }

  final EngineContext context;
  final NetworkPeerId localPeer;
  final ReplicationRegistry registry;
  final NetworkRpcRegistry rpc;
  late final NetworkReplicator replicator;
  NetworkTransport? _transport;
  StreamSubscription<NetworkEnvelope>? _subscription;
  final Map<(NetworkPeerId, Type), int> _receivedSequences = {};
  int _rpcSequence = 0;

  NetworkTransport? get transport => _transport;

  Future<void> attach(NetworkTransport transport) async {
    if (transport.localPeer != localPeer) {
      throw StateError('Transport peer does not match runtime peer $localPeer');
    }
    await detach();
    _transport = transport;
    _subscription = transport.messages.listen((envelope) {
      final claimed = switch (envelope.message) {
        ReplicationPacket packet => packet.sender,
        RpcPacket packet => packet.sender,
      };
      if (claimed != envelope.sender) {
        context.events.emit(NetworkEnvelopeRejected(envelope.sender, claimed));
        return;
      }
      unawaited(receive(envelope.message));
    });
  }

  Future<void> detach() async {
    await _subscription?.cancel();
    _subscription = null;
    _transport = null;
  }

  Future<void> sendDelta(NetworkPeerId peer, {required int tick}) async {
    final transport = _transport ?? (throw StateError('No network transport'));
    registry.synchronizeRuntimeComponents(
      context.world.runtimeComponentRegistry,
    );
    try {
      await transport.send(peer, replicator.captureDelta(peer, tick: tick));
    } catch (_) {
      replicator.resetPeer(peer);
      rethrow;
    }
  }

  Future<void> sendRpc(
    NetworkPeerId peer,
    String name,
    Object? payload, {
    NetworkEntityId? target,
    bool reliable = true,
  }) async {
    final transport = _transport ?? (throw StateError('No network transport'));
    await transport.send(
      peer,
      RpcPacket(
        sender: localPeer,
        sequence: ++_rpcSequence,
        name: name,
        payload: payload,
        target: target,
        reliable: reliable,
      ),
    );
  }

  Future<void> receive(NetworkMessage message) async {
    final (sender, sequence) = switch (message) {
      ReplicationPacket packet => (packet.sender, packet.sequence),
      RpcPacket packet => (packet.sender, packet.sequence),
    };
    final sequenceKey = (sender, message.runtimeType);
    if (sequence <= (_receivedSequences[sequenceKey] ?? 0)) return;
    _receivedSequences[sequenceKey] = sequence;
    switch (message) {
      case ReplicationPacket():
        registry.synchronizeRuntimeComponents(
          context.world.runtimeComponentRegistry,
        );
        replicator.apply(message);
      case RpcPacket():
        final target = message.target == null
            ? null
            : _entityFor(message.target!);
        await rpc.dispatch(context, message, target);
        context.events.emit(NetworkRpcReceived(message, target));
    }
  }

  Entity? _entityFor(NetworkEntityId id) {
    for (final (entity, identity) in context.world.query<NetworkIdentity>()) {
      if (identity.id == id) return entity;
    }
    return null;
  }
}

final class NetworkSample<T> {
  const NetworkSample(this.time, this.value);
  final double time;
  final T value;
}

/// Bounded render-time interpolation buffer for remote state.
final class NetworkInterpolationBuffer<T> {
  NetworkInterpolationBuffer({this.capacity = 32}) {
    if (capacity < 2) throw ArgumentError.value(capacity, 'capacity');
  }

  final int capacity;
  final List<NetworkSample<T>> _samples = [];
  List<NetworkSample<T>> get samples => List.unmodifiable(_samples);

  void add(double time, T value) {
    if (!time.isFinite) throw ArgumentError.value(time, 'time');
    final index = _samples.indexWhere((sample) => sample.time >= time);
    if (index >= 0 && _samples[index].time == time) {
      _samples[index] = NetworkSample(time, value);
    } else if (index < 0) {
      _samples.add(NetworkSample(time, value));
    } else {
      _samples.insert(index, NetworkSample(time, value));
    }
    if (_samples.length > capacity) {
      _samples.removeRange(0, _samples.length - capacity);
    }
  }

  T? sample(double time, T Function(T a, T b, double alpha) interpolate) {
    if (_samples.isEmpty) return null;
    if (time <= _samples.first.time) return _samples.first.value;
    if (time >= _samples.last.time) return _samples.last.value;
    for (var index = 1; index < _samples.length; index++) {
      final right = _samples[index];
      if (right.time < time) continue;
      final left = _samples[index - 1];
      final alpha = (time - left.time) / (right.time - left.time);
      return interpolate(left.value, right.value, alpha);
    }
    return _samples.last.value;
  }
}

final class _PredictionFrame<I> {
  const _PredictionFrame(this.tick, this.snapshot, this.input);
  final int tick;
  final WorldSnapshot snapshot;
  final I input;
}

/// Client prediction history with authoritative rewind and input replay.
final class NetworkPrediction<I> {
  NetworkPrediction(this.world, {this.capacity = 120}) {
    if (capacity < 1) throw ArgumentError.value(capacity, 'capacity');
  }

  final World world;
  final int capacity;
  final List<_PredictionFrame<I>> _frames = [];

  List<int> get ticks => List.unmodifiable(_frames.map((frame) => frame.tick));

  void record(int tick, I input, {WorldSnapshotCloner? cloneComponent}) {
    if (_frames.isNotEmpty && tick <= _frames.last.tick) {
      throw StateError('Prediction ticks must increase monotonically');
    }
    _frames.add(
      _PredictionFrame(
        tick,
        world.captureSnapshot(cloneComponent: cloneComponent),
        input,
      ),
    );
    if (_frames.length > capacity) {
      _frames.removeRange(0, _frames.length - capacity);
    }
  }

  /// Restores [authoritativeTick], applies server state, then replays inputs.
  void reconcile({
    required int authoritativeTick,
    required void Function(World world) applyAuthoritative,
    required void Function(World world, int tick, I input) replay,
    WorldSnapshotCloner? cloneComponent,
  }) {
    final index = _frames.indexWhere(
      (frame) => frame.tick == authoritativeTick,
    );
    if (index < 0) {
      throw StateError('Prediction tick $authoritativeTick is not retained');
    }
    final before = world.captureSnapshot(cloneComponent: cloneComponent);
    final historyBefore = List<_PredictionFrame<I>>.of(_frames);
    try {
      final pending = _frames.sublist(index + 1);
      world.restoreSnapshot(_frames[index].snapshot);
      world.transaction<void>(
        applyAuthoritative,
        cloneComponent: cloneComponent,
      );
      _frames.removeRange(index, _frames.length);
      for (final frame in pending) {
        final snapshot = world.captureSnapshot(cloneComponent: cloneComponent);
        world.transaction<void>(
          (world) => replay(world, frame.tick, frame.input),
          cloneComponent: cloneComponent,
        );
        _frames.add(_PredictionFrame(frame.tick, snapshot, frame.input));
      }
    } catch (error, stackTrace) {
      world.restoreSnapshot(before);
      _frames
        ..clear()
        ..addAll(historyBefore);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}

final class NetworkingPlugin implements GamePlugin, CleanableGamePlugin {
  const NetworkingPlugin({
    this.localPeer = NetworkPeerId.server,
    this.authorityPolicy = NetworkAuthorityPolicy.authorityOnly,
  });

  final NetworkPeerId localPeer;
  final NetworkAuthorityPolicy authorityPolicy;

  @override
  String get name => 'node.networking';

  @override
  void build(GameApp app) {
    app
      ..registerComponent(_networkIdentityBinding())
      ..insertResource(
        NetworkRuntime(
          context: app.context,
          localPeer: localPeer,
          authorityPolicy: authorityPolicy,
        ),
      );
  }

  @override
  Future<void> cleanup(GameApp app) =>
      app.context.resources.get<NetworkRuntime>().detach();
}

NativeComponentBinding _networkIdentityBinding() =>
    ReflectedNativeComponent<NetworkIdentity>(
      name: 'network_identity',
      schema: const {
        'defaults': <String, Object?>{
          'authority': 'server',
          'predicted': false,
        },
        'fields': <String, Object?>{
          'id': <String, Object?>{'type': 'string'},
          'authority': <String, Object?>{'type': 'string'},
          'owner': <String, Object?>{'type': 'string', 'nullable': true},
          'predicted': <String, Object?>{'type': 'boolean'},
        },
        'allow_extra': false,
      },
      encoder: (identity) => <String, Object?>{
        'id': identity.id.value,
        'authority': identity.authority.value,
        'owner': identity.owner?.value,
        'predicted': identity.predicted,
      },
      decoder: (value) {
        final data = (value as Map).cast<Object?, Object?>();
        final id = data['id']?.toString() ?? '';
        final authority = data['authority']?.toString() ?? 'server';
        final owner = data['owner']?.toString();
        if (id.isEmpty) throw ArgumentError('network_identity.id is required');
        return NetworkIdentity(
          id: NetworkEntityId(id),
          authority: NetworkPeerId(authority),
          owner: owner == null ? null : NetworkPeerId(owner),
          predicted: data['predicted'] == true,
        );
      },
    );

Map<String, Object?> _deepCopyMap(Map<String, Object?> source) =>
    <String, Object?>{
      for (final entry in source.entries) entry.key: _deepCopy(entry.value),
    };

Object? _deepCopy(Object? value) {
  if (value is Map) {
    return <Object?, Object?>{
      for (final entry in value.entries) entry.key: _deepCopy(entry.value),
    };
  }
  if (value is Iterable && value is! String) {
    return <Object?>[for (final item in value) _deepCopy(item)];
  }
  return value;
}

bool _networkValueEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.entries.every(
          (entry) =>
              b.containsKey(entry.key) &&
              _networkValueEquals(entry.value, b[entry.key]),
        );
  }
  if (a is Iterable && b is Iterable && a is! String && b is! String) {
    final left = a.toList(growable: false);
    final right = b.toList(growable: false);
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!_networkValueEquals(left[index], right[index])) return false;
    }
    return true;
  }
  return a == b;
}
