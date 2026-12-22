import 'package:flutter/material.dart';

const Map<String, String> settingsSearchKeywords = {
  'appearance': '字体 字号 颜色 主题 皮肤 终端外观 font color',
  'plugins': '插件 补全 通知 JSON IP 预览 输入 拖拽',
  'focus': '聚焦 全屏 专注',
  'sessions': '已打开 终端 会话 标签',
  'history': '命令历史 历史记录',
  'shortcuts': '快捷键 键盘 热键 绑定',
  'workspace': '工作区 标签密度 收藏栏 启动恢复 标签定位',
  'proxy': '代理 http socks 网络',
  'known': '服务器指纹 主机密钥 verified host',
  'snippets': '命令片段 片段 代码',
  'temporary': '临时连接 临时终端',
  'sync': 'github 同步 同步设置 状态 仓库 恢复码 冲突 弹窗',
  'mcp': 'mcp 外部 ai 终端 后台 接管 服务',
  'auto-sync': '自动同步 同步',
  'vault': '备份 保险箱 保险库 主密码 密码 导出 恢复',
  'lock': '锁定 保险库 退出',
  'update': '更新 版本 升级',
  'new-window': '新窗口 多窗口',
  'about': '关于 版本',
};

class SettingsEntry {
  final String action;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool closeOnAction;
  const SettingsEntry({
    required this.action,
    required this.title,
    this.subtitle = '',
    required this.icon,
    this.closeOnAction = false,
  });
}

class SettingsSection {
  final String title;
  final IconData icon;
  final List<SettingsEntry> entries;
  const SettingsSection({
    required this.title,
    required this.icon,
    required this.entries,
  });
}

class AppSettingsDialog extends StatefulWidget {
  final List<SettingsSection> sections;
  final bool autoSyncEnabled;
  final bool showAutoSync;
  final Future<bool> Function(bool enabled) onAutoSyncChanged;
  final Future<void> Function(String action) onAction;
  final String version;
  final String? initialSection;
  const AppSettingsDialog({
    super.key,
    required this.sections,
    required this.autoSyncEnabled,
    required this.showAutoSync,
    required this.onAutoSyncChanged,
    required this.onAction,
    required this.version,
    this.initialSection,
  });

  @override
  State<AppSettingsDialog> createState() => _AppSettingsDialogState();
}

class _AppSettingsDialogState extends State<AppSettingsDialog> {
  int selected = 0;
  bool autoSync = false;
  bool busy = false;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  List<(SettingsSection, SettingsEntry)> _searchMatches(String query) {
    final tokens = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return const [];
    final matches = <(SettingsSection, SettingsEntry)>[];
    for (final section in sections) {
      for (final entry in section.entries) {
        final haystack = [
          entry.action,
          entry.title,
          entry.subtitle,
          section.title,
          settingsSearchKeywords[entry.action] ?? '',
        ].join(' ').toLowerCase();
        if (tokens.every(haystack.contains)) matches.add((section, entry));
      }
    }
    return matches;
  }

  List<SettingsSection> get sections {
    final result = <SettingsSection>[...widget.sections];
    if (widget.showAutoSync) {
      final sync = result.indexWhere((section) => section.title == '同步');
      if (sync >= 0) {
        result[sync] = SettingsSection(
          title: result[sync].title,
          icon: result[sync].icon,
          entries: [
            ...result[sync].entries,
            SettingsEntry(
              action: 'auto-sync',
              title: '自动同步',
              subtitle: autoSync ? '每 15 分钟同步一次' : '已关闭',
              icon: Icons.sync,
            ),
          ],
        );
      }
    }
    result.add(
      SettingsSection(
        title: '关于',
        icon: Icons.info_outline,
        entries: [
          SettingsEntry(
            action: 'about',
            title: 'W Term',
            subtitle: widget.version,
            icon: Icons.terminal,
          ),
        ],
      ),
    );
    return result;
  }

  @override
  void initState() {
    super.initState();
    autoSync = widget.autoSyncEnabled;
    final requested = widget.initialSection;
    if (requested != null) {
      final index = sections.indexWhere(
        (section) => section.title == requested,
      );
      if (index >= 0) selected = index;
    }
  }

