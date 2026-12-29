import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Local-only conversation favorites. Kept out of vault JSON so older clients
/// can still round-trip history records.
class AiHistoryFavorites {
  final Future<File> Function() _file;
  final Set<String> ids = {};

  AiHistoryFavorites({Future<File> Function()? file})
    : _file =
          file ??
          (() async => File(
            '${(await getApplicationSupportDirectory()).path}/ai-history-favorites.json',
          ));

  Future<void> load() async {
    ids.clear();
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final value = jsonDecode(await file.readAsString());
      if (value is! List) return;
      for (final item in value) {
        if (item is String && item.isNotEmpty) ids.add(item);
      }
    } catch (_) {
      ids.clear();
    }
  }

  Future<void> toggle(String id) async {
    if (!ids.add(id)) ids.remove(id);
    final file = await _file();
    await file.writeAsString(jsonEncode(ids.toList()..sort()));
  }
}
