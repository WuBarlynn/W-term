import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class ShortcutAction {
  final String id, label;
  const ShortcutAction(this.id, this.label);
}

const shortcutActions = <ShortcutAction>[
  ShortcutAction('new', '打开连接选择器'),
  ShortcutAction('close-tab', '关闭当前标签页'),
  ShortcutAction('prev-tab', '上一个标签页'),
  ShortcutAction('next-tab', '下一个标签页'),
  ShortcutAction('sessions', '已打开终端'),
  ShortcutAction('search', '终端内搜索'),
  ShortcutAction('files', '打开/关闭文件传输'),
  ShortcutAction('snippets', '显示/隐藏片段栏'),
  ShortcutAction('history', '打开命令历史'),
  ShortcutAction('settings', '打开设置'),
  ShortcutAction('local-terminal', '新建本地终端'),
  ShortcutAction('clear', '清空终端'),
  ShortcutAction('zoom-in', '放大终端字号'),
  ShortcutAction('zoom-out', '缩小终端字号'),
  ShortcutAction('zoom-reset', '重置终端字号'),
];

class ShortcutKey {
  final int keyId;
  final bool meta, control, shift, alt, enabled;
  const ShortcutKey({
    required this.keyId,
    this.meta = false,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.enabled = true,
  });

  bool get primaryOnApple => meta && !control;

  bool get primaryOnOther => control && !meta;

  bool sameChord(ShortcutKey other) =>
      keyId == other.keyId &&
      meta == other.meta &&
      control == other.control &&
      shift == other.shift &&
      alt == other.alt;

  Map<String, Object?> toJson({bool? apple}) => {
    'keyId': keyId,
    'meta': meta,
    'control': control,
    'shift': shift,
    'alt': alt,
    'enabled': enabled,
    if (apple != null && (apple ? primaryOnApple : primaryOnOther))
      'primary': true,
  };

  /// When [apple] is supplied by a sync import, a binding marked as the
  /// generic primary modifier is resolved for the importing platform instead
  /// of copying Meta to Windows or Ctrl to macOS.
  static ShortcutKey? fromJson(Object? raw, {bool? apple}) {
    if (raw is! Map) return null;
    final keyId = raw['keyId'];
    if (keyId is! int || keyId <= 0) return null;
    bool flag(String key) => raw[key] == true;
    final primary = apple != null && raw['primary'] == true;
    return ShortcutKey(
      keyId: keyId,
      meta: primary ? apple : flag('meta'),
      control: primary ? !apple : flag('control'),
      shift: flag('shift'),
      alt: flag('alt'),
      enabled: raw['enabled'] != false,
    );
  }

  bool matches({
    required int pressedKeyId,
    required bool metaPressed,
    required bool controlPressed,
    required bool shiftPressed,
    required bool altPressed,
  }) =>
      enabled &&
      keyId == pressedKeyId &&
      meta == metaPressed &&
      control == controlPressed &&
      shift == shiftPressed &&
      alt == altPressed;

  String label({required bool apple}) {
    final key = LogicalKeyboardKey.findKeyByKeyId(keyId);
    final name = key?.keyLabel ?? 'Key $keyId';
    final parts = <String>[
      if (meta) '⌘',
      if (control) apple ? '⌃' : 'Ctrl',
      if (shift) apple ? '⇧' : 'Shift',
      if (alt) apple ? '⌥' : 'Alt',
      name,
    ];
    return parts.join(apple ? '' : '+');
  }
}

/// Remote editors and shells consume these combinations before the local app
/// sees them, so custom bindings must not steal them.
String? shortcutReservedReason(ShortcutKey binding, {bool apple = true}) {
  final controlOnly =
      binding.control && !binding.meta && !binding.alt && !binding.shift;
  if (controlOnly) {
    final reserved = <LogicalKeyboardKey>{
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyB,
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyD,
      LogicalKeyboardKey.keyE,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.keyK,
      LogicalKeyboardKey.keyL,
      LogicalKeyboardKey.keyN,
      LogicalKeyboardKey.keyP,
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyU,
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.keyY,
      LogicalKeyboardKey.keyZ,
      LogicalKeyboardKey.bracketLeft,
      LogicalKeyboardKey.bracketRight,
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.space,
    };
    final key = LogicalKeyboardKey.findKeyByKeyId(binding.keyId);
    if (key != null && reserved.contains(key)) {
      return '${binding.label(apple: apple)} 是终端控制键';
    }
  }
  final altOnly =
      binding.alt && !binding.meta && !binding.control && !binding.shift;
  if (altOnly) {
    final reserved = <LogicalKeyboardKey>{
      LogicalKeyboardKey.keyB,
      LogicalKeyboardKey.keyD,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.backspace,
    };
    final key = LogicalKeyboardKey.findKeyByKeyId(binding.keyId);
    if (key != null && reserved.contains(key)) {
      return '${binding.label(apple: apple)} 是 shell 行编辑键';
    }
  }
  return null;
}

