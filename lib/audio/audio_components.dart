import '../engine/app.dart';
import '../engine/entity.dart';
import '../engine/plugin.dart';
import '../engine/runtime.dart';
import '../scene/render_plugin.dart';

enum AudioPlayback { stopped, playing, paused }

enum AudioRolloff3d { none, inverse, linear, exponential }

/// Backend-neutral spatial or flat audio emitter.
class AudioSource3d {
  AudioSource3d({
    required this.asset,
    this.playback = AudioPlayback.stopped,
    this.autoplay = false,
    this.looping = false,
    this.volume = 1,
    this.pitch = 1,
    this.positional = true,
    this.bus = 'master',
    this.minDistance = 1,
    this.maxDistance = 500,
    this.rolloff = AudioRolloff3d.inverse,
    this.rolloffFactor = 1,
    this.dopplerFactor = 1,
  });

  String asset;
  AudioPlayback playback;
  bool autoplay;
  bool looping;
  double volume;
  double pitch;
  bool positional;
  String bus;
  double minDistance;
  double maxDistance;
  AudioRolloff3d rolloff;
  double rolloffFactor;
  double dopplerFactor;
}

/// Marks the entity whose world pose supplies the spatial listener.
class AudioListener3d {
  const AudioListener3d();
}

class AudioBusSettings {
  AudioBusSettings({Map<String, double>? volumes, this.masterVolume = 1})
    : volumes = volumes ?? <String, double>{};

  double masterVolume;
  final Map<String, double> volumes;
}

void playAudio(EngineContext context, Entity entity) =>
    context.world.get<AudioSource3d>(entity).playback = AudioPlayback.playing;

void pauseAudio(EngineContext context, Entity entity) =>
    context.world.get<AudioSource3d>(entity).playback = AudioPlayback.paused;

void stopAudio(EngineContext context, Entity entity) =>
    context.world.get<AudioSource3d>(entity).playback = AudioPlayback.stopped;

/// Installs audio extraction; a renderer/backend realizes the descriptions.
class AudioPlugin implements GamePlugin {
  const AudioPlugin();

  @override
  String get name => 'node.audio';

  @override
  void build(GameApp app) {
    app
      ..addPlugin(const SceneRenderPlugin())
      ..insertResource(AudioBusSettings());
  }
}
