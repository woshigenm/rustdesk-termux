import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/terminal_enhancements.dart';
import 'package:flutter_hbb/mobile/terminal_extra_keys.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('virtual Fn mapping', () {
    test('maps Termux Fn letters and digits', () {
      expect(mapTerminalFnKey('w'), '↑');
      expect(mapTerminalFnKey('A'), '←');
      expect(mapTerminalFnKey('s'), '↓');
      expect(mapTerminalFnKey('D'), '→');
      expect(mapTerminalFnKey('p'), 'PgUp');
      expect(mapTerminalFnKey('n'), 'PgDn');
      expect(mapTerminalFnKey('t'), 'Tab');
      expect(mapTerminalFnKey('i'), 'Ins');
      expect(mapTerminalFnKey('e'), 'Esc');
      expect(mapTerminalFnKey('h'), '~');
      expect(mapTerminalFnKey('u'), '_');
      expect(mapTerminalFnKey('l'), '|');
      expect(mapTerminalFnKey('.'), String.fromCharCode(28));
      for (var i = 1; i <= 9; i++) {
        expect(mapTerminalFnKey('$i'), 'F$i');
      }
      expect(mapTerminalFnKey('0'), 'F10');
    });

    test('returns null for unmapped or multi-character keys', () {
      expect(mapTerminalFnKey('c'), isNull);
      expect(mapTerminalFnKey('↑'), isNull);
      expect(mapTerminalFnKey('F1'), isNull);
      expect(mapTerminalFnKey(''), isNull);
    });

    test('maps function keys to xterm-compatible escape sequences', () {
      expect(terminalKeyData('F1'), '\x1BOP');
      expect(terminalKeyData('F5'), '\x1B[15~');
      expect(terminalKeyData('F10'), '\x1B[21~');
      expect(terminalKeyData('F12'), '\x1B[24~');
    });
  });

  group('Keyboard extra key helper', () {
    test('toggles between show and hide based on IME visibility', () {
      expect(
        terminalSoftKeyboardAction(visible: true),
        TerminalSoftKeyboardAction.hide,
      );
      expect(
        terminalSoftKeyboardAction(visible: false),
        TerminalSoftKeyboardAction.show,
      );
    });
  });

  group('Scroll extra key helper', () {
    test('locks current offset and restores it within scroll bounds', () {
      final lock = TerminalAutoScrollLock();
      expect(lock.locked, isFalse);
      expect(lock.toggle(120), isTrue);
      expect(lock.locked, isTrue);
      expect(lock.savedOffset, 120);
      expect(lock.offsetToRestore(500), 120);
      expect(lock.offsetToRestore(80), 80);

      lock.updateOffset(200);
      expect(lock.offsetToRestore(500), 200);

      expect(lock.toggle(200), isFalse);
      expect(lock.locked, isFalse);
      expect(lock.offsetToRestore(500), isNull);
    });
  });

  group('terminal bell modes', () {
    test('parses Termux modes and legacy Y/N values', () {
      expect(parseTerminalBellMode('vibrate'), TerminalBellMode.vibrate);
      expect(parseTerminalBellMode('beep'), TerminalBellMode.beep);
      expect(parseTerminalBellMode('ignore'), TerminalBellMode.ignore);
      expect(parseTerminalBellMode('Y'), TerminalBellMode.vibrate);
      expect(parseTerminalBellMode('N'), TerminalBellMode.ignore);
      expect(parseTerminalBellMode(' BEEP '), TerminalBellMode.beep);
      expect(parseTerminalBellMode(''), TerminalBellMode.vibrate);
      expect(parseTerminalBellMode(null), TerminalBellMode.vibrate);
    });

    test('plays beep, vibrates, or ignores without duplicate fallback',
        () async {
      var vibrated = 0;
      var beeped = 0;
      await playTerminalBell(
        mode: TerminalBellMode.ignore,
        vibrate: () async => vibrated++,
        beep: () async => beeped++,
      );
      expect(vibrated, 0);
      expect(beeped, 0);

      await playTerminalBell(
        mode: TerminalBellMode.vibrate,
        vibrate: () async => vibrated++,
        beep: () async => beeped++,
      );
      expect(vibrated, 1);
      expect(beeped, 0);

      await playTerminalBell(
        mode: TerminalBellMode.beep,
        vibrate: () async => vibrated++,
        beep: () async => beeped++,
      );
      expect(vibrated, 1);
      expect(beeped, 1);
    });

    test('falls back to vibration when beep fails', () async {
      var vibrated = 0;
      await playTerminalBell(
        mode: TerminalBellMode.beep,
        vibrate: () async => vibrated++,
        beep: () async => throw StateError('no sound'),
      );
      expect(vibrated, 1);
    });

    test('throttles repeated bells', () {
      var now = DateTime(2026, 1, 1, 12);
      final throttle = TerminalBellThrottle(now: () => now);
      expect(throttle.shouldRing(), isTrue);
      now = now.add(const Duration(milliseconds: 149));
      expect(throttle.shouldRing(), isFalse);
      now = now.add(const Duration(milliseconds: 1));
      expect(throttle.shouldRing(), isTrue);
    });
  });

  test('Ctrl+Alt+K maps to the soft keyboard toggle shortcut', () {
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.keyK,
        ctrl: true,
        alt: true,
        meta: false,
      ),
      TerminalHardwareAction.toggleKeyboard,
    );
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.keyK,
        ctrl: true,
        alt: false,
        meta: false,
      ),
      isNull,
    );
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.keyK,
        ctrl: true,
        alt: true,
        meta: true,
      ),
      isNull,
    );
  });
}
