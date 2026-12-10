import 'package:flutter/foundation.dart';

enum FileSaveMode { shareSheet, saveDialog }

FileSaveMode fileSaveModeFor(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS || TargetPlatform.android => FileSaveMode.shareSheet,
  _ => FileSaveMode.saveDialog,
};

/// Android has no file_selector save dialog; both mobile platforms hand files
/// to the system share/save sheet instead.
bool get usesFileShareSheet =>
    fileSaveModeFor(defaultTargetPlatform) == FileSaveMode.shareSheet;
