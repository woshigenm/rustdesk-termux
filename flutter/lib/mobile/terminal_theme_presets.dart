import 'package:flutter/material.dart';
import 'package:settings_ui/settings_ui.dart';
import 'package:xterm/xterm.dart';

import '../common.dart';
import '../consts.dart';
import '../models/platform_model.dart';
import 'terminal_keyboard_utils.dart';

const String defaultTerminalThemeId = 'termux-dark';

class TerminalThemePreset {
  const TerminalThemePreset({
    required this.id,
    required this.name,
    required this.theme,
  });

  final String id;
  final String name;
  final TerminalTheme theme;
}

const List<TerminalThemePreset> terminalThemePresets = [
  TerminalThemePreset(
    id: defaultTerminalThemeId,
    name: 'Termux Dark',
    theme: TerminalThemes.defaultTheme,
  ),
  TerminalThemePreset(
    id: 'solarized-dark',
    name: 'Solarized Dark',
    theme: TerminalTheme(
      cursor: Color(0xFF93A1A1),
      selection: Color(0xFF073642),
      foreground: Color(0xFF839496),
      background: Color(0xFF002B36),
      black: Color(0xFF073642),
      red: Color(0xFFDC322F),
      green: Color(0xFF859900),
      yellow: Color(0xFFB58900),
      blue: Color(0xFF268BD2),
      magenta: Color(0xFFD33682),
      cyan: Color(0xFF2AA198),
      white: Color(0xFFEEE8D5),
      brightBlack: Color(0xFF586E75),
      brightRed: Color(0xFFCB4B16),
      brightGreen: Color(0xFF859900),
      brightYellow: Color(0xFFB58900),
      brightBlue: Color(0xFF268BD2),
      brightMagenta: Color(0xFF6C71C4),
      brightCyan: Color(0xFF2AA198),
      brightWhite: Color(0xFFFDF6E3),
      searchHitBackground: Color(0xFFB58900),
      searchHitBackgroundCurrent: Color(0xFFCB4B16),
      searchHitForeground: Color(0xFF002B36),
    ),
  ),
  TerminalThemePreset(
    id: 'light',
    name: 'Light',
    theme: TerminalTheme(
      cursor: Color(0xFF0969DA),
      selection: Color(0xFFB6E3FF),
      foreground: Color(0xFF24292F),
      background: Color(0xFFFFFFFF),
      black: Color(0xFF24292F),
      red: Color(0xFFCF222E),
      green: Color(0xFF116329),
      yellow: Color(0xFF9A6700),
      blue: Color(0xFF0969DA),
      magenta: Color(0xFF8250DF),
      cyan: Color(0xFF1B7C83),
      white: Color(0xFF6E7781),
      brightBlack: Color(0xFF57606A),
      brightRed: Color(0xFFA40E26),
      brightGreen: Color(0xFF1A7F37),
      brightYellow: Color(0xFF7D4E00),
      brightBlue: Color(0xFF218BFF),
      brightMagenta: Color(0xFFA475F9),
      brightCyan: Color(0xFF3192AA),
      brightWhite: Color(0xFF8C959F),
      searchHitBackground: Color(0xFFFFE082),
      searchHitBackgroundCurrent: Color(0xFFFFC107),
      searchHitForeground: Color(0xFF000000),
    ),
  ),
  TerminalThemePreset(
    id: 'high-contrast',
    name: 'High Contrast',
    theme: TerminalTheme(
      cursor: Color(0xFFFFFFFF),
      selection: Color(0xFF005FFF),
      foreground: Color(0xFFFFFFFF),
      background: Color(0xFF000000),
      black: Color(0xFF000000),
      red: Color(0xFFFF0000),
      green: Color(0xFF00FF00),
      yellow: Color(0xFFFFFF00),
      blue: Color(0xFF0000FF),
      magenta: Color(0xFFFF00FF),
      cyan: Color(0xFF00FFFF),
      white: Color(0xFFFFFFFF),
      brightBlack: Color(0xFF808080),
      brightRed: Color(0xFFFF8080),
      brightGreen: Color(0xFF80FF80),
      brightYellow: Color(0xFFFFFF80),
      brightBlue: Color(0xFF8080FF),
      brightMagenta: Color(0xFFFF80FF),
      brightCyan: Color(0xFF80FFFF),
      brightWhite: Color(0xFFFFFFFF),
      searchHitBackground: Color(0xFFFFFF00),
      searchHitBackgroundCurrent: Color(0xFF00FFFF),
      searchHitForeground: Color(0xFF000000),
    ),
  ),
];

TerminalThemePreset terminalThemePresetById(String? id) {
  for (final preset in terminalThemePresets) {
    if (preset.id == id) return preset;
  }
  return terminalThemePresets.first;
}

TerminalTheme terminalThemeById(String? id) =>
    terminalThemePresetById(id).theme;

String parseTerminalThemeId(String? id) => terminalThemePresetById(id).id;

String readTerminalThemeId() => parseTerminalThemeId(
      bind.mainGetLocalOption(key: kOptionTerminalTheme),
    );

TerminalTheme readTerminalTheme() => terminalThemeById(readTerminalThemeId());

Future<void> saveTerminalThemeId(String id) async {
  await bind.mainSetLocalOption(
    key: kOptionTerminalTheme,
    value: parseTerminalThemeId(id),
  );
}

