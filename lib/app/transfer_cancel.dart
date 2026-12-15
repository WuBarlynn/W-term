import '../src/rust/api/client.dart' as native;
import 'download_batch.dart';
import 'share_archive.dart';
import 'transfer_center.dart';
import 'upload_batch.dart';

bool isTransferCancelled(Object? error) =>
    error is ShareArchiveCancelled ||
    (error != null && '$error'.contains('传输已取消'));

Future<bool> _cancelUploadBatch(UploadBatch batch) async {
  final running = batch.tasks
      .where((task) => task.state == UploadState.running)
      .firstOrNull;
  final operationId = running?.operationId;
  var cancelled = false;
  if (operationId != null) {
    cancelled = await native.cancelTransfer(operationId: operationId);
  }
  batch.cancelRemaining();
  return cancelled;
}

Future<bool> _cancelDownloadBatch(DownloadBatch batch) async {
  final running = batch.tasks
      .where((task) => task.state == DownloadState.running)
      .firstOrNull;
  final operationId = running?.operationId;
  var cancelled = false;
  if (operationId != null) {
    cancelled = await native.cancelTransfer(operationId: operationId);
  }
  batch.cancelRemaining();
  return cancelled;
}

Future<bool> _cancelSingleDownload() async {
  final single = transferCenter.singleDownload;
  final operationId = single?.operationId;
  if (single == null || !single.active || operationId == null) return false;
  return native.cancelTransfer(operationId: operationId);
}

/// Requests cancellation only for the explicitly targeted transfer scope.
/// Passing [uploadBatch] never touches the download queue (and vice versa);
/// [singleDownload] only stops the active single download. With no target,
/// all active transfers are stopped (top-bar global stop).
Future<bool> cancelActiveTransfers({
  UploadBatch? uploadBatch,
  DownloadBatch? downloadBatch,
  bool singleDownload = false,
}) async {
  var cancelled = false;
  if (uploadBatch != null) {
    return _cancelUploadBatch(uploadBatch);
  }
  if (downloadBatch != null) {
    return _cancelDownloadBatch(downloadBatch);
  }
  if (singleDownload) {
    return _cancelSingleDownload();
  }
  final upload = transferCenter.uploadBatch;
  if (upload != null && uploadQueue.running) {
    cancelled = await _cancelUploadBatch(upload) || cancelled;
  }
  final download = transferCenter.downloadBatch;
  if (download != null && downloadQueue.running) {
    cancelled = await _cancelDownloadBatch(download) || cancelled;
  }
  cancelled = await _cancelSingleDownload() || cancelled;
  return cancelled;
}
