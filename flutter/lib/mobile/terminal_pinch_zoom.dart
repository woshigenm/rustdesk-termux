import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/terminal_keyboard_utils.dart';

/// Matches Termux's TermuxTerminalViewClient.onScale() thresholds.
const double terminalPinchZoomOutThreshold = 0.9;
const double terminalPinchZoomInThreshold = 1.1;

/// Accumulates pinch scale factors and resets after each font-size change,
/// like Termux's `TerminalView.mScaleFactor`.
class TerminalPinchZoomState {
  double _scaleFactor = 1.0;

  double? update(double scaleDelta) {
    _scaleFactor *= scaleDelta;
    if (_scaleFactor < terminalPinchZoomOutThreshold) {
      _scaleFactor = 1.0;
      return -terminalFontSizeStep;
    }
    if (_scaleFactor > terminalPinchZoomInThreshold) {
      _scaleFactor = 1.0;
      return terminalFontSizeStep;
    }
    return null;
  }

  void reset() => _scaleFactor = 1.0;
}

/// Wraps the terminal with a two-finger pinch recognizer so font zoom works
/// without stealing single-finger taps, scrolling or selection.
class TerminalPinchZoom extends StatefulWidget {
  const TerminalPinchZoom({
    super.key,
    required this.onScale,
    required this.child,
  });

  final ValueChanged<double> onScale;
  final Widget child;

  @override
  State<TerminalPinchZoom> createState() => _TerminalPinchZoomState();
}

class _TerminalPinchZoomState extends State<TerminalPinchZoom> {
  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      gestures: {
        _TwoFingerScaleGestureRecognizer: GestureRecognizerFactoryWithHandlers<
            _TwoFingerScaleGestureRecognizer>(
          () => _TwoFingerScaleGestureRecognizer(
            supportedDevices: const {PointerDeviceKind.touch},
          ),
          (instance) {
            instance.onScale = widget.onScale;
          },
        ),
      },
      child: widget.child,
    );
  }
}

class _TwoFingerScaleGestureRecognizer extends OneSequenceGestureRecognizer {
  _TwoFingerScaleGestureRecognizer({super.supportedDevices});

  ValueChanged<double>? onScale;
  final Map<int, Offset> _pointers = {};
  double _lastSpan = 0;
  bool _accepted = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pointers[event.pointer] = event.position;
    if (_pointers.length == 2) {
      _lastSpan = _span();
      _accepted = true;
      resolve(GestureDisposition.accepted);
    }
  }

  double _span() {
    final positions = _pointers.values.toList(growable: false);
    if (positions.length < 2) return 0;
    return (positions[0] - positions[1]).distance;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      if (!_pointers.containsKey(event.pointer)) return;
      _pointers[event.pointer] = event.position;
      if (!_accepted || _pointers.length < 2) return;
      final span = _span();
      if (_lastSpan <= 0) {
        _lastSpan = span;
        return;
      }
      final scale = span / _lastSpan;
      if (span > 0 && scale.isFinite && scale > 0 && scale != 1.0) {
        _lastSpan = span;
        onScale?.call(scale);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointers.remove(event.pointer);
      stopTrackingPointer(event.pointer);
      if (_pointers.length < 2) _lastSpan = 0;
    }
  }

  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {
    _pointers.remove(pointer);
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointers.clear();
    _lastSpan = 0;
    _accepted = false;
    resolve(GestureDisposition.rejected);
  }

  @override
  String get debugDescription => 'two-finger scale';

  @override
  void dispose() {
    _pointers.clear();
    super.dispose();
  }
}
