import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/download_batch.dart';
import 'package:wterm/app/transfer_cancel.dart';
import 'package:wterm/app/transfer_center.dart';
import 'package:wterm/app/upload_batch.dart';
import 'package:wterm/features/transfer_status_button.dart';

void main() {
  tearDown(() {
    uploadQueue.finish();
    downloadQueue.finish();
    transferCenter.trackSingleDownload(null);
  });

  test('queues expose byte-level progress', () {
    final upload = UploadBatch('/tmp', ['file.bin']);
    expect(upload.start(0), isTrue);
    upload.progress(0, '40%', sent: 40, total: 100);
    expect(upload.tasks.single.progress, closeTo(0.4, 0.001));

    final download = DownloadBatch('/tmp', [
      DownloadItem('file.bin', '/file.bin', size: 200),
    ]);
    expect(download.start(0), isTrue);
    download.progress(0, '25%', sent: 50);
    expect(download.overallProgress, closeTo(0.25, 0.001));
    upload.finish();
    download.finish();
  });

  test('progress follows the icon when upload and download overlap', () {
    final upload = UploadBatch('/tmp', ['file.bin']);
    final download = DownloadBatch('/tmp', [
      DownloadItem('other.bin', '/other.bin', size: 200),
    ]);
    uploadQueue.begin(upload);
    downloadQueue.begin(download);
    expect(upload.start(0), isTrue);
    upload.progress(0, '30%', sent: 30, total: 100);
    expect(download.start(0), isTrue);
    download.progress(0, '80%', sent: 160);
    expect(transferCenter.uploading, isTrue);
    expect(transferCenter.progress, closeTo(0.3, 0.001));
    upload.finish();
    uploadQueue.finish();
    expect(transferCenter.progress, closeTo(0.8, 0.001));
    download.finish();
    downloadQueue.finish();
  });

  testWidgets('global indicator opens the upload queue', (tester) async {
    final batch = UploadBatch('/tmp/out', ['backup.tar']);
    final task = batch.tasks.single;
    uploadQueue.begin(batch);
    expect(batch.start(0), isTrue);
    batch.progress(0, '42% · 42 / 100', sent: 42, total: 100);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: TransferStatusButton())),
      ),
    );
    await tester.pump();
    expect(transferCenter.uploading, isTrue);
    expect(find.byTooltip('后台上传中 · 共 1 项 · 第 1/1 项 · 当前文件 42%'), findsOneWidget);
    expect(find.byTooltip('停止全部传输'), findsOneWidget);
    expect(find.text('1 项'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(task.progress, closeTo(0.42, 0.001));
    await tester.tap(
      find.byTooltip('后台上传中 · 共 1 项 · 第 1/1 项 · 当前文件 42%'),
    );
    await tester.pumpAndSettle();
    expect(find.text('上传任务'), findsOneWidget);
    expect(find.text('backup.tar'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    batch.finish();
    uploadQueue.finish();
  });

  testWidgets('failed transfer stays discoverable until the next batch', (
    tester,
  ) async {
    final batch = UploadBatch('/tmp/out', ['broken.bin']);
    uploadQueue.begin(batch);
    expect(batch.start(0), isTrue);
    batch.fail(0, 'fixture failure');
    batch.finish();
    uploadQueue.finish(keepForRetry: true);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: TransferStatusButton())),
      ),
    );
    await tester.pump();
    expect(transferCenter.running, isFalse);
    expect(transferCenter.failedCount, 1);
    expect(find.text('1 项失败'), findsOneWidget);
    expect(find.byTooltip('传输失败：1 项'), findsOneWidget);
    await tester.tap(find.text('1 项失败'));
    await tester.pumpAndSettle();
    expect(find.text('上传任务'), findsOneWidget);
    expect(find.text('broken.bin'), findsOneWidget);
    expect(find.textContaining('fixture failure'), findsWidgets);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    final next = UploadBatch('/tmp/out', []);
    uploadQueue.begin(next);
    next.finish();
    uploadQueue.finish();
    await tester.pump();
    expect(find.text('1 项失败'), findsNothing);
  });

  test('stopping a dialog batch cancels its waiting items', () async {
    final batch = UploadBatch('/tmp/out', ['a.bin', 'b.bin']);
    expect(batch.start(0), isTrue);
    await cancelActiveTransfers(uploadBatch: batch);
    expect(batch.cancelRequested, isTrue);
    expect(batch.tasks.last.state, UploadState.cancelled);
    batch.complete(0, 'finished');
    batch.finish();
  });
}
