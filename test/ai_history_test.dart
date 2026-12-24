import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/synced_settings.dart';

AiConversation _conversation(
  String id, {
  String? title,
  required DateTime at,
  String content = 'hello',
}) => AiConversation(
  id: id,
  title: title ?? 'Chat $id',
  createdAt: at,
  updatedAt: at,
  messages: [
    const AiConversationMessage(role: 'user', content: 'Question'),
    AiConversationMessage(role: 'assistant', content: content),
  ],
);

void main() {
  test('conversations encode/decode and normalize caps', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final conversations = [
      for (var i = 0; i < 100; i++)
        _conversation('c-$i', at: now.add(Duration(minutes: i))),
    ];
    final normalized = normalizeAiConversations(conversations);
    expect(normalized.length, lessThanOrEqualTo(aiHistoryMaxConversations));
    expect(normalized.first.id, 'c-99');
    final encoded = encodeAiConversations(normalized);
    final decoded = decodeAiConversations(encoded);
    expect(decoded.length, normalized.length);
    expect(decoded.first.id, 'c-99');
    expect(decodeAiConversations('not json'), isEmpty);

    final huge = _conversation(
      'c-huge',
      at: now,
      content: 'a' * (aiHistoryMaxBytes + 100),
    );
    final trimmedHuge = normalizeAiConversations([huge]);
    expect(trimmedHuge, hasLength(1));
    expect(
      utf8.encode(trimmedHuge.single.messages.last.content).length,
      lessThanOrEqualTo(1024 * 1024),
    );
  });

  test('host binding survives normalization, encode and sync shards', () {
    final at = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final bound = AiConversation(
      id: 'c-bound',
      title: 'Aliyun 排查',
      createdAt: at,
      updatedAt: at,
      messages: const [
        AiConversationMessage(role: 'user', content: '检查磁盘'),
      ],
      host: 'id:host-aliyun',
      hostName: 'root@aliyun',
    );
    final normalized = normalizeAiConversations([bound]).single;
    expect([normalized.host, normalized.hostName], [
      'id:host-aliyun',
      'root@aliyun',
    ]);
    final decoded = decodeAiConversations(
      encodeAiConversations([normalized]),
    ).single;
    expect([decoded.host, decoded.hostName], [
      'id:host-aliyun',
      'root@aliyun',
    ]);
    final raw = jsonDecode(
      jsonEncode(SyncedAiHistoryCodec.encodeProfiles([bound])),
    ) as Map<String, dynamic>;
    final synced = SyncedAiHistoryCodec.decodeProfiles(raw).single;
    expect([synced.host, synced.hostName], [
      'id:host-aliyun',
      'root@aliyun',
    ]);
    // Legacy entries without binding stay empty until a host adopts them.
    final legacy = decodeAiConversations(
      encodeAiConversations([
        AiConversation(
          id: 'c-legacy',
          title: '旧对话',
          createdAt: at,
          updatedAt: at,
          messages: const [
            AiConversationMessage(role: 'user', content: '旧问题'),
          ],
        ),
      ]),
    ).single;
    expect(legacy.host, isEmpty);
  });

  test('history shards use compatible profiles and round-trip', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final source = [
      _conversation('c-a', at: now),
      _conversation('c-b', at: now.add(const Duration(minutes: 1))),
      _conversation('c-c', at: now.add(const Duration(minutes: 2))),
    ];
    final profiles = SyncedAiHistoryCodec.encodeProfiles(source);
    expect(profiles.length, SyncedAiHistoryCodec.shardCount);
    for (final entry in profiles.entries) {
      expect(entry.key, startsWith(SyncedAiHistoryCodec.profilePrefix));
      final profile = entry.value;
      expect(profile['version'], 1);
      for (final field in ['appearance', 'plugins', 'pinned', 'highlights']) {
        expect(profile[field], isA<Map>());
      }
      expect(profile['aiHistory'], isA<Map>());
      expect(profile.length, lessThanOrEqualTo(8));
    }
    final map = {
      for (final entry in profiles.entries)
        entry.key: Map<String, dynamic>.from(
          jsonDecode(jsonEncode(entry.value)) as Map,
        ),
    };
    expect(
      SyncedAiHistoryCodec.shardFor('c-a'),
      SyncedAiHistoryCodec.shardFor('c-a'),
    );
    final decoded = SyncedAiHistoryCodec.decodeProfiles(map);
    expect(decoded.map((item) => item.id).toSet(), {'c-a', 'c-b', 'c-c'});
    expect(SyncedAiHistoryCodec.hasProfiles(map), isTrue);
    expect(
      SyncedAiHistoryCodec.decodeProfiles({'macos': <String, dynamic>{}}),
      isEmpty,
    );
  });

  test('export/import and merge keep newer conversations', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final local = _conversation('c-1', at: now, content: 'old');
    final imported = _conversation(
      'c-1',
      at: now.add(const Duration(minutes: 5)),
      content: 'new',
    );
    final other = _conversation('c-2', at: now);
    final merged = mergeAiConversations([local], [imported, other]);
    expect(merged, hasLength(2));
    expect(
      merged.firstWhere((item) => item.id == 'c-1').messages.last.content,
      'new',
    );
    final exported = encodeAiHistoryExport(merged);
    final decoded = decodeAiHistoryExport(exported);
    expect(decoded, hasLength(2));
    expect(() => decodeAiHistoryExport('{}'), throwsFormatException);
    expect(
      () => decodeAiHistoryExport('{"version":1,"conversations":[]}'),
      throwsFormatException,
    );
  });

  test(
    'shared AI config profile round-trips outside platform settings',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const settings = AiSettings(
        baseUrl: 'https://api.example.test/v1',
        model: 'shared-model',
        apiKey: 'sk-shared',
        permission: AiPermission.readOnly,
      );
      await const AiStore().saveProfiles(
        const AiProfileSet(
          profiles: [AiProfile(id: 'work', name: 'Work', settings: settings)],
          activeId: 'work',
        ),
      );
      final profile = await SyncedSettings.exportSharedAiProfile();
      expect(profile, isNotNull);
      expect(profile!['version'], 1);
      expect(profile['appearance'], isA<Map>());
      expect(profile['ai'], isA<Map>());
      expect(profile.length, lessThanOrEqualTo(8));
      final encoded = jsonDecode(jsonEncode(profile));
      final decoded = SyncedSettings.decodeSharedAiProfile(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.active?.settings.model, 'shared-model');
      expect(decoded.active?.settings.apiKey, 'sk-shared');

      await const AiStore().saveProfiles(
        const AiProfileSet(
          profiles: [
            AiProfile(id: 'default', name: 'Default', settings: AiSettings()),
          ],
          activeId: 'default',
        ),
      );
      await SyncedSettings.importSharedAiProfile(decoded);
      final restored = await const AiStore().loadProfiles();
      expect(restored.active?.settings.model, 'shared-model');
    },
  );

  test('upsertProfiles keeps platform and shared profiles together', () {
    const platform = '{"version":1,"appearance":{"palette":"nord"}}';
    final document = SyncedSettings.upsertProfiles(
      document: null,
      profiles: {
        'macos': platform,
        'ai': jsonEncode({
          'version': 1,
          'ai': {'profiles': []},
        }),
        'ai-history-0': jsonEncode({
          'version': 1,
          'aiHistory': {'version': 1, 'conversations': []},
        }),
      },
    );
    final updated = SyncedSettings.upsertProfiles(
      document: document,
      profiles: {'windows': platform},
    );
    final profiles = SyncedSettings.profilesOf(updated);
    expect(
      profiles.keys,
      containsAll(['macos', 'windows', 'ai', 'ai-history-0']),
    );
    expect(SyncedSettings.settingsForPlatform(updated, 'macos'), platform);
    expect(SyncedSettings.settingsForPlatform(updated, 'windows'), platform);
  });
}
