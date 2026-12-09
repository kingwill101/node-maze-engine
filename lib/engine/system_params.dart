import 'dart:collection';

import 'commands.dart';
import 'entity.dart';
import 'events.dart';
import 'query.dart';
import 'schedule.dart';
import 'system.dart';

/// A declarative value resolved from an [EngineContext] for each system run.
abstract interface class SystemParam<T> {
  SystemAccess get access;
  T resolve(EngineContext context, double deltaSeconds);
}

/// Read-only access to a singleton ECS resource.
final class Res<T extends Object> {
  const Res(this.value);
  final T value;
}

/// Mutable access to a singleton ECS resource, marked changed on resolution.
final class ResMut<T extends Object> {
  const ResMut(this.value);
  final T value;
}

final class ResParam<T extends Object> implements SystemParam<Res<T>> {
  const ResParam();

  @override
  SystemAccess get access => SystemAccess(resourceReads: {'$T'});

  @override
  Res<T> resolve(EngineContext context, double deltaSeconds) =>
      Res<T>(context.resources.get<T>());
}

final class ResMutParam<T extends Object> implements SystemParam<ResMut<T>> {
  const ResMutParam();

  @override
  SystemAccess get access => SystemAccess(resourceWrites: {'$T'});

  @override
  ResMut<T> resolve(EngineContext context, double deltaSeconds) =>
      ResMut<T>(context.resources.getMut<T>());
}

/// The current schedule delta as a typed system parameter.
final class DeltaSeconds {
  const DeltaSeconds(this.value);
  final double value;
}

final class DeltaParam implements SystemParam<DeltaSeconds> {
  const DeltaParam();

  @override
  SystemAccess get access => const SystemAccess();

  @override
  DeltaSeconds resolve(EngineContext context, double deltaSeconds) =>
      DeltaSeconds(deltaSeconds);
}

final class CommandsParam implements SystemParam<Commands> {
  const CommandsParam();

  @override
  SystemAccess get access => const SystemAccess();

  @override
  Commands resolve(EngineContext context, double deltaSeconds) =>
      context.commands;
}

/// Events consumed independently by one parameterized system registration.
final class Events<T extends Object> extends IterableBase<T> {
  Events(List<T> values) : values = List<T>.unmodifiable(values);
  final List<T> values;

  @override
  Iterator<T> get iterator => values.iterator;
}

final class EventReaderParam<T extends Object>
    implements SystemParam<Events<T>> {
  final EventReader<T> _reader = EventReader<T>();

  @override
  SystemAccess get access => SystemAccess(resourceReads: {'events:$T'});

  @override
  Events<T> resolve(EngineContext context, double deltaSeconds) =>
      Events<T>(context.events.read(_reader));
}

/// State local to one parameter object and therefore one system registration.
final class Local<T> {
  Local(this.value);
  T value;
}

final class LocalParam<T> implements SystemParam<Local<T>> {
  LocalParam(this.create);
  final T Function() create;
  Local<T>? _local;

  @override
  SystemAccess get access => const SystemAccess();

  @override
  Local<T> resolve(EngineContext context, double deltaSeconds) {
    return _local ??= Local<T>(create());
  }
}

typedef QueryItem1<A extends Object> = ({Entity entity, A first});
typedef QueryItem2<A extends Object, B extends Object> = ({
  Entity entity,
  A first,
  B second,
});
typedef QueryItem3<A extends Object, B extends Object, C extends Object> = ({
  Entity entity,
  A first,
  B second,
  C third,
});
typedef QueryItem4<
  A extends Object,
  B extends Object,
  C extends Object,
  D extends Object
> = ({Entity entity, A first, B second, C third, D fourth});

final class Query1<A extends Object> extends IterableBase<QueryItem1<A>> {
  Query1(List<QueryItem1<A>> rows) : rows = List.unmodifiable(rows);
  final List<QueryItem1<A>> rows;

  @override
  Iterator<QueryItem1<A>> get iterator => rows.iterator;
}

final class Query2<A extends Object, B extends Object>
    extends IterableBase<QueryItem2<A, B>> {
  Query2(List<QueryItem2<A, B>> rows) : rows = List.unmodifiable(rows);
  final List<QueryItem2<A, B>> rows;

  @override
  Iterator<QueryItem2<A, B>> get iterator => rows.iterator;
}

final class Query3<A extends Object, B extends Object, C extends Object>
    extends IterableBase<QueryItem3<A, B, C>> {
  Query3(List<QueryItem3<A, B, C>> rows) : rows = List.unmodifiable(rows);
  final List<QueryItem3<A, B, C>> rows;

  @override
  Iterator<QueryItem3<A, B, C>> get iterator => rows.iterator;
}

final class Query4<
  A extends Object,
  B extends Object,
  C extends Object,
  D extends Object
>
    extends IterableBase<QueryItem4<A, B, C, D>> {
  Query4(List<QueryItem4<A, B, C, D>> rows) : rows = List.unmodifiable(rows);
  final List<QueryItem4<A, B, C, D>> rows;

  @override
  Iterator<QueryItem4<A, B, C, D>> get iterator => rows.iterator;
}

