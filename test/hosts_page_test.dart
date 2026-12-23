import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/host_store.dart';
import 'package:wterm/app/identity_store.dart';
import 'package:wterm/features/hosts_page.dart';
import 'package:wterm/features/connect_dialog.dart';

class MemoryHosts implements HostStore {
  List<HostProfile> hosts = [];
  bool failWrite = false, failRead = false;
  @override
  Future<List<HostProfile>> read() async {
    if (failRead) throw const FormatException('corrupt');
    return [...hosts];
  }

  @override
  Future<void> write(List<HostProfile> next) async {
    if (failWrite) throw StateError('locked');
    hosts = [...next];
  }
}

class FolderHosts extends MemoryHosts
    implements FolderStore, FolderTreeStore, FolderMoveStore {
  List<String> folders = [];

  @override
  Future<List<String>> readFolders() async => [...folders];
  @override
  Future<void> writeFolders(List<String> next) async => folders = [...next];
  @override
  Future<List<String>> addFolder(String path) async {
    if (!folders.contains(path)) folders = [...folders, path];
    return [...folders];
  }
  @override
  Future<String> renameFolder(String path, String name) async => path;
  @override
  Future<void> deleteFolder(String path, {bool deleteHosts = false}) async {}
  @override
  Future<String> moveFolder(String source, String target) async {
    final leaf = source.split('/').last;
    final destination = '$target/$leaf';
    folders = [
      for (final folder in folders)
        folder == source || folder.startsWith('$source/')
            ? '$destination${folder.substring(source.length)}'
            : folder,
    ];
    hosts = [
      for (final host in hosts)
        host.group == source || host.group.startsWith('$source/')
            ? HostProfile.fromJson({
                ...host.toJson(),
                'group': '$destination${host.group.substring(source.length)}',
              })
            : host,
    ];
    return destination;
  }
}

void main() {
  testWidgets(
    'phone adds, searches, favorites, edits and deletes a persisted host',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MemoryHosts();
      await tester.pumpWidget(MaterialApp(home: HostsPage(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加主机'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      for (final entry in {
        0: 'Production',
        1: 'example.com',
        2: '2222',
        3: 'alice',
        4: 'Work',
        5: 'api， api, linux',
      }.entries) {
        await tester.enterText(fields.at(entry.key), entry.value);
      }
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(store.hosts.single.tags, ['api', 'linux']);
      await tester.tap(find.byTooltip('主机操作：Production'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收藏主机'));
      await tester.pumpAndSettle();
      expect(store.hosts.single.favorite, isTrue);
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的主机'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'API');
      await tester.pumpAndSettle();
      expect(find.text('Production'), findsOneWidget);
      await tester.tap(find.byTooltip('主机操作：Production'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      final oldId = store.hosts.single.id;
      await tester.enterText(find.byType(TextFormField).first, 'Renamed');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(store.hosts.single.id, oldId);
      expect(store.hosts.single.favorite, isTrue);
      await tester.tap(find.byTooltip('主机操作：Renamed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(store.hosts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('host rows stay compact for dense lists', (tester) async {
    final store = MemoryHosts()
      ..hosts = [
        for (var i = 0; i < 20; i++)
          HostProfile(
            id: 'h$i',
            name: 'Server $i',
            host: 'host$i.example.com',
            username: 'alice',
          ),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 256,
            height: 620,
            child: HostsPage(store: store, embedded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rowFinder = find.byKey(const ValueKey('host-row-h0'));
    final row = tester.getSize(rowFinder);
    expect(row.height, lessThanOrEqualTo(40));
    final tile = tester.widget<ListTile>(
      find.descendant(of: rowFinder, matching: find.byType(ListTile)).first,
    );
    expect(tile.horizontalTitleGap, 10);
    expect(tile.titleAlignment, ListTileTitleAlignment.center);
    final search = tester.getSize(find.byType(TextField));
    expect(search.height, lessThanOrEqualTo(36));
    expect(find.text('20 台主机'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('folder dragging is desktop-only', (tester) async {
    final store = MemoryHosts()
      ..hosts = [
        HostProfile(
          id: 'drag',
          name: 'Drag target',
          host: 'example.com',
          username: 'alice',
          group: 'Production',
        ),
      ];
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 256,
            height: 600,
            child: HostsPage(store: store, embedded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Draggable<String>), findsNothing);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 256,
            height: 600,
            child: HostsPage(
              key: const ValueKey('mac-hosts'),
              store: store,
              embedded: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Draggable<String>), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'failed mutation retains visible data; failed read disables writes',
    (tester) async {
      final store = MemoryHosts()
        ..hosts = [
          HostProfile(id: 'a', name: 'A', host: 'host', username: 'user'),
        ]
        ..failWrite = true;
      await tester.pumpWidget(MaterialApp(home: HostsPage(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('主机操作：A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收藏主机'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('主机操作：A'), findsOneWidget);
      expect(store.hosts.single.favorite, isFalse);
      expect(find.textContaining('保存失败'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      store.failRead = true;
      await tester.pumpWidget(MaterialApp(home: HostsPage(store: store)));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == '添加主机',
              ),
            )
            .onPressed,
        isNull,
      );
    },
  );
  testWidgets('folder moves reject self-descendants and update the subtree', (
    tester,
  ) async {
    final store = FolderHosts()
      ..folders = ['A', 'A/B', 'AB', 'C', 'A/B/C']
      ..hosts = [
        HostProfile(
          id: 'nested',
          name: 'Nested',
          host: 'example.com',
          username: 'alice',
          group: 'A/B/C',
        ),
      ];
    await tester.pumpWidget(MaterialApp(home: HostsPage(store: store)));
    await tester.pumpAndSettle();
    final page = tester.state<HostsPageState>(find.byType(HostsPage));
    await page.moveFolder('A', 'A/B');
    await tester.pumpAndSettle();
    expect(store.folders, contains('A/B'));
    expect(page.error, isNull);
    await page.moveFolder('A/B/C', 'A/B');
    await tester.pumpAndSettle();
    expect(store.folders, contains('A/B/C'));
    await page.moveFolder('A/B', 'C');
    await tester.pumpAndSettle();
    expect(store.folders, isNot(contains('A/B')));
    expect(store.folders, contains('C/B'));
    expect(store.folders, contains('C/B/C'));
    expect(store.hosts.single.group, 'C/B/C');
    await page.moveFolder('AB', 'C');
    await tester.pumpAndSettle();
    expect(store.folders, contains('C/AB'));
  });

  testWidgets('saved profile prefills endpoint while credentials stay empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectDialog(
            profile: HostProfile(
              id: 'a',
              name: 'A',
              host: 'example.com',
              port: 2222,
              username: 'alice',
            ),
          ),
        ),
      ),
    );
    final values = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .map((f) => f.controller!.text)
        .toList();
    expect(values, ['example.com', '2222', 'alice', '']);
  });
}
