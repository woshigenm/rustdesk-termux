import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mobile terminal keyboard layout', () {
    test('matches the Termux default extra-keys rows', () {
      expect(
        terminalKeyboardRow1Keys,
        ['Esc', '/', '-', 'Home', '↑', 'End', 'PgUp'],
      );
      expect(
        terminalKeyboardRow2Keys,
        ['Tab', 'Ctrl', 'Alt', '←', '↓', '→', 'PgDn'],
      );
      expect(terminalKeyboardKeyHeight, 36.0);
    });
  });
}
