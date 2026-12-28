import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';

import '../../desktop/pages/terminal_connection_manager.dart';
import '../terminal_session_drawer.dart';
import '../terminal_session_manager.dart';
import 'terminal_page.dart';

/// Mobile terminal host that keeps one [TerminalPage] alive per terminal
/// session in an [IndexedStack], so switching sessions preserves each xterm
/// buffer while sharing the peer's single terminal connection.
class MobileTerminalHostPage extends StatefulWidget {
  const MobileTerminalHostPage({
    Key? key,
    required this.id,
    required this.password,
    required this.isSharedPassword,
    this.forceRelay,
    this.connToken,
    this.loginMethod = '',
  }) : super(key: key);

  final String id;
  final String loginMethod;
  final String? password;
  final bool? forceRelay;
  final bool? isSharedPassword;
  final String? connToken;

  @override
  State<MobileTerminalHostPage> createState() => _MobileTerminalHostPageState();
}

class _MobileTerminalHostPageState extends State<MobileTerminalHostPage> {
  late final TerminalSessionManager _sessionManager;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _wakelockKey = UniqueKey();
  final _keyboardToggles = <int, VoidCallback>{};
  bool _terminalVolumeKeysEnabled = false;
  bool _hasSelection = false;

  @override
  void initState() {
    super.initState();
    _sessionManager = TerminalSessionManager(
      peerId: widget.id,
      initialTerminalIds: const [0],
      labelBuilder: (id) => '${translate('Terminal')} ${id + 1}',
      onSessionClose: _handleSessionClose,
      onSessionReconnect: _handleSessionReconnect,
    );
    _terminalVolumeKeysEnabled = isAndroid &&
        mainGetLocalBoolOptionSync(kOptionEnableTerminalVolumeKeys);
    WakelockManager.enable(_wakelockKey);
    if (isAndroid) {
      unawaited(gFFI.invokeMethod(
        'set_terminal_volume_keys',
        _terminalVolumeKeysEnabled,
      ));
    }
  }

  @override
  void dispose() {
    if (isAndroid) {
      unawaited(gFFI.invokeMethod('set_terminal_volume_keys', false));
    }
    WakelockManager.disable(_wakelockKey);
    _sessionManager.dispose();
    super.dispose();
  }

  Future<void> _handleSessionClose(
    TerminalSession session,
    bool closeRemote,
  ) async {
    _keyboardToggles.remove(session.terminalId);
    final ffi = TerminalConnectionManager.getExistingConnection(widget.id);
    final model = ffi?.terminalModels[session.terminalId];
    if (closeRemote && model != null) {
      try {
        await model.closeTerminal();
      } catch (error) {
        debugPrint(
          '[MobileTerminalHostPage] Failed to close terminal '
          '${session.terminalId}: $error',
        );
      }
    }
    if (_sessionManager.isEmpty && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeConnection(id: widget.id);
      });
    }
  }

  Future<void> _handleSessionReconnect(TerminalSession session) async {
    final ffi = TerminalConnectionManager.getExistingConnection(widget.id);
    final model = ffi?.terminalModels[session.terminalId];
    if (model != null) {
      await model.openTerminal(force: true);
    }
  }

  void _handleShellClosed(int terminalId) {
    if (!mounted) return;
    unawaited(_sessionManager.closeSession(terminalId, closeRemote: false));
  }

  void _handlePersistentSessions(List<int> ids) {
    if (!mounted) return;
    final toRestore = persistentSessionIdsToRestore(
      persistentSessions: ids,
      existingTerminalIds:
          _sessionManager.sessions.map((session) => session.terminalId),
    );
    if (toRestore.isNotEmpty) {
      _sessionManager.restoreSessions(toRestore);
    }
  }

  Future<void> _handleBackPressed() async {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
      return;
    }
    final ffi = TerminalConnectionManager.getExistingConnection(widget.id);
    if (ffi != null) {
      clientClose(ffi.sessionId, ffi);
    } else {
      closeConnection(id: widget.id);
    }
  }

  void _toggleSessionDrawer() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold == null) return;
    if (scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    } else {
      scaffold.openDrawer();
    }
  }

  void _selectFromDrawer(TerminalSession session) {
    _scaffoldKey.currentState?.closeDrawer();
    _sessionManager.selectSession(session.terminalId);
  }

  void _newSessionFromDrawer() {
    _scaffoldKey.currentState?.closeDrawer();
    _sessionManager.createSession();
  }

  void _handleSelectionChanged(bool hasSelection) {
    if (!mounted || _hasSelection == hasSelection) return;
    setState(() => _hasSelection = hasSelection);
  }

  void _newNamedSessionFromDrawer(String label) {
    _scaffoldKey.currentState?.closeDrawer();
    _sessionManager.createSession(label: label);
  }

  void _toggleKeyboardFromDrawer() {
    _scaffoldKey.currentState?.closeDrawer();
    final selectedId = _sessionManager.selectedTerminalId;
    final toggle = selectedId == null ? null : _keyboardToggles[selectedId];
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      if (toggle != null) {
        toggle();
        return;
      }
      final visible = MediaQuery.viewInsetsOf(context).bottom > 0;
      if (visible) {
        unawaited(
            SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
      } else {
        unawaited(
            SystemChannels.textInput.invokeMethod<void>('TextInput.show'));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _sessionManager,
      builder: (context, _) {
        final sessions = _sessionManager.sessions;
        final selectedId = _sessionManager.selectedTerminalId ??
            sessions.firstOrNull?.terminalId;
        final connectionAlreadyExists =
            TerminalConnectionManager.getExistingConnection(widget.id) != null;
        var selectedIndex = sessions.indexWhere(
          (session) => session.terminalId == selectedId,
        );
        if (selectedIndex < 0) selectedIndex = 0;
        return Scaffold(
          key: _scaffoldKey,
          resizeToAvoidBottomInset: false,
          drawerEnableOpenDragGesture: !_hasSelection,
          drawer: TerminalSessionDrawer(
            manager: _sessionManager,
            onSelectSession: _selectFromDrawer,
            onNewSession: _newSessionFromDrawer,
            onNewNamedSession: _newNamedSessionFromDrawer,
            onToggleKeyboard: _toggleKeyboardFromDrawer,
          ),
          body: sessions.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(translate('No sessions')),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: () => _sessionManager.createSession(),
                        icon: const Icon(Icons.add),
                        label: Text(translate('New tab')),
                      ),
                    ],
                  ),
                )
              : IndexedStack(
                  index: selectedIndex,
                  sizing: StackFit.expand,
                  children: [
                    for (final session in sessions)
                      TerminalPage(
                        key: ValueKey('terminal_session_${session.terminalId}'),
                        id: widget.id,
                        loginMethod: widget.loginMethod,
                        password: widget.password,
                        isSharedPassword: widget.isSharedPassword,
                        forceRelay: widget.forceRelay,
                        connToken: widget.connToken,
                        terminalId: session.terminalId,
                        isActive: session.terminalId == selectedId,
                        embedded: true,
                        manageWakelock: false,
                        manageVolumeKeys: false,
                        autoReady: connectionAlreadyExists,
                        onKeyboardToggleRegistered: (terminalId, toggle) {
                          _keyboardToggles[terminalId] = toggle;
                        },
                        onSessionClosed: () =>
                            _handleShellClosed(session.terminalId),
                        onBackPressed: _handleBackPressed,
                        onOpenSessions: _toggleSessionDrawer,
                        onPersistentSessions: _handlePersistentSessions,
                        onSelectionChanged: _handleSelectionChanged,
                      ),
                  ],
                ),
        );
      },
    );
  }
}
