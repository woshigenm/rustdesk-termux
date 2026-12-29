import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';
// ignore: implementation_imports
import 'package:xterm/src/ui/render.dart';

const double _handleTipYFraction = 0.1;
const double _handleTipXFraction = 0.125;

/// Termux-style draggable text selection handles for the terminal view.
///
/// The overlay is placed above the terminal view; only the two handle widgets
/// participate in hit testing, so taps/long-presses elsewhere reach xterm.
class TerminalSelectionHandles extends StatefulWidget {
  const TerminalSelectionHandles({
    super.key,
    required this.terminal,
    required this.controller,
    required this.viewKey,
    this.color = Colors.blue,
    this.handleSize = 40,
  });

  final Terminal terminal;
  final TerminalController controller;
  final GlobalKey<TerminalViewState> viewKey;
  final Color color;
  final double handleSize;

  @override
  State<TerminalSelectionHandles> createState() =>
      _TerminalSelectionHandlesState();
}

class _TerminalSelectionHandlesState extends State<TerminalSelectionHandles> {
  static const _autoScrollInterval = Duration(milliseconds: 50);
  static const double _minTouchSize = 40;

  final _rootKey = GlobalKey();
  ScrollController? _scrollController;
  bool? _draggingStart;
  int? _dragPointer;
  CellOffset? _dragFixedCell;
  Offset? _dragGrabOffset;
  Offset? _lastDragGlobal;
  int _autoScrollDirection = 0;
  Timer? _autoScrollTimer;
  bool _layoutRetryPending = false;
  bool _hadSelection = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    widget.terminal.addListener(_onChanged);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncScrollController());
  }

  @override
  void didUpdateWidget(TerminalSelectionHandles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _hadSelection = widget.controller.selection != null;
    }
    if (!identical(oldWidget.terminal, widget.terminal)) {
      oldWidget.terminal.removeListener(_onChanged);
      widget.terminal.addListener(_onChanged);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncScrollController());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    widget.terminal.removeListener(_onChanged);
    _scrollController?.removeListener(_onChanged);
    _stopAutoScroll();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    final hasSelection = widget.controller.selection != null;
    if (!hasSelection && _draggingStart != null) {
      _clearDrag();
    }
    if (!hasSelection && !_hadSelection) return;
    _hadSelection = hasSelection;
    setState(() {});
  }

  void _syncScrollController() {
    if (!mounted) return;
    final controller = widget.viewKey.currentState?.widget.scrollController;
    if (identical(controller, _scrollController)) return;
    _scrollController?.removeListener(_onChanged);
    _scrollController = controller;
    _scrollController?.addListener(_onChanged);
    setState(() {});
  }

  void _scheduleLayoutRetry() {
    if (_layoutRetryPending) return;
    _layoutRetryPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutRetryPending = false;
      if (mounted) setState(() {});
    });
  }

  RenderTerminal? _renderTerminal() {
    final state = widget.viewKey.currentState;
    if (state == null) return null;
    try {
      final renderTerminal = state.renderTerminal;
      return renderTerminal.hasSize ? renderTerminal : null;
    } catch (_) {
      return null;
    }
  }

  RenderBox? _rootBox() {
    final box = _rootKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  Offset _cellBottomAnchor(
    RenderTerminal renderTerminal,
    RenderBox rootBox,
    CellOffset cell,
  ) {
    final localInTerminal = renderTerminal.getOffset(cell);
    final global = renderTerminal.localToGlobal(localInTerminal);
    final local = rootBox.globalToLocal(global);
    return Offset(local.dx, local.dy + renderTerminal.lineHeight);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      key: _rootKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final selection = widget.controller.selection;
          if (selection == null) return const SizedBox.shrink();
          final renderTerminal = _renderTerminal();
          final rootBox = _rootBox();
          if (renderTerminal == null || rootBox == null) {
            _scheduleLayoutRetry();
            return const SizedBox.shrink();
          }
          final range = selection.normalized;
          final begin = _cellBottomAnchor(renderTerminal, rootBox, range.begin);
          final end = _cellBottomAnchor(renderTerminal, rootBox, range.end);
          final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
          final bounds = constraints.biggest;
          final visibleBottom =
              math.max(0.0, bounds.height - keyboardInset - 4.0);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              _buildHandle(
                isStart: true,
                anchor: begin,
                bounds: bounds,
                visibleBottom: visibleBottom,
              ),
              _buildHandle(
                isStart: false,
                anchor: end,
                bounds: bounds,
                visibleBottom: visibleBottom,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHandle({
    required bool isStart,
    required Offset anchor,
    required Size bounds,
    required double visibleBottom,
  }) {
    final size = math.max(widget.handleSize, _minTouchSize);
    final direction = isStart ? 1.0 : -1.0;
    final tip = Offset(
      size / 2 + direction * size * _handleTipXFraction,
      size * _handleTipYFraction,
    );
    final maxLeft = math.max(0.0, bounds.width - size);
    final limitBottom = math.min(bounds.height, visibleBottom);
    final maxTop = math.max(0.0, limitBottom - size);
    final left = (anchor.dx - tip.dx).clamp(0.0, maxLeft).toDouble();
    final top = (anchor.dy - tip.dy).clamp(0.0, maxTop).toDouble();
    return Positioned(
      left: left,
      top: top,
      width: size,
      height: size,
      child: Listener(
        key: ValueKey(
          isStart
              ? 'terminal-selection-handle-start'
              : 'terminal-selection-handle-end',
        ),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) =>
            _startDrag(isStart, event.pointer, event.position),
        onPointerMove: (event) => _handlePointerMove(event),
        onPointerUp: (event) => _handlePointerEnd(event.pointer),
        onPointerCancel: (event) => _handlePointerEnd(event.pointer),
        child: CustomPaint(
          painter: _SelectionHandlePainter(
            color: widget.color,
            isStart: isStart,
          ),
        ),
      ),
    );
  }

  void _startDrag(bool isStart, int pointer, Offset globalPosition) {
    if (_dragPointer != null && _dragPointer != pointer) return;
    final selection = widget.controller.selection;
    final renderTerminal = _renderTerminal();
    final rootBox = _rootBox();
    if (selection == null || renderTerminal == null || rootBox == null) return;
    final range = selection.normalized;
    _dragPointer = pointer;
    _draggingStart = isStart;
    _dragFixedCell = isStart ? range.end : range.begin;
    _lastDragGlobal = globalPosition;
    final anchor = _cellBottomAnchor(
      renderTerminal,
      rootBox,
      isStart ? range.begin : range.end,
    );
    final globalAnchor = rootBox.localToGlobal(anchor);
    _dragGrabOffset = globalPosition - globalAnchor;
    _updateDrag(globalPosition);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _dragPointer) return;
    _updateDrag(event.position);
  }

  void _handlePointerEnd(int pointer) {
    if (pointer != _dragPointer) return;
    _endDrag();
  }

  void _updateDrag(Offset globalPosition) {
    final draggingStart = _draggingStart;
    final fixedCell = _dragFixedCell;
    final grabOffset = _dragGrabOffset;
    if (draggingStart == null || fixedCell == null || grabOffset == null) {
      return;
    }
    _lastDragGlobal = globalPosition;
    final renderTerminal = _renderTerminal();
    if (renderTerminal == null) return;

    final pointerLocal = renderTerminal.globalToLocal(globalPosition);
    final renderHeight = renderTerminal.size.height;
    final direction =
        pointerLocal.dy <= 0 ? -1 : (pointerLocal.dy >= renderHeight ? 1 : 0);
    _setAutoScroll(direction);

    final anchorGlobal = globalPosition - grabOffset;
    final local = renderTerminal.globalToLocal(anchorGlobal);
    final cellWidth = renderTerminal.cellSize.width;
    final cellHeight = renderTerminal.lineHeight;
    // Start handles are anchored to the left edge of the first cell, while end
    // handles sit on the right edge of the last selected cell. Map the end
    // handle with a tiny left offset so grabbing it does not select one extra
    // character before the user moves.
    final adjusted = Offset(
      draggingStart ? local.dx + cellWidth / 2 : local.dx - 1,
      local.dy - math.max(1.0, cellHeight * 0.05),
    );
    var cell = renderTerminal.getCellOffset(adjusted);
    final buffer = widget.terminal.buffer;
    final width = math.max(1, widget.terminal.viewWidth);
    final maxY = math.max(0, buffer.lines.length - 1);
    cell = CellOffset(
      cell.x.clamp(0, math.max(0, width - 1)),
      cell.y.clamp(0, maxY),
    );

    final CellOffset begin;
    final CellOffset end;
    if (draggingStart) {
      // The fixed end boundary is exclusive; keep at least one cell selected.
      end = fixedCell;
      final endLinear = fixedCell.y * width + fixedCell.x;
      var beginLinear = cell.y * width + cell.x;
      if (beginLinear >= endLinear) {
        beginLinear = math.max(0, endLinear - 1);
      }
      begin = CellOffset(beginLinear % width, beginLinear ~/ width);
    } else {
      // End handles select the cell under the finger, so use x + 1 as the
      // exclusive boundary just like xterm's selectCharacters.
      begin = fixedCell;
      final beginLinear = fixedCell.y * width + fixedCell.x;
      var endCell = CellOffset(cell.x + 1, cell.y);
      if (cell.y * width + cell.x + 1 <= beginLinear) {
        endCell = CellOffset(fixedCell.x + 1, fixedCell.y);
      }
      end = endCell;
    }
    widget.controller.setSelection(
      buffer.createAnchorFromOffset(begin),
      buffer.createAnchorFromOffset(end),
    );
  }

  void _clearDrag() {
    _stopAutoScroll();
    _draggingStart = null;
    _dragPointer = null;
    _dragFixedCell = null;
    _dragGrabOffset = null;
    _lastDragGlobal = null;
  }

  void _endDrag() {
    _clearDrag();
    if (mounted) setState(() {});
  }

  void _setAutoScroll(int direction) {
    if (direction == _autoScrollDirection) return;
    _autoScrollTimer?.cancel();
    _autoScrollDirection = direction;
    if (direction == 0) return;
    _autoScrollTimer =
        Timer.periodic(_autoScrollInterval, (_) => _autoScrollTick());
  }

  void _autoScrollTick() {
    final globalPosition = _lastDragGlobal;
    if (globalPosition == null) return;
    final scrollController = _scrollController ??
        widget.viewKey.currentState?.widget.scrollController;
    final renderTerminal = _renderTerminal();
    if (scrollController == null ||
        !scrollController.hasClients ||
        renderTerminal == null) {
      return;
    }
    final position = scrollController.position;
    final delta = renderTerminal.lineHeight * _autoScrollDirection;
    final target = (position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (target == position.pixels) {
      _setAutoScroll(0);
      return;
    }
    position.jumpTo(target);
    _updateDrag(globalPosition);
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollDirection = 0;
  }
}

class _SelectionHandlePainter extends CustomPainter {
  const _SelectionHandlePainter({required this.color, required this.isStart});

  final Color color;
  final bool isStart;

  @override
  void paint(Canvas canvas, Size size) {
    final direction = isStart ? 1.0 : -1.0;
    final tip = Offset(
      size.width / 2 + direction * size.width * _handleTipXFraction,
      size.height * _handleTipYFraction,
    );
    final radius = size.shortestSide * 0.23;
    final center = Offset(
      size.width / 2 - direction * size.width * 0.06,
      size.height * 0.65,
    );
    final bulb = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius));
    final tail = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        center.dx - radius * 0.75,
        center.dy - radius * 0.66,
      )
      ..lineTo(
        center.dx + radius * 0.75,
        center.dy - radius * 0.66,
      )
      ..close();
    final shape = Path.combine(PathOperation.union, bulb, tail);
    canvas.drawPath(shape, Paint()..color = color);
    canvas.drawPath(
      shape,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SelectionHandlePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.isStart != isStart;
}
