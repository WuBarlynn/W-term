import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/errors.dart';
import '../app/sync_status.dart';
import '../app/sync_store.dart';
import 'sync_conflicts_dialog.dart';
import 'sync_rotation_dialog.dart';
import 'sync_scope_dialog.dart';
import 'sync_disconnect_dialog.dart';
import 'sync_history_dialog.dart';

class SyncDialog extends StatefulWidget {
  final SyncStore store;
  final Future<String> Function()? onRunSync;
  final ValueListenable<SyncRunState>? runState;
  const SyncDialog({
    super.key,
    required this.store,
    this.onRunSync,
    this.runState,
  });
  @override
  State<SyncDialog> createState() => _SyncDialogState();
}

class _SyncDialogState extends State<SyncDialog> {
  final owner = TextEditingController();
  final repository = TextEditingController();
  final branch = TextEditingController(text: 'main');
  final token = TextEditingController();
  final secret = TextEditingController();
  final recovery = TextEditingController();
  final adoptionSecret = TextEditingController();
  String adoptionMode = 'password';
  bool adoptionConfirmed = false;
  SyncProfile? profile;
  int conflicts = 0;
  String mode = 'create', message = '', recoveryCode = '';
  bool settingsDirty = false;
  bool busy = true, consent = false, savedRecovery = false, cancelling = false;
  ValueNotifier<SyncRunState>? _localRunState;
  bool _syncRunning = false, _wasSyncRunning = false, _disposed = false;

  ValueListenable<SyncRunState> get _runState =>
      widget.runState ?? _localRunState!;

  @override
  void initState() {
    super.initState();
    if (widget.runState == null) {
      _localRunState = ValueNotifier(const SyncRunState());
    }
    _wasSyncRunning = _runState.value.running;
    _syncRunning = _wasSyncRunning;
    _runState.addListener(_runStateChanged);
    loadInitial();
  }

  void _runStateChanged() {
    if (!mounted) return;
    final state = _runState.value;
    final was = _wasSyncRunning;
    _wasSyncRunning = state.running;
    final finished = was && !state.running;
    setState(() {
      _syncRunning = state.running;
      if (state.running) {
        cancelling = false;
        message = '';
      } else if (finished) {
        cancelling = false;
        if (state.message.isNotEmpty) message = state.message;
      } else {
        cancelling = false;
      }
    });
    if (finished) unawaited(_refreshAfterSync());
  }

  Future<void> _refreshAfterSync() async {
    if (!mounted || busy) return;
    try {
      await refresh();
    } catch (_) {
      // Keep the sync result visible if the profile refresh fails.
    }
  }

  Future<String> _performLocalSync() async {
    final local = _localRunState!;
    local.value = const SyncRunState(running: true);
    try {
      final result = await widget.store.runSync();
      if (!_disposed) {
        local.value = SyncRunState(message: result, finishedAt: DateTime.now());
      }
      return result;
    } catch (error) {
      if (!_disposed) {
        local.value = SyncRunState(
          message: userFacingError(error),
          isError: true,
          finishedAt: DateTime.now(),
        );
      }
      rethrow;
    }
  }

  void _startBackgroundSync() {
    if (busy || settingsDirty || _runState.value.running) return;
    setState(() {
      message = '';
      cancelling = false;
    });
    try {
      final future = widget.onRunSync != null
          ? widget.onRunSync!()
          : _performLocalSync();
      unawaited(future.catchError((Object _) => ''));
    } catch (error) {
      if (mounted) setState(() => message = userFacingError(error));
    }
  }

  Future<void> refresh({bool fields = false}) async {
    final value = await widget.store.syncSettings();
    SyncReview? review;
    if (value.initialized && !value.pending) {
      try {
        review = await widget.store.syncConflicts();
      } catch (_) {
        // Pending batches can hide the conflict review without hiding settings.
      }
    }
    if (!mounted) return;
    setState(() {
      profile = value;
      conflicts = review?.items.length ?? 0;
      if (fields) {
        owner.text = value.owner;
        repository.text = value.repository;
        branch.text = value.branch;
      }
    });
  }

