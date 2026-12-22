import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import 'host_store.dart';

/// A deep link received before the workspace is ready; the workspace consumes
/// and clears it when mounted.
final pendingDeepLink = ValueNotifier<Uri?>(null);

/// One-time SSH connection request received from an external terminal link.
/// Credentials are kept in memory only and never persisted automatically.
class ExternalSshRequest {
  final String host, username, name, source;
  final int port;
  String password, token;
  ExternalSshRequest({
    required this.host,
    required this.port,
    required this.username,
    required this.name,
    required this.source,
    this.password = '',
    this.token = '',
  });

  String get secret => password.isNotEmpty ? password : token;
  bool get hasSecret => secret.isNotEmpty;

  void clearSecrets() {
    password = '';
    token = '';
  }
}

bool _validSshText(String value, int maxLength) =>
    value.length <= maxLength && !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);

String _decodeUriPart(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

ExternalSshRequest? _parseSshUri(Uri uri, {required String source}) {
  if (uri.scheme.toLowerCase() != 'ssh') return null;
  final query = uri.queryParameters;
  final host = uri.host.trim().isNotEmpty
      ? uri.host.trim()
      : (query['host'] ?? '').trim();
  if (host.isEmpty ||
      host.length > 255 ||
      RegExp(r'[\s\x00-\x1f\x7f%]').hasMatch(host)) {
    return null;
  }
  final port = uri.hasPort ? uri.port : int.tryParse(query['port'] ?? '') ?? 22;
  if (port < 1 || port > 65535) return null;
  var username = '';
  var password = '';
  if (uri.userInfo.isNotEmpty) {
    final raw = uri.userInfo;
    final colon = raw.indexOf(':');
    username = _decodeUriPart(colon < 0 ? raw : raw.substring(0, colon));
    if (colon >= 0) password = _decodeUriPart(raw.substring(colon + 1));
  }
  if (username.isEmpty) {
    username = query['username'] ?? query['user'] ?? query['login'] ?? '';
  }
  if (password.isEmpty) {
    password = query['password'] ?? query['pass'] ?? query['pwd'] ?? '';
  }
  final token = query['token'] ?? query['otp'] ?? query['code'] ?? '';
  if (!_validSshText(username, 128) ||
      !_validSshText(password, 4096) ||
      !_validSshText(token, 4096)) {
    return null;
  }
  final rawName = query['name'] ?? query['title'] ?? '';
  final name = _validSshText(rawName, 128) && rawName.trim().isNotEmpty
      ? rawName.trim()
      : host;
  return ExternalSshRequest(
    host: host,
    port: port,
    username: username.trim(),
    name: name,
    source: source,
    password: password,
    token: token,
  );
}

List<String>? _splitSshCommand(String input) {
  final tokens = <String>[];
  final current = StringBuffer();
  var quote = '';
  var escape = false;
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    if (escape) {
      current.write(char);
      escape = false;
      continue;
    }
    if (char == '\\' && quote != "'") {
      escape = true;
      continue;
    }
    if (quote.isNotEmpty) {
      if (char == quote) {
        quote = '';
      } else {
        current.write(char);
      }
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      continue;
    }
    if (RegExp(r'\s').hasMatch(char)) {
      if (current.isNotEmpty) {
        tokens.add(current.toString());
        current.clear();
      }
      continue;
    }
    current.write(char);
  }
  if (escape || quote.isNotEmpty) return null;
  if (current.isNotEmpty) tokens.add(current.toString());
  return tokens;
}

