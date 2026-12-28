import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';
// ignore: implementation_imports
import 'package:xterm/src/ui/render.dart';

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
    this.viewKey,
  });

  final Terminal terminal;
  final TerminalController controller;
  final ValueChanged<String> onCopy;
  final VoidCallback onPaste;
  final String copyTooltip;
  final String pasteTooltip;
  final String closeTooltip;
  final GlobalKey<TerminalViewState>? viewKey;

  @override
  State<TerminalSelectionToolbar> createState() =>
      _TerminalSelectionToolbarState();
}

class _TerminalSelectionToolbarState extends State<TerminalSelectionToolbar> {
  static const double _buttonExtent = 34;
  static const double _barHeight = 34;
  static const double _barWidth = _buttonExtent * 3;
  static const double _edgePadding = 8;
  // Keep the toolbar clear of the draggable selection handles hanging below
  // the selected line when the selection is close to the top of the terminal.
  static const double _belowHandleClearance = 32;

  final _rootKey = GlobalKey();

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
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final selection = widget.controller.selection;
        if (selection == null) return const SizedBox.shrink();
        final text = widget.terminal.buffer.getText(selection);
        if (text.isEmpty) return const SizedBox.shrink();

        return SizedBox.expand(
          key: _rootKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final renderTerminal = _renderTerminal();
              final rootBox = _rootBox();
              if (widget.viewKey != null &&
                  (renderTerminal == null || rootBox == null)) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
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
                size.width - _barWidth - _edgePadding,
              );
              final left = (anchorX - _barWidth / 2)
                  .clamp(_edgePadding, maxLeft)
                  .toDouble();
              var top = _edgePadding;
              if (selectionTop != null && selectionBottom != null) {
                final above = selectionTop - _barHeight - _edgePadding;
                if (above >= _edgePadding) {
                  top = above;
                } else {
                  top = selectionBottom + _edgePadding + _belowHandleClearance;
                }
                final maxTop = math.max(
                  _edgePadding,
                  size.height - _barHeight - _edgePadding,
                );
                top = top.clamp(_edgePadding, maxTop).toDouble();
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
                      elevation: 4,
                      borderRadius: BorderRadius.circular(10),
                      color: colorScheme.surfaceContainerHigh,
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildButton(
                            icon: Icons.copy,
                            tooltip: widget.copyTooltip,
                            onTap: () => widget.onCopy(text),
                            color: colorScheme.onSurfaceVariant,
                          ),
                          _buildButton(
                            icon: Icons.paste,
                            tooltip: widget.pasteTooltip,
                            onTap: widget.onPaste,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          _buildButton(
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
          ),
        );
      },
    );
  }

  Widget _buildButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    required Color color,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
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
