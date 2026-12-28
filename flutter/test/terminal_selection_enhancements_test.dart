import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/terminal_selection_handles.dart';
import 'package:flutter_hbb/mobile/terminal_selection_toolbar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

const _startHandleKey = ValueKey('terminal-selection-handle-start');
const _endHandleKey = ValueKey('terminal-selection-handle-end');
const _toolbarKey = ValueKey('terminal-selection-toolbar');
const _copyKey = ValueKey('terminal-selection-toolbar-copy');
const _pasteKey = ValueKey('terminal-selection-toolbar-paste');
const _closeKey = ValueKey('terminal-selection-toolbar-close');

Widget _harness({
  required Terminal terminal,
  required TerminalController controller,
  required GlobalKey<TerminalViewState> viewKey,
  required ScrollController scrollController,
  ValueChanged<String>? onCopy,
  VoidCallback? onPaste,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 400,
          height: 300,
          child: Stack(
            children: [
              Positioned.fill(
                child: TerminalView(
                  terminal,
                  key: viewKey,
                  controller: controller,
                  scrollController: scrollController,
                ),
              ),
              Positioned.fill(
                child: TerminalSelectionHandles(
                  terminal: terminal,
                  controller: controller,
                  viewKey: viewKey,
                ),
              ),
              Positioned.fill(
                child: TerminalSelectionToolbar(
                  terminal: terminal,
                  controller: controller,
                  onCopy: onCopy ?? (_) {},
                  onPaste: onPaste ?? () {},
                  viewKey: viewKey,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void _select(
  Terminal terminal,
  TerminalController controller,
  CellOffset begin,
  CellOffset end,
) {
  controller.setSelection(
    terminal.buffer.createAnchorFromOffset(begin),
    terminal.buffer.createAnchorFromOffset(end),
  );
}

void main() {
  testWidgets('selection handles and compact toolbar render with selection',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    final scrollController = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scrollController.dispose);
    terminal.write('hello world');
    final viewKey = GlobalKey<TerminalViewState>();

    await tester.pumpWidget(
      _harness(
        terminal: terminal,
        controller: controller,
        viewKey: viewKey,
        scrollController: scrollController,
      ),
    );
    await tester.pump();
    _select(
        terminal, controller, const CellOffset(0, 0), const CellOffset(5, 0));
    await tester.pump();

    final startFinder = find.byKey(_startHandleKey);
    final endFinder = find.byKey(_endHandleKey);
    final toolbarFinder = find.byKey(_toolbarKey);
    expect(startFinder, findsOneWidget);
    expect(endFinder, findsOneWidget);
    expect(toolbarFinder, findsOneWidget);
    expect(find.byIcon(Icons.copy), findsOneWidget);
    expect(find.byIcon(Icons.paste), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);

    final startRect = tester.getRect(startFinder);
    final endRect = tester.getRect(endFinder);
    expect(startRect.width, greaterThanOrEqualTo(40));
    expect(startRect.height, greaterThanOrEqualTo(40));
    expect(endRect.width, greaterThanOrEqualTo(40));
    expect(startRect.center.dx, lessThan(endRect.center.dx));

    final toolbarRect = tester.getRect(toolbarFinder);
    expect(toolbarRect.height, closeTo(34, 0.01));
    final toolbarMaterial = tester.widget<Material>(toolbarFinder);
    expect(toolbarMaterial.borderRadius, BorderRadius.circular(17));
    // Selection is at the top edge, so the toolbar drops below the selection
    // and clears the handles hanging under the selected line.
    expect(toolbarRect.top, greaterThanOrEqualTo(endRect.bottom));
    expect(toolbarRect.left, greaterThanOrEqualTo(0));
    expect(toolbarRect.right, lessThanOrEqualTo(400));
    expect(toolbarRect.bottom, lessThanOrEqualTo(300));

    controller.clearSelection();
    await tester.pump();
    expect(startFinder, findsNothing);
    expect(endFinder, findsNothing);
    expect(toolbarFinder, findsNothing);
  });

  testWidgets('floating toolbar copies, pastes and closes selection',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    final scrollController = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scrollController.dispose);
    terminal.write('hello');
    final viewKey = GlobalKey<TerminalViewState>();
    String? copied;
    var pasted = 0;

    await tester.pumpWidget(
      _harness(
        terminal: terminal,
        controller: controller,
        viewKey: viewKey,
        scrollController: scrollController,
        onCopy: (text) => copied = text,
        onPaste: () => pasted++,
      ),
    );
    await tester.pump();
    _select(
        terminal, controller, const CellOffset(0, 0), const CellOffset(5, 0));
    await tester.pump();

    await tester.tap(find.byKey(_copyKey));
    expect(copied, 'hello');
    await tester.tap(find.byKey(_pasteKey));
    expect(pasted, 1);
    await tester.tap(find.byKey(_closeKey));
    await tester.pump();
    expect(controller.selection, isNull);
    expect(find.byKey(_toolbarKey), findsNothing);
  });

  testWidgets('handles and toolbar follow scrolling and selection changes',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    final scrollController = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scrollController.dispose);
    final lines = List.generate(
      100,
      (i) => 'line $i ${'x' * 24}',
    );
    terminal.write(lines.join('\r\n'));
    final viewKey = GlobalKey<TerminalViewState>();

    await tester.pumpWidget(
      _harness(
        terminal: terminal,
        controller: controller,
        viewKey: viewKey,
        scrollController: scrollController,
      ),
    );
    await tester.pump();

    final renderTerminal = viewKey.currentState!.renderTerminal;
    final lineHeight = renderTerminal.lineHeight;
    final position = scrollController.position;
    expect(position.maxScrollExtent, greaterThan(lineHeight * 4));
    final firstVisibleRow = (position.pixels / lineHeight).floor();
    final visibleRows = (renderTerminal.size.height / lineHeight).ceil();
    final row = firstVisibleRow + visibleRows ~/ 2;
    expect(row, greaterThan(2));

    _select(terminal, controller, CellOffset(2, row), CellOffset(8, row));
    await tester.pump();

    final startFinder = find.byKey(_startHandleKey);
    final endFinder = find.byKey(_endHandleKey);
    final toolbarFinder = find.byKey(_toolbarKey);
    final startBefore = tester.getTopLeft(startFinder);
    final endBefore = tester.getTopLeft(endFinder);
    final toolbarBefore = tester.getTopLeft(toolbarFinder);

    scrollController.jumpTo(position.pixels - lineHeight * 2);
    await tester.pump();

    final startAfterScroll = tester.getTopLeft(startFinder);
    final endAfterScroll = tester.getTopLeft(endFinder);
    final toolbarAfterScroll = tester.getTopLeft(toolbarFinder);
    expect(startAfterScroll.dy, closeTo(startBefore.dy + lineHeight * 2, 0.5));
    expect(endAfterScroll.dy, closeTo(endBefore.dy + lineHeight * 2, 0.5));
    expect(
      toolbarAfterScroll.dy,
      closeTo(toolbarBefore.dy + lineHeight * 2, 0.5),
    );

    _select(terminal, controller, CellOffset(0, row), CellOffset(3, row));
    await tester.pump();

    final startAfterSelection = tester.getTopLeft(startFinder);
    final endAfterSelection = tester.getTopLeft(endFinder);
    final toolbarAfterSelection = tester.getTopLeft(toolbarFinder);
    expect(startAfterSelection.dx, lessThan(startAfterScroll.dx));
    expect(endAfterSelection.dx, lessThan(endAfterScroll.dx));
    expect(
        toolbarAfterSelection.dx, isNot(closeTo(toolbarAfterScroll.dx, 0.5)));
  });

  testWidgets('dragging handles updates selection without jumping',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    final scrollController = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scrollController.dispose);
    terminal.write('abcdef');
    final viewKey = GlobalKey<TerminalViewState>();

    await tester.pumpWidget(
      _harness(
        terminal: terminal,
        controller: controller,
        viewKey: viewKey,
        scrollController: scrollController,
      ),
    );
    await tester.pump();
    _select(
        terminal, controller, const CellOffset(1, 0), const CellOffset(4, 0));
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'bcd');

    final renderTerminal = viewKey.currentState!.renderTerminal;
    final cellWidth = renderTerminal.cellSize.width;
    final startFinder = find.byKey(_startHandleKey);
    final endFinder = find.byKey(_endHandleKey);

    final startGesture = await tester.startGesture(
      tester.getCenter(startFinder),
    );
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'bcd');
    await startGesture.moveBy(Offset(-cellWidth * 4, 0));
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'abcd');
    await startGesture.up();
    await tester.pump();

    _select(
        terminal, controller, const CellOffset(0, 0), const CellOffset(4, 0));
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'abcd');
    final endGesture = await tester.startGesture(tester.getCenter(endFinder));
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'abcd');
    await endGesture.moveBy(Offset(-cellWidth * 10, 0));
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'a');
    await endGesture.up();
    await tester.pump();
  });
}
