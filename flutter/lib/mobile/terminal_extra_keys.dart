import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';

/// Termux `CONTROL_CHARS_ALIASES` plus canonical names used by the mobile
/// terminal keyboard.
const terminalExtraKeyAliases = <String, String>{
  'ESCAPE': 'Esc',
  'CONTROL': 'Ctrl',
  'SHFT': 'Shift',
  'RETURN': 'Enter',
  'FUNCTION': 'Fn',
  'LT': '←',
  'RT': '→',
  'DN': '↓',
  'PAGEUP': 'PgUp',
  'PAGE_UP': 'PgUp',
  'PAGE-UP': 'PgUp',
  'PAGEDOWN': 'PgDn',
  'PAGE_DOWN': 'PgDn',
  'PAGE-DOWN': 'PgDn',
  'DELETE': 'Del',
  'BACKSPACE': 'Bksp',
  'BACKSLASH': r'\',
  'QUOTE': '"',
  'APOSTROPHE': "'",
  'ESC': 'Esc',
  'TAB': 'Tab',
  'CTRL': 'Ctrl',
  'ALT': 'Alt',
  'SHIFT': 'Shift',
  'FN': 'Fn',
  'UP': '↑',
  'DOWN': '↓',
  'LEFT': '←',
  'RIGHT': '→',
  'HOME': 'Home',
  'END': 'End',
  'PGUP': 'PgUp',
  'PGDN': 'PgDn',
  'BKSP': 'Bksp',
  'DEL': 'Del',
  'INS': 'Ins',
  'ENTER': 'Enter',
  'SPACE': 'Space',
  'PASTE': 'Paste',
  'COPY': 'Copy',
  'KEYBOARD': 'Keyboard',
  'SCROLL': 'Scroll',
  'ZOOM_IN': 'A+',
  'ZOOM_OUT': 'A-',
};

const terminalExtraKeyDisplayNames = <String, String>{
  'Esc': 'Esc',
  'Tab': 'Tab',
  'Ctrl': 'Ctrl',
  'Alt': 'Alt',
  'Shift': 'Shift',
  'Fn': 'Fn',
  '↑': '↑',
  '↓': '↓',
  '←': '←',
  '→': '→',
  'Home': 'Home',
  'End': 'End',
  'PgUp': 'PgUp',
  'PgDn': 'PgDn',
  'Bksp': 'Bksp',
  'Del': 'Del',
  'Ins': 'Ins',
  'Enter': 'Enter',
  'Space': 'Space',
  'Paste': 'Paste',
  'Copy': 'Copy',
  'Keyboard': 'Keyboard',
  'Scroll': 'Scroll',
  r'\': r'\',
};

class TerminalExtraKeySpec {
  const TerminalExtraKeySpec({
    required this.key,
    required this.display,
    this.macro = false,
    this.hasCustomDisplay = false,
    this.popup,
  });

  /// Canonical key name or space-joined macro tokens.
  final String key;
  final String display;
  final bool macro;
  final bool hasCustomDisplay;
  final TerminalExtraKeySpec? popup;

  List<String> get tokens => macro ? key.split(' ') : <String>[key];

  bool get isSpecial =>
      !macro &&
      (key == 'Ctrl' || key == 'Alt' || key == 'Shift' || key == 'Fn');

  bool get isRepetitive => !macro && isTerminalRepetitiveKey(key);
}

