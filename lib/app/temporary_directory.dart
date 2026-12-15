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

/// Keeps a shared export alive long enough for the receiving app to read it,
/// then removes it. Startup pruning handles files left by an app exit.
void scheduleSharedFileCleanup(
  FileSystemEntity entity, {
  Duration delay = const Duration(minutes: 15),
}) {
  Future<void>.delayed(delay, () async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } catch (_) {
      // Cache cleanup is best-effort.
    }
  });
}

/// Removes preview downloads and shared exports left behind by an app crash,
/// system viewer, or deferred cleanup.
Future<void> pruneStalePreviewFiles({
  Duration maxAge = const Duration(days: 1),
  Directory? root,
}) async {
  try {
    final parent = root ?? await getTemporaryDirectory();
    if (!await parent.exists()) return;
    final cutoff = DateTime.now().subtract(maxAge);
    await for (final entity in parent.list(followLinks: false)) {
      final name = entity.path.split(Platform.pathSeparator).last;
      final preview =
          name.startsWith('wterm-preview-') ||
          name.startsWith('wterm-image-') ||
          name.startsWith('wterm-office-') ||
          name.startsWith('wterm-pdf-') ||
          name.startsWith('wterm-batch-') ||
          name.startsWith('wterm-download-') ||
          name.startsWith('wterm-upload-') ||
          name.startsWith('wterm-zmodem-') ||
          name.startsWith('wterm-share-') ||
          name.startsWith('wterm-terminal-') ||
          name.startsWith('vault-backup-') ||
          name.startsWith('private-key-export-');
      if (!preview) continue;
      try {
        var newest = (await entity.stat()).modified;
        if (entity is Directory) {
          await for (final child in entity.list(
            recursive: true,
            followLinks: false,
          )) {
            try {
              final modified = (await child.stat()).modified;
              if (modified.isAfter(newest)) newest = modified;
            } catch (_) {
              // A concurrent cleanup may remove a child while scanning.
            }
          }
        }
        if (newest.isBefore(cutoff)) {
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
