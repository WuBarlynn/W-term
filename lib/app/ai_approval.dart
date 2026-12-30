import 'ai_assistant.dart';

enum AiApprovalKind { allow, confirm, block }

/// Result of one command-permission check. The UI uses [reason] in the
/// approval dialog; tests assert the matrix without depending on widgets.
class AiApprovalDecision {
  final AiApprovalKind kind;
  final String reason;
  final String source;
  final int configRevision;
  final String connectionId;
  final String command;

  const AiApprovalDecision({
    required this.kind,
    required this.reason,
    required this.source,
    required this.configRevision,
    required this.connectionId,
    required this.command,
  });

  bool get allowed => kind == AiApprovalKind.allow;
  bool get needsConfirm => kind == AiApprovalKind.confirm;
}

String aiPermissionLabel(AiPermission permission) => switch (permission) {
  AiPermission.full => '完全访问 · 高危仍审批',
  AiPermission.readOnly => '只读自动批准',
  AiPermission.ask => '每次询问',
};

String highRiskReason(String command) {
  final value = command.trim();
  if (value.contains('|')) return '命令包含管道，必须确认后才能执行';
  if (value.contains('>') || value.contains('<')) {
    return '命令包含重定向，必须确认后才能执行';
  }
  if (value.contains('&&') || value.contains(';')) {
    return '命令包含组合符，必须确认后才能执行';
  }
  return '该命令被判定为高危操作，必须确认后才能执行';
}

/// Decide whether [command] may run under [permission]. High-risk patterns
/// always require confirmation, including in full-access mode.
AiApprovalDecision decideAiCommandApproval({
  required String command,
  required AiPermission permission,
  required String source,
  required int configRevision,
  required String connectionId,
}) {
  final trimmed = command.trim();
  if (trimmed.isEmpty) {
    return AiApprovalDecision(
      kind: AiApprovalKind.block,
      reason: '命令为空，已阻止执行',
      source: source,
      configRevision: configRevision,
      connectionId: connectionId,
      command: command,
    );
  }
  if (isHighRiskCommand(trimmed)) {
    return AiApprovalDecision(
      kind: AiApprovalKind.confirm,
      reason: highRiskReason(trimmed),
      source: source,
      configRevision: configRevision,
      connectionId: connectionId,
      command: trimmed,
    );
  }
  if (permission == AiPermission.full) {
    return AiApprovalDecision(
      kind: AiApprovalKind.allow,
      reason: '完全访问模式自动批准非高危命令',
      source: source,
      configRevision: configRevision,
      connectionId: connectionId,
      command: trimmed,
    );
  }
  if (permission == AiPermission.readOnly && isReadOnlyCommand(trimmed)) {
    return AiApprovalDecision(
      kind: AiApprovalKind.allow,
      reason: '只读诊断命令已自动批准',
      source: source,
      configRevision: configRevision,
      connectionId: connectionId,
      command: trimmed,
    );
  }
  if (permission == AiPermission.readOnly) {
    return AiApprovalDecision(
      kind: AiApprovalKind.confirm,
      reason: '当前为只读自动批准，该命令不在只读诊断列表中',
      source: source,
      configRevision: configRevision,
      connectionId: connectionId,
      command: trimmed,
    );
  }
  return AiApprovalDecision(
    kind: AiApprovalKind.confirm,
    reason: '当前为每次询问，执行前需要确认',
    source: source,
    configRevision: configRevision,
    connectionId: connectionId,
    command: trimmed,
  );
}
