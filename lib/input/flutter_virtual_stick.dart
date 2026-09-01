import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/app.dart';
import '../engine/core_plugins.dart';

/// Touch/pointer joystick that feeds two named [AxisInput] controls.
///
/// Values are circularly clamped, dead-zone corrected, and released when the
/// active pointer ends, focus ownership changes, the app changes, or the
/// widget unmounts. Bind [horizontalAxis] and [verticalAxis] to gameplay
/// actions with [ActionInput.bindAxis].
class FlutterVirtualStick extends StatefulWidget {
  const FlutterVirtualStick({
    required this.app,
    required this.horizontalAxis,
    required this.verticalAxis,
    this.size = 120,
    this.deadZone = .12,
    this.invertVertical = false,
    this.baseColor = const Color(0x66152b4d),
    this.knobColor = const Color(0xdd7cf6dc),
    this.borderColor = const Color(0xaa70d7ff),
    this.semanticLabel = 'Movement stick',
    super.key,
  }) : assert(size > 0),
       assert(deadZone >= 0 && deadZone < 1);

  final GameApp app;
  final String horizontalAxis;
  final String verticalAxis;
  final double size;
  final double deadZone;
  final bool invertVertical;
  final Color baseColor;
  final Color knobColor;
  final Color borderColor;
  final String semanticLabel;

  @override
  State<FlutterVirtualStick> createState() => _FlutterVirtualStickState();
}

class _FlutterVirtualStickState extends State<FlutterVirtualStick> {
  late AxisInput<String> _axes;
  int? _pointer;
  Offset _value = Offset.zero;

  @override
  void initState() {
    super.initState();
    _axes = _axesFor(widget.app);
  }

  @override
  void didUpdateWidget(FlutterVirtualStick oldWidget) {
    super.didUpdateWidget(oldWidget);
    final appChanged = !identical(oldWidget.app, widget.app);
    final axesChanged =
        oldWidget.horizontalAxis != widget.horizontalAxis ||
        oldWidget.verticalAxis != widget.verticalAxis;
    if (appChanged || axesChanged) {
      _releaseAxes(_axes, oldWidget.horizontalAxis, oldWidget.verticalAxis);
      if (appChanged) _axes = _axesFor(widget.app);
      _pointer = null;
      _value = Offset.zero;
    }
  }

  static AxisInput<String> _axesFor(GameApp app) {
    final axes = app.context.resources.maybeGet<AxisInput<String>>();
    if (axes == null) {
      throw StateError(
        'FlutterVirtualStick requires InputPlugin. Use createNodeApp() or '
        'install InputPlugin before mounting the widget.',
      );
    }
    return axes;
  }

  void _update(PointerEvent event) {
    if (_pointer != event.pointer) return;
    final radius = widget.size / 2;
    var normalized = (event.localPosition - Offset(radius, radius)) / radius;
    final magnitude = normalized.distance;
    if (magnitude <= widget.deadZone) {
      normalized = Offset.zero;
    } else {
      final direction = normalized / magnitude;
      final corrected =
          ((math.min(magnitude, 1) - widget.deadZone) / (1 - widget.deadZone))
              .clamp(0.0, 1.0);
      normalized = direction * corrected;
    }
    _value = normalized;
    _axes
      ..set(widget.horizontalAxis, normalized.dx)
      ..set(
        widget.verticalAxis,
        widget.invertVertical ? -normalized.dy : normalized.dy,
      );
    if (mounted) setState(() {});
  }

  void _start(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _update(event);
  }

  void _stop(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _value = Offset.zero;
    _releaseAxes(_axes, widget.horizontalAxis, widget.verticalAxis);
    if (mounted) setState(() {});
  }

  static void _releaseAxes(
    AxisInput<String> axes,
    String horizontal,
    String vertical,
  ) {
    axes
      ..remove(horizontal)
      ..remove(vertical);
  }

  @override
  void dispose() {
    _releaseAxes(_axes, widget.horizontalAxis, widget.verticalAxis);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticLabel,
    child: SizedBox.square(
      dimension: widget.size,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _start,
        onPointerMove: _update,
        onPointerUp: _stop,
        onPointerCancel: _stop,
        child: CustomPaint(
          painter: _VirtualStickPainter(
            value: _value,
            baseColor: widget.baseColor,
            knobColor: widget.knobColor,
            borderColor: widget.borderColor,
          ),
        ),
      ),
    ),
  );
}

class _VirtualStickPainter extends CustomPainter {
  const _VirtualStickPainter({
    required this.value,
    required this.baseColor,
    required this.knobColor,
    required this.borderColor,
  });

  final Offset value;
  final Color baseColor;
  final Color knobColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas
      ..drawCircle(center, radius - 1, Paint()..color = baseColor)
      ..drawCircle(
        center,
        radius - 1,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    final knobRadius = radius * .32;
    final travel = radius - knobRadius - 4;
    canvas.drawCircle(
      center + Offset(value.dx * travel, value.dy * travel),
      knobRadius,
      Paint()..color = knobColor,
    );
  }

  @override
  bool shouldRepaint(_VirtualStickPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.baseColor != baseColor ||
      oldDelegate.knobColor != knobColor ||
      oldDelegate.borderColor != borderColor;
}