  Future<void> loadInitial() async {
    try {
      await refresh(fields: true);
    } catch (e) {
      if (mounted) setState(() => message = userFacingError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> action(Future<String> Function() work) async {
    setState(() {
      busy = true;
      cancelling = false;
      message = '';
    });
    try {
      final result = await work();
      if (mounted) setState(() => message = result);
    } catch (e) {
      if (mounted) setState(() => message = userFacingError(e));
    } finally {
      // Refresh even after a failed upload: the native outbox may now be pending.
      try {
        await refresh();
      } catch (_) {
        /* Keep the operation error visible. */
      }
      if (mounted) {
        setState(() {
          busy = false;
          cancelling = false;
        });
      }
    }
  }

  Future<void> cancel() async {
    setState(() => cancelling = true);
    try {
      await widget.store.cancelSync();
    } catch (e) {
      if (mounted) {
        setState(() {
          message = userFacingError(e);
          cancelling = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _runState.removeListener(_runStateChanged);
    _localRunState?.dispose();
    for (final c in [
      owner,
      repository,
      branch,
      token,
      secret,
      recovery,
      adoptionSecret,
    ]) {
      c.clear();
      c.dispose();
    }
    recoveryCode = '';
    super.dispose();
  }

  Widget field(
    String label,
    TextEditingController controller, {
    bool sensitive = false,
    bool enabled = true,
    String? helper,
    bool setting = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: controller,
      onChanged: setting ? (_) => setState(() => settingsDirty = true) : null,
      enabled: !busy && enabled,
      obscureText: sensitive,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: sensitive
          ? TextInputType.visiblePassword
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
      ),
    ),
  );

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
    child: Text(
      title,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _panel(BuildContext context, List<Widget> children) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _panelAction(Widget child) =>
      Padding(padding: const EdgeInsets.only(bottom: 12), child: child);

  Widget _statusBanner(
    BuildContext context,
    SyncProfile p,
    SyncStatusSummary summary,
  ) {
    final colors = Theme.of(context).colorScheme;
    final accent = switch (summary.state) {
      SyncAvailability.ready => colors.primary,
      SyncAvailability.conflicts => colors.error,
      SyncAvailability.pending => colors.tertiary,
      _ => colors.secondary,
    };
    final icon = switch (summary.state) {
      SyncAvailability.ready => Icons.cloud_done_rounded,
      SyncAvailability.conflicts => Icons.warning_amber_rounded,
      SyncAvailability.pending => Icons.cloud_sync_outlined,
      SyncAvailability.missingToken => Icons.key_off_outlined,
      SyncAvailability.needsInitialization ||
      SyncAvailability.needsRecovery => Icons.settings_suggest_outlined,
      SyncAvailability.unconfigured => Icons.cloud_off_outlined,
    };
    final target = p.configured
        ? '${p.owner}/${p.repository} · ${p.branch}'
        : '尚未填写仓库信息';
    return Container(
      key: const ValueKey('sync-dialog-status'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.16),
            accent.withValues(alpha: 0.04),
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.26)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 19, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  target,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (p.pending)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '上次发布待确认，重试时会先核对远端结果。',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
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

  Widget _messageBox(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 17,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              key: const ValueKey('sync-message'),
              style: const TextStyle(fontSize: 12.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final colors = Theme.of(context).colorScheme;
    final summary = summarizeSyncStatus(p, conflicts);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.sync_rounded,
                size: 19,
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Text('GitHub 同步设置')),
          ],
        ),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '使用已有的 GitHub 私有仓库和分支。请先在 GitHub 创建仓库并添加 README，再填写拥有该仓库 Contents 读写权限的令牌。',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
                ),
                const SizedBox(height: 14),
                if (p != null) ...[
                  _statusBanner(context, p, summary),
                  const SizedBox(height: 16),
                  _sectionTitle(context, '仓库与令牌'),
                  _panel(context, [
                    field(
                      '仓库所有者',
                      owner,
                      enabled: !p.initialized,
                      setting: true,
                    ),
                    field(
                      '仓库名称',
                      repository,
                      enabled: !p.initialized,
                      setting: true,
                    ),
                    field(
                      '分支',
                      branch,
                      enabled: !p.initialized,
                      setting: true,
                      helper: '填写 GitHub 上已有的分支，区分大小写，例如 main 或 master。',
                    ),
                    field(
                      'GitHub 令牌',
                      token,
                      setting: true,
                      sensitive: true,
                      helper: p.tokenSaved
                          ? '已加密保存在本机；留空保留现有令牌。请确认令牌授权了此仓库，且 Contents 为 Read and write。'
                          : '令牌加密保存在本机保险库。Fine-grained token 需选对 Resource owner、授权此仓库，并启用 Contents: Read and write。',
                    ),
                    _panelAction(
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => action(() async {
                                final value = token.text;
                                token.clear();
                                await widget.store.saveSyncSettings(
                                  owner.text,
                                  repository.text,
                                  branch.text,
                                  value,
                                );
                                if (mounted) {
                                  setState(() => settingsDirty = false);
                                }
                                return '仓库设置已保存';
                              }),
                        child: const Text('保存仓库设置'),
                      ),
                    ),
                  ]),
                  if (p.configured) ...[
                    _sectionTitle(context, '连接'),
                    _panel(context, [
                      _panelAction(
                        OutlinedButton.icon(
                          onPressed: busy || settingsDirty
                              ? null
                              : () => action(widget.store.checkSync),
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('检查仓库与分支'),
                        ),
                      ),
                      _panelAction(
                        OutlinedButton(
                          onPressed: busy || settingsDirty
                              ? null
                              : () async {
                                  final done = await showDialog<bool>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => SyncDisconnectDialog(
                                      store: widget.store,
                                    ),
                                  );
                                  if (done != true || !mounted) return;
                                  for (final c in [
                                    owner,
                                    repository,
                                    branch,
                                    token,
                                    secret,
                                    recovery,
                                    adoptionSecret,
                                  ]) {
                                    c.clear();
                                  }
                                  setState(() {
                                    profile = null;
                                    settingsDirty = false;
                                    recoveryCode = '';
                                    savedRecovery = false;
                                    consent = false;
                                    adoptionConfirmed = false;
                                    mode = 'create';
                                    adoptionMode = 'password';
                                    busy = true;
                                  });
                                  try {
                                    await refresh(fields: true);
                                    if (mounted) {
                                      setState(
                                        () => message = '已断开旧仓库。本机数据和仅本机规则保留，可填写新仓库后重新创建或接入。',
                                      );
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      setState(
                                        () => message = userFacingError(e),
                                      );
                                    }
                                  } finally {
                                    if (mounted) setState(() => busy = false);
                                  }
                                },
                          child: const Text('断开 / 更换同步仓库'),
                        ),
                      ),
                    ]),
                  ],
                  if (p.configured && !p.recoveryConfirmed) ...[
                    _sectionTitle(context, '同步空间'),
                    _panel(context, [
                      if (!p.initialized) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: DropdownButtonFormField<String>(
                            initialValue: mode,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: '同步空间',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'create',
                                child: Text('创建同步空间'),
                              ),
                              DropdownMenuItem(
                                value: 'password',
                                child: Text('使用同步口令接入'),
                              ),
                              DropdownMenuItem(
                                value: 'recovery',
                                child: Text('使用恢复码接入'),
                              ),
                            ],
                            onChanged: busy
                                ? null
                                : (v) => setState(() {
                                    mode = v!;
                                    secret.clear();
                                  }),
                          ),
                        ),
                      ],
                      if (!p.initialized || recoveryCode.isEmpty) ...[
                        field(
                          mode == 'recovery' && !p.initialized
                              ? '同步恢复码'
                              : '独立同步口令',
                          secret,
                          sensitive: true,
                          helper: mode == 'create' || p.initialized
                              ? '至少 12 个字符；所有设备使用同一同步口令。'
                              : null,
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('允许加密同步主机、文件夹、身份和命令片段'),
                          subtitle: const Text(
                            '包括已保存的密码和可导出私钥；服务器指纹与 GitHub 令牌不参与同步。',
                          ),
                          value: consent,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => consent = v!),
                        ),
                        _panelAction(
                          FilledButton(
                            onPressed: busy || settingsDirty || !consent
                                ? null
                                : () => action(() async {
                                    final value = secret.text;
                                    secret.clear();
                                    final code = await widget.store
                                        .initializeSync(
                                          p.initialized ? 'create' : mode,
                                          value,
                                        );
                                    if (mounted) {
                                      setState(() {
                                        recoveryCode = code;
                                        savedRecovery = false;
                                        recovery.clear();
                                      });
                                    }
                                    return code.isEmpty
                                        ? '已接入同步空间。点击立即同步以合并数据。'
                                        : '请离线保存恢复码，并在下方重新输入核验。';
                                  }),
                            child: Text(
                              p.initialized
                                  ? '重新生成恢复码'
                                  : mode == 'create'
                                  ? '创建同步空间'
                                  : '接入同步空间',
                            ),
                          ),
                        ),
                      ],
                      if (p.initialized) ...[
                        const Padding(
                          padding: EdgeInsets.only(bottom: 10),
                          child: Text('恢复码用于找回同步密钥，请离线保管。核验前不会上传数据。'),
                        ),
                        if (recoveryCode.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: SelectableText(recoveryCode),
                          ),
                        field('重新输入恢复码', recovery, sensitive: true),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('我已离线保存恢复码'),
                          value: savedRecovery,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => savedRecovery = v!),
                        ),
                        _panelAction(
                          FilledButton(
                            onPressed: busy || settingsDirty || !savedRecovery
                                ? null
                                : () => action(() async {
                                    final value = recovery.text;
                                    recovery.clear();
                                    await widget.store.confirmSyncRecovery(
                                      value,
                                    );
                                    if (mounted) {
                                      setState(() => recoveryCode = '');
                                    }
                                    return '恢复码核验通过，可以开始同步';
                                  }),
                            child: const Text('核验恢复码'),
                          ),
                        ),
                      ],
                    ]),
                  ],
                  if (p.initialized) ...[
                    _panel(context, [
                      _panelAction(
                        OutlinedButton(
                          onPressed: busy || settingsDirty
                              ? null
                              : () async {
                                  final saved = await showDialog<bool>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) =>
                                        SyncScopeDialog(store: widget.store),
                                  );
                                  if (!mounted) return;
                                  if (saved == true) {
                                    setState(
                                      () => message = '仅本机范围已保存；后续普通同步将应用这些规则',
                                    );
                                  }
                                },
                          child: const Text('管理仅本机范围'),
                        ),
                      ),
                    ]),
                  ],
                  if (p.recoveryConfirmed) ...[
                    _sectionTitle(context, '安全与维护'),
                    _panel(context, [
                      _panelAction(
                        OutlinedButton(
                          onPressed: busy || settingsDirty
                              ? null
                              : () async {
                                  final result = await showDialog<String>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) =>
                                        SyncRotationDialog(store: widget.store),
                                  );
                                  if (!mounted) return;
                                  if (result != null) {
                                    setState(() => message = result);
                                  }
                                  try {
                                    await refresh();
                                  } catch (e) {
                                    if (mounted) {
                                      setState(
                                        () => message = userFacingError(e),
                                      );
                                    }
                                  }
                                },
                          child: const Text('轮换 / 恢复同步密钥'),
                        ),
                      ),
                      ExpansionTile(
                        title: const Text('接入新同步密钥'),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(bottom: 10),
                        children: [
                          const Text(
                            '另一台设备轮换密钥后，输入新的同步口令或恢复码。验证成功只更新本机同步密钥；点击立即同步后再合并数据。',
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            key: ValueKey('adoption-$adoptionMode'),
                            initialValue: adoptionMode,
                            decoration: const InputDecoration(
                              labelText: '新密钥验证方式',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'password',
                                child: Text('新同步口令'),
                              ),
                              DropdownMenuItem(
                                value: 'recovery',
                                child: Text('新恢复码'),
                              ),
                            ],
                            onChanged: busy || p.pending
                                ? null
                                : (value) {
                                    setState(() {
                                      adoptionMode = value!;
                                      adoptionSecret.clear();
                                      adoptionConfirmed = false;
                                    });
                                  },
                          ),
                          const SizedBox(height: 14),
                          field(
                            adoptionMode == 'password' ? '输入新同步口令' : '输入新恢复码',
                            adoptionSecret,
                            sensitive: true,
                            enabled: !p.pending,
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('确认接入另一台设备轮换后的密钥'),
                            value: adoptionConfirmed,
                            onChanged: busy || p.pending
                                ? null
                                : (value) => setState(
                                    () => adoptionConfirmed = value!,
                                  ),
                          ),
                          if (p.pending)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 10),
                              child: Text('请先恢复待处理同步；不会丢弃发布结果未知的批次。'),
                            ),
                          _panelAction(
                            OutlinedButton(
                              onPressed:
                                  busy ||
                                      settingsDirty ||
                                      p.pending ||
                                      !adoptionConfirmed
                                  ? null
                                  : () => action(() async {
                                      final value = adoptionSecret.text;
                                      adoptionSecret.clear();
                                      if (value.isEmpty) {
                                        throw StateError('请输入新同步口令或恢复码');
                                      }
                                      final result = await widget.store
                                          .adoptSyncKey(adoptionMode, value);
                                      if (mounted) {
                                        setState(
                                          () => adoptionConfirmed = false,
                                        );
                                      }
                                      return result;
                                    }),
                              child: const Text('验证并接入新密钥'),
                            ),
                          ),
                        ],
                      ),
                    ]),
                    _sectionTitle(context, '同步操作'),
                    _panel(context, [
                      _panelAction(
                        OutlinedButton(
                          onPressed: busy || settingsDirty || p.pending
                              ? null
                              : () async {
                                  final result = await showDialog<String>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => SyncConflictsDialog(
                                      store: widget.store,
                                    ),
                                  );
                                  if (!mounted) return;
                                  if (result != null) {
                                    setState(() => message = result);
                                  }
                                  try {
                                    await refresh();
                                  } catch (e) {
                                    if (mounted) {
                                      setState(
                                        () => message = userFacingError(e),
                                      );
                                    }
                                  }
                                },
                          child: const Text('处理同步冲突'),
                        ),
                      ),
                      _panelAction(
                        OutlinedButton(
                          onPressed: busy || settingsDirty || p.pending
                              ? null
                              : () async {
                                  final result = await showDialog<String>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => SyncHistoryDialog(
                                      store: widget.store,
                                      currentRevision: p.revision,
                                    ),
                                  );
                                  if (!mounted) return;
                                  if (result != null) {
                                    setState(() => message = result);
                                  }
                                  try {
                                    await refresh();
                                  } catch (e) {
                                    if (mounted) {
                                      setState(
                                        () => message = userFacingError(e),
                                      );
                                    }
                                  }
                                },
                          child: const Text('版本历史'),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          p.pending
                              ? '有待处理的同步，将先核对发布结果。若远端已更新且旧批次确认未发布，会保留本机修改并重新合并。'
                              : '同步空间已就绪。首次接入会合并本机与远端数据。',
                        ),
                      ),
                      _panelAction(
                        FilledButton.icon(
                          onPressed: busy || settingsDirty || _syncRunning
                              ? null
                              : _startBackgroundSync,
                          icon: _syncRunning
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.sync),
                          label: Text(
                            _syncRunning
                                ? '正在后台同步…'
                                : p.pending
                                ? '恢复待处理同步'
                                : '立即同步',
                          ),
                        ),
                      ),
                    ]),
                  ],
                ],
                if (busy || _syncRunning)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: LinearProgressIndicator(),
                  ),
                if (settingsDirty)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('设置有改动，请先保存仓库设置。'),
                  ),
                if (message.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _messageBox(context),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if ((busy || _syncRunning) && profile != null)
            TextButton(
              onPressed: cancelling ? null : cancel,
              child: Text(cancelling ? '正在取消…' : '取消操作'),
            ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
