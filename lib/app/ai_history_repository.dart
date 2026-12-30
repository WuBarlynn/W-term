import 'dart:async';

import 'ai_history.dart';

final _sharedHistoryRepositories = <AiHistoryStorage, AiHistoryRepository>{};

/// One repository per storage instance so two panels cannot race stale writes.
AiHistoryRepository sharedAiHistoryRepository(AiHistoryStorage storage) =>
    _sharedHistoryRepositories.putIfAbsent(
      storage,
      () => AiHistoryRepository(storage),
    );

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
      _mutate((current) {
        return [
          conversation,
          for (final item in current)
            if (item.id != conversation.id) item,
        ];
      });

  Future<List<AiConversation>> delete(String id) => _mutate((current) {
    return [
      for (final item in current)
        if (item.id != id) item,
    ];
  });

  Future<List<AiConversation>> replaceAll(List<AiConversation> conversations) =>
      _mutate((_) => conversations);

  Future<List<AiConversation>> _mutate(
    List<AiConversation> Function(List<AiConversation> current) update,
  ) => _enqueue(() async {
    if (readFailed) {
      throw StateError('历史读取失败，已暂停覆盖保存');
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      final current = await storage.readConversations();
      final expected = aiHistoryFingerprint(current);
      final next = update(current);
      if (storage is AiHistoryCasStorage) {
        final wrote = await (storage as AiHistoryCasStorage)
            .tryWriteConversations(
              expectedFingerprint: expected,
              conversations: next,
            );
        if (!wrote) continue;
        _cache = normalizeAiConversations(next);
        revision++;
        aiHistoryRevision.value++;
        return snapshot;
      }
      final latest = aiHistoryFingerprint(await storage.readConversations());
      if (latest != expected) continue;
      await _write(next);
      return snapshot;
    }
    throw StateError('历史已被其他窗口更新，请重试保存');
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
