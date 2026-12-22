import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'secure_store.dart';
import 'package:path_provider/path_provider.dart';

class CommandHistoryEntry {
  final String command, host, username;
  final DateTime at;
  const CommandHistoryEntry({
    required this.command,
    required this.host,
    required this.username,
    required this.at,
  });

  Map<String, Object?> toJson() => {
    'command': command,
    'host': host,
    'username': username,
    'at': at.toUtc().toIso8601String(),
  };

  static CommandHistoryEntry? fromJson(Map<String, dynamic> value) {
    final command = value['command'];
    final host = value['host'];
    final username = value['username'];
    final at = DateTime.tryParse('${value['at'] ?? ''}');
    if (command is! String ||
        host is! String ||
        username is! String ||
        at == null ||
        command.trim().isEmpty) {
      return null;
    }
    return CommandHistoryEntry(
      command: command,
      host: host,
      username: username,
      at: at.toLocal(),
    );
  }
}

/// Encrypts the device-local history. The key lives in the system secure
/// storage; a history file is never rewritten in plaintext after loading.
abstract interface class CommandHistoryCipher {
  Future<String> encrypt(String plaintext);
  Future<String> decrypt(String encoded);
}

class SecureCommandHistoryCipher implements CommandHistoryCipher {
  static const _keyName = 'wterm.command-history.key.v2';
  final FlutterSecureStorage _storage;
  final AesGcm _aead = AesGcm.with256bits();

  SecureCommandHistoryCipher({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const WTermSecureStorage(
            // Self-signed macOS builds have no Data Protection Keychain
            // entitlement. The login keychain still protects the random
            // history key without requiring an Apple provisioning profile.
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
              usesDataProtectionKeychain: false,
            ),
          );

  Future<SecretKey> _secret() async {
    final stored = await _storage.read(key: _keyName);
    if (stored != null && stored.isNotEmpty) {
      return SecretKey(base64Decode(stored));
    }
    final key = await _aead.newSecretKey();
    await _storage.write(
      key: _keyName,
      value: base64Encode(await key.extractBytes()),
    );
    return key;
  }

  @override
  Future<String> encrypt(String plaintext) async {
    final key = await _secret();
    final nonce = _aead.newNonce();
    final box = await _aead.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      nonce: nonce,
    );
    return jsonEncode({
      'v': 1,
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    });
  }

  @override
  Future<String> decrypt(String encoded) async {
    final value = jsonDecode(encoded);
    if (value is! Map ||
        value['n'] is! String ||
        value['c'] is! String ||
        value['m'] is! String) {
      throw const FormatException('命令历史密钥格式无效');
    }
    final box = SecretBox(
      base64Decode(value['c'] as String),
      nonce: base64Decode(value['n'] as String),
      mac: Mac(base64Decode(value['m'] as String)),
    );
    final clear = await _aead.decrypt(box, secretKey: await _secret());
    return utf8.decode(clear);
  }
}

/// Turns raw terminal input into completed command lines. Escape sequences
/// (arrows, function keys) and control characters are ignored.
class CommandLineTracker {
  final _line = StringBuffer();
  bool _escape = false;

  List<String> feed(String text) {
    final completed = <String>[];
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      if (_escape) {
        if (RegExp(r'[A-Za-z~]').hasMatch(char)) _escape = false;
        continue;
      }
      if (rune == 0x1b) {
        _escape = true;
        continue;
      }
      if (rune == 0x0a || rune == 0x0d) {
        final line = _line.toString().trim();
        if (line.isNotEmpty) completed.add(line);
        _line.clear();
        continue;
      }
      if (rune == 0x7f || rune == 0x08) {
        final value = _line.toString();
        if (value.isNotEmpty) {
          _line
            ..clear()
            ..write(value.substring(0, value.length - 1));
        }
        continue;
      }
      if (rune < 0x20) continue;
      if (_line.length < 16 * 1024) _line.write(char);
    }
    return completed;
  }
}

class CommandHistory {
  final Future<File> Function() _file;
  final CommandHistoryCipher _cipher;
  final List<CommandHistoryEntry> entries = [];
  bool recordingPaused = false;
  bool legacyPlaintext = false;
  bool loadFailed = false;
  Future<void> _pending = Future.value();

  CommandHistory({Future<File> Function()? file, CommandHistoryCipher? cipher})
    : _file =
          file ??
          (() async => File(
            '${(await getApplicationSupportDirectory()).path}/command-history.json',
          )),
      _cipher = cipher ?? SecureCommandHistoryCipher();

  Future<void> load() async {
    entries.clear();
    legacyPlaintext = false;
    loadFailed = false;
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final value = jsonDecode(await file.readAsString());
      if (value is! Map) return;
      if (value['version'] == 2 && value['data'] is String) {
        final clear = await _cipher.decrypt(value['data'] as String);
        final decoded = jsonDecode(clear);
        _readEntries(decoded);
        return;
      }
      if (value['version'] == 1 && value['entries'] is List) {
        _readEntries(value);
        legacyPlaintext = true;
      }
    } catch (_) {
      // Corrupt or unavailable storage stays untouched. Never fall back to
      // writing plaintext history.
      loadFailed = true;
    }
  }

  void _readEntries(Object? value) {
    if (value is! Map || value['entries'] is! List) return;
    entries.addAll(
      (value['entries'] as List)
          .whereType<Map>()
          .map(
            (row) =>
                CommandHistoryEntry.fromJson(Map<String, dynamic>.from(row)),
          )
          .whereType<CommandHistoryEntry>(),
    );
    if (entries.length > 500) entries.removeRange(500, entries.length);
  }

  Future<void> resolveLegacy({required bool migrate}) async {
    if (!legacyPlaintext) return;
    if (!migrate) {
      // Explicit deletion must not depend on a working encryption key.
      final file = await _file();
      entries.clear();
      legacyPlaintext = false;
      loadFailed = false;
      if (await file.exists()) await file.delete();
      return;
    }
    final previous = List.of(entries);
    legacyPlaintext = false;
    try {
      await _save();
    } catch (_) {
      entries
        ..clear()
        ..addAll(previous);
      legacyPlaintext = true;
      rethrow;
    }
  }

  Future<void> record({
    required String command,
    required String host,
    required String username,
  }) {
    final line = command.trim();
    if (recordingPaused || line.isEmpty) return Future.value();
    entries.insert(
      0,
      CommandHistoryEntry(
        command: line,
        host: host,
        username: username,
        at: DateTime.now(),
      ),
    );
    if (entries.length > 500) entries.removeRange(500, entries.length);
    return _save();
  }

  Future<void> remove(CommandHistoryEntry entry) {
    entries.remove(entry);
    return _save();
  }

  Future<void> clear() {
    entries.clear();
    legacyPlaintext = false;
    loadFailed = false;
    return _save();
  }

  Future<void> _save() {
    if (legacyPlaintext || loadFailed) return _pending;
    _pending = _pending.catchError((Object _) {}).then((_) async {
      final file = await _file();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      final plaintext = jsonEncode({
        'entries': entries.map((entry) => entry.toJson()).toList(),
      });
      final encrypted = await _cipher.encrypt(plaintext);
      await temporary.writeAsString(
        jsonEncode({'version': 2, 'data': encrypted}),
        flush: true,
      );
      await temporary.rename(file.path);
    });
    return _pending;
  }
}
