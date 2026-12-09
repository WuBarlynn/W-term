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

  double? get progress {
    if (downloadQueue.running) return _downloadBatch?.overallProgress;
    if (uploadQueue.running) {
      final running = _uploadBatch?.tasks
          .where((task) => task.state == UploadState.running)
          .firstOrNull;
      return running?.progress;
    }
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
