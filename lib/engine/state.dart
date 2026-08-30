import 'context.dart';
import 'commands.dart';
import 'hierarchy.dart';
import 'schedule.dart';

/// Phase-specific schedule invoked by a typed application state transition.
sealed class StateSchedule<T extends Object> implements ScheduleKey {
  const StateSchedule(this.value);

  final T value;
  String get phase;

  @override
  String get name => '$phase<$T>($value)';

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is StateSchedule<T> &&
      other.value == value;

  @override
  int get hashCode => Object.hash(runtimeType, T, value);

  @override
  String toString() => name;
}

/// Runs once when [value] becomes the current state, including initial entry.
final class OnEnter<T extends Object> extends StateSchedule<T> {
  const OnEnter(super.value);

  @override
  String get phase => 'onEnter';
}

/// Runs once immediately before [value] stops being the current state.
final class OnExit<T extends Object> extends StateSchedule<T> {
  const OnExit(super.value);

  @override
  String get phase => 'onExit';
}

/// Runs once between exit and entry schedules for one exact state change.
final class OnTransition<T extends Object> implements ScheduleKey {
  const OnTransition(this.from, this.to);

  final T from;
  final T to;

  @override
  String get name => 'onTransition<$T>($from->$to)';

  @override
  bool operator ==(Object other) =>
      other is OnTransition<T> && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(T, from, to);

  @override
  String toString() => name;
}

/// Deferred, typed application state with transition observation.
class StateMachine<T extends Object> {
  StateMachine(this.current);

  T current;
  T? next;

  bool get hasPendingTransition => next != null && next != current;

  void setNext(T value) => next = value;

  (T, T)? apply() {
    final target = next;
    next = null;
    if (target == null || target == current) return null;
    final previous = current;
    current = target;
    return (previous, target);
  }
}

class StateTransition<T extends Object> {
  const StateTransition(this.from, this.to);

  final T from;
  final T to;
}

/// Marks an entity as owned by one state value.
///
/// The entity is despawned after that state's [OnExit] schedule completes.
final class StateScoped<T extends Object> {
  const StateScoped(this.value);

  final T value;
}

extension StateScopedCommands on Commands {
  /// Spawns an entity that is automatically removed when [value] exits.
  EntityCommands spawnScoped<T extends Object>(
    T value, [
    Iterable<Object> components = const <Object>[],
  ]) => spawnEntity(<Object>[...components, StateScoped<T>(value)]);
}

typedef StateScheduleRunner = void Function(
  ScheduleKey schedule,
  EngineContext context,
  double deltaSeconds,
);

abstract interface class _StateDriver {
  void apply(
    EngineContext context,
    double deltaSeconds,
    StateScheduleRunner run,
  );
}

final class _TypedStateDriver<T extends Object> implements _StateDriver {
  _TypedStateDriver(this.machine);

  final StateMachine<T> machine;
  bool _initialEntryPending = true;

  @override
  void apply(
    EngineContext context,
    double deltaSeconds,
    StateScheduleRunner run,
  ) {
    if (_initialEntryPending) {
      _initialEntryPending = false;
      run(OnEnter<T>(machine.current), context, deltaSeconds);
    }
    final transition = machine.apply();
    if (transition == null) return;
    final (from, to) = transition;
    run(OnExit<T>(from), context, deltaSeconds);
    final scoped = context.world
        .query<StateScoped<T>>()
        .where((entry) => entry.$2.value == from)
        .map((entry) => entry.$1)
        .toList(growable: false);
    for (final entity in scoped) {
      context.commands.despawnRecursive(entity);
    }
    context.world.flush();
    context.events.emit(StateTransition<T>(from, to));
    run(OnTransition<T>(from, to), context, deltaSeconds);
    run(OnEnter<T>(to), context, deltaSeconds);
  }
}

/// Type-erased registry that advances every state machine at frame boundaries.
final class StateRegistry {
  final Map<Type, _StateDriver> _drivers = <Type, _StateDriver>{};

  Iterable<Type> get stateTypes => List<Type>.unmodifiable(_drivers.keys);

  void register<T extends Object>(StateMachine<T> machine) {
    if (_drivers.containsKey(T)) {
      throw StateError('State $T is already initialized');
    }
    _drivers[T] = _TypedStateDriver<T>(machine);
  }

  void apply(
    EngineContext context,
    double deltaSeconds,
    StateScheduleRunner run,
  ) {
    for (final driver in _drivers.values.toList(growable: false)) {
      driver.apply(context, deltaSeconds, run);
    }
  }

  void applyState<T extends Object>(
    EngineContext context,
    double deltaSeconds,
    StateScheduleRunner run,
  ) {
    final driver = _drivers[T];
    if (driver == null) throw StateError('State $T is not initialized');
    driver.apply(context, deltaSeconds, run);
  }
}

/// Stateful schedule condition that is true while [value] is current.
RunCondition inState<T extends Object>(T value) =>
    (context) => context.resources.get<StateMachine<T>>().current == value;
