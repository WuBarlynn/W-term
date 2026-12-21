import 'package:flutter/widgets.dart';

enum SplitEdge { left, right, top, bottom }

enum BroadcastScope { off, tab, all }

/// Drag payloads use a prefix so a pane can be dropped on a tab or another
/// pane without being confused with a tab id.
String paneDragData(String sessionId) => 'pane:$sessionId';

String? paneDragSessionId(String data) =>
    data.startsWith('pane:') ? data.substring(5) : null;

/// Top tab label: custom name, aggregated split label, or host display name.
String tabDisplayTitle({
  String? customName,
  required List<String> hostNames,
  String fallback = '会话',
}) {
  final custom = customName?.trim() ?? '';
  if (custom.isNotEmpty) return custom;
  if (hostNames.length > 1) return '聚合窗口 · ${hostNames.length} 台主机';
  if (hostNames.isEmpty) return fallback;
  final name = hostNames.first.trim();
  return name.isEmpty ? fallback : name;
}

/// Sessions that receive a pane's keystrokes. The source pane is excluded and
/// only currently connected sessions are eligible.
List<String> broadcastTargetIds({
  required String sourceId,
  required BroadcastScope scope,
  required Iterable<String> tabSessionIds,
  required Iterable<String> allSessionIds,
  required Set<String> connectedSessionIds,
}) {
  if (scope == BroadcastScope.off) return const [];
  final candidates = scope == BroadcastScope.tab
      ? tabSessionIds
      : allSessionIds;
  return [
    for (final id in candidates)
      if (id != sourceId && connectedSessionIds.contains(id)) id,
  ];
}

sealed class PaneNode {
  const PaneNode();
}

final class SessionPane extends PaneNode {
  final String sessionId;
  const SessionPane(this.sessionId);
}

final class SplitPane extends PaneNode {
  final Axis axis;
  PaneNode first, second;
  double fraction;
  SplitPane(this.axis, this.first, this.second, {this.fraction = 0.5});
}

class WorkspaceTab {
  final String id;
  PaneNode root;
  String activeSessionId;
  String? customName;
  WorkspaceTab({
    required this.id,
    required this.root,
    required this.activeSessionId,
    this.customName,
  });
}

Set<String> sessionIds(PaneNode node) => sessionIdsOrdered(node).toSet();

/// Pane order as shown left-to-right/top-to-bottom, used for layout presets.
List<String> sessionIdsOrdered(PaneNode node) => switch (node) {
  SessionPane(:final sessionId) => [sessionId],
  SplitPane(:final first, :final second) => [
    ...sessionIdsOrdered(first),
    ...sessionIdsOrdered(second),
  ],
};

/// Arranges exactly four sessions in a 2×2 grid.
PaneNode fourPane(List<String> ids) {
  assert(ids.length == 4, 'fourPane requires four session ids');
  return SplitPane(
    Axis.horizontal,
    SplitPane(Axis.vertical, SessionPane(ids[0]), SessionPane(ids[1])),
    SplitPane(Axis.vertical, SessionPane(ids[2]), SessionPane(ids[3])),
  );
}

bool containsSession(PaneNode node, String sessionId) =>
    sessionIds(node).contains(sessionId);

String? firstSession(PaneNode node) => switch (node) {
  SessionPane(:final sessionId) => sessionId,
  SplitPane(:final first) => firstSession(first),
};

/// Removes one pane and folds empty splits. Returns null when the tree is empty.
PaneNode? removeSession(PaneNode node, String sessionId) {
  if (node is SessionPane) {
    return node.sessionId == sessionId ? null : node;
  }
  final split = node as SplitPane;
  final first = removeSession(split.first, sessionId);
  final second = removeSession(split.second, sessionId);
  if (first == null) return second;
  if (second == null) return first;
  return SplitPane(split.axis, first, second, fraction: split.fraction);
}

