import 'dart:async';

import 'package:flutter/foundation.dart';

import '../src/rust/api/client.dart' as native;
import 'errors.dart';

class BackgroundCommandEntry {
  final String id, connectionId, command, source;
  final DateTime startedAt;
  DateTime? finishedAt;
  String output = '';
  String? error;
  bool running = true;

  BackgroundCommandEntry({
    required this.id,
    required this.connectionId,
    required this.command,
    required this.source,
    required this.startedAt,
  });
}

/// Headless command channel that runs through the existing SSH connection
/// without occupying a terminal tab. Entries are shown in the right sidebar
/// background panel only when the user opens it.
class BackgroundTerminal extends ChangeNotifier {
  final Future<String> Function(String connectionId, String command) executor;
  final Map<String, List<BackgroundCommandEntry>> _entries = {};
  final Map<String, int> _unread = {};
  int _sequence = 0;

  BackgroundTerminal({
    Future<String> Function(String connectionId, String command)? executor,
  }) : executor = executor ?? _nativeExecutor;

  static Future<String> _nativeExecutor(
    String connectionId,
    String command,
  ) async {
    final result = await native.runCommandResult(
      connectionId: connectionId,
      command: command,
    );
    final output = [
      if (result.stdout.isNotEmpty) result.stdout,
      if (result.stderr.isNotEmpty) result.stderr,
    ].join();
    if (result.timedOut) {
      throw StateError('命令超时，结果未知');
    }
    if (result.truncated) {
      return '$output\n（输出已截断）';
    }
    if (result.exitCode == null) {
      return output.isEmpty ? '（无输出，退出状态未知）' : '$output\n（退出状态未知）';
    }
    if (result.exitCode != 0) {
      throw StateError(
        output.trim().isEmpty
            ? '命令退出码 ${result.exitCode}'
            : '$output\n命令退出码 ${result.exitCode}',
      );
    }
    return output;
  }

  List<BackgroundCommandEntry> entriesFor(String connectionId) =>
      List.unmodifiable(_entries[connectionId] ?? const []);

  int countFor(String connectionId) => _entries[connectionId]?.length ?? 0;

  int unreadFor(String connectionId) => _unread[connectionId] ?? 0;

  void markSeen(String connectionId) {
    if ((_unread[connectionId] ?? 0) == 0) return;
    _unread[connectionId] = 0;
    notifyListeners();
  }

  Future<String> run(
    String connectionId,
    String command, {
    String source = '手动',
  }) async {
    final entry = BackgroundCommandEntry(
      id: 'bg-${DateTime.now().microsecondsSinceEpoch}-${_sequence++}',
      connectionId: connectionId,
      command: command,
      source: source,
      startedAt: DateTime.now(),
    );
    final list = _entries.putIfAbsent(connectionId, () => []);
    list.add(entry);
    if (list.length > 100) list.removeRange(0, list.length - 100);
    _unread[connectionId] = (_unread[connectionId] ?? 0) + 1;
    notifyListeners();
    try {
      final output = await executor(connectionId, command);
      entry.output = output;
      entry.running = false;
      entry.finishedAt = DateTime.now();
      notifyListeners();
      return output;
    } catch (error) {
      entry.error = userFacingError(error);
      entry.running = false;
      entry.finishedAt = DateTime.now();
      notifyListeners();
      rethrow;
    }
  }

  void clear(String connectionId) {
    final list = _entries[connectionId];
    if (list == null || list.isEmpty) return;
    list.clear();
    _unread[connectionId] = 0;
    notifyListeners();
  }
}

final backgroundTerminal = BackgroundTerminal();
