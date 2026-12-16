import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/features/plugin_settings_dialog.dart';

void main() {
  testWidgets('IME auto-English setting is offered on macOS and Windows', (
    tester,
  ) async {
    try {
      for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
        debugDefaultTargetPlatformOverride = platform;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(platform),
            home: const Scaffold(body: PluginSettingsDialog()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('终端自动切英文输入'), findsOneWidget);
        expect(
          find.textContaining(
            platform == TargetPlatform.windows ? '英文键盘布局' : 'ASCII 键盘',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
