import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/app.dart';
import 'package:node/engine/component_binding.dart';
import 'package:node/engine/networking.dart';
import 'package:node/engine/world.dart';

final class _Position {
  const _Position(this.x);
  final double x;
}

final class _Health {
  const _Health(this.value);
  final int value;
}

ReplicationRegistry _registry() => ReplicationRegistry()
  ..register<_Position>(
    ReplicatedComponentCodec(
      name: 'position',
      key: _Position,
      encode: (value) => value.x,
      decode: (value) => _Position((value! as num).toDouble()),
      interpolate: (a, b, alpha) => _Position(a.x + (b.x - a.x) * alpha),
    ),
  )
  ..register<_Health>(
    ReplicatedComponentCodec(
      name: 'health',
      key: _Health,
      encode: (value) => value.value,
      decode: (value) => _Health(value! as int),
    ),
  );

void main() {
  test('replicator emits spawn, component deltas, removal, and despawn', () {
    const server = NetworkPeerId.server;
    const client = NetworkPeerId('client');
    final serverApp = GameApp();
    final clientApp = GameApp();
    final serverReplication = NetworkReplicator(serverApp.context, _registry());
    final clientReplication = NetworkReplicator(
      clientApp.context,
      _registry(),
      localPeer: client,
    );
    final source = serverApp.context.world.create([
      const NetworkIdentity(
        id: NetworkEntityId('player-1'),
        authority: server,
        owner: client,
      ),
      const _Position(2),
      const _Health(100),
    ]);

    final spawn = serverReplication.captureDelta(client, tick: 1);
    expect(spawn.entities.single.spawn, isTrue);
    clientReplication.apply(spawn);
    final remote = clientApp.context.world.query<NetworkIdentity>().single.$1;
    expect(clientApp.context.world.get<_Position>(remote).x, 2);
    expect(clientApp.context.world.get<_Health>(remote).value, 100);

    serverApp.context.world
      ..add(source, const _Position(4))
      ..remove<_Health>(source);
    final update = serverReplication.captureDelta(client, tick: 2);
    expect(update.entities.single.components.keys, ['position']);
    expect(update.entities.single.removedComponents, ['health']);
    clientReplication.apply(update);
    expect(clientApp.context.world.get<_Position>(remote).x, 4);
    expect(clientApp.context.world.has<_Health>(remote), isFalse);

    serverApp.context.world.destroy(source);
    final despawn = serverReplication.captureDelta(client, tick: 3);
    expect(despawn.entities.single.despawn, isTrue);
    clientReplication.apply(despawn);
    expect(clientApp.context.world.entityCount, 0);
  });

  test('replication is per-peer, interest filtered, and authority checked', () {
    const server = NetworkPeerId.server;
    const observer = NetworkPeerId('observer');
    final app = GameApp();
    final replicator = NetworkReplicator(app.context, _registry());
    app.context.world.create([
      const NetworkIdentity(id: NetworkEntityId('visible'), authority: server),
      const _Position(1),
    ]);
    app.context.world.create([
      const NetworkIdentity(id: NetworkEntityId('hidden'), authority: server),
      const _Position(9),
    ]);
    final packet = replicator.captureDelta(
      observer,
      tick: 1,
      interest: (_, _, identity) => identity.id == 'visible',
    );
    expect(packet.entities.map((delta) => delta.id), ['visible']);

    final client = GameApp();
    final rejected = <NetworkPacketRejected>[];
    client.context.events.on<NetworkPacketRejected>(rejected.add);
    NetworkReplicator(client.context, _registry()).apply(
      ReplicationPacket(
        sender: const NetworkPeerId('rogue'),
        sequence: 1,
        tick: 1,
        entities: const [
          ReplicatedEntityDelta(
            id: NetworkEntityId('forged'),
            authority: server,
            owner: null,
            spawn: true,
          ),
        ],
      ),
    );
    expect(client.context.world.entityCount, 0);
    expect(rejected, hasLength(1));
  });

  test('runtime transports replication and targeted RPC messages', () async {
    const server = NetworkPeerId.server;
    const client = NetworkPeerId('client');
    final hub = InMemoryNetworkHub();
    final serverRuntime = NetworkRuntime(
      context: GameApp().context,
      localPeer: server,
      registry: _registry(),
    );
    final clientApp = GameApp();
    final clientRuntime = NetworkRuntime(
      context: clientApp.context,
      localPeer: client,
      registry: _registry(),
    );
    await serverRuntime.attach(hub.connect(server));
    await clientRuntime.attach(hub.connect(client));
    serverRuntime.context.world.create([
      const NetworkIdentity(id: NetworkEntityId('unit'), authority: server),
      const _Position(7),
    ]);
    await serverRuntime.sendDelta(client, tick: 1);
    expect(clientApp.context.world.entityCount, 1);

    final called = Completer<(NetworkPeerId, double)>();
    clientRuntime.rpc.register('nudge', (context, payload) {
      called.complete((context.sender, (payload! as num).toDouble()));
    });
    await serverRuntime.sendRpc(client, 'nudge', 3.5);
    expect(await called.future, (server, 3.5));

    await serverRuntime.detach();
    await clientRuntime.detach();
    await hub.disconnect(server);
    await hub.disconnect(client);
  });

  test(
    'plugin reflects identity and auto-registers opted-in Lua components',
    () {
      final app = GameApp()
        ..addPlugin(const NetworkingPlugin(localPeer: NetworkPeerId('client')));
      final bindings = app.context.resources
          .get<NativeComponentBindingRegistry>();
      final binding = bindings.byName('network_identity')!;
      final identity = binding.decode({
        'id': 'hero',
        'authority': 'server',
        'owner': 'client',
        'predicted': true,
      }) as NetworkIdentity;
      expect(identity.id, 'hero');
      expect(identity.owner, 'client');
      expect(identity.predicted, isTrue);

      const replicated = RuntimeComponentKey('game', 'mana');
      const localOnly = RuntimeComponentKey('game', 'editor_selection');
      app.context.world.runtimeComponentRegistry
        ..register(replicated, metadata: const {'replicate': true})
        ..register(localOnly, metadata: const {'replicate': false});
      final registry = app.context.resources.get<NetworkRuntime>().registry
        ..synchronizeRuntimeComponents(
          app.context.world.runtimeComponentRegistry,
        );
      expect(registry.codecForKey(replicated)?.name, 'runtime:game:mana');
      expect(registry.codecForKey(localOnly), isNull);
    },
  );

  test('runtime ignores duplicate sequences and spoofed envelopes', () async {
    const server = NetworkPeerId.server;
    const client = NetworkPeerId('client');
    final hub = InMemoryNetworkHub();
    final serverTransport = hub.connect(server);
    final clientApp = GameApp();
    final runtime = NetworkRuntime(
      context: clientApp.context,
      localPeer: client,
      registry: _registry(),
    );
    await runtime.attach(hub.connect(client));
    var calls = 0;
    runtime.rpc.register('once', (_, _) => calls++);
    const packet = RpcPacket(
      sender: server,
      sequence: 1,
      name: 'once',
      payload: null,
    );
    await serverTransport.send(client, packet);
    await serverTransport.send(client, packet);
    expect(calls, 1);

    final rejected = <NetworkEnvelopeRejected>[];
    clientApp.context.events.on<NetworkEnvelopeRejected>(rejected.add);
    await serverTransport.send(
      client,
      const RpcPacket(
        sender: NetworkPeerId('spoofed'),
        sequence: 2,
        name: 'once',
        payload: null,
      ),
    );
    expect(calls, 1);
    expect(rejected, hasLength(1));
  });

  test('interpolation buffers order, replace, bound, and sample state', () {
    final buffer = NetworkInterpolationBuffer<double>(capacity: 3)
      ..add(2, 20)
      ..add(0, 0)
      ..add(1, 10)
      ..add(1, 12);
    expect(buffer.sample(0.5, (a, b, t) => a + (b - a) * t), 6);
    buffer.add(3, 30);
    expect(buffer.samples.map((sample) => sample.time), [1, 2, 3]);
    expect(buffer.sample(-1, (a, b, t) => 0), 12);
    expect(buffer.sample(9, (a, b, t) => 0), 30);
  });

  test('prediction reconciliation rewinds authority and replays inputs', () {
    final world = World();
    final entity = world.create([const _Position(0)]);
    final prediction = NetworkPrediction<double>(world, capacity: 4);
    prediction.record(0, 0);
    world.add(entity, const _Position(1));
    prediction.record(1, 1);
    world.add(entity, const _Position(2));
    prediction.record(2, 1);
    world.add(entity, const _Position(3));

    prediction.reconcile(
      authoritativeTick: 0,
      applyAuthoritative: (world) => world.add(entity, const _Position(10)),
      replay: (world, tick, input) {
        final position = world.get<_Position>(entity);
        world.add(entity, _Position(position.x + input));
      },
    );

    expect(world.get<_Position>(entity).x, 12);
    expect(prediction.ticks, [1, 2]);
  });

  test('failed prediction replay restores current world and history', () {
    final world = World();
    final entity = world.create([const _Position(0)]);
    final prediction = NetworkPrediction<int>(world);
    prediction.record(0, 0);
    world.add(entity, const _Position(1));
    prediction.record(1, 1);
    world.add(entity, const _Position(2));

    expect(
      () => prediction.reconcile(
        authoritativeTick: 0,
        applyAuthoritative: (world) => world.add(entity, const _Position(10)),
        replay: (_, _, _) => throw StateError('bad replay'),
      ),
      throwsStateError,
    );
    expect(world.get<_Position>(entity).x, 2);
    expect(prediction.ticks, [0, 1]);
  });
}