  Future<void> run(SettingsEntry entry) async {
    if (busy) return;
    if (entry.action == 'auto-sync') {
      setState(() => busy = true);
      try {
        final changed = await widget.onAutoSyncChanged(!autoSync);
        if (mounted && changed) setState(() => autoSync = !autoSync);
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    if (entry.action == 'about') return;
    if (entry.closeOnAction && mounted) Navigator.of(context).pop();
    await widget.onAction(entry.action);
  }

  @override
  Widget build(BuildContext context) {
    final active = sections[selected.clamp(0, sections.length - 1)];
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('设置'),
          actions: [
            IconButton(
              tooltip: '关闭设置',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: TextField(
                key: const ValueKey('settings-search'),
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: '搜索设置，例如字体、备份、快捷键、代理',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            search.clear();
                            setState(() {});
                          },
                        ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 760;
                  final matches = _searchMatches(search.text);
                  final searching = search.text.trim().isNotEmpty;
                  final navigation = _SettingsNavigation(
                    sections: sections,
                    selected: selected,
                    horizontal: !wide,
                    onSelected: (index) => setState(() => selected = index),
                  );
                  final list = _SettingsList(
                    section: active,
                    autoSync: autoSync,
                    busy: busy,
                    onTap: run,
                  );
                  final results = _SettingsSearchResults(
                    matches: matches,
                    autoSync: autoSync,
                    busy: busy,
                    onTap: run,
                  );
                  if (wide) {
                    return Row(
                      children: [
                        SizedBox(width: 220, child: navigation),
                        const VerticalDivider(width: 1),
                        Expanded(child: searching ? results : list),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      if (!searching) ...[
                        SizedBox(height: 52, child: navigation),
                        const Divider(height: 1),
                      ],
                      Expanded(child: searching ? results : list),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsNavigation extends StatelessWidget {
  final List<SettingsSection> sections;
  final int selected;
  final bool horizontal;
  final ValueChanged<int> onSelected;
  const _SettingsNavigation({
    required this.sections,
    required this.selected,
    required this.horizontal,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (horizontal) {
      return ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        itemCount: sections.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) => Center(
          child: ChoiceChip(
            key: ValueKey('settings-nav-${sections[index].title}'),
            selected: selected == index,
            avatar: Icon(sections[index].icon, size: 16),
            label: Text(sections[index].title),
            onSelected: (_) => onSelected(index),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        for (var index = 0; index < sections.length; index++)
          ListTile(
            key: ValueKey('settings-nav-${sections[index].title}'),
            selected: selected == index,
            leading: Icon(sections[index].icon),
            title: Text(sections[index].title),
            onTap: () => onSelected(index),
          ),
      ],
    );
  }
}

class _SettingsSearchResults extends StatelessWidget {
  final List<(SettingsSection, SettingsEntry)> matches;
  final bool autoSync;
  final bool busy;
  final Future<void> Function(SettingsEntry entry) onTap;
  const _SettingsSearchResults({
    required this.matches,
    required this.autoSync,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (matches.isEmpty) {
      return const Center(child: Text('没有匹配的设置'));
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      itemCount: matches.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final (section, entry) = matches[index];
        final subtitle = entry.subtitle.isEmpty
            ? section.title
            : '${section.title} · ${entry.subtitle}';
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            key: ValueKey('settings-search-${entry.action}'),
            leading: Icon(entry.icon),
            title: Text(entry.title),
            subtitle: Text(subtitle),
            trailing: entry.action == 'auto-sync'
                ? Switch(
                    value: autoSync,
                    onChanged: busy ? null : (_) => onTap(entry),
                  )
                : const Icon(Icons.chevron_right),
            onTap: busy ? null : () => onTap(entry),
          ),
        );
      },
    );
  }
}

class _SettingsList extends StatelessWidget {
  final SettingsSection section;
  final bool autoSync;
  final bool busy;
  final Future<void> Function(SettingsEntry entry) onTap;
  const _SettingsList({
    required this.section,
    required this.autoSync,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      children: [
        Text(section.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < section.entries.length; index++) ...[
                if (index > 0) const Divider(height: 1),
                ListTile(
                  key: ValueKey(
                    'settings-entry-${section.entries[index].action}',
                  ),
                  leading: Icon(section.entries[index].icon),
                  title: Text(section.entries[index].title),
                  subtitle: section.entries[index].subtitle.isEmpty
                      ? null
                      : Text(section.entries[index].subtitle),
                  trailing: section.entries[index].action == 'auto-sync'
                      ? Switch(
                          value: autoSync,
                          onChanged: busy
                              ? null
                              : (_) => onTap(section.entries[index]),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: busy ? null : () => onTap(section.entries[index]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
