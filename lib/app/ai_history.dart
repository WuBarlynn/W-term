import 'dart:convert';

import 'package:flutter/foundation.dart';

const aiHistoryMaxBytes = 2 * 1024 * 1024;
const aiHistoryMaxConversations = 80;
const aiHistoryMaxMessages = 200;

class AiConversationMessage {
  final String role, content;
  final String? command, reasoningContent;
  const AiConversationMessage({
    required this.role,
    required this.content,
    this.command,
    this.reasoningContent,
  });

  Map<String, Object?> toJson() => {
    'role': role,
    'content': content,
    if (command != null && command!.isNotEmpty) 'command': command,
    if (reasoningContent != null && reasoningContent!.isNotEmpty)
      'reasoningContent': reasoningContent,
  };

  static AiConversationMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final role = raw['role'];
    final content = raw['content'];
    if (role is! String || (role != 'user' && role != 'assistant')) {
      return null;
    }
    if (content is! String) return null;
    final command = raw['command'];
    final reasoning = raw['reasoningContent'];
    return AiConversationMessage(
      role: role,
      content: content,
      command: command is String && command.isNotEmpty ? command : null,
      reasoningContent: reasoning is String && reasoning.isNotEmpty
          ? reasoning
          : null,
    );
  }
}

class AiConversation {
  final String id, title;
  final DateTime createdAt, updatedAt;
  final List<AiConversationMessage> messages;

  /// Host binding. `host` is the stable key (`id:<hostId>` for saved hosts or
  /// `endpoint:<user>@<host>` for ad-hoc sessions) and `hostName` is only for
  /// display. Legacy conversations start empty and are adopted by the first
  /// host that opens them after upgrading.
  final String host, hostName;
  const AiConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.messages,
    this.host = '',
    this.hostName = '',
  });

  AiConversation copyWith({
    String? title,
    DateTime? updatedAt,
    List<AiConversationMessage>? messages,
    String? host,
    String? hostName,
  }) => AiConversation(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    messages: messages ?? this.messages,
    host: host ?? this.host,
    hostName: hostName ?? this.hostName,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'messages': [for (final message in messages) message.toJson()],
    if (host.isNotEmpty) 'host': host,
    if (hostName.isNotEmpty) 'hostName': hostName,
  };

  static AiConversation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final createdAt = raw['createdAt'];
    final updatedAt = raw['updatedAt'];
    final messages = raw['messages'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9_.-]{1,128}$').hasMatch(id) ||
        title is! String ||
        title.contains('\u0000') ||
        createdAt is! int ||
        updatedAt is! int ||
        createdAt < 0 ||
        updatedAt < createdAt ||
        messages is! List) {
      return null;
    }
    final parsed = <AiConversationMessage>[];
    for (final message in messages) {
      final item = AiConversationMessage.fromJson(message);
      if (item == null) return null;
      parsed.add(item);
    }
    final rawHost = raw['host'];
    final rawHostName = raw['hostName'];
    final host =
        rawHost is String &&
            rawHost.length <= 512 &&
            !rawHost.contains('\u0000')
        ? rawHost
        : '';
    final hostName =
        rawHostName is String &&
            rawHostName.length <= 256 &&
            !rawHostName.contains('\u0000')
        ? rawHostName
        : '';
    return AiConversation(
      id: id,
      title: title.trim().isEmpty ? '新对话' : title,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt),
      messages: List.unmodifiable(parsed),
      host: host,
      hostName: hostName,
    );
  }
}

String normalizeAiHostAddress(String host) {
  var value = host.trim().toLowerCase();
  if (value.startsWith('[') && value.endsWith(']') && value.length > 2) {
    value = value.substring(1, value.length - 1);
  }
  return value;
}

/// Legacy ad-hoc key used before ports were recorded.
String aiLegacyEndpointHostKey({
  required String host,
  required String username,
}) => 'endpoint:${username.trim()}@${host.trim()}';

/// Stable conversation binding key for a terminal session.
/// Saved hosts keep `id:<hostId>`. Ad-hoc sessions include the port so
/// `user@host:22` and `user@host:2222` stay separate.
String aiHostKeyFor({
  required String hostId,
  required String host,
  required String username,
  int port = 22,
}) => hostId.trim().isNotEmpty
    ? 'id:${hostId.trim()}'
    : 'endpoint:${username.trim()}@${normalizeAiHostAddress(host)}:$port';

bool aiHostKeyLooksValid(String host) {
  final value = host.trim();
  if (value.isEmpty) return true;
  return value.startsWith('id:') || value.startsWith('endpoint:');
}

class AiHistoryImportPlan {
  final List<AiConversation> matched, otherHost, unbound, invalid;
  final int conflicts;
  const AiHistoryImportPlan({
    required this.matched,
    required this.otherHost,
    required this.unbound,
    required this.invalid,
    required this.conflicts,
  });
}

