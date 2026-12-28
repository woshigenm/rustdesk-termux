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
enum TerminalHardwareAction { zoomIn, zoomOut, paste }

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
  return null;
}
