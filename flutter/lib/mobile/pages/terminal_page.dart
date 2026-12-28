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
import 'package:flutter_hbb/mobile/terminal_selection_toolbar.dart';
import 'package:flutter_hbb/web/dummy.dart'
    if (dart.library.html) 'package:flutter_hbb/web/terminal_font.dart';
import 'package:google_fonts/google_fonts.dart';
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
  required EdgeInsets padding,
  required bool deleteDetection,
  required Map<ShortcutActivator, Intent>? shortcuts,
  required FocusOnKeyEventCallback onKeyEvent,
  required void Function(TapDownDetails, CellOffset) onSecondaryTapDown,
}) {
  if (reportMouseInput || reportTouchInput) {
    return TerminalMouseInteraction(
      terminal,
      controller: controller,
      autofocus: true,
      textStyle: textStyle,
      deleteDetection: deleteDetection,
      reportTouchInput: reportTouchInput,
      shortcuts: shortcuts,
      onKeyEvent: onKeyEvent,
      backgroundOpacity: _terminalBackgroundOpacity,
      padding: padding,
      onSecondaryTapDown: onSecondaryTapDown,
    );
  }
  return TerminalView(
    terminal,
    controller: controller,
    autofocus: true,
    textStyle: textStyle,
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
  }) : super(key: key);
  final String id;
  final String loginMethod;
  final String? password;
  final bool? forceRelay;
  final bool? isSharedPassword;
  final String? connToken;
  final terminalId = 0;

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
  double _sysKeyboardHeight = 0;
  Timer? _keyboardDebounce;
  final GlobalKey _keyboardKey = GlobalKey();
  double _keyboardHeight = 0;
  late bool _showTerminalExtraKeys;
  // Ctrl lock state for virtual keyboard: active key presses are mapped to control codes
  bool _ctrlLocked = false;
  bool _altLocked = false;
  bool _ctrlPinned = false;
  bool _altPinned = false;
  bool _shiftLocked = false;
  bool _shiftPinned = false;
  final _pinchZoom = TerminalPinchZoomState();
  // Termux-style volume key modifiers (hold Volume Down = Ctrl, Volume Up = Alt).
  bool _volumeCtrlDown = false;
  bool _volumeAltDown = false;
  bool _terminalVolumeKeysEnabled = false;
  bool _terminalBellEnabled = true;
  late double _terminalFontSize;
  List<List<TerminalExtraKeySpec>>? _customExtraKeyRows;
  final _wakelockKey = UniqueKey();
  final _bellThrottle = TerminalBellThrottle();
  // Row3 expand/collapse state for compact keyboard layout
  bool _row3Expanded = false;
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

    // Auto-close connection when shell exits
    _terminalModel.onClosed = () {
      if (mounted) {
        closeConnection(id: widget.id);
      }
    };

    // Web desktop users have full hardware keyboard access, so the on-screen
    // terminal extra keys bar is unnecessary and disabled.
    _showTerminalExtraKeys = !isWebDesktop &&
        mainGetLocalBoolOptionSync(kOptionEnableShowTerminalExtraKeys);
    _terminalBellEnabled =
        mainGetLocalBoolOptionSync(kOptionEnableTerminalBell);
    final extraKeysOption =
        bind.mainGetLocalOption(key: kOptionTerminalExtraKeys);
    if (extraKeysOption.isNotEmpty) {
      try {
        _customExtraKeyRows = TerminalExtraKeysConfig.parse(extraKeysOption);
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
    _terminalModel.onBell = _handleTerminalBell;
    WakelockManager.enable(_wakelockKey);
    if (isAndroid) {
      unawaited(gFFI.invokeMethod(
        'set_terminal_volume_keys',
        _terminalVolumeKeysEnabled,
      ));
    }
    if (_terminalVolumeKeysEnabled) {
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
    // Load Row3 expand/collapse state from persistent storage. The raw option
    // read keeps Row3 collapsed when no value has been saved yet.
    _row3Expanded =
        bind.mainGetLocalOption(key: kOptionShowTerminalCtrlKeys) == 'Y';
    // Initialize terminal connection
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ffi.dialogManager
          .showLoading(translate('Connecting...'), onCancel: closeConnection);

      if (_showTerminalExtraKeys) {
        _updateKeyboardHeight();
      }
    });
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
    if (!mounted || !_terminalBellEnabled) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (!_bellThrottle.shouldRing()) return;
    unawaited(playTerminalBell(
      enabled: true,
      vibrate: HapticFeedback.vibrate,
    ));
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
    HapticFeedback.selectionClick();
    setState(() => _terminalFontSize = next);
    unawaited(bind.mainSetLocalOption(
      key: kOptionTerminalFontSize,
      value: next.toString(),
    ));
  }

  @override
  void dispose() {
    if (_terminalVolumeKeysEnabled) {
      TerminalVolumeKeyEvents.setHandler(null);
      unawaited(gFFI.invokeMethod('set_terminal_volume_keys', false));
    }
    WakelockManager.disable(_wakelockKey);
    _bellThrottle.reset();
    _pinchZoom.reset();
    // Unregister terminal model from FFI
    _ffi.unregisterTerminalModel(widget.terminalId);
    _terminalModel.dispose();
    _keyboardDebounce?.cancel();
    _terminalClipboardNotice.clear();
    _terminalClipboardNoticeController?.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
    TerminalConnectionManager.releaseConnection(widget.id);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_terminalVolumeKeysEnabled) {
        unawaited(gFFI.invokeMethod('set_terminal_volume_keys', true));
      }
      return;
    }
    if (_terminalVolumeKeysEnabled) {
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
  void didChangeMetrics() {
    super.didChangeMetrics();

    _keyboardDebounce?.cancel();
    _keyboardDebounce = Timer(const Duration(milliseconds: 20), () {
      final bottomInset = MediaQuery.of(context).viewInsets.bottom;
      setState(() {
        _sysKeyboardHeight = bottomInset;
      });
    });
  }

  void _updateKeyboardHeight() {
    if (_keyboardKey.currentContext != null) {
      final renderBox = _keyboardKey.currentContext!.findRenderObject() as RenderBox;
      _keyboardHeight = renderBox.size.height;
    }
  }

  EdgeInsets _calculatePadding(double heightPx) {
    if (_cellHeight == null) {
      return const EdgeInsets.symmetric(horizontal: 5.0, vertical: 2.0);
    }
    final realHeight = heightPx - _sysKeyboardHeight - _keyboardHeight;
    final rows = (realHeight / _cellHeight!).floor();
    final extraSpace = realHeight - rows * _cellHeight!;
    final topBottom = max(0.0, extraSpace / 2.0);
    return EdgeInsets.only(left: 5.0, right: 5.0, top: topBottom, bottom: topBottom + _sysKeyboardHeight + _keyboardHeight);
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
    final scaffold = Scaffold(
      resizeToAvoidBottomInset: false, // Disable automatic layout adjustment; manually control UI updates to prevent flickering when the keyboard shows/hides
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              top: true,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final heightPx = constraints.maxHeight;
                  final terminalView = _buildTerminalViewForPlatform(
                    reportMouseInput: isWebDesktop || isAndroid,
                    reportTouchInput: isIOS,
                    terminal: _terminalModel.terminal,
                    controller: _terminalModel.terminalController,
                    textStyle: _getTerminalStyle(),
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
                    padding: _calculatePadding(heightPx),
                    onSecondaryTapDown: (details, offset) async {
                      final selection = _terminalModel.terminalController.selection;
                      if (selection != null) {
                        final text = _terminalModel.terminal.buffer.getText(selection);
                        _terminalModel.terminalController.clearSelection();
                        await Clipboard.setData(ClipboardData(text: text));
                      } else {
                        await _pasteClipboardText();
                      }
                    },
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
          if (_showTerminalExtraKeys) _buildFloatingKeyboard(),
          if (isAndroid)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: TerminalSelectionToolbar(
                terminal: _terminalModel.terminal,
                controller: _terminalModel.terminalController,
                onCopy: (text) => unawaited(_copySelectionText(text)),
                onPaste: () => unawaited(_pasteClipboardText()),
                copyTooltip: translate('Copy to clipboard'),
                pasteTooltip: translate('Paste'),
                closeTooltip: translate('Close'),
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
              HorizontalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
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
                      if (_swipeStartX < edgeThreshold && (_swipeCurrentX - _swipeStartX) > swipeThreshold) {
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

  Widget _buildFloatingKeyboard() {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 200),
      left: 0,
      right: 0,
      bottom: _sysKeyboardHeight,
      child: Container(
        key: _keyboardKey,
        color: Theme.of(context).scaffoldBackgroundColor,
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: _customExtraKeyRows != null
              ? _buildCustomExtraKeyRows()
              : [
                  // Row 1 follows the latest reviewed PR layout.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children:
                        _buildKeyboardKeyButtons(terminalKeyboardRow1Keys),
                  ),
                  // Row 2 ends with the full-width Row3 collapse/expand toggle.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ..._buildKeyboardKeyButtons(terminalKeyboardRow2Keys),
                      const SizedBox(width: terminalKeyboardKeySpacing),
                      _buildCollapseButton(),
                    ],
                  ),
                  // Tool row: Termux-style zoom, copy and paste shortcuts.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children:
                        _buildKeyboardKeyButtons(terminalKeyboardRow4Keys),
                  ),
                  // Row 3 restores paging keys and trailing alignment placeholders.
                  if (_row3Expanded)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ..._buildKeyboardKeyButtons(terminalKeyboardRow3Keys),
                        for (var i = 0;
                            i < terminalKeyboardRow3TrailingPlaceholderCount;
                            i++) ...[
                          const SizedBox(width: terminalKeyboardKeySpacing),
                          const SizedBox(width: terminalKeyboardKeyWidth),
                        ],
                      ],
                    ),
                ],
        ),
      ),
    );
  }

  List<Widget> _buildCustomExtraKeyRows() {
    return [
      for (final row in _customExtraKeyRows!)
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < row.length; i++) ...[
                _buildExtraKeySpecButton(row[i]),
                if (i < row.length - 1)
                  const SizedBox(width: terminalKeyboardKeySpacing),
              ],
            ],
          ),
        ),
    ];
  }

  Widget _buildExtraKeySpecButton(TerminalExtraKeySpec spec) {
    if (spec.isSpecial) {
      return switch (spec.key) {
        'Ctrl' => _buildCtrlKeyButton(),
        'Alt' => _buildAltKeyButton(),
        'Shift' => _buildShiftKeyButton(),
        _ => _buildAltKeyButton(),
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
      if (token == 'Fn') continue;
      if (_isExtraKeyAction(token)) {
        _sendKeyToTerminal(token);
        ctrl = false;
        alt = false;
        shift = false;
        continue;
      }
      var data = terminalKeyData(token);
      if (shift) data = shiftTerminalKeyData(data);
      if (ctrl || alt) {
        data = applyTerminalInputModifiers(
          data,
          ctrlLocked: ctrl,
          altLocked: alt,
        );
      }
      payload.write(data);
      ctrl = false;
      alt = false;
      shift = false;
    }
    if (payload.isNotEmpty) {
      unawaited(_terminalModel.sendRawInput(payload.toString()));
    }
  }

  bool _isExtraKeyAction(String key) =>
      key == 'A-' ||
      key == 'A+' ||
      key == 'Copy' ||
      key == 'Paste' ||
      key == 'Keyboard' ||
      key == 'Scroll';

  Widget _buildShiftKeyButton() {
    return _buildModifierToggleButton(
      text: 'Shift',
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

  // Ctrl toggle button with highlighted locked state
  Widget _buildCtrlKeyButton() {
    return _buildModifierToggleButton(
      text: 'Ctrl',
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
  Widget _buildAltKeyButton() {
    return _buildModifierToggleButton(
      text: 'Alt',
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

  // Collapse/expand toggle button for Row3
  void _toggleRow3Expanded() {
    final willExpand = !_row3Expanded;
    final shouldClearModifiers = shouldClearTerminalModifiersWhenRow3Collapses(
      wasExpanded: _row3Expanded,
      willExpand: willExpand,
      ctrlLocked: _ctrlLocked || _ctrlPinned,
      altLocked: _altLocked || _altPinned,
    );
    setState(() {
      _row3Expanded = willExpand;
      if (shouldClearModifiers) {
        _ctrlLocked = false;
        _altLocked = false;
        _shiftLocked = false;
        _ctrlPinned = false;
        _altPinned = false;
        _shiftPinned = false;
      }
    });
    mainSetLocalBoolOption(kOptionShowTerminalCtrlKeys, willExpand);

    // The floating keyboard height changes after Row3 is inserted/removed.
    // Re-measure on the next frame so terminal padding uses the new height.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showTerminalExtraKeys) return;
      setState(() {
        _updateKeyboardHeight();
      });
    });
  }

  Widget _buildCollapseButton() {
    return Semantics(
      label: translate('Show terminal extra keys'),
      toggled: _row3Expanded,
      child: ElevatedButton(
        onPressed: _toggleRow3Expanded,
        child: Text(_row3Expanded ? '∧' : '∨'),
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(terminalKeyboardKeyWidth, 32),
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(fontSize: 12),
          backgroundColor:
              Theme.of(context).colorScheme.surfaceContainerHighest,
          foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// Builds a fixed-width key sequence with the reviewed 2dp spacing.
  List<Widget> _buildKeyboardKeyButtons(List<String> labels) {
    return [
      for (var i = 0; i < labels.length; i++) ...[
        _buildKeyButton(labels[i]),
        if (i < labels.length - 1)
          const SizedBox(width: terminalKeyboardKeySpacing),
      ],
    ];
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
          minimumSize: const Size(terminalKeyboardKeyWidth, 32),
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

  Widget _buildKeyButton(String label) {
    if (label == 'Ctrl') return _buildCtrlKeyButton();
    if (label == 'Alt') return _buildAltKeyButton();

    final displayLabel = switch (label) {
      'Copy' => translate('Copy'),
      'Paste' => translate('Paste'),
      _ => label,
    };
    return TerminalExtraKeyButton(
      label: displayLabel,
      repeat: isTerminalRepetitiveKey(label),
      onPressed: () => _sendKeyToTerminal(label),
    );
  }

  void _sendKeyToTerminal(String key) {
    if (key == 'A-') {
      _changeTerminalFontSize(-terminalFontSizeStep);
      return;
    }
    if (key == 'A+') {
      _changeTerminalFontSize(terminalFontSizeStep);
      return;
    }
    if (key == 'Copy') {
      unawaited(_copyCurrentSelection());
      return;
    }
    if (key == 'Paste') {
      unawaited(_pasteClipboardText());
      return;
    }
    if (key == 'Shift' || key == 'Fn' || key == 'Keyboard' || key == 'Scroll') {
      return;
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
