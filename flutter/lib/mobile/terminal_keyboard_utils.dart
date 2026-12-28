import 'package:flutter/services.dart';

/// Reviewed mobile terminal keyboard layout from PR #15532.
///
/// Keeping the key order outside the widget makes the intended layout explicit
/// and prevents behavior fixes from silently moving keys between rows.
const terminalKeyboardRow1Keys = ['Esc', '/', '-', 'Home', '↑', 'End', 'PgUp'];
const terminalKeyboardRow2Keys = ['Tab', 'Ctrl', 'Alt', '←', '↓', '→', 'PgDn'];
const terminalKeyboardRow3Keys = ['Ctrl', 'Alt', '-', 'PgUp', 'PgDn'];
const terminalKeyboardRow4Keys = ['A-', 'A+', 'Copy', 'Paste'];

const terminalKeyboardKeyWidth = 48.0;
const terminalKeyboardKeyHeight = 36.0;
const terminalKeyboardKeySpacing = 2.0;

/// Empty 48dp slots keep expanded Row3 aligned with the two rows above it.
const terminalKeyboardRow3TrailingPlaceholderCount = 2;

/// Navigation keys repeat while held, matching Termux's extra-keys behavior.
const terminalExtraKeyRepeatDelay = Duration(milliseconds: 400);
const terminalExtraKeyRepeatInterval = Duration(milliseconds: 80);
const terminalRepetitiveKeys = <String>{
  '↑',
  '↓',
  '←',
  '→',
  'PgUp',
  'PgDn',
  'Bksp',
  'Del',
};

bool isTerminalRepetitiveKey(String label) =>
    terminalRepetitiveKeys.contains(label);

const double defaultTerminalFontSize = 13.0;
const double terminalMinFontSize = 6.0;
const double terminalMaxFontSize = 48.0;
// Termux changes the terminal font size by 2 on zoom in/out.
const double terminalFontSizeStep = 2.0;

double clampTerminalFontSize(double size) =>
    size.clamp(terminalMinFontSize, terminalMaxFontSize).toDouble();

double? parseTerminalFontSize(String value) {
  final parsed = double.tryParse(value);
  if (parsed == null || !parsed.isFinite) return null;
  return clampTerminalFontSize(parsed);
}

/// Hardware keyboard actions copied from Termux's Ctrl+Alt shortcuts.
enum TerminalHardwareAction { zoomIn, zoomOut, paste, toggleKeyboard }

TerminalHardwareAction? terminalHardwareShortcut(
  LogicalKeyboardKey key, {
  required bool ctrl,
  required bool alt,
  required bool meta,
}) {
  if (!ctrl || !alt || meta) return null;
  if (key == LogicalKeyboardKey.equal ||
      key == LogicalKeyboardKey.add ||
      key == LogicalKeyboardKey.numpadAdd) {
    return TerminalHardwareAction.zoomIn;
  }
  if (key == LogicalKeyboardKey.minus ||
      key == LogicalKeyboardKey.numpadSubtract) {
    return TerminalHardwareAction.zoomOut;
  }
  if (key == LogicalKeyboardKey.keyV) {
    return TerminalHardwareAction.paste;
  }
  if (key == LogicalKeyboardKey.keyK) {
    return TerminalHardwareAction.toggleKeyboard;
  }
  return null;
}

/// Maps a Termux virtual-Fn key to the canonical extra-key token or character.
///
/// Mirrors the Fn branch of Termux's `TermuxTerminalViewClient.onCodePoint`.
/// Returns null when the key is not part of the Termux Fn layer.
String? mapTerminalFnKey(String key) {
  final normalized = key.trim().toLowerCase();
  if (normalized.length != 1) return null;
  return switch (normalized) {
    'w' => '↑',
    'a' => '←',
    's' => '↓',
    'd' => '→',
    'p' => 'PgUp',
    'n' => 'PgDn',
    't' => 'Tab',
    'i' => 'Ins',
    'e' => 'Esc',
    'h' => '~',
    'u' => '_',
    'l' => '|',
    'b' => '\x1Bb',
    'f' => '\x1Bf',
    'x' => '\x1Bx',
    'q' || 'k' => 'DRAWER',
    '.' => String.fromCharCode(28),
    '1' => 'F1',
    '2' => 'F2',
    '3' => 'F3',
    '4' => 'F4',
    '5' => 'F5',
    '6' => 'F6',
    '7' => 'F7',
    '8' => 'F8',
    '9' => 'F9',
    '0' => 'F10',
    _ => null,
  };
}

/// Whether the Keyboard extra key should show or hide the soft keyboard.
enum TerminalSoftKeyboardAction { show, hide }

TerminalSoftKeyboardAction terminalSoftKeyboardAction({
  required bool visible,
}) =>
    visible ? TerminalSoftKeyboardAction.hide : TerminalSoftKeyboardAction.show;

/// Tracks Termux's `toggleAutoScrollDisabled()` scroll lock.
///
/// While locked the stored pixel offset is kept across terminal output and
/// xterm's automatic jump-to-bottom calls. Scrolling manually updates the
/// stored offset so the user's chosen position is preserved.
class TerminalAutoScrollLock {
  bool _locked = false;
  double? _offset;

  bool get locked => _locked;
  double? get savedOffset => _offset;

  /// Toggles the lock and returns its new state.
  bool toggle(double? currentOffset) {
    if (_locked) {
      _locked = false;
      _offset = null;
      return false;
    }
    _locked = true;
    _offset = currentOffset ?? 0;
    return true;
  }

  void updateOffset(double offset) {
    if (_locked) _offset = offset;
  }

  double? offsetToRestore(double maxScrollExtent) {
    final offset = _offset;
    if (!_locked || offset == null) return null;
    return offset.clamp(0.0, maxScrollExtent).toDouble();
  }
}
