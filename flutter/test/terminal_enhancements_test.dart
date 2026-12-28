import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/terminal_enhancements.dart';
import 'package:flutter_hbb/mobile/terminal_extra_key_button.dart';
import 'package:flutter_hbb/mobile/terminal_extra_keys.dart';
import 'package:flutter_hbb/models/input_modifier_utils.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';
import 'package:flutter_hbb/mobile/terminal_pinch_zoom.dart';
import 'package:flutter_hbb/mobile/terminal_selection_toolbar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';
// ignore: implementation_imports
import 'package:xterm/src/ui/render.dart';

void main() {
  group('terminal volume key events', () {
    test('maps volume down to Ctrl and volume up to Alt', () {
      final ctrl = parseTerminalVolumeKeyEvent(
        {'key': 'volume_down', 'action': 'down'},
      );
      final alt = parseTerminalVolumeKeyEvent(
        {'key': 'volume_up', 'action': 'up'},
      );

      expect(ctrl?.modifier, TerminalVolumeModifier.ctrl);
      expect(ctrl?.pressed, isTrue);
      expect(alt?.modifier, TerminalVolumeModifier.alt);
      expect(alt?.pressed, isFalse);
    });

    test('treats repeat as pressed and ignores malformed payloads', () {
      expect(
        parseTerminalVolumeKeyEvent(
          {'key': 'volume_down', 'action': 'repeat'},
        )?.pressed,
        isTrue,
      );
      expect(parseTerminalVolumeKeyEvent(null), isNull);
      expect(parseTerminalVolumeKeyEvent({'key': 'power'}), isNull);
      expect(
        parseTerminalVolumeKeyEvent(
          {'key': 'volume_up', 'action': 'unknown'},
        ),
        isNull,
      );
    });

    test('routes platform events to the registered handler', () {
      final events = <TerminalVolumeKeyEvent>[];
      TerminalVolumeKeyEvents.setHandler(events.add);
      addTearDown(() => TerminalVolumeKeyEvents.setHandler(null));

      TerminalVolumeKeyEvents.handle(
        {'key': 'volume_down', 'action': 'down'},
      );
      TerminalVolumeKeyEvents.handle(
        {'key': 'volume_up', 'action': 'up'},
      );

      expect(events, hasLength(2));
      expect(events.first.modifier, TerminalVolumeModifier.ctrl);
      expect(events.last.modifier, TerminalVolumeModifier.alt);
      expect(events.last.pressed, isFalse);
    });
  });

  group('terminal bell', () {
    test('throttles repeated bells like Termux BellHandler', () {
      var now = DateTime(2026, 1, 1, 12);
      final throttle = TerminalBellThrottle(now: () => now);

      expect(throttle.shouldRing(), isTrue);
      now = now.add(const Duration(milliseconds: 100));
      expect(throttle.shouldRing(), isFalse);
      now = now.add(const Duration(milliseconds: 100));
      expect(throttle.shouldRing(), isTrue);
      now = now.add(const Duration(milliseconds: 50));
      expect(throttle.shouldRing(), isFalse);
    });

    test('does not vibrate when disabled', () async {
      var vibrated = 0;
      await playTerminalBell(
        enabled: false,
        vibrate: () async => vibrated++,
      );
      await playTerminalBell(
        enabled: true,
        vibrate: () async => vibrated++,
      );
      expect(vibrated, 1);
    });
  });

  test('terminal font size is clamped and parsed safely', () {
    expect(clampTerminalFontSize(2), terminalMinFontSize);
    expect(clampTerminalFontSize(99), terminalMaxFontSize);
    expect(clampTerminalFontSize(18), 18);
    expect(parseTerminalFontSize(''), isNull);
    expect(parseTerminalFontSize('abc'), isNull);
    expect(parseTerminalFontSize('NaN'), isNull);
    expect(parseTerminalFontSize('16'), 16);
    expect(parseTerminalFontSize('99'), terminalMaxFontSize);
  });

  test('pinch zoom resets after each Termux-style font size change', () {
    final zoom = TerminalPinchZoomState();
    expect(zoom.update(1.03), isNull);
    expect(zoom.update(1.03), isNull);
    expect(zoom.update(1.03), isNull);
    expect(zoom.update(1.03), terminalFontSizeStep);
    expect(zoom.update(0.97), isNull);
    expect(zoom.update(0.95), isNull);
    expect(zoom.update(0.95), -terminalFontSizeStep);
  });

  test('Ctrl+Alt shortcuts match Termux zoom and paste bindings', () {
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.equal,
        ctrl: true,
        alt: true,
        meta: false,
      ),
      TerminalHardwareAction.zoomIn,
    );
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.minus,
        ctrl: true,
        alt: true,
        meta: false,
      ),
      TerminalHardwareAction.zoomOut,
    );
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.keyV,
        ctrl: true,
        alt: true,
        meta: false,
      ),
      TerminalHardwareAction.paste,
    );
    expect(
      terminalHardwareShortcut(
        LogicalKeyboardKey.equal,
        ctrl: true,
        alt: false,
        meta: false,
      ),
      isNull,
    );
  });

  testWidgets('two-finger pinch reports scale without stealing taps',
      (tester) async {
    final scales = <double>[];
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 300,
              child: TerminalPinchZoom(
                onScale: scales.add,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TerminalPinchZoom));
    expect(taps, 1);

    final first = await tester.startGesture(
      const Offset(350, 300),
      pointer: 1,
    );
    final second = await tester.startGesture(
      const Offset(450, 300),
      pointer: 2,
    );
    await tester.pump();
    await first.moveTo(const Offset(300, 300));
    await tester.pump();
    expect(scales, isNotEmpty);
    expect(scales.reduce((a, b) => a * b), greaterThan(1));
    await first.up();
    await second.up();
    await tester.pump();
  });

  test('navigation extra keys are repetitive', () {
    for (final key in [
      '↑',
      '↓',
      '←',
      '→',
      'PgUp',
      'PgDn',
      'Bksp',
      'Del',
    ]) {
      expect(isTerminalRepetitiveKey(key), isTrue, reason: key);
    }
    for (final key in ['Esc', 'Tab', 'Ctrl', 'Alt', 'Ctrl+C', 'Home']) {
      expect(isTerminalRepetitiveKey(key), isFalse, reason: key);
    }
  });

  test('parses Termux extra-keys rows, aliases, macros and popups', () {
    final rows = parseTerminalExtraKeysConfig(
      '[["ESC","/",{"key":"-","popup":"|"},"HOME","UP"],'
      '["TAB","CTRL","ALT","LEFT","DOWN","RIGHT","PGDN"],'
      '[{"macro":"CTRL c","display":"Ctrl+C"},{"key":"BACKSPACE"}]]',
    );

    expect(rows, hasLength(3));
    expect(rows[0][0].key, 'Esc');
    expect(rows[0][0].display, 'Esc');
    expect(rows[0][2].key, '-');
    expect(rows[0][2].popup?.key, '|');
    expect(rows[0][4].key, '↑');
    expect(rows[0][4].display, '↑');
    expect(rows[1][1].key, 'Ctrl');
    expect(rows[1][1].isSpecial, isTrue);
    expect(rows[2][0].macro, isTrue);
    expect(rows[2][0].tokens, ['Ctrl', 'c']);
    expect(rows[2][0].display, 'Ctrl+C');
    expect(rows[2][1].key, 'Bksp');
    expect(rows[2][1].display, 'Bksp');
  });

  test('provides the default Termux extra-keys matrix', () {
    final rows = defaultTerminalExtraKeyRows();

    expect(rows, hasLength(2));
    expect(rows[0], hasLength(7));
    expect(rows[1], hasLength(7));

    expect(
      rows[0].map((spec) => spec.key).toList(),
      ['Esc', '/', '-', 'Home', '↑', 'End', 'PgUp'],
    );
    expect(
      rows[1].map((spec) => spec.key).toList(),
      ['Tab', 'Ctrl', 'Alt', '←', '↓', '→', 'PgDn'],
    );
    expect(
      rows[0].map((spec) => spec.display).toList(),
      ['ESC', '/', '-', 'HOME', '↑', 'END', 'PGUP'],
    );
    expect(
      rows[1].map((spec) => spec.display).toList(),
      ['TAB', 'CTRL', 'ALT', '←', '↓', '→', 'PGDN'],
    );

    final dash = rows[0][2];
    expect(dash.popup, isNotNull);
    expect(dash.popup!.key, '|');
    expect(dash.popup!.display, '|');

    expect(rows[1][1].key, 'Ctrl');
    expect(rows[1][1].isSpecial, isTrue);
    expect(rows[1][2].key, 'Alt');
    expect(rows[1][2].isSpecial, isTrue);
  });

  test('maps extra-key tokens to terminal payloads and macro modifiers', () {
    expect(terminalKeyData('↑'), '\x1B[A');
    expect(terminalKeyData('Bksp'), '\x7F');
    expect(terminalKeyData('Enter'), '\r');
    expect(
      applyTerminalInputModifiers(
        terminalKeyData('c'),
        ctrlLocked: true,
        altLocked: false,
      ),
      '\x03',
    );
    expect(shiftTerminalKeyData('j'), 'J');
    expect(
      applyTerminalInputModifiers(
        'c',
        ctrlLocked: false,
        altLocked: false,
        shiftLocked: true,
      ),
      'C',
    );
  });

  testWidgets('extra key popup triggers on swipe up', (tester) async {
    var normal = 0;
    var popup = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TerminalExtraKeyButton(
              label: '-',
              popupLabel: '|',
              onPressed: () => normal++,
              onPopupPressed: () => popup++,
            ),
          ),
        ),
      ),
    );

    final center = tester.getCenter(find.byType(TerminalExtraKeyButton));
    final gesture = await tester.startGesture(center);
    await tester.pump();
    await gesture.moveTo(center - const Offset(0, 60));
    await tester.pump();
    expect(find.text('|'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(popup, 1);
    expect(normal, 0);
  });

  testWidgets('extra key sends once on a short tap', (tester) async {
    var sent = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TerminalExtraKeyButton(
              label: '↑',
              repeat: true,
              onPressed: () => sent++,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TerminalExtraKeyButton));
    await tester.pump(terminalExtraKeyRepeatInterval * 3);
    expect(sent, 1);
  });

  testWidgets('extra key repeats while held and stops on release',
      (tester) async {
    var sent = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TerminalExtraKeyButton(
              label: '↑',
              repeat: true,
              onPressed: () => sent++,
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(TerminalExtraKeyButton)),
    );
    await tester.pump(terminalExtraKeyRepeatDelay);
    expect(sent, 1);
    await tester.pump(terminalExtraKeyRepeatInterval);
    expect(sent, 2);
    await tester.pump(terminalExtraKeyRepeatInterval);
    expect(sent, 3);
    await gesture.up();
    await tester.pump(terminalExtraKeyRepeatInterval * 3);
    expect(sent, 3);
  });

  testWidgets('terminal long press and drag select whitespace and characters',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('ab cd');
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalView(
            terminal,
            key: viewKey,
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pump();
    final renderTerminal = viewKey.currentState!.renderTerminal;

    // Long pressing on whitespace must select that cell instead of the
    // previous word.
    renderTerminal.selectWord(
      renderTerminal.getOffset(const CellOffset(2, 0)),
    );
    expect(
      terminal.buffer.getText(controller.selection),
      ' ',
    );

    // Dragging from the initial word grows the selection by characters.
    renderTerminal.selectWordTo(
      renderTerminal.getOffset(const CellOffset(0, 0)),
      renderTerminal.getOffset(const CellOffset(4, 0)),
    );
    expect(
      terminal.buffer.getText(controller.selection),
      'ab cd',
    );
  });

  testWidgets('selection toolbar opens a selected URL', (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('visit https://example.com/a now');
    controller.setSelection(
      terminal.buffer.createAnchorFromOffset(const CellOffset(6, 0)),
      terminal.buffer.createAnchorFromOffset(const CellOffset(29, 0)),
    );
    Uri? opened;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalSelectionToolbar(
            terminal: terminal,
            controller: controller,
            onCopy: (_) {},
            onPaste: () {},
            onOpenUrl: (uri) => opened = uri,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.open_in_new), findsOneWidget);
    await tester.tap(find.byIcon(Icons.open_in_new));
    expect(opened, Uri.parse('https://example.com/a'));
  });

  testWidgets('selection toolbar copies, pastes, and dismisses',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('hello');
    controller.setSelection(
      terminal.buffer.createAnchorFromOffset(const CellOffset(0, 0)),
      terminal.buffer.createAnchorFromOffset(const CellOffset(5, 0)),
    );
    String? copied;
    var pasted = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalSelectionToolbar(
            terminal: terminal,
            controller: controller,
            onCopy: (text) => copied = text,
            onPaste: () => pasted++,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.copy), findsOneWidget);
    await tester.tap(find.byIcon(Icons.copy));
    expect(copied, 'hello');

    await tester.tap(find.byIcon(Icons.paste));
    expect(pasted, 1);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(controller.selection, isNull);
    expect(find.byIcon(Icons.copy), findsNothing);
  });
}
