import 'dart:async';

import 'package:flutter/material.dart';

import '../app/host_store.dart';
import '../app/host_icons.dart';
import '../app/online_icons.dart';
import '../app/identity_store.dart';
import '../app/errors.dart';
import '../app/proxy_store.dart';
import '../src/rust/api/proxy.dart' show ProxyProfile;
import 'identities_pane.dart';

class HostEditor extends StatefulWidget {
  final HostProfile? profile;
  final IdentityStore? credentials;
  final String initialGroup;
  final List<String> folders;
  final List<HostProfile> candidates;
  final ConnectionProxyStore? proxies;
  final List<ProxyProfile> proxyProfiles;
  final String proxyBinding;

  /// A link-prefilled form starts as a new record even though it carries a
  /// generated id; only saved records get the edit baseline.
  final bool startsAsNew;
  const HostEditor({
    super.key,
    this.profile,
    this.credentials,
    this.initialGroup = '',
    this.folders = const [],
    this.candidates = const [],
    this.proxies,
    this.proxyProfiles = const [],
    this.proxyBinding = '',
    this.startsAsNew = false,
  });
  @override
  State<HostEditor> createState() => _HostEditorState();
}

class _HostEditorState extends State<HostEditor> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController();
  late final startup = TextEditingController(
    text: widget.profile?.startupCommand ?? '',
  );
  late final environment = TextEditingController(
    text: widget.profile?.environment.join('\n') ?? '',
  );
  List<SavedIdentity> identities = [];
  late List<String> jumpHostIds = [...?widget.profile?.jumpHostIds];

  /// Set after the host record was written once, so retrying a failed proxy
  /// binding updates that record instead of creating a second host.
  HostProfile? _savedHost;

  /// Host and identity are already committed; only the proxy binding failed.
  /// The form freezes so edits cannot be silently dropped.
  bool _pendingProxyOnly = false;
  late String proxyBinding = widget.proxyBinding;
  bool staleProxy = false;
  late String icon = widget.profile?.icon ?? '';
  late String mode = widget.profile?.identityId.isNotEmpty == true
      ? 'saved'
      : widget.credentials != null
      ? 'password'
      : 'prompt';
  late String identityId = widget.profile?.identityId ?? '';
  bool busy = false, loading = false;
  String? error;

  /// While only the proxy binding is pending, the committed host fields are
  /// frozen so the form cannot accept edits it will not save.
  bool get _frozen => busy || _pendingProxyOnly;

  @override
  void initState() {
    super.initState();
    if (proxyBinding.isNotEmpty &&
        proxyBinding != 'direct' &&
        !widget.proxyProfiles.any((p) => p.id == proxyBinding)) {
      staleProxy = true;
      proxyBinding = '';
    }
    loadIdentities();
  }

  Future<void> loadIdentities() async {
    if (widget.credentials == null) return;
    setState(() => loading = true);
    try {
      final items = await widget.credentials!.identities();
      if (mounted) setState(() => identities = items);
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> addIdentity() async {
    final draft = await showDialog<IdentityDraft>(
      context: context,
      builder: (_) => const IdentityEditor(),
    );
    if (draft == null) return;
    if (!mounted) {
      draft.clear();
      return;
    }
    setState(() => busy = true);
    try {
      final id = await widget.credentials!.saveIdentity(draft);
      await loadIdentities();
      if (mounted) {
        setState(() {
          identityId = id;
          mode = 'saved';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      draft.clear();
      if (mounted) setState(() => busy = false);
    }
  }

  bool _leadsBack(HostProfile candidate) {
    final targetId = widget.profile?.id;
    if (targetId == null) return false;
    final byId = {for (final h in widget.candidates) h.id: h};
    final seen = <String>{};
    bool walk(String id) {
      if (id == targetId) return true;
      if (!seen.add(id)) return true;
      final host = byId[id];
      if (host == null) return true;
      return host.jumpHostIds.any(walk);
    }

    return walk(candidate.id);
  }

  Future<void> addJumpHost() async {
    final currentId = widget.profile?.id;
    final available = widget.candidates
        .where(
          (h) =>
              h.id != currentId &&
              !jumpHostIds.contains(h.id) &&
              !_leadsBack(h),
        )
        .toList();
    if (available.isEmpty) {
      setState(() => error = '没有可添加的跳板主机；请先保存要作为跳板的主机');
      return;
    }
    final picked = await showDialog<HostProfile>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加跳板'),
        content: SizedBox(
          width: 380,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final host in available)
                ListTile(
                  dense: true,
                  title: Text(host.name),
                  subtitle: Text(
                    '${host.username}@${host.host}:${host.port}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(context, host),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        jumpHostIds.add(picked.id);
        error = null;
      });
    }
  }

  /// Retry only the proxy binding after the host and identity were committed.
  Future<void> _retryProxyOnly() async {
    final saved = _savedHost;
    if (saved == null || widget.proxies == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.proxies!.setHostProxyBinding(saved.id, proxyBinding);
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              '主机与身份已保存，代理仍未生效：${userFacingError(e)}。'
              '可修改代理后再次重试。',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Closing after the host was written must not look like a cancelled save.
  Future<void> _close() async {
    if (!_pendingProxyOnly) {
      Navigator.pop(context);
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('主机已保存'),
        content: const Text('主机与身份已保存，代理尚未生效。关闭后可在主机设置中重新选择代理。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('留在此处'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  Future<void> submit() async {
    if (busy || loading) return;
    if (_pendingProxyOnly) {
      await _retryProxyOnly();
      return;
    }
    if (!form.currentState!.validate()) return;
    if (mode == 'saved' && !identities.any((i) => i.id == identityId)) {
      setState(() => error = '请选择有效身份');
      return;
    }
    final chosen = identities.where((i) => i.id == identityId).firstOrNull;
    final base = _savedHost ?? (widget.startsAsNew ? null : widget.profile);
    late final HostProfile profile;
    try {
      profile = HostProfile(
        id: base?.id ?? HostProfile.newId(),
        name: fields[0].text.trim(),
        host: fields[1].text.trim(),
        port: int.parse(fields[2].text),
        username: mode == 'saved' ? chosen!.username : fields[3].text.trim(),
        group: fields[4].text.trim(),
        tags: fields[5].text
            .split(RegExp('[,，]'))
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)
            .toSet()
            .toList(),
        favorite: base?.favorite ?? false,
        identityId: mode == 'saved' ? identityId : (base?.identityId ?? ''),
        jumpHostIds: jumpHostIds,
        startupCommand: startup.text.trim(),
        environment: environment.text
            .split('\n')
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty && !line.startsWith('#'))
            .toList(),
        wiki: base?.wiki ?? '',
        icon: icon,
      );
    } on FormatException catch (e) {
      setState(() => error = e.message);
      return;
    }
    // The credential draft belongs to the first save only; a retry updates the
    // record that was already written.
    final draft = mode == 'password' && _savedHost == null
        ? IdentityDraft(
            name: '${profile.name} · ${profile.username}',
            username: profile.username,
            kind: 'password',
            password: password.text,
          )
        : null;
    setState(() => busy = true);
    try {
      final saved = widget.credentials == null
          ? profile
          : await widget.credentials!.saveHost(profile, draft, baseline: base);
      _savedHost = saved;
      if (widget.proxies != null) {
        try {
          await widget.proxies!.setHostProxyBinding(saved.id, proxyBinding);
        } catch (e) {
          if (mounted) {
            setState(() {
              _pendingProxyOnly = true;
              password.clear();
              error =
                  '主机与身份已保存，但代理设置失败：${userFacingError(e)}。'
                  '表单已冻结，点击“重试代理绑定”只重试代理，不会重复保存主机或身份。';
            });
          }
          return;
        }
      }
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      draft?.clear();
      if (mounted) setState(() => busy = false);
    }
  }

  late final fields = [
    widget.profile?.name ?? '',
    widget.profile?.host ?? '',
    '${widget.profile?.port ?? 22}',
    widget.profile?.username ?? '',
    widget.profile?.group ?? widget.initialGroup,
    widget.profile?.tags.join(', ') ?? '',
  ].map((v) => TextEditingController(text: v)).toList();
  Future<void> pickIcon() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => HostIconPickerDialog(selected: icon),
    );
    if (result != null && mounted) setState(() => icon = result);
  }

  @override
  void dispose() {
    for (final field in fields) {
      field.dispose();
    }
    password.clear();
    password.dispose();
    startup.dispose();
    environment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !_pendingProxyOnly,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !busy) unawaited(_close());
    },
    child: AlertDialog(
      title: Text(
        widget.profile == null || widget.startsAsNew ? '添加主机' : '编辑主机',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < fields.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: TextFormField(
                      controller: fields[i],
                      enabled: !_frozen && !(i == 3 && mode == 'saved'),
                      autocorrect: false,
                      keyboardType: i == 2
                          ? TextInputType.number
                          : TextInputType.text,
                      decoration: InputDecoration(
                        labelText: [
                          '名称',
                          '主机地址',
                          '端口',
                          '用户名',
                          '文件夹 / 分类（可选）',
                          '标签（逗号分隔）',
                        ][i],
                        suffixIcon: i == 4 && widget.folders.isNotEmpty
                            ? PopupMenuButton<String>(
                                tooltip: '选择文件夹',
                                icon: const Icon(Icons.folder_open, size: 18),
                                onSelected: (v) => fields[4].text = v,
                                itemBuilder: (_) => widget.folders
                                    .map(
                                      (f) => PopupMenuItem(
                                        value: f,
                                        child: Text(f),
                                      ),
                                    )
                                    .toList(),
                              )
                            : null,
                      ),
                      validator: (value) {
                        if (i == 3 && mode == 'saved') return null;
                        if (i == 4 &&
                            value != null &&
                            value.isNotEmpty &&
                            value
                                .split('/')
                                .any(
                                  (p) =>
                                      p.trim().isEmpty || p == '.' || p == '..',
                                )) {
                          return '使用 / 分隔文件夹，每段名称不能为空';
                        }
                        if (i < 4 && (value == null || value.trim().isEmpty)) {
                          return '此项不能为空';
                        }
                        if (i == 2) {
                          final p = int.tryParse(value ?? '');
                          if (p == null || p < 1 || p > 65535) {
                            return '端口必须为 1–65535';
                          }
                        }
                        return null;
                      },
                    ),
                  ),
                const Divider(height: 24),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _frozen ? null : pickIcon,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: '连接图标',
                      suffixIcon: Icon(Icons.search, size: 18),
                    ),
                    child: Row(
                      children: [
                        hostIconWidget(icon, size: 20),
                        const SizedBox(width: 10),
                        Text(
                          hostIconOption(icon)?.name ?? '默认服务器',
                          style: const TextStyle(fontSize: 14),
                        ),
                        const Spacer(),
                        const Text('搜索图标', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: startup,
                  enabled: !_frozen,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '启动命令（可选）',
                    helperText: '连接成功后自动执行，行首会加空格以避免污染 shell 历史',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.length > 16 * 1024) return '启动命令不能超过 16 KiB';
                    if (text.contains('\n') || text.contains('\r')) {
                      return '启动命令必须为单行';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: environment,
                  enabled: !_frozen,
                  autocorrect: false,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '环境变量（可选）',
                    helperText: '每行 KEY=VALUE；# 开头为注释；最多 64 项',
                  ),
                  validator: (value) {
                    final lines = (value ?? '')
                        .split('\n')
                        .map((line) => line.trim())
                        .where(
                          (line) => line.isNotEmpty && !line.startsWith('#'),
                        )
                        .toList();
                    if (lines.length > 64) return '环境变量最多 64 项';
                    final key = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*=');
                    for (final line in lines) {
                      if (line.length > 4096 || !key.hasMatch(line)) {
                        return '环境变量格式必须为 KEY=VALUE';
                      }
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                if (widget.credentials != null) ...[
                  if (loading) const LinearProgressIndicator(),
                  DropdownButtonFormField<String>(
                    key: ValueKey(mode),
                    initialValue: mode,
                    decoration: const InputDecoration(labelText: '认证方式'),
                    items: const [
                      DropdownMenuItem(value: 'password', child: Text('保存密码')),
                      DropdownMenuItem(
                        value: 'saved',
                        child: Text('使用保存的身份 / 私钥'),
                      ),
                    ],
                    onChanged: _frozen ? null : (v) => setState(() => mode = v!),
                  ),
                  const SizedBox(height: 12),
                  if (mode == 'password')
                    TextFormField(
                      controller: password,
                      enabled: !_frozen,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: '连接密码（加密保存）',
                      ),
                      validator: (v) => v == null || v.isEmpty ? '请输入密码' : null,
                    ),
                  if (mode == 'saved')
                    DropdownButtonFormField<String>(
                      key: ValueKey('$identityId-${identities.length}'),
                      initialValue: identities.any((i) => i.id == identityId)
                          ? identityId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '选择身份'),
                      items: identities
                          .map(
                            (i) => DropdownMenuItem(
                              value: i.id,
                              child: Text(
                                '${i.name} · ${i.username}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _frozen
                          ? null
                          : (v) => setState(() {
                              identityId = v!;
                              fields[3].text = identities
                                  .firstWhere((i) => i.id == v)
                                  .username;
                            }),
                    ),
                  TextButton.icon(
                    onPressed: _frozen ? null : addIdentity,
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('添加身份 / 私钥'),
                  ),
                ],
                if (widget.proxies != null) ...[
                  const Divider(height: 28),
                  Text(
                    '连接代理（仅第一跳）',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: proxyBinding,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      helperText: '代理只用于直连第一跳；跳板后的目标由上一跳访问。',
                      helperMaxLines: 2,
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('继承默认代理')),
                      const DropdownMenuItem(
                        value: 'direct',
                        child: Text('直连（不使用代理）'),
                      ),
                      for (final profile in widget.proxyProfiles)
                        DropdownMenuItem(
                          value: profile.id,
                          child: Text(
                            '${profile.name} · ${profile.mode.toUpperCase()} ${profile.host}:${profile.port}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(() => proxyBinding = value!),
                  ),
                  if (staleProxy)
                    Text(
                      '此前指定的代理已不存在，已改为继承默认代理；请重新选择。',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
                if (widget.credentials != null) ...[
                  const Divider(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '跳板路线',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        '${jumpHostIds.length}/4',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  if (jumpHostIds.isEmpty)
                    Text(
                      '默认直接连接目标主机。可选择已保存主机按顺序作为跳板。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  for (var i = 0; i < jumpHostIds.length; i++)
                    Builder(
                      builder: (context) {
                        final host = widget.candidates
                            .where((h) => h.id == jumpHostIds[i])
                            .firstOrNull;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 12,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          title: Text(host?.name ?? '主机已删除'),
                          subtitle: Text(
                            host == null
                                ? '请移除该项并重新选择跳板'
                                : '${host.username}@${host.host}:${host.port}',
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: '上移',
                                icon: const Icon(Icons.arrow_upward, size: 18),
                                onPressed: _frozen || i == 0
                                    ? null
                                    : () => setState(() {
                                        final id = jumpHostIds.removeAt(i);
                                        jumpHostIds.insert(i - 1, id);
                                      }),
                              ),
                              IconButton(
                                tooltip: '下移',
                                icon: const Icon(
                                  Icons.arrow_downward,
                                  size: 18,
                                ),
                                onPressed: _frozen || i == jumpHostIds.length - 1
                                    ? null
                                    : () => setState(() {
                                        final id = jumpHostIds.removeAt(i);
                                        jumpHostIds.insert(i + 1, id);
                                      }),
                              ),
                              IconButton(
                                tooltip: '移除跳板',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: _frozen
                                    ? null
                                    : () => setState(
                                        () => jumpHostIds.removeAt(i),
                                      ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _frozen || jumpHostIds.length >= 4
                          ? null
                          : addJumpHost,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('添加跳板'),
                    ),
                  ),
                  const Divider(height: 20),
                ],
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : _close,
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: busy || loading ? null : submit,
          child: Text(_pendingProxyOnly ? '重试代理绑定' : '保存'),
        ),
      ],
    ),
  );
}

class HostIconPickerDialog extends StatefulWidget {
  final String selected;
  const HostIconPickerDialog({super.key, required this.selected});
  @override
  State<HostIconPickerDialog> createState() => HostIconPickerDialogState();
}

class HostIconPickerDialogState extends State<HostIconPickerDialog> {
  final search = TextEditingController();
  late List<HostIconOption> options = searchHostIcons('');
  List<OnlineIcon> online = const [];
  bool showOnline = false, onlineLoading = false;
  String? onlineError;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> searchOnline() async {
    setState(() {
      onlineLoading = true;
      onlineError = null;
      showOnline = true;
    });
    try {
      final result = await searchOnlineIcons(search.text);
      if (mounted) setState(() => online = result);
    } catch (e) {
      if (mounted) setState(() => onlineError = '$e');
    } finally {
      if (mounted) setState(() => onlineLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('连接图标'),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: search,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search, size: 18),
                hintText: '搜索图标名称或关键词，例如 数据库、docker、云',
              ),
              onChanged: (value) => setState(() {
                options = searchHostIcons(value);
                showOnline = false;
              }),
            ),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '内置图标；在线图标来自 Iconify，需要网络',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
                TextButton.icon(
                  onPressed: onlineLoading ? null : searchOnline,
                  icon: onlineLoading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.public, size: 16),
                  label: const Text('在线搜索'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: showOnline
                  ? onlineLoading
                        ? const Center(child: CircularProgressIndicator())
                        : onlineError != null
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  onlineError!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton(
                                  onPressed: searchOnline,
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          )
                        : online.isEmpty
                        ? const Center(child: Text('没有匹配的在线图标'))
                        : GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 5,
                                  mainAxisExtent: 72,
                                ),
                            itemCount: online.length,
                            itemBuilder: (context, index) {
                              final icon = online[index];
                              return Tooltip(
                                message: icon.name,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => Navigator.pop(
                                    context,
                                    onlineIconFromSearchResult(icon.name),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Image.network(
                                      icon.png.toString(),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          )
                  : options.isEmpty
                  ? const Center(child: Text('没有匹配的图标'))
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 6,
                            mainAxisExtent: 72,
                          ),
                      itemCount: options.length,
                      itemBuilder: (context, index) {
                        final option = options[index];
                        final active = option.key == widget.selected;
                        return Tooltip(
                          message: option.name,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => Navigator.pop(context, option.key),
                            child: Container(
                              margin: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                color: active
                                    ? Theme.of(context)
                                          .colorScheme
                                          .primaryContainer
                                    : null,
                                border: Border.all(
                                  color: active
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context)
                                            .colorScheme
                                            .outlineVariant,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(option.icon, size: 22),
                                  const SizedBox(height: 5),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Text(
                                      option.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    );
  }
}
