import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/sync_status.dart';
import 'package:wterm/app/sync_store.dart';
import 'package:wterm/features/sync_status_popover.dart';

import 'sync_dialog_test.dart' show MemorySync;

class ConflictSync extends MemorySync {
  ConflictSync() {
    ready();
  }

  @override
  Future<SyncReview?> syncConflicts() async => const SyncReview('review-1', [
    SyncConflictEntry(
      kind: 'host',
      id: 'host-1',
      localSummary: '本机主机',
      remoteSummary: '远端主机',
      localDeleted: false,
      remoteDeleted: false,
      changedFields: ['名称'],
    ),
  ]);
}

Future<ValueNotifier<SyncRunState>> openPopover(
  WidgetTester tester, {
  required MemorySync store,
  int conflicts = 0,
  bool autoSync = false,
  Rect? anchorRect,
  ValueNotifier<SyncRunState>? runState,
  Future<String> Function()? onRunSync,
  Future<void> Function()? onDataChanged,
  VoidCallback? onOpenSettings,
  List<String>? calls,
}) async {
  final state = runState ?? ValueNotifier(const SyncRunState());
  Future<String> run() async {
    calls?.add('run');
    state.value = const SyncRunState(running: true);
    try {
      final result = await (onRunSync?.call() ?? store.runSync());
      state.value = SyncRunState(message: result, finishedAt: DateTime.now());
      return result;
    } catch (error) {
      state.value = SyncRunState(
        message: error.toString().replaceFirst('Bad state: ', ''),
        isError: true,
        finishedAt: DateTime.now(),
      );
      rethrow;
    }
  }

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => SyncStatusPopover(
                  store: store,
                  initialProfile: store.profile,
                  initialConflicts: conflicts,
                  autoSyncEnabled: autoSync,
                  anchorRect: anchorRect,
                  runState: state,
                  onRunSync: run,
                  onDataChanged:
                      onDataChanged ??
                      () async {
                        calls?.add('changed');
                      },
                  onOpenSettings:
                      onOpenSettings ??
                      () {
                        calls?.add('settings');
                      },
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return state;
}

void main() {
  testWidgets('ready popover shows repository status and runs sync', (
    tester,
  ) async {
    final store = MemorySync()..ready();
    store.profile = const SyncProfile(
      configured: true,
      tokenSaved: true,
      initialized: true,
      recoveryConfirmed: true,
      owner: 'fixture',
      repository: 'vault',
    );
    final calls = <String>[];
    await openPopover(tester, store: store, autoSync: true, calls: calls);
    expect(find.byKey(const ValueKey('sync-status-popover')), findsOneWidget);
    expect(find.text('GitHub 同步已就绪'), findsOneWidget);
    expect(find.text('fixture/vault'), findsOneWidget);
    expect(find.text('自动同步'), findsOneWidget);
    expect(find.byKey(const ValueKey('sync-popover-history')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sync-popover-primary')));
    await tester.pumpAndSettle();
    expect(store.runs, 1);
    expect(calls, ['run']);
    expect(find.byKey(const ValueKey('sync-popover-message')), findsOneWidget);
    expect(find.text('同步完成'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sync-popover-settings')));
    await tester.pumpAndSettle();
    expect(calls, ['run', 'settings']);
    expect(find.byKey(const ValueKey('sync-status-popover')), findsNothing);
  });

  testWidgets('unconfigured popover points to Settings', (tester) async {
    final store = MemorySync()..profile = const SyncProfile();
    final calls = <String>[];
    await openPopover(tester, store: store, calls: calls);
    expect(find.text('GitHub 同步未配置'), findsOneWidget);
    final primary = find.byKey(const ValueKey('sync-popover-primary'));
    expect(
      find.descendant(of: primary, matching: find.text('打开同步设置')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sync-popover-settings')), findsNothing);
    await tester.tap(primary);
    await tester.pumpAndSettle();
    expect(calls, ['settings']);
    expect(find.byKey(const ValueKey('sync-status-popover')), findsNothing);
  });

  testWidgets('conflict popover prioritizes review and shows count', (
    tester,
  ) async {
    final store = ConflictSync();
    await openPopover(tester, store: store, conflicts: 1);
    expect(find.text('同步冲突：1 项'), findsOneWidget);
    final primary = find.byKey(const ValueKey('sync-popover-primary'));
    expect(
      find.descendant(of: primary, matching: find.text('审阅冲突')),
      findsOneWidget,
    );
    await tester.tap(primary);
    await tester.pumpAndSettle();
    expect(find.text('处理同步冲突'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-status-popover')), findsOneWidget);
  });

  testWidgets('pending popover resumes sync and refreshes status', (
    tester,
  ) async {
    final store = MemorySync()..ready(pending: true);
    await openPopover(
      tester,
      store: store,
      onRunSync: () async {
        final result = await store.runSync();
        store.ready();
        return result;
      },
    );
    expect(find.text('待处理同步'), findsOneWidget);
    final primary = find.byKey(const ValueKey('sync-popover-primary'));
    expect(
      find.descendant(of: primary, matching: find.text('恢复并完成同步')),
      findsOneWidget,
    );
    await tester.tap(primary);
    await tester.pumpAndSettle();
    expect(store.runs, 1);
    expect(find.text('GitHub 同步已就绪'), findsOneWidget);
  });

  testWidgets('inflight popover stays closable and supports cancellation', (
    tester,
  ) async {
    final store = MemorySync()
      ..ready()
      ..operation = Completer<String>();
    await openPopover(tester, store: store);
    await tester.tap(find.byKey(const ValueKey('sync-popover-primary')));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    expect(find.text('取消操作'), findsOneWidget);
    final close = find.widgetWithIcon(IconButton, Icons.close_rounded);
    expect(tester.widget<IconButton>(close).onPressed, isNotNull);
    await tester.tap(find.text('取消操作'));
    await tester.pumpAndSettle();
    expect(store.cancels, 1);
    expect(find.textContaining('同步已取消'), findsOneWidget);
    expect(tester.widget<IconButton>(close).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing popover keeps sync running in background', (
    tester,
  ) async {
    final store = MemorySync()
      ..ready()
      ..operation = Completer<String>();
    final state = await openPopover(tester, store: store);
    await tester.tap(find.byKey(const ValueKey('sync-popover-primary')));
    await tester.pump();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-status-popover')), findsNothing);
    expect(store.cancels, 0);
    expect(state.value.running, isTrue);
    store.operation!.complete('同步完成');
    await tester.pumpAndSettle();
    expect(state.value.running, isFalse);
    expect(state.value.message, '同步完成');
  });

  testWidgets('small phone popover fits without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = ConflictSync();
    store.profile = const SyncProfile(
      configured: true,
      tokenSaved: true,
      initialized: true,
      recoveryConfirmed: true,
      owner: 'long-organization-name',
      repository: 'long-encrypted-vault-repository',
      branch: 'main',
      revision: 'abcdef1234567890',
    );
    await openPopover(tester, store: store, conflicts: 1);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(
      find.byKey(const ValueKey('sync-popover-primary')),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('审阅冲突'), findsOneWidget);
  });

  testWidgets('history restores revision and refreshes host data', (
    tester,
  ) async {
    final store = MemorySync()..ready();
    store.profile = const SyncProfile(
      configured: true,
      tokenSaved: true,
      initialized: true,
      recoveryConfirmed: true,
      revision: 'ffffffffffffffffffffffffffffffffffffffff',
    );
    store.history = [
      const SyncRevision(
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        '2026-10-31T03:04:00Z',
        'W Term encrypted sync',
      ),
    ];
    final calls = <String>[];
    await openPopover(tester, store: store, calls: calls);
    await tester.tap(find.byKey(const ValueKey('sync-popover-history')));
    await tester.pumpAndSettle();
    expect(find.text('同步版本历史'), findsOneWidget);
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复此版本'));
    await tester.pumpAndSettle();
    expect(store.restored, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    expect(calls, ['changed']);
    expect(find.text('已恢复'), findsOneWidget);
  });
}
