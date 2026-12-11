import 'package:flutter/services.dart';

/// Decodes AVIF/HEIC/HEIF with the platform image codecs and returns PNG.
/// Returns null when the platform has no decoder, so callers can fall back.
class NativeImageDecoder {
  static const channel = MethodChannel('dev.wterm/image');

  static Future<Uint8List?> decodeToPng(String path) async {
    try {
      return await channel.invokeMethod<Uint8List>('decodeToPng', {
        'path': path,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