class ShortcutSettings extends ChangeNotifier {
  final Future<File> Function() _file;
  final bool apple;
  final Map<String, ShortcutKey> bindings;
  Future<void> _pending = Future.value();

  /// Import-time conflicts and reserved combinations that were skipped.
  final List<String> issues = [];

  ShortcutSettings({
    Future<File> Function()? file,
    bool? apple,
    Map<String, ShortcutKey>? initial,
  }) : apple =
           apple ??
           (defaultTargetPlatform == TargetPlatform.macOS ||
               defaultTargetPlatform == TargetPlatform.iOS),
       _file =
           file ??
           (() async => File(
             '${(await getApplicationSupportDirectory()).path}/shortcuts.json',
           )),
       bindings = initial ?? {} {
    if (initial == null) {
      bindings.addAll(defaultShortcutBindings(this.apple));
    }
  }

  static Map<String, ShortcutKey> defaultShortcutBindings(bool apple) => {
    'new': ShortcutKey(
      keyId: LogicalKeyboardKey.keyT.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'close-tab': ShortcutKey(
      keyId: LogicalKeyboardKey.keyW.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'prev-tab': ShortcutKey(
      keyId: LogicalKeyboardKey.bracketLeft.keyId,
      meta: apple,
      control: !apple,
      shift: true,
    ),
    'next-tab': ShortcutKey(
      keyId: LogicalKeyboardKey.bracketRight.keyId,
      meta: apple,
      control: !apple,
      shift: true,
    ),
    'sessions': ShortcutKey(
      keyId: LogicalKeyboardKey.keyO.keyId,
      meta: apple,
      control: !apple,
      shift: true,
    ),
    'search': ShortcutKey(
      keyId: LogicalKeyboardKey.keyF.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'files': ShortcutKey(
      keyId: LogicalKeyboardKey.keyU.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'snippets': ShortcutKey(
      keyId: LogicalKeyboardKey.keyP.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'history': ShortcutKey(
      keyId: LogicalKeyboardKey.keyY.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'settings': ShortcutKey(
      keyId: LogicalKeyboardKey.comma.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'local-terminal': ShortcutKey(
      keyId: LogicalKeyboardKey.keyN.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'clear': ShortcutKey(
      keyId: LogicalKeyboardKey.keyK.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'zoom-in': ShortcutKey(
      keyId: LogicalKeyboardKey.equal.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'zoom-out': ShortcutKey(
      keyId: LogicalKeyboardKey.minus.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
    'zoom-reset': ShortcutKey(
      keyId: LogicalKeyboardKey.digit0.keyId,
      meta: apple,
      control: !apple,
      shift: !apple,
    ),
  };

  Future<void> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final value = jsonDecode(await file.readAsString());
      if (value is! Map || value['bindings'] is! Map) return;
      final loaded = <String, ShortcutKey>{};
      for (final entry in (value['bindings'] as Map).entries) {
        final id = entry.key;
        final binding = ShortcutKey.fromJson(entry.value);
        if (id is String &&
            shortcutActions.any((action) => action.id == id) &&
            binding != null) {
          loaded[id] = binding;
        }
      }
      if (loaded.isNotEmpty) {
        final report = <String>[];
        final merged = _merge(loaded, report);
        bindings
          ..clear()
          ..addAll(merged);
        issues
          ..clear()
          ..addAll(report);
        notifyListeners();
      }
    } catch (_) {
      // A broken shortcut file falls back to defaults.
    }
  }

  static String _actionLabel(String id) =>
      shortcutActions
          .where((action) => action.id == id)
          .map((action) => action.label)
          .firstOrNull ??
      id;

  String? _conflictIn(
    Map<String, ShortcutKey> map,
    String action,
    ShortcutKey candidate,
  ) {
    if (!candidate.enabled) return null;
    for (final entry in map.entries) {
      if (entry.key != action &&
          entry.value.enabled &&
          entry.value.sameChord(candidate)) {
        return entry.key;
      }
    }
    return null;
  }

  String? conflictLabel(String action, ShortcutKey candidate) {
    if (!candidate.enabled) return null;
    final conflict = _conflictIn(bindings, action, candidate);
    return conflict == null ? null : _actionLabel(conflict);
  }

  String? reservedReason(ShortcutKey candidate) => candidate.enabled
      ? shortcutReservedReason(candidate, apple: apple)
      : null;

  Map<String, ShortcutKey> _merge(
    Map<String, ShortcutKey> incoming,
    List<String> report,
  ) {
    final next = defaultShortcutBindings(apple);
    for (final action in shortcutActions) {
      final candidate = incoming[action.id];
      if (candidate == null) continue;
      if (candidate.enabled) {
        final reserved = shortcutReservedReason(candidate, apple: apple);
        if (reserved != null) {
          report.add('${action.label}：$reserved，已保留默认组合');
          continue;
        }
        final conflict = _conflictIn(next, action.id, candidate);
        if (conflict != null) {
          report.add('${action.label} 与“${_actionLabel(conflict)}”冲突，已保留默认组合');
          continue;
        }
      }
      next[action.id] = candidate;
    }
    return next;
  }

  void clearIssues() {
    if (issues.isEmpty) return;
    issues.clear();
    notifyListeners();
  }

  Future<void> set(String action, ShortcutKey binding) {
    bindings[action] = binding;
    issues.clear();
    notifyListeners();
    return _save();
  }

  /// Assigns a binding and disables any other action that used the same chord.
  Future<void> replaceConflicts(String action, ShortcutKey binding) {
    for (final entry in bindings.entries.toList()) {
      if (entry.key != action &&
          entry.value.enabled &&
          entry.value.sameChord(binding)) {
        final current = entry.value;
        bindings[entry.key] = ShortcutKey(
          keyId: current.keyId,
          meta: current.meta,
          control: current.control,
          shift: current.shift,
          alt: current.alt,
          enabled: false,
        );
      }
    }
    bindings[action] = binding;
    issues.clear();
    notifyListeners();
    return _save();
  }

  Future<void> reset() {
    bindings
      ..clear()
      ..addAll(defaultShortcutBindings(apple));
    issues.clear();
    notifyListeners();
    return _save();
  }

  Future<void> _save() {
    final operation = _pending.catchError((Object _) {}).then((_) async {
      final file = await _file();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(jsonEncode(toJson()), flush: true);
      await temporary.rename(file.path);
    });
    _pending = operation;
    return operation;
  }

  Map<String, Object?> toJson() => {
    'version': 2,
    'apple': apple,
    'bindings': {
      for (final entry in bindings.entries)
        entry.key: entry.value.toJson(apple: apple),
    },
  };

  static bool _inferApple(Map bindings) {
    final mac = defaultShortcutBindings(true);
    final other = defaultShortcutBindings(false);
    var macMatches = 0, otherMatches = 0;
    for (final entry in bindings.entries) {
      final id = entry.key;
      if (id is! String) continue;
      final binding = ShortcutKey.fromJson(entry.value);
      if (binding == null) continue;
      if (mac[id]?.sameChord(binding) ?? false) macMatches++;
      if (other[id]?.sameChord(binding) ?? false) otherMatches++;
    }
    return macMatches > otherMatches;
  }

  Future<void> applySynced(Object? raw) async {
    if (raw is! Map || raw['bindings'] is! Map) return;
    final sourceApple = raw['apple'] is bool ? raw['apple'] as bool : null;
    final incoming = <String, ShortcutKey>{};
    for (final entry in (raw['bindings'] as Map).entries) {
      final id = entry.key;
      final binding = ShortcutKey.fromJson(entry.value, apple: apple);
      if (id is String &&
          shortcutActions.any((action) => action.id == id) &&
          binding != null) {
        incoming[id] = binding;
      }
    }
    final report = <String>[];
    final rawBindings = raw['bindings'] as Map;
    final inferredApple = sourceApple ?? _inferApple(rawBindings);
    if (inferredApple != apple && incoming.isNotEmpty) {
      // Convert untouched platform defaults; keep custom platform-specific
      // chords intact instead of blindly replacing Meta and Ctrl.
      for (final action in shortcutActions) {
        final current = incoming[action.id];
        final rawBinding = ShortcutKey.fromJson(rawBindings[action.id]);
        final sourceDefault = defaultShortcutBindings(inferredApple)[action.id];
        if (current == null ||
            rawBinding == null ||
            sourceDefault == null ||
            !rawBinding.sameChord(sourceDefault)) {
          continue;
        }
        final target = defaultShortcutBindings(apple)[action.id]!;
        incoming[action.id] = ShortcutKey(
          keyId: target.keyId,
          meta: target.meta,
          control: target.control,
          shift: target.shift,
          alt: target.alt,
          enabled: current.enabled,
        );
      }
      if (sourceApple == null) {
        report.add('旧版同步未标记主修饰键，默认组合已转换为当前平台');
      }
    }
    final merged = _merge(incoming, report);
    bindings
      ..clear()
      ..addAll(merged);
    issues
      ..clear()
      ..addAll(report);
    notifyListeners();
    await _save();
  }

  String? match({
    required int keyId,
    required bool metaPressed,
    required bool controlPressed,
    required bool shiftPressed,
    required bool altPressed,
  }) {
    for (final entry in bindings.entries) {
      if (entry.value.matches(
        pressedKeyId: keyId,
        metaPressed: metaPressed,
        controlPressed: controlPressed,
        shiftPressed: shiftPressed,
        altPressed: altPressed,
      )) {
        return entry.key;
      }
    }
    return null;
  }
}

final shortcutSettings = ShortcutSettings();
