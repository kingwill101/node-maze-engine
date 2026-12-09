import 'dart:async';

import 'package:node/node_engine.dart';

/// Platform host only: no combat, movement, spawning, or upgrade rules.
class ScrapwakeSession {
  ScrapwakeSession._(this.app, this.scripts);
  final GameApp app;
  final LuaBehaviorScheduler scripts;
  final Set<String> _taps = {};
  double _accumulator = 0;
  Future<void>? _work;
  bool _closed = false;
  bool paused = false;
  static const step = 1 / 60;

  static Future<ScrapwakeSession> load(String source) async {
    final scripts = LuaBehaviorScheduler(
      onError: LuaBehaviorErrorHandlers.propagate,
    );
    final app = createNodeApp(luaScheduler: scripts);
    try {
      final director = app.context.world.create();
      await scripts.attach(
        entity: director,
        runtime: LuaBehaviorRuntime(app.context),
        source: source,
        scriptPath: 'assets/scrapwake.lua',
      );
      app.start();
      final session = ScrapwakeSession._(app, scripts);
      session._extract();
      return session;
    } catch (_) {
      await app.dispose();
      rethrow;
    }
  }

  Map get status =>
      app.context.resources.get<ScriptResources>().get('scrapwake') as Map;
  void tap(String physicalKey) {
    if (!_closed) _taps.add(physicalKey);
  }

  /// Rendering may request frames while Lua is awaiting. Run fixed steps one
  /// at a time and await their commands before starting another native frame.
  /// Cap wall-time debt at 250ms after stalls; each accepted step stays 1/60s.
  Future<void> advance(double wallDelta) {
    if (_closed || paused) return _work ?? Future.value();
    _accumulator = (_accumulator + wallDelta.clamp(0, .1)).clamp(0, .25);
    return _work ??= _drain().whenComplete(() => _work = null);
  }

  Future<void> _drain() async {
    while (!_closed && !paused && _accumulator + 1e-10 >= step) {
      _accumulator -= step;
      await tick();
    }
  }

  /// Explicit single-step entry point for reproducible game tests.
  Future<void> tick() async {
    if (_closed) return;
    final input = app.context.resources.get<ButtonInput<String>>();
    final taps = _taps.toList();
    _taps.clear();
    for (final key in taps) {
      input.press(key);
    }
    try {
      app.update(step);
      await scripts.idle;
      if (!_closed) _extract();
    } finally {
      for (final key in taps) {
        input.release(key);
      }
    }
  }

  void _extract() {
    app.runSchedule(ScheduleLabel.postUpdate, 0);
    SceneExtractor.extractInto(app.context, SceneRenderPlugin.sceneOf(app));
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    try {
      await _work;
    } finally {
      await app.dispose();
    }
  }
}
