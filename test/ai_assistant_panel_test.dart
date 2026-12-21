import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

void main() {
  testWidgets(
    'AI sidebar panel fits and exposes full context/background tools',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = TerminalSession.offline(
        host: 'example.com',
        username: 'alice',
        onEnded: () {},
      );
      final background = BackgroundTerminal(
        executor: (connectionId, command) async => 'ok',
      );
      var openedBackground = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 600,
              child: AiAssistantPanel(
                session: session,
                backgroundTerminal: background,
                onOpenBackground: () => openedBackground++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-assistant-panel')), findsOneWidget);
      expect(find.text('AI 助手'), findsOneWidget);
      expect(find.byTooltip('AI 设置'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ai-toggle-full-context')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('打开后台终端'));
      expect(openedBackground, 1);
      await tester.tap(find.byKey(const ValueKey('ai-toggle-full-context')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('AI input sends on Enter instead of inserting a newline', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = TerminalSession.offline(
      host: 'example.com',
      username: 'alice',
      onEnded: () {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 600,
            child: AiAssistantPanel(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.enterText(field, '查看状态');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('AI 助手设置'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });
}
