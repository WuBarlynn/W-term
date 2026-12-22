import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/secure_store.dart';

void main() {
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
}
