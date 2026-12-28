import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';
import 'package:flutter_hbb/mobile/terminal_theme_presets.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:settings_ui/settings_ui.dart';

class _Binding extends Fake implements RustdeskImpl {
  final Map<String, String> options = {};
  final List<MapEntry<String, String>> localWrites = [];

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      options[key] ?? '';

  @override
  Future<void> mainSetLocalOption(
      {required String key, required String value, dynamic hint}) async {
    options[key] = value;
    localWrites.add(MapEntry(key, value));
  }
}

void main() {
  late _Binding binding;

  setUp(() {
    binding = _Binding();
    platformFFI.setBindingForTesting(binding);
  });

  Widget settingsTiles(List<AbstractSettingsTile> tiles) {
    return MaterialApp(
      home: Scaffold(
        body: SettingsList(
          sections: [SettingsSection(tiles: tiles)],
        ),
      ),
    );
  }

  group('terminal theme presets', () {
    test('provides stable built-in presets with default first', () {
      expect(
        terminalThemePresets.map((preset) => preset.id),
        containsAll([
          defaultTerminalThemeId,
          'solarized-dark',
          'light',
          'high-contrast',
        ]),
      );
      expect(
        terminalThemePresets.map((preset) => preset.id).toSet().length,
        terminalThemePresets.length,
      );
      expect(terminalThemePresets.first.id, defaultTerminalThemeId);
      for (final preset in terminalThemePresets) {
        expect(preset.name, isNotEmpty);
        expect(preset.theme.background, isNot(preset.theme.foreground));
      }
    });

    test('resolves known ids and falls back to default for unknown ids', () {
      expect(terminalThemePresetById('light').name, 'Light');
      expect(terminalThemeById('solarized-dark').background,
          const Color(0xFF002B36));
      expect(terminalThemePresetById('missing').id, defaultTerminalThemeId);
      expect(parseTerminalThemeId(''), defaultTerminalThemeId);
      expect(parseTerminalThemeId(null), defaultTerminalThemeId);
    });

    test('reads, saves and resets the selected theme option', () async {
      expect(readTerminalThemeId(), defaultTerminalThemeId);

      await saveTerminalThemeId('high-contrast');
      expect(binding.options[kOptionTerminalTheme], 'high-contrast');
      expect(readTerminalThemeId(), 'high-contrast');
      expect(readTerminalTheme().background, const Color(0xFF000000));

      binding.options[kOptionTerminalTheme] = 'unknown-theme';
      expect(readTerminalThemeId(), defaultTerminalThemeId);

      await saveTerminalThemeId('unknown-theme');
      expect(binding.options[kOptionTerminalTheme], defaultTerminalThemeId);

      await resetTerminalTheme();
      expect(binding.options[kOptionTerminalTheme], defaultTerminalThemeId);
    });
  });

  group('terminal font size settings', () {
    test('reads, adjusts, clamps and resets font size option', () async {
      expect(readTerminalFontSize(), defaultTerminalFontSize);

      binding.options[kOptionTerminalFontSize] = '20';
      expect(readTerminalFontSize(), 20);

      binding.options[kOptionTerminalFontSize] = 'not-a-number';
      expect(readTerminalFontSize(), defaultTerminalFontSize);

      binding.options[kOptionTerminalFontSize] = '999';
      expect(readTerminalFontSize(), terminalMaxFontSize);

      final larger =
          await adjustTerminalFontSize(defaultTerminalFontSize, terminalFontSizeStep);
      expect(larger, defaultTerminalFontSize + terminalFontSizeStep);
      expect(binding.options[kOptionTerminalFontSize], larger.toString());

      final smaller = await adjustTerminalFontSize(larger, -terminalFontSizeStep);
      expect(smaller, defaultTerminalFontSize);
      expect(readTerminalFontSize(), defaultTerminalFontSize);

      final clampedMax =
          await saveTerminalFontSize(terminalMaxFontSize + 10);
      expect(clampedMax, terminalMaxFontSize);
      expect(readTerminalFontSize(), terminalMaxFontSize);

      final reset = await resetTerminalFontSize();
      expect(reset, defaultTerminalFontSize);
      expect(binding.options[kOptionTerminalFontSize],
          defaultTerminalFontSize.toString());
      expect(readTerminalFontSize(), defaultTerminalFontSize);
    });

    testWidgets('settings tile increases, decreases and resets font size',
        (tester) async {
      binding.options[kOptionTerminalFontSize] = '13';
      await tester.pumpWidget(
        settingsTiles(const [TerminalFontSizeSettingsTile()]),
      );
      await tester.pumpAndSettle();

      String displayedSize() => tester
          .widget<Text>(find.byKey(terminalFontSizeValueKey))
          .data!;

      expect(displayedSize(), '13');

      await tester.tap(find.byKey(terminalFontSizeIncreaseButtonKey));
      await tester.pumpAndSettle();
      expect(binding.options[kOptionTerminalFontSize], '15.0');
      expect(displayedSize(), '15');

      await tester.tap(find.byKey(terminalFontSizeDecreaseButtonKey));
      await tester.pumpAndSettle();
      expect(binding.options[kOptionTerminalFontSize], '13.0');
      expect(displayedSize(), '13');

      await tester.tap(find.byKey(terminalFontSizeIncreaseButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(terminalFontSizeIncreaseButtonKey));
      await tester.pumpAndSettle();
      expect(displayedSize(), '17');

      await tester.tap(find.byKey(terminalFontSizeResetButtonKey));
      await tester.pumpAndSettle();
      expect(binding.options[kOptionTerminalFontSize],
          defaultTerminalFontSize.toString());
      expect(displayedSize(), '13');
    });
  });

  group('terminal theme settings tile', () {
    testWidgets('shows current theme and saves selected preset',
        (tester) async {
      binding.options[kOptionTerminalTheme] = 'solarized-dark';
      await tester.pumpWidget(
        settingsTiles(const [TerminalThemeSettingsTile()]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Terminal theme'), findsOneWidget);
      expect(find.text('Solarized Dark'), findsOneWidget);

      await tester.tap(find.text('Solarized Dark'));
      await tester.pumpAndSettle();
      expect(find.text('Light'), findsOneWidget);

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();

      expect(binding.options[kOptionTerminalTheme], 'light');
      expect(find.text('Light'), findsOneWidget);
    });
  });
}
