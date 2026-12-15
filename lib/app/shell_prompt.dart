/// Extracts a directory from common shell prompt endings without sending
/// anything to the remote shell. Supports user@host:/path(#|$), ~ paths and
/// bracketed prompts such as [user@host ~]$.
String? parsePromptDirectory(String line) {
  final text = line.trimRight();
  if (text.isEmpty || text.contains('\n') || text.contains('\r')) return null;
  final bracket = RegExp(r'^\[[^\]]*\s([~/][^\]]*)\][#$]\s*$').firstMatch(text);
  if (bracket != null) return bracket.group(1)!.trim();
  final bracketHome = RegExp(r'^\[\s*(~(?:\/[^\]]*)?)\]\s*[#$]\s*$')
      .firstMatch(text);
  if (bracketHome != null) return bracketHome.group(1)!.trim();
  final userHost = RegExp(r'(?:^|\s)[^\s@]+@[^\s:]+:([^\n]+?)[#$]\s*$')
      .firstMatch(text);
  if (userHost != null) return userHost.group(1)!.trim();
  final homeOnly = RegExp(r'^\s*(~(?:\/[^\r\n]*)?)[#$]\s*$').firstMatch(text);
  if (homeOnly != null) return homeOnly.group(1)!.trim();
  return null;
}

String? resolvePromptDirectory(String raw, {String? home}) {
  final path = raw.trim();
  if (path.startsWith('/')) {
    return path.length > 1 ? path.replaceFirst(RegExp(r'/+$'), '') : '/';
  }
  if (path == '~' || path.startsWith('~/')) {
    if (home == null || home.isEmpty) return null;
    final base = home.replaceFirst(RegExp(r'/+$'), '');
    if (path == '~') return base.isEmpty ? '/' : base;
    return '$base${path.substring(1)}';
  }
  return null;
}
