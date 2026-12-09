import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/deterministic_random.dart';

void main() {
  test('equal seeds produce equal deterministic sequences', () {
    final first = DeterministicRandom(42);
    final second = DeterministicRandom(42);
    expect(
      List.generate(100, (_) => first.nextUint32()),
      List.generate(100, (_) => second.nextUint32()),
    );
  });

  test('state restores an exact continuation point', () {
    final random = DeterministicRandom(99);
    random.nextUint32();
    final checkpoint = random.state;
    final expected = List.generate(20, (_) => random.nextInt(17));
    random.state = checkpoint;
    expect(List.generate(20, (_) => random.nextInt(17)), expected);
  });

  test('named streams are isolated and serializable', () {
    final streams = DeterministicRandomStreams(1234);
    final level = streams.stream('level');
    final enemies = streams.stream('enemies');
    level.nextInt(100);
    enemies.nextInt(100);
    final checkpoint = streams.captureState();
    final expectedLevel = level.nextInt(100000);
    final expectedEnemies = enemies.nextInt(100000);

    streams.stream('weather').nextInt(100);
    streams.restoreState(checkpoint);

    expect(streams.stream('level').nextInt(100000), expectedLevel);
    expect(streams.stream('enemies').nextInt(100000), expectedEnemies);
    expect(streams.captureState(), isNot(contains('weather')));
  });

  test('forking does not advance the parent and names differ', () {
    final first = DeterministicRandom(7);
    final second = DeterministicRandom(7);
    final level = first.fork('level');
    final enemies = first.fork('enemies');
    expect(first.nextUint32(), second.nextUint32());
    expect(level.nextUint32(), isNot(enemies.nextUint32()));
  });
}
