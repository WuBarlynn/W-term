import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/keyword_highlights.dart';
import 'package:wterm/app/terminal_search_index.dart';

void main() {
  test('terminal search and highlight performance evidence', () {
    for (final size in [1000, 10000, 50000]) {
      final lines = [
        for (var i = 0; i < size; i++)
          i == size - 1 ? 'ERROR needle at end' : 'line $i normal output',
      ];
      final naive = Stopwatch()..start();
      final naiveMatches = <int>[];
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].toLowerCase().contains('needle')) naiveMatches.add(i);
      }
      naive.stop();

      final indexed = Stopwatch()..start();
      final index = TerminalSearchIndex(lines);
      final matches = index.search('needle', caseSensitive: false);
      indexed.stop();

      final cached = Stopwatch()..start();
      final cachedMatches = index.search('needle', caseSensitive: false);
      cached.stop();
      expect(matches, [size - 1]);
      expect(identical(matches, cachedMatches), isTrue);

      // ignore: avoid_print
      print(
        'search $size lines: naive=${(naive.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'indexed=${(indexed.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'cached=${(cached.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms '
        'naiveMatches=${naiveMatches.length}',
      );
    }

    final texts = [
      for (var i = 0; i < 3000; i++)
        i % 50 == 0 ? 'ERROR timeout on worker $i' : 'normal line $i',
    ];
    final keywordWatch = Stopwatch()..start();
    final keywords = findKeywordMatches(texts, ['error', 'timeout']);
    keywordWatch.stop();
    final regexWatch = Stopwatch()..start();
    final regex = findRegexMatches(texts, [
      const KeywordHighlightRule([], r'error|timeout'),
    ], {});
    regexWatch.stop();
    final signatureWatch = Stopwatch()..start();
    Object.hashAll(texts);
    signatureWatch.stop();
    expect(keywords, isNotEmpty);
    expect(regex, isNotEmpty);
    // ignore: avoid_print
    print(
      'highlight 3000 lines: keywords=${(keywordWatch.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
      'regex=${(regexWatch.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
      'signature=${(signatureWatch.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms',
    );
  });
}
