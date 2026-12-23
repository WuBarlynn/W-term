import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

const appVersion = '1.1.66';
const appBuild = '199';

class UpdateAsset {
  final String name, url;
  const UpdateAsset(this.name, this.url);
}

class UpdateInfo {
  final String version, url, notes;
  final List<UpdateAsset> assets;
  const UpdateInfo({
    required this.version,
    required this.url,
    required this.notes,
    this.assets = const [],
  });

  UpdateAsset? get checksumAsset {
    for (final asset in assets) {
      if (asset.name.toLowerCase() == 'sha256sums.txt') return asset;
    }
    return null;
  }

  UpdateAsset? assetFor(String platform, {String arch = ''}) {
    final lower = platform.toLowerCase();
    final matches = assets.where((asset) {
      final name = asset.name.toLowerCase();
      if (lower == 'windows') return name.endsWith('.exe');
      if (lower == 'macos') return name.endsWith('.dmg');
      if (lower == 'android') return name.endsWith('.apk');
      if (lower == 'linux') {
        return name.endsWith('.tar.gz') && name.contains('linux');
      }
      return false;
    }).toList();
    if (matches.isEmpty) return null;
    if (lower == 'android') {
      return matches.where((asset) {
            return asset.name.toLowerCase().contains('android');
          }).firstOrNull ??
          (matches.length == 1 ? matches.single : null);
    }
    if (lower == 'windows') {
      return matches.where((asset) {
            return asset.name.toLowerCase().contains('setup');
          }).firstOrNull ??
          (matches.length == 1 ? matches.single : null);
    }
    if (lower == 'linux') {
      final wantArm =
          arch.toLowerCase().contains('arm') ||
          arch.toLowerCase().contains('aarch64');
      final wantX64 =
          arch.toLowerCase().contains('x64') ||
          arch.toLowerCase().contains('x86_64') ||
          arch.toLowerCase().contains('amd64');
      final genericOnly =
          matches.length == 1 &&
          !RegExp(
            r'arm64|aarch64|x64|x86_64|amd64',
            caseSensitive: false,
          ).hasMatch(matches.single.name);
      if (wantArm) {
        return matches.where((asset) {
              final name = asset.name.toLowerCase();
              return name.contains('arm64') || name.contains('aarch64');
            }).firstOrNull ??
            (genericOnly ? matches.single : null);
      }
      if (wantX64) {
        return matches.where((asset) {
              final name = asset.name.toLowerCase();
              return name.contains('x64') ||
                  name.contains('x86_64') ||
                  name.contains('amd64');
            }).firstOrNull ??
            (genericOnly ? matches.single : null);
      }
      return matches.length == 1 ? matches.single : null;
    }
    if (lower == 'macos') {
      final wantArm =
          arch.toLowerCase().contains('arm') ||
          arch.toLowerCase().contains('aarch64');
      final wantIntel =
          arch.toLowerCase().contains('x64') ||
          arch.toLowerCase().contains('intel') ||
          arch.toLowerCase().contains('x86_64');
      final genericOnly =
          matches.length == 1 &&
          !RegExp(
            r'arm64|aarch64|intel|x64|x86_64',
            caseSensitive: false,
          ).hasMatch(matches.single.name);
      if (wantArm) {
        return matches.where((asset) {
              final name = asset.name.toLowerCase();
              return name.contains('arm64') || name.contains('aarch64');
            }).firstOrNull ??
            (genericOnly ? matches.single : null);
      }
      if (wantIntel) {
        return matches.where((asset) {
              final name = asset.name.toLowerCase();
              return name.contains('intel') ||
                  name.contains('x64') ||
                  name.contains('x86_64');
            }).firstOrNull ??
            (genericOnly ? matches.single : null);
      }
      return matches.length == 1 ? matches.single : null;
    }
    return null;
  }
}

bool isNewerVersion(String candidate, String current) {
  List<int> parts(String value) => value
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split(RegExp(r'[.+-]'))
      .take(3)
      .map((part) => int.tryParse(part) ?? 0)
      .toList();
  final a = parts(candidate), b = parts(current);
  for (var i = 0; i < 3; i++) {
    final left = i < a.length ? a[i] : 0;
    final right = i < b.length ? b[i] : 0;
    if (left != right) return left > right;
  }
  return false;
}

