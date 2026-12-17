import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  test('wrapped command copy has no inserted newlines at any split width', () {
    final terminal = Terminal();
    terminal.resize(10, 8);
    const command =
        'echo 0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
    terminal.write(command);
    terminal.write('\r\n');
    terminal.write('next');
    String copyCommand() {
      final lines = terminal.buffer.lines;
      var endLine = 0, endCol = 0;
      for (var y = 0; y < lines.length; y++) {
        if (lines[y].getText().startsWith('next')) {
          endLine = y;
          endCol = 0;
          break;
        }
      }
      return terminal.buffer.getText(
        BufferRangeLine(const CellOffset(0, 0), CellOffset(endCol, endLine)),
      );
    }

    for (final width in [12, 8, 5, 25, 10, 27, 30, 60, 15, 70]) {
      terminal.resize(width, 8);
      final copied = copyCommand();
      expect(
        copied,
        '$command\n',
        reason: 'width $width: ${copied.replaceAll('\n', r'\n')}',
      );
    }
  });

  test('line erase during shell redraw keeps soft-wrap join', () {
    final terminal = Terminal();
    terminal.resize(10, 5);
    terminal.write('abcdefghijklmnopqrst');
    terminal.write('\r\x1b[K');
    terminal.write('klmnopqrst');
    expect(terminal.buffer.lines[1].isWrapped, isTrue);
    final text = terminal.buffer.getText(
      BufferRangeLine(const CellOffset(0, 0), const CellOffset(10, 1)),
    );
    expect(text, 'abcdefghijklmnopqrst');
  });
}
