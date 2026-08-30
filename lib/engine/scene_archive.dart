import 'package:vector_math/vector_math.dart';

import '../game/components.dart';
import 'core_plugins.dart';
import 'entity.dart';
import 'scene_tree.dart';
import 'world.dart';

typedef SceneArchiveEncoder<T extends Object> = Object? Function(T component);
typedef SceneArchiveDecoder<T extends Object> = T Function(Object? data);

/// Type-erased serialization contract installed by an engine plugin.
abstract interface class SceneArchiveComponentCodec {
  String get name;
  Type get componentType;
  Object? encode(Object component);
  Object decode(Object? data);
}

/// Typed convenience codec for a native ECS component.
class PortableComponentCodec<T extends Object>
    implements SceneArchiveComponentCodec {
  const PortableComponentCodec({
    required this.name,
    required this.encoder,
    required this.decoder,
  });

  @override
  final String name;
  final SceneArchiveEncoder<T> encoder;
  final SceneArchiveDecoder<T> decoder;

  @override
  Type get componentType => T;

  @override
  Object? encode(Object component) => encoder(component as T);

  @override
  T decode(Object? data) => decoder(data);
}

/// Plugin-extensible registry of portable native component codecs.
class SceneArchiveCodecRegistry {
  final Map<String, SceneArchiveComponentCodec> _byName = {};
  final Map<Type, SceneArchiveComponentCodec> _byType = {};

  Iterable<SceneArchiveComponentCodec> get codecs {
    final values = _byName.values.toList(growable: false)
      ..sort((a, b) => a.name.compareTo(b.name));
    return values;
  }

  void register(SceneArchiveComponentCodec codec) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_.-]*$').hasMatch(codec.name)) {
      throw ArgumentError.value(codec.name, 'codec.name', 'Invalid codec name');
    }
    final named = _byName[codec.name];
    final typed = _byType[codec.componentType];
    if (named != null && !identical(named, codec)) {
      throw StateError(
        'Scene archive codec `${codec.name}` is already registered',
      );
    }
    if (typed != null && !identical(typed, codec)) {
      throw StateError(
        'Scene archive component ${codec.componentType} already uses `${typed.name}`',
      );
    }
    _byName[codec.name] = codec;
    _byType[codec.componentType] = codec;
  }

  SceneArchiveComponentCodec? byName(String name) => _byName[name];
}

/// Result of restoring a portable scene archive into an ECS world.
class SceneArchiveRestoreResult {
  const SceneArchiveRestoreResult(this.entitiesByLocalId);

  final Map<int, Entity> entitiesByLocalId;

  List<Entity> get entities => entitiesByLocalId.values.toList(growable: false);
}

/// Versioned serialization for backend-neutral, script-authored scene data.
class SceneArchive {
  const SceneArchive([this.registry]);

  final SceneArchiveCodecRegistry? registry;

  static const format = 'node.scene';
  static const version = 1;

  Map<String, Object?> capture(
    World world,
    SceneTree tree, {
    Iterable<Entity>? entities,
  }) {
    final selected =
        (entities ?? world.entities).where(world.isAlive).toSet().toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    final localIds = <Entity, int>{
      for (var index = 0; index < selected.length; index++)
        selected[index]: index + 1,
    };
    return {
      'format': format,
      'version': version,
      'entities': [
        for (final entity in selected)
          _captureEntity(world, tree, entity, localIds),
      ],
    };
  }

  SceneArchiveRestoreResult restore(
    World world,
    SceneTree tree,
    Map<Object?, Object?> archive, {
    String? pathPrefix,
  }) {
    if (archive['format'] != format || archive['version'] != version) {
      throw const FormatException('Unsupported Node scene archive');
    }
    final records = _list(archive['entities']);
    final normalizedPrefix = pathPrefix == null
        ? null
        : SceneTree.normalize(pathPrefix);
    final localIds = <int>{};
    final paths = <String>{};
    final pending = <_PendingArchiveEntity>[];
    for (final raw in records) {
      final record = _map(raw);
      final localId = _integer(record['id'], 'entity id');
      if (localId <= 0 || !localIds.add(localId)) {
        throw FormatException(
          'Duplicate or invalid archive entity id $localId',
        );
      }
      final path = _restoredPath(record['path'], normalizedPrefix);
      if (path != null) {
        if (!paths.add(path)) {
          throw FormatException('Duplicate archive scene path: $path');
        }
        if (tree.hasNode(path)) {
          throw StateError('Scene path already exists: $path');
        }
      }
      final runtime = _runtimeComponents(record);
      final expandedRuntime = <RuntimeComponentKey, Object?>{
        for (final (key, value) in world.runtimeComponentRegistry.expand(
          runtime,
        ))
          key: value,
      };
      pending.add(
        _PendingArchiveEntity(
          localId,
          path,
          record,
          _components(record).toList(),
          expandedRuntime,
        ),
      );
    }
    for (final item in pending) {
      final rawParent = item.record['parent'];
      if (rawParent != null &&
          !localIds.contains(_integer(rawParent, 'parent id'))) {
        throw FormatException('Unknown archive parent id $rawParent');
      }
    }
    _validateHierarchy(pending);
    final byLocalId = <int, Entity>{
      for (final item in pending) item.localId: world.reserve(),
    };
    for (final item in pending) {
      final entity = byLocalId[item.localId]!;
      world.materialize(entity, item.components);
      if (item.runtimeComponents.isNotEmpty) {
        world.patchRuntime(entity, upsert: item.runtimeComponents);
      }
      if (item.path != null) tree.register(item.path!, entity);
    }
    for (final item in pending) {
      final rawParent = item.record['parent'];
      if (rawParent == null) continue;
      setParentInWorld(
        world,
        byLocalId[item.localId]!,
        byLocalId[_integer(rawParent, 'parent id')]!,
      );
    }
    return SceneArchiveRestoreResult(Map.unmodifiable(byLocalId));
  }

