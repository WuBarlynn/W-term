import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';

import 'folder_access.dart';

enum UploadState { waiting, running, completed, failed, cancelled, skipped }

class UploadTask {
  final String name;
  UploadState state = UploadState.waiting;
  String? detail;
  int sentBytes = 0;
  int totalBytes = 0;
  String? operationId;
  UploadTask(this.name);

  double? get progress =>
      totalBytes > 0 ? (sentBytes / totalBytes).clamp(0, 1) : null;
}

/// One session-local batch. Cancellation never interrupts an atomic upload.
class UploadBatch extends ChangeNotifier {
  final String destination;
  final List<UploadTask> tasks;
  bool cancelRequested = false;
  bool active = true;
  UploadBatch(this.destination, Iterable<String> names)
    : tasks = List.unmodifiable(names.map(UploadTask.new));

  List<int> get failedIndices => [
    for (var i = 0; i < tasks.length; i++)
      if (tasks[i].state == UploadState.failed) i,
  ];

  int get runningIndex =>
      tasks.indexWhere((task) => task.state == UploadState.running);

  String? get stageLabel {
    final index = runningIndex;
    if (index < 0) return null;
    return '第 ${index + 1}/${tasks.length} 项';
  }

  /// Retry only failures, preserving successful and intentionally cancelled tasks.
  List<int> retryFailures() {
    if (active) return const [];
    final indices = failedIndices;
    if (indices.isEmpty) return indices;
    cancelRequested = false;
    active = true;
    for (final index in indices) {
      tasks[index].state = UploadState.waiting;
      tasks[index].detail = null;
    }
    notifyListeners();
    return indices;
  }

  bool start(int index) {
    if (!active ||
        cancelRequested ||
        tasks[index].state != UploadState.waiting) {
      return false;
    }
    tasks[index].state = UploadState.running;
    notifyListeners();
    return true;
  }

  void progress(int index, String detail, {int? sent, int? total}) {
    if (tasks[index].state != UploadState.running) return;
    final task = tasks[index];
    task.detail = detail;
    if (sent != null) task.sentBytes = sent;
    if (total != null) task.totalBytes = total;
    notifyListeners();
  }

  void complete(int index, String detail) =>
      _finish(index, UploadState.completed, detail);
  void fail(int index, String detail) =>
      _finish(index, UploadState.failed, detail);
  void skip(int index) => _finish(index, UploadState.skipped, '保留服务器已有项目');
  void cancelCurrent(int index) => _finish(index, UploadState.cancelled, null);

  void _finish(int index, UploadState state, String? detail) {
    if (tasks[index].state != UploadState.running) return;
    tasks[index].state = state;
    tasks[index].detail = detail;
    notifyListeners();
  }

  void cancelRemaining() {
    if (!active || cancelRequested) return;
    cancelRequested = true;
    for (final task in tasks) {
      if (task.state == UploadState.waiting) task.state = UploadState.cancelled;
    }
    notifyListeners();
  }

  void finish() {
    for (final task in tasks) {
      if (task.state == UploadState.waiting ||
          task.state == UploadState.running) {
        task.state = UploadState.cancelled;
      }
    }
    active = false;
    notifyListeners();
  }
}

String uploadStateLabel(UploadState state) => switch (state) {
  UploadState.waiting => '等待',
  UploadState.running => '上传中',
  UploadState.completed => '完成',
  UploadState.failed => '失败',
  UploadState.cancelled => '已取消',
  UploadState.skipped => '已跳过',
};

List<UploadTask> filterUploadTasks(
  Iterable<UploadTask> tasks, {
  String query = '',
  UploadState? state,
}) {
  final needle = query.toLowerCase();
  return tasks
      .where(
        (task) =>
            (state == null || task.state == state) &&
            task.name.toLowerCase().contains(needle),
      )
      .toList();
}

/// Application-wide upload queue. The batch keeps running when its originating
/// file pane is disposed; failed items keep their sources and Apple security
/// scope so another pane attached to the same host can retry them.
class UploadQueue extends ChangeNotifier {
  UploadBatch? batch;
  bool running = false;
  String connectionId = '';
  String hostId = '';
  String endpointKey = '';
  List<XFile> sources = const [];
  FolderAccess? _access;

  FolderAccess? get retryAccess => _access;

  /// A retry crosses panes only when both panes point at the same saved host.
  /// Ad-hoc connections have no stable host identity, so they stay bound to
  /// the original SSH connection.
  bool canRetry(
    UploadBatch candidate, {
    required String connectionId,
    required String hostId,
    required bool busy,
    String endpointKey = '',
  }) {
    if (busy || running || !identical(candidate, batch)) return false;
    if (sources.isEmpty || candidate.failedIndices.isEmpty) return false;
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
    UploadBatch next, {
    String connectionId = '',
    String hostId = '',
    String endpointKey = '',
    List<XFile> sources = const [],
    FolderAccess? access,
  }) {
    if (!identical(_access, access)) {
      final retained = access?..retain();
      _releaseAccess();
      _access = retained;
    }
    this.connectionId = connectionId;
    this.hostId = hostId;
    this.endpointKey = endpointKey;
    this.sources = List.unmodifiable(sources);
    batch = next;
    running = true;
    notifyListeners();
  }

  void finish({bool keepForRetry = false}) {
    running = false;
    if (!keepForRetry) {
      sources = const [];
      _releaseAccess();
    }
    notifyListeners();
  }

  void _releaseAccess() {
    final access = _access;
    _access = null;
    access?.release().catchError((Object _) {});
  }
}

final uploadQueue = UploadQueue();
