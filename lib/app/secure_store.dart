import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

/// Drop-in secure storage wrapper. On macOS all W Term secrets are kept in one
/// login-keychain item, so a signing identity change asks for authorization at
/// most once instead of once per setting. Legacy per-key items are read once
/// lazily, copied into the container and never accessed again.
///
/// A container that exists but cannot be understood (unknown version, damaged
/// JSON) is treated as read-only: the original bytes are never replaced by an
/// empty table, and every write fails loudly instead of losing secrets.
class WTermSecureStorage extends FlutterSecureStorage {
  const WTermSecureStorage({
    super.iOptions,
    super.aOptions,
    super.lOptions,
    super.wOptions,
    super.webOptions,
    super.mOptions,
  });

  static const containerKey = 'wterm.secure-container.v1';
  static const _containerOptions = MacOsOptions(
    accountName: 'W Term 安全存储',
    accessibility: KeychainAccessibility.unlocked_this_device,
    usesDataProtectionKeychain: false,
  );

  static Object? _boundPlatform;
  static _ContainerSnapshot? _snapshot;
  static Future<void> _queue = Future<void>.value();

  static void _bindPlatform() {
    final current = FlutterSecureStoragePlatform.instance;
    if (identical(current, _boundPlatform)) return;
    _boundPlatform = current;
    _snapshot = null;
    _queue = Future<void>.value();
  }

  @visibleForTesting
  static void debugResetCache() {
    _boundPlatform = null;
    _snapshot = null;
    _queue = Future<void>.value();
  }

  static Future<T> _locked<T>(Future<T> Function() action) async {
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    await previous.catchError((_) {});
    try {
      return await action();
    } finally {
      done.complete();
    }
  }

  bool get _useMacContainer => Platform.isMacOS;

  Future<String?> _containerRead(String key) =>
      super.read(key: key, mOptions: _containerOptions);

  Future<void> _containerWrite(String key, String value) =>
      super.write(key: key, value: value, mOptions: _containerOptions);

