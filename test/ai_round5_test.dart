import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/download_task.dart';
import 'package:wterm/app/transfer_center.dart';
import 'package:wterm/features/system_monitor_panel.dart';

void main() {
  tearDown(() {
    transferCenter.trackSingleDownload(null);
  });

  testWidgets('T18 switching monitor connections ignores late samples', (
    tester,
  ) async {
    final first = Completer<String>();
    var calls = <String>[];
    Future<String> executor(String command) {
      calls.add(command);
      if (command.contains('ps -eo')) return first.future;
      if (command.contains('/proc/stat')) {
        return Future.value('''
cpu  100 0 50 850 0 0 0 0 0 0
MemTotal:       2048000 kB
MemAvailable:   1024000 kB
0.10 0.20 0.30 1/200 4321
/dev/disk1s1 488245288 302794220 183932068 40% /
  eth0: 1000 1 0 0 0 0 0 0 200 1 0 0 0 0 0 0
''');
      }
      return Future.value('');
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 760,
            child: SystemMonitorPanel(
              connectionId: 'c1',
              title: 'a',
              executor: executor,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 760,
            child: SystemMonitorPanel(
              connectionId: 'c2',
              title: 'b',
              executor: (command) async {
                if (command.contains('ps -eo')) {
                  return '  PID COMMAND %CPU %MEM\n 42 only-b 1.0 0.1\n';
                }
                return executor(command);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    first.complete('  PID COMMAND %CPU %MEM\n 99 only-a 9.0 0.1\n');
    await tester.pump();
    await tester.pump();
    expect(find.text('only-a'), findsNothing);
    expect(find.text('only-b'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('T20 failed single download stays visible until acknowledged', () async {
    final task = DownloadTask('broken.bin', '/broken.bin');
    transferCenter.trackSingleDownload(task);
    await task.run(
      fetch: () async => throw StateError('network failed'),
      deliver: () async => DownloadOutcome.saved,
      cleanup: () async {},
    );
    transferCenter.untrackSingleDownload(task);
    expect(transferCenter.singleDownload, same(task));
    expect(task.error, isNotNull);
    transferCenter.acknowledgeSingleDownloadFailure();
    expect(transferCenter.singleDownload, isNull);
  });
}
