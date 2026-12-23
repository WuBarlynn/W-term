import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/host_import.dart';
import '../app/host_store.dart';
import '../app/host_icons.dart';
import '../app/folder_icons.dart';
import '../app/errors.dart';
import '../app/identity_store.dart';
import '../app/proxy_store.dart';
import '../src/rust/api/proxy.dart' show ProxyProfile;
import 'host_editor.dart';
import 'openssh_import_dialog.dart';
import 'host_csv_import_dialog.dart';

class FolderExpansionState {
  final Set<String> collapsed = <String>{};
  bool initialized = false;
}

class HostsPage extends StatefulWidget {
  final HostStore store;
  final bool embedded;
  final FolderExpansionState? expansion;
  final ValueChanged<HostProfile>? onConnect;
  final ValueChanged<List<HostProfile>>? onBatchConnect;
  final VoidCallback? onChanged;

  /// Testable time source for single/double click detection.
  final DateTime Function()? clock;
  const HostsPage({
    super.key,
    required this.store,
    this.embedded = false,
    this.expansion,
    this.onConnect,
    this.onBatchConnect,
    this.onChanged,
    this.clock,
  });
  @override
  State<HostsPage> createState() => HostsPageState();
}

class HostsPageState extends State<HostsPage> {
  List<HostProfile> hosts = [];
  bool loading = true, saving = false, favorites = false;
  String query = '';
  List<String> folders = [];
  late final FolderExpansionState _expansionState =
      widget.expansion ?? FolderExpansionState();
  Set<String> get collapsed => _expansionState.collapsed;
  bool get _foldersInitialized => _expansionState.initialized;
  set _foldersInitialized(bool value) => _expansionState.initialized = value;
  String? error;
  String? selectedHostId, anchorHostId;
  String? _lastHostTapId;
  DateTime? _lastHostTapAt;
  final selectedIds = <String>{};
  @override
  void initState() {
    super.initState();
    load();
  }

