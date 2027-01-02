import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/ai_approval.dart';
import '../app/ai_assistant.dart';
import '../app/ai_history.dart';
import '../app/ai_history_favorites.dart';
import '../app/ai_history_repository.dart';
import '../app/file_export.dart';
import '../app/font_catalog.dart';
import '../app/background_terminal.dart';
import '../app/errors.dart';
import '../app/terminal_session.dart';
import '../app/temporary_directory.dart';

class AiSettingsDialog extends StatefulWidget {
  final AiSettings settings;
  final AiStore store;
  final Future<AiProfileSet> Function()? loadProfiles;
  const AiSettingsDialog({
    super.key,
    required this.settings,
    this.store = const AiStore(),
    this.loadProfiles,
  });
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
  late bool toolsEnabled = widget.settings.toolsEnabled;
  late bool streamEnabled = widget.settings.streamEnabled;
  late bool includeReasoning = widget.settings.includeReasoning;
  late String providerId = _providerFor(widget.settings.baseUrl);
  List<AiProfile> profiles = [];
  late String activeId = 'default';
  bool profilesReady = false, saving = false, loadFailed = false;
  bool _editedDuringLoad = false;
  bool testing = false;
  final drafts = <String, AiSettings>{};
  String? error;
  String? probeMessage;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    final generation = ++_loadGeneration;
    setState(() {
      profilesReady = false;
      loadFailed = false;
      error = null;
    });
    try {
      final set = await (widget.loadProfiles ?? widget.store.loadProfiles)();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        profiles = set.profiles;
        activeId = set.active?.id ?? profiles.first.id;
        profilesReady = true;
        loadFailed = false;
        if (!_editedDuringLoad) {
          _apply(set.active?.settings ?? widget.settings);
        }
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        loadFailed = true;
        profilesReady = false;
        error = '无法读取 AI 环境：${userFacingError(e)}';
      });
    }
  }

  void _markEdited() {
    if (!profilesReady) _editedDuringLoad = true;
  }

  void _stashDraft() {
    if (activeId.isEmpty) return;
    drafts[activeId] = _current();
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
    toolsEnabled = value.toolsEnabled;
    streamEnabled = value.streamEnabled;
    includeReasoning = value.includeReasoning;
    providerId = _providerFor(value.baseUrl);
  }

  bool get _canEdit => profilesReady && !saving && !loadFailed;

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
    toolsEnabled: toolsEnabled,
    streamEnabled: streamEnabled,
    includeReasoning: includeReasoning,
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

  Future<void> _testConnection() async {
    if (!_canEdit || testing) return;
    final next = _current();
    if (!next.baseUrl.startsWith('http://') &&
        !next.baseUrl.startsWith('https://')) {
      setState(() => error = '接口地址必须为 http/https URL');
      return;
    }
    if (next.apiKey.trim().isEmpty && !aiAllowsEmptyApiKey(next.baseUrl)) {
      setState(() => error = '请先填写 API Key，本机回环地址可留空');
      return;
    }
    setState(() {
      testing = true;
      error = null;
      probeMessage = null;
    });
    try {
      await AiService(settings: next).probe();
      if (mounted) {
        setState(() => probeMessage = '测试连接成功，未附带终端、历史或工具');
      }
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  Future<void> save() async {
    if (!_canEdit) return;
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
      toolsEnabled: toolsEnabled,
      streamEnabled: streamEnabled,
      includeReasoning: includeReasoning,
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
      final active = updated.any((profile) => profile.id == activeId)
          ? activeId
          : updated.first.id;
      await widget.store.saveProfiles(
        AiProfileSet(profiles: updated, activeId: active),
      );
      final verified = await widget.store.loadProfiles();
      final saved = verified.active?.settings;
      if (saved == null ||
          saved.permission != next.permission ||
          saved.model != next.model ||
          verified.activeId != active) {
        throw StateError('保存后读取到的活动环境与刚才提交的不一致');
      }
      if (mounted) Navigator.pop(context, saved);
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
            if (!profilesReady && !loadFailed)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: LinearProgressIndicator(),
              ),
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
                      onChanged: !_canEdit
                          ? null
                          : (value) {
                              final profile = profiles
                                  .where((item) => item.id == value)
                                  .firstOrNull;
                              if (profile == null) return;
                              _stashDraft();
                              setState(() {
                                activeId = profile.id;
                                _apply(drafts[profile.id] ?? profile.settings);
                              });
                            },
                    ),
                  ),
                  IconButton(
                    tooltip: '新增 AI 环境',
                    onPressed: !_canEdit ? null : _addProfile,
                    icon: const Icon(Icons.add, size: 18),
                  ),
                  IconButton(
                    tooltip: '删除当前环境',
                    onPressed: !_canEdit || profiles.length <= 1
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
              onChanged: !_canEdit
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
              enabled: _canEdit,
              onChanged: (_) {
                _markEdited();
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
              enabled: _canEdit,
              onChanged: (_) => _markEdited(),
              decoration: const InputDecoration(labelText: '模型'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: key,
              enabled: _canEdit,
              onChanged: (_) => _markEdited(),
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
                    enabled: _canEdit,
                    onChanged: (_) => _markEdited(),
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
                    enabled: _canEdit,
                    onChanged: (_) => _markEdited(),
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
              onChanged: !_canEdit
                  ? null
                  : (value) {
                      _markEdited();
                      setState(() => permission = value ?? AiPermission.ask);
                    },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('允许诊断工具'),
              subtitle: const Text('关闭后仅对话，不会向该环境发送工具调用'),
              value: toolsEnabled,
              onChanged: !_canEdit
                  ? null
                  : (value) {
                      _markEdited();
                      setState(() => toolsEnabled = value);
                    },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('使用流式回复'),
              subtitle: const Text('该环境不支持流式时可关闭'),
              value: streamEnabled,
              onChanged: !_canEdit
                  ? null
                  : (value) {
                      _markEdited();
                      setState(() => streamEnabled = value);
                    },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('附带思考扩展字段'),
              subtitle: const Text('该环境不支持 reasoning_content 时可关闭'),
              value: includeReasoning,
              onChanged: !_canEdit
                  ? null
                  : (value) {
                      _markEdited();
                      setState(() => includeReasoning = value);
                    },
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
              enabled: _canEdit,
              onChanged: (_) => _markEdited(),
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
            if (probeMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  probeMessage!,
                  style: const TextStyle(fontSize: 12),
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
      if (loadFailed)
        TextButton(onPressed: _loadProfiles, child: const Text('重试')),
      TextButton(
        key: const ValueKey('ai-test-connection'),
        onPressed: _canEdit && !testing ? _testConnection : null,
        child: Text(testing ? '测试中…' : '测试连接'),
      ),
      FilledButton(onPressed: _canEdit ? save : null, child: const Text('保存')),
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

typedef AiServiceFactory = AiService Function({
  required AiSettings settings,
  required List<AiHistoryEntry> history,
});

class AiAssistantPanel extends StatefulWidget {
  final TerminalSession session;
  final BackgroundTerminal? backgroundTerminal;
  final AiHistoryStorage? historyStore;
  final VoidCallback? onOpenBackground;
  final bool active;
  final AiStore store;
  final AiServiceFactory? serviceFactory;
  final Future<XFile?> Function()? openHistoryFile;
  const AiAssistantPanel({
    super.key,
    required this.session,
    this.backgroundTerminal,
    this.historyStore,
    this.onOpenBackground,
    this.active = true,
    this.store = const AiStore(),
    this.serviceFactory,
    this.openHistoryFile,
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
  String profileName = '默认环境';
  bool loading = true, busy = false;
  bool _titleExpanded = false;
  String? _attachedFileName;
  String? _attachedFileText;
  AiContextMode contextMode = AiContextMode.all;
  AiContextSnapshot? _pendingContext;
  String? _pendingQuestion;
  bool backgroundBusy = false;
  bool _historyReloadPending = false;
  int _settingsGeneration = 0;
  int _appliedSettingsGeneration = 0;
  int _sessionGeneration = 0;
  String? error;
  String phase = '';
  AiRequestController? _request;
  _AiTurn? _turn;
  final drafts = <String, String>{};
  bool _approvalOpen = false;
  final _rejectedCommands = <String>{};
  AiHistoryRepository? _historyRepo;
  bool historyReadFailed = false;
  bool historyUnsaved = false;
  bool _savingHistory = false;
  bool _stripHistoryReasoning = false;
  AiConversation? _pendingUpsert;
  String? _pendingDeleteId;
  bool _pendingReplaceAll = false;
  bool _stickToBottom = true;
  bool _deltaScheduled = false;
  final _executedCommands = <String>{};
  final _toolOps = <_AiToolOp>[];
  String? _retryQuestion;
  bool _retryBlockedByTools = false;
  final _favorites = AiHistoryFavorites();
  bool _contextHintShown = false;

  BackgroundTerminal get _background =>
      widget.backgroundTerminal ?? backgroundTerminal;

  @override
  void initState() {
    super.initState();
    inputFocus = FocusNode(onKeyEvent: _onInputKey);
    if (widget.historyStore != null) {
      _historyRepo = sharedAiHistoryRepository(widget.historyStore!);
    }
    scroll.addListener(_onScroll);
    aiHistoryRevision.addListener(_historyRevisionChanged);
    aiConfigRevision.addListener(_configRevisionChanged);
    unawaited(_favorites.load());
    _load();
  }

  KeyEventResult _onInputKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (input.value.composing.isValid) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        final value = input.value;
        final start = value.selection.start;
        final end = value.selection.end;
        if (start < 0 || end < 0) return KeyEventResult.handled;
        final text = value.text.replaceRange(start, end, '\n');
        input.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: start + 1),
        );
        drafts[_draftKey] = text;
        return KeyEventResult.handled;
      }
      unawaited(_send());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _load() async {
    try {
      final profiles = await widget.store.loadProfiles();
      final saved = profiles.active?.settings ?? const AiSettings();
      var history = const <AiConversation>[];
      try {
        history =
            await (_historyRepo?.load() ??
                widget.historyStore?.readConversations() ??
                Future.value(const <AiConversation>[]));
        historyReadFailed = false;
      } catch (_) {
        historyReadFailed = true;
      }
      if (!mounted) return;
      final (all, adopted) = _adoptLegacy(history);
      final visible = _visibleHistory(all);
      _appliedSettingsGeneration = _settingsGeneration;
      setState(() {
        settings = saved;
        profileName = profiles.active?.name ?? '默认环境';
        loading = false;
        if (profiles.activeMissing) {
          error = '活动环境缺失，已回退到 $profileName，请检查 AI 设置';
        }
        conversations
          ..clear()
          ..addAll(all);
        activeConversationId = visible.isNotEmpty ? visible.first.id : null;
        messages.clear();
        if (visible.isNotEmpty) {
          messages.addAll(visible.first.messages.map(_messageFromConversation));
        }
      });
      if (adopted && !historyReadFailed) _scheduleSave();
      unawaited(_offerLegacyPortlessClaim());
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = '无法读取 AI 设置，已保持每次询问，不会放宽权限：${userFacingError(e)}';
        });
      }
    }
  }

  void _onScroll() {
    if (!scroll.hasClients) return;
    _stickToBottom =
        scroll.position.pixels >= scroll.position.maxScrollExtent - 48;
  }

  String get _hostKey => aiHostKeyFor(
    hostId: widget.session.hostId,
    host: widget.session.host,
    username: widget.session.username,
    port: widget.session.port,
  );

  String get _legacyHostKey => aiLegacyEndpointHostKey(
    host: widget.session.host,
    username: widget.session.username,
  );

  String get _draftKey => widget.session.connectionId;

  String get _hostLabel => aiHostLabelFor(
    host: widget.session.host,
    username: widget.session.username,
  );

  /// Conversations shown for the current host. Legacy entries without a host
  /// are adopted on load, so they are never shared publicly afterwards.
  List<AiConversation> _visibleHistory([List<AiConversation>? source]) => [
    for (final conversation in source ?? conversations)
      if (aiHostKeyMatches(
        stored: conversation.host,
        current: _hostKey,
        legacy: widget.session.hostId.trim().isEmpty ? _legacyHostKey : null,
        port: widget.session.port,
      ))
        conversation,
  ];

  (List<AiConversation>, bool) _adoptLegacy(List<AiConversation> source) {
    var adopted = false;
    final next = <AiConversation>[];
    for (final conversation in source) {
      if (conversation.host.isEmpty) {
        next.add(conversation.copyWith(host: _hostKey, hostName: _hostLabel));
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
      port: oldWidget.session.port,
    );
    final connectionChanged =
        oldWidget.session.connectionId != widget.session.connectionId;
    final hostChanged = oldKey != _hostKey;
    final endedChanged = oldWidget.session.ended != widget.session.ended;
    if (!connectionChanged && !hostChanged && !endedChanged) return;
    _pendingContext = null;
    _pendingQuestion = null;
    _attachedFileName = null;
    _attachedFileText = null;
    drafts[oldWidget.session.connectionId] = input.text;
    _sessionGeneration++;
    _stop(reason: '目标连接已切换，本轮已停止');
    input.text = drafts[_draftKey] ?? '';
    if (hostChanged) {
      setState(() {
        error = null;
        activeConversationId = null;
        messages.clear();
      });
      unawaited(_reloadHistory());
    } else if (mounted) {
      setState(() => error = null);
    }
  }

  void _historyRevisionChanged() {
    if (_savingHistory) return;
    if (busy) {
      _historyReloadPending = true;
      return;
    }
    unawaited(_reloadHistory());
  }

  void _configRevisionChanged() {
    unawaited(_reloadSettings());
  }

  Future<bool> _reloadSettings() async {
    final generation = ++_settingsGeneration;
    try {
      final profiles = await widget.store.loadProfiles();
      final saved = profiles.active?.settings ?? const AiSettings();
      if (!mounted || generation < _appliedSettingsGeneration) return false;
      if (generation != _settingsGeneration) return false;
      _appliedSettingsGeneration = generation;
      final tightened =
          saved.permission.index < settings.permission.index ||
          saved.baseUrl != settings.baseUrl ||
          saved.model != settings.model;
      final previewInvalid =
          saved.baseUrl != settings.baseUrl || saved.model != settings.model;
      setState(() {
        settings = saved;
        profileName = profiles.active?.name ?? '默认环境';
        if (profiles.activeMissing) {
          error = '活动环境缺失，已回退到 $profileName，请检查 AI 设置';
        }
        if (previewInvalid) {
          _pendingContext = null;
          _pendingQuestion = null;
          _stripHistoryReasoning = true;
        }
      });
      if (tightened && _turn != null) {
        _stop(reason: '权限或环境已收紧，本轮已停止');
      }
      return true;
    } catch (_) {
      if (mounted) {
        setState(() => error = '无法刷新 AI 设置，已保持当前权限，不会放宽');
      }
      return false;
    }
  }

  Future<bool> _ensureLatestSettings() => _reloadSettings();

  Future<void> _reloadHistory() async {
    final store = widget.historyStore;
    if (store == null) return;
    try {
      final history = await (_historyRepo?.load() ?? store.readConversations());
      if (!mounted || busy) return;
      historyReadFailed = false;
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
      historyReadFailed = true;
      if (mounted) {
        setState(() => error = '无法读取对话历史，已暂停覆盖保存');
      }
    }
  }

  @override
  void dispose() {
    aiHistoryRevision.removeListener(_historyRevisionChanged);
    aiConfigRevision.removeListener(_configRevisionChanged);
    _request?.cancel();
    scroll.removeListener(_onScroll);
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
        final removedId = conversations[existingIndex].id;
        conversations.removeAt(existingIndex);
        _replaceConversations(normalizeAiConversations(conversations));
        _pendingDeleteId = removedId;
        _pendingUpsert = null;
        _pendingReplaceAll = false;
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
    final unchanged =
        existing != null &&
        existing.title == title &&
        existing.messages.length == stored.length &&
        [
          for (var i = 0; i < stored.length; i++)
            existing.messages[i].role == stored[i].role &&
                existing.messages[i].content == stored[i].content &&
                existing.messages[i].command == stored[i].command,
        ].every((same) => same);
    if (existing != null) conversations.removeAt(existingIndex);
    conversations.insert(
      0,
      AiConversation(
        id: id,
        title: title,
        createdAt: existing?.createdAt ?? now,
        updatedAt: unchanged ? existing.updatedAt : now,
        messages: List.unmodifiable(stored),
        host: _hostKey,
        hostName: _hostLabel,
      ),
    );
    _replaceConversations(normalizeAiConversations(conversations));
    _pendingUpsert = conversations
        .where((item) => item.id == activeConversationId)
        .firstOrNull;
    _pendingDeleteId = null;
    _pendingReplaceAll = false;
    _scheduleSave();
  }

  void _replaceConversations(Iterable<AiConversation> next) {
    conversations
      ..clear()
      ..addAll(next);
  }

  void _scheduleSave() {
    unawaited(_writeNow());
  }

  Future<void> _writeNow() async {
    if (historyReadFailed) {
      if (mounted) {
        setState(() {
          historyUnsaved = true;
          error = '历史读取失败，未覆盖保存';
        });
      }
      return;
    }
    final repo = _historyRepo;
    final store = widget.historyStore;
    if (repo == null && store == null) return;
    _savingHistory = true;
    try {
      if (repo != null) {
        List<AiConversation> next;
        if (_pendingDeleteId != null) {
          next = await repo.delete(_pendingDeleteId!);
        } else if (_pendingReplaceAll) {
          next = await repo.replaceAll(
            List<AiConversation>.unmodifiable(conversations),
          );
        } else if (_pendingUpsert != null) {
          next = await repo.upsert(_pendingUpsert!);
        } else {
          next = await repo.replaceAll(
            List<AiConversation>.unmodifiable(conversations),
          );
        }
        _replaceConversations(next);
      } else {
        await store!.writeConversations(
          List<AiConversation>.unmodifiable(conversations),
        );
      }
      _pendingUpsert = null;
      _pendingDeleteId = null;
      _pendingReplaceAll = false;
      historyUnsaved = false;
    } catch (e) {
      historyUnsaved = true;
      if (mounted) {
        setState(() => error = '对话未保存：${userFacingError(e)}');
      }
    } finally {
      _savingHistory = false;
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

  Future<List<AiConversation>> _renameConversation(
    String id,
    String title,
  ) async {
    final index = conversations.indexWhere((item) => item.id == id);
    if (index < 0) return List.unmodifiable(_visibleHistory());
    conversations[index] = conversations[index].copyWith(
      title: title.trim().isEmpty ? conversations[index].title : title.trim(),
      updatedAt: DateTime.now(),
    );
    _pendingUpsert = conversations[index];
    _pendingDeleteId = null;
    _pendingReplaceAll = false;
    await _writeNow();
    if (mounted) setState(() {});
    return List.unmodifiable(_visibleHistory());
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
    _pendingDeleteId = id;
    _pendingUpsert = null;
    _pendingReplaceAll = false;
    await _writeNow();
    if (!mounted) return;
    setState(() {
      activeConversationId = null;
      messages.clear();
      error = null;
    });
  }

  Future<List<AiConversation>> _deleteConversation(String id) async {
    final previous = List<AiConversation>.of(conversations);
    final previousActive = activeConversationId;
    final previousMessages = List<_AiMessage>.of(messages);
    conversations.removeWhere((item) => item.id == id);
    _replaceConversations(normalizeAiConversations(conversations));
    _pendingDeleteId = id;
    _pendingUpsert = null;
    _pendingReplaceAll = false;
    await _writeNow();
    if (historyUnsaved) {
      _replaceConversations(previous);
      if (mounted) {
        setState(() {
          activeConversationId = previousActive;
          messages
            ..clear()
            ..addAll(previousMessages);
        });
      }
      return List.unmodifiable(_visibleHistory());
    }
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
    unawaited(_favorites.load());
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
        onExportAll: () => _exportHistory(allHosts: true),
        onRename: _renameConversation,
        favorites: _favorites,
      ),
    );
  }

  Future<void> _exportHistory({bool allHosts = false}) async {
    final visible = allHosts
        ? List<AiConversation>.of(conversations)
        : _visibleHistory();
    if (visible.isEmpty) {
      _showMessage('暂无历史对话');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(allHosts ? '导出全部主机对话备份' : '导出当前主机对话'),
        content: Text(
          allHosts
              ? '将导出明文 JSON，包含全部主机的 ${visible.length} 个对话，可能含主机名和扩展字段。'
              : '将导出明文 JSON，仅包含当前主机 $_hostLabel 的 ${visible.length} 个对话，'
                    '可能含主机名和扩展字段。其他主机的对话不会写入该文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final content = encodeAiHistoryExport(visible);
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
              : '已导出 ${visible.length} 个对话',
        );
      } else {
        final target = await getSaveLocation(suggestedName: name);
        if (target == null) return;
        await File(target.path).writeAsString(content, encoding: utf8);
        _showMessage('已导出 ${visible.length} 个对话');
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
    final source = widget.openHistoryFile != null
        ? await widget.openHistoryFile!()
        : await openFile(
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
      final plan = planAiHistoryImport(
        imported: imported,
        existing: conversations,
        currentHost: _hostKey,
        legacy: widget.session.hostId.trim().isEmpty ? _legacyHostKey : null,
        port: widget.session.port,
      );
      if (plan.matched.isEmpty && plan.unbound.isEmpty) {
        _showMessage(
          plan.otherHost.isEmpty && plan.invalid.isEmpty
              ? '没有可导入的对话'
              : '文件中没有当前主机的对话，已跳过 ${plan.otherHost.length + plan.invalid.length} 个',
        );
        return null;
      }
      if (!mounted) return null;
      var bindUnbound = plan.unbound.isEmpty;
      final incoming = plan.matched.length + plan.unbound.length;
      final overflow =
          (conversations.length + incoming - plan.conflicts) -
          aiHistoryMaxConversations;
      final preview = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('导入当前主机对话'),
            content: Text(
              '匹配 ${plan.matched.length} 个，其他主机 ${plan.otherHost.length} 个，'
              '未绑定 ${plan.unbound.length} 个，无效绑定 ${plan.invalid.length} 个，'
              '同 ID 冲突 ${plan.conflicts} 个'
              '${overflow > 0 ? '，容量淘汰约 $overflow 个' : ''}。'
              '不会改写其他主机的已有记录。无效绑定会被拒绝。'
              '${plan.unbound.isEmpty ? '' : '\n未绑定记录需要选择归属到当前主机后才会导入。'}',
            ),
            actions: [
              if (plan.unbound.isNotEmpty)
                TextButton(
                  onPressed: () => setDialogState(() => bindUnbound = true),
                  child: Text(bindUnbound ? '未绑定将归属当前主机' : '将未绑定归属当前主机'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('导入'),
              ),
            ],
          ),
        ),
      );
      if (preview != true || !mounted) return null;
      if (busy) {
        _showMessage('当前对话仍在进行，未导入');
        return null;
      }
      final accepted = [...plan.matched, if (bindUnbound) ...plan.unbound];
      if (accepted.isEmpty) {
        _showMessage('未选择可导入的对话');
        return null;
      }
      final beforeIds = {for (final item in conversations) item.id};
      final (adopted, _) = _adoptLegacy(accepted);
      final latest =
          await (_historyRepo?.load() ?? Future.value(conversations));
      final merged = mergeAiConversations(latest, adopted);
      _replaceConversations(merged);
      _pendingReplaceAll = true;
      _pendingUpsert = null;
      _pendingDeleteId = null;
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
      final added = adopted
          .where((item) => !beforeIds.contains(item.id))
          .length;
      final updated = adopted.length - added;
      _showMessage(
        '已导入：新增 $added，更新 $updated，跳过 ${plan.otherHost.length + plan.invalid.length + (bindUnbound ? 0 : plan.unbound.length)}',
      );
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
    if (busy && identical(message, _turn?.bubble)) {
      return SelectableText(
        message.text,
        style: const TextStyle(fontSize: 12, height: 1.45),
      );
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

  List<String> _terminalLines() {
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
    return lines;
  }

  AiContextSnapshot _captureContext() {
    final snapshot = buildAiContextSnapshot(
      lines: switch (contextMode) {
        AiContextMode.none => const [],
        AiContextMode.selection =>
          widget.session.selectedText.trim().isEmpty
              ? const []
              : [widget.session.selectedText],
        AiContextMode.recent || AiContextMode.all => _terminalLines(),
      },
      mode: contextMode,
      contextLines: settings.contextLines,
      connectionId: widget.session.connectionId,
    );
    final fileText = _attachedFileText;
    final fileName = _attachedFileName;
    if (fileText == null || fileName == null || fileText.trim().isEmpty) {
      return snapshot;
    }
    return attachAiFileToSnapshot(
      snapshot,
      fileName: fileName,
      fileText: fileText,
    );
  }

  Future<void> _attachLocalFile() async {
    final source = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '文本',
          extensions: ['txt', 'log', 'md', 'json', 'yml', 'yaml', 'conf'],
        ),
      ],
    );
    if (source == null || !mounted) return;
    try {
      if (await source.length() > aiAttachedFileMaxBytes) {
        _showMessage('附加文件不能超过 64 KiB');
        return;
      }
      final text = utf8.decode(await source.readAsBytes());
      prepareAiAttachedFile(name: source.name, content: text);
      setState(() {
        _attachedFileName = source.name;
        _attachedFileText = text;
        _pendingContext = null;
        _pendingQuestion = null;
      });
      _showMessage('已附加 ${source.name}，发送前可预览');
    } catch (e) {
      _showMessage('无法附加文件：${userFacingError(e)}');
    }
  }

  Future<void> _offerLegacyPortlessClaim() async {
    if (widget.session.hostId.trim().isNotEmpty) return;
    if (widget.session.port == 22) return;
    final orphans = [
      for (final conversation in conversations)
        if (conversation.host == _legacyHostKey) conversation,
    ];
    if (orphans.isEmpty || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('发现旧无端口对话'),
        content: Text(
          '有 ${orphans.length} 个旧临时对话未记录端口。'
          '当前连接是 $_hostLabel:${widget.session.port}。'
          '确认后才会归属到当前连接，取消则继续保持未绑定。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('暂不归属'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('归属当前连接'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final next = [
      for (final conversation in conversations)
        conversation.host == _legacyHostKey
            ? conversation.copyWith(host: _hostKey, hostName: _hostLabel)
            : conversation,
    ];
    _replaceConversations(next);
    _pendingReplaceAll = true;
    _pendingUpsert = null;
    _pendingDeleteId = null;
    await _writeNow();
    if (!mounted) return;
    final visible = _visibleHistory();
    setState(() {
      if (visible.isNotEmpty && activeConversationId == null) {
        activeConversationId = visible.first.id;
        messages
          ..clear()
          ..addAll(visible.first.messages.map(_messageFromConversation));
      }
    });
  }

  String _contextModeLabel(AiContextMode mode) => switch (mode) {
    AiContextMode.none => '不附带',
    AiContextMode.selection => '选区',
    AiContextMode.recent => '最近行数',
    AiContextMode.all => '全部',
  };

  Future<void> _previewContext() async {
    final snapshot = _captureContext();
    _pendingContext = snapshot;
    _pendingQuestion = input.text.trim();
    final safe = snapshot.text;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('发送上下文预览'),
        content: SizedBox(
          width: 640,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '目标 $_hostLabel · 环境 $profileName · ${settings.model} · 来源 ${_contextModeLabel(snapshot.mode)} · ${snapshot.lineCount} 行'
                '${snapshot.truncated ? ' · 已截断上下文' : ''}'
                '${snapshot.attachedFileName.isEmpty ? '' : ' · 附加 ${snapshot.attachedFileName}'}'
                ' · 历史 ${messages.length} 条'
                '${_pendingQuestion == null || _pendingQuestion!.isEmpty ? '' : ' · 问题：$_pendingQuestion'}'
                '${settings.includeReasoning && !_stripHistoryReasoning ? ' · 含思考字段' : ' · 不含思考字段'}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Expanded(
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
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'refresh'),
            child: const Text('刷新'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'send'),
            child: const Text('按此发送'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'refresh') {
      await _previewContext();
      return;
    }
    if (action == 'send') await _send();
  }

  Future<void> _toggleTools() async {
    final next = settings.copyWith(toolsEnabled: !settings.toolsEnabled);
    try {
      await widget.store.save(next);
      if (mounted) setState(() => settings = next);
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    }
  }

  Future<void> _settings() async {
    final next = await showDialog<AiSettings>(
      context: context,
      builder: (_) => AiSettingsDialog(settings: settings, store: widget.store),
    );
    if (next != null && mounted) {
      final switched =
          next.baseUrl != settings.baseUrl || next.model != settings.model;
      setState(() {
        if (switched) {
          _pendingContext = null;
          _pendingQuestion = null;
          _stripHistoryReasoning = true;
        }
        settings = next;
      });
      if (switched) {
        _showMessage('已切换环境。后续将发送当前对话 ${messages.length} 条历史，上一环境的思考字段不会转交。');
      }
      unawaited(_reloadSettings());
    }
  }

  bool _ownsTurn(_AiTurn turn) =>
      identical(_turn, turn) &&
      identical(_request, turn.request) &&
      turn.sessionGeneration == _sessionGeneration &&
      turn.connectionId == widget.session.connectionId &&
      !turn.session.ended;

  Future<void> _editResend(_AiMessage message) async {
    final controller = TextEditingController(text: message.text);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('编辑后重发'),
        content: TextField(controller: controller, maxLines: 6),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('作为新问题发送'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || next.isEmpty || busy) return;
    input.text = next;
    await _send();
  }

  Future<void> _send({bool retry = false}) async {
    final question = retry ? (_retryQuestion ?? '') : input.text.trim();
    if (question.isEmpty || busy) return;
    if (retry && _retryBlockedByTools) {
      _showMessage('本轮已派发工具，请先在后台记录中核对结果，不要自动重试');
      return;
    }
    await _ensureLatestSettings();
    if (!mounted) return;
    if (settings.apiKey.trim().isEmpty &&
        !aiAllowsEmptyApiKey(settings.baseUrl)) {
      await _settings();
      if (settings.apiKey.trim().isEmpty &&
          !aiAllowsEmptyApiKey(settings.baseUrl)) {
        return;
      }
    }
    final historySource = [...messages];
    if (retry) {
      while (historySource.isNotEmpty && historySource.last.role != 'user') {
        historySource.removeLast();
      }
      if (historySource.isNotEmpty && historySource.last.text == question) {
        historySource.removeLast();
      }
    }
    final history = [
      for (final m in historySource)
        if (m.role != 'output' && m.text.trim().isNotEmpty)
          AiHistoryEntry(
            m.role,
            m.text,
            reasoningContent: _stripHistoryReasoning
                ? null
                : m.reasoningContent,
          ),
    ];
    final bubble = _AiMessage.assistant('', null);
    final request = AiRequestController();
    final turn = _AiTurn(
      id: 'r-${DateTime.now().microsecondsSinceEpoch}',
      connectionId: widget.session.connectionId,
      hostKey: _hostKey,
      sessionGeneration: _sessionGeneration,
      settingsGeneration: _appliedSettingsGeneration,
      session: widget.session,
      request: request,
      permission: settings.permission,
      bubble: bubble,
      startedAt: DateTime.now(),
    );
    _request = request;
    _turn = turn;
    _rejectedCommands.clear();
    _executedCommands.clear();
    _toolOps.clear();
    final pending = _pendingContext;
    final pendingMatches =
        pending != null &&
        pending.connectionId == widget.session.connectionId &&
        (_pendingQuestion == null || _pendingQuestion == question);
    final snapshot = pendingMatches ? pending : _captureContext();
    _pendingContext = null;
    _pendingQuestion = null;
    setState(() {
      busy = true;
      phase = '正在连接';
      error = null;
      if (retry) {
        while (messages.isNotEmpty && messages.last.role != 'user') {
          messages.removeLast();
        }
      } else {
        messages.add(_AiMessage.user(question));
      }
      messages.add(bubble);
      if (!retry) input.clear();
      _retryQuestion = null;
      _retryBlockedByTools = false;
    });
    aiDebugEvent(
      requestId: turn.id,
      mode: settings.permission.name,
      reason: 'send',
      phase: 'connecting',
      durationMs: 0,
    );
    _persistCurrentConversation();
    _scrollDown();
    try {
      final service =
          widget.serviceFactory?.call(settings: settings, history: history) ??
          AiService(settings: settings, history: history);
      final reply = await service.askStream(
        question: question,
        context: snapshot.text,
        request: request,
        onDelta: (delta) {
          if (!mounted || !_ownsTurn(turn) || request.isCancelled) return;
          bubble.text += delta;
          phase = '正在回复';
          if (_deltaScheduled) return;
          _deltaScheduled = true;
          WidgetsBinding.instance.scheduleFrameCallback((_) {
            _deltaScheduled = false;
            if (!mounted || !_ownsTurn(turn) || request.isCancelled) return;
            setState(() {});
            _scrollDown();
          });
        },
        onToolResult: (command, output) {
          _executedCommands.add(command);
          _markToolOp(command, '结束');
        },
        runTool: !settings.toolsEnabled
            ? null
            : (command) async {
                _markToolOp(command, '提议');
                _markToolOp(command, '待审批');
                if (!_ownsTurn(turn) || request.isCancelled) {
                  _markToolOp(command, '未知');
                  return null;
                }
                if (!await _allowed(
                  command,
                  source: '模型工具',
                  channel: '后台终端',
                  turn: turn,
                )) {
                  _markToolOp(command, '已拒绝');
                  return null;
                }
                if (!_ownsTurn(turn) || request.isCancelled) {
                  _markToolOp(command, '未知');
                  return null;
                }
                if (turn.session.ended) {
                  _markToolOp(command, '未知');
                  return null;
                }
                turn.toolSubmitted = true;
                _markToolOp(command, '运行中');
                if (mounted && _ownsTurn(turn)) {
                  setState(() => phase = '后台执行中');
                }
                try {
                  return await _background.run(
                    turn.connectionId,
                    command,
                    source: 'AI',
                  );
                } catch (_) {
                  _markToolOp(command, '失败');
                  rethrow;
                }
              },
      );
      if (!mounted || !_ownsTurn(turn)) return;
      setState(() {
        bubble.text = reply.text;
        bubble.command = _executedCommands.contains(reply.command)
            ? null
            : reply.command;
        bubble.reasoningContent = reply.reasoningContent;
        phase = '';
      });
      aiDebugEvent(
        requestId: turn.id,
        mode: settings.permission.name,
        reason: 'ok',
        phase: 'completed',
        durationMs: DateTime.now().difference(turn.startedAt).inMilliseconds,
      );
      _persistCurrentConversation();
    } on AiRequestCancelled {
      if (mounted && identical(_turn, turn)) {
        _markStopped(turn);
      }
      aiDebugEvent(
        requestId: turn.id,
        mode: settings.permission.name,
        reason: 'cancel',
        phase: 'stopped',
        durationMs: DateTime.now().difference(turn.startedAt).inMilliseconds,
      );
    } catch (e) {
      if (mounted && _ownsTurn(turn)) {
        setState(() {
          error = userFacingError(e);
          if (bubble.text.trim().isEmpty) messages.remove(bubble);
          phase = '';
          _retryQuestion = question;
          _retryBlockedByTools = turn.toolSubmitted;
          if (input.text.trim().isEmpty) input.text = question;
        });
        aiDebugEvent(
          requestId: turn.id,
          mode: settings.permission.name,
          reason: 'error',
          phase: 'failed',
          durationMs: DateTime.now().difference(turn.startedAt).inMilliseconds,
        );
        _persistCurrentConversation();
      }
    } finally {
      if (identical(_turn, turn)) {
        _turn = null;
        _request = null;
        if (mounted) {
          setState(() {
            busy = false;
            phase = '';
          });
        }
      }
      if (mounted && _historyReloadPending && !busy) {
        _historyReloadPending = false;
        unawaited(_reloadHistory());
      }
      unawaited(_ensureLatestSettings());
      _scrollDown();
    }
  }

  void _markStopped(_AiTurn turn) {
    final bubble = turn.bubble;
    if (bubble == null) return;
    for (var i = 0; i < _toolOps.length; i++) {
      final op = _toolOps[i];
      if (op.status == '运行中' || op.status == '待审批' || op.status == '提议') {
        _toolOps[i] = _AiToolOp(op.command, '未知');
      }
    }
    final note = turn.toolSubmitted ? '（已停止等待，后台命令可能仍在运行）' : '（已停止等待 AI 响应）';
    setState(() {
      bubble.text = bubble.text.trim().isEmpty
          ? note
          : '${bubble.text}\n\n$note';
      error = null;
      phase = '';
    });
    _persistCurrentConversation();
  }

  void _stop({String? reason}) {
    final turn = _turn;
    final request = _request;
    if (request == null && turn == null) return;
    request?.cancel();
    _dismissApproval();
    _request = null;
    _turn = null;
    if (turn != null) _markStopped(turn);
    if (mounted) {
      setState(() {
        busy = false;
        phase = '';
        if (reason != null) error = reason;
      });
    }
  }

  void _dismissApproval() {
    if (!_approvalOpen || !mounted) return;
    _approvalOpen = false;
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
    }
  }

  void _scrollDown() {
    if (!_stickToBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_stickToBottom || !scroll.hasClients) return;
      if (scroll.hasClients) {
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<bool> _allowed(
    String command, {
    required String source,
    required String channel,
    _AiTurn? turn,
  }) async {
    await _ensureLatestSettings();
    if (turn != null && (!_ownsTurn(turn) || turn.request.isCancelled)) {
      return false;
    }
    final target = turn?.session ?? widget.session;
    if (target.ended) return false;
    final permission = turn?.permission ?? settings.permission;
    final decision = decideAiCommandApproval(
      command: command,
      permission: permission,
      source: source,
      configRevision: _appliedSettingsGeneration,
      connectionId: target.connectionId,
    );
    if (decision.kind == AiApprovalKind.block) return false;
    if (decision.allowed) return true;
    if (_rejectedCommands.contains(decision.command)) return false;
    if (!mounted) return false;
    if (turn != null && mounted) setState(() => phase = '等待审批');
    _approvalOpen = true;
    final dialog = showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(isHighRiskCommand(command) ? '高危操作需要审批' : '执行 AI 生成的命令？'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(decision.reason),
              const SizedBox(height: 8),
              Text(
                '目标 ${aiHostLabelFor(host: target.host, username: target.username)}'
                ' · $channel · ${aiPermissionLabel(permission)}',
                style: const TextStyle(fontSize: 12),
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
          if (turn != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'stop'),
              child: const Text('停止本轮'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'deny'),
            child: const Text('拒绝本条'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'allow'),
            child: const Text('执行'),
          ),
        ],
      ),
    );
    String? result;
    try {
      result = turn == null
          ? await dialog
          : await turn.request.race(dialog.then((value) => value ?? 'deny'));
    } on AiRequestCancelled {
      _dismissApproval();
      return false;
    } finally {
      _approvalOpen = false;
    }
    if (result == 'stop') {
      _stop();
      return false;
    }
    if (result != 'allow') {
      _rejectedCommands.add(decision.command);
      return false;
    }
    if (turn != null && (!_ownsTurn(turn) || turn.request.isCancelled)) {
      return false;
    }
    if (target.ended ||
        target.connectionId !=
            (turn?.connectionId ?? widget.session.connectionId)) {
      return false;
    }
    return true;
  }

  void _markToolOp(String command, String status) {
    final index = _toolOps.lastIndexWhere((item) => item.command == command);
    if (index < 0) {
      _toolOps.add(_AiToolOp(command, status));
    } else {
      _toolOps[index] = _AiToolOp(command, status);
    }
    if (mounted) setState(() {});
  }

  void _followUpFromSelection() {
    final selected = widget.session.selectedText.trim();
    if (selected.isEmpty) {
      _showMessage('当前没有选中文本');
      return;
    }
    input.text = '请根据当前选区继续分析（目标 $_hostLabel）：\n${redactAiSensitive(selected)}';
    input.selection = TextSelection.collapsed(offset: input.text.length);
  }

  void _followUpFromBackground() {
    final entries = _background.entriesFor(widget.session.connectionId);
    if (entries.isEmpty) {
      _showMessage('当前连接还没有后台结果');
      return;
    }
    final last = entries.last;
    final when = last.finishedAt ?? last.startedAt;
    input.text =
        '请根据 $when 在 $_hostLabel 的后台结果继续分析：\n'
        '命令：${last.command}\n'
        '${redactAiSensitive(last.output)}';
    input.selection = TextSelection.collapsed(offset: input.text.length);
  }

  List<String> _commandsFor(_AiMessage message) {
    if (message.command == null) return const [];
    final extracted = extractAiCommands(message.text);
    return extracted.isEmpty ? [message.command!] : extracted;
  }

  Future<void> _editCommand(_AiMessage message, String command) async {
    final next = await showDialog<String>(
      context: context,
      builder: (context) => _EditCommandDialog(command: command),
    );
    if (next == null || next.isEmpty) return;
    setState(() {
      message.command = next;
      if (message.text.contains(command)) {
        message.text = message.text.replaceFirst(command, next);
      }
    });
    _persistCurrentConversation();
  }

  Future<void> _sendToTerminal(_AiMessage message, [String? selected]) async {
    final command = selected ?? message.command;
    final target = widget.session;
    final generation = _sessionGeneration;
    if (command == null ||
        !await _allowed(command, source: '当前终端', channel: '交互终端')) {
      return;
    }
    if (!mounted ||
        generation != _sessionGeneration ||
        !identical(widget.session, target)) {
      _showMessage('目标连接已变化，命令未发送');
      return;
    }
    final sent = target.sendCommandToCurrentSession(command);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(sent ? '命令已提交到当前终端' : '会话已结束，命令未发送')),
      );
    }
  }

  Future<void> _runSeparately(_AiMessage message, [String? selected]) async {
    final command = selected ?? message.command;
    final target = widget.session;
    final generation = _sessionGeneration;
    if (command == null ||
        !await _allowed(command, source: '后台按钮', channel: '后台终端')) {
      return;
    }
    if (!mounted ||
        generation != _sessionGeneration ||
        target.ended ||
        target.connectionId != widget.session.connectionId) {
      _showMessage('目标连接已变化，命令未执行');
      return;
    }
    setState(() => backgroundBusy = true);
    try {
      await _background.run(target.connectionId, command, source: 'AI');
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
      if (mounted) setState(() => backgroundBusy = false);
      unawaited(_ensureLatestSettings());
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
                      GestureDetector(
                        key: const ValueKey('ai-title-meta'),
                        onTap: () =>
                            setState(() => _titleExpanded = !_titleExpanded),
                        child: Text(
                          '$profileName · $_hostLabel · ${settings.model} · $permissionLabel'
                          '${phase.isEmpty ? '' : ' · $phase'}'
                          '${backgroundBusy ? ' · 手动后台执行中' : ''}'
                          '${_attachedFileName == null ? '' : ' · 已附加 $_attachedFileName'}',
                          maxLines: _titleExpanded ? 4 : 1,
                          overflow: _titleExpanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            color: colors.onSurfaceVariant,
                          ),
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
                  tooltip: switch (contextMode) {
                    AiContextMode.all => '读取全部终端内容（点击改为最近行数）',
                    AiContextMode.recent => '只读取最近行数（点击改为选区）',
                    AiContextMode.selection => '只附带当前选区（点击改为不附带）',
                    AiContextMode.none => '不附带终端内容（点击改为全部）',
                  },
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    setState(() {
                      contextMode = switch (contextMode) {
                        AiContextMode.all => AiContextMode.recent,
                        AiContextMode.recent => AiContextMode.selection,
                        AiContextMode.selection => AiContextMode.none,
                        AiContextMode.none => AiContextMode.all,
                      };
                      _pendingContext = null;
                      _pendingQuestion = null;
                    });
                    if (!_contextHintShown) {
                      _contextHintShown = true;
                      final recent = settings.contextLines > 0
                          ? settings.contextLines
                          : 40;
                      _showMessage(
                        '上下文来源：不附带 / 选区 / 最近 $recent 行 / 全部。上限 512 KiB，超出只保留末尾。',
                      );
                    }
                  },
                  icon: Icon(
                    switch (contextMode) {
                      AiContextMode.all => Icons.select_all_rounded,
                      AiContextMode.recent => Icons.notes_rounded,
                      AiContextMode.selection => Icons.text_fields_rounded,
                      AiContextMode.none => Icons.hide_source_rounded,
                    },
                    size: 17,
                    color: contextMode == AiContextMode.none
                        ? null
                        : colors.primary,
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
                    } else if (value == 'tools') {
                      unawaited(_toggleTools());
                    } else if (value == 'follow-selection') {
                      _followUpFromSelection();
                    } else if (value == 'follow-background') {
                      _followUpFromBackground();
                    } else if (value == 'attach-file') {
                      unawaited(_attachLocalFile());
                    } else if (value == 'clear-file') {
                      setState(() {
                        _attachedFileName = null;
                        _attachedFileText = null;
                        _pendingContext = null;
                        _pendingQuestion = null;
                      });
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
                    PopupMenuItem(
                      value: 'tools',
                      child: Text(settings.toolsEnabled ? '改为仅对话' : '允许诊断工具'),
                    ),
                    const PopupMenuItem(
                      value: 'follow-selection',
                      child: Text('用当前选区追问'),
                    ),
                    const PopupMenuItem(
                      value: 'follow-background',
                      child: Text('用最近后台结果追问'),
                    ),
                    const PopupMenuItem(
                      value: 'attach-file',
                      child: Text('附加本地文本文件'),
                    ),
                    if (_attachedFileName != null)
                      PopupMenuItem(
                        value: 'clear-file',
                        child: Text('移除附加文件 $_attachedFileName'),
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
                : ListView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: message.role == 'user'
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: GestureDetector(
                              onLongPress: message.role == 'user' && !busy
                                  ? () => _editResend(message)
                                  : null,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(11),
                                constraints: const BoxConstraints(
                                  maxWidth: 620,
                                ),
                                decoration: BoxDecoration(
                                  color: message.role == 'user'
                                      ? colors.primaryContainer
                                      : colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: _messageBody(context, message),
                              ),
                            ),
                          ),
                          for (final command in _commandsFor(message))
                            Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              child: Padding(
                                padding: const EdgeInsets.all(11),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SelectableText(
                                      command,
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
                                              : () => _sendToTerminal(
                                                  message,
                                                  command,
                                                ),
                                          icon: const Icon(
                                            Icons.terminal,
                                            size: 15,
                                          ),
                                          label: const Text('在当前终端执行'),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: busy
                                              ? null
                                              : () => _runSeparately(
                                                  message,
                                                  command,
                                                ),
                                          icon: const Icon(
                                            Icons.play_arrow,
                                            size: 15,
                                          ),
                                          label: const Text('后台终端执行'),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => Clipboard.setData(
                                            ClipboardData(text: command),
                                          ),
                                          icon: const Icon(
                                            Icons.copy,
                                            size: 15,
                                          ),
                                          label: const Text('复制'),
                                        ),
                                        TextButton(
                                          onPressed: busy
                                              ? null
                                              : () => _editCommand(
                                                  message,
                                                  command,
                                                ),
                                          child: const Text('编辑'),
                                        ),
                                        TextButton(
                                          onPressed: busy
                                              ? null
                                              : () {
                                                  if (command.contains('\n')) {
                                                    _showMessage(
                                                      '仅填入只支持单行可见文本',
                                                    );
                                                    return;
                                                  }
                                                  widget.session
                                                      .pasteToCurrentSession(
                                                        command,
                                                      );
                                                },
                                          child: const Text('仅填入'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
          if (!_stickToBottom && messages.isNotEmpty)
            TextButton(
              onPressed: () {
                _stickToBottom = true;
                _scrollDown();
              },
              child: const Text('回到最新'),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      error!,
                      style: TextStyle(fontSize: 11, color: colors.error),
                    ),
                  ),
                  if (_retryQuestion != null)
                    TextButton(
                      onPressed: busy ? null : () => _send(retry: true),
                      child: const Text('重试'),
                    ),
                  if (historyUnsaved)
                    TextButton(
                      onPressed: busy ? null : () => unawaited(_writeNow()),
                      child: const Text('重试保存'),
                    ),
                ],
              ),
            ),
          if (_toolOps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final op in _toolOps)
                    Text(
                      '${op.command} · ${op.status}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                  Text(
                    '已做 ${_toolOps.where((op) => op.status == '结束').length}，'
                    '未完成 ${_toolOps.where((op) => op.status != '结束' && op.status != '已拒绝' && op.status != '失败').length}'
                    '${_toolOps.any((op) => op.status == '未知') ? '，含结果未知' : ''}。'
                    '完整输出见后台。',
                    style: const TextStyle(fontSize: 11),
                  ),
                  if (widget.onOpenBackground != null)
                    TextButton(
                      onPressed: widget.onOpenBackground,
                      child: const Text('查看后台'),
                    ),
                ],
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
                    onChanged: (_) => drafts[_draftKey] = input.text,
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
                  onPressed: canStop ? () => _stop() : (busy ? null : _send),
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

class _AiTurn {
  final String id, connectionId, hostKey;
  final int sessionGeneration, settingsGeneration;
  final TerminalSession session;
  final AiRequestController request;
  final AiPermission permission;
  final DateTime startedAt;
  _AiMessage? bubble;
  bool toolSubmitted = false;
  _AiTurn({
    required this.id,
    required this.connectionId,
    required this.hostKey,
    required this.sessionGeneration,
    required this.settingsGeneration,
    required this.session,
    required this.request,
    required this.permission,
    required this.startedAt,
    this.bubble,
  });
}

class _AiToolOp {
  final String command, status;
  const _AiToolOp(this.command, this.status);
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
  final Future<void> Function() onExportAll;
  final Future<List<AiConversation>> Function(String id, String title) onRename;
  final AiHistoryFavorites favorites;
  const _AiHistoryDialog({
    required this.conversations,
    required this.hostLabel,
    required this.activeId,
    required this.busy,
    required this.onSelect,
    required this.onDelete,
    required this.onImport,
    required this.onExport,
    required this.onExportAll,
    required this.onRename,
    required this.favorites,
  });

  @override
  State<_AiHistoryDialog> createState() => _AiHistoryDialogState();
}

class _AiHistoryDialogState extends State<_AiHistoryDialog> {
  late List<AiConversation> items = List.of(widget.conversations);
  bool working = false;
  String query = '';

  List<AiConversation> get visibleItems {
    final needle = query.trim().toLowerCase();
    final filtered = needle.isEmpty
        ? [...items]
        : [
            for (final item in items)
              if (item.title.toLowerCase().contains(needle) ||
                  item.messages.any(
                    (message) => message.content.toLowerCase().contains(needle),
                  ))
                item,
          ];
    filtered.sort((a, b) {
      final af = widget.favorites.ids.contains(a.id);
      final bf = widget.favorites.ids.contains(b.id);
      if (af != bf) return af ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return filtered;
  }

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

  Future<void> _rename(AiConversation conversation) async {
    final controller = TextEditingController(text: conversation.title);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名对话'),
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
    controller.dispose();
    if (next == null) return;
    setState(() => working = true);
    try {
      items = List.of(await widget.onRename(conversation.id, next));
    } finally {
      if (mounted) setState(() => working = false);
    }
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
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: '搜索当前主机对话',
                isDense: true,
              ),
              onChanged: (value) => setState(() => query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: visibleItems.isEmpty
                  ? Center(
                      child: Text(
                        query.trim().isEmpty ? '暂无历史对话' : '没有匹配的对话',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: visibleItems.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = visibleItems[index];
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
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: widget.favorites.ids.contains(item.id)
                                    ? '取消收藏'
                                    : '收藏',
                                visualDensity: VisualDensity.compact,
                                onPressed: widget.busy || working
                                    ? null
                                    : () async {
                                        await widget.favorites.toggle(item.id);
                                        if (mounted) setState(() {});
                                      },
                                icon: Icon(
                                  widget.favorites.ids.contains(item.id)
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  size: 17,
                                ),
                              ),
                              IconButton(
                                tooltip: '重命名',
                                visualDensity: VisualDensity.compact,
                                onPressed: widget.busy || working
                                    ? null
                                    : () => _rename(item),
                                icon: const Icon(Icons.edit_outlined, size: 17),
                              ),
                              IconButton(
                                tooltip: '删除对话',
                                visualDensity: VisualDensity.compact,
                                onPressed: widget.busy || working
                                    ? null
                                    : () => _delete(item),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 17,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: working ? null : _export,
          icon: const Icon(Icons.save_alt, size: 16),
          label: const Text('导出'),
        ),
        TextButton(
          onPressed: working ? null : () => widget.onExportAll(),
          child: const Text('全部主机备份'),
        ),
        TextButton.icon(
          onPressed: working || widget.busy ? null : _import,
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

class _EditCommandDialog extends StatefulWidget {
  final String command;
  const _EditCommandDialog({required this.command});

  @override
  State<_EditCommandDialog> createState() => _EditCommandDialogState();
}

class _EditCommandDialogState extends State<_EditCommandDialog> {
  late final TextEditingController controller = TextEditingController(
    text: widget.command,
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑命令'),
      content: TextField(
        controller: controller,
        maxLines: 6,
        decoration: const InputDecoration(helperText: '修改后需要重新审批，不会沿用原来的批准'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
