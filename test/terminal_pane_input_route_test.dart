import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/pinned_commands.dart';
import 'package:wterm/app/plugins.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/app/workspace_layout.dart';
import 'package:wterm/features/terminal_pane.dart';
import 'package:xterm/xterm.dart';

class _RoutingSession extends TerminalSession {
  _RoutingSession()
    : super.offline(host: 'example.com', username: 'alice', onEnded: () {});
  final inputs = <String>[];

  @override
  void sendInput(String text, {bool record = true}) => inputs.add(text);
}

class _LiveSession extends _RoutingSession {
  @override
  bool get ended => false;
}

void main() {
  testWidgets('disposing a pane keeps the session input route', (tester) async {
    final session = _RoutingSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(session: session, active: true, onActivate: () {}),
        ),
      ),
    );
    await tester.pump();
    session.terminal.textInput('a');
    expect(session.inputs, ['a']);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    session.terminal.textInput('b');
    expect(session.inputs, ['a', 'b']);
  });

  testWidgets('wide terminals show pinned commands in a right dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    pinnedCommands.entries.add(
      const PinnedCommand(name: 'dockcmd', command: 'uptime'),
    );
    addTearDown(pinnedCommands.entries.clear);
    final session = _RoutingSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(session: session, active: true, onActivate: () {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('dockcmd'), findsOneWidget);
  });

  testWidgets('selecting terminal text opens the selection actions menu', (
    tester,
  ) async {
    final previous = (
      pluginSettings.selectionMenu,
      pluginSettings.jsonFormatter,
      pluginSettings.ipLookup,
      pluginSettings.selectionPin,
      pluginSettings.selectionSnippet,
      pluginSettings.selectionShare,
    );
    pluginSettings
      ..selectionMenu = true
      ..jsonFormatter = true
      ..ipLookup = true
      ..selectionPin = false
      ..selectionSnippet = false
      ..selectionShare = false;
    addTearDown(() {
      pluginSettings
        ..selectionMenu = previous.$1
        ..jsonFormatter = previous.$2
        ..ipLookup = previous.$3
        ..selectionPin = previous.$4
        ..selectionSnippet = previous.$5
        ..selectionShare = previous.$6;
    });
    final session = _LiveSession();
    session.terminal.write('{"a":1} 1.2.3.4\r\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(session: session, active: true, onActivate: () {}),
        ),
      ),
    );
    await tester.pump();
    final view = find.byType(TerminalView);
    expect(view, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    final controller = tester.widget<TerminalView>(view).controller!;
    final buffer = session.terminal.buffer;
    var line = -1;
    for (var index = 0; index < buffer.lines.length; index++) {
      if (buffer.lines[index].getText().contains('1.2.3.4')) {
        line = index;
        break;
      }
    }
    expect(line, greaterThanOrEqualTo(0));
    controller.setSelection(
      buffer.createAnchorFromOffset(CellOffset(0, line)),
      buffer.createAnchorFromOffset(CellOffset(8, line)),
    );
    expect(buffer.getText(controller.selection!).trim(), '{"a":1}');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byTooltip('复制'), findsOneWidget);
    expect(find.byTooltip('格式化选中 JSON'), findsOneWidget);
    expect(find.byTooltip('查询选中 IP 归属'), findsNothing);
    expect(find.byTooltip('固定选中命令'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('compact toolbar shows broadcast count and direct stop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _LiveSession();
    BroadcastScope? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(
            session: session,
            active: true,
            onActivate: () {},
            broadcastScope: BroadcastScope.tab,
            broadcastSessionCount: 2,
            onBroadcastChanged: (value) => changed = value,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('广播共 2 台'), findsOneWidget);
    expect(find.byTooltip('停止广播'), findsOneWidget);
    await tester.tap(find.byTooltip('停止广播'));
    await tester.pump();
    expect(changed, BroadcastScope.off);
    await tester.tap(find.byTooltip('广播输入'));
    await tester.pumpAndSettle();
    expect(find.text('当前输入目标：共 2 台，含当前'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('files and forwarding live in the terminal toolbar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _LiveSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(
            session: session,
            active: true,
            onActivate: () {},
            onOpenFiles: () {},
            onToggleFiles: () {},
            onOpenForwarding: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('打开文件面板'), findsOneWidget);
    expect(find.byTooltip('端口转发'), findsOneWidget);
    expect(find.byIcon(Icons.folder_outlined), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('terminal tools route to right sidebar panels', (tester) async {
    tester.view.physicalSize = const Size(1000, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _LiveSession();
    var ai = 0, monitor = 0, tmux = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(
            session: session,
            active: true,
            onActivate: () {},
            onOpenAi: () => ai++,
            onOpenMonitor: () => monitor++,
            onOpenTmux: () => tmux++,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('AI 助手'), findsOneWidget);
    expect(find.byTooltip('系统监控'), findsOneWidget);
    expect(find.byTooltip('tmux 会话'), findsOneWidget);
    await tester.tap(find.byTooltip('AI 助手'));
    await tester.tap(find.byTooltip('系统监控'));
    await tester.tap(find.byTooltip('tmux 会话'));
    await tester.pump();
    expect(ai, 1);
    expect(monitor, 1);
    expect(tmux, 1);
    await tester.tap(find.byTooltip('窗格操作'));
    await tester.pumpAndSettle();
    expect(find.text('AI 助手'), findsWidgets);
    expect(find.text('系统监控'), findsWidgets);
    expect(find.text('tmux 会话'), findsWidgets);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('connection details stay behind one toolbar action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final previous = (
      pluginSettings.showSessionInfo,
      pluginSettings.showMachineInfo,
      pluginSettings.showStatusBar,
    );
    pluginSettings
      ..showSessionInfo = true
      ..showMachineInfo = true
      ..showStatusBar = true;
    addTearDown(() {
      pluginSettings
        ..showSessionInfo = previous.$1
        ..showMachineInfo = previous.$2
        ..showStatusBar = previous.$3;
    });
    final session = _LiveSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(session: session, active: true, onActivate: () {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('已连接'), findsNothing);
    final info = find.byTooltip('连接信息与运行状态');
    expect(info, findsOneWidget);
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.text('连接信息'), findsOneWidget);
    expect(find.textContaining('@example.com'), findsWidgets);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('dragging selection at the edge scrolls and extends it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final previousStatus = pluginSettings.showStatusBar;
    pluginSettings.showStatusBar = false;
    addTearDown(() => pluginSettings.showStatusBar = previousStatus);
    final session = _LiveSession();
    for (var i = 0; i < 200; i++) {
      session.terminal.write('line ${i.toString().padLeft(4, '0')}\r\n');
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 300,
            child: TerminalPane(
              session: session,
              active: true,
              onActivate: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final view = find.byType(TerminalView);
    expect(view, findsOneWidget);
    final controller = tester.widget<TerminalView>(view).controller!;
    final scroll = tester.widget<TerminalView>(view).scrollController!;
    if (scroll.hasClients) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
    }
    final rect = tester.getRect(view);
    final gesture = await tester.startGesture(
      Offset(rect.center.dx, rect.bottom - 16),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset(rect.center.dx, rect.top + 2));
    await tester.pump(const Duration(milliseconds: 700));
    expect(controller.selection, isNotNull);
    final selected = session.terminal.buffer.getText(controller.selection!);
    expect(selected, contains('line 0180'));
    expect(selected, contains('line 0000'));
    expect(selected, contains('line 0199'));
    expect(scroll.offset, lessThan(scroll.position.maxScrollExtent));
    int bottomRow(BufferRange range) =>
        range.begin.y > range.end.y ? range.begin.y : range.end.y;
    final anchorBefore = bottomRow(controller.selection!);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.selection, isNotNull);
    expect(bottomRow(controller.selection!), anchorBefore);
    expect(
      session.terminal.buffer.getText(controller.selection!),
      contains('line 0000'),
    );
    await gesture.up();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('link underlines render over terminal output', (tester) async {
    pluginSettings.linkUnderline = true;
    addTearDown(() => pluginSettings.linkUnderline = true);
    final session = _RoutingSession();
    session.terminal.write('https://example.com/docs\r\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(session: session, active: true, onActivate: () {}),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('terminal-link-underlines')),
      findsOneWidget,
    );
  });

  testWidgets('open files panel switches the toolbar button to collapse', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _LiveSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(
            session: session,
            active: true,
            onActivate: () {},
            onToggleFiles: () {},
            filesOpen: true,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('收起文件面板'), findsOneWidget);
    expect(find.byIcon(Icons.folder_open), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('hardware keyboard mode delivers Enter reconnect on Windows', (
    tester,
  ) async {
    final previous = pluginSettings.windowsHardwareInput;
    pluginSettings.windowsHardwareInput = true;
    addTearDown(() => pluginSettings.windowsHardwareInput = previous);
    var reconnects = 0;
    final session = _RoutingSession();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: TerminalPane(
            session: session,
            active: true,
            onActivate: () {},
            onReconnect: () => reconnects++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(TerminalView));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(reconnects, 1);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('pressing Enter on a disconnected terminal reconnects', (
    tester,
  ) async {
    var reconnects = 0;
    final session = _RoutingSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(
            session: session,
            active: true,
            onActivate: () {},
            onReconnect: () => reconnects++,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('重新连接（回车）'), findsOneWidget);
    await tester.tap(find.byType(TerminalView));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(reconnects, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(reconnects, 2);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(reconnects, 2);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));
  });
}
