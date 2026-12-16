import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:xterm/xterm.dart';

void main() {
  test('tmux mouse wheel and drag use standard SGR codes', () {
    final terminal = Terminal();
    String? output;
    terminal.onOutput = (data) => output = data;

    terminal.write('\x1b[?1000h\x1b[?1006h');
    expect(terminal.mouseMode, MouseMode.upDownScroll);
    expect(terminal.mouseReportMode, MouseReportMode.sgr);

    expect(
      terminal.mouseInput(
        TerminalMouseButton.wheelUp,
        TerminalMouseButtonState.down,
        const CellOffset(2, 3),
      ),
      isTrue,
    );
    expect(output, '\x1b[<64;3;4M');
    terminal.mouseInput(
      TerminalMouseButton.wheelDown,
      TerminalMouseButtonState.down,
      const CellOffset(2, 3),
    );
    expect(output, '\x1b[<65;3;4M');

    terminal.write('\x1b[?1002h');
    expect(terminal.mouseMode, MouseMode.upDownScrollDrag);
    terminal.mouseInput(
      TerminalMouseButton.left,
      TerminalMouseButtonState.down,
      const CellOffset(4, 5),
    );
    expect(output, '\x1b[<0;5;6M');
    terminal.mouseInput(
      TerminalMouseButton.left,
      TerminalMouseButtonState.moved,
      const CellOffset(6, 5),
    );
    expect(output, '\x1b[<32;7;6M');
    terminal.mouseInput(
      TerminalMouseButton.left,
      TerminalMouseButtonState.up,
      const CellOffset(6, 5),
    );
    expect(output, '\x1b[<0;7;6m');
    expect(
      terminal.mouseInput(
        TerminalMouseButton.none,
        TerminalMouseButtonState.moved,
        const CellOffset(6, 5),
      ),
      isFalse,
    );

    terminal.write('\x1b[?1003h');
    expect(
      terminal.mouseInput(
        TerminalMouseButton.none,
        TerminalMouseButtonState.moved,
        const CellOffset(1, 2),
      ),
      isTrue,
    );
    expect(output, '\x1b[<35;2;3M');
  });

  test('normal mouse reports keep one-based coordinates', () {
    final terminal = Terminal();
    String? output;
    terminal.onOutput = (data) => output = data;
    terminal.write('\x1b[?1000h');
    terminal.mouseInput(
      TerminalMouseButton.left,
      TerminalMouseButtonState.down,
      const CellOffset(1, 2),
    );
    expect(
      output,
      '\x1b[M ${String.fromCharCode(34)}${String.fromCharCode(35)}',
    );
  });

  test('ctrl+bracket sends ESC for tmux copy mode prefix', () {
    final terminal = Terminal();
    String? output;
    terminal.onOutput = (data) => output = data;
    expect(terminal.keyInput(TerminalKey.keyB, ctrl: true), isTrue);
    expect(output, '\x02');
    expect(terminal.keyInput(TerminalKey.bracketLeft, ctrl: true), isTrue);
    expect(output, '\x1b');
  });

  test('OSC 52 copies tmux selections to the clipboard', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    String? clipboard;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final session = TerminalSession.inMemory(
      host: 'fixture',
      username: 'fixture',
      onEnded: () {},
    );
    final encoded = base64Encode(utf8.encode('tmux copied text'));
    session.terminal.write('\x1b]52;c;$encoded\x07');
    await Future<void>.delayed(Duration.zero);
    expect(clipboard, 'tmux copied text');
  });
}
