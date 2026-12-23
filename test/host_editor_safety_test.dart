import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/deep_links.dart';
import 'package:wterm/app/host_store.dart';
import 'package:wterm/app/identity_store.dart';
import 'package:wterm/app/proxy_store.dart';
import 'package:wterm/app/workspace.dart';
import 'package:wterm/features/host_editor.dart';
import 'package:wterm/features/hosts_page.dart';
import 'package:wterm/main.dart';
import 'package:wterm/src/rust/frb_generated.dart';

class _FakeApi implements RustLibApi {
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

class MemoryIdentityStore implements HostStore, IdentityStore {
  List<HostProfile> rows = [];
  final List<SavedIdentity> saved = [];
  final List<HostProfile?> baselines = [];
  int saves = 0;

  @override
  Future<List<HostProfile>> read() async => [...rows];

  @override
  Future<void> write(List<HostProfile> next) async => rows = [...next];

  @override
  Future<List<SavedIdentity>> identities() async => [...saved];

  @override
  Future<String> saveIdentity(IdentityDraft draft) async {
    final id = 'identity-${saved.length + 1}';
    saved.add(
      SavedIdentity(
        id: id,
        name: draft.name,
        username: draft.username,
        kind: draft.kind,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteIdentity(String id) async {}

  @override
  Future<HostProfile> saveHost(
    HostProfile profile,
    IdentityDraft? draft, {
    HostProfile? baseline,
  }) async {
    saves++;
    baselines.add(baseline);
    var next = profile;
    if (draft != null) {
      final id = await saveIdentity(draft);
      next = HostProfile(
        id: profile.id,
        name: profile.name,
        host: profile.host,
        port: profile.port,
        username: profile.username,
        group: profile.group,
        tags: profile.tags,
        favorite: profile.favorite,
        identityId: id,
        jumpHostIds: profile.jumpHostIds,
        startupCommand: profile.startupCommand,
        environment: profile.environment,
        wiki: profile.wiki,
        icon: profile.icon,
      );
    }
    rows = [...rows.where((host) => host.id != next.id), next];
    return next;
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class FakeProxy implements ConnectionProxyStore {
  int binds = 0;
  final List<String> boundHosts = [];
  bool failNext = true;

  @override
  Future<void> setHostProxyBinding(String hostId, String binding) async {
    binds++;
    boundHosts.add(hostId);
    if (failNext) {
      failNext = false;
      throw StateError('代理不可达');
    }
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

Future<void> openEditor(
  WidgetTester tester,
  Widget editor, {
  required String buttonLabel,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => editor,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

Finder passwordField() => find.byType(TextFormField).at(8);

Finder fieldAt(int index) => find.byType(TextFormField).at(index);

Future<void> fillNewHost(WidgetTester tester) async {
  await tester.enterText(fieldAt(0), 'Demo');
  await tester.enterText(fieldAt(1), 'demo.invalid');
  await tester.enterText(fieldAt(2), '22');
  await tester.enterText(fieldAt(3), 'demo');
  await tester.enterText(passwordField(), 'first-secret');
  await tester.pump();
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

  testWidgets('D1 深链接预填以新建语义打开身份编辑器', (tester) async {
    final store = MemoryIdentityStore();
    await tester.pumpWidget(WTermApp(home: Workspace(hostStore: store)));
    await tester.pumpAndSettle();
    pendingDeepLink.value = Uri.parse(
      'wterm://connect?host=demo.invalid&username=demo',
    );
    await tester.pumpAndSettle();
    final editor = tester.widget<HostEditor>(find.byType(HostEditor));
    expect(editor.startsAsNew, isTrue);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, '取消'),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.saves, 0);
    expect(store.rows, isEmpty);
    expect(store.saved, isEmpty);
  });

  testWidgets('D1 链接首次保存不携带编辑基线并创建一台主机一份身份', (
    tester,
  ) async {
    final store = MemoryIdentityStore();
    final profile = hostProfileFromDeepLink(
      Uri.parse('wterm://connect?host=demo.invalid&username=demo'),
    );
    expect(profile, isNotNull);
    await openEditor(
      tester,
      HostEditor(
        profile: profile,
        credentials: store,
        startsAsNew: true,
      ),
      buttonLabel: '打开',
    );
    await tester.enterText(passwordField(), 'first-secret');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(store.saves, 1);
    expect(store.baselines.single, isNull);
    expect(store.rows, hasLength(1));
    expect(store.saved, hasLength(1));
    expect(store.rows.single.identityId, store.saved.single.id);
    expect(find.byType(HostEditor), findsNothing);
  });

  testWidgets('D2 代理失败后只重试绑定且不丢失已保存结果', (tester) async {
    final store = MemoryIdentityStore();
    final proxy = FakeProxy();
    await openEditor(
      tester,
      HostEditor(credentials: store, proxies: proxy),
      buttonLabel: '打开',
    );
    await fillNewHost(tester);
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    // Host and identity were committed; only the proxy binding failed.
    expect(store.saves, 1);
    expect(store.saved, hasLength(1));
    expect(proxy.binds, 1);
    expect(find.textContaining('表单已冻结'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '重试代理绑定'), findsOneWidget);
    expect(tester.widget<TextFormField>(fieldAt(0)).enabled, isFalse);
    expect(tester.widget<TextFormField>(passwordField()).enabled, isFalse);
    expect(tester.widget<TextFormField>(passwordField()).controller!.text, '');

    await tester.tap(find.widgetWithText(FilledButton, '重试代理绑定'));
    await tester.pumpAndSettle();

    expect(store.saves, 1);
    expect(store.baselines.single, isNull);
    expect(store.saved, hasLength(1));
    expect(proxy.binds, 2);
    expect(proxy.boundHosts.toSet(), hasLength(1));
    expect(proxy.boundHosts.toSet().single, store.rows.single.id);
    expect(find.byType(HostEditor), findsNothing);
  });

  testWidgets('主机单击与双击共用可注入时钟', (tester) async {
    var now = DateTime(2026);
    final store = MemoryIdentityStore()
      ..rows = [
        HostProfile(
          id: 'a',
          name: 'Alpha',
          host: 'a.example',
          username: 'demo',
        ),
        HostProfile(
          id: 'b',
          name: 'Beta',
          host: 'b.example',
          username: 'demo',
        ),
      ];
    final connected = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: HostsPage(
              store: store,
              clock: () => now,
              onConnect: (host) => connected.add(host.id),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alpha'));
    now = now.add(const Duration(milliseconds: 400));
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(connected, isEmpty, reason: '超过阈值应只选中');

    now = now.add(const Duration(milliseconds: 100));
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(connected, ['a'], reason: '阈值内第二次点击连接');

    now = now.add(const Duration(milliseconds: 50));
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(connected, ['a'], reason: '切换主机不应触发连接');
  });
}
