import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';

/// Extra-key button with Termux-style auto-repeat on long press and swipe-up
/// popup keys.
class TerminalExtraKeyButton extends StatefulWidget {
  const TerminalExtraKeyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.repeat = false,
    this.popupLabel,
    this.onPopupPressed,
    this.hapticFeedback = true,
    this.width = terminalKeyboardKeyWidth,
    this.height = terminalKeyboardKeyHeight,
  });

  final String label;
  final VoidCallback onPressed;
  final bool repeat;
  final String? popupLabel;
  final VoidCallback? onPopupPressed;
  final bool hapticFeedback;
  final double width;
  final double height;

  @override
  State<TerminalExtraKeyButton> createState() => _TerminalExtraKeyButtonState();
}

class _TerminalExtraKeyButtonState extends State<TerminalExtraKeyButton> {
  Timer? _repeatDelayTimer;
  Timer? _repeatTimer;
  int? _pointer;
  bool _pressed = false;
  bool _popupActive = false;
  bool _repeated = false;

  bool get _hasPopup =>
      widget.popupLabel != null && widget.onPopupPressed != null;

  void _handlePointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    if (widget.hapticFeedback) HapticFeedback.selectionClick();
    setState(() {
      _pressed = true;
      _popupActive = false;
      _repeated = false;
    });
    if (!widget.repeat) return;
    _repeatDelayTimer?.cancel();
    _repeatDelayTimer = Timer(terminalExtraKeyRepeatDelay, () {
      _repeated = true;
      widget.onPressed();
      _repeatTimer?.cancel();
      _repeatTimer = Timer.periodic(
        terminalExtraKeyRepeatInterval,
        (_) => widget.onPressed(),
      );
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer || !_hasPopup) return;
    final active = event.localPosition.dy < 0;
    if (active == _popupActive) return;
    _stopRepeat();
    setState(() => _popupActive = active);
    if (active && widget.hapticFeedback) HapticFeedback.selectionClick();
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final popupActive = _popupActive;
    final repeated = _repeated;
    _stopRepeat();
    setState(() {
      _pressed = false;
      _popupActive = false;
      _repeated = false;
    });
    if (popupActive) {
      widget.onPopupPressed?.call();
    } else if (!repeated) {
      widget.onPressed();
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _stopRepeat();
    setState(() {
      _pressed = false;
      _popupActive = false;
      _repeated = false;
    });
  }

  void _stopRepeat() {
    _repeatDelayTimer?.cancel();
    _repeatDelayTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = _pressed || _popupActive;
    final label = _popupActive && _hasPopup ? widget.popupLabel! : widget.label;
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onPressed,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: _handlePointerUp,
        onPointerCancel: _handlePointerCancel,
        child: Container(
          width: widget.width,
          height: widget.height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? Colors.blue : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: 12,
              color: active ? Colors.white : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