String get currentLinuxArchitecture {
  try {
    final abi = Abi.current();
    if (abi == Abi.linuxArm64) return 'arm64';
    if (abi == Abi.linuxX64) return 'x64';
  } catch (_) {
    // Fall through to an empty value; the caller will require manual choice.
  }
  return '';
}

String get currentMacArchitecture {
  try {
    final abi = Abi.current();
    if (abi == Abi.macosArm64) return 'arm64';
    if (abi == Abi.macosX64) return 'x64';
  } catch (_) {
    // Fall through to an empty value; the caller will require manual choice.
  }
  return '';
}

/// Update checks cover desktop installers and the directly distributed APK.
bool get supportsUpdateChecks =>
    Platform.isMacOS ||
    Platform.isWindows ||
    Platform.isLinux ||
    Platform.isAndroid;

/// Desktop installers can replace the running app without a store.
bool get supportsDesktopUpdates =>
    Platform.isMacOS || Platform.isWindows || Platform.isLinux;

/// Parses a GitHub `releases/latest` payload. Exposed for tests so asset
/// selection can be verified without network access.
UpdateInfo? parseUpdateRelease(Map<dynamic, dynamic> value) {
  final tag = '${value['tag_name'] ?? ''}';
  final url = '${value['html_url'] ?? ''}';
  if (tag.isEmpty || url.isEmpty || !isNewerVersion(tag, appVersion)) {
    return null;
  }
  final assets = <UpdateAsset>[];
  final rawAssets = value['assets'];
  if (rawAssets is List) {
    for (final raw in rawAssets) {
      if (raw is! Map) continue;
      final name = raw['name'];
      final download = raw['browser_download_url'];
      if (name is String && download is String) {
        assets.add(UpdateAsset(name, download));
      }
    }
  }
  return UpdateInfo(
    version: tag,
    url: url,
    notes: '${value['body'] ?? ''}',
    assets: assets,
  );
}

const _updateRepository = 'WuBarlynn/W-term';
const _updateUserAgent = 'W-Term/$appVersion';
DateTime _updateApiSuspendedUntil = DateTime.fromMillisecondsSinceEpoch(0);

@visibleForTesting
void resetUpdateCheckBackoff() {
  _updateApiSuspendedUntil = DateTime.fromMillisecondsSinceEpoch(0);
}

String _decodeHtmlEntities(String value) {
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
  };
  return value.replaceAllMapped(
    RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);'),
    (match) {
      final entity = match.group(1)!;
      if (entity.startsWith('#x') || entity.startsWith('#X')) {
        final code = int.tryParse(entity.substring(2), radix: 16);
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      if (entity.startsWith('#')) {
        final code = int.tryParse(entity.substring(1));
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      return named[entity] ?? match.group(0)!;
    },
  );
}

