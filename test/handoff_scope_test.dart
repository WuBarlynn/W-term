import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/download_batch.dart';
import 'package:wterm/app/deep_links.dart';
import 'package:wterm/app/host_store.dart';
import 'package:wterm/app/identity_store.dart';
import 'package:wterm/app/transfer_cancel.dart';
import 'package:wterm/app/upload_batch.dart';
import 'package:wterm/app/workspace.dart';
import 'package:wterm/features/connect_dialog.dart';
import 'package:wterm/features/files_pane.dart';
import 'package:wterm/features/hosts_page.dart';
import 'package:wterm/main.dart';
import 'package:wterm/src/rust/api/client.dart';
import 'package:wterm/src/rust/frb_generated.dart';

HostProfile host(String id) =>
    HostProfile(id: id, name: id, host: '$id.example', username: 'demo');

class MemoryHosts implements HostStore, IdentityStore {
  List<HostProfile> rows = ['web-1', 'db', 'web-2'].map(host).toList();
  int saves = 0;
  @override
  Future<List<HostProfile>> read() async => [...rows];
  @override
  Future<void> write(List<HostProfile> next) async {
    rows = [...next];
  }

  @override
  Future<HostProfile> saveHost(
    HostProfile profile,
    IdentityDraft? draft, {
    HostProfile? baseline,
  }) async {
    saves++;
    throw StateError('模拟存储已拦截保存请求');
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class FakeApi implements RustLibApi {
  @override
  Future<DirectoryListing> crateApiClientListDirectory({
    required String connectionId,
    required String path,
  }) async {
    final dir = path == '.' ? '/home/demo' : path;
    return DirectoryListing(
      path: dir,
      entries: [
        for (final name in ['main.dart', 'one.txt', 'two.txt'])
          RemoteEntry(
            name: name,
            path: '$dir/$name',
            isDirectory: false,
            isSymlink: false,
            size: 10,
          ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    // Detached in-memory sessions call disconnect on dispose.
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

Future<void> showFiles(WidgetTester t, String? cwd) async {
  await t.pumpWidget(
    WTermApp(
      home: Scaffold(
        body: FilesPane(
          connectionId: 'mock',
          followedPath: cwd,
          onCollapse: () {},
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => RustLib.initMock(api: FakeApi()));
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
  });

  testWidgets('A1 临时连接不保存', (t) async {
    final store = MemoryHosts();
    await t.pumpWidget(WTermApp(home: Workspace(hostStore: store)));
    await t.pumpAndSettle();
    final dynamic workspace = t.state(find.byType(Workspace));
    final pending = workspace.sidebarAction('temporary', false);
    await t.pumpAndSettle();
    final persist = t
        .widget<ConnectDialog>(find.byType(ConnectDialog))
        .persistCredentials;
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), 'demo.example');
    await t.enterText(fields.at(2), 'demo');
    await t.enterText(fields.at(3), 'fixture-only');
    await t.tap(
      find
          .descendant(
            of: find.byType(ConnectDialog),
            matching: find.byType(FilledButton),
          )
          .last,
    );
    await t.pumpAndSettle();
    await pending;
    expect([persist, store.saves], [false, 0]);
  });

  testWidgets('A2 Shift 范围只含可见主机且侧栏无溢出', (t) async {
    await t.pumpWidget(
      WTermApp(
        home: Scaffold(
          body: SizedBox(
            width: 256,
            child: HostsPage(
              store: MemoryHosts(),
              embedded: true,
              onBatchConnect: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'web');
    await t.pumpAndSettle();
    await t.tap(find.text('web-1'));
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await t.tap(find.text('web-2'));
    } finally {
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    await t.pump();
    final overflow = t.takeException();
    final page = t.state<HostsPageState>(find.byType(HostsPage));
    expect(page.selectedIds, {'web-1', 'web-2'}, reason: '布局异常 $overflow');
    expect(overflow, isNull);
  });

  testWidgets('A3 收藏旧行不覆盖外部新增主机', (t) async {
    final store = MemoryHosts();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HostsPage(store: store)),
      ),
    );
    await t.pumpAndSettle();
    store.rows.add(host('new'));
    await t.tap(find.byTooltip('主机操作：web-1'));
    await t.pumpAndSettle();
    await t.tap(find.text('收藏主机'));
    await t.pumpAndSettle();
    expect(store.rows.map((h) => h.id), contains('new'));
    expect(store.rows.singleWhere((h) => h.id == 'web-1').favorite, isTrue);
  });

  test('A5 取消上传不改变下载', () async {
    final up = UploadBatch('/u', ['one']);
    final down = DownloadBatch('/d', [DownloadItem('two', '/two')]);
    uploadQueue.begin(up);
    downloadQueue.begin(down);
    addTearDown(() {
      uploadQueue.finish();
      downloadQueue.finish();
    });
    await cancelActiveTransfers(uploadBatch: up);
    expect([up.cancelRequested, down.cancelRequested], [true, false]);
  });

  testWidgets('B3 停止跟随后忽略首个迟到的目录', (t) async {
    await showFiles(t, null);
    await t.tap(find.byTooltip('停止跟随终端目录'));
    await t.pumpAndSettle();
    await showFiles(t, '/var/log');
    final s = t.state<FilesPaneState>(find.byType(FilesPane));
    expect([s.follow, s.listing?.path], [false, '/home/demo']);
  });

  testWidgets('B4 筛选后选区等于可下载的可见项', (t) async {
    await showFiles(t, '/home/demo');
    await t.tap(find.byTooltip('多选文件'));
    await t.pumpAndSettle();
    await t.tap(find.text('全选'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'main.dart');
    await t.pumpAndSettle();
    final s = t.state<FilesPaneState>(find.byType(FilesPane));
    expect(s.selected, {'/home/demo/main.dart'});
  });

  testWidgets('R1 确认期间新增会话会中止本次广播', (t) async {
    final store = MemoryHosts()..rows = [];
    await t.pumpWidget(WTermApp(home: Workspace(hostStore: store)));
    await t.pumpAndSettle();
    final dynamic workspace = t.state(find.byType(Workspace));
    workspace.debugAddSession();
    workspace.debugAddSession();
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('广播输入').last);
    await t.pumpAndSettle();
    await t.tap(find.text('全部已连接会话'));
    await t.pumpAndSettle();
    expect(find.textContaining('向全部 2 台已连接会话广播输入'), findsOneWidget);

    // A third session appears while the confirmation dialog is still open.
    workspace.debugAddSession();
    await t.pumpAndSettle();
    await t.tap(find.text('开始广播'));
    await t.pumpAndSettle();

    expect(find.textContaining('已连接会话在确认期间发生变化'), findsOneWidget);
    expect(find.byTooltip('停止广播'), findsNothing);

    // Retrying with a stable set starts the broadcast.
    await t.tap(find.byTooltip('广播输入').last);
    await t.pumpAndSettle();
    await t.tap(find.text('全部已连接会话'));
    await t.pumpAndSettle();
    expect(find.textContaining('向全部 3 台已连接会话广播输入'), findsOneWidget);
    await t.tap(find.text('开始广播'));
    await t.pumpAndSettle();
    expect(find.byTooltip('停止广播'), findsOneWidget);
  });

  testWidgets('R3 深链接预填不被当成已删除主机', (t) async {
    final store = KeychainHostStore();
    await t.pumpWidget(WTermApp(home: Workspace(hostStore: store)));
    await t.pumpAndSettle();
    pendingDeepLink.value = Uri.parse(
      'wterm://connect?host=demo.invalid&username=demo',
    );
    await t.pumpAndSettle();
    expect(find.byType(ConnectDialog), findsOneWidget);
    expect(find.textContaining('已被删除'), findsNothing);
    await t.tap(
      find.descendant(
        of: find.byType(ConnectDialog),
        matching: find.widgetWithText(TextButton, '取消'),
      ),
    );
    await t.pumpAndSettle();
    expect(await store.read(), isEmpty);
    expect(find.byType(ConnectDialog), findsNothing);
  });
}
