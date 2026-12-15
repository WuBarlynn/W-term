import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/terminal_session.dart';

class RoutingSession extends TerminalSession {
  RoutingSession()
    : super.offline(host: 'example.com', username: 'alice', onEnded: () {});
  final inputs = <String>[];
  final sent = <String>[];

  @override
  void sendInput(String text, {bool record = true}) => inputs.add(text);

  @override
  void send(String text, {bool record = true}) => sent.add(text);
}

class LiveRoutingSession extends TerminalSession {
  LiveRoutingSession()
    : super.inMemory(host: 'example.com', username: 'alice', onEnded: () {});
  final direct = <String>[];
  @override
  void send(String text, {bool record = false}) => direct.add(text);
}

void main() {
  test('terminal input is routed through the session, not a pane', () {
    final session = RoutingSession();
    session.terminal.textInput('ls -la\r');
    expect(session.inputs, ['ls -la\r']);
    // The route survives pane disposal because nothing in the widget tree
    // replaces terminal.onOutput.
    expect(session.terminal.onOutput, isNotNull);
  });

  test('terminal protocol replies are never broadcast as user input', () {
    final session = RoutingSession();
    session.terminal.write('\x1b[c');
    expect(session.inputs, isEmpty);
    expect(session.sent, isNotEmpty);
    session.terminal.textInput('echo hi');
    expect(session.inputs, ['echo hi']);
  });

  test('hooks, snippets and ZMODEM commands stay on the current session', () {
    final source = LiveRoutingSession();
    final target = LiveRoutingSession();
    source.broadcastTargets = () => [target];
    source.terminal.textInput('ls\r');
    expect(source.direct, ['ls\r']);
    expect(target.direct, ['ls\r']);
    source.direct.clear();
    target.direct.clear();
    source.sendCommandToCurrentSession('rz');
    source.pasteToCurrentSession('echo');
    source.sendToCurrentSession('sz file\n', record: true);
    expect(source.direct, ['rz\n', 'echo', 'sz file\n']);
    expect(target.direct, isEmpty);
  });
}
