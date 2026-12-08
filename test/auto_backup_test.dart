import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/auto_backup.dart';
import 'package:wterm/app/identity_store.dart';

class _FakeVault implements VaultMaintenance {
  int exports = 0, restores = 0;
  String? lastKey, lastPath;
  bool failExport = false;

  @override
  Future<void> changePassword(String current, String next) async {}

  @override
  Future<void> exportBackup(String path, String password) async {
    exports++;
    lastPath = path;
    lastKey = password;
    if (failExport) throw const FileSystemException('disk full');
    await File(path).writeAsString('encrypted');
  }

  @override
  Future<int> restoreBackup(String path, String password) async {
    restores++;
    lastPath = path;
    lastKey = password;
    return 3;
  }
}

void main() {
  test('automatic backups rotate and respect the daily interval', () async {
    final directory = await Directory.systemTemp.createTemp('wterm-backup-');
    try {
      final store = _FakeVault();
      String? key;
      final service = AutoBackupService(
        directory: () async => directory,
        keyReader: () async => key,
        keyWriter: (value) async => key = value,
      );
      final first = await service.ensureRecent(store);
      expect(first.status, AutoBackupStatus.created);
      expect(await first.file!.readAsString(), 'encrypted');
      expect(first.lastSuccess, isNotNull);
      expect(store.exports, 1);
      expect(key, isNotEmpty);
      final skipped = await service.ensureRecent(store);
      expect(skipped.status, AutoBackupStatus.skipped);
      expect(skipped.lastSuccess, isNotNull);
      expect(
        await service.ensureRecent(store, force: true),
        isA<AutoBackupResult>(),
      );
      expect(store.exports, 2);

      for (var index = 0; index < 6; index++) {
        await File(
          '${directory.path}/auto-2020010${index + 1}-000000.wterm-backup',
        ).writeAsString('old');
      }
      await service.ensureRecent(store, force: true);
      expect((await service.list()).length, lessThanOrEqualTo(5));

      final restored = await service.restore(first.file!, store);
      expect(restored, 3);
      expect(store.restores, 1);
      expect(store.lastKey, key);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('failed backups stay visible and do not remove older backups', () async {
    final directory = await Directory.systemTemp.createTemp('wterm-backup-');
    try {
      final store = _FakeVault();
      String? key;
      final service = AutoBackupService(
        directory: () async => directory,
        keyReader: () async => key,
        keyWriter: (value) async => key = value,
      );
      final first = await service.ensureRecent(store);
      final oldFile = first.file!;
      store.failExport = true;
      final failed = await service.ensureRecent(store, force: true);
      expect(failed.status, AutoBackupStatus.failed);
      expect(failed.message, contains('自动备份失败'));
      expect(failed.lastSuccess, isNotNull);
      expect(await oldFile.exists(), isTrue);
      expect((await service.list()).length, 1);
      expect(service.lastResult?.status, AutoBackupStatus.failed);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'an unavailable backup key is reported without blocking startup',
    () async {
      final directory = await Directory.systemTemp.createTemp('wterm-backup-');
      try {
        final service = AutoBackupService(
          directory: () async => directory,
          keyReader: () async => throw StateError('-34018 entitlement missing'),
          keyWriter: (_) async {},
        );
        final result = await service.ensureRecent(_FakeVault(), force: true);
        expect(result.status, AutoBackupStatus.failed);
        expect(result.message, contains('安全存储不可用'));
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('restore refuses when the local backup key is absent', () async {
    final directory = await Directory.systemTemp.createTemp('wterm-backup-');
    try {
      final file = File('${directory.path}/auto-20200101-000000.wterm-backup');
      await file.writeAsString('encrypted');
      final service = AutoBackupService(
        directory: () async => directory,
        keyReader: () async => null,
        keyWriter: (_) async {},
      );
      await expectLater(
        service.restore(file, _FakeVault()),
        throwsA(isA<StateError>()),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
