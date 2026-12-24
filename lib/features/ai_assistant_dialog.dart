import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/ai_assistant.dart';
import '../app/ai_history.dart';
import '../app/file_export.dart';
import '../app/font_catalog.dart';
import '../app/background_terminal.dart';
import '../app/errors.dart';
import '../app/terminal_session.dart';
import '../app/temporary_directory.dart';

class AiSettingsDialog extends StatefulWidget {
  final AiSettings settings;
  const AiSettingsDialog({super.key, required this.settings});
  @override
  State<AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<AiSettingsDialog> {
  late final base = TextEditingController(text: widget.settings.baseUrl);
  late final model = TextEditingController(text: widget.settings.model);
  late final key = TextEditingController(text: widget.settings.apiKey);
  late final prompt = TextEditingController(text: widget.settings.systemPrompt);
  late final contextLines = TextEditingController(
    text: '${widget.settings.contextLines}',
  );
  late final timeout = TextEditingController(
    text: '${widget.settings.timeoutSeconds}',
  );
  late AiPermission permission = widget.settings.permission;
  late String providerId = _providerFor(widget.settings.baseUrl);
  List<AiProfile> profiles = [];
  late String activeId = 'default';
  bool profilesReady = false, saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    final set = await const AiStore().loadProfiles();
    if (!mounted) return;
    setState(() {
      profiles = set.profiles;
      activeId = set.active?.id ?? profiles.first.id;
      profilesReady = true;
      _apply(set.active?.settings ?? widget.settings);
    });
  }

  String _providerFor(String baseUrl) {
    final normalized = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    for (final preset in aiProviderPresets) {
      if (preset.baseUrl.replaceFirst(RegExp(r'/+$'), '') == normalized) {
        return preset.id;
      }
    }
    return 'custom';
  }

  void _apply(AiSettings value) {
    base.text = value.baseUrl;
    model.text = value.model;
    key.text = value.apiKey;
    prompt.text = value.systemPrompt;
    contextLines.text = '${value.contextLines}';
    timeout.text = '${value.timeoutSeconds}';
    permission = value.permission;
    providerId = _providerFor(value.baseUrl);
  }

  AiSettings _current() => AiSettings(
    baseUrl: base.text.trim(),
    model: model.text.trim(),
    apiKey: key.text.trim(),
    systemPrompt: prompt.text.trim().isEmpty
        ? const AiSettings().systemPrompt
        : prompt.text.trim(),
    contextLines: int.tryParse(contextLines.text) ?? 0,
    timeoutSeconds: int.tryParse(timeout.text) ?? 60,
    permission: permission,
  );

