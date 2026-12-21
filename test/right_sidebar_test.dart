import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/workspace_layout.dart';
import 'package:wterm/features/right_sidebar.dart';

void main() {
  test('side panel state toggles visibility and remembers last panel', () {
    final state = SidePanelState();
    expect(state.open, isFalse);
    state.show(RightSidebarPanel.ai);
    expect(state.open, isTrue);
    expect(state.panel, RightSidebarPanel.ai);
    state.toggle(RightSidebarPanel.ai);
    expect(state.open, isFalse);
    state.toggleSidebar();
    expect(state.open, isTrue);
    expect(state.panel, RightSidebarPanel.ai);
    state.toggle(RightSidebarPanel.monitor);
    expect(state.panel, RightSidebarPanel.monitor);
    state.hide();
    expect(state.open, isFalse);
    state.dispose();
  });

  test('tab titles prefer host names and aggregate split panes', () {
    expect(tabDisplayTitle(hostNames: ['Prod Web']), 'Prod Web');
    expect(tabDisplayTitle(hostNames: ['Prod Web', 'DB']), '聚合窗口 · 2 台主机');
    expect(tabDisplayTitle(customName: '部署', hostNames: ['A', 'B']), '部署');
    expect(tabDisplayTitle(hostNames: []), '会话');
  });

  testWidgets('right sidebar switches tabs and hides completely', (
    tester,
  ) async {
    RightSidebarPanel? selected;
    var hidden = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 380,
            height: 500,
            child: RightSidebar(
              selected: RightSidebarPanel.files,
              onSelected: (value) => selected = value,
              onHide: () => hidden++,
              items: const [
                RightSidebarItem(
                  panel: RightSidebarPanel.files,
                  title: '文件',
                  icon: Icons.folder_outlined,
                  child: Center(child: Text('file-body')),
                ),
                RightSidebarItem(
                  panel: RightSidebarPanel.monitor,
                  title: '监控',
                  icon: Icons.monitor_heart_outlined,
                  child: Center(child: Text('monitor-body')),
                ),
                RightSidebarItem(
                  panel: RightSidebarPanel.ai,
                  title: 'AI',
                  icon: Icons.auto_awesome,
                  child: Center(child: Text('ai-body')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('right-sidebar')), findsOneWidget);
    expect(find.text('file-body'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('side-panel-tab-monitor')));
    expect(selected, RightSidebarPanel.monitor);
    await tester.tap(find.byKey(const ValueKey('side-panel-hide-button')));
    expect(hidden, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SidePanelFloatingToggle(onPressed: () => hidden++),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('side-panel-floating-toggle')));
    expect(hidden, 2);
  });
}
