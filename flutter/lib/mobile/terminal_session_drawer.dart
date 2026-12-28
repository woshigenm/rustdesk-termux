import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';

import 'terminal_session_manager.dart';

const Key terminalSessionDrawerKey = Key('terminal_session_drawer');
const Key terminalSessionDrawerNewButtonKey =
    Key('terminal_session_drawer_new');
const Key terminalSessionDrawerKeyboardButtonKey =
    Key('terminal_session_drawer_keyboard');

Key terminalSessionDrawerItemKey(int terminalId) =>
    ValueKey<String>('terminal_session_drawer_item_$terminalId');

/// Termux-style left sidebar listing terminal sessions and session actions.
class TerminalSessionDrawer extends StatelessWidget {
  const TerminalSessionDrawer({
    super.key,
    required this.manager,
    required this.onSelectSession,
    required this.onNewSession,
    required this.onToggleKeyboard,
    this.onNewNamedSession,
    this.onRenameSession,
  });

  final TerminalSessionManager manager;
  final ValueChanged<TerminalSession> onSelectSession;
  final VoidCallback onNewSession;
  final VoidCallback onToggleKeyboard;
  final ValueChanged<String>? onNewNamedSession;
  final Future<void> Function(TerminalSession session, String label)?
      onRenameSession;

  Future<void> _renameSession(
    BuildContext context,
    TerminalSession session,
  ) async {
    final controller = TextEditingController(text: session.label);
    final label = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(translate('Rename session')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: translate('Session name'),
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(translate('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(translate('OK')),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    if (label == null || label.trim().isEmpty) return;
    final callback = onRenameSession;
    if (callback != null) {
      await callback(session, label.trim());
    } else {
      manager.renameSession(session.terminalId, label);
    }
  }

  Future<void> _newNamedSession(BuildContext context) async {
    final controller = TextEditingController();
    final label = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(translate('Create named session')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: translate('Session name'),
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(translate('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(translate('OK')),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    final trimmed = label?.trim() ?? '';
    if (trimmed.isEmpty) return;
    final callback = onNewNamedSession;
    if (callback != null) {
      callback(trimmed);
    } else {
      manager.createSession(label: trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Drawer(
      key: terminalSessionDrawerKey,
      width: 240,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 120),
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SafeArea(
          child: AnimatedBuilder(
            animation: manager,
            builder: (context, _) {
              final sessions = manager.sessions;
              final selectedId = manager.selectedTerminalId;
              return Column(
                children: [
                  Expanded(
                    child: sessions.isEmpty
                        ? Center(child: Text(translate('No sessions')))
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            itemCount: sessions.length,
                            itemBuilder: (context, index) {
                              final session = sessions[index];
                              final selected = session.terminalId == selectedId;
                              return ListTile(
                                key: terminalSessionDrawerItemKey(
                                  session.terminalId,
                                ),
                                dense: true,
                                selected: selected,
                                leading: Text(
                                  '[${index + 1}]',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: selected
                                        ? Theme.of(context)
                                            .colorScheme
                                            .onSecondaryContainer
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  ),
                                ),
                                title: Text(
                                  session.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                                onTap: () => onSelectSession(session),
                                onLongPress: () => unawaited(
                                  _renameSession(context, session),
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            key: terminalSessionDrawerKeyboardButtonKey,
                            onPressed: onToggleKeyboard,
                            child: Text(
                              translate('Toggle soft keyboard'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ),
                        Expanded(
                          child: TextButton(
                            key: terminalSessionDrawerNewButtonKey,
                            onPressed: onNewSession,
                            onLongPress: () => unawaited(
                              _newNamedSession(context),
                            ),
                            child: Text(
                              translate('New session'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
