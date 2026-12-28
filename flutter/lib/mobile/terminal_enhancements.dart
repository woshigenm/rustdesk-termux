import 'package:flutter/services.dart';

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

  /// Clears [handler] only if it is still the registered handler. This lets
  /// hidden multi-session terminal pages deactivate without clobbering the
  /// newly selected page's handler.
  static void clearHandler(
    void Function(TerminalVolumeKeyEvent event)? handler,
  ) {
    if (_handler == handler) _handler = null;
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

/// Termux's `bell-character` behaviour modes.
enum TerminalBellMode { vibrate, beep, ignore }

/// Parses Termux-style bell modes while keeping the legacy Y/N option values.
TerminalBellMode parseTerminalBellMode(String? value) {
  final normalized = value?.trim().toLowerCase() ?? '';
  return switch (normalized) {
    'beep' => TerminalBellMode.beep,
    'ignore' ||
    'none' ||
    'off' ||
    'n' ||
    'no' ||
    'false' ||
    '0' =>
      TerminalBellMode.ignore,
    _ => TerminalBellMode.vibrate,
  };
}

/// Fires from the terminal bell callback only when the user enabled it.
///
/// [enabled] preserves the legacy boolean call path; [mode] selects the newer
/// vibrate/beep/ignore behaviour. Beep failures fall back to vibration.
Future<void> playTerminalBell({
  bool? enabled,
  TerminalBellMode? mode,
  required Future<void> Function() vibrate,
  Future<void> Function()? beep,
}) async {
  final effectiveMode = enabled == false
      ? TerminalBellMode.ignore
      : (mode ?? TerminalBellMode.vibrate);
  switch (effectiveMode) {
    case TerminalBellMode.ignore:
      return;
    case TerminalBellMode.vibrate:
      await vibrate();
      return;
    case TerminalBellMode.beep:
      try {
        if (beep != null) {
          await beep();
        } else {
          await SystemSound.play(SystemSoundType.alert);
        }
      } catch (_) {
        await vibrate();
      }
      return;
  }
}
