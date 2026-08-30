typedef EventListener<T extends Object> = void Function(T event);

/// Independent cursor over one typed event stream.
class EventReader<T extends Object> {
  int _sequence = 0;
  int _missed = 0;

  int get sequence => _sequence;
  int get missedEvents => _missed;
}

class EventRecord<T extends Object> {
  const EventRecord(this.sequence, this.event);

  final int sequence;
  final T event;
}

class EventBatch<T extends Object> {
  const EventBatch({
    required this.records,
    required this.throughSequence,
    required this.missedEvents,
  });

  final List<EventRecord<T>> records;
  final int throughSequence;
  final int missedEvents;

  Iterable<T> get events => records.map((record) => record.event);
}

class _RetainedEvent {
  const _RetainedEvent(this.sequence, this.value);

  final int sequence;
  final Object value;
}

class EventBus {
  EventBus({this.maxRetainedPerType = 1024}) {
    if (maxRetainedPerType < 1) {
      throw ArgumentError.value(
        maxRetainedPerType,
        'maxRetainedPerType',
        'must be positive',
      );
    }
  }

  final int maxRetainedPerType;
  final Map<Type, List<void Function(Object)>> _listeners = {};
  final Map<Type, List<_RetainedEvent>> _retained = {};
  final Map<Type, int> _sequences = {};

  void on<T extends Object>(EventListener<T> listener) {
    (_listeners[T] ??= []).add((event) => listener(event as T));
  }

  void emit<T extends Object>(T event) {
    final sequence = (_sequences[T] ?? 0) + 1;
    _sequences[T] = sequence;
    final retained = _retained[T] ??= <_RetainedEvent>[];
    retained.add(_RetainedEvent(sequence, event));
    if (retained.length > maxRetainedPerType) {
      retained.removeRange(0, retained.length - maxRetainedPerType);
    }
    for (final listener in List.of(_listeners[T] ?? const [])) {
      listener(event);
    }
  }

  /// Reads each retained event once for this reader without affecting others.
  List<T> read<T extends Object>(EventReader<T> reader) {
    final batch = readSince<T>(reader._sequence);
    reader
      .._sequence = batch.throughSequence
      .._missed += batch.missedEvents;
    return batch.events.toList(growable: false);
  }

  /// Reads a typed stream after an explicit sequence for serialized cursors.
  EventBatch<T> readSince<T extends Object>(int sequence) {
    final retained = _retained[T] ?? const <_RetainedEvent>[];
    if (retained.isEmpty) {
      return EventBatch(
        records: const [],
        throughSequence: _sequences[T] ?? sequence,
        missedEvents: 0,
      );
    }
    final firstAvailable = retained.first.sequence;
    final missed = sequence < firstAvailable - 1
        ? firstAvailable - sequence - 1
        : 0;
    final records = <EventRecord<T>>[
      for (final entry in retained)
        if (entry.sequence > sequence)
          EventRecord(entry.sequence, entry.value as T),
    ];
    return EventBatch(
      records: records,
      throughSequence: retained.last.sequence,
      missedEvents: missed,
    );
  }

  int retainedCount<T extends Object>() => _retained[T]?.length ?? 0;

  void clear() {
    _listeners.clear();
    _retained.clear();
  }
}
