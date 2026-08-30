/// Normalizes and defensively copies editor/runtime reflection metadata.
Map<String, Object?> normalizeReflectionSchema(
  Map<String, Object?> source, {
  String subject = 'Reflection',
}) {
  final result = copyReflectionMap(source);
  result.putIfAbsent('defaults', () => <String, Object?>{});
  result.putIfAbsent('fields', () => <String, Object?>{});
  result.putIfAbsent('allow_extra', () => true);
  if (result['defaults'] is! Map || result['fields'] is! Map) {
    throw ArgumentError('$subject schema defaults and fields must be maps');
  }
  if (result['allow_extra'] is! bool) {
    throw ArgumentError('$subject schema allow_extra must be boolean');
  }
  final requires = result['requires'];
  if (requires != null) {
    if (requires is! Map) {
      throw ArgumentError('$subject schema requires must be a map');
    }
    final normalized = <String, Object?>{};
    for (final entry in requires.entries) {
      final name = entry.key;
      if (name is! String || name.isEmpty) {
        throw ArgumentError(
          '$subject required component names must be non-empty strings',
        );
      }
      final defaults = entry.value;
      if (defaults == true) {
        normalized[name] = <String, Object?>{};
      } else if (defaults is Map) {
        normalized[name] = copyReflectionValue(defaults);
      } else {
        throw ArgumentError(
          '$subject required component `$name` must use map defaults or true',
        );
      }
    }
    result['requires'] = normalized;
  }
  return result;
}

Map<String, Object?> copyReflectionMap(Map<String, Object?> source) => {
  for (final entry in source.entries)
    entry.key: copyReflectionValue(entry.value),
};

Object? copyReflectionValue(Object? value) => switch (value) {
  Map<String, Object?>() => copyReflectionMap(value),
  Map() => {
    for (final entry in value.entries)
      entry.key: copyReflectionValue(entry.value),
  },
  List() => [for (final item in value) copyReflectionValue(item)],
  _ => value,
};
