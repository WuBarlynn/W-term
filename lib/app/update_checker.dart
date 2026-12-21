import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';

const appVersion = '1.1.58';
const appBuild = '191';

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

Future<UpdateInfo?> checkForUpdate({
  void Function(Object error)? onError,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(
      Uri.parse(
        'https://api.github.com/repos/WuBarlynn/W-term/releases/latest',
      ),
    );
    request.headers.set('Accept', 'application/vnd.github+json');
    request.headers.set('User-Agent', 'W-Term/$appVersion');
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw StateError('GitHub 更新服务返回 ${response.statusCode}');
    }
    final value = jsonDecode(await utf8.decoder.bind(response).join());
    if (value is! Map) throw const FormatException('更新信息格式无效');
    return parseUpdateRelease(value);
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
