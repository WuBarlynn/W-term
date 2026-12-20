import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/host_store.dart';
import 'package:wterm/app/workspace.dart';
import 'package:wterm/app/snippet_store.dart';
import 'package:wterm/app/identity_store.dart';
import 'package:wterm/app/sync_store.dart';
import 'package:wterm/app/proxy_store.dart';
import 'package:wterm/src/rust/api/proxy.dart';
import 'package:wterm/features/connect_dialog.dart';
import 'package:wterm/features/hosts_page.dart';
import 'package:wterm/features/proxy_dialog.dart';
import 'package:wterm/features/sync_dialog.dart';

class FullSidebarStore extends OfflineSnippetStore
    implements
        IdentityStore,
        SyncStore,
        VaultMaintenance,
        ConnectionProxyStore {
  @override
  Future<ProxySettings> proxySettings() async => const ProxySettings(
    mode: 'direct',
    host: '',
    port: 1080,
    authenticate: false,
    username: '',
    passwordSaved: false,
  );
  @override
  Future<List<ProxyProfile>> proxyProfiles() async => [];
  @override
  Future<String> hostProxyBinding(String hostId) async => '';
  SyncProfile syncProfile = const SyncProfile();
  int syncRuns = 0;
  Completer<String>? syncOperation;
  @override
  Future<SyncProfile> syncSettings() async => syncProfile;
  @override
  Future<SyncReview?> syncConflicts() async => null;
  @override
  Future<String> runSync() async {
    syncRuns++;
    if (syncOperation != null) return syncOperation!.future;
    return '同步完成';
  }

  @override
  Future<void> cancelSync() async {
    syncOperation?.completeError(StateError('同步已取消'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class OfflineSnippetStore extends KeychainHostStore implements SnippetStore {
  @override
  Future<List<CommandSnippet>> readSnippets() async => [
    const CommandSnippet('1', 'Offline command', 'uptime'),
  ];
  @override
  Future<void> saveSnippet(
    String id,
    String name,
    String command, {
    List<String> tags = const [],
  }) async {}
  @override
  Future<void> deleteSnippet(String id) async {}
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('macOS session bar uses the top edge', (tester) async {
    if (!Platform.isMacOS) return;
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: Workspace(hostStore: OfflineSnippetStore())),
    );
    await tester.pumpAndSettle();
    final bar = find.byKey(const ValueKey('session-bar'));
    expect(bar, findsOneWidget);
    expect(tester.getTopLeft(bar).dy, lessThan(1));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'full sidebar remains scrollable in landscape and opens proxy settings',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(hostStore: FullSidebarStore(), onLock: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('设置'));
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.text('设置'), findsWidgets);
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings-nav-连接与文件')),
      );
      await tester.tap(find.byKey(const ValueKey('settings-nav-连接与文件')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-entry-proxy')));
      await tester.pumpAndSettle();
      expect(find.byType(ProxyDialog), findsOneWidget);
      expect(find.text('直接连接'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 1000.0]) {
    testWidgets('offline snippet sidebar works at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(home: Workspace(hostStore: OfflineSnippetStore())),
      );
      await tester.pumpAndSettle();
      if (width < 600) {
        await tester.tap(find.byTooltip('主机管理'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byTooltip('设置'));
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.text('设置'), findsWidgets);
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings-nav-连接与文件')),
      );
      await tester.tap(find.byKey(const ValueKey('settings-nav-连接与文件')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-entry-snippets')));
      await tester.pumpAndSettle();
      expect(find.text('Offline command'), findsOneWidget);
      await tester.tap(find.text('Offline command'));
      await tester.pumpAndSettle();
      expect(find.text('编辑片段'), findsOneWidget);
      expect(find.text('插入，不执行'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'desktop embeds folders at left and a compact session strip at right',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = KeychainHostStore();
      await store.write([
        HostProfile(
          id: 'a',
          name: 'API Server',
          host: 'example.com',
          username: 'alice',
          group: 'Production',
          tags: ['api'],
        ),
      ]);
      await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
      await tester.pumpAndSettle();
      final sidebar = find.byType(HostsPage);
      expect(find.text('Production'), findsOneWidget);
      expect(
        find.descendant(of: sidebar, matching: find.text('API Server')),
        findsNothing,
      );
      expect(find.text('API Server'), findsOneWidget);
      final strip = find.byKey(const ValueKey('session-bar'));
      expect(tester.getSize(strip).height, 36);
      expect(tester.getTopLeft(strip).dx, greaterThanOrEqualTo(256));
      await tester.tap(find.text('Production'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: sidebar, matching: find.text('API Server')),
        findsOneWidget,
      );
      expect(find.text('API Server'), findsNWidgets(2));
      expect(
        tester
            .getTopLeft(
              find.descendant(of: sidebar, matching: find.text('API Server')),
            )
            .dx,
        lessThan(256),
      );
      await tester.tap(find.text('Production'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: sidebar, matching: find.text('API Server')),
        findsNothing,
      );
      expect(find.text('API Server'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'api');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: sidebar, matching: find.text('API Server')),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('新建文件夹'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Personal');
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();
      expect(await KeychainHostStore().readFolders(), ['Personal']);
      expect(find.text('Personal'), findsOneWidget);
      await tester.tap(find.byTooltip('文件夹操作：Personal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加主机'));
      await tester.pumpAndSettle();
      final fields = tester
          .widgetList<TextFormField>(find.byType(TextFormField))
          .toList();
      expect(fields[4].controller!.text, 'Personal');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'phone opens host drawer and selecting a host opens credentials',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = KeychainHostStore();
      await store.write([
        HostProfile(
          id: 'a',
          name: 'Home',
          host: 'example.com',
          username: 'alice',
        ),
      ]);
      await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      await tester.tap(find.text('选择已有主机'));
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      final drawerHome = find.descendant(
        of: drawer,
        matching: find.text('Home'),
      );
      expect(drawerHome, findsOneWidget);
      await tester.tap(drawerHome);
      await tester.pump();
      expect(find.byType(ConnectDialog), findsNothing);
      final hostsPage = tester.state<HostsPageState>(
        find.descendant(of: drawer, matching: find.byType(HostsPage)),
      );
      expect(hostsPage.selectedHostId, 'a');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      await tester.tap(drawerHome);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(drawerHome);
      await tester.pumpAndSettle();
      expect(find.byType(ConnectDialog), findsOneWidget);
      expect(find.text('连接 Home'), findsOneWidget);
      expect(
        tester
            .widgetList<TextFormField>(find.byType(TextFormField))
            .map((f) => f.controller!.text),
        ['example.com', '22', 'alice', ''],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('phone drawer follows an edge swipe and keeps animation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = KeychainHostStore();
    await store.write([
      HostProfile(
        id: 'a',
        name: 'Swipe Host',
        host: 'example.com',
        username: 'alice',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    expect(find.text('Swipe Host'), findsOneWidget);
    await tester.dragFrom(const Offset(2, 320), const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Swipe Host'),
      ),
      findsOneWidget,
    );
    final drawer = tester.getTopLeft(find.byType(Drawer));
    expect(drawer.dx, 0);
    await tester.tapAt(const Offset(360, 320));
    await tester.pumpAndSettle();
    expect(find.text('Swipe Host'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Swipe Host'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop sidebar collapses to a rail and expands', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = FullSidebarStore();
    await store.write([
      HostProfile(
        id: 'a',
        name: 'API Server',
        host: 'example.com',
        username: 'alice',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    expect(find.text('API Server'), findsNWidgets(2));
    await tester.tap(find.byTooltip('收起主机列表'));
    await tester.pumpAndSettle();
    expect(find.text('API Server'), findsOneWidget);
    expect(find.byTooltip('展开主机列表'), findsOneWidget);
    expect(find.byKey(const ValueKey('sidebar-sync-button')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sidebar-settings-button')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('展开主机列表'));
    await tester.pumpAndSettle();
    expect(find.text('API Server'), findsNWidgets(2));
  });

  testWidgets('collapsing the sidebar keeps folder expansion state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = KeychainHostStore();
    await store.write([
      HostProfile(
        id: 'a',
        name: 'Expanded Host',
        host: 'example.com',
        username: 'alice',
        group: 'Prod',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    final sidebar = find.byType(HostsPage);
    expect(
      find.descendant(of: sidebar, matching: find.text('Expanded Host')),
      findsNothing,
    );
    await tester.tap(find.text('Prod'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sidebar, matching: find.text('Expanded Host')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('收起主机列表'));
    await tester.pumpAndSettle();
    expect(find.byType(HostsPage), findsNothing);
    await tester.tap(find.byTooltip('展开主机列表'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(HostsPage),
        matching: find.text('Expanded Host'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'sync status button sits beside settings and opens the status popover',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(hostStore: FullSidebarStore(), onLock: () {}),
        ),
      );
      await tester.pumpAndSettle();
      final syncButton = find.byKey(const ValueKey('sidebar-sync-button'));
      final settingsButton = find.byKey(
        const ValueKey('sidebar-settings-button'),
      );
      expect(syncButton, findsOneWidget);
      expect(settingsButton, findsOneWidget);
      expect(
        (tester.getCenter(syncButton).dy - tester.getCenter(settingsButton).dy)
            .abs(),
        lessThan(1),
      );
      expect(
        tester.getCenter(syncButton).dx,
        lessThan(tester.getCenter(settingsButton).dx),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('session-bar')),
          matching: syncButton,
        ),
        findsNothing,
      );
      await tester.tap(syncButton);
      await tester.pumpAndSettle();
      final popover = find.byKey(const ValueKey('sync-status-popover'));
      expect(popover, findsOneWidget);
      final buttonRect = tester.getRect(syncButton);
      final popoverRect = tester.getRect(popover);
      expect((buttonRect.top - popoverRect.bottom).abs(), lessThan(12));
      expect((buttonRect.left - popoverRect.left).abs(), lessThan(12));
      expect(find.text('GitHub 同步未配置'), findsWidgets);
      expect(find.byType(SyncDialog), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sync-popover-primary')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-status-popover')), findsNothing);
      expect(find.byType(SyncDialog), findsNothing);
      expect(find.byKey(const ValueKey('settings-entry-sync')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-entry-sync')));
      await tester.pumpAndSettle();
      expect(find.byType(SyncDialog), findsOneWidget);
      expect(find.text('GitHub 同步设置'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sync continues in background after closing popover and notifies result',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = FullSidebarStore()
        ..syncProfile = const SyncProfile(
          configured: true,
          tokenSaved: true,
          initialized: true,
          recoveryConfirmed: true,
          owner: 'fixture',
          repository: 'vault',
        )
        ..syncOperation = Completer<String>();
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(hostStore: store, onLock: () {}),
        ),
      );
      await tester.pumpAndSettle();
      final syncButton = find.byKey(const ValueKey('sidebar-sync-button'));
      await tester.tap(syncButton);
      await tester.pumpAndSettle();
      expect(find.text('fixture/vault'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sync-popover-primary')));
      await tester.pump();
      expect(store.syncRuns, 1);
      expect(find.text('正在后台同步…'), findsOneWidget);
      expect(find.text('取消操作'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('sync-status-popover')), findsNothing);
      expect(store.syncRuns, 1);
      store.syncOperation!.complete('同步完成');
      await tester.pumpAndSettle();
      expect(find.text('同步完成'), findsOneWidget);
      expect(find.text('查看'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('favorite hosts appear in the session bar menu', (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = KeychainHostStore();
    await store.write([
      HostProfile(
        id: 'fav',
        name: 'Prod Web',
        host: 'example.com',
        username: 'alice',
        favorite: true,
      ),
      HostProfile(
        id: 'plain',
        name: 'Staging',
        host: 'staging.example.com',
        username: 'alice',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('favorites-menu'));
    expect(menu, findsOneWidget);
    final star = find.descendant(
      of: menu,
      matching: find.byIcon(Icons.star_outline),
    );
    expect(star, findsOneWidget);
    final add = find.descendant(
      of: find.byTooltip('新建连接'),
      matching: find.byIcon(Icons.add),
    );
    expect(
      (tester.getCenter(star).dy - tester.getCenter(add).dy).abs(),
      lessThan(0.6),
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Prod Web'), findsWidgets);
  });

  testWidgets('manual focus mode button enters and exits focus mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = KeychainHostStore();
    await store.write([
      HostProfile(id: 'a', name: 'Alpha', host: 'a.example', username: 'alice'),
    ]);
    await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('进入聚焦模式'), findsOneWidget);
    expect(find.byType(HostsPage), findsOneWidget);
    await tester.tap(find.byTooltip('进入聚焦模式'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-bar')), findsNothing);
    expect(find.byType(HostsPage), findsNothing);
    expect(find.text('退出聚焦模式'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('focus-exit-button'))).dy,
      greaterThanOrEqualTo(40),
    );
    expect(find.byTooltip('退出聚焦模式（F11）'), findsOneWidget);
    await tester.tap(find.text('退出聚焦模式'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-bar')), findsOneWidget);
    expect(find.byTooltip('进入聚焦模式'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch connect requires frozen confirmation with endpoints', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = KeychainHostStore();
    final alpha = HostProfile(
      id: 'a',
      name: 'Alpha',
      host: 'a.example',
      port: 22,
      username: 'alice',
    );
    await store.write([
      alpha,
      HostProfile(
        id: 'b',
        name: 'Beta',
        host: 'b.example',
        port: 2222,
        username: 'bob',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    final sidebar = find.byType(HostsPage);
    Finder sideText(String name) =>
        find.descendant(of: sidebar, matching: find.text(name));
    await tester.tap(sideText('Alpha'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await tester.tap(sideText('Beta'));
      await tester.pump();
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    await tester.tap(
      find.descendant(
        of: sidebar,
        matching: find.widgetWithText(TextButton, '连接'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('批量连接 2 台主机？'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('alice@a.example:22'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('bob@b.example:2222'),
      ),
      findsOneWidget,
    );
    await store.write([
      alpha,
      HostProfile(
        id: 'b',
        name: 'Beta',
        host: 'b.example',
        port: 2200,
        username: 'bob',
      ),
    ]);
    await tester.tap(find.widgetWithText(FilledButton, '连接 2 台'));
    await tester.pumpAndSettle();
    expect(find.text('主机清单已变化，请重新确认'), findsOneWidget);
    expect(find.textContaining('bob@b.example:2200'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('主机清单已变化，请重新确认'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