/// Port of Termux's ExtraKeysInfo JSON matrix format:
/// `[["ESC", "/", {"key": "-", "popup": "|"}, "HOME", "UP"], ...]`.
/// Entries may be strings or objects with `key` or `macro`, optional
/// `display`, and optional nested `popup`.
class TerminalExtraKeysConfig {
  static List<List<TerminalExtraKeySpec>> parse(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! List) {
      throw const FormatException('extra-keys must be a JSON array of rows');
    }
    final rows = <List<TerminalExtraKeySpec>>[];
    for (final row in decoded) {
      if (row is! List) {
        throw const FormatException('each extra-keys row must be an array');
      }
      rows.add([for (final entry in row) _parseEntry(entry)]);
    }
    return rows;
  }

  static TerminalExtraKeySpec _parseEntry(dynamic entry) {
    final Map<String, dynamic> config;
    if (entry is String) {
      config = {'key': entry};
    } else if (entry is Map) {
      config = {
        for (final e in entry.entries) e.key.toString(): e.value,
      };
    } else {
      throw const FormatException(
        'extra key must be a string or object',
      );
    }
    final keyValue = config['key'];
    final macroValue = config['macro'];
    if (keyValue != null && macroValue != null) {
      throw const FormatException('extra key cannot set both key and macro');
    }
    final bool macro;
    final List<String> tokens;
    if (keyValue is String) {
      macro = false;
      tokens = [_normalizeToken(keyValue)];
    } else if (macroValue is String) {
      macro = true;
      tokens = macroValue
          .split(' ')
          .where((token) => token.isNotEmpty)
          .map(_normalizeToken)
          .toList(growable: false);
      if (tokens.isEmpty) {
        throw const FormatException('extra key macro is empty');
      }
    } else {
      throw const FormatException('extra key must specify key or macro');
    }

    final displayValue = config['display'];
    final hasCustomDisplay = displayValue is String && displayValue.isNotEmpty;
    final display = hasCustomDisplay
        ? displayValue
        : tokens
            .map((token) => terminalExtraKeyDisplayNames[token] ?? token)
            .join(' ');

    TerminalExtraKeySpec? popup;
    final popupValue = config['popup'];
    if (popupValue != null) {
      popup = _parseEntry(popupValue);
    }
    return TerminalExtraKeySpec(
      key: tokens.join(' '),
      display: display,
      macro: macro,
      hasCustomDisplay: hasCustomDisplay,
      popup: popup,
    );
  }

  static String _normalizeToken(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return trimmed;
    return terminalExtraKeyAliases[trimmed] ?? trimmed;
  }
}

const termuxDefaultExtraKeysJson = '''
[
  [
    {"key": "ESC", "display": "ESC"},
    "/",
    {"key": "-", "display": "-", "popup": "|"},
    {"key": "HOME", "display": "HOME"},
    "UP",
    {"key": "END", "display": "END"},
    {"key": "PGUP", "display": "PGUP"}
  ],
  [
    {"key": "TAB", "display": "TAB"},
    {"key": "CTRL", "display": "CTRL"},
    {"key": "ALT", "display": "ALT"},
    "LEFT",
    "DOWN",
    "RIGHT",
    {"key": "PGDN", "display": "PGDN"}
  ]
]
''';

List<List<TerminalExtraKeySpec>> defaultTerminalExtraKeyRows() =>
    TerminalExtraKeysConfig.parse(termuxDefaultExtraKeysJson);

@visibleForTesting
List<List<TerminalExtraKeySpec>> parseTerminalExtraKeysConfig(String source) =>
    TerminalExtraKeysConfig.parse(source);

/// Raw bytes/escape sequences sent for named extra keys.
String terminalKeyData(String key) {
  return switch (key) {
    'Esc' => '\x1B',
    'Tab' => '\t',
    'Ctrl+C' => '\x03',
    '↑' => '\x1B[A',
    '↓' => '\x1B[B',
    '→' => '\x1B[C',
    '←' => '\x1B[D',
    'Home' => '\x1B[H',
    'End' => '\x1B[F',
    'PgUp' => '\x1B[5~',
    'PgDn' => '\x1B[6~',
    'Bksp' => '\x7F',
    'Del' => '\x1B[3~',
    'Ins' => '\x1B[2~',
    'Enter' => '\r',
    'Space' => ' ',
    'F1' => '\x1BOP',
    'F2' => '\x1BOQ',
    'F3' => '\x1BOR',
    'F4' => '\x1BOS',
    'F5' => '\x1B[15~',
    'F6' => '\x1B[17~',
    'F7' => '\x1B[18~',
    'F8' => '\x1B[19~',
    'F9' => '\x1B[20~',
    'F10' => '\x1B[21~',
    'F11' => '\x1B[23~',
    'F12' => '\x1B[24~',
    _ => key,
  };
}

String shiftTerminalKeyData(String data) =>
    data.length == 1 ? data.toUpperCase() : data;
