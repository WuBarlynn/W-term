import 'package:flutter/material.dart';

enum RightSidebarPanel { files, monitor, ai, background, tmux }

/// Per-tab right sidebar visibility and active panel. Workspace top-bar and
/// terminal toolbar actions share this state through ListenableBuilder.
class SidePanelState extends ChangeNotifier {
  bool open = false;
  RightSidebarPanel panel = RightSidebarPanel.files;
  RightSidebarPanel lastPanel = RightSidebarPanel.files;

  void show(RightSidebarPanel value) {
    open = true;
    panel = value;
    lastPanel = value;
    notifyListeners();
  }

  void hide() {
    if (!open) return;
    open = false;
    notifyListeners();
  }

  void toggle(RightSidebarPanel value) {
    if (open && panel == value) {
      hide();
    } else {
      show(value);
    }
  }

  void toggleSidebar() {
    if (open) {
      hide();
    } else {
      show(lastPanel);
    }
  }
}

class RightSidebarItem {
  final RightSidebarPanel panel;
  final String title;
  final IconData icon;
  final Widget child;
  final bool badge;
  const RightSidebarItem({
    required this.panel,
    required this.title,
    required this.icon,
    required this.child,
    this.badge = false,
  });
}

/// Unified right sidebar with compact panel tabs and a collapse control.
/// Children are kept in an IndexedStack to preserve AI chats and file state.
class RightSidebar extends StatelessWidget {
  final RightSidebarPanel selected;
  final List<RightSidebarItem> items;
  final ValueChanged<RightSidebarPanel> onSelected;
  final VoidCallback onHide;
  final VoidCallback? onExitFocus;

  const RightSidebar({
    super.key,
    required this.selected,
    required this.items,
    required this.onSelected,
    required this.onHide,
    this.onExitFocus,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (items.isEmpty) return const SizedBox.shrink();
    var index = items.indexWhere((item) => item.panel == selected);
    if (index < 0) index = 0;
    final active = items[index];
    return Material(
      key: const ValueKey('right-sidebar'),
      color: colors.surface,
      child: Column(
        children: [
          Container(
            height: 42,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: .6),
                ),
              ),
            ),
            padding: const EdgeInsets.only(left: 6, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final item in items)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: _PanelTab(
                              item: item,
                              selected: item.panel == active.panel,
                              onTap: () => onSelected(item.panel),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (onExitFocus != null)
                  IconButton(
                    key: const ValueKey('side-panel-exit-focus-button'),
                    tooltip: '退出聚焦模式',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    onPressed: onExitFocus,
                    icon: const Icon(
                      Icons.fullscreen_exit,
                      size: 18,
                      color: Color(0xffffc66d),
                    ),
                  ),
                IconButton(
                  key: const ValueKey('side-panel-hide-button'),
                  tooltip: '隐藏侧边栏',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  onPressed: onHide,
                  icon: const Icon(Icons.keyboard_double_arrow_right, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: index,
              children: [for (final item in items) item.child],
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelTab extends StatelessWidget {
  final RightSidebarItem item;
  final bool selected;
  final VoidCallback onTap;
  const _PanelTab({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = selected ? colors.onPrimaryContainer : colors.onSurfaceVariant;
    final icon = Icon(item.icon, size: 15, color: fg);
    return Tooltip(
      message: item.title,
      child: Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: .75)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          key: ValueKey('side-panel-tab-${item.panel.name}'),
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.badge)
                  Badge(
                    smallSize: 6,
                    backgroundColor: colors.error,
                    child: icon,
                  )
                else
                  icon,
                const SizedBox(width: 5),
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Half-attached tab on the right edge used to reveal the hidden sidebar.
class SidePanelFloatingToggle extends StatelessWidget {
  final VoidCallback onPressed;
  const SidePanelFloatingToggle({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: '显示侧边栏',
      child: Material(
        color: colors.surfaceContainerHigh,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: .18),
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(9)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('side-panel-floating-toggle'),
          onTap: onPressed,
          child: SizedBox(
            width: 22,
            height: 54,
            child: Center(
              child: Icon(
                Icons.keyboard_double_arrow_left,
                size: 17,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
