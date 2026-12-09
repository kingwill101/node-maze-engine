import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';

import '../engine/app.dart';
import 'flutter_scene_adapter.dart';
import 'render_components.dart';
import 'render_plugin.dart';

/// Flutter Scene host for a [GameApp] using [SceneRenderPlugin].
///
/// It advances the ECS, reads its extracted render sub-app, configures
/// scene-wide renderer state, realizes every entity, and rebuilds each tick.
/// The active extracted [SceneCamera3d] is used automatically. Games may still
/// override it with a fixed camera, camera builder, or multi-view builder.
class NodeSceneView extends StatefulWidget {
  const NodeSceneView({
    required this.app,
    this.scene,
    this.adapter,
    this.environment,
    this.renderSubAppName = SceneRenderPlugin.defaultSubAppName,
    this.camera,
    this.cameraBuilder,
    this.viewsBuilder,
    this.advanceApp = true,
    this.autoTick = true,
    this.pixelRatio,
    this.onTick,
    this.onExitRequested,
    this.loading,
    this.loadingBuilder,
    this.revealMinDuration = Duration.zero,
    this.warmUp = false,
    this.debugWidgetInput = false,
    this.children = const [],
    super.key,
  }) : assert(
         (camera != null ? 1 : 0) +
                 (cameraBuilder != null ? 1 : 0) +
                 (viewsBuilder != null ? 1 : 0) <=
             1,
         'Provide at most one of camera, cameraBuilder, or viewsBuilder.',
       );

  final GameApp app;
  final Scene? scene;
  final FlutterSceneAdapter? adapter;

  /// Optional host override when the environment is not an ECS component.
  final SceneEnvironment3d? environment;
  final String renderSubAppName;
  final Camera? camera;
  final SceneCameraBuilder? cameraBuilder;
  final SceneViewsBuilder? viewsBuilder;
  final bool advanceApp;
  final bool autoTick;
  final double? pixelRatio;
  final SceneTickCallback? onTick;
  final ValueChanged<AppExit>? onExitRequested;
  final ResourceGroup? loading;
  final SceneLoadingBuilder? loadingBuilder;
  final Duration revealMinDuration;
  final bool warmUp;
  final bool debugWidgetInput;

  /// Additional declarative Flutter Scene nodes mounted after ECS entities.
  final List<Widget> children;

  @override
  State<NodeSceneView> createState() => _NodeSceneViewState();
}

class _NodeSceneViewState extends State<NodeSceneView> {
  late Scene _scene;
  late FlutterSceneAdapter _adapter;
  bool _exitDelivered = false;

  @override
  void initState() {
    super.initState();
    _requireRenderSubApp(widget);
    _scene = widget.scene ?? Scene();
    _adapter = widget.adapter ?? FlutterSceneAdapter();
  }

  @override
  void didUpdateWidget(NodeSceneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.app, widget.app) ||
        oldWidget.renderSubAppName != widget.renderSubAppName) {
      _requireRenderSubApp(widget);
      if (!identical(oldWidget.app, widget.app)) _exitDelivered = false;
    }
    if (!identical(oldWidget.scene, widget.scene)) {
      _scene = widget.scene ?? Scene();
    }
    if (!identical(oldWidget.adapter, widget.adapter)) {
      _adapter = widget.adapter ?? FlutterSceneAdapter();
    }
  }

  static void _requireRenderSubApp(NodeSceneView widget) {
    if (!widget.app.subApps.containsKey(widget.renderSubAppName)) {
      throw StateError(
        'NodeSceneView requires SceneRenderPlugin sub-app '
        '"${widget.renderSubAppName}". Use createNodeApp(), install '
        'SceneRenderPlugin, or pass the configured sub-app name.',
      );
    }
  }

  void _onTick(Duration elapsed, double deltaSeconds) {
    // A queued frame can arrive after the owner disposes or replaces its app,
    // before Flutter has rebuilt and unmounted this scene view.
    if (!mounted || widget.app.isDisposed) return;
    final lifecycle = widget.app.lifecycle;
    if (!lifecycle.exitRequested) {
      _exitDelivered = false;
      if (widget.advanceApp) widget.app.update(deltaSeconds);
    }
    if (!mounted || widget.app.isDisposed) return;
    final exit = lifecycle.exit;
    if (exit != null && !_exitDelivered) {
      _exitDelivered = true;
      widget.onExitRequested?.call(exit);
    }
    if (!mounted || widget.app.isDisposed) return;
    widget.onTick?.call(elapsed, deltaSeconds);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.app.isDisposed) return const SizedBox.shrink();
    final extracted = SceneRenderPlugin.sceneOf(
      widget.app,
      subAppName: widget.renderSubAppName,
    );
    _adapter.configureScene(_scene, extracted);
    if (widget.environment case final environment?) {
      _adapter.configureEnvironment(_scene, environment);
    }
    final useExtractedCamera =
        widget.camera == null &&
        widget.cameraBuilder == null &&
        widget.viewsBuilder == null;
    return SceneView(
      _scene,
      camera:
          widget.camera ??
          (useExtractedCamera ? _adapter.camera(extracted) : null),
      cameraBuilder: widget.cameraBuilder,
      viewsBuilder: widget.viewsBuilder,
      autoTick: widget.autoTick,
      pixelRatio: widget.pixelRatio,
      onTick: _onTick,
      loading: widget.loading,
      loadingBuilder: widget.loadingBuilder,
      revealMinDuration: widget.revealMinDuration,
      warmUp: widget.warmUp,
      debugWidgetInput: widget.debugWidgetInput,
      children: [
        for (final entity in extracted.entities) ..._adapter.entity(entity),
        ...widget.children,
      ],
    );
  }
}
