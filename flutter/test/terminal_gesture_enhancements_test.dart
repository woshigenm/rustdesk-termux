import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';
// ignore: implementation_imports
import 'package:xterm/src/ui/render.dart';

const _terminalSize = Size(400, 300);

Widget _harness(
  Terminal terminal,
  TerminalController controller,
  GlobalKey<TerminalViewState> viewKey, {
  ScrollController? scrollController,
  void Function(TapUpDetails, CellOffset)? onTapUp,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: _terminalSize.width,
          height: _terminalSize.height,
          child: TerminalView(
            terminal,
            key: viewKey,
            controller: controller,
            scrollController: scrollController,
            onTapUp: onTapUp,
          ),
        ),
      ),
    ),
  );
}

RenderTerminal _renderTerminal(GlobalKey<TerminalViewState> viewKey) =>
    viewKey.currentState!.renderTerminal;

Offset _cellCenter(RenderTerminal renderTerminal, CellOffset cell) {
  return renderTerminal.localToGlobal(
    renderTerminal.getOffset(cell) +
        Offset(
          renderTerminal.cellSize.width / 2,
          renderTerminal.cellSize.height / 2,
        ),
  );
}

Future<void> _doubleTapAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(position);
  await tester.pump();
}

Future<TestGesture> _longPressAt(
  WidgetTester tester,
  Offset position,
) async {
  final gesture = await tester.startGesture(position);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  return gesture;
}

void main() {
  testWidgets('single tap clears selection without invoking tap callback',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('hello world');
    controller.setSelection(
      terminal.buffer.createAnchorFromOffset(const CellOffset(0, 0)),
      terminal.buffer.createAnchorFromOffset(const CellOffset(5, 0)),
    );
    final viewKey = GlobalKey<TerminalViewState>();
    var taps = 0;
    await tester.pumpWidget(
      _harness(terminal, controller, viewKey, onTapUp: (_, __) => taps++),
    );
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    await tester.tapAt(_cellCenter(renderTerminal, const CellOffset(2, 0)));
    await tester.pump();

    expect(controller.selection, isNull);
    expect(taps, 0);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('single tap without selection keeps normal tap behavior',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('hello world');
    final viewKey = GlobalKey<TerminalViewState>();
    CellOffset? tappedCell;
    var taps = 0;
    await tester.pumpWidget(
      _harness(
        terminal,
        controller,
        viewKey,
        onTapUp: (_, cell) {
          taps++;
          tappedCell = cell;
        },
      ),
    );
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    await tester.tapAt(_cellCenter(renderTerminal, const CellOffset(4, 0)));
    await tester.pump();

    expect(controller.selection, isNull);
    expect(taps, 1);
    expect(tappedCell, const CellOffset(4, 0));
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('tap with selection under mouse reporting sends no remote click',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    final output = <String>[];
    terminal.onOutput = output.add;
    terminal.write('\x1b[?1002h\x1b[?1006hhello');
    controller.setSelection(
      terminal.buffer.createAnchorFromOffset(const CellOffset(0, 0)),
      terminal.buffer.createAnchorFromOffset(const CellOffset(5, 0)),
    );
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(_harness(terminal, controller, viewKey));
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    await tester.tapAt(_cellCenter(renderTerminal, const CellOffset(2, 0)));
    await tester.pump();

    expect(controller.selection, isNull);
    expect(output, isEmpty);

    // A normal click without a selection still reaches the remote terminal.
    await tester.pump(kDoubleTapTimeout);
    await tester.tapAt(_cellCenter(renderTerminal, const CellOffset(2, 0)));
    await tester.pump();
    expect(output, ['\x1b[<0;3;1M', '\x1b[<0;3;1m']);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('double tap selects word and replaces existing selection',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('ab cd');
    controller.setSelection(
      terminal.buffer.createAnchorFromOffset(const CellOffset(0, 0)),
      terminal.buffer.createAnchorFromOffset(const CellOffset(2, 0)),
    );
    final viewKey = GlobalKey<TerminalViewState>();
    var taps = 0;
    await tester.pumpWidget(
      _harness(terminal, controller, viewKey, onTapUp: (_, __) => taps++),
    );
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    await _doubleTapAt(
      tester,
      _cellCenter(renderTerminal, const CellOffset(4, 0)),
    );

    expect(terminal.buffer.getText(controller.selection), 'cd');
    expect(taps, 0);
  });

  testWidgets('double tap and long press on whitespace select that cell',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('ab cd');
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(_harness(terminal, controller, viewKey));
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    final whitespace = _cellCenter(renderTerminal, const CellOffset(2, 0));
    await _doubleTapAt(tester, whitespace);
    expect(terminal.buffer.getText(controller.selection), ' ');

    await tester.pump(kDoubleTapTimeout);
    final gesture = await _longPressAt(tester, whitespace);
    expect(terminal.buffer.getText(controller.selection), ' ');
    await gesture.up();
    await tester.pump();
  });

  testWidgets('long press drag extends selection by characters',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('ab cd');
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(_harness(terminal, controller, viewKey));
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    final gesture = await _longPressAt(
      tester,
      _cellCenter(renderTerminal, const CellOffset(0, 0)),
    );
    expect(terminal.buffer.getText(controller.selection), 'ab');

    await gesture.moveTo(
      _cellCenter(renderTerminal, const CellOffset(4, 0)),
    );
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'ab cd');

    await gesture.up();
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('long press drag from whitespace keeps the start cell',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('ab cd');
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(_harness(terminal, controller, viewKey));
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    final gesture = await _longPressAt(
      tester,
      _cellCenter(renderTerminal, const CellOffset(2, 0)),
    );
    expect(terminal.buffer.getText(controller.selection), ' ');

    await gesture.moveTo(
      _cellCenter(renderTerminal, const CellOffset(0, 0)),
    );
    await tester.pump();
    expect(terminal.buffer.getText(controller.selection), 'ab ');

    await gesture.up();
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('double tap uses scroll offset when selecting a word',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    final lines = List.generate(
      80,
      (index) => index == 79 ? 'lastword here' : 'line $index',
    );
    terminal.write(lines.join('\r\n'));
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(
      _harness(
        terminal,
        controller,
        viewKey,
        scrollController: scrollController,
      ),
    );
    await tester.pump();

    scrollController.jumpTo(scrollController.position.maxScrollExtent);
    await tester.pump();
    final renderTerminal = _renderTerminal(viewKey);
    final target = const CellOffset(1, 79);
    final local = renderTerminal.getOffset(target);
    expect(local.dy, greaterThanOrEqualTo(0));
    expect(local.dy, lessThan(renderTerminal.size.height));

    await _doubleTapAt(tester, _cellCenter(renderTerminal, target));
    expect(terminal.buffer.getText(controller.selection), 'lastword');
  });

  testWidgets('selection tap does not change suspended pointer input state',
      (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    addTearDown(controller.dispose);
    terminal.write('hello');
    controller.setSelection(
      terminal.buffer.createAnchorFromOffset(const CellOffset(0, 0)),
      terminal.buffer.createAnchorFromOffset(const CellOffset(5, 0)),
    );
    controller.setSuspendPointerInput(true);
    final viewKey = GlobalKey<TerminalViewState>();
    await tester.pumpWidget(_harness(terminal, controller, viewKey));
    await tester.pump();

    final renderTerminal = _renderTerminal(viewKey);
    await tester.tapAt(_cellCenter(renderTerminal, const CellOffset(2, 0)));
    await tester.pump();

    expect(controller.selection, isNull);
    expect(controller.suspendedPointerInputs, isTrue);
    await tester.pump(kDoubleTapTimeout);
  });
}
