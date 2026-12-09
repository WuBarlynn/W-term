import 'package:flutter/material.dart';

import '../app/transfer_cancel.dart';
import '../app/transfer_center.dart';
import 'download_task_dialog.dart';
import 'download_tasks_dialog.dart';
import 'upload_tasks_dialog.dart';

class TransferStatusButton extends StatelessWidget {
  const TransferStatusButton({super.key});

  Future<void> _openQueue(BuildContext context) async {
    final single = transferCenter.singleDownload;
    if (single != null && single.active) {
      await showDialog<void>(
        context: context,
        builder: (_) => DownloadTaskDialog(task: single, allowRetry: false),
      );
      return;
    }
    final upload = transferCenter.uploadBatch;
    final download = transferCenter.downloadBatch;
    final options = <({String label, Widget dialog})>[
      if (transferCenter.uploading && upload != null)
        (label: '上传队列', dialog: UploadTasksDialog(batch: upload)),
      if (transferCenter.downloading && download != null)
        (label: '下载队列', dialog: DownloadTasksDialog(batch: download)),
    ];
    if (options.isEmpty) return;
    if (options.length == 1) {
      await showDialog<void>(
        context: context,
        builder: (_) => options.first.dialog,
      );
      return;
    }
    final selected = await showDialog<({String label, Widget dialog})>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('传输任务'),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Text(option.label),
            ),
        ],
      ),
    );
    if (selected == null || !context.mounted) return;
    await showDialog<void>(context: context, builder: (_) => selected.dialog);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: transferCenter,
    builder: (context, _) {
      if (!transferCenter.running) return const SizedBox.shrink();
      final percent = transferCenter.progress;
      final value = percent == null ? null : (percent * 100).round();
      final icon = transferCenter.uploading
          ? Icons.cloud_upload_outlined
          : Icons.downloading;
      return Tooltip(
        message: transferCenter.uploading ? '后台上传中' : '后台下载中',
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => _openQueue(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 4),
                if (value != null)
                  Text('$value%', style: const TextStyle(fontSize: 10)),
                const SizedBox(width: 5),
                SizedBox(
                  width: 34,
                  child: LinearProgressIndicator(
                    value: percent,
                    minHeight: 3,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: '停止当前传输',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  onPressed: () => cancelActiveTransfers(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 15),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
