import 'sync_store.dart';

enum SyncAvailability {
  unconfigured,
  missingToken,
  needsInitialization,
  needsRecovery,
  conflicts,
  pending,
  ready,
}

class SyncStatusSummary {
  final SyncAvailability state;
  final int conflicts;
  final bool canAutoSync;
  final String label;
  final String tooltip;
  const SyncStatusSummary({
    required this.state,
    required this.conflicts,
    required this.canAutoSync,
    required this.label,
    required this.tooltip,
  });
}

SyncStatusSummary summarizeSyncStatus(SyncProfile? profile, int conflicts) {
  if (profile == null || !profile.configured) {
    return const SyncStatusSummary(
      state: SyncAvailability.unconfigured,
      conflicts: 0,
      canAutoSync: false,
      label: 'GitHub 同步未配置',
      tooltip: 'GitHub 同步未配置：请先填写仓库与访问令牌',
    );
  }
  if (!profile.tokenSaved) {
    return SyncStatusSummary(
      state: SyncAvailability.missingToken,
      conflicts: conflicts,
      canAutoSync: false,
      label: '需要更新访问令牌',
      tooltip: 'GitHub 同步缺少访问令牌：请更新授权',
    );
  }
  if (!profile.initialized) {
    return SyncStatusSummary(
      state: SyncAvailability.needsInitialization,
      conflicts: conflicts,
      canAutoSync: false,
      label: '需要初始化同步空间',
      tooltip: 'GitHub 同步尚未初始化：请创建或接入同步空间',
    );
  }
  if (!profile.recoveryConfirmed) {
    return SyncStatusSummary(
      state: SyncAvailability.needsRecovery,
      conflicts: conflicts,
      canAutoSync: false,
      label: '需要核验恢复码',
      tooltip: 'GitHub 同步需要先核验恢复码',
    );
  }
  if (conflicts > 0) {
    return SyncStatusSummary(
      state: SyncAvailability.conflicts,
      conflicts: conflicts,
      canAutoSync: false,
      label: '同步冲突：$conflicts 项',
      tooltip: '同步冲突：$conflicts 项，点击审阅',
    );
  }
  if (profile.pending) {
    return SyncStatusSummary(
      state: SyncAvailability.pending,
      conflicts: 0,
      canAutoSync: false,
      label: '待处理同步',
      tooltip: '存在待处理同步批次，点击核实或恢复',
    );
  }
  return const SyncStatusSummary(
    state: SyncAvailability.ready,
    conflicts: 0,
    canAutoSync: true,
    label: 'GitHub 同步已就绪',
    tooltip: 'GitHub 同步已就绪',
  );
}

/// Shared runtime state for a background sync task owned by the workspace.
class SyncRunState {
  final bool running;
  final String message;
  final bool isError;
  final DateTime? finishedAt;
  const SyncRunState({
    this.running = false,
    this.message = '',
    this.isError = false,
    this.finishedAt,
  });
}