  Future<void> _addProfile() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新增 AI 环境'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: '环境名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    final value = name?.trim() ?? '';
    if (value.isEmpty || !mounted) return;
    final profile = AiProfile(
      id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
      name: value,
      settings: _current(),
    );
    setState(() {
      profiles = [...profiles, profile];
      activeId = profile.id;
    });
  }

  Future<void> _deleteProfile() async {
    if (profiles.length <= 1) return;
    final profile = profiles.where((item) => item.id == activeId).firstOrNull;
    if (profile == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 AI 环境 ${profile.name}？'),
        content: const Text('删除后会从跨平台 AI 配置中移除（下次同步生效）。'),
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
    final remaining = profiles.where((item) => item.id != activeId).toList();
    setState(() {
      profiles = remaining;
      activeId = remaining.first.id;
      _apply(remaining.first.settings);
    });
  }

  @override
  void dispose() {
    base.dispose();
    model.dispose();
    key.dispose();
    prompt.dispose();
    contextLines.dispose();
    timeout.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final baseUrl = base.text.trim();
    final modelName = model.text.trim();
    final contextCount = int.tryParse(contextLines.text);
    final timeoutSeconds = int.tryParse(timeout.text);
    if (!baseUrl.startsWith('http://') && !baseUrl.startsWith('https://')) {
      setState(() => error = '接口地址必须为 http/https URL');
      return;
    }
    if (modelName.isEmpty ||
        contextCount == null ||
        contextCount < 0 ||
        contextCount > 5000 ||
        timeoutSeconds == null ||
        timeoutSeconds < 5 ||
        timeoutSeconds > 300) {
      setState(() => error = '模型、上下文行数（0 表示全部，最多 5000）或超时参数无效');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final next = AiSettings(
      baseUrl: baseUrl,
      model: modelName,
      apiKey: key.text.trim(),
      systemPrompt: prompt.text.trim().isEmpty
          ? const AiSettings().systemPrompt
          : prompt.text.trim(),
      contextLines: contextCount,
      timeoutSeconds: timeoutSeconds,
      permission: permission,
    );
    try {
      final updated = [
        for (final profile in profiles)
          profile.id == activeId
              ? AiProfile(id: profile.id, name: profile.name, settings: next)
              : profile,
      ];
      if (updated.isEmpty) {
        updated.add(AiProfile(id: 'default', name: '默认环境', settings: next));
      }
      await const AiStore().saveProfiles(
        AiProfileSet(
          profiles: updated,
          activeId: updated.any((profile) => profile.id == activeId)
              ? activeId
              : updated.first.id,
        ),
      );
      if (mounted) Navigator.pop(context, next);
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('AI 助手设置'),
    content: SizedBox(
      width: 560,
      height: 520,
      child: SingleChildScrollView(
        child: Column(
          children: [
            if (profilesReady)
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: activeId,
                      decoration: const InputDecoration(labelText: 'AI 环境'),
                      items: [
                        for (final profile in profiles)
                          DropdownMenuItem(
                            value: profile.id,
                            child: Text(profile.name),
                          ),
                      ],
                      onChanged: saving
                          ? null
                          : (value) {
                              final profile = profiles
                                  .where((item) => item.id == value)
                                  .firstOrNull;
                              if (profile == null) return;
                              setState(() {
                                activeId = profile.id;
                                _apply(profile.settings);
                              });
                            },
                    ),
                  ),
                  IconButton(
                    tooltip: '新增 AI 环境',
                    onPressed: saving ? null : _addProfile,
                    icon: const Icon(Icons.add, size: 18),
                  ),
                  IconButton(
                    tooltip: '删除当前环境',
                    onPressed: saving || profiles.length <= 1
                        ? null
                        : _deleteProfile,
                    icon: const Icon(Icons.delete_outline, size: 18),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('ai-provider-$providerId'),
              initialValue: providerId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '服务商预设'),
              items: [
                for (final preset in aiProviderPresets)
                  DropdownMenuItem(value: preset.id, child: Text(preset.name)),
                const DropdownMenuItem(
                  value: 'custom',
                  child: Text('自定义（OpenAI 兼容）'),
                ),
              ],
              onChanged: saving
                  ? null
                  : (value) {
                      if (value == null || value == 'custom') {
                        setState(() => providerId = 'custom');
                        return;
                      }
                      final preset = aiProviderPresets
                          .where((item) => item.id == value)
                          .firstOrNull;
                      if (preset == null) return;
                      setState(() {
                        providerId = preset.id;
                        base.text = preset.baseUrl;
                        model.text = preset.defaultModel;
                      });
                    },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: base,
              onChanged: (_) {
                final next = _providerFor(base.text);
                if (next != providerId) setState(() => providerId = next);
              },
              decoration: InputDecoration(
                labelText: 'OpenAI 兼容接口地址',
                hintText: 'https://api.openai.com/v1',
                helperText: '支持 OpenAI / DeepSeek / 通义 / Kimi / 智谱 / SiliconFlow / OpenRouter / Ollama 等兼容接口',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: model,
              decoration: const InputDecoration(labelText: '模型'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: key,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'API Key',
                helperText: '保存在系统安全存储，并在 GitHub 同步空间内端到端加密共享',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: contextLines,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '附带最近行数（0 = 全部）',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: timeout,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '超时（秒）'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AiPermission>(
              initialValue: permission,
              decoration: const InputDecoration(labelText: '命令权限'),
              items: const [
                DropdownMenuItem(value: AiPermission.ask, child: Text('每次询问')),
                DropdownMenuItem(
                  value: AiPermission.readOnly,
                  child: Text('只读命令自动批准'),
                ),
                DropdownMenuItem(
                  value: AiPermission.full,
                  child: Text('完全访问（自动执行）'),
                ),
              ],
              onChanged: (value) =>
                  setState(() => permission = value ?? AiPermission.ask),
            ),
            if (permission == AiPermission.readOnly)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  '只自动批准少量参数受限的诊断命令；高危操作始终需要审批。',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            if (permission == AiPermission.full)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '一般命令自动执行；高危操作（删除、停止/重启服务与容器、重定向、管道组合等）仍会强制弹出审批。仅在确有必要时使用。',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: prompt,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: '系统提示词',
                alignLabelWithHint: true,
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: saving ? null : save, child: const Text('保存')),
    ],
  );
}

class AiAssistantDialog extends StatelessWidget {
  final TerminalSession session;
  final BackgroundTerminal? backgroundTerminal;
  final AiHistoryStorage? historyStore;
  const AiAssistantDialog({
    super.key,
    required this.session,
    this.backgroundTerminal,
    this.historyStore,
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
    content: SizedBox(
      width: 760,
      height: 560,
      child: AiAssistantPanel(
        session: session,
        backgroundTerminal: backgroundTerminal,
        historyStore: historyStore,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}

class AiAssistantPanel extends StatefulWidget {
  final TerminalSession session;
  final BackgroundTerminal? backgroundTerminal;
  final AiHistoryStorage? historyStore;
  final VoidCallback? onOpenBackground;
  final bool active;
  const AiAssistantPanel({
    super.key,
    required this.session,
    this.backgroundTerminal,
    this.historyStore,
    this.onOpenBackground,
    this.active = true,
  });

  @override
  State<AiAssistantPanel> createState() => _AiAssistantPanelState();
}

class _AiAssistantPanelState extends State<AiAssistantPanel> {
  final input = TextEditingController();
  final scroll = ScrollController();
  late final FocusNode inputFocus;
  final messages = <_AiMessage>[];
  final conversations = <AiConversation>[];
  String? activeConversationId;
  AiSettings settings = const AiSettings();
  bool loading = true, busy = false, fullContext = true;
  bool _historyReloadPending = false, _settingsReloadPending = false;
  Future<void> _saveChain = Future<void>.value();
  String? error;
  AiRequestController? _request;

  BackgroundTerminal get _background =>
      widget.backgroundTerminal ?? backgroundTerminal;

  @override
  void initState() {
    super.initState();
    inputFocus = FocusNode(onKeyEvent: _onInputKey);
    aiHistoryRevision.addListener(_historyRevisionChanged);
    aiConfigRevision.addListener(_configRevisionChanged);
    _load();
  }

  KeyEventResult _onInputKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (input.value.composing.isValid) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !HardwareKeyboard.instance.isShiftPressed) {
      unawaited(_send());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _load() async {
    try {
      final saved = await const AiStore().load();
      var history = const <AiConversation>[];
      try {
        history = await widget.historyStore?.readConversations() ?? const [];
      } catch (_) {
        // A history read failure must not block the assistant.
      }
      if (!mounted) return;
      final (all, adopted) = _adoptLegacy(history);
      final visible = _visibleHistory(all);
      setState(() {
        settings = saved;
        loading = false;
        conversations
          ..clear()
          ..addAll(all);
        activeConversationId = visible.isNotEmpty ? visible.first.id : null;
        messages.clear();
        if (visible.isNotEmpty) {
          messages.addAll(visible.first.messages.map(_messageFromConversation));
        }
      });
      if (adopted) _scheduleSave();
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  String get _hostKey => aiHostKeyFor(
    hostId: widget.session.hostId,
    host: widget.session.host,
    username: widget.session.username,
  );

  String get _hostLabel => aiHostLabelFor(
    host: widget.session.host,
    username: widget.session.username,
  );

  /// Conversations shown for the current host. Legacy entries without a host
  /// are adopted on load, so they are never shared publicly afterwards.
  List<AiConversation> _visibleHistory([List<AiConversation>? source]) => [
    for (final conversation in source ?? conversations)
      if (conversation.host.isEmpty || conversation.host == _hostKey)
        conversation,
  ];

  (List<AiConversation>, bool) _adoptLegacy(List<AiConversation> source) {
    var adopted = false;
    final next = <AiConversation>[];
    for (final conversation in source) {
      if (conversation.host.isEmpty) {
        next.add(
          conversation.copyWith(host: _hostKey, hostName: _hostLabel),
        );
        adopted = true;
      } else {
        next.add(conversation);
      }
    }
    return (next, adopted);
  }

  @override
  void didUpdateWidget(covariant AiAssistantPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = aiHostKeyFor(
      hostId: oldWidget.session.hostId,
      host: oldWidget.session.host,
      username: oldWidget.session.username,
    );
    if (oldKey == _hostKey) return;
    // A sidebar follows the active pane; switching hosts must not keep the
    // previous host's conversation visible or writable.
    _request?.cancel();
    _request = null;
    setState(() {
      busy = false;
      error = null;
      activeConversationId = null;
      messages.clear();
    });
    unawaited(_reloadHistory());
  }

  void _historyRevisionChanged() {
    if (busy) {
      _historyReloadPending = true;
      return;
    }
    unawaited(_reloadHistory());
  }

  void _configRevisionChanged() {
    if (busy) {
      _settingsReloadPending = true;
      return;
    }
    unawaited(_reloadSettings());
  }

  Future<void> _reloadSettings() async {
    try {
      final saved = await const AiStore().load();
      if (mounted && !busy) setState(() => settings = saved);
    } catch (_) {
      // Keep the currently loaded AI configuration.
    }
  }

  Future<void> _reloadHistory() async {
    final store = widget.historyStore;
    if (store == null) return;
    try {
      final history = await store.readConversations();
      if (!mounted || busy) return;
      final (all, adopted) = _adoptLegacy(history);
      final visible = _visibleHistory(all);
      setState(() {
        conversations
          ..clear()
          ..addAll(all);
        final activeId = activeConversationId;
        final active = activeId == null
            ? null
            : visible.where((item) => item.id == activeId).firstOrNull;
        if (active != null) {
          messages
            ..clear()
            ..addAll(active.messages.map(_messageFromConversation));
        } else if (activeId != null) {
          activeConversationId = null;
          messages.clear();
        } else if (messages.isEmpty && visible.isNotEmpty) {
          activeConversationId = visible.first.id;
          messages
            ..clear()
            ..addAll(visible.first.messages.map(_messageFromConversation));
        }
      });
      if (adopted) _scheduleSave();
    } catch (_) {
      // Keep the in-memory conversation if synced history cannot be read.
    }
  }

  @override
  void dispose() {
    aiHistoryRevision.removeListener(_historyRevisionChanged);
    aiConfigRevision.removeListener(_configRevisionChanged);
    _request?.cancel();
    input.dispose();
    inputFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  AiConversationMessage _messageToConversation(_AiMessage message) =>
      AiConversationMessage(
        role: message.role,
        content: message.text,
        command: message.command,
        reasoningContent: message.reasoningContent,
      );

  _AiMessage _messageFromConversation(AiConversationMessage message) =>
      _AiMessage(
        message.role,
        message.content,
        message.command,
        message.reasoningContent,
      );

  void _persistCurrentConversation() {
    final now = DateTime.now();
    final stored = <AiConversationMessage>[];
    for (final message in messages) {
      if (message.role == 'user') {
        if (message.text.trim().isEmpty) continue;
      } else if (message.role == 'assistant') {
        if (message.text.trim().isEmpty && message.command == null) continue;
      } else {
        continue;
      }
      stored.add(_messageToConversation(message));
    }
    final existingIndex = activeConversationId == null
        ? -1
        : conversations.indexWhere((item) => item.id == activeConversationId);
    if (stored.isEmpty) {
      if (existingIndex >= 0) {
        conversations.removeAt(existingIndex);
        _replaceConversations(normalizeAiConversations(conversations));
        _scheduleSave();
      }
      activeConversationId = null;
      return;
    }
    final existing = existingIndex >= 0 ? conversations[existingIndex] : null;
    final id =
        existing?.id ??
        activeConversationId ??
        'c-${DateTime.now().microsecondsSinceEpoch}';
    activeConversationId = id;
    final firstUser = stored
        .where((message) => message.role == 'user')
        .firstOrNull;
    final title =
        existing?.title ??
        aiConversationTitleFrom(firstUser?.content ?? stored.first.content);
    if (existing != null) conversations.removeAt(existingIndex);
    conversations.insert(
      0,
      AiConversation(
        id: id,
        title: title,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        messages: List.unmodifiable(stored),
        host: _hostKey,
        hostName: _hostLabel,
      ),
    );
    _replaceConversations(normalizeAiConversations(conversations));
    _scheduleSave();
  }

  void _replaceConversations(Iterable<AiConversation> next) {
    conversations
      ..clear()
      ..addAll(next);
  }

  void _scheduleSave() {
    final store = widget.historyStore;
    if (store == null) return;
    final snapshot = List<AiConversation>.unmodifiable(conversations);
    _saveChain = _saveChain.then((_) async {
      try {
        await store.writeConversations(snapshot);
      } catch (_) {
        // Keep the in-memory history usable if persistence fails.
      }
    });
  }

  Future<void> _writeNow() async {
    final store = widget.historyStore;
    if (store == null) return;
    try {
      await store.writeConversations(
        List<AiConversation>.unmodifiable(conversations),
      );
    } catch (_) {
      // Keep the in-memory history usable if persistence fails.
    }
  }

  void _newConversation() {
    if (busy) return;
    _persistCurrentConversation();
    setState(() {
      activeConversationId = null;
      messages.clear();
      error = null;
      input.clear();
    });
  }

  void _selectConversation(String id) {
    if (busy) return;
    final conversation = _visibleHistory()
        .where((item) => item.id == id)
        .firstOrNull;
    if (conversation == null) return;
    setState(() {
      activeConversationId = id;
      messages
        ..clear()
        ..addAll(conversation.messages.map(_messageFromConversation));
      error = null;
    });
    _scrollDown();
  }

  Future<void> _clearCurrentConversation() async {
    if (busy) return;
    final id = activeConversationId;
    if (id == null) {
      setState(messages.clear);
      return;
    }
    conversations.removeWhere((item) => item.id == id);
    _replaceConversations(normalizeAiConversations(conversations));
    await _writeNow();
    if (!mounted) return;
    setState(() {
      activeConversationId = null;
      messages.clear();
      error = null;
    });
  }

  Future<List<AiConversation>> _deleteConversation(String id) async {
    conversations.removeWhere((item) => item.id == id);
    _replaceConversations(normalizeAiConversations(conversations));
    await _writeNow();
    if (!mounted) return List.unmodifiable(_visibleHistory());
    setState(() {
      if (activeConversationId == id) {
        activeConversationId = null;
        messages.clear();
        error = null;
      }
    });
    return List.unmodifiable(_visibleHistory());
  }

  Future<void> _openHistoryDialog() async {
    if (loading) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _AiHistoryDialog(
        conversations: List.unmodifiable(_visibleHistory()),
        hostLabel: _hostLabel,
        activeId: activeConversationId,
        busy: busy,
        onSelect: _selectConversation,
        onDelete: _deleteConversation,
        onImport: _importHistory,
        onExport: _exportHistory,
      ),
    );
  }

  Future<void> _exportHistory() async {
    if (conversations.isEmpty) {
      _showMessage('暂无历史对话');
      return;
    }
    final content = encodeAiHistoryExport(conversations);
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final name = 'wterm-ai-history-$date.json';
    Directory? staging;
    var keepForShare = false;
    try {
      if (usesFileShareSheet) {
        staging = await createAppTemporaryDirectory('wterm-ai-history-');
        final path = '${staging.path}/$name';
        await File(path).writeAsString(content, encoding: utf8);
        if (!mounted) return;
        final box = context.findRenderObject() as RenderBox?;
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size,
          ),
        );
        keepForShare = result.status == ShareResultStatus.success;
        _showMessage(
          result.status == ShareResultStatus.dismissed
              ? '已取消导出'
              : '已导出 ${conversations.length} 个对话',
        );
      } else {
        final target = await getSaveLocation(suggestedName: name);
        if (target == null) return;
        await File(target.path).writeAsString(content, encoding: utf8);
        _showMessage('已导出 ${conversations.length} 个对话');
      }
    } catch (e) {
      _showMessage('导出失败：${userFacingError(e)}');
    } finally {
      if (staging != null) {
        if (keepForShare) {
          scheduleSharedFileCleanup(staging);
        } else {
          try {
            await staging.delete(recursive: true);
          } on FileSystemException {
            // The OS may have already removed temporary files.
          }
        }
      }
    }
  }

  Future<List<AiConversation>?> _importHistory() async {
    final source = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'AI 对话 JSON', extensions: ['json']),
      ],
    );
    if (source == null || !mounted) return null;
    try {
      if (await source.length() > 4 * 1024 * 1024) {
        _showMessage('导入文件不能超过 4 MiB');
        return null;
      }
      final imported = decodeAiHistoryExport(
        utf8.decode(await source.readAsBytes()),
      );
      final (adopted, _) = _adoptLegacy(imported);
      final merged = mergeAiConversations(conversations, adopted);
      _replaceConversations(merged);
      final visible = _visibleHistory(merged);
      if (activeConversationId != null) {
        final active = visible
            .where((item) => item.id == activeConversationId)
            .firstOrNull;
        if (active != null) {
          messages
            ..clear()
            ..addAll(active.messages.map(_messageFromConversation));
        }
      }
      await _writeNow();
      _showMessage('已导入 ${imported.length} 个对话');
      if (!mounted) return null;
      setState(() {});
      return List.unmodifiable(_visibleHistory());
    } catch (e) {
      _showMessage('导入失败：${userFacingError(e)}');
      return null;
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openMarkdownLink(String? href) async {
    final uri = href == null ? null : Uri.tryParse(href);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _messageBody(BuildContext context, _AiMessage message) {
    if (message.role == 'user') {
      return SelectableText(message.text, style: const TextStyle(fontSize: 12));
    }
    final theme = Theme.of(context);
    final style = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: const TextStyle(fontSize: 12, height: 1.45),
      code: TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: monoFontFallback,
        fontSize: 11.5,
        backgroundColor: theme.colorScheme.surfaceContainerLow,
      ),
      codeblockDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
      ),
      codeblockPadding: const EdgeInsets.all(8),
      blockSpacing: 8,
      listIndent: 16,
      h1: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      h2: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      h3: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: theme.colorScheme.primary, width: 3),
        ),
      ),
    );
    return MarkdownBody(
      data: message.text,
      selectable: true,
      styleSheet: style,
      onTapLink: (_, href, _) => _openMarkdownLink(href),
    );
  }

  String _context() {
    final lines = <String>[];
    final buffer = widget.session.terminal.buffer;
    for (var i = 0; i < buffer.lines.length; i++) {
      final line = buffer.lines[i];
      if (line.isWrapped && lines.isNotEmpty) {
        lines[lines.length - 1] += line.getText();
      } else {
        lines.add(line.getText());
      }
    }
    return buildAiTerminalContext(
      lines,
      contextLines: fullContext ? 0 : settings.contextLines,
    );
  }

  Future<void> _previewContext() async {
    final safe = redactAiSensitive(_context());
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('发送上下文预览'),
        content: SizedBox(
          width: 640,
          height: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              safe.isEmpty ? '（当前没有可发送的终端输出）' : safe,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontFamilyFallback: monoFontFallback,
                fontSize: 12,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _settings() async {
    final next = await showDialog<AiSettings>(
      context: context,
      builder: (_) => AiSettingsDialog(settings: settings),
    );
    if (next != null && mounted) setState(() => settings = next);
  }

  Future<void> _send() async {
    final question = input.text.trim();
    if (question.isEmpty || busy) return;
    if (settings.apiKey.trim().isEmpty &&
        settings.baseUrl.trim() != 'http://127.0.0.1:11434/v1' &&
        settings.baseUrl.trim() != 'http://localhost:11434/v1') {
      await _settings();
      if (settings.apiKey.trim().isEmpty &&
          settings.baseUrl.trim() != 'http://127.0.0.1:11434/v1' &&
          settings.baseUrl.trim() != 'http://localhost:11434/v1') {
        return;
      }
    }
    final history = messages
        .where((m) => m.role != 'output' && m.text.trim().isNotEmpty)
        .map(
          (m) => AiHistoryEntry(
            m.role,
            m.text,
            reasoningContent: m.reasoningContent,
          ),
        )
        .toList();
    final bubble = _AiMessage.assistant('', null);
    final request = AiRequestController();
    _request = request;
    setState(() {
      busy = true;
      error = null;
      messages
        ..add(_AiMessage.user(question))
        ..add(bubble);
      input.clear();
    });
    _persistCurrentConversation();
    _scrollDown();
    try {
      final reply = await AiService(settings: settings, history: history)
          .askStream(
            question: question,
            context: _context(),
            request: request,
            onDelta: (delta) {
              if (!mounted || request.isCancelled) return;
              setState(() => bubble.text += delta);
              _scrollDown();
            },
            runTool: (command) async {
              if (request.isCancelled) return null;
              if (!await _allowed(command)) return null;
              if (request.isCancelled) return null;
              return _background.run(
                widget.session.connectionId,
                command,
                source: 'AI',
              );
            },
          );
      if (!mounted) return;
      setState(() {
        bubble.text = reply.text;
        bubble.command = reply.command;
        bubble.reasoningContent = reply.reasoningContent;
      });
      _persistCurrentConversation();
    } on AiRequestCancelled {
      if (mounted) {
        setState(() {
          const note = '（已停止等待 AI 响应；已开始的远端命令可能继续运行）';
          bubble.text = bubble.text.trim().isEmpty
              ? note
              : '${bubble.text}\n\n$note';
          error = null;
        });
        _persistCurrentConversation();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = userFacingError(e);
          if (bubble.text.trim().isEmpty) messages.remove(bubble);
        });
        _persistCurrentConversation();
      }
    } finally {
      if (identical(_request, request)) _request = null;
      if (mounted) setState(() => busy = false);
      if (mounted && _settingsReloadPending) {
        _settingsReloadPending = false;
        unawaited(_reloadSettings());
      }
      if (mounted && _historyReloadPending) {
        _historyReloadPending = false;
        unawaited(_reloadHistory());
      }
      _scrollDown();
    }
  }

  void _stop() {
    _request?.cancel();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<bool> _allowed(String command) async {
    if (!aiCommandNeedsApproval(command, settings.permission)) return true;
    final high = isHighRiskCommand(command);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(high ? '高危操作需要审批' : '执行 AI 生成的命令？'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                high
                    ? '该命令被判定为高危操作（删除、停止/重启服务、重定向或管道组合等），必须经你确认后才能执行。'
                    : '请在执行前核对命令。命令将以当前登录用户权限运行。',
              ),
              const SizedBox(height: 12),
              SelectableText(
                command,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: monoFontFallback,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('执行'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _sendToTerminal(_AiMessage message) async {
    final command = message.command;
    if (command == null || !await _allowed(command)) return;
    widget.session.sendCommandToCurrentSession(command);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令已发送到当前终端')));
    }
  }

  Future<void> _runSeparately(_AiMessage message) async {
    final command = message.command;
    if (command == null || !await _allowed(command)) return;
    setState(() => busy = true);
    try {
      await _background.run(widget.session.connectionId, command, source: 'AI');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: const Text('命令已在后台终端执行'),
          action: widget.onOpenBackground == null
              ? null
              : SnackBarAction(
                  label: '打开',
                  onPressed: widget.onOpenBackground!,
                ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final canStop = _request != null;
    final colors = Theme.of(context).colorScheme;
    final permissionLabel = switch (settings.permission) {
      AiPermission.full => '完全访问 · 高危仍审批',
      AiPermission.readOnly => '只读自动批准',
      AiPermission.ask => '每次询问',
    };
    return Material(
      key: const ValueKey('ai-assistant-panel'),
      color: Colors.transparent,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 6),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 17, color: colors.primary),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AI 助手',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$_hostLabel · ${settings.model} · $permissionLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('ai-new-chat'),
                  tooltip: '新对话',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy ? null : _newConversation,
                  icon: const Icon(Icons.add_comment_outlined, size: 17),
                ),
                IconButton(
                  key: const ValueKey('ai-history-button'),
                  tooltip: '历史对话',
                  visualDensity: VisualDensity.compact,
                  onPressed: loading ? null : _openHistoryDialog,
                  icon: const Icon(Icons.history_rounded, size: 17),
                ),
                IconButton(
                  tooltip: 'AI 设置',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy ? null : _settings,
                  icon: const Icon(Icons.settings_outlined, size: 17),
                ),
                IconButton(
                  key: const ValueKey('ai-toggle-full-context'),
                  tooltip: fullContext
                      ? '读取全部终端内容（点击改为最近行数）'
                      : '只读取最近行数（点击改为全部内容）',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => fullContext = !fullContext),
                  icon: Icon(
                    fullContext
                        ? Icons.select_all_rounded
                        : Icons.notes_rounded,
                    size: 17,
                    color: fullContext ? colors.primary : null,
                  ),
                ),
                PopupMenuButton<String>(
                  key: const ValueKey('ai-more-menu'),
                  tooltip: '更多操作',
                  padding: EdgeInsets.zero,
                  iconSize: 17,
                  style: IconButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                  onSelected: (value) {
                    if (value == 'preview') {
                      unawaited(_previewContext());
                    } else if (value == 'background') {
                      widget.onOpenBackground?.call();
                    } else if (value == 'delete') {
                      unawaited(_clearCurrentConversation());
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'preview',
                      child: Row(
                        children: [
                          Icon(Icons.visibility_outlined, size: 16),
                          SizedBox(width: 8),
                          Text('预览发送上下文'),
                        ],
                      ),
                    ),
                    if (widget.onOpenBackground != null)
                      const PopupMenuItem(
                        value: 'background',
                        child: Row(
                          children: [
                            Icon(Icons.terminal_rounded, size: 16),
                            SizedBox(width: 8),
                            Text('打开后台终端'),
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      value: 'delete',
                      enabled: !busy && messages.isNotEmpty,
                      child: const Row(
                        children: [
                          Icon(Icons.delete_sweep_outlined, size: 16),
                          SizedBox(width: 8),
                          Text('清空当前对话'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Text(
                        '暂无对话',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView(
                    controller: scroll,
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final message in messages) ...[
                        Align(
                          alignment: message.role == 'user'
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(11),
                            constraints: const BoxConstraints(maxWidth: 620),
                            decoration: BoxDecoration(
                              color: message.role == 'user'
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: _messageBody(context, message),
                          ),
                        ),
                        if (message.command != null)
                          Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: Padding(
                              padding: const EdgeInsets.all(11),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(
                                    message.command!,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontFamilyFallback: monoFontFallback,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      FilledButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _sendToTerminal(message),
                                        icon: const Icon(
                                          Icons.terminal,
                                          size: 15,
                                        ),
                                        label: const Text('在当前终端执行'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _runSeparately(message),
                                        icon: const Icon(
                                          Icons.play_arrow,
                                          size: 15,
                                        ),
                                        label: const Text('后台终端执行'),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => Clipboard.setData(
                                          ClipboardData(text: message.command!),
                                        ),
                                        icon: const Icon(Icons.copy, size: 15),
                                        label: const Text('复制'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            error!,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                    ],
                  ),
          ),
          if (error != null && messages.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  error!,
                  style: TextStyle(fontSize: 11, color: colors.error),
                ),
              ),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    focusNode: inputFocus,
                    minLines: 1,
                    maxLines: 4,
                    enabled: !busy,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: '询问当前终端，或让 AI 执行命令…',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: canStop
                      ? '停止等待 AI 响应'
                      : busy
                      ? '正在执行命令'
                      : '发送',
                  onPressed: canStop ? _stop : (busy ? null : _send),
                  icon: Icon(
                    canStop
                        ? Icons.stop
                        : busy
                        ? Icons.hourglass_top
                        : Icons.send,
                    size: 18,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AiMessage {
  final String role;
  String text;
  String? command;
  String? reasoningContent;
  _AiMessage(this.role, this.text, [this.command, this.reasoningContent]);
  factory _AiMessage.user(String text) => _AiMessage('user', text);
  factory _AiMessage.assistant(String text, String? command) =>
      _AiMessage('assistant', text, command);
}

class _AiHistoryDialog extends StatefulWidget {
  final List<AiConversation> conversations;
  final String hostLabel;
  final String? activeId;
  final bool busy;
  final ValueChanged<String> onSelect;
  final Future<List<AiConversation>> Function(String id) onDelete;
  final Future<List<AiConversation>?> Function() onImport;
  final Future<void> Function() onExport;
  const _AiHistoryDialog({
    required this.conversations,
    required this.hostLabel,
    required this.activeId,
    required this.busy,
    required this.onSelect,
    required this.onDelete,
    required this.onImport,
    required this.onExport,
  });

  @override
  State<_AiHistoryDialog> createState() => _AiHistoryDialogState();
}

class _AiHistoryDialogState extends State<_AiHistoryDialog> {
  late List<AiConversation> items = List.of(widget.conversations);
  bool working = false;

  String _timeText(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    if (now.year == value.year &&
        now.month == value.month &&
        now.day == value.day) {
      return '${two(value.hour)}:${two(value.minute)}';
    }
    return '${two(value.month)}-${two(value.day)} ${two(value.hour)}:${two(value.minute)}';
  }

  Future<void> _delete(AiConversation conversation) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除对话“${conversation.title}”？'),
        content: const Text('删除后会在下次 GitHub 同步时从其他设备移除。'),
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
    setState(() => working = true);
    try {
      final updated = await widget.onDelete(conversation.id);
      if (mounted) setState(() => items = List.of(updated));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _import() async {
    setState(() => working = true);
    try {
      final updated = await widget.onImport();
      if (updated != null && mounted) setState(() => items = List.of(updated));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _export() async {
    setState(() => working = true);
    try {
      await widget.onExport();
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.history_rounded, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('历史对话 · ${widget.hostLabel}')),
          Text(
            '${items.length} 个',
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 48).clamp(260, 520),
        height: 400,
        child: items.isEmpty
            ? Center(
                child: Text(
                  '暂无历史对话',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final active = item.id == widget.activeId;
                  return ListTile(
                    key: ValueKey('ai-history-${item.id}'),
                    dense: true,
                    selected: active,
                    leading: Icon(
                      active
                          ? Icons.chat_bubble_rounded
                          : Icons.chat_bubble_outline,
                      size: 18,
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    subtitle: Text(
                      '${item.messages.length} 条消息 · ${_timeText(item.updatedAt)}',
                      style: const TextStyle(fontSize: 10.5),
                    ),
                    onTap: widget.busy || working
                        ? null
                        : () {
                            widget.onSelect(item.id);
                            Navigator.pop(context);
                          },
                    trailing: IconButton(
                      tooltip: '删除对话',
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.busy || working
                          ? null
                          : () => _delete(item),
                      icon: const Icon(Icons.delete_outline, size: 17),
                    ),
                  );
                },
              ),
      ),
      actions: [
        TextButton.icon(
          onPressed: working ? null : _export,
          icon: const Icon(Icons.save_alt, size: 16),
          label: const Text('导出'),
        ),
        TextButton.icon(
          onPressed: working ? null : _import,
          icon: const Icon(Icons.file_open_outlined, size: 16),
          label: const Text('导入'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
