import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Cache directories may not exist on a fresh install or after OS cleanup.
Future<Directory> createAppTemporaryDirectory(
  String prefix, {
  Directory? root,
}) async {
  final parent = root ?? await getTemporaryDirectory();
  await parent.create(recursive: true);
  return parent.createTemp(prefix);
}

/// Removes preview downloads left behind by an app crash or a system viewer.
Future<void> pruneStalePreviewFiles({
  Duration maxAge = const Duration(days: 1),
}) async {
  try {
    final parent = await getTemporaryDirectory();
    if (!await parent.exists()) return;
    final cutoff = DateTime.now().subtract(maxAge);
    await for (final entity in parent.list(followLinks: false)) {
      final name = entity.path.split(Platform.pathSeparator).last;
      final preview =
          name.startsWith('wterm-preview-') ||
          name.startsWith('wterm-image-') ||
          name.startsWith('wterm-office-') ||
          name.startsWith('wterm-pdf-');
      if (!preview) continue;
      try {
        final stat = await entity.stat();
        if (stat.modified.isBefore(cutoff)) {
          await entity.delete(recursive: true);
        }
      } catch (_) {
        // Another process may own or already remove the temporary entry.
      }
    }
  } catch (_) {
    // Temporary cleanup must never block startup.
  }
}
