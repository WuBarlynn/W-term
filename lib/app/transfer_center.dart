import 'package:flutter/foundation.dart';

import 'download_batch.dart';
import 'download_task.dart';
import 'upload_batch.dart';

/// Aggregates background transfer queues for the global progress indicator.
/// Ownership stays with the existing queues and file panes.
class TransferCenter extends ChangeNotifier {
  UploadBatch? _uploadBatch;
  DownloadBatch? _downloadBatch;
  DownloadTask? _singleDownload;

  TransferCenter() {
    uploadQueue.addListener(_syncQueues);
    downloadQueue.addListener(_syncQueues);
    _syncQueues();
  }

  UploadBatch? get uploadBatch => _uploadBatch;
  DownloadBatch? get downloadBatch => _downloadBatch;
  DownloadTask? get singleDownload => _singleDownload;

  bool get uploading => uploadQueue.running;
  bool get downloading =>
      downloadQueue.running || (_singleDownload?.active ?? false);
  bool get running => uploading || downloading;

  int get uploadCount => _uploadBatch?.tasks.length ?? 0;
  int get downloadCount =>
      downloadQueue.running ? (_downloadBatch?.tasks.length ?? 0) : 1;
  int get runningCount =>
      (uploading ? uploadCount : 0) + (downloading ? downloadCount : 0);

  String? get runningStage {
    if (uploading) return _uploadBatch?.stageLabel;
    if (downloadQueue.running) return _downloadBatch?.stageLabel;
    return null;
  }

  String? get progressDetail {
    final percent = progress;
    final value = percent == null ? null : (percent * 100).round();
    final stage = runningStage;
    if (stage != null && value != null) {
      return '$stage · 当前文件 $value%';
    }
    if (stage != null) return stage;
    if (value != null) return '当前文件 $value%';
    return null;
  }

  int get uploadFailures => _uploadBatch?.failedIndices.length ?? 0;
  int get downloadFailures =>
      (_downloadBatch?.failedIndices.length ?? 0) +
      (!(_singleDownload?.active ?? false) &&
              (_singleDownload?.error?.isNotEmpty ?? false)
          ? 1
          : 0);
  int get failedCount =>
      (uploading ? 0 : uploadFailures) +
      (downloadQueue.running ? 0 : (_downloadBatch?.failedIndices.length ?? 0)) +
      (!(_singleDownload?.active ?? false) &&
              (_singleDownload?.error?.isNotEmpty ?? false)
          ? 1
          : 0);
  bool get hasFailures => failedCount > 0;

  double? get progress {
    if (uploadQueue.running) {
      final running = _uploadBatch?.tasks
          .where((task) => task.state == UploadState.running)
          .firstOrNull;
      return running?.progress;
    }
    if (downloadQueue.running) return _downloadBatch?.overallProgress;
    final single = _singleDownload;
    return single != null && single.active ? single.progress : null;
  }

  void trackSingleDownload(DownloadTask? task) {
    if (identical(_singleDownload, task)) return;
    _singleDownload?.removeListener(notifyListeners);
    _singleDownload = task;
    _singleDownload?.addListener(notifyListeners);
    notifyListeners();
  }

  void untrackSingleDownload(DownloadTask task) {
    if (!identical(_singleDownload, task)) return;
    // Keep a failed desktop download visible until the next task or an
    // explicit acknowledgement. Successful and cancelled tasks can drop.
    if (!task.active && (task.error?.isNotEmpty ?? false)) {
      notifyListeners();
      return;
    }
    task.removeListener(notifyListeners);
    _singleDownload = null;
    notifyListeners();
  }

  void acknowledgeSingleDownloadFailure() {
    final task = _singleDownload;
    if (task == null || task.active) return;
    task.removeListener(notifyListeners);
    _singleDownload = null;
    notifyListeners();
  }

  void _syncQueues() {
    final nextUpload = uploadQueue.batch;
    if (!identical(_uploadBatch, nextUpload)) {
      _uploadBatch?.removeListener(notifyListeners);
      _uploadBatch = nextUpload;
      _uploadBatch?.addListener(notifyListeners);
    }
    final nextDownload = downloadQueue.batch;
    if (!identical(_downloadBatch, nextDownload)) {
      _downloadBatch?.removeListener(notifyListeners);
      _downloadBatch = nextDownload;
      _downloadBatch?.addListener(notifyListeners);
    }
    notifyListeners();
  }
}

final transferCenter = TransferCenter();
