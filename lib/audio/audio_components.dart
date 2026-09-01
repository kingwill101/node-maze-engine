import '../engine/app.dart';
import '../engine/component_binding.dart';
import '../engine/entity.dart';
import '../engine/plugin.dart';
import '../engine/resource_binding.dart';
import '../engine/system.dart';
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
      ..registerComponent(_audioSourceBinding())
      ..registerComponent(_audioListenerBinding())
      ..registerResource(_audioBusSettingsBinding())
      ..insertResource(AudioBusSettings());
  }
}

ReflectedNativeComponent<AudioSource3d> _audioSourceBinding() =>
    ReflectedNativeComponent<AudioSource3d>(
      name: 'audio_source',
      schema: const {
        'defaults': {
          'asset': '',
          'playback': 'stopped',
          'autoplay': false,
          'looping': false,
          'volume': 1.0,
          'pitch': 1.0,
          'positional': true,
          'bus': 'master',
          'min_distance': 1.0,
          'max_distance': 500.0,
          'rolloff': 'inverse',
          'rolloff_factor': 1.0,
          'doppler_factor': 1.0,
        },
        'fields': {
          'asset': {'type': 'string'},
          'playback': {'type': 'string'},
          'autoplay': {'type': 'boolean'},
          'looping': {'type': 'boolean'},
          'volume': {'type': 'number', 'min': 0.0},
          'pitch': {'type': 'number', 'min': 0.000001},
          'positional': {'type': 'boolean'},
          'bus': {'type': 'string'},
          'min_distance': {'type': 'number', 'min': 0.0},
          'max_distance': {'type': 'number', 'min': 0.0},
          'rolloff': {'type': 'string'},
          'rolloff_factor': {'type': 'number', 'min': 0.0},
          'doppler_factor': {'type': 'number', 'min': 0.0},
        },
        'allow_extra': false,
        'requires': {'local_transform': true},
      },
      encoder: (value) => {
        'asset': value.asset,
        'playback': value.playback.name,
        'autoplay': value.autoplay,
        'looping': value.looping,
        'volume': value.volume,
        'pitch': value.pitch,
        'positional': value.positional,
        'bus': value.bus,
        'min_distance': value.minDistance,
        'max_distance': value.maxDistance,
        'rolloff': value.rolloff.name,
        'rolloff_factor': value.rolloffFactor,
        'doppler_factor': value.dopplerFactor,
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'asset': '',
          'playback': 'stopped',
          'autoplay': false,
          'looping': false,
          'volume': 1.0,
          'pitch': 1.0,
          'positional': true,
          'bus': 'master',
          'min_distance': 1.0,
          'max_distance': 500.0,
          'rolloff': 'inverse',
          'rolloff_factor': 1.0,
          'doppler_factor': 1.0,
          ...?(raw as Map?),
        };
        return AudioSource3d(
          asset: data['asset']! as String,
          playback: AudioPlayback.values.byName(data['playback']! as String),
          autoplay: data['autoplay']! as bool,
          looping: data['looping']! as bool,
          volume: (data['volume']! as num).toDouble(),
          pitch: (data['pitch']! as num).toDouble(),
          positional: data['positional']! as bool,
          bus: data['bus']! as String,
          minDistance: (data['min_distance']! as num).toDouble(),
          maxDistance: (data['max_distance']! as num).toDouble(),
          rolloff: AudioRolloff3d.values.byName(data['rolloff']! as String),
          rolloffFactor: (data['rolloff_factor']! as num).toDouble(),
          dopplerFactor: (data['doppler_factor']! as num).toDouble(),
        );
      },
    );

ReflectedNativeComponent<AudioListener3d> _audioListenerBinding() =>
    ReflectedNativeComponent<AudioListener3d>(
      name: 'audio_listener',
      schema: const {
        'defaults': <String, Object?>{},
        'fields': <String, Object?>{},
        'allow_extra': false,
        'requires': {'local_transform': true},
      },
      encoder: (_) => const <String, Object?>{},
      decoder: (_) => const AudioListener3d(),
    );

ReflectedNativeResource<AudioBusSettings> _audioBusSettingsBinding() =>
    ReflectedNativeResource<AudioBusSettings>(
      name: 'audio_bus_settings',
      schema: const {
        'defaults': {'master_volume': 1.0, 'volumes': <String, Object?>{}},
        'fields': {
          'master_volume': {'type': 'number', 'min': 0.0},
          'volumes': {'type': 'table'},
        },
        'allow_extra': false,
      },
      encoder: (value) => {
        'master_volume': value.masterVolume,
        'volumes': Map<String, double>.from(value.volumes),
      },
      decoder: (raw) {
        final data = <Object?, Object?>{
          'master_volume': 1.0,
          'volumes': const <String, Object?>{},
          ...?(raw as Map?),
        };
        return AudioBusSettings(
          masterVolume: (data['master_volume']! as num).toDouble(),
          volumes: {
            for (final entry in (data['volumes']! as Map).entries)
              entry.key.toString(): (entry.value as num).toDouble(),
          },
        );
      },
    );
