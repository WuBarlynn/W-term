import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/terminal_session.dart';

void main() {
  test(
    'offline session is ended and closes without a native connection',
    () async {
      final session = TerminalSession.offline(
        host: 'restored.example',
        username: 'restored',
        onEnded: () {},
      );
      expect(session.ended, isTrue);
      expect(session.title, 'restored@restored.example');
      session.send('ignored');
      await session.close();
    },
  );

  test('readBufferText supports tail and visible scope without connection', () {
    final session = TerminalSession.inMemory(
      host: 'buffer.example',
      username: 'tester',
      onEnded: () {},
    );
    session.terminal.write('alpha\r\nbeta\r\ngamma\r\n');
    final all = session.readBufferText();
    expect(all, contains('alpha'));
    expect(all, contains('gamma'));
    final tail = session.readBufferText(tail: 2);
    expect(tail, contains('beta'));
    expect(tail, contains('gamma'));
    expect(tail, isNot(contains('alpha')));
    expect(session.readBufferText(visibleOnly: true), isNotEmpty);
  });
}
