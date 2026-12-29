import 'dart:async';

import 'ai_history.dart';

/// Serializes conversation persistence so panels submit ID-scoped mutations
/// instead of racing stale full snapshots.
class AiHistoryRepository {
  final AiHistoryStorage storage;
  Future<void> _chain = Future<void>.value();
  int revision = 0;
  bool readFailed = false;
  List<AiConversation> _cache = const [];

  AiHistoryRepository(this.storage);

  List<AiConversation> get snapshot => List.unmodifiable(_cache);

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final pending = _chain.then((_) => action());
    _chain = pending.then((_) {}, onError: (_) {});
    return pending;
  }

  Future<List<AiConversation>> load() => _enqueue(() async {
    try {
      _cache = await storage.readConversations();
      readFailed = false;
      return snapshot;
    } catch (_) {
      readFailed = true;
      rethrow;
    }
  });

  Future<List<AiConversation>> upsert(AiConversation conversation) =>
      _enqueue(() async {
        if (readFailed) {
          throw StateError('历史读取失败，已暂停覆盖保存');
        }
        final current = await storage.readConversations();
        final next = [
          conversation,
          for (final item in current)
            if (item.id != conversation.id) item,
        ];
        await _write(next);
        return snapshot;
      });

  Future<List<AiConversation>> delete(String id) => _enqueue(() async {
    if (readFailed) {
      throw StateError('历史读取失败，已暂停覆盖保存');
    }
    final current = await storage.readConversations();
    await _write([
      for (final item in current)
        if (item.id != id) item,
    ]);
    return snapshot;
  });

  Future<List<AiConversation>> replaceAll(List<AiConversation> conversations) =>
      _enqueue(() async {
        if (readFailed) {
          throw StateError('历史读取失败，已暂停覆盖保存');
        }
        await _write(conversations);
        return snapshot;
      });

  Future<void> _write(List<AiConversation> conversations) async {
    final normalized = normalizeAiConversations(conversations);
    await storage.writeConversations(normalized);
    _cache = normalized;
    revision++;
    aiHistoryRevision.value++;
  }
}

bool aiConversationHostConflicts(
  AiConversation local,
  AiConversation imported,
) {
  if (local.id != imported.id) return false;
  if (local.host.isEmpty || imported.host.isEmpty) return false;
  return local.host != imported.host;
}

List<AiConversation> mergeAiConversationsPreservingHosts(
  Iterable<AiConversation> local,
  Iterable<AiConversation> imported,
) {
  final byId = <String, AiConversation>{};
  for (final conversation in local) {
    byId[conversation.id] = conversation;
  }
  for (final conversation in imported) {
    final existing = byId[conversation.id];
    if (existing != null &&
        aiConversationHostConflicts(existing, conversation)) {
      continue;
    }
    if (existing == null ||
        conversation.updatedAt.isAfter(existing.updatedAt)) {
      byId[conversation.id] = conversation;
    }
  }
  return normalizeAiConversations(byId.values);
}