AiHistoryImportPlan planAiHistoryImport({
  required List<AiConversation> imported,
  required List<AiConversation> existing,
  required String currentHost,
  String? legacy,
  int port = 22,
}) {
  final matched = <AiConversation>[];
  final otherHost = <AiConversation>[];
  final unbound = <AiConversation>[];
  final invalid = <AiConversation>[];
  var conflicts = 0;
  for (final conversation in imported) {
    if (!aiHostKeyLooksValid(conversation.host)) {
      invalid.add(conversation);
      continue;
    }
    if (conversation.host.isEmpty) {
      unbound.add(conversation);
      continue;
    }
    if (aiHostKeyMatches(
      stored: conversation.host,
      current: currentHost,
      legacy: legacy,
      port: port,
    )) {
      matched.add(conversation);
      if (existing.any(
        (item) => item.id == conversation.id && item.host == conversation.host,
      )) {
        conflicts++;
      }
    } else {
      otherHost.add(conversation);
    }
  }
  return AiHistoryImportPlan(
    matched: matched,
    otherHost: otherHost,
    unbound: unbound,
    invalid: invalid,
    conflicts: conflicts,
  );
}

bool aiHostKeyMatches({
  required String stored,
  required String current,
  String? legacy,
  int port = 22,
}) {
  if (stored.isEmpty) return true;
  if (stored == current) return true;
  // Portless legacy keys are only treated as the default SSH port. Other
  // ports keep the old record unbound until the user chooses an owner.
  return legacy != null && stored == legacy && port == 22;
}

/// Human-readable host label shown in the AI panel and history.
String aiHostLabelFor({required String host, required String username}) {
  final name = host.trim();
  if (name.isEmpty) return '本机';
  final user = username.trim();
  return user.isEmpty ? name : '$user@$name';
}

String aiConversationTitleFrom(String text) {
  final collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.isEmpty) return '新对话';
  final runes = collapsed.runes.toList();
  if (runes.length <= 40) return collapsed;
  return '${String.fromCharCodes(runes.take(40))}…';
}

abstract interface class AiHistoryStorage {
  Future<List<AiConversation>> readConversations();
  Future<void> writeConversations(List<AiConversation> conversations);
}

/// Optional compare-and-swap write used when two windows share a vault.
abstract interface class AiHistoryCasStorage {
  Future<String> conversationsFingerprint();
  Future<bool> tryWriteConversations({
    required String expectedFingerprint,
    required List<AiConversation> conversations,
  });
}

String aiHistoryFingerprint(Iterable<AiConversation> conversations) =>
    encodeAiConversations(normalizeAiConversations(conversations));

final ValueNotifier<int> aiHistoryRevision = ValueNotifier(0);

int _conversationBytes(AiConversation conversation) =>
    utf8.encode(jsonEncode(conversation.toJson())).length;

String _truncateUtf8(String value, int maxBytes) {
  if (utf8.encode(value).length <= maxBytes) return value;
  final buffer = StringBuffer();
  var bytes = 0;
  for (final rune in value.runes) {
    final chunk = String.fromCharCode(rune);
    final size = utf8.encode(chunk).length;
    if (bytes + size > maxBytes) break;
    buffer.write(chunk);
    bytes += size;
  }
  return buffer.toString();
}

List<AiConversation> normalizeAiConversations(
  Iterable<AiConversation> source, {
  int maxBytes = aiHistoryMaxBytes,
}) {
  final sorted = [...source]
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final kept = <AiConversation>[];
  final sizes = <int>[];
  var total = 0;
  for (final entry in sorted) {
    if (kept.length >= aiHistoryMaxConversations) break;
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,128}$').hasMatch(entry.id)) continue;
    var messages = [...entry.messages];
    if (messages.length > aiHistoryMaxMessages) {
      messages = messages.sublist(messages.length - aiHistoryMaxMessages);
    }
    messages = [
      for (final message in messages)
        if (message.role == 'user' || message.role == 'assistant')
          AiConversationMessage(
            role: message.role,
            content: _truncateUtf8(message.content, 1024 * 1024),
            command: message.command == null
                ? null
                : _truncateUtf8(message.command!, 64 * 1024),
            reasoningContent: message.reasoningContent == null
                ? null
                : _truncateUtf8(message.reasoningContent!, 1024 * 1024),
          ),
    ];
    if (messages.isEmpty) continue;
    var conversation = AiConversation(
      id: entry.id,
      title: _truncateUtf8(
        entry.title.trim().isEmpty ? '新对话' : entry.title,
        2048,
      ),
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt.isBefore(entry.createdAt)
          ? entry.createdAt
          : entry.updatedAt,
      messages: List.unmodifiable(messages),
      host: _truncateUtf8(entry.host, 512),
      hostName: _truncateUtf8(entry.hostName, 256),
    );
    var size = _conversationBytes(conversation);
    if (size > maxBytes) {
      while (conversation.messages.length > 1 && size > maxBytes) {
        conversation = conversation.copyWith(
          messages: conversation.messages.sublist(1),
        );
        size = _conversationBytes(conversation);
      }
      if (size > maxBytes) continue;
    }
    kept.add(conversation);
    sizes.add(size);
    total += size;
  }
  while (kept.length > 1 && total > maxBytes) {
    kept.removeLast();
    total -= sizes.removeLast();
  }
  if (kept.length == 1 && total > maxBytes) {
    var conversation = kept.single;
    var size = sizes.single;
    while (conversation.messages.length > 1 && size > maxBytes) {
      conversation = conversation.copyWith(
        messages: conversation.messages.sublist(1),
      );
      size = _conversationBytes(conversation);
    }
    if (size > maxBytes) return const [];
    kept[0] = conversation;
  }
  return List.unmodifiable(kept);
}

