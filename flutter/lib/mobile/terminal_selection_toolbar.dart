import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

/// Floating action bar for the active terminal selection, similar to Termux's
/// text selection action mode.
class TerminalSelectionToolbar extends StatelessWidget {
  const TerminalSelectionToolbar({
    super.key,
    required this.terminal,
    required this.controller,
    required this.onCopy,
    required this.onPaste,
    this.copyTooltip = 'Copy to clipboard',
    this.pasteTooltip = 'Paste',
    this.closeTooltip = 'Close',
  });

  final Terminal terminal;
  final TerminalController controller;
  final ValueChanged<String> onCopy;
  final VoidCallback onPaste;
  final String copyTooltip;
  final String pasteTooltip;
  final String closeTooltip;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final selection = controller.selection;
        if (selection == null) return const SizedBox.shrink();
        final text = terminal.buffer.getText(selection);
        if (text.isEmpty) return const SizedBox.shrink();
        final colorScheme = Theme.of(context).colorScheme;
        return SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(24),
                color: colorScheme.surfaceContainerHigh,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.copy),
                      tooltip: copyTooltip,
                      color: colorScheme.onSurfaceVariant,
                      onPressed: () => onCopy(text),
                    ),
                    IconButton(
                      icon: const Icon(Icons.paste),
                      tooltip: pasteTooltip,
                      color: colorScheme.onSurfaceVariant,
                      onPressed: onPaste,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: closeTooltip,
                      color: colorScheme.onSurfaceVariant,
                      onPressed: controller.clearSelection,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
