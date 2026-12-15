import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/main.dart';
import 'package:wterm/app/workspace.dart';
import 'package:wterm/features/connect_dialog.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets(
    'desktop starts without mock hosts and opens a validated connection form',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const WTermApp(home: Workspace()));
      await tester.pumpAndSettle();
      expect(find.text('连接你的第一台服务器'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '新建 SSH 连接'));
      await tester.pumpAndSettle();
      expect(find.byType(ConnectDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '连接'));
      await tester.pumpAndSettle();
      expect(find.text('请输入主机地址'), findsOneWidget);
      expect(find.text('请输入用户名'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('saved connection explains pre-connect persistence clearly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ConnectDialog(persistCredentials: true)),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'demo.example');
    await tester.enterText(fields.at(2), 'demo');
    await tester.enterText(fields.at(3), 'fixture-only');
    await tester.pump();
    expect(find.widgetWithText(FilledButton, '保存并连接'), findsOneWidget);
    expect(find.textContaining('即使连接失败'), findsOneWidget);
    await tester.enterText(fields.at(3), '');
    await tester.pump();
    expect(find.widgetWithText(FilledButton, '连接'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('phone and keyboard constrained form do not overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const WTermApp(home: Workspace()));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '新建 SSH 连接'));
    await tester.pumpAndSettle();
    expect(find.byType(ConnectDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
