import 'office_preview.dart';
import 'plugins.dart';

const previewConfirmBytes = 5 * 1024 * 1024;
const maxImagePreviewBytes = 50 * 1024 * 1024;
const maxSvgPreviewBytes = 10 * 1024 * 1024;
const maxInlinePdfPreviewBytes = 100 * 1024 * 1024;
const maxMediaPreviewBytes = 512 * 1024 * 1024;

int imagePreviewLimit(String path) => path.toLowerCase().endsWith('.svg')
    ? maxSvgPreviewBytes
    : maxImagePreviewBytes;

int previewHardLimit(String path) {
  if (isOfficePreviewName(path)) return maxOfficePreviewBytes;
  if (path.toLowerCase().endsWith('.pdf')) return maxInlinePdfPreviewBytes;
  if (isImagePath(path) || isPlatformImagePath(path)) {
    return imagePreviewLimit(path);
  }
  if (isSystemPreviewPath(path)) return maxMediaPreviewBytes;
  return 256 * 1024;
}

bool previewNeedsConfirmation(int? bytes) =>
    bytes != null && bytes > previewConfirmBytes;

String previewLimitLabel(String path) {
  final limit = previewHardLimit(path);
  if (limit >= 1024 * 1024) return '${limit ~/ (1024 * 1024)} MB';
  return '${limit ~/ 1024} KB';
}
