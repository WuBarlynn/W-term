import 'dart:convert';
import 'dart:io';

import 'ai_assistant.dart';
import 'folder_icons.dart';
import 'keyword_highlights.dart';
import 'pinned_commands.dart';
import 'plugins.dart';
import 'shortcuts.dart';
import 'terminal_appearance.dart';

/// Runs one native sync action while keeping device settings coherent.
/// Even when publishing fails after a local merge, the committed native
/// settings are applied before a retry can capture the old UI snapshot.
Future<T> runWithSyncedSettings<T>({
  required Future<void> Function() capture,
  required Future<T> Function() action,
  required Future<void> Function() apply,
}) async {
  await capture();
  try {
    final result = await action();
    await apply();
    return result;
  } catch (_) {
    try {
      await apply();
    } catch (_) {
      // Keep the original sync failure visible.
    }
    rethrow;
  }
}

/// Aggregates device preferences that travel through the encrypted GitHub
/// sync snapshot. Device-local security and session state stay out.
class SyncedAiCodec {
  static Map<String, Object?> encode(AiProfileSet set) => {
    'activeId': set.activeId,
    'profiles': set.profiles.map((profile) => profile.toJson()).toList(),
  };

  static AiProfileSet? decode(Object? raw) {
    if (raw is! Map || raw['profiles'] is! List) return null;
    final profiles = (raw['profiles'] as List)
        .whereType<Map>()
        .map((row) => AiProfile.fromJson(Map<String, dynamic>.from(row)))
        .whereType<AiProfile>()
        .toList();
    if (profiles.isEmpty) return null;
    final requested = raw['activeId'];
    final active = requested is String &&
            profiles.any((profile) => profile.id == requested)
        ? requested
        : profiles.first.id;
    return AiProfileSet(profiles: profiles, activeId: active);
  }
}

class SyncedSettings {
  static const documentVersion = 2;

  static String platformKeyFor(String operatingSystem) {
    final value = operatingSystem.toLowerCase();
    return switch (value) {
      'macos' || 'darwin' => 'macos',
      'windows' => 'windows',
      'linux' => 'linux',
      'ios' => 'ios',
      'android' => 'android',
      _ => value.replaceAll(RegExp(r'[^a-z0-9_-]'), ''),
    };
  }

  static String get currentPlatformKey =>
      platformKeyFor(Platform.operatingSystem);

  /// Extracts only this platform's profile from the local vault document.
  /// Legacy single-app settings are used as a fallback for older vaults.
  static String? settingsForPlatform(String? raw, String platform) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return null;
      if (value['version'] == documentVersion) {
        final profiles = value['profiles'];
        if (profiles is! Map) return null;
        final profile = profiles[platform] ?? profiles['app'];
        return profile is Map ? jsonEncode(profile) : null;
      }
      if (value['version'] == 1) return jsonEncode(value);
    } catch (_) {
      // Corrupt settings are ignored; the next sync can repair them.
    }
    return null;
  }

  /// Updates one platform profile while preserving every other platform and
  /// the legacy shared profile record so old clients never lose their data.
  static String upsertPlatformSettings({
    required String? document,
    required String platform,
    required String settingsJson,
  }) {
    final profiles = <String, dynamic>{};
    if (document != null && document.trim().isNotEmpty) {
      try {
        final value = jsonDecode(document);
        if (value is Map) {
          if (value['version'] == documentVersion &&
              value['profiles'] is Map) {
            profiles.addAll(Map<String, dynamic>.from(value['profiles'] as Map));
          } else if (value['version'] == 1) {
            profiles['app'] = Map<String, dynamic>.from(value);
          }
        }
      } catch (_) {
        // Replace corrupt storage with a clean document.
      }
    }
    profiles[platform] = jsonDecode(settingsJson);
    return jsonEncode({
      'version': documentVersion,
      'profiles': profiles,
    });
  }

  static Future<String> export() async {
    Map<String, Object?>? ai;
    try {
      ai = SyncedAiCodec.encode(await const AiStore().loadProfiles());
    } catch (_) {
      // A denied keychain read must not block syncing the remaining settings.
    }
    return jsonEncode({
      'version': 1,
      'appearance': await terminalAppearance.exportSynced(),
      'plugins': await pluginSettings.exportSynced(),
      'pinned': await pinnedCommands.exportSynced(),
      'highlights': await keywordHighlights.exportSynced(),
      'shortcuts': shortcutSettings.toJson(),
      'folderIcons': folderIcons.toJson(),
      'ai': ?ai,
    });
  }

  static Future<void> import(String json) async {
    final value = jsonDecode(json);
    if (value is! Map || value['version'] != 1) return;
    await terminalAppearance.applySynced(value['appearance']);
    await pluginSettings.applySynced(value['plugins']);
    await pinnedCommands.applySynced(value['pinned']);
    await keywordHighlights.applySynced(value['highlights']);
    await shortcutSettings.applySynced(value['shortcuts']);
    await folderIcons.applySynced(value['folderIcons']);
    final ai = SyncedAiCodec.decode(value['ai']);
    if (ai != null) await const AiStore().saveProfiles(ai);
  }
}
