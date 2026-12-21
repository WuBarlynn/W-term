import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/ai_assistant.dart';
import '../app/font_catalog.dart';
import '../app/background_terminal.dart';
import '../app/errors.dart';
import '../app/terminal_session.dart';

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
        content: const Text('只删除本机保存的接口配置和 API Key。'),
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
                helperText: '保存在系统安全存储，本机使用，不进入同步快照',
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
  const AiAssistantDialog({
    super.key,
    required this.session,
    this.backgroundTerminal,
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
  final VoidCallback? onOpenBackground;
  final bool active;
  const AiAssistantPanel({
    super.key,
    required this.session,
    this.backgroundTerminal,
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
  AiSettings settings = const AiSettings();
  bool loading = true, busy = false, fullContext = true;
  String? error;
  AiRequestController? _request;

  BackgroundTerminal get _background =>
      widget.backgroundTerminal ?? backgroundTerminal;

  @override
  void initState() {
    super.initState();
    inputFocus = FocusNode(onKeyEvent: _onInputKey);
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
      if (mounted) setState(() => settings = saved);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    input.dispose();
    inputFocus.dispose();
    scroll.dispose();
    super.dispose();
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
    } on AiRequestCancelled {
      if (mounted) {
        setState(() {
          const note = '（已停止等待 AI 响应；已开始的远端命令可能继续运行）';
          bubble.text = bubble.text.trim().isEmpty
              ? note
              : '${bubble.text}\n\n$note';
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = userFacingError(e);
          if (bubble.text.trim().isEmpty) messages.remove(bubble);
        });
      }
    } finally {
      if (identical(_request, request)) _request = null;
      if (mounted) setState(() => busy = false);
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
      await _background.run(
        widget.session.connectionId,
        command,
        source: '后台终端',
      );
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
                        '${settings.model} · $permissionLabel',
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
                IconButton(
                  tooltip: '预览发送上下文',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy ? null : _previewContext,
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                ),
                if (widget.onOpenBackground != null)
                  IconButton(
                    tooltip: '打开后台终端',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onOpenBackground,
                    icon: const Icon(Icons.terminal_rounded, size: 17),
                  ),
                IconButton(
                  tooltip: '清空对话',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy || messages.isEmpty
                      ? null
                      : () => setState(messages.clear),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 17),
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
                            child: SelectableText(
                              message.text,
                              style: TextStyle(
                                fontFamily: message.role == 'output'
                                    ? 'monospace'
                                    : null,
                                fontFamilyFallback: message.role == 'output'
                                    ? monoFontFallback
                                    : null,
                                fontSize: 12,
                              ),
                            ),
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
  _AiMessage(this.role, this.text, [this.command]);
  factory _AiMessage.user(String text) => _AiMessage('user', text);
  factory _AiMessage.assistant(String text, String? command) =>
      _AiMessage('assistant', text, command);
}
