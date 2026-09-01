import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../engine/app.dart';
import '../engine/entity.dart';
import '../scene/camera_plugin.dart';
import '../scene/render_components.dart';

/// Feeds Flutter pointer gestures into an ECS [SceneCameraController3d].
///
/// Primary drag looks, secondary or middle drag pans, wheel scrolling dollies,
/// and trackpad pan/zoom gestures pan and dolly. When [controllerEntity] is not
/// supplied, the first active ECS camera with a controller is targeted.
class FlutterCameraInput extends StatefulWidget {
  const FlutterCameraInput({
    required this.app,
    required this.child,
    this.controllerEntity,
    this.lookSensitivity = .005,
    this.panSensitivity = .0015,
    this.dollySensitivity = .0015,
    this.invertLookX = false,
    this.invertLookY = false,
    this.behavior = HitTestBehavior.opaque,
    super.key,
  });

  final GameApp app;
  final Widget child;
  final Entity? controllerEntity;
  final double lookSensitivity;
  final double panSensitivity;
  final double dollySensitivity;
  final bool invertLookX;
  final bool invertLookY;
  final HitTestBehavior behavior;

  @override
  State<FlutterCameraInput> createState() => _FlutterCameraInputState();
}

class _FlutterCameraInputState extends State<FlutterCameraInput> {
  double _panZoomScale = 1;

  SceneCameraController3d? get _controller {
    final explicit = widget.controllerEntity;
    if (explicit != null) {
      if (!widget.app.context.world.isAlive(explicit)) return null;
      return widget.app.context.world.maybeGet<SceneCameraController3d>(
        explicit,
      );
    }
    for (final (entity, camera)
        in widget.app.context.world.query<SceneCamera3d>()) {
      if (!camera.active) continue;
      final controller = widget.app.context.world
          .maybeGet<SceneCameraController3d>(entity);
      if (controller != null) return controller;
    }
    return null;
  }

  void _move(PointerMoveEvent event) {
    final controller = _controller;
    if (controller == null) return;
    final pan =
        event.buttons & (kSecondaryMouseButton | kMiddleMouseButton) != 0;
    if (pan) {
      controller.panIntent
        ..x -= event.delta.dx * widget.panSensitivity
        ..y += event.delta.dy * widget.panSensitivity;
      return;
    }
    if (event.buttons & kPrimaryMouseButton == 0) return;
    controller.lookIntent
      ..x +=
          event.delta.dx *
          widget.lookSensitivity *
          (widget.invertLookX ? -1 : 1)
      ..y +=
          event.delta.dy *
          widget.lookSensitivity *
          (widget.invertLookY ? -1 : 1);
  }

  void _signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final controller = _controller;
    if (controller == null) return;
    controller.dollyIntent -= event.scrollDelta.dy * widget.dollySensitivity;
  }

  void _panZoomStart(PointerPanZoomStartEvent event) {
    _panZoomScale = 1;
  }

  void _panZoomUpdate(PointerPanZoomUpdateEvent event) {
    final controller = _controller;
    if (controller == null) return;
    controller.panIntent
      ..x -= event.panDelta.dx * widget.panSensitivity
      ..y += event.panDelta.dy * widget.panSensitivity;
    if (event.scale > 0 && _panZoomScale > 0) {
      controller.dollyIntent += math.log(event.scale / _panZoomScale);
    }
    _panZoomScale = event.scale;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: widget.behavior,
    onPointerMove: _move,
    onPointerSignal: _signal,
    onPointerPanZoomStart: _panZoomStart,
    onPointerPanZoomUpdate: _panZoomUpdate,
    child: widget.child,
  );
}
