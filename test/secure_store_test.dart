import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/secure_store.dart';

class _FlakyStorage extends TestFlutterSecureStoragePlatform {
  _FlakyStorage(super.data);
  bool failWrites = true;

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    if (failWrites) {
      throw PlatformException(code: 'errSecInteractionNotAllowed');
    }
    return super.write(key: key, value: value, options: options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('macOS secure storage migrates keys into one container item', () async {
    FlutterSecureStorage.setMockInitialValues({
      'wterm.legacy.one': 'value-one',
      'wterm.legacy.two': 'value-two',
    });
    const store = WTermSecureStorage();
    expect(await store.read(key: 'wterm.legacy.one'), 'value-one');
    expect(await store.read(key: 'wterm.legacy.two'), 'value-two');
    await store.write(key: 'wterm.new', value: 'value-new');

    final raw = await const FlutterSecureStorage().read(
      key: WTermSecureStorage.containerKey,
    );
    expect(raw, isNotNull);
    final items = (jsonDecode(raw!) as Map)['items'] as Map;
    expect(items['wterm.legacy.one'], 'value-one');
    expect(items['wterm.legacy.two'], 'value-two');
    expect(items['wterm.new'], 'value-new');

    // Once migrated, future launches read the single container even if legacy
    // per-key items disappear.
    await const FlutterSecureStorage().delete(key: 'wterm.legacy.one');
    WTermSecureStorage.debugResetCache();
    const restarted = WTermSecureStorage();
    expect(await restarted.read(key: 'wterm.legacy.one'), 'value-one');
    expect(await restarted.read(key: 'wterm.new'), 'value-new');

    await restarted.delete(key: 'wterm.new');
    WTermSecureStorage.debugResetCache();
    expect(await const WTermSecureStorage().read(key: 'wterm.new'), isNull);
  });

  test('unknown container version is never overwritten', () async {
    const original = '{"v":2,"items":{"a":"demo"}}';
    FlutterSecureStorage.setMockInitialValues({
      WTermSecureStorage.containerKey: original,
      'wterm.legacy.value': 'legacy',
    });
    WTermSecureStorage.debugResetCache();
    const store = WTermSecureStorage();

    await expectLater(
      store.write(key: 'b', value: 'new'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('格式版本不受支持'),
        ),
      ),
    );
    await expectLater(store.delete(key: 'a'), throwsA(isA<StateError>()));
    await expectLater(store.deleteAll(), throwsA(isA<StateError>()));
    // Legacy items stay readable, but reading must not rewrite the container.
    expect(await store.read(key: 'wterm.legacy.value'), 'legacy');
    final raw = await const FlutterSecureStorage().read(
      key: WTermSecureStorage.containerKey,
    );
    expect(raw, original);
  });

  test('damaged container keeps its bytes and blocks writes', () async {
    const original = '{"v":1,"items":';
    FlutterSecureStorage.setMockInitialValues({
      WTermSecureStorage.containerKey: original,
    });
    WTermSecureStorage.debugResetCache();
    const store = WTermSecureStorage();

    await expectLater(
      store.write(key: 'a', value: 'b'),
      throwsA(isA<StateError>()),
    );
    expect(await store.read(key: 'a'), isNull);
    expect(
      await const FlutterSecureStorage().read(
        key: WTermSecureStorage.containerKey,
      ),
      original,
    );
  });

  test(
    'failed write is not published and does not leak into later writes',
    () async {
      final data = <String, String>{};
      final flaky = _FlakyStorage(data);
      FlutterSecureStoragePlatform.instance = flaky;
      WTermSecureStorage.debugResetCache();
      const store = WTermSecureStorage();

      await expectLater(
        store.write(key: 'wterm.fail', value: 'secret'),
        throwsA(isA<PlatformException>()),
      );
      expect(await store.read(key: 'wterm.fail'), isNull);

      flaky.failWrites = false;
      await store.write(key: 'wterm.ok', value: 'ok');
      WTermSecureStorage.debugResetCache();
      const restarted = WTermSecureStorage();
      expect(await restarted.read(key: 'wterm.ok'), 'ok');
      expect(await restarted.read(key: 'wterm.fail'), isNull);

      WTermSecureStorage.debugResetCache();
      FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
        <String, String>{},
      );
    },
  );

  test('empty container string is damaged and keeps its bytes', () async {
    FlutterSecureStorage.setMockInitialValues({
      WTermSecureStorage.containerKey: '',
    });
    WTermSecureStorage.debugResetCache();
    const store = WTermSecureStorage();
    await expectLater(
      store.write(key: 'b', value: 'new'),
      throwsA(isA<StateError>()),
    );
    await expectLater(store.delete(key: 'b'), throwsA(isA<StateError>()));
    expect(await store.read(key: 'b'), isNull);
    expect(
      await const FlutterSecureStorage().read(
        key: WTermSecureStorage.containerKey,
      ),
      '',
    );
  });

  test('wrong item value types make the whole container read-only', () async {
    for (final original in [
      '{"v":1,"items":{"a":42}}',
      '{"v":1,"items":{"a":true}}',
      '{"v":1,"items":{"a":[]}}',
      '{"v":1,"items":{"a":{}}}',
    ]) {
      FlutterSecureStorage.setMockInitialValues({
        WTermSecureStorage.containerKey: original,
      });
      WTermSecureStorage.debugResetCache();
      const store = WTermSecureStorage();
      await expectLater(
        store.write(key: 'b', value: 'new'),
        throwsA(isA<StateError>()),
        reason: original,
      );
      await expectLater(
        store.deleteAll(),
        throwsA(isA<StateError>()),
        reason: original,
      );
      expect(
        await const FlutterSecureStorage().read(
          key: WTermSecureStorage.containerKey,
        ),
        original,
      );
      // A damaged container must not be replaced by an empty table either.
      expect(
        await const FlutterSecureStorage().read(key: 'a'),
        anyOf(isNull, original),
      );
    }
  });

  test('null items stay tombstones and normal keys still append', () async {
    const original = '{"v":1,"items":{"a":null}}';
    FlutterSecureStorage.setMockInitialValues({
      WTermSecureStorage.containerKey: original,
    });
    WTermSecureStorage.debugResetCache();
    const store = WTermSecureStorage();
    await store.write(key: 'b', value: 'value-b');
    final raw = await const FlutterSecureStorage().read(
      key: WTermSecureStorage.containerKey,
    );
    final items = (jsonDecode(raw!) as Map)['items'] as Map;
    expect(items['a'], isNull);
    expect(items['b'], 'value-b');
    expect(await store.read(key: 'a'), isNull);
    expect(await store.read(key: 'b'), 'value-b');
    // The tombstone prevents a stale legacy item from resurrecting the key.
    await store.delete(key: 'b');
    WTermSecureStorage.debugResetCache();
    expect(await const WTermSecureStorage().read(key: 'b'), isNull);
  });
}