Future<void> resetTerminalTheme() =>
    saveTerminalThemeId(defaultTerminalThemeId);

double terminalFontSizeFromOption(String value) =>
    parseTerminalFontSize(value) ?? defaultTerminalFontSize;

double readTerminalFontSize() => terminalFontSizeFromOption(
      bind.mainGetLocalOption(key: kOptionTerminalFontSize),
    );

double nextTerminalFontSize(double current, double delta) =>
    clampTerminalFontSize(current + delta);

Future<double> saveTerminalFontSize(double size) async {
  final clamped = clampTerminalFontSize(size);
  await bind.mainSetLocalOption(
    key: kOptionTerminalFontSize,
    value: clamped.toString(),
  );
  return clamped;
}

Future<double> adjustTerminalFontSize(double current, double delta) =>
    saveTerminalFontSize(nextTerminalFontSize(current, delta));

Future<double> resetTerminalFontSize() =>
    saveTerminalFontSize(defaultTerminalFontSize);

String formatTerminalFontSize(double size) {
  final value = clampTerminalFontSize(size);
  return value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();
}

const terminalThemeSettingsTileKey = Key('terminal-theme-settings');
const terminalFontSizeTileKey = Key('terminal-font-size-settings');
const terminalFontSizeValueKey = Key('terminal-font-size-value');
const terminalFontSizeDecreaseButtonKey = Key('terminal-font-size-decrease');
const terminalFontSizeIncreaseButtonKey = Key('terminal-font-size-increase');
const terminalFontSizeResetButtonKey = Key('terminal-font-size-reset');

class TerminalThemeSettingsTile extends AbstractSettingsTile {
  const TerminalThemeSettingsTile({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) => const _TerminalThemeSettingsTileBody();
}

class _TerminalThemeSettingsTileBody extends StatefulWidget {
  const _TerminalThemeSettingsTileBody();

  @override
  State<_TerminalThemeSettingsTileBody> createState() =>
      _TerminalThemeSettingsTileState();
}

class _TerminalThemeSettingsTileState
    extends State<_TerminalThemeSettingsTileBody> {
  late String _themeId;

  @override
  void initState() {
    super.initState();
    _themeId = readTerminalThemeId();
  }

  Future<void> _selectTheme() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final currentId = _themeId;
        return SimpleDialog(
          title: Text(translate('Terminal theme')),
          children: [
            for (final preset in terminalThemePresets)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, preset.id),
                child: Row(
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: preset.theme.background,
                        border: Border.all(
                          color: preset.theme.foreground.withOpacity(0.5),
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(translate(preset.name))),
                    if (preset.id == currentId)
                      Icon(
                        Icons.check,
                        color: Theme.of(dialogContext).colorScheme.primary,
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
    if (selected == null) return;
    try {
      await saveTerminalThemeId(selected);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('$error')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _themeId = parseTerminalThemeId(selected));
  }

  @override
  Widget build(BuildContext context) {
    final preset = terminalThemePresetById(_themeId);
    return SettingsTile(
      leading: const Icon(Icons.palette_outlined),
      title: Text(translate('Terminal theme')),
      value: Text(translate(preset.name)),
      onPressed: (_) => _selectTheme(),
    );
  }
}

class TerminalFontSizeSettingsTile extends AbstractSettingsTile {
  const TerminalFontSizeSettingsTile({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) =>
      const _TerminalFontSizeSettingsTileBody();
}

class _TerminalFontSizeSettingsTileBody extends StatefulWidget {
  const _TerminalFontSizeSettingsTileBody();

  @override
  State<_TerminalFontSizeSettingsTileBody> createState() =>
      _TerminalFontSizeSettingsTileState();
}

class _TerminalFontSizeSettingsTileState
    extends State<_TerminalFontSizeSettingsTileBody> {
  late double _fontSize;

  @override
  void initState() {
    super.initState();
    _fontSize = readTerminalFontSize();
  }

  Future<void> _setFontSize(double size) async {
    final previous = _fontSize;
    final next = clampTerminalFontSize(size);
    if (next != _fontSize) {
      setState(() => _fontSize = next);
    }
    try {
      await saveTerminalFontSize(next);
    } catch (error) {
      if (!mounted) return;
      setState(() => _fontSize = previous);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      leading: const Icon(Icons.format_size),
      title: Text(translate('Terminal font size')),
      value: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            key: terminalFontSizeDecreaseButtonKey,
            tooltip: translate('Decrease terminal font size'),
            icon: const Icon(Icons.remove),
            onPressed: () => _setFontSize(_fontSize - terminalFontSizeStep),
          ),
          Text(
            formatTerminalFontSize(_fontSize),
            key: terminalFontSizeValueKey,
          ),
          IconButton(
            key: terminalFontSizeIncreaseButtonKey,
            tooltip: translate('Increase terminal font size'),
            icon: const Icon(Icons.add),
            onPressed: () => _setFontSize(_fontSize + terminalFontSizeStep),
          ),
          TextButton(
            key: terminalFontSizeResetButtonKey,
            onPressed: () => _setFontSize(defaultTerminalFontSize),
            child: Text(translate('Reset')),
          ),
        ],
      ),
    );
  }
}
