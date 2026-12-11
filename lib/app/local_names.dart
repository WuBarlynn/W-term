/// Makes a remote-supplied name safe for a local cache file. Separators are
/// handled by callers; this removes control and cross-platform invalid chars,
/// trailing dots/spaces, and bounds the length while keeping a short extension.
String safeLocalFileName(
  String name, {
  int maxLength = 120,
  String fallback = 'file',
}) {
  final cleaned = name
      .replaceAll(RegExp(r'[\x00-\x1f\x7f<>:"|?*]'), '_')
      .trim()
      .replaceFirst(RegExp(r'[. ]+$'), '');
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return fallback;
  if (cleaned.length <= maxLength) return cleaned;
  final dot = cleaned.lastIndexOf('.');
  final extension = dot > 0 && cleaned.length - dot <= 16
      ? cleaned.substring(dot)
      : '';
  final stemLength = maxLength - extension.length;
  if (stemLength <= 0) return cleaned.substring(0, maxLength);
  return '${cleaned.substring(0, stemLength)}$extension';
}
