import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'secure_store.dart';

class RecentHostEntry {
  final String hostId;
  final int lastUsedMs;
  const RecentHostEntry(this.hostId, this.lastUsedMs);
}

/// Device-local, non-synced recent successful host connections.
class RecentHosts {
  static const key = 'wterm.recent-hosts.v1';
  final FlutterSecureStorage storage;
  final int limit;
  RecentHosts({
    FlutterSecureStorage? storage,
    this.limit = 8,
  }) : storage =
           storage ??
           const WTermSecureStorage(
             mOptions: MacOsOptions(usesDataProtectionKeychain: false),
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.unlocked_this_device,
             ),
           );

  Future<List<RecentHostEntry>> read() async {
    try {
      final raw = await storage.read(key: key);
      if (raw == null) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['version'] != 1) return [];
      final rows = decoded['entries'];
      if (rows is! List) return [];
      final seen = <String>{};
      final entries = <RecentHostEntry>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final id = row['hostId'];
        final used = row['lastUsedMs'];
        if (id is! String || id.isEmpty || used is! int) continue;
        if (!seen.add(id)) continue;
        entries.add(RecentHostEntry(id, used));
      }
      entries.sort((a, b) => b.lastUsedMs.compareTo(a.lastUsedMs));
      return entries.take(limit).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<RecentHostEntry>> _write(List<RecentHostEntry> entries) async {
    final sorted = [...entries]
      ..sort((a, b) => b.lastUsedMs.compareTo(a.lastUsedMs));
    final trimmed = sorted.take(limit).toList();
    await storage.write(
      key: key,
      value: jsonEncode({
        'version': 1,
        'entries': [
          for (final entry in trimmed)
            {'hostId': entry.hostId, 'lastUsedMs': entry.lastUsedMs},
        ],
      }),
    );
    return trimmed;
  }

  Future<List<RecentHostEntry>> record(String hostId, {int? nowMs}) async {
    if (hostId.isEmpty) return read();
    final current = await read();
    current.removeWhere((entry) => entry.hostId == hostId);
    current.insert(
      0,
      RecentHostEntry(hostId, nowMs ?? DateTime.now().millisecondsSinceEpoch),
    );
    return _write(current);
  }

  Future<List<RecentHostEntry>> prune(Set<String> validHostIds) async {
    final current = await read();
    final kept = current
        .where((entry) => validHostIds.contains(entry.hostId))
        .toList();
    if (kept.length == current.length) return current;
    return _write(kept);
  }

  Future<void> clear() => storage.delete(key: key);
}
