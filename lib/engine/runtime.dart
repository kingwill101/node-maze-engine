import 'app.dart';
import 'commands.dart';
import 'component_binding.dart';
import 'events.dart';
import 'event_binding.dart';
import 'resources.dart';
import 'resource_binding.dart';
import 'schedule.dart';
import 'scene_archive.dart';
import 'world.dart';

abstract interface class EngineSystem {
  void update(EngineContext context, double deltaSeconds);
}

class EngineContext {
  EngineContext({World? world, EventBus? events, Resources? resources})
    : world = world ?? World(),
      events = events ?? EventBus(),
      resources = resources ?? Resources() {
    commands = Commands(this.world);
    final archiveCodecs =
        this.resources.maybeGet<SceneArchiveCodecRegistry>() ??
        SceneArchiveCodecRegistry();
    if (!this.resources.contains<SceneArchiveCodecRegistry>()) {
      this.resources.insert(archiveCodecs);
    }
    final nativeBindings =
        this.resources.maybeGet<NativeComponentBindingRegistry>() ??
        NativeComponentBindingRegistry();
    if (!this.resources.contains<NativeComponentBindingRegistry>()) {
      this.resources.insert(nativeBindings);
    }
    if (!this.resources.contains<NativeResourceBindingRegistry>()) {
      this.resources.insert(NativeResourceBindingRegistry());
    }
    if (!this.resources.contains<NativeEventBindingRegistry>()) {
      this.resources.insert(NativeEventBindingRegistry());
    }
    nativeBindings.attachArchiveRegistry(archiveCodecs);
  }

  final World world;
  final EventBus events;
  final Resources resources;
  late final Commands commands;
}

/// Advances gameplay at a deterministic rate while rendering at any rate.
class EngineRuntime {
  EngineRuntime({this.fixedDelta = 1 / 60, this.maxFrameDelta = 0.25}) {
    app =
        GameApp(
            fixedDelta: fixedDelta,
            maxFrameDelta: maxFrameDelta,
            context: context,
          )
          ..addSystem(
            ScheduleLabel.fixedUpdate,
            _SystemList(fixedSystems),
            label: 'runtime.fixed_systems',
          )
          ..addSystem(
            ScheduleLabel.update,
            _SystemList(frameSystems),
            label: 'runtime.frame_systems',
          );
  }

  final double fixedDelta;
  final double maxFrameDelta;
  final EngineContext context = EngineContext();
  final List<EngineSystem> fixedSystems = [];
  final List<EngineSystem> frameSystems = [];
  late final GameApp app;

  double get interpolationAlpha => app.interpolationAlpha;

  void advance(double frameDelta) => app.update(frameDelta);
}

class _SystemList implements EngineSystem {
  const _SystemList(this.systems);

  final List<EngineSystem> systems;

  @override
  void update(EngineContext context, double deltaSeconds) {
    for (final system in List<EngineSystem>.of(systems)) {
      system.update(context, deltaSeconds);
    }
  }
}
