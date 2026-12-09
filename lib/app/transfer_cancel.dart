import '../src/rust/api/client.dart' as native;
import 'download_batch.dart';
import 'transfer_center.dart';
import 'upload_batch.dart';

bool isTransferCancelled(Object? error) =>
    error != null && '$error'.contains('传输已取消');

/// Requests cancellation of the currently running chunked transfer (and any
/// waiting items in the same batch). Directory walks stop before their next
/// file; progress rows remain visible until the native call returns.
Future<bool> cancelActiveTransfers({
  UploadBatch? uploadBatch,
  DownloadBatch? downloadBatch,
}) async {
  var cancelled = false;
  final upload = uploadBatch ?? transferCenter.uploadBatch;
  if (upload != null && (uploadBatch != null || uploadQueue.running)) {
    final running = upload.tasks
        .where((task) => task.state == UploadState.running)
        .firstOrNull;
    final operationId = running?.operationId;
    if (operationId != null) {
      cancelled =
          await native.cancelTransfer(operationId: operationId) || cancelled;
    }
    upload.cancelRemaining();
  }
  final download = downloadBatch ?? transferCenter.downloadBatch;
  if (download != null && (downloadBatch != null || downloadQueue.running)) {
    final running = download.tasks
        .where((task) => task.state == DownloadState.running)
        .firstOrNull;
    final operationId = running?.operationId;
    if (operationId != null) {
      cancelled =
          await native.cancelTransfer(operationId: operationId) || cancelled;
    }
    download.cancelRemaining();
  }
  final single = uploadBatch == null && downloadBatch == null
      ? transferCenter.singleDownload
      : null;
  final operationId = single?.operationId;
  if (single != null && single.active && operationId != null) {
    cancelled =
        await native.cancelTransfer(operationId: operationId) || cancelled;
  }
  return cancelled;
}
