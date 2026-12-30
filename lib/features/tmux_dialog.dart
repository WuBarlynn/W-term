import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../app/errors.dart';
import '../src/rust/api/client.dart' as native;

List<(String, int, bool)> parseTmuxSessions(String output) {
  final result = <(String, int, bool)>[];
  for (final raw in const LineSplitter().convert(output)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final parts = line.contains('\t')
        ? line.split('\t')
        : line.contains('|')
        ? line.split('|')
        : line.split(r'\t');
    if (parts.length < 3) continue;
    final name = parts[0].trim();
    if (name.isEmpty) continue;
    result.add((
      name,
      int.tryParse(parts[1].trim()) ?? 0,
      parts[2].trim() == '1',
    ));
  }
  return result;
}

class TmuxDialog extends StatefulWidget {
  final String connectionId, title;
  final bool embedded;
  final bool active;
  final VoidCallback? onAttached;
  final Future<String> Function(String connectionId, String command)? executor;
  const TmuxDialog({
    super.key,
    required this.connectionId,
    required this.title,
    this.embedded = false,
    this.active = true,
    this.onAttached,
    this.executor,
  });
  @override
  State<TmuxDialog> createState() => _TmuxDialogState();
}

class _TmuxDialogState extends State<TmuxDialog> {
  static const _list =
      'tmux list-sessions -F "#{session_name}\t#{session_windows}\t#{session_attached}" 2>&1';
  static final _noServer = RegExp(
    r'no server running|no sessions|no current session|failed to connect to server',
    caseSensitive: false,
  );
  List<(String, int, bool)> sessions = [];
  final selected = <String>{};
  bool loading = true, _loaded = false, _busy = false;
  String? error;
  Timer? refreshTimer;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) load();
    refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (widget.active && !_busy && mounted) load(silent: true);
    });
  }

  @override
  void didUpdateWidget(covariant TmuxDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectionId != widget.connectionId) {
      _generation++;
      _busy = false;
      sessions = [];
      selected.clear();
      _loaded = false;
      loading = true;
      error = null;
      if (widget.active) {
        load();
      } else if (mounted) {
        setState(() {});
      }
    } else if (!oldWidget.active && widget.active) {
      load(silent: sessions.isNotEmpty);
    }
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  bool _ownsTarget(int generation, String connectionId) =>
      mounted &&
      generation == _generation &&
      connectionId == widget.connectionId;

  Future<String> _runCommand(String command) {
    final connectionId = widget.connectionId;
    final executor = widget.executor;
    if (executor != null) return executor(connectionId, command);
    return native.runCommand(connectionId: connectionId, command: command);
  }

  Future<void> load({bool silent = false}) async {
    if (_busy) return;
    _busy = true;
    final generation = _generation;
    final connectionId = widget.connectionId;
    if (!silent && !_loaded && mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final output = await _runCommand(_list);
      final parsed = parseTmuxSessions(output);
      if (!mounted ||
          generation != _generation ||
          connectionId != widget.connectionId) {
        return;
      }
      final trimmed = output.trim();
      setState(() {
        sessions = parsed;
        _loaded = true;
        loading = false;
        selected.retainWhere(
          (name) => parsed.any((session) => session.$1 == name),
        );
        error =
            parsed.isEmpty && trimmed.isNotEmpty && !_noServer.hasMatch(trimmed)
            ? trimmed
            : null;
      });
    } catch (e) {
      if (mounted &&
          generation == _generation &&
          connectionId == widget.connectionId) {
        setState(() {
          loading = false;
          _loaded = true;
          error = userFacingError(e);
        });
      }
    } finally {
      if (generation == _generation) _busy = false;
      if (mounted && loading && generation == _generation) {
        setState(() => loading = false);
      }
    }
  }

  bool _looksLikeError(String output) {
    final lower = output.toLowerCase();
    return lower.contains('command not found') ||
        lower.contains('duplicate session') ||
        lower.contains("can't find") ||
        lower.contains('no such session') ||
        lower.contains('no server running') ||
        lower.contains('invalid') ||
        lower.contains('usage:') ||
        lower.contains('tmux:');
  }

  Future<void> _run(String command, String success) async {
    try {
      final output = (await _runCommand(command)).trim();
      if (!mounted) return;
      if (_looksLikeError(output)) {
        setState(() => error = output);
        await load(silent: true);
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
      await load(silent: true);
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    }
  }

  Future<void> create() async {
    final generation = _generation;
    final connectionId = widget.connectionId;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新建 tmux 会话'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '会话名称',
            helperText: '仅允许字母、数字、下划线、点和短横线',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    final value = name?.trim() ?? '';
    if (value.isEmpty) return;
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(value)) {
      setState(() => error = 'tmux 会话名称无效');
      return;
    }
    if (!_ownsTarget(generation, connectionId)) {
      if (mounted) setState(() => error = '目标连接已变化，未创建会话');
      return;
    }
    await _run("tmux new-session -d -s '$value'", '已创建 tmux 会话 $value');
  }

  Future<void> attach(String name) async {
    final generation = _generation;
    final connectionId = widget.connectionId;
    if (!_ownsTarget(generation, connectionId)) return;
    await native.writeTerminal(
      connectionId: connectionId,
      bytes: utf8.encode("tmux attach -t '$name'\n"),
    );
    if (!mounted) return;
    if (widget.embedded) {
      widget.onAttached?.call();
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> rename(String oldName) async {
    final controller = TextEditingController(text: oldName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名 tmux 会话'),
        content: TextField(controller: controller, autofocus: true),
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
    final value = name?.trim() ?? '';
    if (value.isEmpty) return;
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(value)) {
      setState(() => error = 'tmux 会话名称无效');
      return;
    }
    await _run("tmux rename-session -t '$oldName' '$value'", '已重命名 tmux 会话');
  }

  Future<void> kill(String name) async {
    final generation = _generation;
    final connectionId = widget.connectionId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('结束 tmux 会话 $name？'),
        content: const Text('该会话中的程序会结束，此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('结束'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!_ownsTarget(generation, connectionId)) {
      if (mounted) setState(() => error = '目标连接已变化，未结束会话');
      return;
    }
    await _run("tmux kill-session -t '$name'", '已结束 tmux 会话');
  }

  Future<void> killSelected() async {
    if (selected.isEmpty) return;
    final generation = _generation;
    final connectionId = widget.connectionId;
    final names = selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('结束 ${names.length} 个 tmux 会话？'),
        content: Text(
          '以下会话中的程序会结束，此操作不可撤销：\n\n'
          '${names.map((name) => '· $name').join('\n')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('全部结束'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!_ownsTarget(generation, connectionId)) {
      if (mounted) setState(() => error = '目标连接已变化，未结束会话');
      return;
    }
    setState(() => loading = true);
    try {
      for (final name in names) {
        if (!_ownsTarget(generation, connectionId)) {
          if (mounted) setState(() => error = '目标连接已变化，未结束会话');
          return;
        }
        await _runCommand("tmux kill-session -t '$name'");
      }
      selected.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已结束 ${names.length} 个 tmux 会话')),
        );
      }
      await load(silent: true);
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget _body(BuildContext context) => Column(
    children: [
      Row(
        children: [
          const Text('每 5 秒刷新', style: TextStyle(fontSize: 12)),
          if (selected.isNotEmpty)
            TextButton(
              onPressed: loading ? null : killSelected,
              child: Text('结束所选（${selected.length}）'),
            ),
          const Spacer(),
          IconButton(
            tooltip: '刷新',
            onPressed: loading || _busy ? null : () => load(silent: true),
            icon: const Icon(Icons.refresh),
          ),
          FilledButton.icon(
            onPressed: loading || _busy ? null : create,
            icon: const Icon(Icons.add, size: 16),
            label: const Text('新建'),
          ),
        ],
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 8),
      Expanded(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : sessions.isEmpty
            ? const Center(child: Text('没有运行中的 tmux 会话'))
            : ListView(
                children: [
                  for (final (name, windows, attached) in sessions)
                    ListTile(
                      leading: Checkbox(
                        value: selected.contains(name),
                        onChanged: loading
                            ? null
                            : (value) => setState(() {
                                if (value == true) {
                                  selected.add(name);
                                } else {
                                  selected.remove(name);
                                }
                              }),
                      ),
                      title: Row(
                        children: [
                          Icon(
                            attached ? Icons.link : Icons.link_off,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Text(name),
                        ],
                      ),
                      subtitle: Text('$windows 个窗口${attached ? ' · 已连接' : ''}'),
                      onTap: () => attach(name),
                      trailing: PopupMenuButton<String>(
                        tooltip: '会话操作',
                        onSelected: (value) {
                          if (value == 'attach') attach(name);
                          if (value == 'detach') {
                            _run(
                              "tmux detach-client -s '$name' 2>/dev/null || true",
                              '已分离 tmux 客户端',
                            );
                          }
                          if (value == 'rename') rename(name);
                          if (value == 'kill') kill(name);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'attach', child: Text('进入')),
                          PopupMenuItem(value: 'detach', child: Text('分离客户端')),
                          PopupMenuItem(value: 'rename', child: Text('重命名')),
                          PopupMenuItem(value: 'kill', child: Text('结束会话')),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return Material(
        key: const ValueKey('tmux-panel'),
        color: Colors.transparent,
        child: _body(context),
      );
    }
    return AlertDialog(
      title: Text('tmux 会话 · ${widget.title}'),
      content: SizedBox(width: 560, height: 420, child: _body(context)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
