import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/models/input_modifier_utils.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/terminal_copy_shortcut.dart';
import 'package:flutter_hbb/models/terminal_model.dart';
import 'package:flutter_hbb/models/terminal_mouse_handler.dart';
import 'package:flutter_hbb/mobile/terminal_enhancements.dart';
import 'package:flutter_hbb/mobile/terminal_extra_keys.dart';
import 'package:flutter_hbb/mobile/terminal_extra_key_button.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';
import 'package:flutter_hbb/mobile/terminal_pinch_zoom.dart';
import 'package:flutter_hbb/mobile/terminal_selection_handles.dart';
import 'package:flutter_hbb/mobile/terminal_selection_toolbar.dart';
import 'package:flutter_hbb/mobile/terminal_theme_presets.dart';
import 'package:flutter_hbb/mobile/terminal_url_detector.dart';
import 'package:flutter_hbb/web/dummy.dart'
    if (dart.library.html) 'package:flutter_hbb/web/terminal_font.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xterm/xterm.dart';
import '../../desktop/pages/terminal_connection_manager.dart';
import '../../consts.dart';

const _terminalBackgroundOpacity = 1.0;

Widget _buildTerminalViewForPlatform({
  required bool reportMouseInput,
  required bool reportTouchInput,
  required Terminal terminal,
  required TerminalController controller,
  required TerminalStyle textStyle,
  required TerminalTheme theme,
  required EdgeInsets padding,
  required bool deleteDetection,
  required Map<ShortcutActivator, Intent>? shortcuts,
  required FocusOnKeyEventCallback onKeyEvent,
  required void Function(TapDownDetails, CellOffset) onSecondaryTapDown,
  required GlobalKey<TerminalViewState> viewKey,
  required FocusNode focusNode,
  required bool autofocus,
}) {
  if (reportMouseInput || reportTouchInput) {
    return TerminalMouseInteraction(
      terminal,
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      textStyle: textStyle,
      theme: theme,
      deleteDetection: deleteDetection,
      reportTouchInput: reportTouchInput,
      shortcuts: shortcuts,
      onKeyEvent: onKeyEvent,
      backgroundOpacity: _terminalBackgroundOpacity,
      padding: padding,
      onSecondaryTapDown: onSecondaryTapDown,
      viewKey: viewKey,
    );
  }
  return TerminalView(
    terminal,
    key: viewKey,
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    textStyle: textStyle,
    theme: theme,
    deleteDetection: deleteDetection,
    shortcuts: shortcuts,
    onKeyEvent: onKeyEvent,
    backgroundOpacity: _terminalBackgroundOpacity,
    padding: padding,
    onSecondaryTapDown: onSecondaryTapDown,
  );
}

class TerminalPage extends StatefulWidget {
  const TerminalPage({
    Key? key,
    required this.id,
    required this.password,
    required this.isSharedPassword,
    this.forceRelay,
    this.connToken,
    this.loginMethod = '',
    this.terminalId = 0,
    this.isActive = true,
    this.embedded = false,
    this.manageWakelock = true,
    this.manageVolumeKeys = true,
    this.autoReady = false,
    this.onSessionClosed,
    this.onBackPressed,
    this.onOpenSessions,
    this.onPersistentSessions,
    this.onKeyboardToggleRegistered,
    this.onSelectionChanged,
  }) : super(key: key);
  final String id;
  final String loginMethod;
  final String? password;
  final bool? forceRelay;
  final bool? isSharedPassword;
  final String? connToken;
  final int terminalId;
  final bool isActive;
  final bool embedded;
  final bool manageWakelock;
  final bool manageVolumeKeys;
  final bool autoReady;
  final VoidCallback? onSessionClosed;
  final Future<void> Function()? onBackPressed;
  final VoidCallback? onOpenSessions;
  final ValueChanged<List<int>>? onPersistentSessions;
  final void Function(int terminalId, VoidCallback toggle)?
      onKeyboardToggleRegistered;
  final ValueChanged<bool>? onSelectionChanged;

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  bool get _canConfigureTerminalClipboardPermission =>
      canConfigureTerminalClipboardPermission(
        settingsDisabled: bind.isDisableSettings(),
        optionFixed: isOptionFixed(kOptionAllowTerminalClipboardWrite),
      );
  bool get _canHandleTerminalClipboardWriteRequest =>
      canHandleTerminalClipboardWriteRequest(
        localOption: bind.mainGetLocalOption(
          key: kOptionAllowTerminalClipboardWrite,
        ),
        canConfigurePermission: _canConfigureTerminalClipboardPermission,
      );

  late FFI _ffi;
  late TerminalModel _terminalModel;
  double? _cellHeight;
  double _lastImeBottomInset = 0;
  bool _extraKeysBarVisible = false;
  late bool _showTerminalExtraKeys;
  // Ctrl lock state for virtual keyboard: active key presses are mapped to control codes
  bool _ctrlLocked = false;
  bool _altLocked = false;
  bool _ctrlPinned = false;
  bool _altPinned = false;
  bool _shiftLocked = false;
  bool _shiftPinned = false;
  bool _fnLocked = false;
  bool _fnPinned = false;
  bool _terminalUserScrolling = false;
  bool _scrollRestoreScheduled = false;
  final _pinchZoom = TerminalPinchZoomState();
  // Termux-style volume key modifiers (hold Volume Down = Ctrl, Volume Up = Alt).
  bool _volumeCtrlDown = false;
  bool _volumeAltDown = false;
  bool _terminalVolumeKeysEnabled = false;
  late TerminalBellMode _terminalBellMode;
  late double _terminalFontSize;
  late TerminalTheme _terminalTheme;
  late List<List<TerminalExtraKeySpec>> _extraKeyRows;
  final _terminalViewKey = GlobalKey<TerminalViewState>();
  final _focusNode = FocusNode(debugLabel: 'TerminalPage');
  final _wakelockKey = UniqueKey();
  Timer? _extraKeysRevealTimer;
  bool _extraKeysHiddenByImeTransition = false;
  bool _lastSelectionActive = false;
  final _bellThrottle = TerminalBellThrottle();
  final _autoScrollLock = TerminalAutoScrollLock();
  // For iOS edge swipe gesture
  double _swipeStartX = 0;
  double _swipeCurrentX = 0;
  ScaffoldFeatureController<MaterialBanner, MaterialBannerClosedReason>?
      _terminalClipboardNoticeController;
  final _terminalClipboardNotice = TerminalClipboardNoticeCoordinator<int>();

