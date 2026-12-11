import 'package:flutter/services.dart';
import 'package:desktop_drop/desktop_drop.dart';

/// iOS needs a security scope and Android copies the tree out of SAF, so both
/// go through the native folder picker instead of a filesystem path.
bool nativeFolderAccessRequired(TargetPlatform platform) =>
    platform == TargetPlatform.iOS || platform == TargetPlatform.android;

/// Platforms that can pick a folder from the upload menu. Windows/Linux use
/// the file_selector path picker directly.
bool folderPickerSupported(TargetPlatform platform) =>
    platform == TargetPlatform.macOS ||
    platform == TargetPlatform.windows ||
    platform == TargetPlatform.linux ||
    nativeFolderAccessRequired(platform);

/// A session-only folder scope, retained while a transfer is still running.
class FolderAccess {
  static const channel = MethodChannel('dev.wterm/folders');
  final String path;
  final String token;
  final Future<void> Function()? _onRelease;
  int _references = 1;
  FolderAccess._(this.path, this.token, [this._onRelease]);

  static Future<FolderAccess?> pick() async {
    final result = await channel.invokeMapMethod<String, dynamic>('pick');
    if (result == null) return null;
    return FolderAccess._(result['path'] as String, result['token'] as String);
  }

  /// Stops an Android SAF import at the next file or chunk boundary.
  static Future<void> cancelPick() => channel.invokeMethod<void>('cancel');

  static Future<FolderAccess> fromDrop(DropItemDirectory item) async {
    final bytes = item.extraAppleBookmark;
    if (bytes == null || bytes.isEmpty) {
      // Promised items already in the container need no security scope.
      return FolderAccess._(item.path, '', () async {});
    }
    final bookmark = Uint8List.fromList(bytes);
    final granted = await DesktopDrop.instance
        .startAccessingSecurityScopedResource(bookmark: bookmark);
    if (!granted) throw StateError('无法获得拖入文件夹的访问权限，请使用上传菜单选择');
    return FolderAccess._(item.path, '', () async {
      await DesktopDrop.instance.stopAccessingSecurityScopedResource(
        bookmark: bookmark,
      );
    });
  }

  void retain() {
    if (_references == 0) throw StateError('文件夹授权已释放，请重新选择');
    _references++;
  }

  Future<void> release() async {
    if (_references == 0) return;
    _references--;
    if (_references == 0) {
      if (_onRelease != null) {
        await _onRelease();
      } else {
        await channel.invokeMethod<void>('release', token);
      }
    }
  }
}
