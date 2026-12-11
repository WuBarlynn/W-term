import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/native_image.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'native image decoder returns PNG bytes from the platform channel',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NativeImageDecoder.channel, (call) async {
            expect(call.method, 'decodeToPng');
            expect(call.arguments, {'path': '/tmp/photo.avif'});
            return Uint8List.fromList([1, 2, 3]);
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(NativeImageDecoder.channel, null),
      );
      expect(await NativeImageDecoder.decodeToPng('/tmp/photo.avif'), [
        1,
        2,
        3,
      ]);
    },
  );
  test('unsupported platforms and decode failures return null', () async {
    expect(await NativeImageDecoder.decodeToPng('/tmp/photo.avif'), isNull);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NativeImageDecoder.channel, (_) async {
          throw PlatformException(code: 'image_decode_failed');
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NativeImageDecoder.channel, null),
    );
    expect(await NativeImageDecoder.decodeToPng('/tmp/photo.heic'), isNull);
  });
}
