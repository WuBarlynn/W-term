import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/update_checker.dart';

void main() {
  test('version comparison handles v-prefix and build metadata', () {
    expect(isNewerVersion('v1.0.3', '1.0.2'), isTrue);
    expect(isNewerVersion('1.1.0', '1.0.9'), isTrue);
    expect(isNewerVersion('v1.0.2', '1.0.2'), isFalse);
    expect(isNewerVersion('1.0.1', '1.0.2'), isFalse);
    expect(isNewerVersion('v2.0.0+9', '1.99.99'), isTrue);
  });

  test('update asset selection follows the desktop platform', () {
    const info = UpdateInfo(
      version: 'v1.0.4',
      url: 'https://example.com',
      notes: '',
      assets: [
        UpdateAsset('a.dmg', 'https://example.com/a.dmg'),
        UpdateAsset('a.exe', 'https://example.com/a.exe'),
        UpdateAsset('a.ipa', 'https://example.com/a.ipa'),
        UpdateAsset('wterm-android-1.0.4-9.apk', 'https://example.com/a.apk'),
        UpdateAsset('notes.apk', 'https://example.com/notes.apk'),
      ],
    );
    expect(info.assetFor('macos')?.name, 'a.dmg');
    expect(info.assetFor('windows')?.name, 'a.exe');
    expect(info.assetFor('android')?.name, 'wterm-android-1.0.4-9.apk');
    expect(info.assetFor('ios'), isNull);
  });

  test('macOS update assets are selected by architecture, not order', () {
    const info = UpdateInfo(
      version: 'v1.1.0',
      url: 'https://example.com',
      notes: '',
      assets: [
        UpdateAsset('wterm-intel.dmg', 'https://example.com/intel.dmg'),
        UpdateAsset('wterm-arm64.dmg', 'https://example.com/arm64.dmg'),
        UpdateAsset('wterm-setup.exe', 'https://example.com/setup.exe'),
        UpdateAsset('wterm-portable.exe', 'https://example.com/portable.exe'),
      ],
    );
    expect(info.assetFor('macos', arch: 'arm64')?.name, 'wterm-arm64.dmg');
    expect(info.assetFor('macos', arch: 'x64')?.name, 'wterm-intel.dmg');
    expect(info.assetFor('macos'), isNull);
    expect(info.assetFor('windows')?.name, 'wterm-setup.exe');
    const missing = UpdateInfo(
      version: 'v1.1.0',
      url: 'https://example.com',
      notes: '',
      assets: [UpdateAsset('wterm-arm64.dmg', 'https://example.com/a.dmg')],
    );
    expect(missing.assetFor('macos', arch: 'x64'), isNull);
  });

  test('Linux update tarballs are selected by architecture', () {
    const info = UpdateInfo(
      version: 'v1.1.53',
      url: 'https://example.com',
      notes: '',
      assets: [
        UpdateAsset(
          'wterm-linux-1.1.53-186-x64.tar.gz',
          'https://example.com/x64.tar.gz',
        ),
        UpdateAsset(
          'wterm-linux-1.1.53-186-arm64.tar.gz',
          'https://example.com/arm64.tar.gz',
        ),
        UpdateAsset(
          'wterm-macos-1.1.53-186-arm64.dmg',
          'https://example.com/arm64.dmg',
        ),
      ],
    );
    expect(
      info.assetFor('linux', arch: 'x64')?.name,
      'wterm-linux-1.1.53-186-x64.tar.gz',
    );
    expect(
      info.assetFor('linux', arch: 'arm64')?.name,
      'wterm-linux-1.1.53-186-arm64.tar.gz',
    );
    expect(info.assetFor('linux', arch: 'riscv64'), isNull);
    const missing = UpdateInfo(
      version: 'v1.1.53',
      url: 'https://example.com',
      notes: '',
      assets: [
        UpdateAsset(
          'wterm-linux-1.1.53-186-x64.tar.gz',
          'https://example.com/x64.tar.gz',
        ),
      ],
    );
    expect(missing.assetFor('linux', arch: 'arm64'), isNull);
  });

  test('release JSON exposes downloadable desktop assets', () {
    final info = parseUpdateRelease({
      'tag_name': 'v9.9.9',
      'html_url': 'https://github.com/WuBarlynn/W-term/releases/tag/v9.9.9',
      'body': 'notes',
      'assets': [
        {
          'name': 'W-Term-9.9.9-macos.dmg',
          'browser_download_url': 'https://example.com/app.dmg',
        },
        {
          'name': 'W-Term-9.9.9-windows.exe',
          'browser_download_url': 'https://example.com/app.exe',
        },
        {
          'name': 'SHA256SUMS.txt',
          'browser_download_url': 'https://example.com/SHA256SUMS.txt',
        },
      ],
    });
    expect(info, isNotNull);
    expect(info!.version, 'v9.9.9');
    expect(info.assetFor('macos')?.name, 'W-Term-9.9.9-macos.dmg');
    expect(info.assetFor('windows')?.name, 'W-Term-9.9.9-windows.exe');
    expect(info.assetFor('ios'), isNull);
    expect(info.checksumAsset?.name, 'SHA256SUMS.txt');
    expect(parseUpdateRelease({'tag_name': 'v1.0.0'}), isNull);
  });

  test('checksum asset and SHA256SUMS parsing are strict', () {
    const info = UpdateInfo(
      version: 'v1.0.8',
      url: 'https://example.com',
      notes: '',
      assets: [
        UpdateAsset('a.dmg', 'https://example.com/a.dmg'),
        UpdateAsset('SHA256SUMS.txt', 'https://example.com/SHA256SUMS.txt'),
      ],
    );
    expect(info.checksumAsset?.name, 'SHA256SUMS.txt');
    const digest =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final content =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  other.zip\n'
        '$digest  a.dmg\n';
    expect(parseUpdateChecksum(content, 'a.dmg'), digest);
    expect(parseUpdateChecksum(content, 'missing.dmg'), isNull);
    expect(parseUpdateChecksum('not a checksum', 'a.dmg'), isNull);
    expect(parseUpdateChecksum('abc  a.dmg', 'a.dmg'), isNull);
  });

  test('Windows installer runs silently and restarts the app', () {
    expect(updateInstallerArguments, contains('/VERYSILENT'));
    expect(updateInstallerArguments, contains('/SUPPRESSMSGBOXES'));
    expect(updateInstallerArguments, contains('/CLOSEAPPLICATIONS'));
    expect(updateInstallerArguments, contains('/RESTARTAPPLICATIONS'));
  });

  test('build-time version constant matches pubspec', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    final version = lines
        .firstWhere((line) => line.startsWith('version:'))
        .split(':')[1]
        .trim();
    expect(version, '$appVersion+$appBuild');
  });
}
