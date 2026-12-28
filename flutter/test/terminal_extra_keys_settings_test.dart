import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/pages/terminal_extra_keys_page.dart';
import 'package:flutter_hbb/mobile/terminal_extra_keys.dart';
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

  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: TerminalExtraKeysPage()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('settings entry opens the extra keys editor', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsList(
            sections: [
              SettingsSection(
                tiles: const [TerminalExtraKeysSettingsTile()],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Terminal extra keys configuration'), findsOneWidget);
    await tester.tap(find.text('Terminal extra keys configuration'));
    await tester.pumpAndSettle();

    expect(find.byType(TerminalExtraKeysPage), findsOneWidget);
    expect(find.byKey(terminalExtraKeysEditorFieldKey), findsOneWidget);
  });

  testWidgets('invalid JSON shows an error and does not save', (tester) async {
    await openEditor(tester);

    await tester.enterText(
        find.byKey(terminalExtraKeysEditorFieldKey), '{invalid');
    await tester.tap(find.byKey(terminalExtraKeysSaveButtonKey));
    await tester.pumpAndSettle();

    expect(find.textContaining('Invalid format'), findsOneWidget);
    expect(
      binding.localWrites.where((e) => e.key == kOptionTerminalExtraKeys),
      isEmpty,
    );

    await tester.enterText(
        find.byKey(terminalExtraKeysEditorFieldKey), '{"key": "ESC"}');
    await tester.tap(find.byKey(terminalExtraKeysSaveButtonKey));
    await tester.pumpAndSettle();

    expect(find.textContaining('Invalid format'), findsOneWidget);
    expect(
      binding.localWrites.where((e) => e.key == kOptionTerminalExtraKeys),
      isEmpty,
    );
  });

  testWidgets('valid JSON is saved to the local option', (tester) async {
    await openEditor(tester);
    const config = '[["ESC","TAB"],["HOME","END"]]';

    await tester.enterText(
        find.byKey(terminalExtraKeysEditorFieldKey), config);
    await tester.tap(find.byKey(terminalExtraKeysSaveButtonKey));
    await tester.pumpAndSettle();

    expect(binding.options[kOptionTerminalExtraKeys], config);
    expect(find.textContaining('Invalid format'), findsNothing);
  });

  testWidgets('reset to defaults saves an empty option', (tester) async {
    binding.options[kOptionTerminalExtraKeys] = '[["TAB"]]';
    await openEditor(tester);

    expect(
      tester
          .widget<TextField>(find.byKey(terminalExtraKeysEditorFieldKey))
          .controller
          ?.text,
      '[["TAB"]]',
    );

    await tester.tap(find.byKey(terminalExtraKeysResetButtonKey));
    await tester.pumpAndSettle();

    expect(binding.options[kOptionTerminalExtraKeys], '');
    expect(binding.localWrites.last.key, kOptionTerminalExtraKeys);
    expect(binding.localWrites.last.value, '');
    expect(
      tester
          .widget<TextField>(find.byKey(terminalExtraKeysEditorFieldKey))
          .controller
          ?.text,
      termuxDefaultExtraKeysJson.trim(),
    );
  });
}
