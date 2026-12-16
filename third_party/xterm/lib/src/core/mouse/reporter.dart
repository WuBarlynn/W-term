import 'package:xterm/src/core/buffer/cell_offset.dart';
import 'package:xterm/src/core/mouse/mode.dart';
import 'package:xterm/src/core/mouse/button.dart';
import 'package:xterm/src/core/mouse/button_state.dart';

abstract class MouseReporter {
  static String report(
    TerminalMouseButton button,
    TerminalMouseButtonState state,
    CellOffset position,
    MouseReportMode reportMode, {
    int modifiers = 0,
  }) {
    // x and y offsets have to be incremented by 1 as the offset is 0-based;
    // mouse positions are reported using 1-based coordinates.
    final x = position.x + 1;
    final y = position.y + 1;
    final moved = state == TerminalMouseButtonState.moved;
    final motion = moved ? 32 : 0;
    switch (reportMode) {
      case MouseReportMode.normal:
      case MouseReportMode.utf:
        // Button 3 signals release in the byte-encoded protocols.
        final baseButton = state == TerminalMouseButtonState.up ? 3 : button.id;
        final buttonCode = baseButton | motion | modifiers;
        // The button code is shifted by 32 to produce a printable character.
        final btn = String.fromCharCode(32 + buttonCode);
        // Normal mode only supports a maximum position of 223, while utf
        // supports positions up to 2015. Both modes send a null byte if the
        // position exceeds that limit.
        final col = (reportMode == MouseReportMode.normal && x > 223) ||
                (reportMode == MouseReportMode.utf && x > 2015)
            ? '\x00'
            : String.fromCharCode(32 + x);
        final row = (reportMode == MouseReportMode.normal && y > 223) ||
                (reportMode == MouseReportMode.utf && y > 2015)
            ? '\x00'
            : String.fromCharCode(32 + y);
        return "\x1b[M$btn$col$row";
      case MouseReportMode.sgr:
        final buttonCode = button.id | motion | modifiers;
        final upDown = state == TerminalMouseButtonState.up ? 'm' : 'M';
        return "\x1b[<$buttonCode;$x;$y$upDown";
      case MouseReportMode.urxvt:
        final baseButton = state == TerminalMouseButtonState.up ? 3 : button.id;
        final buttonCode = baseButton | motion | modifiers;
        return "\x1b[${32 + buttonCode};$x;${y}M";
    }
  }
}