String encodeAiConversations(Iterable<AiConversation> conversations) =>
    jsonEncode([for (final item in conversations) item.toJson()]);

List<AiConversation> decodeAiConversations(String raw) {
  if (raw.trim().isEmpty || raw.trim() == '[]') return const [];
  try {
    final value = jsonDecode(raw);
    if (value is! List) return const [];
    final result = <AiConversation>[];
    for (final item in value) {
      final parsed = AiConversation.fromJson(item);
      if (parsed != null) result.add(parsed);
    }
    return normalizeAiConversations(result);
  } catch (_) {
    return const [];
  }
}

class SyncedAiHistoryCodec {
  static const shardCount = 8;
  static const profilePrefix = 'ai-history-';

  static int shardFor(String id) {
    var hash = 0x811c9dc5;
    for (final unit in id.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash % shardCount;
  }

  static Map<String, Object?> compatibleProfile(String key, Object? value) => {
    'version': 1,
    'appearance': <String, Object?>{},
    'plugins': <String, Object?>{},
    'pinned': <String, Object?>{},
    'highlights': <String, Object?>{},
    key: value,
  };

  static Map<String, Map<String, Object?>> encodeProfiles(
    List<AiConversation> conversations,
  ) {
    final normalized = normalizeAiConversations(conversations);
    final buckets = List.generate(shardCount, (_) => <AiConversation>[]);
    for (final conversation in normalized) {
      buckets[shardFor(conversation.id)].add(conversation);
    }
    return {
      for (var index = 0; index < shardCount; index++)
        '$profilePrefix$index': compatibleProfile('aiHistory', {
          'version': 1,
          'conversations': [
            for (final conversation in buckets[index]) conversation.toJson(),
          ],
        }),
    };
  }

  static bool hasProfiles(Map<String, dynamic> profiles) =>
      profiles.keys.any((key) => key.startsWith(profilePrefix));

  static List<AiConversation> decodeProfiles(Map<String, dynamic> profiles) {
    final byId = <String, AiConversation>{};
    for (final entry in profiles.entries) {
      if (!entry.key.startsWith(profilePrefix)) continue;
      final profile = entry.value;
      if (profile is! Map) continue;
      final rawHistory = profile['aiHistory'];
      if (rawHistory is! Map ||
          rawHistory['version'] != 1 ||
          rawHistory['conversations'] is! List) {
        continue;
      }
      for (final raw in rawHistory['conversations'] as List) {
        final conversation = AiConversation.fromJson(raw);
        if (conversation == null) continue;
        final existing = byId[conversation.id];
        if (existing == null ||
            conversation.updatedAt.isAfter(existing.updatedAt)) {
          byId[conversation.id] = conversation;
        }
      }
    }
    return normalizeAiConversations(byId.values);
  }
}

String encodeAiHistoryExport(Iterable<AiConversation> conversations) =>
    const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'conversations': [
        for (final conversation in normalizeAiConversations(conversations))
          conversation.toJson(),
      ],
    });

List<AiConversation> decodeAiHistoryExport(String json) {
  final value = jsonDecode(json);
  if (value is! Map || value['version'] != 1) {
    throw const FormatException('不支持的 AI 对话导出格式');
  }
  final rawConversations = value['conversations'];
  if (rawConversations is! List) {
    throw const FormatException('AI 对话导出文件缺少 conversations');
  }
  final result = <AiConversation>[];
  for (final raw in rawConversations) {
    final conversation = AiConversation.fromJson(raw);
    if (conversation == null) {
      throw const FormatException('AI 对话数据无效');
    }
    if (conversation.messages.isEmpty) continue;
    result.add(conversation);
  }
  if (result.isEmpty) throw const FormatException('没有可导入的 AI 对话');
  return normalizeAiConversations(result);
}

List<AiConversation> mergeAiConversations(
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
        existing.host.isNotEmpty &&
        conversation.host.isNotEmpty &&
        existing.host != conversation.host) {
      continue;
    }
    if (existing == null ||
        conversation.updatedAt.isAfter(existing.updatedAt)) {
      byId[conversation.id] = conversation;
    }
  }
  return normalizeAiConversations(byId.values);
}
