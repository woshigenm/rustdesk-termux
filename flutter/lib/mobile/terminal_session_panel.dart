import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';

import 'terminal_session_manager.dart';

const Key terminalSessionPanelKey = Key('terminal_session_panel');
const Key terminalSessionNewButtonKey = Key('terminal_session_new_button');

Key terminalSessionItemKey(int terminalId) =>
    ValueKey<String>('terminal_session_item_$terminalId');
Key terminalSessionReconnectKey(int terminalId) =>
    ValueKey<String>('terminal_session_reconnect_$terminalId');
Key terminalSessionCloseKey(int terminalId) =>
    ValueKey<String>('terminal_session_close_$terminalId');

typedef TerminalSessionActionCallback = FutureOr<void> Function(
  TerminalSession session,
);

/// Bottom-sheet style session list for mobile terminal sessions.
///
/// Optional action callbacks override the default [TerminalSessionManager]
/// behavior. When omitted, the panel selects/creates/closes/reconnects through
/// the manager, which then invokes the manager's lifecycle callbacks.
class TerminalSessionPanel extends StatelessWidget {
  const TerminalSessionPanel({
    Key? key,
    required this.manager,
    this.title,
    this.onNewSession,
    this.onSelectSession,
    this.onCloseSession,
    this.onReconnectSession,
    this.closeRemoteOnClose = true,
  }) : super(key: key);

  final TerminalSessionManager manager;
  final String? title;
  final VoidCallback? onNewSession;
  final ValueChanged<TerminalSession>? onSelectSession;
  final TerminalSessionActionCallback? onCloseSession;
  final TerminalSessionActionCallback? onReconnectSession;
  final bool closeRemoteOnClose;

  void _handleNewSession() {
    final callback = onNewSession;
    if (callback != null) {
      callback();
      return;
    }
    manager.createSession();
  }

  void _handleSelectSession(TerminalSession session) {
    final callback = onSelectSession;
    if (callback != null) {
      callback(session);
      return;
    }
    manager.selectSession(session.terminalId);
  }

  Future<void> _handleCloseSession(TerminalSession session) async {
    final callback = onCloseSession;
    if (callback != null) {
      await callback(session);
      return;
    }
    await manager.closeSession(
      session.terminalId,
      closeRemote: closeRemoteOnClose,
    );
  }

  Future<void> _handleReconnectSession(TerminalSession session) async {
    final callback = onReconnectSession;
    if (callback != null) {
      await callback(session);
      return;
    }
    await manager.reconnectSession(session.terminalId);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: manager,
      builder: (context, _) {
        final sessions = manager.sessions;
        final selectedId = manager.selectedTerminalId;
        return Material(
          key: terminalSessionPanelKey,
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.65,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(context, sessions.length),
                  const Divider(height: 1),
                  if (sessions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 24,
                      ),
                      child: Text(translate('No sessions')),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        children: [
                          for (final session in sessions)
                            _buildSessionTile(
                              context,
                              session,
                              session.terminalId == selectedId,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${title ?? translate('Terminal')} ($count)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton.icon(
            key: terminalSessionNewButtonKey,
            onPressed: _handleNewSession,
            icon: const Icon(Icons.add),
            label: Text(translate('New tab')),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionTile(
    BuildContext context,
    TerminalSession session,
    bool selected,
  ) {
    return ListTile(
      key: terminalSessionItemKey(session.terminalId),
      selected: selected,
      leading: Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        semanticLabel: selected ? translate('Selected') : null,
      ),
      title: Text(
        session.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text('#${session.terminalId}'),
      onTap: () => _handleSelectSession(session),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: terminalSessionReconnectKey(session.terminalId),
            tooltip: translate('Reconnect'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_handleReconnectSession(session)),
          ),
          IconButton(
            key: terminalSessionCloseKey(session.terminalId),
            tooltip: translate('Close'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close),
            onPressed: () => unawaited(_handleCloseSession(session)),
          ),
        ],
      ),
    );
  }
}

Future<T?> showTerminalSessionPanel<T>(
  BuildContext context, {
  required TerminalSessionManager manager,
  String? title,
  VoidCallback? onNewSession,
  ValueChanged<TerminalSession>? onSelectSession,
  TerminalSessionActionCallback? onCloseSession,
  TerminalSessionActionCallback? onReconnectSession,
  bool closeRemoteOnClose = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => TerminalSessionPanel(
      manager: manager,
      title: title,
      onNewSession: onNewSession,
      onSelectSession: onSelectSession,
      onCloseSession: onCloseSession,
      onReconnectSession: onReconnectSession,
      closeRemoteOnClose: closeRemoteOnClose,
    ),
  );
}
