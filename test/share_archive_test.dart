import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/share_archive.dart';
import 'package:wterm/app/transfer_cancel.dart';

void main() {
  test('share archive cancellation is recognized as transfer cancellation', () {
    expect(isTransferCancelled(const ShareArchiveCancelled()), isTrue);
    expect(isTransferCancelled(StateError('传输已取消')), isTrue);
    expect(isTransferCancelled(StateError('other')), isFalse);
  });

  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('wterm-share-archive-');
  });
  tearDown(() async {
    await root.delete(recursive: true).catchError((Object _) => root);
  });

  test('packages files, nested and empty directories', () async {
    final folder = Directory('${root.path}/alpha')..createSync();
    File('${folder.path}/one.txt').writeAsStringSync('one');
    Directory('${folder.path}/nested').createSync();
    File('${folder.path}/nested/two.txt').writeAsStringSync('two');
    Directory('${folder.path}/empty').createSync();
    File('${root.path}/notes.md').writeAsStringSync('notes');
    final zipPath = '${root.path}/out/share.zip';
    final progress = <double>[];

    await createShareArchive(zipPath, [
      ShareArchiveEntry(
        localPath: folder.path,
        name: 'alpha',
        isDirectory: true,
      ),
      ShareArchiveEntry(
        localPath: '${root.path}/notes.md',
        name: 'notes.md',
        isDirectory: false,
      ),
    ], onProgress: progress.add);

    expect(progress, isNotEmpty);
    expect(progress.last, 1.0);

    final archive = ZipDecoder().decodeBytes(await File(zipPath).readAsBytes());
    final names = archive.files.map((file) => file.name).toSet();
    expect(names, contains('alpha/one.txt'));
    expect(names, contains('alpha/nested/two.txt'));
    expect(names.any((name) => name.startsWith('alpha/empty')), isTrue);
    expect(names, contains('notes.md'));
    final one = archive.files.firstWhere(
      (file) => file.name == 'alpha/one.txt',
    );
    expect(String.fromCharCodes(one.content as List<int>), 'one');
  });

  test('cancellation removes the partial archive', () async {
    final folder = Directory('${root.path}/alpha')..createSync();
    File('${folder.path}/one.txt').writeAsStringSync('one');
    final zipPath = '${root.path}/out/share.zip';

    await expectLater(
      createShareArchive(zipPath, [
        ShareArchiveEntry(
          localPath: folder.path,
          name: 'alpha',
          isDirectory: true,
        ),
      ], isCancelled: () => true),
      throwsA(isA<ShareArchiveCancelled>()),
    );
    expect(File(zipPath).existsSync(), isFalse);
  });
}
