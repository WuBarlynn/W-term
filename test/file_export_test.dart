import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/file_export.dart';

void main() {
  test('mobile platforms use the system share sheet', () {
    expect(fileSaveModeFor(TargetPlatform.android), FileSaveMode.shareSheet);
    expect(fileSaveModeFor(TargetPlatform.iOS), FileSaveMode.shareSheet);
  });

  test('desktop platforms keep the save dialog', () {
    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      expect(fileSaveModeFor(platform), FileSaveMode.saveDialog);
    }
  });
}
