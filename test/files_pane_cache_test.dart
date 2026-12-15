import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/features/files_pane.dart';
import 'package:wterm/main.dart';
import 'package:wterm/src/rust/api/client.dart';
import 'package:wterm/src/rust/frb_generated.dart';

class CacheApi implements RustLibApi {
  @override
  Future<DirectoryListing> crateApiClientListDirectory({
    required String connectionId,
    required String path,
  }) async {
    return DirectoryListing(
      path: '/home/demo',
      entries: const [
        RemoteEntry(
          name: 'main.dart',
          path: '/home/demo/main.dart',
          isDirectory: false,
          isSymlink: false,
          size: 10,
        ),
        RemoteEntry(
          name: 'notes.txt',
          path: '/home/demo/notes.txt',
          isDirectory: false,
          isSymlink: false,
          size: 20,
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => RustLib.initMock(api: CacheApi()));

  testWidgets('file list filter cache reuses results until inputs change', (
    tester,
  ) async {
    await tester.pumpWidget(
      const WTermApp(
        home: Scaffold(
          body: FilesPane(
            connectionId: 'cache-fixture',
            followedPath: '/home/demo',
            onCollapse: _noop,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state<FilesPaneState>(find.byType(FilesPane));
    final first = state.entries;
    expect(first.map((entry) => entry.name), ['main.dart', 'notes.txt']);
    expect(identical(first, state.entries), isTrue);
    await tester.enterText(find.byType(TextField).last, 'main');
    await tester.pumpAndSettle();
    final filtered = state.entries;
    expect(identical(filtered, first), isFalse);
    expect(identical(filtered, state.entries), isTrue);
    expect(filtered.single.name, 'main.dart');
    await tester.enterText(find.byType(TextField).last, '');
    await tester.pumpAndSettle();
    expect(state.entries.map((entry) => entry.name), [
      'main.dart',
      'notes.txt',
    ]);
  });
}

void _noop() {}
