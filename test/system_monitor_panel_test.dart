import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/features/system_monitor_panel.dart';

void main() {
  testWidgets(
    'monitor shows cards immediately and updates each section as data arrives',
    (tester) async {
      final metrics = Completer<String>();
      final processes = Completer<String>();
      final docker = Completer<String>();
      final stats = Completer<String>();
      var metricsCalls = 0;
      Future<String> executor(String command) {
        if (command.contains('/proc/stat')) {
          metricsCalls++;
          if (metricsCalls == 1) return metrics.future;
          return Future.value('''
cpu  120 0 60 1020 0 0 0 0 0 0
MemTotal:       2048000 kB
MemAvailable:    512000 kB
0.42 0.38 0.35 1/234 5678
/dev/disk1s1 488245288 302794220 183932068 63% /
  eth0: 3048 2 0 0 0 0 0 0 1224 2 0 0 0 0 0 0
''');
        }
        if (command.contains('ps -eo')) return processes.future;
        if (command.contains('docker ps')) return docker.future;
        if (command.contains('docker stats')) return stats.future;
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
                title: 'prod',
                executor: executor,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('CPU'), findsOneWidget);
      expect(find.text('内存'), findsOneWidget);
      expect(find.text('负载 1m'), findsOneWidget);
      expect(find.text('根分区'), findsOneWidget);
      expect(find.text('实时占用'), findsOneWidget);
      expect(find.text('网卡流量'), findsOneWidget);
      expect(find.text('Top 进程'), findsOneWidget);
      expect(find.text('Docker 容器'), findsOneWidget);
      expect(find.textContaining('监控通过独立 SSH'), findsNothing);

      metrics.complete('''
cpu  100 0 50 850 0 0 0 0 0 0
MemTotal:       2048000 kB
MemAvailable:   1024000 kB
0.10 0.20 0.30 1/200 4321
/dev/disk1s1 488245288 302794220 183932068 40% /
  eth0: 1000 1 0 0 0 0 0 0 200 1 0 0 0 0 0 0
''');
      await tester.pump();
      await tester.pump();
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.text('0.10'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('CPU —'), findsOneWidget);
      expect(find.text('加载中…'), findsWidgets);

      processes.complete(
        '  PID COMMAND %CPU %MEM\n 555 ps 100.0 0.1\n 1234 nginx 12.5 3.2\n',
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('nginx'), findsOneWidget);
      expect(find.text('ps'), findsNothing);

      docker.complete('web-1\tnginx:latest\tUp 2 hours\n');
      await tester.pump();
      await tester.pump();
      expect(find.text('web-1'), findsOneWidget);
      stats.complete('web-1\t1.25%\t120MiB / 2GiB\t5.86%\n');
      await tester.pump();
      await tester.pump();
      expect(find.text('nginx:latest'), findsOneWidget);
      expect(find.textContaining('1.25%'), findsOneWidget);

      await tester.tap(find.byTooltip('刷新监控'));
      await tester.pump();
      await tester.pump();
      expect(find.text('CPU 15.0%'), findsOneWidget);
      expect(find.text('内存 75.0%'), findsOneWidget);
      expect(find.byKey(const ValueKey('network-rate-eth0')), findsOneWidget);
      expect(find.text('eth0'), findsOneWidget);

      final chart = find.byKey(const ValueKey('monitor-chart-area'));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer();
      await gesture.moveTo(tester.getCenter(chart));
      await tester.pump();
      final tooltip = find.byKey(const ValueKey('monitor-chart-tooltip'));
      expect(tooltip, findsOneWidget);
      expect(
        find.descendant(of: tooltip, matching: find.textContaining('%')),
        findsWidgets,
      );
      expect(
        find.descendant(of: tooltip, matching: find.text('CPU 15.0%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tooltip, matching: find.text('内存 75.0%')),
        findsOneWidget,
      );
      await gesture.moveTo(const Offset(1, 1));
      await tester.pump();
      expect(find.byKey(const ValueKey('monitor-chart-tooltip')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
