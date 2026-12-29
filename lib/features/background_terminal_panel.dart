import 'package:flutter/material.dart';

import '../app/background_terminal.dart';
import '../app/errors.dart';
import '../app/font_catalog.dart';

class BackgroundTerminalPanel extends StatefulWidget {
  final String connectionId;
  final bool connected;
  final BackgroundTerminal? terminal;
  final bool active;
  const BackgroundTerminalPanel({
    super.key,
    required this.connectionId,
    this.connected = true,
    this.terminal,
    this.active = true,
  });

  @override
  State<BackgroundTerminalPanel> createState() =>
      _BackgroundTerminalPanelState();
}

class _BackgroundTerminalPanelState extends State<BackgroundTerminalPanel> {
  final input = TextEditingController();
  final scroll = ScrollController();
  bool busy = false;
  String? error;
  final drafts = <String, String>{};
  int _generation = 0;

  BackgroundTerminal get _terminal => widget.terminal ?? backgroundTerminal;

  @override
  void initState() {
    super.initState();
    _terminal.addListener(_entriesChanged);
    _markSeenIfActive();
  }

  @override
  void didUpdateWidget(covariant BackgroundTerminalPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.terminal != widget.terminal) {
      (oldWidget.terminal ?? backgroundTerminal).removeListener(
        _entriesChanged,
      );
      _terminal.addListener(_entriesChanged);
    }
    if (oldWidget.connectionId != widget.connectionId) {
      drafts[oldWidget.connectionId] = input.text;
      _generation++;
      input.text = drafts[widget.connectionId] ?? '';
      busy = false;
      error = null;
    }
    if (oldWidget.connectionId != widget.connectionId ||
        (!oldWidget.active && widget.active)) {
      _markSeenIfActive();
    }
  }

  @override
  void dispose() {
    _terminal.removeListener(_entriesChanged);
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _entriesChanged() => _markSeenIfActive();

  void _markSeenIfActive() {
    if (!widget.active || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active) {
        _terminal.markSeen(widget.connectionId);
      }
    });
  }

  Future<void> _run() async {
    final command = input.text.trim();
    if (command.isEmpty || busy || !widget.connected) return;
    final connectionId = widget.connectionId;
    final generation = _generation;
    setState(() {
      busy = true;
      error = null;
    });
    input.clear();
    drafts[connectionId] = '';
    try {
      await _terminal.run(connectionId, command, source: '手动');
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => error = userFacingError(e));
      }
    } finally {
      if (mounted && generation == _generation) setState(() => busy = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) {
          scroll.animateTo(
            scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _terminal,
      builder: (context, _) {
        final entries = _terminal.entriesFor(widget.connectionId);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
              child: Row(
                children: [
                  Icon(Icons.terminal_rounded, size: 16, color: colors.primary),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      '后台终端',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '清空后台记录',
                    visualDensity: VisualDensity.compact,
                    onPressed: entries.isEmpty
                        ? null
                        : () => _terminal.clear(widget.connectionId),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  ),
                ],
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.connected ? '暂无后台命令' : '当前会话未连接',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      itemCount: entries.length,
                      itemBuilder: (context, index) =>
                          _entryCard(context, entries[index]),
                    ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    error!,
                    style: TextStyle(fontSize: 11, color: colors.error),
                  ),
                ),
              ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: input,
                      enabled: !busy && widget.connected,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontFamilyFallback: monoFontFallback,
                        fontSize: 12,
                      ),
                      onSubmitted: (_) => _run(),
                      decoration: const InputDecoration(
                        hintText: '在后台终端执行命令…',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: busy ? '执行中' : '后台执行',
                    onPressed: busy || !widget.connected ? null : _run,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _entryCard(BuildContext context, BackgroundCommandEntry entry) {
    final colors = Theme.of(context).colorScheme;
    final failed = entry.error != null;
    final statusColor = entry.running
        ? colors.tertiary
        : failed
        ? colors.error
        : colors.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  entry.source,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  entry.running
                      ? '执行中…'
                      : failed
                      ? '执行失败'
                      : '已完成',
                  style: TextStyle(fontSize: 10, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            '\$ ${entry.command}',
            style: const TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: monoFontFallback,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (entry.running)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (failed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText(
                entry.error!,
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
            )
          else
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                entry.output.trim().isEmpty ? '（无输出）' : entry.output.trim(),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: monoFontFallback,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
