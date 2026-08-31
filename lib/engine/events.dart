import 'entity.dart';

typedef EventListener<T extends Object> = void Function(T event);

/// Independent cursor over one typed event stream.
class EventReader<T extends Object> {
  int _sequence = 0;
  int _missed = 0;

  int get sequence => _sequence;
  int get missedEvents => _missed;
}

/// Independent cursor for an event type discovered through reflection.
class TypeErasedEventReader {
  int _sequence = 0;
  int _missed = 0;

  int get sequence => _sequence;
  int get missedEvents => _missed;
}

/// Cancel handle for an immediate event listener.
final class EventSubscription {
  EventSubscription._(this._cancel);

  void Function()? _cancel;

  bool get isActive => _cancel != null;

  void cancel() {
    final cancel = _cancel;
    if (cancel == null) return;
    _cancel = null;
    cancel();
  }
}

class EventRecord<T extends Object> {
  const EventRecord(this.sequence, this.event, {int? order, this.target})
    : order = order ?? sequence;

  final int sequence;

  /// Global send order across every event type in this bus.
  final int order;
  final T event;
  final Entity? target;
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
  const _RetainedEvent(this.sequence, this.order, this.value, this.target);

  final int sequence;
  final int order;
  final Object value;
  final Entity? target;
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
  final Map<Type, Map<Entity, List<void Function(Object)>>> _targetListeners =
      {};
  final Map<Type, List<_RetainedEvent>> _retained = {};
  final Map<Type, int> _sequences = {};
  int _globalSequence = 0;

  EventSubscription on<T extends Object>(EventListener<T> listener) =>
      onType(T, (event) => listener(event as T));

  /// Registers an immediate listener for a reflected event type.
  EventSubscription onType(Type type, void Function(Object event) listener) {
    final listeners = _listeners[type] ??= <void Function(Object)>[];
    listeners.add(listener);
    return EventSubscription._(() {
      listeners.remove(listener);
      if (listeners.isEmpty) _listeners.remove(type);
    });
  }

  EventSubscription onTarget<T extends Object>(
    Entity target,
    EventListener<T> listener,
  ) => onTypeTarget(T, target, (event) => listener(event as T));

  /// Registers an immediate listener for one reflected type and entity target.
  EventSubscription onTypeTarget(
    Type type,
    Entity target,
    void Function(Object event) listener,
  ) {
    final byTarget = _targetListeners[type] ??= {};
    final listeners = byTarget[target] ??= <void Function(Object)>[];
    listeners.add(listener);
    return EventSubscription._(() {
      listeners.remove(listener);
      if (listeners.isEmpty) byTarget.remove(target);
      if (byTarget.isEmpty) _targetListeners.remove(type);
    });
  }

  void emit<T extends Object>(T event) => emitType(T, event);

  /// Emits an event globally while attaching an entity routing target.
  void emitTo<T extends Object>(Entity target, T event) =>
      emitTypeTo(T, target, event);

  void emitType(Type type, Object event) => _emitType(type, event, null);

  void emitTypeTo(Type type, Entity target, Object event) =>
      _emitType(type, event, target);

  void _emitType(Type type, Object event, Entity? target) {
    final sequence = (_sequences[type] ?? 0) + 1;
    _sequences[type] = sequence;
    final retained = _retained[type] ??= <_RetainedEvent>[];
    retained.add(_RetainedEvent(sequence, ++_globalSequence, event, target));
    if (retained.length > maxRetainedPerType) {
      retained.removeRange(0, retained.length - maxRetainedPerType);
    }
    for (final listener in List.of(_listeners[type] ?? const [])) {
      listener(event);
    }
    if (target != null) {
      for (final listener in List.of(
        _targetListeners[type]?[target] ?? const [],
      )) {
        listener(event);
      }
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

  List<T> readTarget<T extends Object>(
    EventReader<T> reader,
    Entity target, {
    bool includeBroadcast = false,
  }) {
    final batch = readSinceTarget<T>(
      reader._sequence,
      target,
      includeBroadcast: includeBroadcast,
    );
    reader
      .._sequence = batch.throughSequence
      .._missed += batch.missedEvents;
    return batch.events.toList(growable: false);
  }

  /// Reads a reflected stream once for this reader without affecting others.
  List<Object> readType(Type type, TypeErasedEventReader reader) {
    final batch = readSinceType(type, reader._sequence);
    reader
      .._sequence = batch.throughSequence
      .._missed += batch.missedEvents;
    return batch.events.toList(growable: false);
  }

  List<Object> readTypeTarget(
    Type type,
    TypeErasedEventReader reader,
    Entity target, {
    bool includeBroadcast = false,
  }) {
    final batch = readSinceTypeTarget(
      type,
      reader._sequence,
      target,
      includeBroadcast: includeBroadcast,
    );
    reader
      .._sequence = batch.throughSequence
      .._missed += batch.missedEvents;
    return batch.events.toList(growable: false);
  }

  /// Reads a typed stream after an explicit sequence for serialized cursors.
  EventBatch<T> readSince<T extends Object>(int sequence) {
    final batch = readSinceType(T, sequence);
    return EventBatch<T>(
      records: [
        for (final record in batch.records)
          EventRecord<T>(
            record.sequence,
            record.event as T,
            order: record.order,
            target: record.target,
          ),
      ],
      throughSequence: batch.throughSequence,
      missedEvents: batch.missedEvents,
    );
  }

  EventBatch<Object> readSinceType(Type type, int sequence) {
    final retained = _retained[type] ?? const <_RetainedEvent>[];
    if (retained.isEmpty) {
      return EventBatch<Object>(
        records: const [],
        throughSequence: _sequences[type] ?? sequence,
        missedEvents: 0,
      );
    }
    final firstAvailable = retained.first.sequence;
    final missed = sequence < firstAvailable - 1
        ? firstAvailable - sequence - 1
        : 0;
    final records = <EventRecord<Object>>[
      for (final entry in retained)
        if (entry.sequence > sequence)
          EventRecord(
            entry.sequence,
            entry.value,
            order: entry.order,
            target: entry.target,
          ),
    ];
    return EventBatch(
      records: records,
      throughSequence: retained.last.sequence,
      missedEvents: missed,
    );
  }

  /// Reads events addressed to [target], optionally including broadcasts.
  EventBatch<T> readSinceTarget<T extends Object>(
    int sequence,
    Entity target, {
    bool includeBroadcast = false,
  }) {
    final batch = readSince<T>(sequence);
    return EventBatch<T>(
      records: List.unmodifiable(
        batch.records.where(
          (record) =>
              record.target == target ||
              (includeBroadcast && record.target == null),
        ),
      ),
      throughSequence: batch.throughSequence,
      missedEvents: batch.missedEvents,
    );
  }

  EventBatch<Object> readSinceTypeTarget(
    Type type,
    int sequence,
    Entity target, {
    bool includeBroadcast = false,
  }) {
    final batch = readSinceType(type, sequence);
    return EventBatch<Object>(
      records: List.unmodifiable(
        batch.records.where(
          (record) =>
              record.target == target ||
              (includeBroadcast && record.target == null),
        ),
      ),
      throughSequence: batch.throughSequence,
      missedEvents: batch.missedEvents,
    );
  }

  int retainedCount<T extends Object>() => _retained[T]?.length ?? 0;

  int retainedCountType(Type type) => _retained[type]?.length ?? 0;

  void clear() {
    _listeners.clear();
    _targetListeners.clear();
    _retained.clear();
    _sequences.clear();
    _globalSequence = 0;
  }
}
