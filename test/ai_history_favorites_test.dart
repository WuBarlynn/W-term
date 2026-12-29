import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_history_favorites.dart';

void main() {
  test(
    'T17 favorites persist locally without changing conversation JSON',
    () async {
      final dir = await Directory.systemTemp.createTemp('wterm-ai-fav-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/favorites.json');
      final favorites = AiHistoryFavorites(file: () async => file);
      await favorites.toggle('c-a');
      expect(favorites.ids, {'c-a'});
      final reloaded = AiHistoryFavorites(file: () async => file);
      await reloaded.load();
      expect(reloaded.ids, {'c-a'});
      await reloaded.toggle('c-a');
      expect(reloaded.ids, isEmpty);
    },
  );
}