ExternalSshRequest? _parseSshCommand(String command, {required String source}) {
  final trimmed = command.trim();
  if (trimmed.isEmpty ||
      trimmed.length > 2048 ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(trimmed)) {
    return null;
  }
  if (trimmed.contains(RegExp(r'[;|&`$<>(){}]'))) return null;
  final tokens = _splitSshCommand(trimmed);
  if (tokens == null || tokens.isEmpty) return null;
  final executable = tokens.first.split(RegExp(r'[/\\]')).last;
  if (executable != 'ssh') return null;
  var port = 22;
  var username = '';
  String? target;
  for (var index = 1; index < tokens.length; index++) {
    final token = tokens[index];
    if (token == '-p') {
      if (++index >= tokens.length) return null;
      final parsed = int.tryParse(tokens[index]);
      if (parsed == null || parsed < 1 || parsed > 65535) return null;
      port = parsed;
    } else if (token == '-l') {
      if (++index >= tokens.length) return null;
      username = tokens[index];
    } else if (token == '-4' ||
        token == '-6' ||
        token == '-v' ||
        token == '-q') {
      continue;
    } else if (token.startsWith('-')) {
      return null;
    } else if (target == null) {
      target = token;
    } else {
      return null;
    }
  }
  if (target == null) return null;
  if (target.toLowerCase().startsWith('ssh://')) {
    final inner = Uri.tryParse(target);
    return inner == null ? null : _parseSshUri(inner, source: source);
  }
  final at = target.lastIndexOf('@');
  var hostPart = target;
  if (at > 0) {
    final user = target.substring(0, at);
    hostPart = target.substring(at + 1);
    if (username.isEmpty) username = user;
  }
  var host = hostPart;
  if (hostPart.startsWith('[')) {
    final close = hostPart.indexOf(']');
    if (close < 0) return null;
    host = hostPart.substring(1, close);
    final rest = hostPart.substring(close + 1);
    if (rest.isNotEmpty) {
      if (!rest.startsWith(':')) return null;
      final parsed = int.tryParse(rest.substring(1));
      if (parsed == null || parsed < 1 || parsed > 65535) return null;
      port = parsed;
    }
  } else if (hostPart.contains(':')) {
    final colon = hostPart.lastIndexOf(':');
    final parsed = int.tryParse(hostPart.substring(colon + 1));
    if (parsed == null || parsed < 1 || parsed > 65535) return null;
    port = parsed;
    host = hostPart.substring(0, colon);
  }
  if (host.isEmpty ||
      host.length > 255 ||
      port < 1 ||
      port > 65535 ||
      RegExp(r'[\s\x00-\x1f\x7f%]').hasMatch(host) ||
      !_validSshText(username, 128)) {
    return null;
  }
  return ExternalSshRequest(
    host: host,
    port: port,
    username: username.trim(),
    name: host,
    source: source,
  );
}

ExternalSshRequest? _parseExternalUri(Uri uri, String raw, String source) {
  final queryUrl = uri.queryParameters['url'] ?? uri.queryParameters['target'];
  if (queryUrl != null && queryUrl.toLowerCase().startsWith('ssh://')) {
    final inner = Uri.tryParse(queryUrl);
    if (inner != null) return _parseSshUri(inner, source: source);
  }
  final command = uri.queryParameters['c'] ?? uri.queryParameters['command'];
  if (command != null && command.trim().isNotEmpty) {
    final parsed = _parseSshCommand(command, source: source);
    if (parsed != null) return parsed;
  }
  // Uri normalizes `xshell://ssh://user@host:22` into
  // `xshell://ssh//user@host:22` (host `ssh`, path `//user@host:22`).
  if (uri.host.toLowerCase() == 'ssh') {
    final rest = uri.path.replaceFirst(RegExp(r'^/+'), '');
    if (rest.isNotEmpty) {
      final nested = 'ssh://$rest${uri.hasQuery ? '?${uri.query}' : ''}';
      final inner = Uri.tryParse(nested);
      if (inner != null) {
        final parsed = _parseSshUri(inner, source: source);
        if (parsed != null) return parsed;
      }
    }
  }
  final lower = raw.toLowerCase();
  final marker = lower.indexOf('ssh://');
  if (marker >= 0) {
    final inner = Uri.tryParse(raw.substring(marker));
    if (inner != null) {
      final parsed = _parseSshUri(inner, source: source);
      if (parsed != null) return parsed;
    }
  }
  if (source == 'xshell') {
    final decoded = _decodeUriPart(
      raw.substring(raw.indexOf(':') + 1).replaceFirst(RegExp(r'^/+'), ''),
    );
    if (decoded.toLowerCase().startsWith('ssh://')) {
      final inner = Uri.tryParse(decoded);
      if (inner != null) return _parseSshUri(inner, source: source);
    }
    final host = uri.queryParameters['host'];
    if (host != null && host.trim().isNotEmpty) {
      final httpLike = Uri(
        scheme: 'ssh',
        userInfo:
            uri.queryParameters['username'] ?? uri.queryParameters['user'],
        host: host.trim(),
        port: int.tryParse(uri.queryParameters['port'] ?? '') ?? 22,
        queryParameters: uri.queryParameters,
      );
      return _parseSshUri(httpLike, source: source);
    }
  }
  return null;
}

