import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/host_store.dart';
import 'package:wterm/app/plugins.dart';
import 'package:wterm/app/workspace.dart';
import 'package:wterm/features/hosts_page.dart';
import 'package:wterm/features/terminal_pane.dart';
import 'package:wterm/main.dart';
import 'package:wterm/src/rust/api/client.dart';
import 'package:wterm/src/rust/frb_generated.dart';
import 'package:xterm/xterm.dart';

class _EmptyStore extends KeychainHostStore {}

class _FakeApi implements RustLibApi {
  @override
  Future<DirectoryListing> crateApiClientListDirectory({
    required String connectionId,
    required String path,
  }) async {
    final dir = path == '.' ? '/home/demo' : path;
    return DirectoryListing(
      path: dir,
      entries: [
        RemoteEntry(
          name: 'one.txt',
          path: '$dir/one.txt',
          isDirectory: false,
          isSymlink: false,
          size: 10,
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    // Dispose closes detached sessions; every other native call is unused by
    // these layout tests.
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

/// Sets the target platform for the body and restores it before the test
/// framework verifies foundation debug variables.
Future<void> withPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  final previous = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = previous;
  }
}

Future<void> pumpWorkspace(
  WidgetTester tester, {
  required Size size,
  bool addSession = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(WTermApp(home: Workspace(hostStore: _EmptyStore())));
  await tester.pumpAndSettle();
  if (addSession) {
    final dynamic workspace = tester.state(find.byType(Workspace));
    workspace.debugAddSession();
    await tester.pumpAndSettle();
  }
}

/// Unmounts the tree and lets short-lived resize/debounce timers fire so the
/// framework does not report a pending timer after the test.
Future<void> disposeTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => RustLib.initMock(api: _FakeApi()));
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
  });

