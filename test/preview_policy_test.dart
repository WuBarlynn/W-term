import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/preview_policy.dart';

void main() {
  test('preview hard limits follow the file kind', () {
    expect(previewHardLimit('photo.png'), maxImagePreviewBytes);
    expect(previewHardLimit('diagram.svg'), maxSvgPreviewBytes);
    expect(imagePreviewLimit('photo.webp'), maxImagePreviewBytes);
    expect(previewHardLimit('report.docx'), 50 * 1024 * 1024);
    expect(previewHardLimit('report.pdf'), 100 * 1024 * 1024);
    expect(previewHardLimit('movie.mp4'), maxMediaPreviewBytes);
    expect(previewHardLimit('photo.avif'), maxImagePreviewBytes);
    expect(previewHardLimit('photo.heic'), maxImagePreviewBytes);
    expect(previewHardLimit('notes.txt'), 256 * 1024);
  });

  test('preview confirmation starts strictly above 5 MB', () {
    expect(previewNeedsConfirmation(null), isFalse);
    expect(previewNeedsConfirmation(previewConfirmBytes), isFalse);
    expect(previewNeedsConfirmation(previewConfirmBytes + 1), isTrue);
  });
}
