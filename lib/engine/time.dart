/// Scaled application clock installed in every [GameApp].
///
/// Frame schedules continue to run with a zero delta while paused, allowing UI
/// and state systems to resume the simulation. Fixed schedules stop consuming
/// accumulated time until the clock advances again.
class TimeControl {
  double _relativeSpeed = 1;

  double delta = 0;
  double elapsed = 0;
  double unscaledDelta = 0;
  double unscaledElapsed = 0;
  int frame = 0;
  bool paused = false;

  double get relativeSpeed => _relativeSpeed;

  set relativeSpeed(double value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError.value(
        value,
        'relativeSpeed',
        'must be finite and non-negative',
      );
    }
    _relativeSpeed = value;
  }

  double advance(double realDelta) {
    unscaledDelta = realDelta;
    unscaledElapsed += realDelta;
    delta = paused ? 0 : realDelta * _relativeSpeed;
    elapsed += delta;
    frame++;
    return delta;
  }

  void pause() => paused = true;
  void resume() => paused = false;
  void togglePause() => paused = !paused;
}
