import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/transfer_center.dart';
import 'package:wterm/features/files_pane.dart';
import 'package:wterm/features/transfer_status_button.dart';
import 'package:wterm/main.dart';
import 'package:wterm/src/rust/api/client.dart';
import 'package:wterm/src/rust/frb_generated.dart';

class _DownloadApi implements RustLibApi {
  var fail = true;

  @override
  Future<DirectoryListing> crateApiClientListDirectory({
    required String connectionId,
    required String path,
  }) async {
    return DirectoryListing(
      path: '/home/demo',
      entries: const [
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
  Future<int> crateApiClientDownloadFile({
    required String connectionId,
    required String remotePath,
    required String localPath,
  }) async {
    if (fail) throw StateError('network failed');
    await File(localPath).writeAsString('notes');
    return 20;
  }

  @override
  Future<int> crateApiClientDownloadFileProgress({
    required String connectionId,
    required String remotePath,
    required String localPath,
    required String operationId,
  }) async {
    if (fail) throw StateError('network failed');
    await File(localPath).writeAsString('notes');
    return 20;
  }

  @override
  Future<int> crateApiClientTransferProgress({
    required String operationId,
  }) async => 0;

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = _DownloadApi();
  setUpAll(() => RustLib.initMock(api: api));
  tearDown(() {
    transferCenter.trackSingleDownload(null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('T20 cancelling the save dialog keeps the previous failure', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async {
              if (call.method == 'getTemporaryDirectory') {
                return Directory.systemTemp.path;
              }
              return null;
            },
          );
      var saveCalls = 0;
      await tester.pumpWidget(
        WTermApp(
          home: Scaffold(
            body: Column(
              children: [
                const TransferStatusButton(),
                Expanded(
                  child: FilesPane(
                    connectionId: 't20',
                    followedPath: '/home/demo',
                    onCollapse: () {},
                    pickSavePath: (name) async {
                      saveCalls++;
                      if (saveCalls == 2) return null;
                      return '/tmp/notes.txt';
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('文件操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下载'));
      await _waitForFailure(tester);
      expect(transferCenter.failedCount, 1);
      expect(find.text('1 项失败'), findsOneWidget);

      await tester.tap(find.byTooltip('文件操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下载'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(saveCalls, 2);
      expect(transferCenter.failedCount, 1);
      expect(transferCenter.singleDownload?.error, isNotNull);
      expect(find.text('1 项失败'), findsOneWidget);

      api.fail = false;
      await tester.tap(find.byTooltip('文件操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下载'));
      await _waitForClear(tester);
      expect(saveCalls, 3);
      expect(transferCenter.failedCount, 0);
      expect(find.text('1 项失败'), findsNothing);
    } finally {
      api.fail = true;
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> _waitForFailure(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    if (transferCenter.failedCount == 1) {
      await tester.pump();
      return;
    }
  }
}

Future<void> _waitForClear(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    if (transferCenter.failedCount == 0 &&
        !(transferCenter.singleDownload?.active ?? false)) {
      await tester.pump();
      return;
    }
  }
}
