import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/shortcuts.dart';

void main() {
  conflictAndSyncTests();
  additionalShortcutTests();
  test('default shortcuts match the platform modifier layout', () {
    final mac = ShortcutSettings(apple: true, initial: null);
    expect(mac.bindings['new']!.meta, isTrue);
    expect(mac.bindings['new']!.control, isFalse);
    expect(mac.bindings['new']!.shift, isFalse);
    final windows = ShortcutSettings(apple: false);
    expect(windows.bindings['new']!.control, isTrue);
    expect(windows.bindings['new']!.shift, isTrue);
    expect(
      windows.match(
        keyId: LogicalKeyboardKey.keyT.keyId,
        metaPressed: false,
        controlPressed: true,
        shiftPressed: true,
        altPressed: false,
      ),
      'new',
    );
  });

  test('custom bindings persist, disable and reset', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/shortcuts.json');
    final store = ShortcutSettings(apple: true, file: () async => file);
    const custom = ShortcutKey(keyId: 0x100000104, meta: true, shift: true);
    await store.set('new', custom);
    expect(
      store.match(
        keyId: 0x100000104,
        metaPressed: true,
        controlPressed: false,
        shiftPressed: true,
        altPressed: false,
      ),
      'new',
    );
    await store.set(
      'new',
      const ShortcutKey(keyId: 0x100000104, meta: true, enabled: false),
    );
    expect(
      store.match(
        keyId: 0x100000104,
        metaPressed: true,
        controlPressed: false,
        shiftPressed: false,
        altPressed: false,
      ),
      isNull,
    );
    final restored = ShortcutSettings(apple: true, file: () async => file);
    await restored.load();
    expect(restored.bindings['new']!.enabled, isFalse);
    await restored.reset();
    expect(restored.bindings['new']!.enabled, isTrue);
    expect(restored.bindings['new']!.shift, isFalse);
  });
}