  // For web only.
  // 'monospace' does not work on web, use Google Fonts, `??` is only for null safety.
  final String _robotoMonoFontFamily = isWeb
      ? (GoogleFonts.robotoMono().fontFamily ?? 'monospace')
      : 'monospace';

  SessionID get sessionId => _ffi.sessionId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (isWeb) {
      loadLocalTerminalFontIfNeeded();
    }

    debugPrint(
        '[TerminalPage] Initializing terminal ${widget.terminalId} for peer ${widget.id}');

    // Use shared FFI instance from connection manager
    _ffi = TerminalConnectionManager.getConnection(
      peerId: widget.id,
      loginMethod: widget.loginMethod,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay,
      connToken: widget.connToken,
    );

    // Create terminal model with specific terminal ID
    _terminalModel = TerminalModel(_ffi, widget.terminalId);
    if (_canHandleTerminalClipboardWriteRequest) {
      _terminalModel.onClipboardWriteBlocked =
          _handleTerminalClipboardWriteBlocked;
      _terminalModel.onClipboardWriteSucceeded =
          _handleTerminalClipboardWriteSucceeded;
    }
    debugPrint(
        '[TerminalPage] Terminal model created for terminal ${widget.terminalId}');

    _terminalModel.onResizeExternal = (w, h, pw, ph) {
      final nextCellHeight = ph * 1.0;
      if (_cellHeight == nextCellHeight) return;
      _cellHeight = nextCellHeight;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    };

    // Register this terminal model with FFI for event routing
    _ffi.registerTerminalModel(widget.terminalId, _terminalModel);

    if (widget.onPersistentSessions != null) {
      _terminalModel.onPersistentSessions = widget.onPersistentSessions;
    }

    // Auto-close the session/connection when the shell exits.
    _terminalModel.onClosed = () {
      if (!mounted) return;
      if (widget.onSessionClosed != null) {
        widget.onSessionClosed!();
      } else {
        closeConnection(id: widget.id);
      }
    };

