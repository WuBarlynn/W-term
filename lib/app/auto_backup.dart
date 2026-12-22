import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'secure_store.dart';
import 'package:path_provider/path_provider.dart';

import 'identity_store.dart';

enum AutoBackupStatus { created, skipped, failed }

class AutoBackupResult {
  final AutoBackupStatus status;
  final File? file;
  final DateTime? lastSuccess;
  final String? message;
  final String? warning;

  const AutoBackupResult({
    required this.status,
    this.file,
    this.lastSuccess,
    this.message,
    this.warning,
  });
}

/// Rotating local backups encrypted with a random key held by the system
/// keystore. The key never enters the backup directory or logs.
class AutoBackupService extends ChangeNotifier {
  static const _keyName = 'wterm.auto-backup.key.v1';
  static const _maxFiles = 5;
  static const _minimumInterval = Duration(hours: 24);

  final Future<Directory> Function() _directory;
  final FlutterSecureStorage storage;
  final Random _random;
  final Future<String?> Function()? keyReader;
  final Future<void> Function(String value)? keyWriter;
  AutoBackupResult? lastResult;

  AutoBackupService({
    Future<Directory> Function()? directory,
    this.storage = const WTermSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.unlocked_this_device,
      ),
    ),
    Random? random,
    this.keyReader,
    this.keyWriter,
  }) : _directory =
           directory ??
           (() async {
             final root = await getApplicationSupportDirectory();
             return Directory('${root.path}/backups');
           }),
       _random = random ?? Random.secure();

  Future<List<File>> _scan() async {
    final directory = await _directory();
    if (!await directory.exists()) return const [];
    final files = await directory
        .list()
        .where(
          (entity) => entity is File && entity.path.endsWith('.wterm-backup'),
        )
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<List<File>> list() async {
    try {
      return await _scan();
    } catch (_) {
      return const [];
    }
  }

  Future<String> _backupKey() async {
    final existing = await (keyReader != null
        ? keyReader!()
        : storage.read(key: _keyName));
    if (existing != null && existing.isNotEmpty) return existing;
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    final key = base64Encode(bytes);
    if (keyWriter != null) {
      await keyWriter!(key);
    } else {
      await storage.write(key: _keyName, value: key);
    }
    return key;
  }

  static String _describe(Object error) {
    final text = '$error';
    if (text.contains('-34018') ||
        text.contains('entitlement') ||
        text.contains('Keychain')) {
      return '系统安全存储不可用，无法保存或读取自动备份密钥';
    }
    if (text.contains('No space left') || text.contains('ENOSPC')) {
      return '磁盘空间不足，无法写入自动备份';
    }
    if (text.contains('Permission') ||
        text.contains('denied') ||
        text.contains('Operation not permitted')) {
      return '没有自动备份目录的读写权限';
    }
    final clean = text.replaceFirst(RegExp(r'^Exception: '), '').trim();
    return '自动备份失败：${clean.length > 160 ? '${clean.substring(0, 160)}…' : clean}';
  }

  Future<AutoBackupResult> ensureRecent(
    VaultMaintenance store, {
    bool force = false,
  }) async {
    AutoBackupResult result;
    try {
      final files = await _scan();
      final lastSuccess = files.isEmpty
          ? null
          : await files.first.lastModified();
      if (!force &&
          lastSuccess != null &&
          DateTime.now().difference(lastSuccess) < _minimumInterval) {
        result = AutoBackupResult(
          status: AutoBackupStatus.skipped,
          lastSuccess: lastSuccess,
        );
      } else {
        final directory = await _directory();
        await directory.create(recursive: true);
        final now = DateTime.now();
        String two(int value) => value.toString().padLeft(2, '0');
        final name =
            'auto-${now.year}${two(now.month)}${two(now.day)}-'
            '${two(now.hour)}${two(now.minute)}${two(now.second)}.wterm-backup';
        final file = File('${directory.path}/$name');
        await store.exportBackup(file.path, await _backupKey());
        final pruneFailures = await _prune();
        result = AutoBackupResult(
          status: AutoBackupStatus.created,
          file: file,
          lastSuccess: await file.lastModified(),
          warning: pruneFailures == 0
              ? null
              : '备份已创建，但有 $pruneFailures 个旧备份未能清理',
        );
      }
    } catch (error) {
      DateTime? lastSuccess;
      try {
        final files = await _scan();
        lastSuccess = files.isEmpty ? null : await files.first.lastModified();
      } catch (_) {
        // Keep the failure visible even when the directory cannot be read.
      }
      result = AutoBackupResult(
        status: AutoBackupStatus.failed,
        lastSuccess: lastSuccess,
        message: _describe(error),
      );
    }
    lastResult = result;
    notifyListeners();
    return result;
  }

  Future<int> restore(File file, VaultMaintenance store) async {
    final key = await (keyReader != null
        ? keyReader!()
        : storage.read(key: _keyName));
    if (key == null || key.isEmpty) {
      throw StateError('本机自动备份密钥已丢失，无法恢复该备份');
    }
    return store.restoreBackup(file.path, key);
  }

  Future<int> _prune() async {
    var failures = 0;
    List<File> files;
    try {
      files = await _scan();
    } catch (_) {
      return 1;
    }
    for (var index = _maxFiles; index < files.length; index++) {
      try {
        await files[index].delete();
      } catch (_) {
        failures++;
      }
    }
    return failures;
  }
}

final autoBackup = AutoBackupService();
