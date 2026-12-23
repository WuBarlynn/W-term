import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/background_terminal.dart';
import '../app/font_catalog.dart';

/// Shows commands executed by the in-app AI and external MCP clients for the
/// current terminal session without injecting text into the live shell prompt.
///
/// On phones the same records are shown from the pane toolbar (`inline`) so the
/// overlay never covers terminal text.
class TerminalCommandOverlay extends StatefulWidget {
  final String connectionId;
  final BackgroundTerminal? terminal;
  final VoidCallback? onOpenBackground;
  final bool inline;

  const TerminalCommandOverlay({
    super.key,
    required this.connectionId,
    this.terminal,
    this.onOpenBackground,
    this.inline = false,
  });

  @override
  State<TerminalCommandOverlay> createState() => _TerminalCommandOverlayState();
}

class _TerminalCommandOverlayState extends State<TerminalCommandOverlay> {
  bool _expanded = false;
  String? _dismissedLatestId;

  BackgroundTerminal get _terminal => widget.terminal ?? backgroundTerminal;

  @override
  void didUpdateWidget(covariant TerminalCommandOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectionId != widget.connectionId) {
      _expanded = false;
      _dismissedLatestId = null;
    }
  }

  bool _visibleFor(BackgroundCommandEntry entry) =>
      entry.source == 'AI' || entry.source.startsWith('MCP');

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _terminal,
      builder: (context, _) {
        final entries = _terminal
            .entriesFor(widget.connectionId)
            .where(_visibleFor)
            .toList(growable: false);
        if (entries.isEmpty) return const SizedBox.shrink();
        final latest = entries.last;
        if (_dismissedLatestId == latest.id) return const SizedBox.shrink();
        final colors = Theme.of(context).colorScheme;
        final running = entries.where((entry) => entry.running).length;
        final shown = entries.reversed.take(8).toList(growable: false);
        if (widget.inline) {
          return IconButton(
            key: const ValueKey('terminal-command-overlay-inline'),
            tooltip: running > 0
                ? 'AI / MCP 执行记录（$running 个执行中）'
                : 'AI / MCP 执行记录',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 36, height: 30),
            onPressed: () => _showRecords(context, entries, shown),
            icon: Badge(
              isLabelVisible: running > 0,
              smallSize: 7,
              backgroundColor: colors.tertiary,
              child: Icon(
                Icons.auto_awesome,
                size: 17,
                color: latest.error != null
                    ? colors.error
                    : latest.running
                    ? colors.tertiary
                    : const Color(0xffa5adba),
              ),
            ),
          );
        }
        final activeColor = latest.error != null
            ? colors.error
            : latest.running
            ? colors.tertiary
            : colors.primary;
        return LayoutBuilder(
          builder: (context, constraints) {
            // A very short pane must not be covered by its own record overlay.
            if (constraints.hasBoundedHeight && constraints.maxHeight < 56) {
              return const SizedBox.shrink();
            }
            final listMax = constraints.hasBoundedHeight
                ? math.max(60.0, math.min(210.0, constraints.maxHeight - 52))
                : 210.0;
            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Material(
                key: const ValueKey('terminal-command-overlay'),
                color: colors.surfaceContainerHigh.withValues(alpha: .96),
                elevation: 4,
                shadowColor: Colors.black.withValues(alpha: .22),
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            key: const ValueKey(
                              'terminal-command-overlay-toggle',
                            ),
                            onTap: () => setState(() => _expanded = !_expanded),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.auto_awesome,
                                    size: 14,
                                    color: activeColor,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _expanded ? 'AI / MCP 执行记录' : 'AI / MCP',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (running > 0) ...[
                                    const SizedBox(width: 6),
                                    SizedBox(
                                      width: 11,
                                      height: 11,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.tertiary,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '\$ ${latest.command}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontFamilyFallback: monoFontFallback,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    _expanded
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                    size: 16,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('terminal-command-overlay-close'),
                          tooltip: '隐藏命令记录',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 26,
                            height: 26,
                          ),
                          onPressed: () =>
                              setState(() => _dismissedLatestId = latest.id),
                          icon: const Icon(Icons.close_rounded, size: 14),
                        ),
                      ],
                    ),
                    if (_expanded) ...[
                      const Divider(height: 1),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: listMax),
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          children: [
                            for (final entry in shown)
                              _entryRow(context, colors, entry),
                          ],
                        ),
                      ),
                      if (widget.onOpenBackground != null) ...[
                        const Divider(height: 1),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            key: const ValueKey(
                              'terminal-command-overlay-open-background',
                            ),
                            onPressed: widget.onOpenBackground,
                            icon: const Icon(Icons.open_in_new, size: 13),
                            label: const Text(
                              '查看后台终端输出',
                              style: TextStyle(fontSize: 10.5),
                            ),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Phone view: the records live in the pane toolbar and open in a sheet that
  /// is bounded by the current window with its own scrolling.
  void _showRecords(
    BuildContext context,
    List<BackgroundCommandEntry> entries,
    List<BackgroundCommandEntry> shown,
  ) {
    final colors = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: colors.surfaceContainerHigh,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  'AI / MCP 执行记录 · 共 ${entries.length} 条',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  children: [
                    for (final entry in shown)
                      _entryRow(sheetContext, colors, entry),
                  ],
                ),
              ),
              if (widget.onOpenBackground != null) ...[
                const Divider(height: 1),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      widget.onOpenBackground!();
                    },
                    icon: const Icon(Icons.open_in_new, size: 14),
                    label: const Text(
                      '查看后台终端输出',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _entryRow(
    BuildContext context,
    ColorScheme colors,
    BackgroundCommandEntry entry,
  ) {
    final failed = entry.error != null;
    final statusColor = entry.running
        ? colors.tertiary
        : failed
        ? colors.error
        : colors.primary;
    return Padding(
      key: ValueKey('terminal-command-entry-${entry.id}'),
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  entry.source,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SelectableText(
                  '\$ ${entry.command}',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontFamilyFallback: monoFontFallback,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                entry.running
                    ? '执行中'
                    : failed
                    ? '失败'
                    : '完成',
                style: TextStyle(fontSize: 9.5, color: statusColor),
              ),
            ],
          ),
          if (failed)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 1),
              child: Text(
                entry.error!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: colors.error),
              ),
            )
          else if (!entry.running && entry.output.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 1),
              child: Text(
                entry.output.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: monoFontFallback,
                  fontSize: 10.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
