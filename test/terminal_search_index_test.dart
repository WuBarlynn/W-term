import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/terminal_search_index.dart';

void main() {
  test('search index matches case-insensitively and caches results', () {
    final index = TerminalSearchIndex([
      'Error: denied',
      'error: timeout',
      '连接成功',
    ]);
    final first = index.search('error', caseSensitive: false);
    expect(first, [0, 1]);
    final second = index.search('error', caseSensitive: false);
    expect(identical(first, second), isTrue);
    expect(index.search('Error', caseSensitive: true), [0]);
    expect(index.search('成功', caseSensitive: false), [2]);
    expect(index.search('', caseSensitive: false), isEmpty);
  });

  test('fifty thousand lines stay searchable without rescanning rebuilds', () {
    final index = TerminalSearchIndex([
      for (var i = 0; i < 50000; i++)
        i == 49999 ? 'needle at the end' : 'line $i',
    ]);
    final watch = Stopwatch()..start();
    final matches = index.search('needle', caseSensitive: false);
    watch.stop();
    expect(matches, [49999]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(
      identical(matches, index.search('needle', caseSensitive: false)),
      isTrue,
    );
  });
}
