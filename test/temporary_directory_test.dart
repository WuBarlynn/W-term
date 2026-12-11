import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/temporary_directory.dart';

void main() {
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
