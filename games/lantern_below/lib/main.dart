import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart' as scene;
import 'package:node/node_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'expedition.dart';

const ink = Color(0xff112b32),
    paper = Color(0xffd5e0cf),
    brass = Color(0xffe4b967),
    mist = Color(0xff8faaa7);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LanternBelowApp());
}

class LanternBelowApp extends StatelessWidget {
  const LanternBelowApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lantern Below',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: brass,
        brightness: Brightness.dark,
      ),
      textTheme: ThemeData.dark().textTheme.apply(
        bodyColor: paper,
        displayColor: paper,
      ),
    ),
    home: const ExpeditionView(),
  );
}

class ExpeditionView extends StatefulWidget {
  const ExpeditionView({super.key});
  @override
  State<ExpeditionView> createState() => _ExpeditionViewState();
}

class _ExpeditionViewState extends State<ExpeditionView>
    with WidgetsBindingObserver {
  GameApp? game;
  SharedPreferences? preferences;
  String? error, saveError;
  String source = '';
  bool journal = false;
  bool restarting = false;
  int savedRevision = 0;
  Future<void> saveQueue = Future.value();
  final gameFocus = FocusNode(debugLabel: 'Lantern Below controls');
  static const saveKey = 'lantern_below.progress.v1';
  final environment = SceneEnvironment3d(
    bloom: true,
    bloomIntensity: .22,
    bloomThreshold: .85,
    vignette: true,
    vignetteIntensity: .35,
    ambientOcclusion: true,
    exposure: 1.1,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }

  Future<void> load() async {
    try {
      await scene.Scene.initializeStaticResources();
      preferences = await SharedPreferences.getInstance();
      source = await rootBundle.loadString('assets/first_descent.lua');
      final app = await createLanternBelow(
        source,
        progress: GardenProgress.decode(preferences!.getString(saveKey)),
      );
      if (!mounted) {
        await app.dispose();
        return;
      }
      setState(() => game = app);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && game != null) {
      setState(
        () => game!.context.resources.get<ExpeditionState>().active = false,
      );
    }
  }

  void persist(ExpeditionState state) {
    if (savedRevision == state.progress.revision) return;
    savedRevision = state.progress.revision;
    final data = state.progress.encode();
    saveQueue = saveQueue
        .then((_) async {
          final ok = await preferences!.setString(saveKey, data);
          if (!ok) throw StateError('Storage rejected the save');
          if (mounted && saveError != null) setState(() => saveError = null);
        })
        .catchError((Object e) {
          if (mounted) {
            setState(
              () => saveError =
                  'Progress could not be saved. Keep this session open.',
            );
          }
        });
  }

  Future<void> newExpedition() async {
    if (restarting) return;
    setState(() => restarting = true);
    final old = game!;
    old.context.resources.get<ExpeditionState>().active = false;
    try {
      await saveQueue;
      final app = await createLanternBelow(source);
      if (!mounted) {
        await app.dispose();
        return;
      }
      app.context.resources.get<ExpeditionState>().active = true;
      setState(() {
        game = app;
        savedRevision = -1;
        journal = false;
      });
      gameFocus.requestFocus();
      // setState schedules replacement; the old SceneView still owns a ticker
      // until that frame has rebuilt and unmounted it.
      await WidgetsBinding.instance.endOfFrame;
      await old.dispose();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => restarting = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    gameFocus.dispose();
    if (game != null) unawaited(game!.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'The garden could not open',
                  style: TextStyle(fontSize: 28),
                ),
                const SizedBox(height: 16),
                SelectableText(error!),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    setState(() => error = null);
                    unawaited(load());
                  },
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final app = game;
    if (app == null) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wb_twilight, color: brass, size: 48),
              SizedBox(height: 24),
              Text('Waking the lantern…'),
            ],
          ),
        ),
      );
    }
    final s = app.context.resources.get<ExpeditionState>();
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            setState(() => s.active = !s.active);
          },
          const SingleActivator(LogicalKeyboardKey.keyM): () {
            setState(() => journal = !journal);
          },
        },
        child: FlutterKeyboardInput(
          app: app,
          focusNode: gameFocus,
          consumeEvents: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final small = constraints.maxWidth < 720;
              return Stack(
                fit: StackFit.expand,
                children: [
                  NodeSceneView(
                    key: ObjectKey(app),
                    app: app,
                    environment: environment,
                    onTick: (_, _) {
                      persist(s);
                      if (mounted) setState(() {});
                    },
                  ),
                  // Shutter changes visibility as well as charge consumption.
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, .05),
                          radius: s.dimmed ? .36 : .85,
                          colors: [
                            Colors.transparent,
                            ink.withValues(alpha: s.dimmed ? .97 : .62),
                          ],
                          stops: const [.2, 1],
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: EdgeInsets.all(small ? 16 : 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'LANTERN BELOW',
                                      style: TextStyle(
                                        fontFamily: 'Georgia',
                                        fontSize: 23,
                                        letterSpacing: 2,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      s.region,
                                      style: const TextStyle(
                                        color: mist,
                                        fontSize: 12,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Field journal (M)',
                                onPressed: () =>
                                    setState(() => journal = !journal),
                                icon: const Icon(
                                  Icons.menu_book_outlined,
                                  color: brass,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Pause (Escape)',
                                onPressed: () =>
                                    setState(() => s.active = !s.active),
                                icon: Icon(
                                  s.active ? Icons.pause : Icons.play_arrow,
                                  color: paper,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          SizedBox(
                            width: small ? 180 : 230,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.flare,
                                      size: 16,
                                      color: brass,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${s.charge.ceil()} LIGHT',
                                      style: TextStyle(
                                        color: s.charge < 25
                                            ? const Color(0xffeda08a)
                                            : brass,
                                        letterSpacing: 2,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      s.dimmed ? 'SHUTTERED' : 'OPEN',
                                      style: const TextStyle(
                                        fontSize: 9,
                                        color: mist,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                LinearProgressIndicator(
                                  value: (s.charge / s.level.capacity).clamp(
                                    0,
                                    1,
                                  ),
                                  color: brass,
                                  backgroundColor: const Color(0xff3e5150),
                                  minHeight: 3,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  '${s.progress.planted.length} / 3 planted  ·  ${s.carried.length} carried',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (journal)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Journal(state: s, compact: small),
                            ),
                          const Spacer(),
                          if (saveError != null)
                            Text(
                              saveError!,
                              style: const TextStyle(color: Color(0xffeda08a)),
                            ),
                          if (s.messageTime > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                s.message,
                                style: const TextStyle(
                                  color: paper,
                                  fontSize: 14,
                                  shadows: [
                                    Shadow(color: Colors.black, blurRadius: 8),
                                  ],
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: ink.withValues(alpha: .92),
                              border: Border(
                                left: BorderSide(color: brass, width: 2),
                              ),
                            ),
                            child: Text(
                              s.prompt,
                              style: const TextStyle(
                                color: brass,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (!small)
                            const Text(
                              'WASD / ARROWS  move     E  interact     Q  shutter     SPACE  flare     M  journal',
                              style: TextStyle(
                                color: mist,
                                fontSize: 10,
                                letterSpacing: 1,
                              ),
                            ),
                          if (small)
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: () => s.interactRequested = true,
                                  child: const Text('Interact'),
                                ),
                                TextButton(
                                  onPressed: () => s.dimRequested = true,
                                  child: const Text('Shutter'),
                                ),
                                TextButton(
                                  onPressed: () => s.pulseRequested = true,
                                  child: const Text('Flare'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!s.active || s.won)
                    ColoredBox(
                      color: ink.withValues(alpha: .86),
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(28),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 470),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.wb_twilight,
                                  size: 52,
                                  color: brass,
                                ),
                                const SizedBox(height: 28),
                                Text(
                                  s.won
                                      ? 'A garden,\nawake again.'
                                      : s.elapsed > 0
                                      ? 'Rest a moment.'
                                      : 'Bring a little\nlight back.',
                                  style: TextStyle(
                                    fontFamily: 'Georgia',
                                    fontSize: small ? 42 : 58,
                                    height: 1.05,
                                    color: paper,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  s.won
                                      ? 'Whisper fern. Ember bell. Moon orchid. Three small lives, returned to the sanctuary.'
                                      : 'Below the sanctuary, three seeds wait in the old gardens. Gather them and return home to plant them.\n\nLight keeps shades away, but draws hungry moths. Shutter your lantern to conserve it. A flare buys you room. If it goes dark, you lose the seeds you carry.',
                                  style: const TextStyle(
                                    color: mist,
                                    height: 1.65,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: brass,
                                    foregroundColor: ink,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 28,
                                      vertical: 20,
                                    ),
                                  ),
                                  onPressed: restarting
                                      ? null
                                      : () {
                                          if (s.won) {
                                            unawaited(newExpedition());
                                          } else {
                                            setState(() => s.active = true);
                                            gameFocus.requestFocus();
                                          }
                                        },
                                  child: Text(
                                    s.won
                                        ? restarting
                                              ? 'Preparing the garden…'
                                              : 'Begin a fresh garden'
                                        : s.elapsed > 0
                                        ? 'Return to the garden'
                                        : 'Take the lantern',
                                  ),
                                ),
                                const SizedBox(height: 18),
                                const Text(
                                  'WASD move · E gather / plant · Q shutter · Space flare',
                                  style: TextStyle(color: mist, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (saveError != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: SafeArea(
                        child: Material(
                          color: ink,
                          child: TextButton.icon(
                            icon: const Icon(Icons.warning_amber, color: brass),
                            label: const Text(
                              'Save failed · Retry saving progress',
                            ),
                            onPressed: () {
                              savedRevision = -1;
                              persist(s);
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class Journal extends StatelessWidget {
  const Journal({required this.state, required this.compact, super.key});
  final ExpeditionState state;
  final bool compact;
  @override
  Widget build(BuildContext context) => Container(
    width: compact ? 210 : 260,
    padding: const EdgeInsets.all(16),
    color: ink.withValues(alpha: .96),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'FIELD NOTES',
          style: TextStyle(color: brass, letterSpacing: 2, fontSize: 10),
        ),
        const SizedBox(height: 12),
        for (final seed in state.level.seeds)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${state.progress.planted.contains(seed.id)
                  ? '✦'
                  : state.carried.contains(seed.id)
                  ? '◈'
                  : '○'}  ${seed.name}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        const SizedBox(height: 8),
        SizedBox(
          height: compact ? 130 : 170,
          width: 220,
          child: CustomPaint(painter: GardenMap(state)),
        ),
        const SizedBox(height: 8),
        const Text(
          'West: keep your light open.\nEast: moths follow a bright lantern.\nNorth: give the sun-lock 25 light.',
          style: TextStyle(color: mist, fontSize: 11, height: 1.6),
        ),
      ],
    ),
  );
}

class GardenMap extends CustomPainter {
  GardenMap(this.state);
  final ExpeditionState state;
  @override
  void paint(Canvas canvas, Size size) {
    final l = state.level, cell = size.width / l.width;
    for (var z = 0; z < l.height; z++) {
      for (var x = 0; x < l.width; x++) {
        if (!state.discovered.contains(z * l.width + x) ||
            l.tile(x, z) == '#') {
          continue;
        }
        canvas.drawRect(
          Rect.fromLTWH(x * cell, z * cell, cell - 1, cell - 1),
          Paint()
            ..color = l.tile(x, z) == 'G' && !state.progress.gateOpen
                ? brass
                : const Color(0xff58706a),
        );
      }
    }
    canvas.drawCircle(
      Offset(state.x * cell + cell / 2, state.z * cell + cell / 2),
      3,
      Paint()..color = brass,
    );
    canvas.drawCircle(
      Offset(l.startX * cell + cell / 2, l.startZ * cell + cell / 2),
      3,
      Paint()..color = paper,
    );
  }

  @override
  bool shouldRepaint(GardenMap oldDelegate) => true;
}
