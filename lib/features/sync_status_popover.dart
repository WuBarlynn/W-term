import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/errors.dart';
import '../app/sync_status.dart';
import '../app/sync_store.dart';
import 'sync_conflicts_dialog.dart';
import 'sync_history_dialog.dart';

/// A compact floating status card for GitHub sync. Configuration lives in
/// Settings; this surface only reports status and offers quick actions.
/// Syncing runs in the workspace background task, so the card can be closed
/// at any time without cancelling the operation.
class SyncStatusPopover extends StatefulWidget {
  final SyncStore store;
  final SyncProfile? initialProfile;
  final int initialConflicts;
  final bool autoSyncEnabled;
  final int autoSyncIntervalMinutes;
  final Rect? anchorRect;
  final ValueListenable<SyncRunState> runState;
  final Future<String> Function() onRunSync;
  final Future<void> Function() onDataChanged;
  final void Function(SyncProfile profile, int conflicts)? onStatusChanged;
  final VoidCallback onOpenSettings;

  const SyncStatusPopover({
    super.key,
    required this.store,
    this.initialProfile,
    this.initialConflicts = 0,
    this.autoSyncEnabled = false,
    this.autoSyncIntervalMinutes = 15,
    this.anchorRect,
    required this.runState,
    required this.onRunSync,
    required this.onDataChanged,
    this.onStatusChanged,
    required this.onOpenSettings,
  });

  @override
  State<SyncStatusPopover> createState() => _SyncStatusPopoverState();
}

class _SyncStatusPopoverState extends State<SyncStatusPopover> {
  SyncProfile? profile;
  late int conflicts;
  bool loading = false;
  bool cancelling = false;
  bool _wasRunning = false;
  String localMessage = '';
  bool localMessageIsError = false;
  DateTime? localMessageAt;

  SyncRunState get _run => widget.runState.value;
  bool get _busy => _run.running;
  String get _message => localMessage.isNotEmpty ? localMessage : _run.message;
  bool get _messageIsError =>
      localMessage.isNotEmpty ? localMessageIsError : _run.isError;
  DateTime? get _finishedAt =>
      localMessage.isNotEmpty ? localMessageAt : _run.finishedAt;

  @override
  void initState() {
    super.initState();
    profile = widget.initialProfile;
    conflicts = widget.initialConflicts;
    loading = profile == null;
    _wasRunning = widget.runState.value.running;
    widget.runState.addListener(_onRunStateChanged);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(covariant SyncStatusPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runState != widget.runState) {
      oldWidget.runState.removeListener(_onRunStateChanged);
      widget.runState.addListener(_onRunStateChanged);
      _wasRunning = widget.runState.value.running;
    }
  }

  @override
  void dispose() {
    widget.runState.removeListener(_onRunStateChanged);
    super.dispose();
  }