String _htmlToPlainText(String html) {
  var text = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(r'</(p|div|li|h[1-6]|tr)>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '· ')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  text = _decodeHtmlEntities(text);
  return text
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

class UpdateReleaseFeedEntry {
  final String version, url, notes;
  const UpdateReleaseFeedEntry({
    required this.version,
    required this.url,
    required this.notes,
  });
}

/// Parses the first entry of `releases.atom`, which GitHub serves without the
/// REST API rate limit.
UpdateReleaseFeedEntry? parseUpdateReleaseAtom(
  String xml, {
  required Uri webBase,
}) {
  final entry = RegExp(r'<entry>([\s\S]*?)</entry>').firstMatch(xml)?.group(1);
  if (entry == null) return null;
  final link = RegExp(r'<link[^>]*href="([^"]+)"[^>]*>')
      .firstMatch(entry)
      ?.group(1);
  if (link == null) return null;
  final href = _decodeHtmlEntities(link);
  final uri = Uri.tryParse(href);
  if (uri == null) return null;
  final parts = uri.pathSegments;
  final tagIndex = parts.indexOf('tag');
  if (tagIndex < 0 || tagIndex + 1 >= parts.length) return null;
  final version = parts[tagIndex + 1].trim();
  if (version.isEmpty) return null;
  final content = RegExp(r'<content[^>]*>([\s\S]*?)</content>')
      .firstMatch(entry)
      ?.group(1);
  final notes = content == null
      ? ''
      : _htmlToPlainText(_decodeHtmlEntities(content));
  return UpdateReleaseFeedEntry(
    version: version,
    url: webBase.resolve('$_updateRepository/releases/tag/$version').toString(),
    notes: notes,
  );
}

/// Extracts release asset links from GitHub's `expanded_assets` fragment.
List<UpdateAsset> parseReleaseAssetsHtml(
  String html, {
  required Uri webBase,
  required String version,
}) {
  final assets = <UpdateAsset>[];
  final seen = <String>{};
  final pattern = RegExp(
    r'''href=["']([^"']*/releases/download/[^"']+)["']''',
    caseSensitive: false,
  );
  for (final match in pattern.allMatches(html)) {
    final href = _decodeHtmlEntities(match.group(1)!);
    final resolved = webBase.resolve(href);
    final segments = resolved.pathSegments;
    final downloadIndex = segments.indexOf('download');
    if (downloadIndex < 0 ||
        downloadIndex + 2 >= segments.length ||
        segments[downloadIndex + 1] != version) {
      continue;
    }
    final name = segments.sublist(downloadIndex + 2).join('/');
    if (name.isEmpty || !seen.add(name)) continue;
    assets.add(UpdateAsset(name, resolved.toString()));
  }
  return assets;
}

Future<String> _readUpdateResponse(
  HttpClientResponse response, {
  required Duration idle,
}) => utf8.decoder.bind(response.timeout(idle)).join().timeout(idle);

Future<UpdateInfo?> _checkUpdateViaApi(HttpClient client, Uri apiBase) async {
  final request = await client
      .getUrl(apiBase.resolve('repos/$_updateRepository/releases/latest'))
      .timeout(const Duration(seconds: 10));
  request.headers.set('Accept', 'application/vnd.github+json');
  request.headers.set('X-GitHub-Api-Version', '2026-03-10');
  request.headers.set('User-Agent', _updateUserAgent);
  final response = await request.close().timeout(const Duration(seconds: 15));
  final status = response.statusCode;
  if (status != 200) {
    await response.drain<void>().catchError((Object _) {});
    if (status == 403 || status == 429) {
      _updateApiSuspendedUntil = DateTime.now().add(
        const Duration(minutes: 30),
      );
    }
    throw StateError('GitHub 更新接口返回 $status');
  }
  final body = await _readUpdateResponse(
    response,
    idle: const Duration(seconds: 15),
  );
  final value = jsonDecode(body);
  if (value is! Map) throw const FormatException('更新信息格式无效');
  return parseUpdateRelease(value);
}

Future<UpdateInfo?> _checkUpdateViaReleasePage(
  HttpClient client,
  Uri webBase,
) async {
  final feedRequest = await client
      .getUrl(webBase.resolve('$_updateRepository/releases.atom'))
      .timeout(const Duration(seconds: 10));
  feedRequest.headers.set('User-Agent', _updateUserAgent);
  feedRequest.headers.set('Accept', 'application/atom+xml, application/xml');
  final feedResponse = await feedRequest.close().timeout(
    const Duration(seconds: 15),
  );
  if (feedResponse.statusCode != 200) {
    await feedResponse.drain<void>().catchError((Object _) {});
    throw StateError('GitHub 发布源返回 ${feedResponse.statusCode}');
  }
  final feedBody = await _readUpdateResponse(
    feedResponse,
    idle: const Duration(seconds: 15),
  );
  final entry = parseUpdateReleaseAtom(feedBody, webBase: webBase);
  if (entry == null) throw const FormatException('GitHub 发布源格式无效');
  if (!isNewerVersion(entry.version, appVersion)) return null;
  var assets = const <UpdateAsset>[];
  try {
    final assetsRequest = await client
        .getUrl(
          webBase.resolve(
            '$_updateRepository/releases/expanded_assets/${entry.version}',
          ),
        )
        .timeout(const Duration(seconds: 10));
    assetsRequest.headers.set('User-Agent', _updateUserAgent);
    assetsRequest.headers.set('Accept', 'text/html');
    final assetsResponse = await assetsRequest.close().timeout(
      const Duration(seconds: 15),
    );
    if (assetsResponse.statusCode == 200) {
      final html = await _readUpdateResponse(
        assetsResponse,
        idle: const Duration(seconds: 15),
      );
      assets = parseReleaseAssetsHtml(
        html,
        webBase: webBase,
        version: entry.version,
      );
    } else {
      await assetsResponse.drain<void>().catchError((Object _) {});
    }
  } catch (_) {
    // Release exists; the dialog can still open the release page manually.
  }
  return UpdateInfo(
    version: entry.version,
    url: entry.url,
    notes: entry.notes,
    assets: assets,
  );
}

String _shortUpdateError(Object error) {
  final text = error.toString().replaceFirst('Bad state: ', '');
  return text.length > 160 ? '${text.substring(0, 160)}…' : text;
}

Future<UpdateInfo?> checkForUpdate({
  void Function(Object error)? onError,
  Uri? apiBase,
  Uri? webBase,
}) async {
  final api = apiBase ?? Uri.parse('https://api.github.com/');
  final web = webBase ?? Uri.parse('https://github.com/');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    Object? apiError;
    if (!DateTime.now().isBefore(_updateApiSuspendedUntil)) {
      try {
        return await _checkUpdateViaApi(client, api);
      } catch (error) {
        apiError = error;
      }
    }
    try {
      return await _checkUpdateViaReleasePage(client, web);
    } catch (fallbackError) {
      final error = apiError == null
          ? fallbackError
          : StateError(
              'GitHub 更新服务不可用（${_shortUpdateError(apiError)}；'
              '备用通道：${_shortUpdateError(fallbackError)}）',
            );
      onError?.call(error);
      return null;
    }
  } catch (error) {
    onError?.call(error);
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<File> downloadUpdateAsset(
  UpdateAsset asset, {
  Directory? directory,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    var uri = Uri.parse(asset.url);
    for (var redirect = 0; redirect < 5; redirect++) {
      final request = await client.getUrl(uri);
      request.headers.set('User-Agent', 'W-Term/$appVersion');
      final response = await request.close();
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null) throw StateError('更新下载重定向无效');
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        throw StateError('更新下载失败：HTTP ${response.statusCode}');
      }
      final name = asset.name.split(RegExp(r'[/\\]')).last;
      if (name.isEmpty) throw StateError('更新文件名无效');
      final target =
          directory ?? await Directory.systemTemp.createTemp('wterm-update-');
      await target.create(recursive: true);
      final file = File('${target.path}/$name');
      final sink = file.openWrite();
      await response.pipe(sink);
      await sink.close();
      return file;
    }
    throw StateError('更新下载重定向过多');
  } finally {
    client.close(force: true);
  }
}

/// Reads a SHA256SUMS line for [fileName]. Missing or malformed entries return
/// null so callers can refuse to launch an unverified installer.
String? parseUpdateChecksum(String content, String fileName) {
  final target = fileName.split(RegExp(r'[/\\]')).last;
  for (final line in const LineSplitter().convert(content)) {
    final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$')
        .firstMatch(line.trim());
    if (match == null) continue;
    final listed = match.group(2)!.split(RegExp(r'[/\\]')).last;
    if (listed == target) return match.group(1)!.toLowerCase();
  }
  return null;
}

/// Removes the macOS quarantine flag from an update package downloaded by the
/// app. Without this, apps copied from the mounted DMG inherit the flag and
/// Gatekeeper blocks self-signed builds when W Term is relaunched.
Future<bool> clearMacUpdateQuarantine(String path) async {
  if (!Platform.isMacOS || path.isEmpty) return false;
  try {
    final removed = await const MethodChannel('dev.wterm/window')
        .invokeMethod<bool>('removeQuarantine', path);
    if (removed == true) return true;
  } catch (_) {
    // Fall through to xattr for older builds or missing channel support.
  }
  try {
    final result = await Process.run('/usr/bin/xattr', [
      '-d',
      'com.apple.quarantine',
      path,
    ]);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

Future<bool> verifyUpdateDownload(File file, UpdateInfo info) async {
  final checksum = info.checksumAsset;
  if (checksum == null) return false;
  File? checksumFile;
  try {
    checksumFile = await downloadUpdateAsset(checksum);
    final expected = parseUpdateChecksum(
      await checksumFile.readAsString(),
      file.uri.pathSegments.last,
    );
    if (expected == null) return false;
    final actual = (await sha256.bind(file.openRead()).first).toString();
    return actual.toLowerCase() == expected;
  } catch (_) {
    return false;
  } finally {
    if (checksumFile != null) {
      final parent = checksumFile.parent;
      await checksumFile.delete().catchError((Object _) => checksumFile!);
      await parent.delete(recursive: true).catchError((Object _) => parent);
    }
  }
}

/// Silent per-user Inno Setup install. The app exits after starting the
/// installer, which replaces files and restarts the application.
const updateInstallerArguments = <String>[
  '/VERYSILENT',
  '/SUPPRESSMSGBOXES',
  '/CLOSEAPPLICATIONS',
  '/RESTARTAPPLICATIONS',
];
