import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/features/files_pane.dart';

void main() {
  testWidgets('narrow file pane keeps compact controls and retry entry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(260, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 260,
            height: 560,
            child: FilesPane(
              connectionId: 'fixture',
              onCollapse: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('收起文件面板'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });
}
