import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/command_history.dart';

class _ThrowingHistoryCipher implements CommandHistoryCipher {
  @override
  Future<String> encrypt(String plaintext) async =>
      throw StateError('keychain unavailable');

  @override
  Future<String> decrypt(String encoded) async =>
      throw StateError('keychain unavailable');
}

class _TestHistoryCipher implements CommandHistoryCipher {
  @override
  Future<String> encrypt(String plaintext) async =>
      'test:${base64Encode(utf8.encode(plaintext))}';

  @override
  Future<String> decrypt(String encoded) async =>
      utf8.decode(base64Decode(encoded.substring(5)));
}

void main() {
  test('tracker ignores control sequences and handles editing', () {
    final tracker = CommandLineTracker();
    expect(tracker.feed('ls -l'), isEmpty);
    expect(tracker.feed('\x1b[A'), isEmpty);
    expect(tracker.feed('\x7f'), isEmpty);
    expect(tracker.feed('\r'), ['ls -']);
    expect(tracker.feed('echo ok\n'), ['echo ok']);
    expect(tracker.feed('   \r'), isEmpty);
  });

  test('history records, reloads and clears bounded entries', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-history-');
    final file = File('${dir.path}/history.json');
    try {
      final history = CommandHistory(
        file: () async => file,
        cipher: _TestHistoryCipher(),
      );
      await history.record(
        command: 'uptime',
        host: 'example.com',
        username: 'alice',
      );
      await history.record(
        command: 'df -h',
        host: 'example.com',
        username: 'alice',
      );
      final raw = await file.readAsString();
      expect(raw, contains('"version":2'));
      expect(raw, isNot(contains('df -h')));
      final restored = CommandHistory(
        file: () async => file,
        cipher: _TestHistoryCipher(),
      );
      await restored.load();
      expect(restored.entries.length, 2);
      expect(restored.entries.first.command, 'df -h');
      await restored.clear();
      final empty = CommandHistory(
        file: () async => file,
        cipher: _TestHistoryCipher(),
      );
      await empty.load();
      expect(empty.entries, isEmpty);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('recording pause and single deletion persist', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-history-');
    final file = File('${dir.path}/history.json');
    try {
      final history = CommandHistory(
        file: () async => file,
        cipher: _TestHistoryCipher(),
      );
      await history.record(
        command: 'uptime',
        host: 'example.com',
        username: 'alice',
      );
      history.recordingPaused = true;
      await history.record(
        command: 'whoami',
        host: 'example.com',
        username: 'alice',
      );
      expect(history.entries.map((entry) => entry.command), ['uptime']);
      await history.remove(history.entries.single);
      expect(history.entries, isEmpty);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test(
    'legacy delete succeeds even when the keychain is unavailable',
    () async {
      final dir = await Directory.systemTemp.createTemp('wterm-history-');
      final file = File('${dir.path}/history.json');
      try {
        await file.writeAsString(
          jsonEncode({
            'version': 1,
            'entries': [
              {
                'command': 'legacy-secret-command',
                'host': 'example.com',
                'username': 'alice',
                'at': DateTime.utc(2026, 1, 1).toIso8601String(),
              },
            ],
          }),
        );
        final history = CommandHistory(
          file: () async => file,
          cipher: _ThrowingHistoryCipher(),
        );
        await history.load();
        expect(history.legacyPlaintext, isTrue);
        await history.resolveLegacy(migrate: false);
        expect(history.legacyPlaintext, isFalse);
        expect(history.entries, isEmpty);
        expect(await file.exists(), isFalse);

        await file.writeAsString(
          jsonEncode({
            'version': 1,
            'entries': [
              {
                'command': 'keep-me',
                'host': 'example.com',
                'username': 'alice',
                'at': DateTime.utc(2026, 1, 1).toIso8601String(),
              },
            ],
          }),
        );
        final retry = CommandHistory(
          file: () async => file,
          cipher: _ThrowingHistoryCipher(),
        );
        await retry.load();
        await expectLater(
          retry.resolveLegacy(migrate: true),
          throwsA(isA<StateError>()),
        );
        expect(retry.legacyPlaintext, isTrue);
        expect(retry.entries.single.command, 'keep-me');
        expect(await file.exists(), isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test('legacy plaintext history requires explicit migration', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-history-');
    final file = File('${dir.path}/history.json');
    try {
      await file.writeAsString(
        jsonEncode({
          'version': 1,
          'entries': [
            {
              'command': 'legacy-secret-command',
              'host': 'example.com',
              'username': 'alice',
              'at': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
          ],
        }),
      );
      final history = CommandHistory(
        file: () async => file,
        cipher: _TestHistoryCipher(),
      );
      await history.load();
      expect(history.legacyPlaintext, isTrue);
      expect(history.entries.single.command, 'legacy-secret-command');
      await history.resolveLegacy(migrate: true);
      final raw = await file.readAsString();
      expect(raw, contains('"version":2'));
      expect(raw, isNot(contains('legacy-secret-command')));
      final restored = CommandHistory(
        file: () async => file,
        cipher: _TestHistoryCipher(),
      );
      await restored.load();
      expect(restored.legacyPlaintext, isFalse);
      expect(restored.entries.single.command, 'legacy-secret-command');
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
