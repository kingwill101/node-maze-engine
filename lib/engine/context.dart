import 'commands.dart';
import 'component_binding.dart';
import 'events.dart';
import 'event_binding.dart';
import 'resources.dart';
import 'resource_binding.dart';
import 'save_slots.dart';
import 'scene_archive.dart';
import 'scene_tree.dart';
import 'world.dart';

/// The world, resources, events, and deferred commands owned by one app.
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
    final archiveMigrations =
        this.resources.maybeGet<SceneArchiveMigrationRegistry>() ??
        SceneArchiveMigrationRegistry();
    if (!this.resources.contains<SceneArchiveMigrationRegistry>()) {
      this.resources.insert(archiveMigrations);
    }
    if (!this.resources.contains<SceneSaveSlotStore>()) {
      this.resources.insert(
        SceneSaveSlotStore(SceneArchive(archiveCodecs, archiveMigrations)),
      );
    }
    if (!this.resources.contains<SceneTree>()) {
      this.resources.insert(SceneTree());
    }
    final nativeBindings =
        this.resources.maybeGet<NativeComponentBindingRegistry>() ??
        NativeComponentBindingRegistry(null, this.world.componentRegistry);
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
    nativeBindings.attachComponentRegistry(this.world.componentRegistry);
  }

  final World world;
  final EventBus events;
  final Resources resources;
  late final Commands commands;
}
