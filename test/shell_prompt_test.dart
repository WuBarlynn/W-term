import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/shell_prompt.dart';

void main() {
  test('parses common user@host prompt directories', () {
    expect(parsePromptDirectory('root@iZ2zef17cs674dl38mflhnZ:/#'), '/');
    expect(parsePromptDirectory(r'alice@web:/var/log$'), '/var/log');
    expect(parsePromptDirectory(r'alice@web:~/project$'), '~/project');
    expect(parsePromptDirectory(r'user@host ~/my repo$'), isNull);
    expect(parsePromptDirectory(r'alice@web:/var/my repo$'), '/var/my repo');
  });
  test('parses standalone home prompts conservatively', () {
    expect(parsePromptDirectory(r'~/project$'), '~/project');
    expect(parsePromptDirectory(r'~$'), '~');
    expect(parsePromptDirectory(r'[~/project]$'), '~/project');
    expect(parsePromptDirectory(r'error ~/project$'), isNull);
    expect(parsePromptDirectory(r'build ok$'), isNull);
    expect(parsePromptDirectory('first line\n~/project\$'), isNull);
    expect(
      resolvePromptDirectory('~/project', home: '/home/alice'),
      '/home/alice/project',
    );
  });
  test('parses bracketed prompts and rejects command lines', () {
    expect(parsePromptDirectory(r'[alice@web ~/src]$'), '~/src');
    expect(parsePromptDirectory('[root@web /etc]#'), '/etc');
    expect(parsePromptDirectory('root@web:/var# ls -la'), isNull);
    expect(parsePromptDirectory('total 12'), isNull);
  });
  test('resolves absolute and home-relative directories', () {
    expect(resolvePromptDirectory('/var/log/'), '/var/log');
    expect(resolvePromptDirectory('/'), '/');
    expect(resolvePromptDirectory('~', home: '/root/'), '/root');
    expect(resolvePromptDirectory('~/app', home: '/root'), '/root/app');
    expect(resolvePromptDirectory('~/app'), isNull);
    expect(resolvePromptDirectory('relative'), isNull);
  });
}
