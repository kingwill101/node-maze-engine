import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart' as scene;
import 'package:node/node_engine.dart';

import 'session.dart';

const navy = Color(0xff24364b),
    steel = Color(0xff98acbf),
    chalk = Color(0xffedf0e6),
    orange = Color(0xffefa36c),
    mint = Color(0xff7ad8d4);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ScrapwakeApp());
}

class ScrapwakeApp extends StatelessWidget {
  const ScrapwakeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Scrapwake',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: navy,
      colorScheme: ColorScheme.fromSeed(
        seedColor: orange,
        brightness: Brightness.dark,
      ),
      fontFamily: 'monospace',
    ),
    home: const ScrapwakeView(),
  );
}

class ScrapwakeView extends StatefulWidget {
  const ScrapwakeView({super.key});
  @override
  State<ScrapwakeView> createState() => _ScrapwakeViewState();
}

class _ScrapwakeViewState extends State<ScrapwakeView>
    with WidgetsBindingObserver {
  ScrapwakeSession? session;
  String? error;
  final controls = FocusNode(debugLabel: 'Scrapwake controls');
  bool advancing = false;
  final environment = SceneEnvironment3d(
    bloom: true,
    bloomIntensity: .2,
    bloomThreshold: .8,
    ambientOcclusion: true,
    vignette: true,
    vignetteIntensity: .15,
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
      final s = await ScrapwakeSession.load(
        await rootBundle.loadString('assets/scrapwake.lua'),
      );
      if (!mounted) {
        await s.dispose();
        return;
      }
      setState(() => session = s);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  void tap(String key) {
    session!.tap(key);
    controls.requestFocus();
  }

  void pause() {
    setState(() => session!.paused = !session!.paused);
    controls.requestFocus();
  }

  Future<void> frame(double dt) async {
    final s = session!;
    // advance records time even if its existing task is still draining.
    final task = s.advance(dt);
    if (mounted) setState(() {});
    if (advancing) return;
    advancing = true;
    try {
      await task;
      if (mounted) setState(() {});
    } catch (e) {
      s.paused = true;
      if (mounted) setState(() => error = e.toString());
    } finally {
      advancing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && session != null) {
      setState(() => session!.paused = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controls.dispose();
    if (session != null) unawaited(session!.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: SelectableText('Rig offline\n\n$error'),
          ),
        ),
      );
    }
    final s = session;
    if (s == null) {
      return const Scaffold(
        body: Center(
          child: Text(
            'ASSEMBLING THE RIG…',
            style: TextStyle(color: orange, letterSpacing: 3),
          ),
        ),
      );
    }
    final g = s.status, phase = g['phase'];
    final overlay =
        phase == 'title' || phase == 'lost' || phase == 'won' || s.paused;
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): pause},
        child: FlutterKeyboardInput(
          app: s.app,
          focusNode: controls,
          consumeEvents: false,
          child: LayoutBuilder(
            builder: (context, box) {
              final narrow = box.maxWidth < 760;
              return Stack(
                fit: StackFit.expand,
                children: [
                  // Fit the entire arena even in a tall host window.
                  Center(
                    child: AspectRatio(
                      aspectRatio: 1.3,
                      child: NodeSceneView(
                        app: s.app,
                        advanceApp: false,
                        environment: environment,
                        onTick: (_, dt) => unawaited(frame(dt)),
                      ),
                    ),
                  ),
                  if ((g['hit_flash'] as num) > 0)
                    IgnorePointer(
                      child: ColoredBox(color: orange.withValues(alpha: .12)),
                    ),
                  SafeArea(
                    child: Padding(
                      padding: EdgeInsets.all(narrow ? 16 : 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'SCRAPWAKE',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 30,
                                        letterSpacing: 3,
                                        color: chalk,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'BREAKWATER YARD / COASTAL BLOCKADE',
                                      style: TextStyle(
                                        color: steel,
                                        fontSize: 10,
                                        letterSpacing: 2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: pause,
                                tooltip: 'Pause (Escape)',
                                icon: const Icon(Icons.pause, color: chalk),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 26,
                            runSpacing: 12,
                            children: [
                              meter(
                                'HULL',
                                '${g['hull']} / ${g['max_hull']}',
                                mint,
                              ),
                              meter('WAVE', '${g['wave']} / 5', chalk),
                              meter('SCRAP', '${g['scrap']}', orange),
                              meter('ORDNANCE', '${g['rockets']}', orange),
                              if (!narrow)
                                meter('CANNON', 'LV ${g['damage']}', chalk),
                            ],
                          ),
                          const Spacer(),
                          if ((g['boss_hull'] as num) > 0 &&
                              phase == 'combat') ...[
                            const Text(
                              'ARMORED PATROL LEADER',
                              style: TextStyle(
                                color: orange,
                                fontSize: 11,
                                letterSpacing: 2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value:
                                  (g['boss_hull'] as num) /
                                  (g['boss_max'] as num),
                              color: orange,
                              backgroundColor: navy,
                              minHeight: 6,
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            g['message'] as String,
                            style: const TextStyle(
                              color: chalk,
                              fontSize: 12,
                              shadows: [
                                Shadow(color: Colors.black, blurRadius: 5),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (phase == 'dock')
                            Container(
                              padding: const EdgeInsets.all(12),
                              color: navy.withValues(alpha: .95),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  action('1 · CANNON / 6', () => tap('Digit1')),
                                  action('2 · REPAIR / 4', () => tap('Digit2')),
                                  action('3 · MAGNET / 5', () => tap('Digit3')),
                                  action(
                                    'ENTER · LAUNCH',
                                    () => tap('Enter'),
                                    primary: true,
                                  ),
                                ],
                              ),
                            ),
                          if (phase == 'combat')
                            Text(
                              (g['dash'] as num) > 0
                                  ? 'DASH RECHARGING'
                                  : 'SHIFT · DASH READY',
                              style: const TextStyle(color: mint, fontSize: 11),
                            ),
                          const SizedBox(height: 16),
                          const Text(
                            'WASD move · SPACE twin cannon · E heavy rocket · SHIFT boost · ESC pause',
                            style: TextStyle(color: steel, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (overlay)
                    ColoredBox(
                      color: navy.withValues(alpha: .94),
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(28),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 540),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'SCRAPWAKE / OPERATION BREAKWATER',
                                  style: TextStyle(
                                    color: orange,
                                    fontSize: 11,
                                    letterSpacing: 2,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                Text(
                                  s.paused
                                      ? 'RIG ON\nSTANDBY.'
                                      : phase == 'won'
                                      ? 'BLOCKADE\nBROKEN.'
                                      : phase == 'lost'
                                      ? 'RIG\nDISABLED.'
                                      : 'BREAK THE\nBLOCKADE.',
                                  style: TextStyle(
                                    fontSize: narrow ? 50 : 72,
                                    fontWeight: FontWeight.w900,
                                    color: chalk,
                                    height: .98,
                                    letterSpacing: -2,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  s.paused
                                      ? 'Your contract is waiting.'
                                      : phase == 'won'
                                      ? 'Channel secured. Salvage recovered. Combat score: ${g['score']}.'
                                      : phase == 'lost'
                                      ? 'The scavengers got your rig. Start a fresh contract and try a different upgrade path.'
                                      : 'Take an armed salvage craft into Breakwater Yard. Fight attack boats and gun launches through five escalating contacts, then sink the armored patrol leader.\n\nHold Space for twin-cannon fire. Press E for a limited blast-radius rocket. Boost through incoming fire with Shift. Recover wreckage and refit between contacts.',
                                  style: const TextStyle(
                                    color: steel,
                                    fontSize: 14,
                                    height: 1.8,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                action(
                                  s.paused
                                      ? 'RESUME CONTRACT'
                                      : phase == 'title'
                                      ? 'ASSEMBLE RIG'
                                      : 'NEW CONTRACT',
                                  () {
                                    if (s.paused) {
                                      pause();
                                    } else {
                                      tap(phase == 'title' ? 'Enter' : 'KeyR');
                                    }
                                  },
                                  primary: true,
                                ),
                                const SizedBox(height: 20),
                                const Text(
                                  'No cargo is worth a dead engine.',
                                  style: TextStyle(color: orange, fontSize: 12),
                                ),
                              ],
                            ),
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

  Widget meter(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: steel, fontSize: 10, letterSpacing: 2),
      ),
      const SizedBox(height: 5),
      Text(
        value,
        style: TextStyle(
          color: color,
          fontSize: 22,
          fontWeight: FontWeight.bold,
        ),
      ),
    ],
  );
  Widget action(String text, VoidCallback onTap, {bool primary = false}) =>
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: primary ? orange : const Color(0xff415a70),
          foregroundColor: primary ? navy : chalk,
          shape: const RoundedRectangleBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        ),
        onPressed: onTap,
        child: Text(
          text,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        ),
      );
}