  Map<String, Object?> _captureEntity(
    World world,
    SceneTree tree,
    Entity entity,
    Map<Entity, int> localIds,
  ) {
    final result = <String, Object?>{'id': localIds[entity]!};
    final path = tree.pathOf(entity);
    if (path != null) result['path'] = path;
    final parent = world.maybeGet<Parent>(entity)?.entity;
    if (parent != null) {
      final parentId = localIds[parent];
      if (parentId != null) result['parent'] = parentId;
    }
    if (world.maybeGet<Transform3>(entity) case final transform?) {
      result['transform'] = {
        'x': transform.x,
        'y': transform.y,
        'z': transform.z,
      };
    }
    if (world.maybeGet<LocalTransform>(entity) case final local?) {
      result['local_transform'] = {
        'translation': _vector(local.translation),
        'rotation': [
          local.rotation.x,
          local.rotation.y,
          local.rotation.z,
          local.rotation.w,
        ],
        'scale': _vector(local.scale),
      };
    }
    if (world.maybeGet<ScriptProperties>(entity) case final properties?) {
      result['properties'] = _portable(properties.values);
    }
    if (world.maybeGet<ScriptGroups>(entity) case final groups?) {
      result['groups'] = groups.values.toList()..sort();
    }
    if (world.maybeGet<ScriptComponents>(entity) case final components?) {
      result['components'] = _portable(components.values);
    }
    final runtimeComponents = world.runtimeComponentKeys(entity).toList()
      ..sort((a, b) {
        final namespace = a.namespace.compareTo(b.namespace);
        return namespace != 0 ? namespace : a.name.compareTo(b.name);
      });
    if (runtimeComponents.isNotEmpty) {
      result['runtime_components'] = [
        for (final key in runtimeComponents)
          {
            'namespace': key.namespace,
            'name': key.name,
            'value': _portable(world.getRuntime(entity, key)),
          },
      ];
    }
    final nativeComponents = <String, Object?>{};
    for (final codec
        in registry?.codecs ?? const <SceneArchiveComponentCodec>[]) {
      final component = world.maybeGetType(entity, codec.componentType);
      if (component != null) {
        nativeComponents[codec.name] = _portable(codec.encode(component));
      }
    }
    if (nativeComponents.isNotEmpty) {
      result['native_components'] = nativeComponents;
    }
    return result;
  }

  Iterable<Object> _components(Map<String, Object?> record) sync* {
    if (record['transform'] case final raw?) {
      final value = _map(raw);
      yield Transform3(
        _number(value['x']),
        _number(value['y']),
        _number(value['z']),
      );
    }
    if (record['local_transform'] case final raw?) {
      final value = _map(raw);
      final translation = _numbers(value['translation'], 3, 'translation');
      final rotation = _numbers(value['rotation'], 4, 'rotation');
      final scale = _numbers(value['scale'], 3, 'scale');
      yield LocalTransform(
        translation: Vector3(translation[0], translation[1], translation[2]),
        rotation: Quaternion(
          rotation[0],
          rotation[1],
          rotation[2],
          rotation[3],
        ),
        scale: Vector3(scale[0], scale[1], scale[2]),
      );
    }
    if (record['properties'] case final raw?) {
      yield ScriptProperties(_stringMap(raw));
    }
    if (record['groups'] case final raw?) {
      yield ScriptGroups(_list(raw).map((value) => value.toString()));
    }
    if (record['components'] case final raw?) {
      final values = <String, Map<String, Object?>>{};
      for (final entry in _map(raw).entries) {
        values[entry.key] = _stringMap(entry.value);
      }
      yield ScriptComponents(values);
    }
    if (record['native_components'] case final raw?) {
      for (final entry in _map(raw).entries) {
        final codec = registry?.byName(entry.key);
        if (codec == null) {
          throw FormatException(
            'No scene archive codec is registered for `${entry.key}`',
          );
        }
        yield codec.decode(_portable(entry.value));
      }
    }
  }