void conflictAndSyncTests() {
  test('reserved terminal control keys are rejected', () {
    final ctrlC = ShortcutKey(
      keyId: LogicalKeyboardKey.keyC.keyId,
      control: true,
    );
    expect(shortcutReservedReason(ctrlC), contains('终端控制键'));
    final ctrlShiftC = ShortcutKey(
      keyId: LogicalKeyboardKey.keyC.keyId,
      control: true,
      shift: true,
    );
    expect(shortcutReservedReason(ctrlShiftC), isNull);
  });

  test(
    'conflicts are detected and replacement disables the other action',
    () async {
      final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
      addTearDown(() => dir.delete(recursive: true));
      final store = ShortcutSettings(
        apple: true,
        file: () async => File('${dir.path}/shortcuts.json'),
      );
      final candidate = ShortcutKey(
        keyId: LogicalKeyboardKey.keyF.keyId,
        meta: true,
      );
      expect(store.conflictLabel('new', candidate), '终端内搜索');
      await store.replaceConflicts('new', candidate);
      expect(store.bindings['new']!.sameChord(candidate), isTrue);
      expect(store.bindings['search']!.enabled, isFalse);
      expect(store.conflictLabel('new', candidate), isNull);
    },
  );

  test('disabled bindings can be re-enabled after conflict resolution', () {
    final store = ShortcutSettings(apple: true);
    final search = store.bindings['search']!;
    final candidate = ShortcutKey(
      keyId: search.keyId,
      meta: search.meta,
      control: search.control,
      shift: search.shift,
      alt: search.alt,
    );
    expect(store.conflictLabel('new', candidate), '终端内搜索');
    expect(store.conflictLabel('search', candidate), isNull);
  });

  test('primary modifier survives a macOS to Windows sync', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
    addTearDown(() => dir.delete(recursive: true));
    final mac = ShortcutSettings(
      apple: true,
      file: () async => File('${dir.path}/mac.json'),
    );
    final windows = ShortcutSettings(
      apple: false,
      file: () async => File('${dir.path}/windows.json'),
    );
    await windows.applySynced(mac.toJson());
    final binding = windows.bindings['new']!;
    expect(binding.meta, isFalse);
    expect(binding.control, isTrue);
    expect(binding.shift, isTrue);
    expect(
      windows.match(
        keyId: LogicalKeyboardKey.keyT.keyId,
        metaPressed: false,
        controlPressed: true,
        shiftPressed: true,
        altPressed: false,
      ),
      'new',
    );
    expect(windows.issues, isEmpty);
  });

  test('legacy v1 macOS defaults migrate to Windows defaults', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
    addTearDown(() => dir.delete(recursive: true));
    final windows = ShortcutSettings(
      apple: false,
      file: () async => File('${dir.path}/windows.json'),
    );
    await windows.applySynced({
      'version': 1,
      'bindings': {
        'new': {
          'keyId': LogicalKeyboardKey.keyT.keyId,
          'meta': true,
          'control': false,
          'shift': false,
          'alt': false,
          'enabled': true,
        },
      },
    });
    final binding = windows.bindings['new']!;
    expect(binding.meta, isFalse);
    expect(binding.control, isTrue);
    expect(binding.shift, isTrue);
    expect(windows.issues.single, contains('旧版同步'));
  });

  test(
    'synced conflicts and reserved keys keep the platform default',
    () async {
      final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
      addTearDown(() => dir.delete(recursive: true));
      final windows = ShortcutSettings(
        apple: false,
        file: () async => File('${dir.path}/windows.json'),
      );
      final defaultNew = windows.bindings['new']!;
      await windows.applySynced({
        'version': 2,
        'apple': false,
        'bindings': {
          'new': {
            'keyId': LogicalKeyboardKey.keyJ.keyId,
            'meta': false,
            'control': true,
            'shift': true,
            'alt': false,
            'enabled': true,
          },
          'close-tab': {
            'keyId': LogicalKeyboardKey.keyJ.keyId,
            'meta': false,
            'control': true,
            'shift': true,
            'alt': false,
            'enabled': true,
          },
          'search': {
            'keyId': LogicalKeyboardKey.keyC.keyId,
            'meta': false,
            'control': true,
            'shift': false,
            'alt': false,
            'enabled': true,
          },
        },
      });
      expect(windows.bindings['new']!.keyId, LogicalKeyboardKey.keyJ.keyId);
      expect(windows.bindings['close-tab']!.sameChord(defaultNew), isFalse);
      expect(windows.bindings['search']!.keyId, LogicalKeyboardKey.keyF.keyId);
      expect(windows.issues, hasLength(2));
      expect(windows.issues.join(), contains('冲突'));
      expect(windows.issues.join(), contains('终端控制键'));
    },
  );
}

void additionalShortcutTests() {
  test('primary modifier survives a Windows to macOS sync', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
    addTearDown(() => dir.delete(recursive: true));
    final windows = ShortcutSettings(
      apple: false,
      file: () async => File('${dir.path}/windows.json'),
    );
    final mac = ShortcutSettings(
      apple: true,
      file: () async => File('${dir.path}/mac.json'),
    );
    await mac.applySynced(windows.toJson());
    final binding = mac.bindings['new']!;
    expect(binding.meta, isTrue);
    expect(binding.control, isFalse);
    expect(binding.shift, isFalse);
    expect(
      mac.match(
        keyId: LogicalKeyboardKey.keyT.keyId,
        metaPressed: true,
        controlPressed: false,
        shiftPressed: false,
        altPressed: false,
      ),
      'new',
    );
  });

  test('loading a stored conflict keeps the default and reports it', () async {
    final dir = await Directory.systemTemp.createTemp('wterm-shortcuts');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/shortcuts.json');
    await file.writeAsString(
      '{"version":1,"bindings":{'
      '"new":{"keyId":${LogicalKeyboardKey.keyF.keyId},"meta":true,"control":false,"shift":false,"alt":false,"enabled":true},'
      '"search":{"keyId":${LogicalKeyboardKey.keyF.keyId},"meta":true,"control":false,"shift":false,"alt":false,"enabled":true}'
      '}}',
    );
    final store = ShortcutSettings(apple: true, file: () async => file);
    await store.load();
    expect(store.bindings['new']!.keyId, LogicalKeyboardKey.keyT.keyId);
    expect(store.bindings['search']!.keyId, LogicalKeyboardKey.keyF.keyId);
    expect(store.issues.single, contains('冲突'));
  });
}
