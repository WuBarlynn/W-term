import 'package:flutter/material.dart';

import '../app/download_batch.dart';
import '../app/transfer_cancel.dart';

class DownloadTasksDialog extends StatelessWidget {
  final DownloadBatch batch;
  final bool allowRetry;
  final bool Function()? canRetry;
  const DownloadTasksDialog({
    super.key,
    required this.batch,
    this.allowRetry = false,
    this.canRetry,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([batch, downloadQueue]),
    builder: (context, _) {
      final canRetryNow =
          (canRetry?.call() ?? allowRetry) &&
          !batch.active &&
          batch.failedIndices.isNotEmpty;
      final completed = batch.count(DownloadState.completed);
      final failed = batch.count(DownloadState.failed);
      final waiting = batch.count(DownloadState.waiting);
      final cancelled = batch.count(DownloadState.cancelled);
      return AlertDialog(
        title: const Text('下载队列'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                batch.destination,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                '完成 $completed · 失败 $failed · 等待 $waiting'
                '${cancelled == 0 ? '' : ' · 已取消 $cancelled'}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: batch.tasks.length,
                  itemBuilder: (context, index) {
                    final task = batch.tasks[index];
                    final icon = switch (task.state) {
                      DownloadState.waiting => Icons.schedule,
                      DownloadState.running => Icons.downloading,
                      DownloadState.completed => Icons.check_circle,
                      DownloadState.failed => Icons.error_outline,
                      DownloadState.cancelled => Icons.cancel_outlined,
                    };
                    final color = switch (task.state) {
                      DownloadState.completed => Colors.green,
                      DownloadState.failed => Theme.of(
                        context,
                      ).colorScheme.error,
                      DownloadState.running => Theme.of(
                        context,
                      ).colorScheme.primary,
                      _ => null,
                    };
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        task.isDirectory ? Icons.folder : icon,
                        color: color,
                        size: 20,
                      ),
                      title: Text(task.name, overflow: TextOverflow.ellipsis),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              downloadStateLabel(task.state),
                              if (task.detail != null &&
                                  task.detail!.isNotEmpty)
                                task.detail!,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (task.state == DownloadState.running &&
                              task.size > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: LinearProgressIndicator(
                                value: (task.sentBytes / task.size).clamp(0, 1),
                                minHeight: 3,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const Text(
                '取消剩余只会停止等待项；目录会在当前文件完成后停止，'
                '正在写入的单文件会先完成。失败项可由同一已保存主机的其他文件面板重试，'
                '已完成文件和已有本地文件不会被覆盖。记录仅保留在当前会话。',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          if (canRetryNow)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('重试失败项（${batch.failedIndices.length}）'),
            ),
          if (batch.active)
            TextButton(
              onPressed: batch.cancelRequested
                  ? null
                  : () => cancelActiveTransfers(downloadBatch: batch),
              child: Text(batch.cancelRequested ? '已请求停止' : '停止传输'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  );
}