/// Swaps a pane's session id without changing the split tree or proportions.
PaneNode replaceSession(
  PaneNode node,
  String oldSessionId,
  String newSessionId,
) {
  if (node is SessionPane) {
    return node.sessionId == oldSessionId ? SessionPane(newSessionId) : node;
  }
  final split = node as SplitPane;
  return SplitPane(
    split.axis,
    replaceSession(split.first, oldSessionId, newSessionId),
    replaceSession(split.second, oldSessionId, newSessionId),
    fraction: split.fraction,
  );
}

/// Splits the pane showing [targetSessionId] at [edge] and inserts [incoming].
/// The tree is returned unchanged when the target is not present.
PaneNode splitAt(
  PaneNode node,
  String targetSessionId,
  SplitEdge edge,
  PaneNode incoming,
) {
  if (node is SessionPane) {
    if (node.sessionId != targetSessionId) return node;
    final horizontal = edge == SplitEdge.left || edge == SplitEdge.right;
    final incomingFirst = edge == SplitEdge.left || edge == SplitEdge.top;
    return SplitPane(
      horizontal ? Axis.horizontal : Axis.vertical,
      incomingFirst ? incoming : node,
      incomingFirst ? node : incoming,
    );
  }
  final split = node as SplitPane;
  if (containsSession(split.first, targetSessionId)) {
    return SplitPane(
      split.axis,
      splitAt(split.first, targetSessionId, edge, incoming),
      split.second,
      fraction: split.fraction,
    );
  }
  if (containsSession(split.second, targetSessionId)) {
    return SplitPane(
      split.axis,
      split.first,
      splitAt(split.second, targetSessionId, edge, incoming),
      fraction: split.fraction,
    );
  }
  return node;
}

SplitEdge edgeForAxis(Axis axis) =>
    axis == Axis.horizontal ? SplitEdge.right : SplitEdge.bottom;

typedef PaneSessionEncoder = Map<String, Object?> Function(String sessionId);
typedef PaneSessionDecoder = String? Function(Map<String, Object?> data);

/// Serializes a pane tree without credentials. Session descriptors are
/// provided by the caller so the layout file can only contain safe metadata.
Map<String, Object?> encodePaneNode(
  PaneNode node,
  PaneSessionEncoder encodeSession,
) {
  if (node is SessionPane) {
    return {'session': encodeSession(node.sessionId)};
  }
  final split = node as SplitPane;
  return {
    'axis': split.axis == Axis.horizontal ? 'h' : 'v',
    'fraction': split.fraction,
    'first': encodePaneNode(split.first, encodeSession),
    'second': encodePaneNode(split.second, encodeSession),
  };
}

PaneNode? decodePaneNode(Object? raw, PaneSessionDecoder decodeSession) {
  if (raw is! Map) return null;
  final session = raw['session'];
  if (session is Map) {
    final id = decodeSession(Map<String, Object?>.from(session));
    return id == null ? null : SessionPane(id);
  }
  final axis = raw['axis'];
  final first = decodePaneNode(raw['first'], decodeSession);
  final second = decodePaneNode(raw['second'], decodeSession);
  if ((axis != 'h' && axis != 'v') || first == null || second == null) {
    return null;
  }
  final fraction = raw['fraction'];
  return SplitPane(
    axis == 'h' ? Axis.horizontal : Axis.vertical,
    first,
    second,
    fraction: fraction is num ? fraction.toDouble().clamp(.15, .85) : .5,
  );
}

/// Picks the pane edge nearest to a drop position so a tab can be dropped
/// anywhere in the pane instead of only on a narrow edge strip.
SplitEdge nearestSplitEdge(Offset position, Size size) {
  if (size.isEmpty) return SplitEdge.right;
  final distances = {
    SplitEdge.left: position.dx,
    SplitEdge.right: size.width - position.dx,
    SplitEdge.top: position.dy,
    SplitEdge.bottom: size.height - position.dy,
  };
  return distances.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
}