  bool _sameHosts(List<HostProfile> a, List<HostProfile> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (jsonEncode(a[i].toJson()) != jsonEncode(b[i].toJson())) {
        return false;
      }
    }
    return true;
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final result = await widget.store.read();
      final store = widget.store;
      final savedFolders = store is FolderStore
          ? await (store as FolderStore).readFolders()
          : <String>[];
      if (mounted) {
        final changed =
            loading ||
            error != null ||
            !_sameHosts(hosts, result) ||
            !listEquals(folders, savedFolders);
        if (changed) {
          setState(() {
            hosts = result;
            folders = savedFolders;
            error = null;
            if (!_foldersInitialized) {
              _foldersInitialized = true;
              collapsed.addAll(_namedFolderPaths());
            } else {
              final existing = _namedFolderPaths();
              collapsed.removeWhere((path) => !existing.contains(path));
            }
            _pruneSelection();
          });
          widget.onChanged?.call();
        } else if (!_foldersInitialized) {
          _foldersInitialized = true;
          collapsed.addAll(_namedFolderPaths());
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = '无法读取主机配置：${userFacingError(e)}');
    } finally {
      if (mounted && loading) setState(() => loading = false);
    }
  }

  Set<String> _namedFolderPaths({
    List<HostProfile>? sourceHosts,
    List<String>? sourceFolders,
  }) {
    final paths = <String>{};
    final folderList = sourceFolders ?? folders;
    final hostList = sourceHosts ?? hosts;
    for (final path in {...folderList, ...hostList.map((h) => h.group)}) {
      if (path.isEmpty) continue;
      final parts = path.split('/');
      for (var i = 1; i <= parts.length; i++) {
        paths.add(parts.take(i).join('/'));
      }
    }
    return paths;
  }

  void _toggleAllFolders() {
    final all = _namedFolderPaths();
    if (all.isEmpty) return;
    setState(() {
      final allExpanded = all.every((path) => !collapsed.contains(path));
      if (allExpanded) {
        collapsed.addAll(all);
      } else {
        collapsed.removeAll(all);
      }
    });
  }

  void _showSaveError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('保存失败：${userFacingError(e)}')));
  }

  Future<bool> _mutateHosts(
    Future<void> Function(HostMutationStore store) atomic,
    List<HostProfile> Function(List<HostProfile> latest) change,
  ) async {
    setState(() => saving = true);
    try {
      final store = widget.store;
      if (store is HostMutationStore) {
        await atomic(store as HostMutationStore);
        await load(silent: true);
      } else {
        final latest = await store.read();
        final next = change(latest);
        if (!identical(next, latest)) await store.write(next);
        if (mounted) {
          setState(() {
            hosts = next;
            _pruneSelection();
          });
          widget.onChanged?.call();
        }
      }
      return true;
    } catch (e) {
      _showSaveError(e);
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> _writeHostsChecked(
    List<HostProfile> Function(List<HostProfile> latest) change,
  ) async {
    setState(() => saving = true);
    try {
      final store = widget.store;
      final latest = await store.read();
      final next = change(latest);
      if (store is HostMutationStore) {
        await (store as HostMutationStore).writeHostsChecked(
          expected: latest,
          next: next,
        );
        await load(silent: true);
      } else {
        await store.write(next);
        if (mounted) {
          setState(() {
            hosts = next;
            _pruneSelection();
          });
          widget.onChanged?.call();
        }
      }
      return true;
    } catch (e) {
      _showSaveError(e);
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> _setHostFavorite(Set<String> ids, bool favorite) => _mutateHosts(
    (store) => store.setHostFavorite(ids, favorite),
    (latest) => [
      for (final host in latest)
        ids.contains(host.id) ? host.withFavorite(favorite) : host,
    ],
  );

  Future<bool> _setHostWiki(String id, String value) =>
      _mutateHosts((store) => store.setHostWiki(id, value), (latest) {
        final index = latest.indexWhere((host) => host.id == id);
        if (index < 0) throw StateError('主机不存在或已被删除，请刷新后重试');
        return [
          ...latest.sublist(0, index),
          latest[index].withWiki(value),
          ...latest.sublist(index + 1),
        ];
      });

  Future<bool> _deleteHosts(Set<String> ids) => _mutateHosts(
    (store) => store.deleteHosts(ids),
    (latest) {
      final remaining = latest.where((host) => !ids.contains(host.id)).toList();
      if (remaining.any((host) => host.jumpHostIds.any(ids.contains))) {
        throw StateError('有主机以被删除的主机为跳板，请先修改这些主机的路线');
      }
      return remaining;
    },
  );

  Future<void> importCsv() async {
    final bundle = await showDialog<HostImportBundle>(
      context: context,
      builder: (_) => const HostCsvImportDialog(),
    );
    if (bundle == null || bundle.hosts.isEmpty || !mounted) return;
    if (widget.store is IdentityStore) {
      final identityStore = widget.store as IdentityStore;
      var saved = 0, savedPasswords = 0, failed = 0;
      for (final host in bundle.hosts) {
        final password = bundle.passwords[host.id];
        try {
          await identityStore.saveHost(
            host,
            password == null
                ? null
                : IdentityDraft(
                    name: '导入 · ${host.name}',
                    username: host.username,
                    kind: 'password',
                    password: password,
                  ),
          );
          saved++;
          if (password != null) savedPasswords++;
        } catch (_) {
          failed++;
        }
      }
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已导入 $saved 台主机'
              '${savedPasswords == 0 ? '' : '，$savedPasswords 个密码已存入身份库'}'
              '${failed == 0 ? '' : '，$failed 台失败'}',
            ),
          ),
        );
      }
      return;
    }
    final store = widget.store;
    final ok = store is HostMutationStore
        ? await _writeHostsChecked((latest) => [...latest, ...bundle.hosts])
        : await persist([...hosts, ...bundle.hosts]);
    if (ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已导入 ${bundle.hosts.length} 台主机')));
    }
  }

  Future<void> editWiki(HostProfile host) async {
    final controller = TextEditingController(text: host.wiki);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('服务器 Wiki · ${host.name}'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: controller,
            autofocus: true,
            minLines: 8,
            maxLines: 14,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: '记录部署说明、注意事项、常用命令…',
              helperText: '纯文本 / Markdown，随主机配置保存',
              alignLabelWithHint: true,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    if (value == null || !mounted) return;
    if (utf8.encode(value).length > 64 * 1024) {
      setState(() => error = '服务器 Wiki 不能超过 64 KiB');
      return;
    }
    await _setHostWiki(host.id, value);
  }

  Future<bool> persist(List<HostProfile> next) async {
    setState(() => saving = true);
    try {
      await widget.store.write(next);
      if (mounted) {
        setState(() {
          hosts = next;
          _pruneSelection();
        });
        widget.onChanged?.call();
      }
      return true;
    } catch (e) {
      _showSaveError(e);
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> edit([HostProfile? profile, String initialGroup = '']) async {
    final proxyStore = widget.store is ConnectionProxyStore
        ? widget.store as ConnectionProxyStore
        : null;
    var proxyProfiles = const <ProxyProfile>[];
    var proxyBinding = '';
    if (proxyStore != null) {
      try {
        proxyProfiles = await proxyStore.proxyProfiles();
        if (profile != null) {
          proxyBinding = await proxyStore.hostProxyBinding(profile.id);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法读取代理设置：${userFacingError(e)}')),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final result = await showDialog<HostProfile>(
      context: context,
      barrierDismissible: false,
      builder: (_) => HostEditor(
        profile: profile,
        credentials: widget.store is IdentityStore
            ? widget.store as IdentityStore
            : null,
        initialGroup: initialGroup,
        candidates: hosts,
        proxies: proxyStore,
        proxyProfiles: proxyProfiles,
        proxyBinding: proxyBinding,
        folders: {
          ...folders,
          ...hosts.map((h) => h.group),
        }.where((f) => f.isNotEmpty).toList(),
      ),
    );
    if (result == null || !mounted) return;
    if (widget.store is IdentityStore) {
      await load(silent: true);
    } else {
      await _writeHostsChecked((latest) {
        final next = [...latest.where((h) => h.id != result.id), result];
        return next;
      });
    }
  }

  Future<void> importConfig() async {
    final count = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OpenSshImportDialog(store: widget.store),
    );
    if (!mounted || count == null) return;
    await load();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已导入 $count 台主机，相同配置已跳过')));
    }
  }

  Future<void> remove(HostProfile profile) async {
    final dependents = hosts
        .where((h) => h.id != profile.id && h.jumpHostIds.contains(profile.id))
        .toList();
    if (dependents.isNotEmpty) {
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('不能删除此跳板主机'),
            content: Text(
              '以下主机的跳板路线仍引用“${profile.name}”：\n\n'
              '${dependents.map((h) => '· ${h.name}').join('\n')}\n\n'
              '请先编辑这些主机并移除该跳板。',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      }
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除“${profile.name}”？'),
        content: const Text('仅删除保存的主机配置。正在运行的会话和已验证的服务器指纹仍会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (approved == true && mounted) {
      await _deleteHosts({profile.id});
    }
  }

  Future<void> addFolder([String parent = '']) async {
    var folderName = '';
    final form = GlobalKey<FormState>();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(parent.isEmpty ? '新建文件夹' : '新建子文件夹'),
        content: Form(
          key: form,
          child: TextFormField(
            onChanged: (v) => folderName = v,
            autofocus: true,
            decoration: const InputDecoration(labelText: '文件夹名称'),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return '请输入名称';
              if (v.contains('/') || v.trim() == '.' || v.trim() == '..') {
                return '名称不能包含 / 或为 .、..';
              }
              final path = parent.isEmpty ? v.trim() : '$parent/${v.trim()}';
              if (path.split('/').length > 16) return '最多支持 16 层文件夹';
              return {...folders, ...hosts.map((h) => h.group)}.contains(path)
                  ? '文件夹已存在'
                  : null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  parent.isEmpty
                      ? folderName.trim()
                      : '$parent/${folderName.trim()}',
                );
              }
            },
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    final store = widget.store;
    if (store is! FolderStore) return;
    setState(() => saving = true);
    try {
      // Append against the latest stored list so a folder created in another
      // window is not dropped and a duplicate name is not created.
      final next = await (store as FolderStore).addFolder(name);
      if (mounted) {
        setState(() {
          folders = next;
          collapsed.add(name);
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败：${userFacingError(e)}')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> chooseFolderIcon(String path) async {
    if (path.isEmpty || saving) return;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => HostIconPickerDialog(selected: folderIcons.iconFor(path)),
    );
    if (result == null || !mounted) return;
    try {
      await folderIcons.setIcon(path, result);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() => error = userFacingError(e));
      }
    }
  }

  Future<void> renameFolder(String path) async {
    final store = widget.store;
    if (store is! FolderTreeStore || saving) return;
    var name = path.split('/').last;
    final form = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('重命名文件夹'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: name,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '文件夹名称',
              helperText: '子文件夹和主机归属会一起更新',
            ),
            onChanged: (v) => name = v,
            validator: (v) =>
                v == null ||
                    v.trim().isEmpty ||
                    v.trim() == '.' ||
                    v.trim() == '..' ||
                    v.contains('/') ||
                    RegExp(r'[\x00-\x1f\x7f]').hasMatch(v)
                ? '请输入不含 / 或控制字符的有效名称'
                : null,
            onFieldSubmitted: (_) {
              if (form.currentState!.validate()) Navigator.pop(c, name.trim());
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, name.trim());
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    setState(() => saving = true);
    try {
      final destination = await (store as FolderTreeStore).renameFolder(
        path,
        result,
      );
      unawaited(
        folderIcons.renamePrefix(path, destination).catchError((Object _) {}),
      );
      if (!mounted) return;
      final nextCollapsed = collapsed
          .map(
            (p) => p == path || p.startsWith('$path/')
                ? '$destination${p.substring(path.length)}'
                : p,
          )
          .toSet();
      collapsed
        ..clear()
        ..addAll(nextCollapsed);
      await load();
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> deleteFolder(String path) async {
    final store = widget.store;
    if (store is! FolderTreeStore) return;
    final deleteHosts = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('删除文件夹“$path”？'),
        content: const Text('包含所有子文件夹。请选择如何处理其中的全部主机；保存的身份与密钥仍保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('保留主机到未分类'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除文件夹及全部主机'),
          ),
        ],
      ),
    );
    if (deleteHosts == null || !mounted) return;
    setState(() => saving = true);
    try {
      await (store as FolderTreeStore).deleteFolder(
        path,
        deleteHosts: deleteHosts,
      );
      unawaited(folderIcons.removePrefix(path).catchError((Object _) {}));
      collapsed.removeWhere((p) => p == path || p.startsWith('$path/'));
      await load();
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> locateHost(String hostId) async {
    if (!hosts.any((host) => host.id == hostId)) await load();
    final matches = hosts.where((host) => host.id == hostId);
    if (matches.isNotEmpty && mounted) selectHost(matches.first);
  }

  List<HostProfile> _visibleHosts() =>
      hosts
          .where((h) => h.matches(query) && (!favorites || h.favorite))
          .toList()
        ..sort((a, b) {
          final f = (b.favorite ? 1 : 0) - (a.favorite ? 1 : 0);
          return f != 0 ? f : a.name.compareTo(b.name);
        });

  List<String> _visibleHostOrder() {
    final visible = _visibleHosts();
    final paths = <String>{};
    for (final path in {...folders, ...hosts.map((h) => h.group)}) {
      if (path.isEmpty) {
        paths.add('');
        continue;
      }
      final parts = path.split('/');
      for (var i = 1; i <= parts.length; i++) {
        paths.add(parts.take(i).join('/'));
      }
    }
    final all = paths.toList()..sort();
    final filtered = query.isNotEmpty || favorites;
    bool within(String group, String path) =>
        group == path || (path.isNotEmpty && group.startsWith('$path/'));
    final order = <String>[];
    void node(String path) {
      final matches = visible.where((h) => within(h.group, path)).toList();
      if (filtered && matches.isEmpty) return;
      final open = !collapsed.contains(path) || filtered;
      if (!open) return;
      order.addAll(matches.where((h) => h.group == path).map((h) => h.id));
      if (path.isEmpty) return;
      for (final child in all.where(
        (p) =>
            p.startsWith('$path/') &&
            !p.substring(path.length + 1).contains('/'),
      )) {
        node(child);
      }
    }

    for (final root in all.where((p) => !p.contains('/'))) {
      node(root);
    }
    return order;
  }

  void _pruneSelection() {
    final visible = _visibleHostOrder().toSet();
    selectedIds.removeWhere((id) => !visible.contains(id));
    if (anchorHostId != null && !visible.contains(anchorHostId)) {
      anchorHostId = null;
    }
    if (selectedHostId != null && !visible.contains(selectedHostId)) {
      selectedHostId = null;
    }
  }

  void selectHost(HostProfile h) {
    final keyboard = HardwareKeyboard.instance;
    final order = _visibleHostOrder();
    setState(() {
      selectedHostId = h.id;
      if (keyboard.isShiftPressed && anchorHostId != null) {
        final anchor = order.indexOf(anchorHostId!);
        final target = order.indexOf(h.id);
        if (anchor >= 0 && target >= 0) {
          final start = anchor < target ? anchor : target;
          final end = anchor < target ? target : anchor;
          selectedIds.addAll(order.sublist(start, end + 1));
        } else {
          selectedIds
            ..clear()
            ..add(h.id);
          anchorHostId = h.id;
        }
      } else if (keyboard.isMetaPressed || keyboard.isControlPressed) {
        if (!selectedIds.remove(h.id)) selectedIds.add(h.id);
        anchorHostId = h.id;
      } else {
        selectedIds
          ..clear()
          ..add(h.id);
        anchorHostId = h.id;
      }
    });
  }

  Future<void> batchFavorite(bool value) async {
    final ids = Set<String>.of(selectedIds);
    if (ids.isEmpty) return;
    final ok = await _setHostFavorite(ids, value);
    if (ok && mounted) setState(selectedIds.clear);
  }

  Future<void> batchDelete() async {
    final ids = Set<String>.of(selectedIds);
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除选中的 ${ids.length} 台主机？'),
        content: const Text('正在运行的会话和已验证的服务器指纹仍会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final deleted = await _deleteHosts(ids);
    if (deleted && mounted) setState(selectedIds.clear);
  }

  void connectHost(HostProfile h) {
    if (widget.onConnect != null) {
      widget.onConnect!(h);
    } else {
      Navigator.pop(context, h);
    }
  }

  IconData hostIcon(String icon) => hostIconFor(icon);

  Widget _sidebarGlyph(Widget child, {double size = 20}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(6),
    ),
    alignment: Alignment.center,
    child: child,
  );

  Widget _sidebarIcon({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
    onPressed: onPressed,
    icon: Icon(icon, size: 17),
  );

  Widget hostTile(HostProfile h, int depth) => _HostHoverRow(
    hostId: h.id,
    selected: selectedIds.contains(h.id),
    saving: saving,
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: saving
                ? null
                : () {
                    final now = (widget.clock ?? DateTime.now)();
                    final previous = _lastHostTapAt;
                    final doubleTap =
                        _lastHostTapId == h.id &&
                        previous != null &&
                        now.difference(previous) < kDoubleTapTimeout;
                    _lastHostTapId = h.id;
                    _lastHostTapAt = now;
                    if (doubleTap) {
                      _lastHostTapId = null;
                      _lastHostTapAt = null;
                      selectHost(h);
                      connectHost(h);
                      return;
                    }
                    selectHost(h);
                  },
            child: ListTile(
              dense: true,
              visualDensity: const VisualDensity(horizontal: -2, vertical: -4),
              minTileHeight: 40,
              minVerticalPadding: 0,
              titleAlignment: ListTileTitleAlignment.center,
              contentPadding: EdgeInsets.only(
                left: 26 + depth * 10.0,
                right: 2,
              ),
              minLeadingWidth: 20,
              horizontalTitleGap: 10,
              leading: _sidebarGlyph(
                h.favorite
                    ? Icon(
                        Icons.star_rounded,
                        size: 13,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : hostIconWidget(h.icon, size: 13),
              ),
              title: Tooltip(
                message: h.name,
                child: Text(
                  h.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ),
              subtitle: Builder(
                builder: (context) {
                  final meta =
                      '${h.username}@${h.host}:${h.port}'
                      '${h.jumpHostIds.isEmpty ? '' : ' · ${h.jumpHostIds.length} 台跳板'}'
                      '${h.tags.isEmpty ? '' : ' · ${h.tags.take(2).join(', ')}'}';
                  return Tooltip(
                    message: meta,
                    child: Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: '主机操作：${h.name}',
          onOpened: () => setState(() => selectedHostId = h.id),
          enabled: !saving,
          onSelected: (v) {
            if (v == 'connect') {
              connectHost(h);
            } else if (v == 'favorite') {
              unawaited(_setHostFavorite({h.id}, !h.favorite));
            } else if (v == 'edit') {
              edit(h);
            } else if (v == 'wiki') {
              editWiki(h);
            } else {
              remove(h);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'connect', child: Text('连接')),
            PopupMenuItem(
              value: 'favorite',
              child: Text(h.favorite ? '取消收藏' : '收藏主机'),
            ),
            const PopupMenuItem(value: 'edit', child: Text('编辑')),
            const PopupMenuItem(value: 'wiki', child: Text('服务器 Wiki')),
            const PopupMenuItem(value: 'delete', child: Text('删除')),
          ],
          child: SizedBox(
            width: 28,
            height: 40,
            child: Icon(
              Icons.more_vert,
              size: 16,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );

  bool _canMoveFolder(String source, String target) {
    if (source.isEmpty || target.isEmpty || source == target) return false;
    return !target.startsWith('$source/');
  }

  bool _folderExists(String path) => {
    ...folders,
    ...hosts.map((host) => host.group),
  }.any((folder) => folder == path || folder.startsWith('$path/'));

  Future<void> moveFolder(String source, String target) async {
    final store = widget.store;
    if (store is! FolderTreeStore || store is! FolderStore) return;
    if (!_canMoveFolder(source, target) || saving) return;
    if (!_folderExists(source)) {
      setState(() => error = '源文件夹不存在，请刷新列表');
      return;
    }
    if (!_folderExists(target)) {
      setState(() => error = '目标文件夹不存在，请刷新列表');
      return;
    }
    final leaf = source.split('/').last;
    final destination = '$target/$leaf';
    if ({
      ...folders,
      ...hosts.map((host) => host.group),
    }.any((path) => path == destination || path.startsWith('$destination/'))) {
      setState(() => error = '目标文件夹已存在「$leaf」');
      return;
    }
    setState(() => saving = true);
    try {
      if (store is FolderMoveStore) {
        final destination = await (store as FolderMoveStore).moveFolder(
          source,
          target,
        );
        unawaited(
          folderIcons
              .renamePrefix(source, destination)
              .catchError((Object _) {}),
        );
        final nextCollapsed = collapsed
            .map(
              (value) => value == source || value.startsWith('$source/')
                  ? '$destination${value.substring(source.length)}'
                  : value,
            )
            .toSet();
        collapsed
          ..clear()
          ..addAll(nextCollapsed);
        await load(silent: true);
        return;
      }
      final nextFolders = [
        for (final value in folders)
          value == source || value.startsWith('$source/')
              ? '$destination${value.substring(source.length)}'
              : value,
      ];
      final nextHosts = [
        for (final host in hosts)
          host.group == source || host.group.startsWith('$source/')
              ? HostProfile.fromJson({
                  ...host.toJson(),
                  'group': '$destination${host.group.substring(source.length)}',
                })
              : host,
      ];
      await (store as FolderStore).writeFolders(nextFolders);
      await store.write(nextHosts);
      unawaited(
        folderIcons.renamePrefix(source, destination).catchError((Object _) {}),
      );
      final nextCollapsed = collapsed
          .map(
            (value) => value == source || value.startsWith('$source/')
                ? '$destination${value.substring(source.length)}'
                : value,
          )
          .toSet();
      collapsed
        ..clear()
        ..addAll(nextCollapsed);
      await load();
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  bool get _folderDragEnabled => switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    _ => false,
  };

  Widget folderDragRow(String path, Widget tile) {
    if (path.isEmpty || !_folderDragEnabled) return tile;
    final draggable = Draggable<String>(
      data: 'folder:$path',
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            path.split('/').last,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ),
      child: tile,
    );
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          details.data.startsWith('folder:') &&
          _canMoveFolder(details.data.substring(7), path),
      onAcceptWithDetails: (details) {
        final source = details.data.substring(7);
        unawaited(moveFolder(source, path));
      },
      builder: (context, candidates, rejected) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: candidates.isNotEmpty
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
            width: 2,
          ),
        ),
        child: draggable,
      ),
    );
  }

  List<Widget> tree(List<HostProfile> visible, bool ready) {
    final paths = <String>{};
    for (final path in {...folders, ...hosts.map((h) => h.group)}) {
      if (path.isEmpty) {
        paths.add('');
        continue;
      }
      final parts = path.split('/');
      for (var i = 1; i <= parts.length; i++) {
        paths.add(parts.take(i).join('/'));
      }
    }
    final all = paths.toList()..sort();
    final filtered = query.isNotEmpty || favorites;
    bool within(String group, String path) =>
        group == path || (path.isNotEmpty && group.startsWith('$path/'));
    final widgets = <Widget>[];
    void node(String path, int depth) {
      final matches = visible.where((h) => within(h.group, path)).toList();
      if (filtered && matches.isEmpty) return;
      final open = !collapsed.contains(path) || filtered;
      widgets.add(
        folderDragRow(
          path,
          ListTile(
            dense: true,
            visualDensity: const VisualDensity(horizontal: -2, vertical: -4),
            minTileHeight: 34,
            minVerticalPadding: 0,
            contentPadding: EdgeInsets.only(left: 6 + depth * 10.0, right: 0),
            minLeadingWidth: 14,
            horizontalTitleGap: 3,
            leading: Icon(
              open ? Icons.expand_more : Icons.chevron_right,
              size: 15,
            ),
            title: Tooltip(
              message: path.isEmpty ? '未分类' : path,
              child: Row(
                children: [
                  hostIconWidget(folderIcons.iconFor(path), size: 15),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      path.isEmpty ? '未分类' : path.split('/').last,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${matches.length}',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ],
              ),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: '文件夹操作：${path.isEmpty ? "未分类" : path}',
              enabled: ready,
              onSelected: (v) {
                if (v == 'host') {
                  edit(null, path);
                } else if (v == 'folder') {
                  addFolder(path);
                } else if (v == 'icon') {
                  chooseFolderIcon(path);
                } else if (v == 'rename') {
                  renameFolder(path);
                } else {
                  deleteFolder(path);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'host', child: Text('添加主机')),
                if (widget.store is FolderStore)
                  const PopupMenuItem(value: 'folder', child: Text('新建子文件夹')),
                if (path.isNotEmpty)
                  const PopupMenuItem(value: 'icon', child: Text('修改图标')),
                if (path.isNotEmpty && widget.store is FolderTreeStore)
                  const PopupMenuItem(value: 'rename', child: Text('重命名')),
                if (path.isNotEmpty && widget.store is FolderTreeStore)
                  const PopupMenuItem(value: 'delete', child: Text('删除文件夹')),
              ],
              child: SizedBox(
                width: 26,
                height: 34,
                child: Icon(
                  Icons.more_vert,
                  size: 15,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            onTap: () => setState(() {
              if (!collapsed.remove(path)) collapsed.add(path);
              _pruneSelection();
            }),
          ),
        ),
      );
      if (!open) return;
      widgets.addAll(
        visible.where((h) => h.group == path).map((h) => hostTile(h, depth)),
      );
      if (path.isNotEmpty) {
        for (final child in all.where(
          (p) =>
              p.startsWith('$path/') &&
              !p.substring(path.length + 1).contains('/'),
        )) {
          node(child, depth + 1);
        }
      }
    }

    for (final root in all.where((p) => !p.contains('/'))) {
      node(root, 0);
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleHosts();
    final groups = {...folders, ...hosts.map((h) => h.group)}.toList()..sort();
    final ready = !loading && !saving && error == null;
    final allFolders = _namedFolderPaths();
    final allExpanded =
        allFolders.isNotEmpty &&
        allFolders.every((path) => !collapsed.contains(path));
    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 2, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '主机',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
              ),
              if (allFolders.isNotEmpty)
                _sidebarIcon(
                  tooltip: allExpanded ? '收起全部文件夹' : '展开全部文件夹',
                  icon: allExpanded ? Icons.unfold_less : Icons.unfold_more,
                  onPressed: ready ? _toggleAllFolders : null,
                ),
              _sidebarIcon(
                tooltip: '从其他平台导入',
                icon: Icons.upload_file_outlined,
                onPressed: ready ? importCsv : null,
              ),
              _sidebarIcon(
                tooltip: '导入 OpenSSH 配置',
                icon: Icons.file_open_outlined,
                onPressed: ready ? importConfig : null,
              ),
              _sidebarIcon(
                tooltip: '新建文件夹',
                icon: Icons.create_new_folder_outlined,
                onPressed: ready && widget.store is FolderStore
                    ? () => addFolder()
                    : null,
              ),
              _sidebarIcon(
                tooltip: '添加主机',
                icon: Icons.add,
                onPressed: ready ? () => edit() : null,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 17),
              prefixIconConstraints: BoxConstraints(
                minWidth: 34,
                minHeight: 34,
              ),
              hintText: '搜索主机、标签',
              contentPadding: EdgeInsets.symmetric(vertical: 8),
            ),
            style: const TextStyle(fontSize: 11.5),
            onChanged: (v) => setState(() {
              query = v;
              _pruneSelection();
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: Row(
            children: [
              FilterChip(
                label: const Text('收藏', style: TextStyle(fontSize: 10.5)),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                selected: favorites,
                onSelected: (v) => setState(() {
                  favorites = v;
                  _pruneSelection();
                }),
              ),
              const Spacer(),
              Text(
                '${visible.length} 台主机',
                style: const TextStyle(fontSize: 10),
              ),
            ],
          ),
        ),
        if (selectedIds.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 4, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '已选 ${selectedIds.length} 台',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                if (widget.onBatchConnect != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(40, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: ready
                        ? () {
                            final byId = {for (final h in hosts) h.id: h};
                            final selected = [
                              for (final id in _visibleHostOrder())
                                if (selectedIds.contains(id) &&
                                    byId[id] != null)
                                  byId[id]!,
                            ];
                            if (selected.isEmpty) return;
                            widget.onBatchConnect!(selected);
                            setState(selectedIds.clear);
                          }
                        : null,
                    child: const Text('连接'),
                  ),
                PopupMenuButton<String>(
                  tooltip: '更多批量操作',
                  enabled: ready,
                  padding: EdgeInsets.zero,
                  onSelected: (value) {
                    if (value == 'favorite') {
                      unawaited(batchFavorite(true));
                    } else if (value == 'unfavorite') {
                      unawaited(batchFavorite(false));
                    } else if (value == 'delete') {
                      unawaited(batchDelete());
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'favorite', child: Text('收藏所选')),
                    PopupMenuItem(value: 'unfavorite', child: Text('取消收藏所选')),
                    PopupMenuItem(value: 'delete', child: Text('删除所选')),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.more_horiz, size: 16),
                        SizedBox(width: 2),
                        Text('更多', style: TextStyle(fontSize: 11)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '清除选择',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(selectedIds.clear),
                ),
              ],
            ),
          ),
        if (saving) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error!),
                        TextButton(onPressed: load, child: const Text('重试')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  children: [
                    if (groups.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          '添加主机或文件夹，整理你的服务器。',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    if (visible.isEmpty && (query.isNotEmpty || favorites))
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('没有匹配的主机'),
                      ),
                    ...tree(visible, ready),
                  ],
                ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('主机管理')),
        body: body,
      ),
    );
  }
}

class _HostHoverRow extends StatefulWidget {
  final String hostId;
  final bool selected;
  final bool saving;
  final Widget child;
  const _HostHoverRow({
    required this.hostId,
    required this.selected,
    required this.saving,
    required this.child,
  });

  @override
  State<_HostHoverRow> createState() => _HostHoverRowState();
}

class _HostHoverRowState extends State<_HostHoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: Material(
        key: ValueKey('host-row-${widget.hostId}'),
        color: widget.selected
            ? scheme.primaryContainer
            : _hovered && !widget.saving
            ? scheme.onSurface.withValues(alpha: .08)
            : Colors.transparent,
        child: widget.child,
      ),
    );
  }
}