bool _hasExplicitZeroSshPort(String raw) {
  final marker = raw.toLowerCase().indexOf('ssh://');
  if (marker < 0) return false;
  var authority = raw.substring(marker + 6);
  final end = authority.indexOf(RegExp(r'[/?#]'));
  if (end >= 0) authority = authority.substring(0, end);
  final at = authority.lastIndexOf('@');
  if (at >= 0) authority = authority.substring(at + 1);
  final match = RegExp(r':(\d+)$').firstMatch(authority);
  return match != null && int.tryParse(match.group(1)!) == 0;
}

/// Parses a raw external SSH link before Dart's `Uri` can normalize away an
/// explicit zero port. Prefer this for launch arguments and raw URL strings.
ExternalSshRequest? parseExternalSshLink(String value) {
  final raw = value.trim();
  if (!_validSshText(raw, 8192) || _hasExplicitZeroSshPort(raw)) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null) return null;
  return parseExternalSshUri(uri);
}

/// Parses standard `ssh://`, Xshell (`xshell://` or `xshell -url ssh://...`)
/// and iTerm2 (`iterm2:/command?c=ssh ...` / `iterm2://ssh://...`) links.
ExternalSshRequest? parseExternalSshUri(Uri uri) {
  try {
    final scheme = uri.scheme.toLowerCase();
    final raw = uri.toString();
    if (scheme == 'ssh') return _parseSshUri(uri, source: 'ssh');
    if (scheme == 'xshell') {
      return _parseExternalUri(uri, raw, 'xshell');
    }
    if (scheme == 'iterm2') {
      return _parseExternalUri(uri, raw, 'iterm2');
    }
  } catch (_) {
    // Malformed links must be ignored instead of interrupting link handling.
  }
  return null;
}

/// Parses `wterm://connect?host=...&port=22&username=...&name=...`.
/// Credentials are deliberately not accepted in URLs.
HostProfile? hostProfileFromDeepLink(Uri uri) {
  if (uri.scheme.toLowerCase() != 'wterm') return null;
  if (uri.host.toLowerCase() != 'connect' && uri.path != '/connect') {
    return null;
  }
  final host = uri.queryParameters['host']?.trim() ?? '';
  if (host.isEmpty ||
      host.length > 255 ||
      RegExp(r'[\s\x00-\x1f\x7f%]').hasMatch(host)) {
    return null;
  }
  final portValue = int.tryParse(uri.queryParameters['port'] ?? '22');
  if (portValue == null || portValue < 1 || portValue > 65535) return null;
  final username = (uri.queryParameters['username'] ?? '').trim();
  if (username.length > 128 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(username)) {
    return null;
  }
  final name = (uri.queryParameters['name'] ?? '').trim();
  return HostProfile(
    id: HostProfile.newId(),
    name: name.isEmpty ? host : name.substring(0, name.length.clamp(0, 128)),
    host: host,
    port: portValue,
    username: username,
  );
}

/// Linux launches the app with the URL as a command-line argument when a
/// desktop entry is registered with `MimeType=x-scheme-handler/wterm;`.
Uri? deepLinkFromArguments(List<String> args) {
  for (final arg in args) {
    final lower = arg.toLowerCase();
    if (!(lower.startsWith('wterm://') ||
        lower.startsWith('ssh://') ||
        lower.startsWith('xshell:') ||
        lower.startsWith('iterm2:'))) {
      continue;
    }
    final uri = Uri.tryParse(arg);
    if (uri == null) continue;
    if (hostProfileFromDeepLink(uri) != null ||
        parseExternalSshLink(arg) != null) {
      return uri;
    }
  }
  return null;
}

class DeepLinkService {
  Future<void> start() async {
    if (!(kIsWeb ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.windows)) {
      return;
    }
    final links = AppLinks();
    try {
      _handle(await links.getInitialLink());
      links.uriLinkStream.listen(
        _handle,
        onError: (Object _) {
          // A malformed link must never interrupt the UI.
        },
      );
    } catch (_) {
      // Deep links are optional on platforms without URL registration.
    }
  }

  void _handle(Uri? uri) {
    if (uri != null &&
        (hostProfileFromDeepLink(uri) != null ||
            parseExternalSshUri(uri) != null)) {
      pendingDeepLink.value = uri;
    }
  }
}

final deepLinkService = DeepLinkService();
