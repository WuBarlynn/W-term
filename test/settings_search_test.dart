import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/features/settings_dialog.dart';

void main() {
  testWidgets('settings search locates actions by synonym and keeps query', (
    tester,
  ) async {
    String? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: AppSettingsDialog(
          version: 'test',
          autoSyncEnabled: false,
          showAutoSync: false,
          onAutoSyncChanged: (_) async => false,
          onAction: (action) async => tapped = action,
          sections: const [
            SettingsSection(
              title: '连接',
              icon: Icons.link,
              entries: [
                SettingsEntry(
                  action: 'proxy',
                  title: '连接代理',
                  subtitle: '命名 HTTP CONNECT / SOCKS5 代理',
                  icon: Icons.route_outlined,
                ),
              ],
            ),
            SettingsSection(
              title: '安全',
              icon: Icons.security,
              entries: [
                SettingsEntry(
                  action: 'vault',
                  title: '保险库与备份',
                  icon: Icons.security_outlined,
                ),
              ],
            ),
          ],
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      '代理',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-search-proxy')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-search-proxy')));
    await tester.pumpAndSettle();
    expect(tapped, 'proxy');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('settings-search')))
          .controller!
          .text,
      '代理',
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      '备份',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-search-vault')), findsOneWidget);
    expect(find.text('没有匹配的设置'), findsNothing);
  });
}
