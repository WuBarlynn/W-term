import 'package:flutter/foundation.dart';

enum DownloadState { waiting, running, completed, failed, cancelled }

class DownloadItem {
  final String name;
  final String remotePath;
  final bool isDirectory;
  final int size;
  DownloadState state = DownloadState.waiting;
  String? detail;
  String? localPath;
  int sentBytes = 0;
  String? operationId;
  DownloadItem(
    this.name,
    this.remotePath, {
    this.isDirectory = false,
    this.size = 0,
  });
}

class DownloadCancelled implements Exception {
  final int downloaded, skipped;
  const DownloadCancelled({this.downloaded = 0, this.skipped = 0});
}

/// A batch of downloads sharing one local destination. Cancelling only stops
/// waiting items and stops a directory tree before its next file; the file
/// already being written is allowed to finish.
class DownloadBatch extends ChangeNotifier {
  final String destination;
  final List<DownloadItem> tasks;
  bool cancelRequested = false;
  bool active = true;

  DownloadBatch(this.destination, Iterable<DownloadItem> items)
    : tasks = List.unmodifiable(items);

  int count(DownloadState state) =>
      tasks.where((task) => task.state == state).length;

  double? get overallProgress {
    final running = tasks
        .where((task) => task.state == DownloadState.running)
        .firstOrNull;
    if (running == null || running.size <= 0) return null;
    return (running.sentBytes / running.size).clamp(0, 1);
  }

  List<int> get failedIndices => [
    for (var index = 0; index < tasks.length; index++)
      if (tasks[index].state == DownloadState.failed) index,
  ];

  int get runningIndex =>
      tasks.indexWhere((task) => task.state == DownloadState.running);

  String? get stageLabel {
    final index = runningIndex;
    if (index < 0) return null;
    return '第 ${index + 1}/${tasks.length} 项';
  }

  /// Retry only failures, preserving completed, cancelled and skipped work.
  List<int> retryFailures() {
    if (active) return const [];
    final indices = failedIndices;
    if (indices.isEmpty) return indices;
    cancelRequested = false;
    active = true;
    for (final index in indices) {
      tasks[index].state = DownloadState.waiting;
      tasks[index].detail = null;
    }
    notifyListeners();
    return indices;
  }

  bool start(int index) {
    if (!active ||
        cancelRequested ||
        tasks[index].state != DownloadState.waiting) {
      return false;
    }
    tasks[index].state = DownloadState.running;
    notifyListeners();
    return true;
  }

  void progress(int index, String detail, {int? sent}) {
    if (tasks[index].state != DownloadState.running) return;
    tasks[index].detail = detail;
    if (sent != null) tasks[index].sentBytes = sent;
    notifyListeners();
  }

  void complete(int index, String detail) =>
      _finish(index, DownloadState.completed, detail);

  void fail(int index, String detail) =>
      _finish(index, DownloadState.failed, detail);

  void cancelCurrent(int index, [String detail = '已取消剩余文件']) =>
      _finish(index, DownloadState.cancelled, detail);

  void _finish(int index, DownloadState state, String detail) {
    if (tasks[index].state != DownloadState.running) return;
    tasks[index].state = state;
    tasks[index].detail = detail;
    notifyListeners();
  }

  void cancelRemaining() {
    if (!active || cancelRequested) return;
    cancelRequested = true;
    for (final task in tasks) {
      if (task.state == DownloadState.waiting) {
        task.state = DownloadState.cancelled;
      }
    }
    notifyListeners();
  }

  void finish() {
    for (final task in tasks) {
      if (task.state == DownloadState.waiting ||
          task.state == DownloadState.running) {
        task.state = DownloadState.cancelled;
      }
    }
    active = false;
    notifyListeners();
  }
}

String downloadStateLabel(DownloadState state) => switch (state) {
  DownloadState.waiting => '等待',
  DownloadState.running => '下载中',
  DownloadState.completed => '完成',
  DownloadState.failed => '失败',
  DownloadState.cancelled => '已取消',
};

/// Application-wide download queue. The batch keeps running when its
/// originating file pane is disposed (tab switch or pane close) so another tab
/// can observe progress, retry failures and cancel remaining items.
class DownloadQueue extends ChangeNotifier {
  DownloadBatch? batch;
  bool running = false;
  String connectionId = '';
  String hostId = '';
  String endpointKey = '';

  /// A retry crosses panes only when both panes point at the same saved host.
  /// Ad-hoc connections have no stable host identity, so they stay bound to
  /// the original SSH connection.
  bool canRetry(
    DownloadBatch candidate, {
    required String connectionId,
    required String hostId,
    required bool busy,
    String endpointKey = '',
  }) {
    if (busy || running || !identical(candidate, batch)) return false;
    if (candidate.failedIndices.isEmpty) return false;
    if (this.endpointKey.isNotEmpty &&
        endpointKey.isNotEmpty &&
        this.endpointKey != endpointKey) {
      return false;
    }
    if (this.hostId.isNotEmpty && hostId.isNotEmpty) {
      return this.hostId == hostId;
    }
    return this.hostId.isEmpty && this.connectionId == connectionId;
  }

  void begin(
    DownloadBatch next, {
    String connectionId = '',
    String hostId = '',
    String endpointKey = '',
  }) {
    this.connectionId = connectionId;
    this.hostId = hostId;
    this.endpointKey = endpointKey;
    batch = next;
    running = true;
    notifyListeners();
  }

  void finish() {
    running = false;
    notifyListeners();
  }
}

final downloadQueue = DownloadQueue();