    // Web desktop users have full hardware keyboard access, so the on-screen
    // terminal extra keys bar is unnecessary and disabled.
    _showTerminalExtraKeys = !isWebDesktop &&
        mainGetLocalBoolOptionSync(kOptionEnableShowTerminalExtraKeys);
    _terminalBellMode = parseTerminalBellMode(
      bind.mainGetLocalOption(key: kOptionEnableTerminalBell),
    );
    _extraKeyRows = defaultTerminalExtraKeyRows();
    final extraKeysOption =
        bind.mainGetLocalOption(key: kOptionTerminalExtraKeys);
    if (extraKeysOption.isNotEmpty) {
      try {
        _extraKeyRows = TerminalExtraKeysConfig.parse(extraKeysOption);
      } catch (error) {
        debugPrint('[TerminalPage] Invalid terminal extra keys: $error');
      }
    }
    _terminalVolumeKeysEnabled = isAndroid &&
        mainGetLocalBoolOptionSync(kOptionEnableTerminalVolumeKeys);
    _terminalFontSize = parseTerminalFontSize(
          bind.mainGetLocalOption(key: kOptionTerminalFontSize),
        ) ??
        (isWeb ? 14.0 : defaultTerminalFontSize);
    _terminalTheme = readTerminalTheme();
    widget.onKeyboardToggleRegistered?.call(
      widget.terminalId,
      _toggleTerminalSoftKeyboard,
    );
    _terminalModel.onBell = _handleTerminalBell;
    _terminalModel.terminal.addListener(_handleTerminalActivityForScrollLock);
    if (widget.manageWakelock) {
      WakelockManager.enable(_wakelockKey);
    }
    if (isAndroid && widget.manageVolumeKeys) {
      unawaited(gFFI.invokeMethod(
        'set_terminal_volume_keys',
        _terminalVolumeKeysEnabled,
      ));
    }
    if (_terminalVolumeKeysEnabled && widget.isActive) {
      TerminalVolumeKeyEvents.setHandler(_handleTerminalVolumeKeyEvent);
    }
    _terminalModel.isCtrlLocked =
        () => _ctrlLocked || _ctrlPinned || _volumeCtrlDown;
    _terminalModel.clearCtrlLock = () {
      if (_ctrlLocked) setState(() => _ctrlLocked = false);
    };
    _terminalModel.isAltLocked =
        () => _altLocked || _altPinned || _volumeAltDown;
    _terminalModel.clearAltLock = () {
      if (_altLocked) setState(() => _altLocked = false);
    };
    _terminalModel.isShiftLocked = () => _shiftLocked || _shiftPinned;
    _terminalModel.clearShiftLock = () {
      if (_shiftLocked) setState(() => _shiftLocked = false);
    };
    _terminalModel.mapFnInput = (data) {
      if (!(_fnLocked || _fnPinned) || data.length != 1) return null;
      final mapped = mapTerminalFnKey(data);
      if (mapped == null || mapped == 'DRAWER') return null;
      return terminalKeyData(mapped);
    };
    _terminalModel.clearFnLock = _clearFnOneShot;
    _terminalModel.terminalController.addListener(_handleSelectionChanged);
    // Initialize terminal connection. Secondary sessions reuse an already
    // connected FFI, so peer_info/onReady will not fire again for them; open
    // them explicitly instead of showing a loading dialog that never closes.
    if (widget.autoReady) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _terminalModel.onReady();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ffi.dialogManager
            .showLoading(translate('Connecting...'), onCancel: closeConnection);
      });
    }
    _ffi.ffiModel.updateEventListener(_ffi.sessionId, widget.id);
  }

  void _handleTerminalClipboardWriteBlocked(String clipboardText) {
    if (!mounted) return;
    final option = bind.mainGetLocalOption(
      key: kOptionAllowTerminalClipboardWrite,
    );
    final request = _terminalClipboardNotice.recordBlocked(
      source: widget.terminalId,
      text: clipboardText,
      option: option,
      canWrite: (_) => _canWriteTerminalClipboard,
    );
    if (request != null) _showTerminalClipboardNotice(request);
  }

  void _showTerminalClipboardNotice(
    TerminalClipboardNoticeRequest<int> request,
  ) {
    final controller = ScaffoldMessenger.of(context).showMaterialBanner(
      MaterialBanner(
        leading: const Icon(Icons.content_copy_outlined),
        content: Text(translate(kTerminalClipboardNoticeMessageKey)),
        actions: [
          AnimatedBuilder(
            animation: _terminalClipboardNotice,
            builder: (_, __) => TextButton(
              onPressed: _terminalClipboardNotice.canClaimAction
                  ? _handleTerminalClipboardNegativeAction
                  : null,
              child: Text(translate(request.negativeActionKey)),
            ),
          ),
          AnimatedBuilder(
            animation: _terminalClipboardNotice,
            builder: (_, __) => TextButton(
              onPressed: _terminalClipboardNotice.canClaimAction
                  ? _handleTerminalClipboardPositiveAction
                  : null,
              child: Text(translate(request.actionKey)),
            ),
          ),
        ],
      ),
    );
    _terminalClipboardNoticeController = controller;
    unawaited(controller.closed.then<void>((_) {
      if (identical(_terminalClipboardNoticeController, controller)) {
        _terminalClipboardNoticeController = null;
        _terminalClipboardNotice.noticeClosed();
      }
    }));
  }

  void _handleTerminalClipboardNegativeAction() {
    final request = _terminalClipboardNotice.claimCurrentAction();
    if (request == null) return;
    if (request.persistAllowed) {
      unawaited(_declineTerminalClipboardWrite());
    } else {
      _closeTerminalClipboardNotice();
    }
  }

  void _handleTerminalClipboardPositiveAction() {
    final request = _terminalClipboardNotice.claimCurrentAction();
    if (request == null) return;
    unawaited(_completeTerminalClipboardWrite(request));
  }

  bool get _canWriteTerminalClipboard =>
      _canHandleTerminalClipboardWriteRequest &&
      !_ffi.closed &&
      _ffi.ffiModel.permissions['clipboard'] != false;

  void _handleTerminalClipboardWriteSucceeded(String _) {
    _closeTerminalClipboardNotice();
  }

  Future<void> _declineTerminalClipboardWrite() async {
    try {
      await bind.mainSetLocalOption(
        key: kOptionAllowTerminalClipboardWrite,
        value: kTerminalClipboardWriteDenied,
      );
    } catch (error) {
      debugPrint(
          '[TerminalPage] Failed to save terminal clipboard permission: $error');
      return;
    } finally {
      _terminalClipboardNotice.releaseAction();
    }
    _closeTerminalClipboardNotice();
  }

  Future<void> _completeTerminalClipboardWrite(
    TerminalClipboardNoticeRequest<int> request,
  ) async {
    var completed = false;
    try {
      completed = await completeTerminalClipboardWrite(
        clipboardText: request.text,
        canWrite: () => _canWriteTerminalClipboard,
        writeClipboard: writeTerminalClipboard,
        persistAllowed: request.persistAllowed
            ? () => bind.mainSetLocalOption(
                  key: kOptionAllowTerminalClipboardWrite,
                  value: kTerminalClipboardWriteAllowed,
                )
            : null,
      );
    } catch (error) {
      debugPrint(
          '[TerminalPage] Failed to complete terminal clipboard write: $error');
    } finally {
      _terminalClipboardNotice.releaseAction();
    }
    if (!completed) return;
    _closeTerminalClipboardNotice();
  }

  void _closeTerminalClipboardNotice() {
    if (!_terminalClipboardNotice.beginClose()) return;
    final controller = _terminalClipboardNoticeController;
    if (controller == null) {
      debugPrint('[TerminalPage] Clipboard notice controller is missing');
      _terminalClipboardNotice.noticeClosed();
      return;
    }
    controller.close();
  }

  void _handleTerminalVolumeKeyEvent(TerminalVolumeKeyEvent event) {
    if (!mounted) return;
    switch (event.modifier) {
      case TerminalVolumeModifier.ctrl:
        if (_volumeCtrlDown == event.pressed) return;
        setState(() => _volumeCtrlDown = event.pressed);
        break;
      case TerminalVolumeModifier.alt:
        if (_volumeAltDown == event.pressed) return;
        setState(() => _volumeAltDown = event.pressed);
        break;
    }
  }

  void _handleTerminalBell() {
    if (!mounted || _terminalBellMode == TerminalBellMode.ignore) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (!_bellThrottle.shouldRing()) return;
    unawaited(playTerminalBell(
      mode: _terminalBellMode,
      vibrate: HapticFeedback.vibrate,
    ));
  }

  ScrollPosition? _terminalScrollPosition() {
    final root = _terminalViewKey.currentContext;
    if (root == null) return null;
    ScrollPosition? result;
    void visit(Element element) {
      if (result != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        try {
          final position = state.position;
          if (position.hasContentDimensions &&
              position.maxScrollExtent.isFinite) {
            result = position;
            return;
          }
        } catch (_) {
          // The Scrollable may not have attached its position yet.
        }
      }
      element.visitChildren(visit);
    }

    root.visitChildElements(visit);
    return result;
  }

  void _handleTerminalActivityForScrollLock() {
    if (!_autoScrollLock.locked) return;
    _scheduleLockedScrollRestore();
  }

  void _scheduleLockedScrollRestore() {
    if (_scrollRestoreScheduled) return;
    _scrollRestoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollRestoreScheduled = false;
      if (!mounted || !_autoScrollLock.locked) return;
      final position = _terminalScrollPosition();
      if (position == null || !position.hasViewportDimension) return;
      final target = _autoScrollLock.offsetToRestore(position.maxScrollExtent);
      if (target == null) return;
      if ((position.pixels - target).abs() > 0.5) {
        position.jumpTo(target);
      }
    });
  }

  void _scrollTerminalToBottom() {
    final position = _terminalScrollPosition();
    if (position != null && position.hasContentDimensions) {
      position.jumpTo(position.maxScrollExtent);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final delayed = _terminalScrollPosition();
      if (delayed != null && delayed.hasContentDimensions) {
        delayed.jumpTo(delayed.maxScrollExtent);
      }
    });
  }

  void _toggleTerminalAutoScrollLock() {
    final position = _terminalScrollPosition();
    final locked = _autoScrollLock.toggle(position?.pixels);
    _terminalUserScrolling = false;
    if (!locked) {
      _scrollTerminalToBottom();
    }
  }

  bool _handleTerminalScrollNotification(ScrollNotification notification) {
    if (!_autoScrollLock.locked) return false;
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) _terminalUserScrolling = true;
    } else if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      if (notification.dragDetails != null || _terminalUserScrolling) {
        _autoScrollLock.updateOffset(metrics.pixels);
      } else {
        final saved = _autoScrollLock.savedOffset;
        if (saved != null && metrics.pixels < saved) {
          _autoScrollLock.updateOffset(metrics.pixels);
        } else {
          final target =
              _autoScrollLock.offsetToRestore(metrics.maxScrollExtent);
          if (target != null && (metrics.pixels - target).abs() > 0.5) {
            _scheduleLockedScrollRestore();
          }
        }
      }
    } else if (notification is ScrollEndNotification) {
      _terminalUserScrolling = false;
    }
    return false;
  }

  void _toggleTerminalSoftKeyboard() {
    final visible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final action = terminalSoftKeyboardAction(visible: visible);
    final viewState = _terminalViewKey.currentState;
    if (action == TerminalSoftKeyboardAction.hide) {
      viewState?.closeKeyboard();
      unawaited(SystemChannels.textInput.invokeMethod<void>(
        'TextInput.hide',
      ));
      return;
    }
    if (viewState != null) {
      viewState.requestKeyboard();
    } else {
      unawaited(SystemChannels.textInput.invokeMethod<void>(
        'TextInput.show',
      ));
    }
  }

  Future<void> _openTerminalUrl(Uri uri) async {
    if (!isAllowedOpenUrl(uri)) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (launched && mounted) {
      _terminalModel.terminalController.clearSelection();
    }
  }

  Future<void> _copySelectionText(String text) async {
    if (text.isEmpty) return;
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _terminalModel.terminalController.clearSelection();
  }

  Future<void> _copyCurrentSelection() async {
    final selection = _terminalModel.terminalController.selection;
    final String text;
    if (selection != null) {
      text = _terminalModel.terminal.buffer.getText(selection);
    } else {
      final buffer = _terminalModel.terminal.buffer;
      final line = buffer.absoluteCursorY;
      text = buffer
          .getText(BufferRangeLine(
            CellOffset(0, line),
            CellOffset(buffer.viewWidth, line),
          ))
          .trimRight();
    }
    await _copySelectionText(text);
  }

  void _handleTerminalPinchScale(double scaleDelta) {
    final delta = _pinchZoom.update(scaleDelta);
    if (delta != null && mounted) _changeTerminalFontSize(delta);
  }

  void _changeTerminalFontSize(double delta) {
    final next = clampTerminalFontSize(_terminalFontSize + delta);
    if (next == _terminalFontSize) return;
    setState(() => _terminalFontSize = next);
    unawaited(bind.mainSetLocalOption(
      key: kOptionTerminalFontSize,
      value: next.toString(),
    ));
  }

  void _handleSelectionChanged() {
    if (!mounted || !widget.isActive) return;
    final active = _terminalModel.terminalController.selection != null;
    if (active != _lastSelectionActive) {
      _lastSelectionActive = active;
      widget.onSelectionChanged?.call(active);
    }
  }

  @override
  void didUpdateWidget(TerminalPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (!widget.isActive) {
        _terminalViewKey.currentState?.closeKeyboard();
        if (_lastSelectionActive) {
          _lastSelectionActive = false;
          widget.onSelectionChanged?.call(false);
        }
      } else {
        _lastSelectionActive =
            _terminalModel.terminalController.selection != null;
        widget.onSelectionChanged?.call(_lastSelectionActive);
        final shouldShowKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !widget.isActive) return;
          if (shouldShowKeyboard) {
            _terminalViewKey.currentState?.requestKeyboard();
          } else {
            _focusNode.requestFocus();
          }
        });
      }
      if (_terminalVolumeKeysEnabled) {
        if (widget.isActive) {
          TerminalVolumeKeyEvents.setHandler(_handleTerminalVolumeKeyEvent);
        } else {
          TerminalVolumeKeyEvents.clearHandler(_handleTerminalVolumeKeyEvent);
        }
      }
      if (widget.isActive) {
        final nextFontSize = parseTerminalFontSize(
              bind.mainGetLocalOption(key: kOptionTerminalFontSize),
            ) ??
            (isWeb ? 14.0 : defaultTerminalFontSize);
        final nextTheme = readTerminalTheme();
        if (nextFontSize != _terminalFontSize ||
            !identical(nextTheme, _terminalTheme)) {
          setState(() {
            _terminalFontSize = nextFontSize;
            _terminalTheme = nextTheme;
          });
        }
      }
    }
  }

  @override
  void dispose() {
    if (_terminalVolumeKeysEnabled) {
      TerminalVolumeKeyEvents.clearHandler(_handleTerminalVolumeKeyEvent);
      if (widget.manageVolumeKeys) {
        unawaited(gFFI.invokeMethod('set_terminal_volume_keys', false));
      }
    }
    if (widget.manageWakelock) {
      WakelockManager.disable(_wakelockKey);
    }
    _bellThrottle.reset();
    _pinchZoom.reset();
    _terminalModel.terminal
        .removeListener(_handleTerminalActivityForScrollLock);
    _terminalModel.terminalController.removeListener(_handleSelectionChanged);
    _extraKeysRevealTimer?.cancel();
    _focusNode.dispose();
    // Unregister terminal model from FFI
    _ffi.unregisterTerminalModel(widget.terminalId);
    _terminalModel.dispose();
    _terminalClipboardNotice.clear();
    _terminalClipboardNoticeController?.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
    TerminalConnectionManager.releaseConnection(widget.id);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_terminalVolumeKeysEnabled && widget.manageVolumeKeys) {
        unawaited(gFFI.invokeMethod('set_terminal_volume_keys', true));
      }
      return;
    }
    if (_terminalVolumeKeysEnabled && widget.manageVolumeKeys) {
      unawaited(gFFI.invokeMethod('set_terminal_volume_keys', false));
    }
    if (!_volumeCtrlDown && !_volumeAltDown) return;
    if (mounted) {
      setState(() {
        _volumeCtrlDown = false;
        _volumeAltDown = false;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    if (!_showTerminalExtraKeys || bottomInset <= 0) {
      _extraKeysBarVisible = false;
      _extraKeysHiddenByImeTransition = false;
      _extraKeysRevealTimer?.cancel();
    } else if (_lastImeBottomInset <= 0 ||
        bottomInset > _lastImeBottomInset + 0.5) {
      _extraKeysBarVisible = true;
      _extraKeysHiddenByImeTransition = false;
      _extraKeysRevealTimer?.cancel();
    } else if (bottomInset < _lastImeBottomInset * 0.7) {
      // Hide when the IME is clearly collapsing, but ignore small height
      // changes while it is open. If the keyboard is still open after the
      // transition settles (rotation, shorter keyboard layout), show again.
      _extraKeysBarVisible = false;
      _extraKeysHiddenByImeTransition = true;
      _extraKeysRevealTimer?.cancel();
      final settledInset = bottomInset;
      _extraKeysRevealTimer = Timer(const Duration(milliseconds: 250), () {
        if (!mounted || !_showTerminalExtraKeys) return;
        final current = MediaQuery.viewInsetsOf(context).bottom;
        if (_extraKeysHiddenByImeTransition &&
            current > 0 &&
            (current - settledInset).abs() < 1) {
          setState(() {
            _extraKeysBarVisible = true;
            _extraKeysHiddenByImeTransition = false;
          });
        }
      });
    }
    _lastImeBottomInset = bottomInset;
  }

  double get _extraKeysBarHeight => _extraKeyRows.fold(
        0.0,
        (height, row) => height + terminalKeyboardKeyHeight + 1,
      );

  EdgeInsets _calculatePadding(double heightPx, double sysKeyboardHeight) {
    if (_cellHeight == null) {
      return const EdgeInsets.symmetric(horizontal: 5.0, vertical: 2.0);
    }
    final extraKeysHeight = _extraKeysBarVisible ? _extraKeysBarHeight : 0.0;
    final realHeight = heightPx - sysKeyboardHeight - extraKeysHeight;
    final rows = (realHeight / _cellHeight!).floor();
    final extraSpace = realHeight - rows * _cellHeight!;
    final topBottom = max(0.0, extraSpace / 2.0);
    return EdgeInsets.only(
        left: 5.0,
        right: 5.0,
        top: topBottom,
        bottom: topBottom + sysKeyboardHeight + extraKeysHeight);
  }

  /// Pastes clipboard text through TerminalModel so keyboard-only modifiers and
  /// mobile Enter normalization never alter clipboard data.
  Future<void> _pasteClipboardText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || !mounted) return;

    await _terminalModel.pasteText(text);
    if (mounted) {
      _terminalModel.terminalController.clearSelection();
    }
  }

  KeyEventResult _handleTerminalKeyEvent(FocusNode _, KeyEvent event) {
    final hardwareKeyboard = HardwareKeyboard.instance;
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final action = terminalHardwareShortcut(
        event.logicalKey,
        ctrl: hardwareKeyboard.isControlPressed,
        alt: hardwareKeyboard.isAltPressed,
        meta: hardwareKeyboard.isMetaPressed,
      );
      if (action == TerminalHardwareAction.zoomIn) {
        _changeTerminalFontSize(terminalFontSizeStep);
        return KeyEventResult.handled;
      }
      if (action == TerminalHardwareAction.zoomOut) {
        _changeTerminalFontSize(-terminalFontSizeStep);
        return KeyEventResult.handled;
      }
      if (action == TerminalHardwareAction.paste) {
        unawaited(_pasteClipboardText());
        return KeyEventResult.handled;
      }
      if (action == TerminalHardwareAction.toggleKeyboard) {
        _toggleTerminalSoftKeyboard();
        return KeyEventResult.handled;
      }
    }
    final shouldPaste = shouldHandleTerminalPasteShortcut(
      platform: defaultTargetPlatform,
      logicalKey: event.logicalKey,
      isKeyDown: event is KeyDownEvent,
      isKeyRepeat: event is KeyRepeatEvent,
      controlPressed: hardwareKeyboard.isControlPressed,
      metaPressed: hardwareKeyboard.isMetaPressed,
      altPressed: hardwareKeyboard.isAltPressed,
      shiftPressed: hardwareKeyboard.isShiftPressed,
      modifierLockActive: _ctrlLocked || _altLocked,
    );
    if (!shouldPaste) return KeyEventResult.ignored;

    // Only locked virtual modifiers need interception. Without a lock, keep
    // xterm's default hardware paste behavior, including bracketed paste mode.
    unawaited(_pasteClipboardText());
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.embedded) {
      if (!widget.isActive) return buildBody();
      return WillPopScope(
        onWillPop: () async {
          if (_terminalModel.terminalController.selection != null) {
            _terminalModel.terminalController.clearSelection();
            return false;
          }
          await widget.onBackPressed?.call();
          return false;
        },
        child: buildBody(),
      );
    }
    return WillPopScope(
      onWillPop: () async {
        if (_terminalModel.terminalController.selection != null) {
          _terminalModel.terminalController.clearSelection();
          return false;
        }
        clientClose(sessionId, _ffi);
        return false; // Prevent default back behavior
      },
      child: buildBody(),
    );
  }

  Widget buildBody() {
    final sysKeyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final scaffold = Scaffold(
      resizeToAvoidBottomInset:
          false, // Disable automatic layout adjustment; manually control UI updates to prevent flickering when the keyboard shows/hides
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              top: true,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final heightPx = constraints.maxHeight;
                  final terminalView = NotificationListener<ScrollNotification>(
                    onNotification: _handleTerminalScrollNotification,
                    child: _buildTerminalViewForPlatform(
                      reportMouseInput: isWebDesktop || isAndroid,
                      reportTouchInput: isIOS,
                      terminal: _terminalModel.terminal,
                      controller: _terminalModel.terminalController,
                      textStyle: _getTerminalStyle(),
                      theme: _terminalTheme,
                      // The following comment is from xterm.dart source code:
                      // Workaround to detect delete key for platforms and IMEs that do not
                      // emit a hardware delete event. Preferred on mobile platforms. [false] by
                      // default.
                      //
                      // Android works fine without this workaround.
                      deleteDetection: isIOS,
                      shortcuts: platformTerminalShortcuts(),
                      onKeyEvent: terminalCopyHandler(
                        _terminalModel.terminal,
                        _terminalModel.terminalController,
                        fallback: _handleTerminalKeyEvent,
                      ),
                      padding: _calculatePadding(heightPx, sysKeyboardHeight),
                      onSecondaryTapDown: (details, offset) async {
                        final selection =
                            _terminalModel.terminalController.selection;
                        if (selection != null) {
                          final text =
                              _terminalModel.terminal.buffer.getText(selection);
                          _terminalModel.terminalController.clearSelection();
                          await Clipboard.setData(ClipboardData(text: text));
                        } else {
                          await _pasteClipboardText();
                        }
                      },
                      viewKey: _terminalViewKey,
                      focusNode: _focusNode,
                      autofocus: widget.isActive,
                    ),
                  );
                  if (!isMobile) return terminalView;
                  return TerminalPinchZoom(
                    onScale: _handleTerminalPinchScale,
                    child: terminalView,
                  );
                },
              ),
            ),
          ),
          if (_showTerminalExtraKeys && _extraKeysBarVisible)
            _buildFloatingKeyboard(sysKeyboardHeight),
          if (isMobile)
            Positioned.fill(
              child: TerminalSelectionHandles(
                terminal: _terminalModel.terminal,
                controller: _terminalModel.terminalController,
                viewKey: _terminalViewKey,
              ),
            ),
          if (isMobile)
            Positioned.fill(
              child: TerminalSelectionToolbar(
                terminal: _terminalModel.terminal,
                controller: _terminalModel.terminalController,
                onCopy: (text) => unawaited(_copySelectionText(text)),
                onPaste: () => unawaited(_pasteClipboardText()),
                copyTooltip: translate('Copy to clipboard'),
                pasteTooltip: translate('Paste'),
                closeTooltip: translate('Close'),
                openUrlTooltip: translate('Open URL'),
                onOpenUrl: (uri) => unawaited(_openTerminalUrl(uri)),
                viewKey: _terminalViewKey,
              ),
            ),
          // iOS-style circular close button in top-right corner
          if (isIOS) _buildCloseButton(),
        ],
      ),
    );

    // Add iOS edge swipe gesture to exit (similar to Android back button)
    if (isIOS) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final screenWidth = constraints.maxWidth;
          // Base thresholds on screen width but clamp to reasonable logical pixel ranges
          // Edge detection region: ~10% of width, clamped between 20 and 80 logical pixels
          final edgeThreshold = (screenWidth * 0.1).clamp(20.0, 80.0);
          // Required horizontal movement: ~25% of width, clamped between 80 and 300 logical pixels
          final swipeThreshold = (screenWidth * 0.25).clamp(80.0, 300.0);

          return RawGestureDetector(
            behavior: HitTestBehavior.translucent,
            gestures: <Type, GestureRecognizerFactory>{
              HorizontalDragGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                      HorizontalDragGestureRecognizer>(
                () => HorizontalDragGestureRecognizer(
                  debugOwner: this,
                  // Only respond to touch input, exclude mouse/trackpad
                  supportedDevices: kTouchBasedDeviceKinds,
                ),
                (HorizontalDragGestureRecognizer instance) {
                  instance
                    // Capture initial touch-down position (before touch slop)
                    ..onDown = (details) {
                      _swipeStartX = details.localPosition.dx;
                      _swipeCurrentX = details.localPosition.dx;
                    }
                    ..onUpdate = (details) {
                      _swipeCurrentX = details.localPosition.dx;
                    }
                    ..onEnd = (details) {
                      // Check if swipe started from left edge and moved right
                      if (_swipeStartX < edgeThreshold &&
                          (_swipeCurrentX - _swipeStartX) > swipeThreshold) {
                        clientClose(sessionId, _ffi);
                      }
                      _swipeStartX = 0;
                      _swipeCurrentX = 0;
                    }
                    ..onCancel = () {
                      _swipeStartX = 0;
                      _swipeCurrentX = 0;
                    };
                },
              ),
            },
            child: scaffold,
          );
        },
      );
    }

    return scaffold;
  }

  Widget _buildCloseButton() {
    return Positioned(
      top: 0,
      right: 0,
      child: SafeArea(
        minimum: const EdgeInsets.only(
          top: 16, // iOS standard margin
          right: 16, // iOS standard margin
        ),
        child: Semantics(
          button: true,
          label: translate('Close'),
          child: Container(
            width: 44, // iOS standard tap target size
            height: 44,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5), // Half transparency
              shape: BoxShape.circle,
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  clientClose(sessionId, _ffi);
                },
                child: Tooltip(
                  message: translate('Close'),
                  child: const Icon(
                    Icons.chevron_left, // iOS-style back arrow
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingKeyboard(double bottomInset) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: bottomInset,
      child: Container(
        color: Theme.of(context).scaffoldBackgroundColor,
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: _buildExtraKeyRows(),
        ),
      ),
    );
  }

  List<Widget> _buildExtraKeyRows() {
    final columns = _extraKeyRows.fold<int>(
      0,
      (maxColumns, row) => max(maxColumns, row.length),
    );
    if (columns == 0) return const [SizedBox.shrink()];
    return [
      for (final row in _extraKeyRows)
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          child: SizedBox(
            height: terminalKeyboardKeyHeight,
            child: Row(
              children: [
                for (var i = 0; i < columns; i++) ...[
                  Expanded(
                    child: i < row.length
                        ? _buildExtraKeySpecButton(row[i])
                        : const SizedBox(height: terminalKeyboardKeyHeight),
                  ),
                  if (i < columns - 1) const SizedBox(width: 1),
                ],
              ],
            ),
          ),
        ),
    ];
  }

  Widget _buildExtraKeySpecButton(TerminalExtraKeySpec spec) {
    if (spec.isSpecial) {
      return switch (spec.key) {
        'Ctrl' => _buildCtrlKeyButton(label: spec.display),
        'Alt' => _buildAltKeyButton(label: spec.display),
        'Shift' => _buildShiftKeyButton(label: spec.display),
        'Fn' => _buildFnKeyButton(label: spec.display),
        _ => _buildAltKeyButton(label: spec.display),
      };
    }
    final display = _localizedExtraKeyDisplay(spec);
    final popup = spec.popup;
    return TerminalExtraKeyButton(
      label: display,
      repeat: spec.isRepetitive,
      popupLabel: popup == null ? null : _localizedExtraKeyDisplay(popup),
      onPopupPressed: popup == null ? null : () => _executeExtraKeySpec(popup),
      onPressed: () => _executeExtraKeySpec(spec),
      hapticFeedback: false,
      width: double.infinity,
      height: terminalKeyboardKeyHeight,
    );
  }

  String _localizedExtraKeyDisplay(TerminalExtraKeySpec spec) {
    if (!spec.hasCustomDisplay) {
      if (spec.key == 'Copy') return translate('Copy');
      if (spec.key == 'Paste') return translate('Paste');
    }
    return spec.display;
  }

  void _executeExtraKeySpec(TerminalExtraKeySpec spec) {
    if (!spec.macro) {
      _sendKeyToTerminal(spec.key);
      return;
    }
    var ctrl = false;
    var alt = false;
    var shift = false;
    var fn = _fnLocked || _fnPinned;
    var fnConsumed = false;
    final payload = StringBuffer();
    for (final token in spec.tokens) {
      if (token == 'Ctrl') {
        ctrl = true;
        continue;
      }
      if (token == 'Alt') {
        alt = true;
        continue;
      }
      if (token == 'Shift') {
        shift = true;
        continue;
      }
      if (token == 'Fn') {
        fn = true;
        continue;
      }
      if (_isExtraKeyAction(token)) {
        _sendKeyToTerminal(token);
        ctrl = false;
        alt = false;
        shift = false;
        fn = _fnLocked || _fnPinned;
        continue;
      }
      final fnMapped = fn ? mapTerminalFnKey(token) : null;
      final String data;
      if (fnMapped != null) {
        if (fnMapped == 'DRAWER') {
          widget.onOpenSessions?.call();
          if (_fnLocked) fnConsumed = true;
          ctrl = false;
          alt = false;
          shift = false;
          fn = _fnLocked || _fnPinned;
          continue;
        }
        data = terminalKeyData(fnMapped);
        if (_fnLocked) fnConsumed = true;
      } else {
        if (fn && _fnLocked) fnConsumed = true;
        var mappedData = terminalKeyData(token);
        if (shift) mappedData = shiftTerminalKeyData(mappedData);
        if (ctrl || alt) {
          mappedData = applyTerminalInputModifiers(
            mappedData,
            ctrlLocked: ctrl,
            altLocked: alt,
          );
        }
        data = mappedData;
      }
      payload.write(data);
      ctrl = false;
      alt = false;
      shift = false;
      fn = _fnLocked || _fnPinned;
    }
    if (payload.isNotEmpty) {
      unawaited(_terminalModel.sendRawInput(payload.toString()));
    }
    if (fnConsumed) _clearFnOneShot();
  }

  bool _isExtraKeyAction(String key) =>
      key == 'A-' ||
      key == 'A+' ||
      key == 'Copy' ||
      key == 'Paste' ||
      key == 'Keyboard' ||
      key == 'Scroll' ||
      key == 'DRAWER';

  Widget _buildShiftKeyButton({String label = 'Shift'}) {
    return _buildModifierToggleButton(
      text: label,
      semanticsLabel: 'Shift',
      isLocked: _shiftLocked || _shiftPinned,
      onPressed: () => setState(() {
        if (_shiftPinned) {
          _shiftPinned = false;
          _shiftLocked = false;
        } else {
          _shiftLocked = !_shiftLocked;
        }
      }),
      onLongPress: () => setState(() {
        _shiftPinned = !_shiftPinned;
        _shiftLocked = false;
      }),
    );
  }

  Widget _buildFnKeyButton({String label = 'Fn'}) {
    return _buildModifierToggleButton(
      text: label,
      semanticsLabel: 'Fn',
      isLocked: _fnLocked || _fnPinned,
      onPressed: () => setState(() {
        if (_fnPinned) {
          _fnPinned = false;
          _fnLocked = false;
        } else {
          _fnLocked = !_fnLocked;
        }
      }),
      onLongPress: () => setState(() {
        _fnPinned = !_fnPinned;
        _fnLocked = false;
      }),
    );
  }

  void _clearFnOneShot() {
    if (!_fnLocked) return;
    if (mounted) {
      setState(() => _fnLocked = false);
    } else {
      _fnLocked = false;
    }
  }

  // Ctrl toggle button with highlighted locked state
  Widget _buildCtrlKeyButton({String label = 'Ctrl'}) {
    return _buildModifierToggleButton(
      text: label,
      semanticsLabel: 'Ctrl',
      isLocked: _ctrlLocked || _ctrlPinned || _volumeCtrlDown,
      onPressed: () => setState(() {
        if (_ctrlPinned) {
          _ctrlPinned = false;
          _ctrlLocked = false;
        } else {
          _ctrlLocked = !_ctrlLocked;
        }
      }),
      onLongPress: () => setState(() {
        _ctrlPinned = !_ctrlPinned;
        _ctrlLocked = false;
      }),
    );
  }

  // Alt toggle button with highlighted locked state
  Widget _buildAltKeyButton({String label = 'Alt'}) {
    return _buildModifierToggleButton(
      text: label,
      semanticsLabel: 'Alt',
      isLocked: _altLocked || _altPinned || _volumeAltDown,
      onPressed: () => setState(() {
        if (_altPinned) {
          _altPinned = false;
          _altLocked = false;
        } else {
          _altLocked = !_altLocked;
        }
      }),
      onLongPress: () => setState(() {
        _altPinned = !_altPinned;
        _altLocked = false;
      }),
    );
  }

  /// Build a modifier toggle button (Ctrl/Alt) with one-shot behavior.
  /// When [isLocked] is true, the button highlights in blue and the next
  /// single-character input is mapped to its modified equivalent.
  Widget _buildModifierToggleButton({
    required String text,
    required String semanticsLabel,
    required bool isLocked,
    required VoidCallback onPressed,
    VoidCallback? onLongPress,
  }) {
    return Semantics(
      // Ctrl and Alt are technical key names and intentionally stay unchanged.
      label: semanticsLabel,
      toggled: isLocked,
      child: ElevatedButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        child: Text(text),
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, terminalKeyboardKeyHeight),
          maximumSize: const Size(double.infinity, terminalKeyboardKeyHeight),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          enableFeedback: false,
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(fontSize: 12),
          backgroundColor: isLocked
              ? Colors.blue
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          foregroundColor: isLocked
              ? Colors.white
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  void _sendKeyToTerminal(String key) {
    void consumeFn() {
      if (_fnLocked) _clearFnOneShot();
    }

    if (key == 'A-') {
      consumeFn();
      _changeTerminalFontSize(-terminalFontSizeStep);
      return;
    }
    if (key == 'A+') {
      consumeFn();
      _changeTerminalFontSize(terminalFontSizeStep);
      return;
    }
    if (key == 'Copy') {
      consumeFn();
      unawaited(_copyCurrentSelection());
      return;
    }
    if (key == 'Paste') {
      consumeFn();
      unawaited(_pasteClipboardText());
      return;
    }
    if (key == 'Keyboard') {
      consumeFn();
      _toggleTerminalSoftKeyboard();
      return;
    }
    if (key == 'Scroll') {
      consumeFn();
      _toggleTerminalAutoScrollLock();
      return;
    }
    if (key == 'DRAWER') {
      consumeFn();
      widget.onOpenSessions?.call();
      return;
    }
    if (key == 'Shift' || key == 'Fn') {
      return;
    }
    if (_fnLocked || _fnPinned) {
      final fnMapped = mapTerminalFnKey(key);
      if (fnMapped != null) {
        consumeFn();
        if (fnMapped == 'DRAWER') {
          widget.onOpenSessions?.call();
          return;
        }
        unawaited(_terminalModel.sendRawInput(terminalKeyData(fnMapped)));
        return;
      }
      consumeFn();
    }

    _terminalModel.sendVirtualKey(terminalKeyData(key));
  }

  // https://github.com/TerminalStudio/xterm.dart/issues/42#issuecomment-877495472
  // https://github.com/TerminalStudio/xterm.dart/issues/198#issuecomment-2526548458
  TerminalStyle _getTerminalStyle() {
    return isWeb
        ? TerminalStyle(
            fontFamily: _robotoMonoFontFamily,
            fontSize: _terminalFontSize,
          )
        : TerminalStyle(fontSize: _terminalFontSize);
  }

  @override
  bool get wantKeepAlive => true;
}
