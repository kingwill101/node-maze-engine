/// Serializable state for a [DeterministicRandom] stream.
final class DeterministicRandomState {
  const DeterministicRandomState(this.a, this.b, this.c, this.d);

  final int a;
  final int b;
  final int c;
  final int d;

  @override
  bool operator ==(Object other) =>
      other is DeterministicRandomState &&
      other.a == a &&
      other.b == b &&
      other.c == c &&
      other.d == d;

  @override
  int get hashCode => Object.hash(a, b, c, d);
}

/// A platform-stable pseudo-random stream for simulation and rollback.
///
/// This xorshift128 implementation deliberately uses only 32-bit operations,
/// producing identical sequences on the Dart VM and JavaScript runtimes.
final class DeterministicRandom {
  DeterministicRandom(int seed) {
    var value = seed & _mask;
    _a = _mix(value += 0x9e3779b9);
    _b = _mix(value += 0x9e3779b9);
    _c = _mix(value += 0x9e3779b9);
    _d = _mix(value += 0x9e3779b9);
    if ((_a | _b | _c | _d) == 0) _d = 1;
  }

  DeterministicRandom.fromState(DeterministicRandomState state)
    : _a = state.a & _mask,
      _b = state.b & _mask,
      _c = state.c & _mask,
      _d = state.d & _mask {
    if ((_a | _b | _c | _d) == 0) {
      throw ArgumentError('A deterministic random state cannot be all zero');
    }
  }

  static const int _mask = 0xffffffff;
  late int _a;
  late int _b;
  late int _c;
  late int _d;

  DeterministicRandomState get state =>
      DeterministicRandomState(_a, _b, _c, _d);

  set state(DeterministicRandomState value) {
    if (((value.a | value.b | value.c | value.d) & _mask) == 0) {
      throw ArgumentError('A deterministic random state cannot be all zero');
    }
    _a = value.a & _mask;
    _b = value.b & _mask;
    _c = value.c & _mask;
    _d = value.d & _mask;
  }

  int nextUint32() {
    final t = (_a ^ ((_a << 11) & _mask)) & _mask;
    _a = _b;
    _b = _c;
    _c = _d;
    _d = (_d ^ (_d >>> 19) ^ t ^ (t >>> 8)) & _mask;
    return _d;
  }

  double nextDouble() => nextUint32() / 0x100000000;

  bool nextBool() => (nextUint32() & 1) != 0;

  int nextInt(int max) {
    if (max < 1 || max > 0x100000000) {
      throw RangeError.range(max, 1, 0x100000000, 'max');
    }
    // Rejection sampling avoids modulo bias while remaining deterministic.
    final limit = 0x100000000 - (0x100000000 % max);
    int value;
    do {
      value = nextUint32();
    } while (value >= limit);
    return value % max;
  }

  /// Derives an independent named stream without advancing this stream.
  DeterministicRandom fork(String name) {
    var seed = (_a ^ _b ^ _c ^ _d) & _mask;
    for (final codeUnit in name.codeUnits) {
      seed = ((seed ^ codeUnit) * 0x01000193) & _mask;
    }
    return DeterministicRandom(_mix(seed));
  }

  static int _mix(int value) {
    var mixed = value & _mask;
    mixed = (mixed ^ (mixed >>> 16)) & _mask;
    mixed = (mixed * 0x7feb352d) & _mask;
    mixed = (mixed ^ (mixed >>> 15)) & _mask;
    mixed = (mixed * 0x846ca68b) & _mask;
    return (mixed ^ (mixed >>> 16)) & _mask;
  }
}

/// Named deterministic streams shared by systems and scripting runtimes.
///
/// Stream names isolate unrelated features: adding weather randomness does not
/// perturb procedural level generation or enemy AI sequences.
final class DeterministicRandomStreams {
  DeterministicRandomStreams(this.seed);

  final int seed;
  final Map<String, DeterministicRandom> _streams = {};

  DeterministicRandom stream(String name) =>
      _streams.putIfAbsent(name, () => DeterministicRandom(seed).fork(name));

  Map<String, DeterministicRandomState> captureState() =>
      Map<String, DeterministicRandomState>.unmodifiable({
        for (final entry in _streams.entries) entry.key: entry.value.state,
      });

  void restoreState(Map<String, DeterministicRandomState> snapshot) {
    _streams
      ..clear()
      ..addAll({
        for (final entry in snapshot.entries)
          entry.key: DeterministicRandom.fromState(entry.value),
      });
  }
}