  testWidgets('focus mode and rotation keep the pane, draft and selection', (
    tester,
  ) async {
    final previousCompose = pluginSettings.showComposeBar;
    pluginSettings.showComposeBar = true;
    addTearDown(() => pluginSettings.showComposeBar = previousCompose);

    await withPlatform(TargetPlatform.iOS, () async {
      await pumpWorkspace(tester, size: const Size(402, 874));
      expect(find.byType(TerminalPane), findsOneWidget);
      final stateBefore = tester.state(find.byType(TerminalPane));

      final composeField = find.descendant(
        of: find.byKey(const ValueKey('terminal-compose-bar')),
        matching: find.byType(TextField),
      );
      expect(composeField, findsOneWidget);
      await tester.enterText(composeField, 'draft');

      await tester.tap(find.byTooltip('进入聚焦模式'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        identical(stateBefore, tester.state(find.byType(TerminalPane))),
        isTrue,
      );
      expect(tester.widget<TextField>(composeField).controller!.text, 'draft');

      await tester.tap(find.byTooltip('退出聚焦模式'));
      await tester.pumpAndSettle();
      expect(
        identical(stateBefore, tester.state(find.byType(TerminalPane))),
        isTrue,
      );
      expect(tester.widget<TextField>(composeField).controller!.text, 'draft');

      // Rotating must not spawn a second terminal or clear the draft.
      tester.view.physicalSize = const Size(874, 402);
      await tester.pumpAndSettle();
      expect(
        identical(stateBefore, tester.state(find.byType(TerminalPane))),
        isTrue,
      );
      expect(tester.widget<TextField>(composeField).controller!.text, 'draft');
      expect(find.byType(TerminalView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTree(tester);
    });
  });

  testWidgets(
    'landscape phone uses the host drawer instead of an inline tree',
    (tester) async {
      await withPlatform(TargetPlatform.iOS, () async {
        await pumpWorkspace(tester, size: const Size(874, 402));
        // No permanent host column and no collapsed strip.
        expect(find.byType(HostsPage), findsNothing);
        expect(find.byTooltip('展开主机列表'), findsNothing);
        expect(find.byTooltip('主机管理'), findsOneWidget);
        await tester.tap(find.byTooltip('主机管理'));
        await tester.pumpAndSettle();
        expect(find.byType(HostsPage), findsOneWidget);
        expect(find.byType(Drawer), findsOneWidget);
        expect(tester.getSize(find.byType(Drawer)).width, 292);
        expect(tester.takeException(), isNull);
        // The drawer closes and the second row keeps the panel switches.
        await tester.tapAt(const Offset(860, 200));
        await tester.pumpAndSettle();
        expect(find.byTooltip('打开文件面板'), findsOneWidget);
        expect(find.byTooltip('侧边栏'), findsOneWidget);
        await tester.tap(find.byTooltip('侧边栏'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('right-sidebar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('side-panel-hide-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('right-sidebar')), findsNothing);
        expect(tester.takeException(), isNull);
        await disposeTree(tester);
      });
    },
  );

  testWidgets('phone terminal margins are tighter than desktop', (
    tester,
  ) async {
    await withPlatform(TargetPlatform.iOS, () async {
      await pumpWorkspace(tester, size: const Size(402, 874));
      final phonePadding = tester
          .widget<TerminalView>(find.byType(TerminalView))
          .padding!;
      expect(phonePadding.left, 6);
      expect(phonePadding.top, 6);
      expect(phonePadding.bottom, 6);
      await disposeTree(tester);
    });
  });

  testWidgets('desktop terminal keeps its margins', (tester) async {
    await pumpWorkspace(tester, size: const Size(1200, 800));
    final desktopPadding = tester
        .widget<TerminalView>(find.byType(TerminalView))
        .padding!;
    expect(desktopPadding.left, 12);
    expect(desktopPadding.top, 12);
    await disposeTree(tester);
  });

  testWidgets('pane file button closes the panel it opened', (tester) async {
    await pumpWorkspace(tester, size: const Size(1200, 800));
    await tester.tap(find.byTooltip('打开文件面板'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('right-sidebar')), findsOneWidget);
    // A side-by-side panel keeps the terminal on screen and focusable.
    expect(find.byType(TerminalView), findsOneWidget);
    final paneButton = find.descendant(
      of: find.byType(TerminalPane),
      matching: find.byTooltip('收起文件面板'),
    );
    expect(paneButton, findsOneWidget);
    await tester.tap(paneButton);
    await tester.pumpAndSettle();
    expect(find.byTooltip('打开文件面板'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await disposeTree(tester);
  });

  testWidgets('landscape phone moves the shortcut keys into the second row', (
    tester,
  ) async {
    await withPlatform(TargetPlatform.iOS, () async {
      await pumpWorkspace(tester, size: const Size(874, 402));
      expect(find.text('Esc'), findsOneWidget);
      expect(find.text('Ctrl-C'), findsOneWidget);
      expect(find.byType(TerminalView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTree(tester);
    });
  });

  testWidgets('ten focus and panel cycles keep one pane and one draft', (
    tester,
  ) async {
    final previousCompose = pluginSettings.showComposeBar;
    pluginSettings.showComposeBar = true;
    addTearDown(() => pluginSettings.showComposeBar = previousCompose);

    await withPlatform(TargetPlatform.iOS, () async {
      await pumpWorkspace(tester, size: const Size(402, 874));
      final stateBefore = tester.state(find.byType(TerminalPane));
      final composeField = find.descendant(
        of: find.byKey(const ValueKey('terminal-compose-bar')),
        matching: find.byType(TextField),
      );
      await tester.enterText(composeField, 'draft');

      for (var i = 0; i < 10; i++) {
        await tester.tap(find.byTooltip('进入聚焦模式'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('退出聚焦模式'));
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < 10; i++) {
        await tester.tap(find.byTooltip('侧边栏'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('right-sidebar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('side-panel-hide-button')));
        await tester.pumpAndSettle();
      }

      expect(
        identical(stateBefore, tester.state(find.byType(TerminalPane))),
        isTrue,
      );
      expect(tester.widget<TextField>(composeField).controller!.text, 'draft');
      expect(find.byType(TerminalView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTree(tester);
    });
  });
}
