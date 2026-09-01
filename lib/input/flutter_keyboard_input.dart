import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../engine/app.dart';
import '../engine/core_plugins.dart';

typedef FlutterKeyCodeMapper = String Function(KeyEvent event);

/// Converts Flutter physical-key names into stable engine button identifiers.
///
/// Examples include `KeyA`, `ArrowLeft`, `Space`, and `ShiftLeft`. Physical
/// keys are intentional: gameplay bindings remain spatially stable when the
/// user's keyboard layout changes.
String defaultFlutterKeyCode(KeyEvent event) {
  final usage = event.physicalKey.usbHidUsage & 0xffff;
  if (usage >= 0x04 && usage <= 0x1d) {
    return 'Key${String.fromCharCode(65 + usage - 0x04)}';
  }
  if (usage >= 0x1e && usage <= 0x26) return 'Digit${usage - 0x1d}';
  if (usage == 0x27) return 'Digit0';
  if (usage >= 0x3a && usage <= 0x45) return 'F${usage - 0x39}';
  final standard = switch (usage) {
    0x28 => 'Enter',
    0x29 => 'Escape',
    0x2a => 'Backspace',
    0x2b => 'Tab',
    0x2c => 'Space',
    0x4a => 'Home',
    0x4b => 'PageUp',
    0x4c => 'Delete',
    0x4d => 'End',
    0x4e => 'PageDown',
    0x4f => 'ArrowRight',
    0x50 => 'ArrowLeft',
    0x51 => 'ArrowDown',
    0x52 => 'ArrowUp',
    0xe0 => 'ControlLeft',
    0xe1 => 'ShiftLeft',
    0xe2 => 'AltLeft',
    0xe3 => 'MetaLeft',
    0xe4 => 'ControlRight',
    0xe5 => 'ShiftRight',
    0xe6 => 'AltRight',
    0xe7 => 'MetaRight',
    _ => null,
  };
  if (standard != null) return standard;
  final name = event.physicalKey.debugName;
  if (name != null && name.isNotEmpty) return name.replaceAll(' ', '');
  return 'PhysicalKey${event.physicalKey.usbHidUsage.toRadixString(16)}';
}

/// Focusable Flutter host that feeds keyboard state into Node's input ECS.
///
/// Install [InputPlugin] (included by `createNodeApp`) before mounting this
/// widget. Key transitions are visible to systems until the input plugin's
/// normal end-of-frame clearing boundary.
class FlutterKeyboardInput extends StatefulWidget {
  const FlutterKeyboardInput({
    required this.app,
    required this.child,
    this.focusNode,
    this.autofocus = true,
    this.consumeEvents = true,
    this.keyCode = defaultFlutterKeyCode,
    super.key,
  });

  final GameApp app;
  final Widget child;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool consumeEvents;
  final FlutterKeyCodeMapper keyCode;

  @override
  State<FlutterKeyboardInput> createState() => _FlutterKeyboardInputState();
}

class _FlutterKeyboardInputState extends State<FlutterKeyboardInput> {
  late FocusNode _focusNode;
  late bool _ownsFocusNode;
  late ButtonInput<String> _buttons;

  @override
  void initState() {
    super.initState();
    _adoptFocusNode(widget.focusNode);
    _buttons = _inputFor(widget.app);
  }

  @override
  void didUpdateWidget(FlutterKeyboardInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.app, widget.app)) {
      _buttons.releaseAll();
      _buttons = _inputFor(widget.app);
    }
    if (!identical(oldWidget.focusNode, widget.focusNode)) {
      _buttons.releaseAll();
      if (_ownsFocusNode) _focusNode.dispose();
      _adoptFocusNode(widget.focusNode);
    }
  }

  static ButtonInput<String> _inputFor(GameApp app) {
    final input = app.context.resources.maybeGet<ButtonInput<String>>();
    if (input == null) {
      throw StateError(
        'FlutterKeyboardInput requires InputPlugin. Use createNodeApp() or '
        'install InputPlugin before mounting the widget.',
      );
    }
    return input;
  }

  void _adoptFocusNode(FocusNode? provided) {
    _ownsFocusNode = provided == null;
    _focusNode = provided ?? FocusNode(debugLabel: 'Node keyboard input');
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final code = widget.keyCode(event);
    if (event is KeyUpEvent) {
      _buttons.release(code);
    } else if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _buttons.press(code);
    } else {
      return KeyEventResult.ignored;
    }
    return widget.consumeEvents
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  void _onFocusChange(bool focused) {
    if (!focused) _buttons.releaseAll();
  }

  @override
  void dispose() {
    _buttons.releaseAll();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focusNode,
    autofocus: widget.autofocus,
    onFocusChange: _onFocusChange,
    onKeyEvent: _onKeyEvent,
    child: widget.child,
  );
}
