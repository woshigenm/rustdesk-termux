import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';
// ignore: implementation_imports
import 'package:xterm/src/ui/render.dart';

import 'terminal_url_detector.dart';

/// Compact Termux-style floating action bar for the active terminal selection.
///
/// It floats next to the selected text instead of occupying a full-width row at
/// the top of the terminal, and only its small pill participates in hit testing.
class TerminalSelectionToolbar extends StatefulWidget {
  const TerminalSelectionToolbar({
    super.key,
    required this.terminal,
    required this.controller,
    required this.onCopy,
    required this.onPaste,
    this.copyTooltip = 'Copy to clipboard',
    this.pasteTooltip = 'Paste',
    this.closeTooltip = 'Close',
    this.openUrlTooltip = 'Open URL',
    this.onOpenUrl,
    this.viewKey,
  });

  final Terminal terminal;
  final TerminalController controller;
  final ValueChanged<String> onCopy;
  final VoidCallback onPaste;
  final String copyTooltip;
  final String pasteTooltip;
  final String closeTooltip;
  final String openUrlTooltip;
  final ValueChanged<Uri>? onOpenUrl;
  final GlobalKey<TerminalViewState>? viewKey;

  @override
  State<TerminalSelectionToolbar> createState() =>
      _TerminalSelectionToolbarState();
}

class _TerminalSelectionToolbarState extends State<TerminalSelectionToolbar> {
  static const double _buttonExtent = 34;
  static const double _barHeight = 34;
  static const double _edgePadding = 8;
  // Keep the toolbar clear of the draggable selection handles hanging below
  // the selected line when the selection is close to the top of the terminal.
  static const double _belowHandleClearance = 36;

  final _rootKey = GlobalKey();
  ScrollController? _scrollController;
  bool _hadSelection = false;
  bool _layoutRetryPending = false;

  @override
  void initState() {
    super.initState();
    widget.terminal.addListener(_onChanged);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncScrollController());
  }

  @override
  void didUpdateWidget(TerminalSelectionToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.terminal, widget.terminal)) {
      oldWidget.terminal.removeListener(_onChanged);
      widget.terminal.addListener(_onChanged);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncScrollController());
  }

  @override
  void dispose() {
    widget.terminal.removeListener(_onChanged);
    _scrollController?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    final hasSelection = widget.controller.selection != null;
    if (!hasSelection && !_hadSelection) return;
    _hadSelection = hasSelection;
    setState(() {});
  }

  void _syncScrollController() {
    if (!mounted) return;
    final controller = widget.viewKey?.currentState?.widget.scrollController;
    if (identical(controller, _scrollController)) return;
    _scrollController?.removeListener(_onChanged);
    _scrollController = controller;
    _scrollController?.addListener(_onChanged);
    setState(() {});
  }

  RenderTerminal? _renderTerminal() {
    final state = widget.viewKey?.currentState;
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

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      key: _rootKey,
      child: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final selection = widget.controller.selection;
          if (selection == null) return const SizedBox.shrink();
          final text = widget.terminal.buffer.getText(selection);
          if (text.isEmpty) return const SizedBox.shrink();
          final urlMatch = widget.onOpenUrl == null
              ? null
              : findFirstTerminalUrlInSelection(text);
          final barWidth = _buttonExtent * (urlMatch == null ? 3 : 4);

          return LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final renderTerminal = _renderTerminal();
              final rootBox = _rootBox();
              if (widget.viewKey != null &&
                  (renderTerminal == null || rootBox == null) &&
                  !_layoutRetryPending) {
                _layoutRetryPending = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _layoutRetryPending = false;
                  if (mounted) setState(() {});
                });
              }

              var anchorX = size.width / 2;
              double? selectionTop;
              double? selectionBottom;
              if (renderTerminal != null && rootBox != null) {
                final range = selection.normalized;
                final begin = renderTerminal.getOffset(range.begin);
                final end = renderTerminal.getOffset(range.end);
                final topLeft = rootBox.globalToLocal(
                  renderTerminal.localToGlobal(begin),
                );
                final bottomRight = rootBox.globalToLocal(
                  renderTerminal.localToGlobal(
                    Offset(end.dx, end.dy + renderTerminal.lineHeight),
                  ),
                );
                final minX = math.min(topLeft.dx, bottomRight.dx);
                final maxX = math.max(topLeft.dx, bottomRight.dx);
                anchorX = (minX + maxX) / 2;
                selectionTop = math.min(topLeft.dy, bottomRight.dy);
                selectionBottom = math.max(topLeft.dy, bottomRight.dy);
              }

              final maxLeft = math.max(
                _edgePadding,
                size.width - barWidth - _edgePadding,
              );
              final left = (anchorX - barWidth / 2)
                  .clamp(_edgePadding, maxLeft)
                  .toDouble();
              final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
              final visibleHeight = math.max(0.0, size.height - keyboardInset);
              final maxToolbarTop = math.max(
                _edgePadding,
                visibleHeight - _barHeight - _edgePadding,
              );
              var top = _edgePadding;
              if (selectionTop != null && selectionBottom != null) {
                final above = selectionTop - _barHeight - _edgePadding;
                if (above >= _edgePadding) {
                  top = above;
                } else {
                  top = selectionBottom + _edgePadding + _belowHandleClearance;
                }
                top = top.clamp(_edgePadding, maxToolbarTop).toDouble();
              }

              final colorScheme = Theme.of(context).colorScheme;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: left,
                    top: top,
                    height: _barHeight,
                    child: Material(
                      key: const ValueKey('terminal-selection-toolbar'),
                      elevation: 4,
                      borderRadius: BorderRadius.circular(_barHeight / 2),
                      color: colorScheme.surfaceContainerHigh,
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (urlMatch != null)
                            _buildButton(
                              id: 'open-url',
                              icon: Icons.open_in_new,
                              tooltip: widget.openUrlTooltip,
                              onTap: () => widget.onOpenUrl!(urlMatch.uri),
                              color: colorScheme.onSurfaceVariant,
                            ),
                          _buildButton(
                            id: 'copy',
                            icon: Icons.copy,
                            tooltip: widget.copyTooltip,
                            onTap: () => widget.onCopy(text),
                            color: colorScheme.onSurfaceVariant,
                          ),
                          _buildButton(
                            id: 'paste',
                            icon: Icons.paste,
                            tooltip: widget.pasteTooltip,
                            onTap: widget.onPaste,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          _buildButton(
                            id: 'close',
                            icon: Icons.close,
                            tooltip: widget.closeTooltip,
                            onTap: widget.controller.clearSelection,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildButton({
    required String id,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    required Color color,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        key: ValueKey('terminal-selection-toolbar-$id'),
        onTap: onTap,
        radius: _buttonExtent / 2,
        child: SizedBox(
          width: _buttonExtent,
          height: _barHeight,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}
