import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/temporary_directory.dart';

void main() {
  test('startup pruning removes stale upload staging and keeps fresh data', (
    ) async {
    final root = await Directory.systemTemp.createTemp('wterm-prune-');
    addTearDown(() => root.delete(recursive: true));
    final stale = Directory('${root.path}/wterm-upload-stale')
      ..createSync();
    File('${stale.path}/payload').writeAsStringSync('old');
    final unrelated = Directory('${root.path}/unrelated')..createSync();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final fresh = Directory('${root.path}/wterm-upload-fresh')
      ..createSync();
    await pruneStalePreviewFiles(
      root: root,
      maxAge: const Duration(milliseconds: 60),
    );
    expect(stale.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(unrelated.existsSync(), isTrue);
  });
  test(
    'scheduled shared cleanup removes the export after the grace period',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'wterm-share-cleanup-',
      );
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/payload.bin')..writeAsStringSync('data');
      scheduleSharedFileCleanup(file, delay: const Duration(milliseconds: 50));
      expect(file.existsSync(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(file.existsSync(), isFalse);
    },
  );
}
