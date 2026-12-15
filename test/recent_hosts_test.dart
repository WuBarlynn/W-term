import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/host_store.dart';
import 'package:wterm/app/recent_hosts.dart';
import 'package:wterm/app/workspace.dart';
import 'package:wterm/main.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('recent hosts deduplicate, cap and prune without touching settings', () async {
    final store = RecentHosts(
      storage: const FlutterSecureStorage(),
      limit: 2,
    );
    await store.record('a', nowMs: 10);
    await store.record('b', nowMs: 20);
    await store.record('a', nowMs: 30);
    expect((await store.read()).map((entry) => entry.hostId), ['a', 'b']);
    await store.record('c', nowMs: 40);
    expect((await store.read()).map((entry) => entry.hostId), ['c', 'a']);
    final pruned = await store.prune({'a'});
    expect(pruned.map((entry) => entry.hostId), ['a']);
    await store.clear();
    expect(await store.read(), isEmpty);
  });

  testWidgets('home shows recent hosts, prunes stale ids and clears records', (
    tester,
  ) async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: KeychainHostStore.key,
      value: jsonEncode({
        'version': 1,
        'hosts': [
          {'id': 'a', 'name': 'Alpha', 'host': 'a.example', 'username': 'alice', 'port': 22, 'group': '', 'tags': [], 'favorite': false},
          {'id': 'b', 'name': 'Beta', 'host': 'b.example', 'username': 'bob', 'port': 22, 'group': '', 'tags': [], 'favorite': false},
        ],
      }),
    );
    await storage.write(
      key: RecentHosts.key,
      value: jsonEncode({
        'version': 1,
        'entries': [
          {'hostId': 'b', 'lastUsedMs': 200},
          {'hostId': 'missing', 'lastUsedMs': 100},
        ],
      }),
    );
    await tester.pumpWidget(
      WTermApp(
        home: Workspace(
          hostStore: KeychainHostStore(storage: storage),
          recentHosts: RecentHosts(storage: storage),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('最近使用'), findsOneWidget);
    expect(find.text('Beta'), findsNWidgets(2));
    expect(find.text('Alpha'), findsOneWidget);
    final pruned = RecentHosts(storage: storage);
    expect((await pruned.read()).map((entry) => entry.hostId), ['b']);
    await tester.tap(find.text('清除最近使用'));
    await tester.pumpAndSettle();
    expect(find.text('最近使用'), findsNothing);
    expect(find.text('已保存主机'), findsOneWidget);
    expect(await pruned.read(), isEmpty);
  });
}
