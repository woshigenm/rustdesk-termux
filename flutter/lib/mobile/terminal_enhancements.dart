/// A hardware volume button acting as a terminal modifier, like Termux's
/// virtual volume keys.
enum TerminalVolumeModifier { ctrl, alt }

class TerminalVolumeKeyEvent {
  const TerminalVolumeKeyEvent(this.modifier, {required this.pressed});

  final TerminalVolumeModifier modifier;
  final bool pressed;
}

/// Parses the payload MainActivity sends for `terminal_volume_key`.
TerminalVolumeKeyEvent? parseTerminalVolumeKeyEvent(dynamic arguments) {
  if (arguments is! Map) return null;
  final key = arguments['key'];
  final action = arguments['action'];
  if (key is! String || action is! String) return null;
  final modifier = switch (key) {
    'volume_down' => TerminalVolumeModifier.ctrl,
    'volume_up' => TerminalVolumeModifier.alt,
    _ => null,
  };
  if (modifier == null) return null;
  return switch (action) {
    'down' || 'repeat' => TerminalVolumeKeyEvent(modifier, pressed: true),
    'up' => TerminalVolumeKeyEvent(modifier, pressed: false),
    _ => null,
  };
}

/// Routes volume-key events from the Android activity to the active terminal.
class TerminalVolumeKeyEvents {
  static void Function(TerminalVolumeKeyEvent event)? _handler;

  static void setHandler(
    void Function(TerminalVolumeKeyEvent event)? handler,
  ) {
    _handler = handler;
  }

  static void handle(dynamic arguments) {
    final event = parseTerminalVolumeKeyEvent(arguments);
    if (event != null) _handler?.call(event);
  }
}

/// Uses the same minimum gap as Termux's BellHandler: at most one bell per 150ms.
class TerminalBellThrottle {
  TerminalBellThrottle({
    this.minInterval = const Duration(milliseconds: 150),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Duration minInterval;
  final DateTime Function() _now;
  DateTime? _lastRing;

  bool shouldRing() {
    final current = _now();
    final lastRing = _lastRing;
    if (lastRing != null && current.difference(lastRing) < minInterval) {
      return false;
    }
    _lastRing = current;
    return true;
  }

  void reset() => _lastRing = null;
}

/// Fires from the terminal bell callback only when the user enabled it.
Future<void> playTerminalBell({
  required bool enabled,
  required Future<void> Function() vibrate,
}) async {
  if (!enabled) return;
  await vibrate();
}
