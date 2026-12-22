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
  static Map<String, String?>? _items;
  static Future<void> _queue = Future<void>.value();

  static void _bindPlatform() {
    final current = FlutterSecureStoragePlatform.instance;
    if (identical(current, _boundPlatform)) return;
    _boundPlatform = current;
    _items = null;
    _queue = Future<void>.value();
  }

  @visibleForTesting
  static void debugResetCache() {
    _boundPlatform = null;
    _items = null;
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

  Future<Map<String, String?>> _load() async {
    final cached = _items;
    if (cached != null) return cached;
    final items = <String, String?>{};
    final raw = await _containerRead(containerKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['v'] == 1 && decoded['items'] is Map) {
          for (final entry in (decoded['items'] as Map).entries) {
            final key = entry.key;
            if (key is! String) continue;
            final value = entry.value;
            items[key] = value is String ? value : null;
          }
        }
      } catch (_) {
        // Keep legacy items readable if the container is malformed.
      }
    }
    _items = items;
    return items;
  }

  Future<void> _store(Map<String, String?> items) async {
    await _containerWrite(
      containerKey,
      jsonEncode({
        'v': 1,
        'items': {for (final entry in items.entries) entry.key: entry.value},
      }),
    );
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
      final items = await _load();
      items[key] = value;
      await _store(items);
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
      final items = await _load();
      if (items.containsKey(key)) return items[key];
      final legacy = await super.read(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      items[key] = legacy;
      if (legacy != null) await _store(items);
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
      final items = await _load();
      items[key] = null;
      await _store(items);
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
      final items = await _load();
      if (items.isEmpty) {
        final legacy = await super.readAll(
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        legacy.remove(containerKey);
        if (legacy.isNotEmpty) {
          items.addAll(legacy);
          await _store(items);
        }
        return Map<String, String>.of(legacy);
      }
      return {
        for (final entry in items.entries)
          if (entry.value != null) entry.key: entry.value!,
      };
    });
  }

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
      final items = await _load();
      final legacy = await super.readAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      for (final key in {...items.keys, ...legacy.keys}) {
        if (key != containerKey) items[key] = null;
      }
      await _store(items);
    });
  }
}
