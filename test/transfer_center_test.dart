import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/download_batch.dart';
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
    expect(find.byTooltip('后台上传中'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(task.progress, closeTo(0.42, 0.001));
    await tester.tap(find.byTooltip('后台上传中'));
    await tester.pumpAndSettle();
    expect(find.text('上传任务'), findsOneWidget);
    expect(find.text('backup.tar'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    batch.finish();
    uploadQueue.finish();
  });
}
