import 'dart:async';

import 'package:flutter/material.dart';

import '../app/font_catalog.dart';

class McpBackgroundTerminalView {
  final String id, title, client, host, username, preview;
  final bool connected, foreground, active;
  const McpBackgroundTerminalView({
    required this.id,
    required this.title,
    required this.client,
    required this.host,
    required this.username,
    required this.preview,
    required this.connected,
    required this.foreground,
    required this.active,
  });
}

class McpBackgroundDialog extends StatefulWidget {
  final List<McpBackgroundTerminalView> Function() entries;
  final Future<void> Function(String sessionId) onOpen;
  final Future<void> Function(String sessionId) onClose;
  final VoidCallback? onShowInfo;
  const McpBackgroundDialog({
    super.key,
    required this.entries,
    required this.onOpen,
    required this.onClose,
    this.onShowInfo,
  });

  @override
  State<McpBackgroundDialog> createState() => _McpBackgroundDialogState();
}

class _McpBackgroundDialogState extends State<McpBackgroundDialog> {
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (mounted && !_busy) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _open(String id) async {
    setState(() => _busy = true);
    try {
      await widget.onOpen(id);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close(McpBackgroundTerminalView entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('关闭 MCP 终端“${entry.title}”？'),
        content: const Text('该终端连接会断开；MCP 客户端下次查询时不再看到此会话。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('关闭会话'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onClose(entry.id);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('关闭失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final entries = widget.entries();
    final width = (MediaQuery.sizeOf(context).width - 48).clamp(300.0, 620.0);
    return AlertDialog(
      key: const ValueKey('mcp-background-dialog'),
      title: Row(
        children: [
          Icon(Icons.smart_toy_outlined, size: 20, color: colors.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('MCP 后台终端')),
          Text(
            '${entries.length} 个',
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
      content: SizedBox(
        width: width,
        height: 380,
        child: entries.isEmpty
            ? Center(
                child: Text(
                  '暂无 MCP 后台终端\n外部 AI 通过 MCP 打开的后台终端会显示在这里，可实时打开到前台并接管。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            : ListView.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final statusColor = entry.connected
                      ? colors.primary
                      : colors.error;
                  return Padding(
                    key: ValueKey('mcp-bg-tile-${entry.id}'),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${entry.client} · ${entry.username}@${entry.host} · '
                                '${!entry.connected
                                    ? '已断开'
                                    : entry.foreground
                                    ? (entry.active ? '前台活动' : '前台标签')
                                    : '后台运行'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                entry.id,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontFamily: 'monospace',
                                  fontFamilyFallback: monoFontFallback,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              if (entry.preview.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainerHighest
                                        .withValues(alpha: .5),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    entry.preview.trim(),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontFamilyFallback: monoFontFallback,
                                      fontSize: 10,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: '打开到前台并接管',
                              child: FilledButton(
                                key: ValueKey('mcp-bg-open-${entry.id}'),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  minimumSize: const Size(0, 30),
                                ),
                                onPressed: _busy ? null : () => _open(entry.id),
                                child: const Text('打开到前台'),
                              ),
                            ),
                            IconButton(
                              key: ValueKey('mcp-bg-close-${entry.id}'),
                              tooltip: '关闭会话',
                              visualDensity: VisualDensity.compact,
                              onPressed: _busy ? null : () => _close(entry),
                              icon: const Icon(Icons.close_rounded, size: 17),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
      actions: [
        if (widget.onShowInfo != null)
          TextButton.icon(
            onPressed: widget.onShowInfo,
            icon: const Icon(Icons.hub_outlined, size: 16),
            label: const Text('连接信息'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
