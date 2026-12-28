import 'package:flutter/material.dart';
import 'package:settings_ui/settings_ui.dart';

import '../../common.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';
import '../terminal_extra_keys.dart';

const terminalExtraKeysEditorFieldKey = Key('terminal-extra-keys-editor');
const terminalExtraKeysSaveButtonKey = Key('terminal-extra-keys-save');
const terminalExtraKeysResetButtonKey = Key('terminal-extra-keys-reset');

/// Returns a user-facing parser error, or null when [source] is a valid
/// Termux extra-keys matrix.
String? terminalExtraKeysValidationError(String source) {
  try {
    TerminalExtraKeysConfig.parse(source);
    return null;
  } on FormatException catch (error) {
    return error.message.toString();
  } catch (error) {
    return error.toString();
  }
}

/// Validates and persists [source]. Returns null on success, otherwise the
/// validation error and leaves the stored option untouched.
Future<String?> saveTerminalExtraKeysConfig(String source) async {
  final error = terminalExtraKeysValidationError(source);
  if (error != null) return error;
  try {
    await bind.mainSetLocalOption(
      key: kOptionTerminalExtraKeys,
      value: source,
    );
    return null;
  } catch (error) {
    return error.toString();
  }
}

/// Saves an empty local option so TerminalPage falls back to its built-in
/// default extra-key rows.
Future<void> resetTerminalExtraKeysConfig() async {
  await bind.mainSetLocalOption(key: kOptionTerminalExtraKeys, value: '');
}

class TerminalExtraKeysSettingsTile extends AbstractSettingsTile {
  const TerminalExtraKeysSettingsTile({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SettingsTile.navigation(
      leading: const Icon(Icons.keyboard_alt_outlined),
      title: Text(translate('Terminal extra keys configuration')),
      description: Text(translate('Edit termux extra-keys JSON')),
      trailing: const Icon(Icons.arrow_forward_ios),
      onPressed: (context) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const TerminalExtraKeysPage(),
          ),
        );
      },
    );
  }
}

class TerminalExtraKeysPage extends StatefulWidget {
  const TerminalExtraKeysPage({Key? key}) : super(key: key);

  @override
  State<TerminalExtraKeysPage> createState() => _TerminalExtraKeysPageState();
}

class _TerminalExtraKeysPageState extends State<TerminalExtraKeysPage> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final stored = bind.mainGetLocalOption(key: kOptionTerminalExtraKeys);
    _controller = TextEditingController(
      text: stored.trim().isEmpty ? _defaultConfigText : stored,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _defaultConfigText => termuxDefaultExtraKeysJson.trim();

  String _formatError(String error) => '${translate('Invalid format')}: $error';

  void _onChanged(String value) {
    final error = terminalExtraKeysValidationError(value);
    setState(() {
      _errorText = error == null ? null : _formatError(error);
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final error = await saveTerminalExtraKeysConfig(_controller.text);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _errorText = _formatError(error);
      });
      return;
    }
    setState(() {
      _errorText = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(translate('Saved'))),
    );
  }

  Future<void> _resetToDefaults() async {
    FocusScope.of(context).unfocus();
    try {
      await resetTerminalExtraKeysConfig();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorText = _formatError(error.toString());
      });
      return;
    }
    if (!mounted) return;
    _controller.text = _defaultConfigText;
    setState(() {
      _errorText = null;
    });
  }

  Widget _buildHelpCard(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  translate(
                    'Edit the Termux extra-keys JSON matrix. Each inner array is one row; entries can be key names or objects with key or macro, optional display and popup.',
                  ),
                  style: TextStyle(color: theme.colorScheme.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            translate('Default configuration'),
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.dividerColor),
            ),
            child: SelectableText(
              _defaultConfigText,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(translate('Terminal extra keys configuration')),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              key: terminalExtraKeysEditorFieldKey,
              controller: _controller,
              minLines: 8,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: translate('Extra keys JSON'),
                alignLabelWithHint: true,
                errorText: _errorText,
                errorMaxLines: 4,
                border: const OutlineInputBorder(),
              ),
              onChanged: _onChanged,
            ),
            const SizedBox(height: 16),
            _buildHelpCard(context),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: terminalExtraKeysResetButtonKey,
                  onPressed: _resetToDefaults,
                  child: Text(translate('Reset to defaults')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  key: terminalExtraKeysSaveButtonKey,
                  onPressed: _save,
                  child: Text(translate('Save')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
