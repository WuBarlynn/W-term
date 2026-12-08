import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/download_batch.dart';

void main() {
  test('download batch runs, fails and cancels remaining items', () {
    final batch = DownloadBatch('/tmp/out', [
      DownloadItem('a.txt', '/a.txt'),
      DownloadItem('dir', '/dir', isDirectory: true),
      DownloadItem('c.txt', '/c.txt'),
    ]);
    expect(batch.count(DownloadState.waiting), 3);
    expect(batch.start(0), isTrue);
    batch.progress(0, '50%');
    expect(batch.tasks[0].detail, '50%');
    batch.complete(0, '已保存');
    expect(batch.start(1), isTrue);
    batch.fail(1, 'permission denied');
    expect(batch.count(DownloadState.completed), 1);
    expect(batch.count(DownloadState.failed), 1);

    batch.cancelRemaining();
    expect(batch.tasks[2].state, DownloadState.cancelled);
    expect(batch.start(2), isFalse);

    batch.finish();
    expect(batch.active, isFalse);
    expect(batch.count(DownloadState.cancelled), 1);
  });

  test('a cancelled batch never starts another item', () {
    final batch = DownloadBatch('/tmp/out', [
      DownloadItem('a', '/a'),
      DownloadItem('b', '/b'),
    ]);
    batch.cancelRemaining();
    expect(batch.start(0), isFalse);
    batch.finish();
    expect(batch.count(DownloadState.cancelled), 2);
  });

  test('retry resets only failures and keeps completed work', () {
    final batch = DownloadBatch('/tmp/out', [
      DownloadItem('a.txt', '/a.txt'),
      DownloadItem('dir', '/dir', isDirectory: true),
      DownloadItem('c.txt', '/c.txt'),
    ]);
    expect(batch.start(0), isTrue);
    batch.complete(0, '已保存');
    expect(batch.start(1), isTrue);
    batch.fail(1, 'connection lost');
    expect(batch.start(2), isTrue);
    batch.cancelCurrent(2);
    batch.finish();
    expect(batch.failedIndices, [1]);
    expect(batch.retryFailures(), [1]);
    expect(batch.active, isTrue);
    expect(batch.cancelRequested, isFalse);
    expect(batch.tasks[0].state, DownloadState.completed);
    expect(batch.tasks[1].state, DownloadState.waiting);
    expect(batch.tasks[1].detail, isNull);
    expect(batch.tasks[2].state, DownloadState.cancelled);
    expect(batch.retryFailures(), isEmpty);
  });

  test('a directory resume remembers its local root', () {
    final item = DownloadItem('logs', '/var/log', isDirectory: true);
    expect(item.localPath, isNull);
    item.localPath = '/tmp/out/logs';
    expect(item.localPath, '/tmp/out/logs');
    expect(const DownloadCancelled(), isA<DownloadCancelled>());
  });

  queueTests();
}

void queueTests() {
  test('application download queue exposes the active batch', () {
    final queue = DownloadQueue();
    final batch = DownloadBatch('/tmp/q', [DownloadItem('a', '/a')]);
    expect(queue.running, isFalse);
    queue.begin(batch);
    expect(queue.batch, same(batch));
    expect(queue.running, isTrue);
    queue.finish();
    expect(queue.running, isFalse);
    expect(queue.batch, same(batch));
  });

  test('download retry is limited to the same saved host', () {
    final queue = DownloadQueue();
    final batch = DownloadBatch('/tmp/q', [DownloadItem('a', '/a')]);
    queue.begin(batch, connectionId: 'old-conn', hostId: 'host-1');
    queue.finish();
    expect(
      queue.canRetry(
        batch,
        connectionId: 'new-conn',
        hostId: 'host-1',
        busy: false,
      ),
      isFalse,
    );
    batch.tasks.single.state = DownloadState.failed;
    expect(
      queue.canRetry(
        batch,
        connectionId: 'new-conn',
        hostId: 'host-1',
        busy: false,
      ),
      isTrue,
    );
    expect(
      queue.canRetry(
        batch,
        connectionId: 'new-conn',
        hostId: 'host-2',
        busy: false,
      ),
      isFalse,
    );
    expect(
      queue.canRetry(
        batch,
        connectionId: 'new-conn',
        hostId: 'host-1',
        busy: true,
      ),
      isFalse,
    );
  });

  test('ad-hoc download retry stays on the original connection', () {
    final queue = DownloadQueue();
    final batch = DownloadBatch('/tmp/q', [DownloadItem('a', '/a')]);
    batch.tasks.single.state = DownloadState.failed;
    queue.begin(batch, connectionId: 'conn-1');
    queue.finish();
    expect(
      queue.canRetry(batch, connectionId: 'conn-1', hostId: '', busy: false),
      isTrue,
    );
    expect(
      queue.canRetry(batch, connectionId: 'conn-2', hostId: '', busy: false),
      isFalse,
    );
  });
}