  static Map<RuntimeComponentKey, Object?> _runtimeComponents(
    Map<String, Object?> record,
  ) {
    final raw = record['runtime_components'];
    if (raw == null) return const {};
    final result = <RuntimeComponentKey, Object?>{};
    for (final item in _list(raw)) {
      final value = _map(item);
      final namespace = value['namespace'];
      final name = value['name'];
      if (namespace is! String || namespace.isEmpty) {
        throw const FormatException(
          'Runtime component namespace must be a non-empty string',
        );
      }
      if (name is! String || name.isEmpty) {
        throw const FormatException(
          'Runtime component name must be a non-empty string',
        );
      }
      final key = RuntimeComponentKey(namespace, name);
      if (result.containsKey(key)) {
        throw FormatException('Duplicate runtime component `$key`');
      }
      result[key] = _portable(value['value']);
    }
    return result;
  }

  static List<double> _vector(Vector3 value) => [value.x, value.y, value.z];

  static Object? _portable(Object? value, [Set<Object>? active]) {
    if (value == null || value is String || value is bool || value is num) {
      return value;
    }
    final seen = active ?? <Object>{};
    if (!seen.add(value)) {
      throw const FormatException('Scene archive contains a cycle');
    }
    try {
      if (value is List) {
        return [for (final item in value) _portable(item, seen)];
      }
      if (value is Map) {
        return {
          for (final entry in value.entries)
            entry.key.toString(): _portable(entry.value, seen),
        };
      }
      throw FormatException('Scene archive cannot encode ${value.runtimeType}');
    } finally {
      seen.remove(value);
    }
  }

  static String? _restoredPath(Object? value, String? prefix) {
    if (value == null) return null;
    final original = SceneTree.normalize(value.toString());
    if (prefix == null) return original;
    final relative = original == '/root'
        ? ''
        : original.startsWith('/root/')
        ? original.substring(6)
        : original.substring(1);
    return SceneTree.normalize('$prefix/$relative');
  }

  static Map<String, Object?> _map(Object? value) {
    if (value is! Map) throw const FormatException('Expected archive table');
    return {
      for (final entry in value.entries) entry.key.toString(): entry.value,
    };
  }

  static Map<String, Object?> _stringMap(Object? value) =>
      _map(_portable(value));

  static List<Object?> _list(Object? value) {
    if (value is List) return value;
    if (value is Map) {
      final entries = value.entries.toList()
        ..sort((a, b) => (a.key as num).compareTo(b.key as num));
      return entries.map((entry) => entry.value).toList();
    }
    throw const FormatException('Expected archive array');
  }

  static int _integer(Object? value, String label) {
    if (value is! num || value.toInt() != value) {
      throw FormatException('Invalid $label');
    }
    return value.toInt();
  }

  static double _number(Object? value) {
    if (value is! num || !value.isFinite) {
      throw const FormatException('Archive transform must be finite');
    }
    return value.toDouble();
  }

  static List<double> _numbers(Object? value, int length, String label) {
    final values = _list(value).map(_number).toList(growable: false);
    if (values.length != length) throw FormatException('Invalid $label');
    return values;
  }

  static void _validateHierarchy(List<_PendingArchiveEntity> entities) {
    final parents = <int, int>{};
    for (final entity in entities) {
      final rawParent = entity.record['parent'];
      if (rawParent != null) {
        parents[entity.localId] = _integer(rawParent, 'parent id');
      }
    }
    final complete = <int>{};
    for (final start in parents.keys) {
      final active = <int>{};
      var current = start;
      while (!complete.contains(current)) {
        final next = parents[current];
        if (next == null) break;
        if (!active.add(current)) {
          throw const FormatException(
            'Scene archive hierarchy contains a cycle',
          );
        }
        current = next;
      }
      complete.addAll(active);
    }
  }
}

class _PendingArchiveEntity {
  const _PendingArchiveEntity(
    this.localId,
    this.path,
    this.record,
    this.components,
    this.runtimeComponents,
  );

  final int localId;
  final String? path;
  final Map<String, Object?> record;
  final List<Object> components;
  final Map<RuntimeComponentKey, Object?> runtimeComponents;
}