abstract base class _TypedQueryParam<T> implements SystemParam<T> {
  _TypedQueryParam({
    required Iterable<Type> types,
    required Iterable<Type> writes,
    QueryFilter? filter,
    bool unordered = false,
  }) : types = List<Type>.unmodifiable(types),
       writes = Set<Type>.unmodifiable(writes),
       state = QueryRowState(
         filter ?? QueryFilter(),
         read: types.where((type) => !writes.contains(type)),
         write: writes,
         unordered: unordered,
       );

  final List<Type> types;
  final Set<Type> writes;
  final QueryRowState state;

  Iterable<Object> get _filterKeys sync* {
    yield* state.filter.all;
    yield* state.filter.any;
    yield* state.filter.none;
    for (final clause in state.filter.anyOf) {
      yield* clause.all;
      yield* clause.any;
      yield* clause.none;
    }
  }

  @override
  SystemAccess get access => SystemAccess(
    reads: {
      for (final type in types.where((type) => !writes.contains(type))) '$type',
      for (final key in _filterKeys.where((key) => !writes.contains(key)))
        '$key',
    },
    writes: {for (final type in writes) '$type'},
  );
}

final class Query1Param<A extends Object> extends _TypedQueryParam<Query1<A>> {
  Query1Param({bool write = false, super.filter, super.unordered = false})
    : super(types: [A], writes: write ? [A] : const []);

  @override
  Query1<A> resolve(EngineContext context, double deltaSeconds) => Query1([
    for (final row in state.readRows(context.world))
      (entity: row.entity, first: row.component<A>()),
  ]);
}

final class Query2Param<A extends Object, B extends Object>
    extends _TypedQueryParam<Query2<A, B>> {
  Query2Param({
    bool writeFirst = false,
    bool writeSecond = false,
    super.filter,
    super.unordered = false,
  }) : super(types: [A, B], writes: [if (writeFirst) A, if (writeSecond) B]);

  @override
  Query2<A, B> resolve(EngineContext context, double deltaSeconds) => Query2([
    for (final row in state.readRows(context.world))
      (
        entity: row.entity,
        first: row.component<A>(),
        second: row.component<B>(),
      ),
  ]);
}

final class Query3Param<A extends Object, B extends Object, C extends Object>
    extends _TypedQueryParam<Query3<A, B, C>> {
  Query3Param({
    Set<Type> writes = const {},
    super.filter,
    super.unordered = false,
  }) : super(types: [A, B, C], writes: writes);

  @override
  Query3<A, B, C> resolve(EngineContext context, double deltaSeconds) =>
      Query3([
        for (final row in state.readRows(context.world))
          (
            entity: row.entity,
            first: row.component<A>(),
            second: row.component<B>(),
            third: row.component<C>(),
          ),
      ]);
}

final class Query4Param<
  A extends Object,
  B extends Object,
  C extends Object,
  D extends Object
>
    extends _TypedQueryParam<Query4<A, B, C, D>> {
  Query4Param({
    Set<Type> writes = const {},
    super.filter,
    super.unordered = false,
  }) : super(types: [A, B, C, D], writes: writes);

  @override
  Query4<A, B, C, D> resolve(EngineContext context, double deltaSeconds) =>
      Query4([
        for (final row in state.readRows(context.world))
          (
            entity: row.entity,
            first: row.component<A>(),
            second: row.component<B>(),
            third: row.component<C>(),
            fourth: row.component<D>(),
          ),
      ]);
}

/// Base contract implemented by generated parameter-arity system adapters.
abstract interface class ParameterizedSystem implements EngineSystem {
  SystemAccess get declaredAccess;
}

SystemAccess _mergeAccess(Iterable<SystemAccess> values) => SystemAccess(
  reads: {for (final value in values) ...value.reads},
  writes: {for (final value in values) ...value.writes},
  resourceReads: {for (final value in values) ...value.resourceReads},
  resourceWrites: {for (final value in values) ...value.resourceWrites},
  exclusive: values.any((value) => value.exclusive),
);

final class System1<A> implements ParameterizedSystem {
  System1(this.first, this.run) : declaredAccess = _mergeAccess([first.access]);
  final SystemParam<A> first;
  final void Function(A first) run;

  @override
  final SystemAccess declaredAccess;

  @override
  void update(EngineContext context, double deltaSeconds) =>
      run(first.resolve(context, deltaSeconds));
}

final class System2<A, B> implements ParameterizedSystem {
  System2(this.first, this.second, this.run)
    : declaredAccess = _mergeAccess([first.access, second.access]);
  final SystemParam<A> first;
  final SystemParam<B> second;
  final void Function(A first, B second) run;

  @override
  final SystemAccess declaredAccess;

  @override
  void update(EngineContext context, double deltaSeconds) => run(
    first.resolve(context, deltaSeconds),
    second.resolve(context, deltaSeconds),
  );
}

final class System3<A, B, C> implements ParameterizedSystem {
  System3(this.first, this.second, this.third, this.run)
    : declaredAccess = _mergeAccess([
        first.access,
        second.access,
        third.access,
      ]);
  final SystemParam<A> first;
  final SystemParam<B> second;
  final SystemParam<C> third;
  final void Function(A first, B second, C third) run;

  @override
  final SystemAccess declaredAccess;

  @override
  void update(EngineContext context, double deltaSeconds) => run(
    first.resolve(context, deltaSeconds),
    second.resolve(context, deltaSeconds),
    third.resolve(context, deltaSeconds),
  );
}

final class System4<A, B, C, D> implements ParameterizedSystem {
  System4(this.first, this.second, this.third, this.fourth, this.run)
    : declaredAccess = _mergeAccess([
        first.access,
        second.access,
        third.access,
        fourth.access,
      ]);
  final SystemParam<A> first;
  final SystemParam<B> second;
  final SystemParam<C> third;
  final SystemParam<D> fourth;
  final void Function(A first, B second, C third, D fourth) run;

  @override
  final SystemAccess declaredAccess;

  @override
  void update(EngineContext context, double deltaSeconds) => run(
    first.resolve(context, deltaSeconds),
    second.resolve(context, deltaSeconds),
    third.resolve(context, deltaSeconds),
    fourth.resolve(context, deltaSeconds),
  );
}
