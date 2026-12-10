import 'dart:io';

import 'package:archive/archive_io.dart';

class ShareArchiveEntry {
  final String localPath;
  final String name;
  final bool isDirectory;
  const ShareArchiveEntry({
    required this.localPath,
    required this.name,
    required this.isDirectory,
  });
}

class ShareArchiveCancelled implements Exception {
  const ShareArchiveCancelled();
}

/// Packages already downloaded items into one ZIP for the system share sheet.
/// Directory entries keep their top-level name and empty subdirectories.
Future<void> createShareArchive(
  String outputPath,
  List<ShareArchiveEntry> entries, {
  bool Function()? isCancelled,
}) async {
  await Directory(File(outputPath).parent.path).create(recursive: true);
  final encoder = ZipFileEncoder();
  encoder.create(outputPath);
  try {
    for (final entry in entries) {
      if (isCancelled?.call() ?? false) {
        throw const ShareArchiveCancelled();
      }
      if (entry.isDirectory) {
        await encoder.addDirectory(
          Directory(entry.localPath),
          followLinks: false,
          filter: (file, progress) => (isCancelled?.call() ?? false)
              ? ZipFileOperation.cancel
              : ZipFileOperation.include,
        );
        if (isCancelled?.call() ?? false) {
          throw const ShareArchiveCancelled();
        }
      } else {
        await encoder.addFile(File(entry.localPath), entry.name);
      }
    }
  } catch (_) {
    try {
      await encoder.close();
    } catch (_) {
      // The temporary archive is discarded by the caller.
    }
    try {
      await File(outputPath).delete();
    } catch (_) {
      // The caller also deletes the containing temporary directory.
    }
    rethrow;
  }
  await encoder.close();
  if (isCancelled?.call() ?? false) {
    try {
      await File(outputPath).delete();
    } catch (_) {
      // The caller also deletes the containing temporary directory.
    }
    throw const ShareArchiveCancelled();
  }
}