  void _onRunStateChanged() {
    if (!mounted) return;
    final state = widget.runState.value;
    final was = _wasRunning;
    _wasRunning = state.running;
    setState(() {
      if (state.running) {
        cancelling = false;
        localMessage = '';
        localMessageIsError = false;
        localMessageAt = null;
      } else if (was) {
        cancelling = false;
      }
    });
    if (was && !state.running) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (profile == null) setState(() => loading = true);
    try {
      final value = await widget.store.syncSettings();
      SyncReview? review;
      if (value.initialized && !value.pending) {
        try {
          review = await widget.store.syncConflicts();
        } catch (_) {
          // A pending batch may legitimately hide the conflict review.
        }
      }
      if (!mounted) return;
      final nextConflicts = review?.items.length ?? 0;
      setState(() {
        profile = value;
        conflicts = nextConflicts;
        loading = false;
      });
      widget.onStatusChanged?.call(value, nextConflicts);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        if (profile == null) {
          localMessage = userFacingError(error);
          localMessageIsError = true;
          localMessageAt = DateTime.now();
        }
      });
    }
  }

  void _startSync() {
    if (_busy) return;
    setState(() {
      cancelling = false;
      localMessage = '';
      localMessageIsError = false;
      localMessageAt = null;
    });
    try {
      final future = widget.onRunSync();
      unawaited(future.catchError((Object _) => ''));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        localMessage = userFacingError(error);
        localMessageIsError = true;
        localMessageAt = DateTime.now();
      });
    }
  }

  Future<void> _cancel() async {
    if (!_busy || cancelling) return;
    setState(() => cancelling = true);
    try {
      await widget.store.cancelSync();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        localMessage = userFacingError(error);
        localMessageIsError = true;
        localMessageAt = DateTime.now();
        cancelling = false;
      });
    }
  }

  void _openSettings() {
    Navigator.of(context).pop();
    widget.onOpenSettings();
  }

  Future<void> _notifyDataChanged() async {
    try {
      await widget.onDataChanged();
    } catch (_) {
      // The operation result stays visible even if the list refresh fails.
    }
  }

  Future<void> _openConflicts() async {
    if (_busy) return;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SyncConflictsDialog(store: widget.store),
    );
    if (!mounted) return;
    if (result != null) {
      setState(() {
        localMessage = result;
        localMessageIsError = false;
        localMessageAt = DateTime.now();
      });
    }
    await _notifyDataChanged();
    await _refresh();
  }

  Future<void> _openHistory() async {
    final current = profile;
    if (_busy || current == null) return;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => SyncHistoryDialog(
        store: widget.store,
        currentRevision: current.revision,
      ),
    );
    if (!mounted) return;
    if (result != null) {
      setState(() {
        localMessage = result;
        localMessageIsError = false;
        localMessageAt = DateTime.now();
      });
    }
    await _notifyDataChanged();
    await _refresh();
  }

  IconData _statusIcon(SyncAvailability state) => switch (state) {
    SyncAvailability.conflicts => Icons.warning_amber_rounded,
    SyncAvailability.pending => Icons.cloud_sync_outlined,
    SyncAvailability.ready => Icons.cloud_done_rounded,
    SyncAvailability.missingToken => Icons.key_off_outlined,
    SyncAvailability.needsInitialization ||
    SyncAvailability.needsRecovery => Icons.settings_suggest_outlined,
    SyncAvailability.unconfigured => Icons.cloud_off_outlined,
  };

  Color _accent(BuildContext context, SyncStatusSummary status) {
    final colors = Theme.of(context).colorScheme;
    return switch (status.state) {
      SyncAvailability.ready => colors.primary,
      SyncAvailability.conflicts => colors.error,
      SyncAvailability.pending => colors.tertiary,
      _ => colors.secondary,
    };
  }

  String _detail(SyncStatusSummary status) => switch (status.state) {
    SyncAvailability.unconfigured => '连接一个私有 GitHub 仓库，主机、身份、片段与设置将端到端加密同步。',
    SyncAvailability.missingToken => '已保存的访问令牌不可用，请在同步设置中更新 GitHub 令牌。',
    SyncAvailability.needsInitialization =>
      '仓库已填写，还需要创建同步空间，或用同步口令 / 恢复码接入已有空间。',
    SyncAvailability.needsRecovery => '请先在同步设置中离线保存并重新输入恢复码；核验前不会上传任何数据。',
    SyncAvailability.conflicts =>
      '有 ${status.conflicts} 项记录在本机与远端都被修改，双方数据均已保留，请选择要保留的版本。',
    SyncAvailability.pending => '上次发布结果尚未确认。恢复同步会先核对远端状态，不会丢弃本机修改。',
    SyncAvailability.ready =>
      widget.autoSyncEnabled
          ? '自动同步已开启，每 ${widget.autoSyncIntervalMinutes} 分钟检查一次；也可以立即手动同步。'
          : '同步空间已就绪，点击立即同步可拉取并合并最新数据。',
  };

  Widget _chip(IconData icon, String label, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: accent.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: accent),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            height: 1.1,
            fontWeight: FontWeight.w600,
            color: accent,
          ),
        ),
      ],
    ),
  );

  Widget _repositoryCard(BuildContext context, SyncProfile p, Color accent) {
    final colors = Theme.of(context).colorScheme;
    final revision = p.revision.isEmpty
        ? ''
        : p.revision.substring(0, math.min(7, p.revision.length));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.folder_outlined, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${p.owner}/${p.repository}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _chip(Icons.call_split_rounded, p.branch, colors.primary),
                    if (revision.isNotEmpty)
                      _chip(Icons.tag_rounded, revision, accent),
                    _chip(
                      widget.autoSyncEnabled
                          ? Icons.schedule_rounded
                          : Icons.touch_app_outlined,
                      widget.autoSyncEnabled ? '自动同步' : '手动同步',
                      accent,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageBanner(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final message = _message;
    final isError = _messageIsError;
    final finishedAt = _finishedAt;
    final background = isError
        ? colors.errorContainer
        : colors.primaryContainer;
    final foreground = isError
        ? colors.onErrorContainer
        : colors.onPrimaryContainer;
    return Container(
      key: const ValueKey('sync-popover-message'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: background.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 17,
            color: foreground,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: foreground,
                  ),
                ),
                if (!isError && finishedAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '更新于 ${_timeText(finishedAt)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: foreground.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _timeText(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(value.hour)}:${two(value.minute)}';
  }

  Widget _footer(
    BuildContext context, {
    required SyncStatusSummary status,
    required bool busy,
    required bool needsSetup,
    required bool conflictsState,
    required bool showHistory,
    required bool showSettings,
    required Color accent,
  }) {
    final colors = Theme.of(context).colorScheme;
    final label = busy
        ? '正在同步…'
        : loading
        ? '正在读取…'
        : conflictsState
        ? '审阅冲突'
        : status.state == SyncAvailability.pending
        ? '恢复并完成同步'
        : needsSetup
        ? '打开同步设置'
        : '立即同步';
    final icon = loading
        ? Icons.hourglass_top_rounded
        : conflictsState
        ? Icons.fact_check_outlined
        : needsSetup
        ? Icons.tune_rounded
        : status.state == SyncAvailability.pending
        ? Icons.sync_problem_outlined
        : Icons.sync_rounded;
    final onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    VoidCallback? action;
    if (!busy && !loading) {
      if (conflictsState) {
        action = () => unawaited(_openConflicts());
      } else if (needsSetup) {
        action = _openSettings;
      } else {
        action = _startSync;
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: const ValueKey('sync-popover-primary'),
            onPressed: action,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(icon, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              backgroundColor: conflictsState ? colors.error : accent,
              foregroundColor: conflictsState ? colors.onError : onAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (busy)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextButton(
                key: const ValueKey('sync-popover-cancel'),
                onPressed: cancelling ? null : () => unawaited(_cancel()),
                child: Text(cancelling ? '正在取消…' : '取消操作'),
              ),
            ),
          if (!busy && (showSettings || showHistory))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (showHistory)
                    TextButton.icon(
                      key: const ValueKey('sync-popover-history'),
                      onPressed: () => unawaited(_openHistory()),
                      icon: const Icon(Icons.history_rounded, size: 17),
                      label: const Text('版本历史'),
                    ),
                  if (showSettings)
                    TextButton.icon(
                      key: const ValueKey('sync-popover-settings'),
                      onPressed: _openSettings,
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: const Text('同步设置'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = profile;
    final status = summarizeSyncStatus(p, conflicts);
    final accent = _accent(context, status);
    final busy = _busy;
    final message = _message;
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final anchored = widget.anchorRect != null && width >= 640;
    final cardMaxWidth = math.min(386.0, width - 32.0);
    var left = 18.0;
    var bottom = 74.0;
    if (anchored) {
      final anchor = widget.anchorRect!;
      left = anchor.left
          .clamp(8.0, math.max(8.0, width - cardMaxWidth - 8.0))
          .toDouble();
      bottom = (size.height - anchor.top + 8.0)
          .clamp(8.0, math.max(8.0, size.height - 16.0))
          .toDouble();
    }
    final needsSetup =
        status.state == SyncAvailability.unconfigured ||
        status.state == SyncAvailability.missingToken ||
        status.state == SyncAvailability.needsInitialization ||
        status.state == SyncAvailability.needsRecovery;
    final conflictsState = status.state == SyncAvailability.conflicts;
    final showSettings = !needsSetup;
    final showHistory =
        p?.initialized == true && (p?.recoveryConfirmed ?? false);
    final statusText = busy ? '正在后台同步…' : status.label;
    return Dialog(
      alignment: anchored ? Alignment.bottomLeft : Alignment.center,
      insetPadding: anchored
          ? EdgeInsets.fromLTRB(left, 12, 12, bottom)
          : const EdgeInsets.all(16),
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: cardMaxWidth),
        child: Material(
          key: const ValueKey('sync-status-popover'),
          color: colors.surface,
          elevation: 18,
          shadowColor: Colors.black.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 8, 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: 0.17),
                      accent.withValues(alpha: 0.03),
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _statusIcon(status.state),
                        size: 23,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'GitHub 同步',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            statusText,
                            key: const ValueKey('sync-popover-status'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 19),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      else ...[
                        Text(
                          _detail(status),
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (p != null && p.configured) ...[
                          const SizedBox(height: 12),
                          _repositoryCard(context, p, accent),
                        ],
                        if (message.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _messageBanner(context),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              if (busy)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: const LinearProgressIndicator(minHeight: 3),
                  ),
                ),
              _footer(
                context,
                status: status,
                busy: busy,
                needsSetup: needsSetup,
                conflictsState: conflictsState,
                showHistory: showHistory,
                showSettings: showSettings,
                accent: accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
