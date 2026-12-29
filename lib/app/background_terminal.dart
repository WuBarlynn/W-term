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
  int? exitCode;
  bool unknownExit = false;
  bool timedOut = false;
  bool truncated = false;
  int? durationMs;

  BackgroundCommandEntry({
    required this.id,
    required this.connectionId,
    required this.command,
    required this.source,
    required this.startedAt,
  });

  String get statusLabel {
    if (running) return '执行中…';
    if (timedOut) return '超时，结果未知';
    if (error != null && !unknownExit) return '执行失败';
    if (unknownExit) return '已结束，退出状态未知';
    if (exitCode != null) return '已结束 · 退出码 $exitCode';
    return error != null ? '执行失败' : '已完成';
  }
}

/// Headless command channel that runs through the existing SSH connection
/// without occupying a terminal tab. Entries are shown in the right sidebar
/// background panel only when the user opens it.
class BackgroundTerminal extends ChangeNotifier {
  final Future<String> Function(String connectionId, String command) executor;
  final bool _native;
  final Map<String, List<BackgroundCommandEntry>> _entries = {};
  final Map<String, int> _unread = {};
  int _sequence = 0;

  BackgroundTerminal({
    Future<String> Function(String connectionId, String command)? executor,
  }) : executor = executor ?? _nativeExecutor,
       _native = executor == null;

  static Future<String> _nativeExecutor(
    String connectionId,
    String command, {
    native.CommandResult? result,
  }) async {
    final value =
        result ??
        await native.runCommandResult(
          connectionId: connectionId,
          command: command,
        );
    final output = [
      if (value.stdout.isNotEmpty) value.stdout,
      if (value.stderr.isNotEmpty) value.stderr,
    ].join();
    if (value.timedOut) {
      throw StateError('命令超时，结果未知');
    }
    if (value.truncated) {
      return '$output\n（输出已截断）';
    }
    if (value.exitCode == null) {
      return output.isEmpty ? '（无输出，退出状态未知）' : '$output\n（退出状态未知）';
    }
    if (value.exitCode != 0) {
      throw StateError(
        output.trim().isEmpty
            ? '命令退出码 ${value.exitCode}'
            : '$output\n命令退出码 ${value.exitCode}',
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
      final output = _native
          ? await _runNative(entry, connectionId, command)
          : await executor(connectionId, command);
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

  Future<String> _runNative(
    BackgroundCommandEntry entry,
    String connectionId,
    String command,
  ) async {
    final result = await native.runCommandResult(
      connectionId: connectionId,
      command: command,
    );
    entry.exitCode = result.exitCode;
    entry.timedOut = result.timedOut;
    entry.truncated = result.truncated;
    entry.durationMs = result.durationMs;
    entry.unknownExit = result.exitCode == null && !result.timedOut;
    return _nativeExecutor(connectionId, command, result: result);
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