  /// Reads the container once. A malformed or unknown container is reported as
  /// non-writable instead of silently becoming an empty table.
  Future<_ContainerSnapshot> _load() async {
    final cached = _snapshot;
    if (cached != null) return cached;
    final raw = await _containerRead(containerKey);
    if (raw == null) {
      final absent = _ContainerSnapshot(
        <String, String?>{},
        _ContainerHealth.absent,
      );
      _snapshot = absent;
      return absent;
    }
    _ContainerSnapshot parsed;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['v'] == 1 && decoded['items'] is Map) {
        final items = <String, String?>{};
        var invalid = false;
        for (final entry in (decoded['items'] as Map).entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is! String || (value != null && value is! String)) {
            invalid = true;
            break;
          }
          // Only a JSON null is a delete tombstone; every other type is a
          // damaged container rather than something to reinterpret as null.
          items[key] = value as String?;
        }
        parsed = invalid
            ? const _ContainerSnapshot(
                <String, String?>{},
                _ContainerHealth.corrupt,
              )
            : _ContainerSnapshot(items, _ContainerHealth.valid);
      } else {
        parsed = const _ContainerSnapshot(
          <String, String?>{},
          _ContainerHealth.unknownVersion,
        );
      }
    } on FormatException {
      parsed = const _ContainerSnapshot(
        <String, String?>{},
        _ContainerHealth.corrupt,
      );
    }
    _snapshot = parsed;
    return parsed;
  }

  /// Persists a cloned table, then swaps it into the cache. A failed write
  /// leaves the previous cache untouched and forces the next operation to
  /// re-read the container, so unsaved values never become visible.
  Future<void> _persist(Map<String, String?> next) async {
    try {
      await _containerWrite(
        containerKey,
        jsonEncode({
          'v': 1,
          'items': {for (final entry in next.entries) entry.key: entry.value},
        }),
      );
    } catch (_) {
      _snapshot = null;
      rethrow;
    }
    _snapshot = _ContainerSnapshot(next, _ContainerHealth.valid);
  }

  Never _unwritable(_ContainerSnapshot snapshot) {
    final reason = switch (snapshot.health) {
      _ContainerHealth.unknownVersion => '格式版本不受支持',
      _ContainerHealth.corrupt => '内容已损坏',
      _ => '无法读取',
    };
    throw StateError('W Term 安全存储$reason；已保留原始数据，未写入任何更改');
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_useMacContainer) {
      return super.write(
        key: key,
        value: value,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    if (key == containerKey) {
      return super.write(
        key: key,
        value: value,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    _bindPlatform();
    await _locked(() async {
      final snapshot = await _load();
      if (!snapshot.writable) _unwritable(snapshot);
      final next = Map<String, String?>.of(snapshot.items);
      next[key] = value;
      await _persist(next);
    });
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_useMacContainer) {
      return super.read(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    if (key == containerKey) {
      return super.read(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    _bindPlatform();
    return _locked(() async {
      final snapshot = await _load();
      if (snapshot.items.containsKey(key)) return snapshot.items[key];
      final legacy = await super.read(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      // Damaged containers still serve legacy items for reading, but must not
      // be rewritten (that would drop secrets the wrapper cannot decode).
      if (!snapshot.writable) return legacy;
      final next = Map<String, String?>.of(snapshot.items);
      next[key] = legacy;
      if (legacy != null) {
        await _persist(next);
      } else {
        _snapshot = _ContainerSnapshot(next, _ContainerHealth.valid);
      }
      return legacy;
    });
  }

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_useMacContainer) {
      return super.containsKey(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    return await read(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        ) !=
        null;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_useMacContainer) {
      return super.delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    if (key == containerKey) {
      return super.delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    _bindPlatform();
    await _locked(() async {
      final snapshot = await _load();
      if (!snapshot.writable) _unwritable(snapshot);
      final next = Map<String, String?>.of(snapshot.items);
      // Keep a tombstone so a stale legacy item cannot resurrect this key.
      next[key] = null;
      await _persist(next);
    });
  }

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_useMacContainer) {
      return super.readAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    _bindPlatform();
    return _locked(() async {
      final snapshot = await _load();
      if (!snapshot.writable) {
        return _legacyItems(
          await super.readAll(
            iOptions: iOptions,
            aOptions: aOptions,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          ),
        );
      }
      if (snapshot.items.isEmpty) {
        final legacy = _legacyItems(
          await super.readAll(
            iOptions: iOptions,
            aOptions: aOptions,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          ),
        );
        if (legacy.isNotEmpty) {
          final next = Map<String, String?>.of(snapshot.items)
            ..addAll({
              for (final entry in legacy.entries) entry.key: entry.value,
            });
          await _persist(next);
          return legacy;
        }
        return const {};
      }
      return {
        for (final entry in snapshot.items.entries)
          if (entry.value != null) entry.key: entry.value!,
      };
    });
  }

  Map<String, String> _legacyItems(Map<String, String> raw) =>
      Map<String, String>.of(raw)..remove(containerKey);

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_useMacContainer) {
      return super.deleteAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    _bindPlatform();
    await _locked(() async {
      final snapshot = await _load();
      if (!snapshot.writable) _unwritable(snapshot);
      final legacy = await super.readAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      final next = Map<String, String?>.of(snapshot.items);
      for (final key in {...next.keys, ...legacy.keys}) {
        if (key != containerKey) next[key] = null;
      }
      await _persist(next);
    });
  }
}

enum _ContainerHealth { absent, valid, unknownVersion, corrupt }

class _ContainerSnapshot {
  final Map<String, String?> items;
  final _ContainerHealth health;
  const _ContainerSnapshot(this.items, this.health);

  bool get writable =>
      health == _ContainerHealth.absent || health == _ContainerHealth.valid;
}
