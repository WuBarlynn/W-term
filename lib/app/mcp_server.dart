import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'secure_store.dart';

import 'ai_assistant.dart' show isHighRiskCommand;
import 'errors.dart';
import 'update_checker.dart' show appVersion;

const mcpDefaultPort = 18765;
const mcpMaxBodyBytes = 4 * 1024 * 1024;

abstract interface class McpWorkspaceBridge {
  Future<Map<String, Object?>> mcpAppInfo();
  Future<List<Map<String, Object?>>> mcpListWindows();
  Future<List<Map<String, Object?>>> mcpListHosts();
  Future<Map<String, Object?>?> mcpGetHost(String hostId);
  Future<List<Map<String, Object?>>> mcpListSessions();
  Future<Map<String, Object?>> mcpActiveContext();
  Future<Map<String, Object?>> mcpOpenTerminal({
    required String hostId,
    required bool background,
    String? title,
    required String client,
  });
  Future<Map<String, Object?>> mcpReadTerminal({
    String? sessionId,
    required int tail,
    required bool visibleOnly,
    required bool redact,
  });
  Future<Map<String, Object?>> mcpSendTerminal({
    required String sessionId,
    required String text,
    required bool enter,
    required String client,
  });
  Future<Map<String, Object?>> mcpRunCommand({
    String? sessionId,
    required String command,
    required String client,
  });
  Future<List<Map<String, Object?>>> mcpListBackgroundTerminals({
    required int tail,
  });
  Future<Map<String, Object?>> mcpFocusTerminal(String sessionId);
  Future<Map<String, Object?>> mcpCloseTerminal(
    String sessionId, {
    required String client,
  });
  Future<Map<String, Object?>> mcpListFiles({
    required String sessionId,
    required String path,
  });
  Future<Map<String, Object?>> mcpReadFile({
    required String sessionId,
    required String path,
    required int maxBytes,
  });
  Future<List<Map<String, Object?>>> mcpListSnippets();
  Future<List<Map<String, Object?>>> mcpListProcesses({String? sessionId});
  Future<List<Map<String, Object?>>> mcpListDockerContainers({
    String? sessionId,
  });
  Future<Map<String, Object?>> mcpGetMetrics({String? sessionId});
  Future<Map<String, Object?>> mcpSyncStatus();
  Future<Map<String, Object?>> mcpWriteFile({
    required String sessionId,
    required String path,
    required String text,
    required String client,
  });
  Future<Map<String, Object?>> mcpMakeDirectory({
    required String sessionId,
    required String path,
    required String client,
  });
  Future<Map<String, Object?>> mcpRenamePath({
    required String sessionId,
    required String path,
    required String name,
    required String client,
  });
  Future<Map<String, Object?>> mcpDeletePath({
    required String sessionId,
    required String path,
    required String client,
  });
  Future<Map<String, Object?>> mcpSaveSnippet({
    required String id,
    required String name,
    required String command,
    required List<String> tags,
    required String client,
  });
  Future<Map<String, Object?>> mcpDeleteSnippet(
    String id, {
    required String client,
  });
  Future<Map<String, Object?>> mcpKillProcess({
    String? sessionId,
    required int pid,
    required String signal,
    required String client,
  });
  Future<Map<String, Object?>> mcpDockerAction({
    String? sessionId,
    required String container,
    required String action,
    required String client,
  });
  Future<List<Map<String, Object?>>> mcpListTmuxSessions({String? sessionId});
  Future<Map<String, Object?>> mcpCaptureTmuxPane({
    String? sessionId,
    required String target,
    required int tail,
  });
  Future<Map<String, Object?>> mcpCreateTmuxSession({
    String? sessionId,
    required String name,
    required String client,
  });
  Future<Map<String, Object?>> mcpRenameTmuxSession({
    String? sessionId,
    required String oldName,
    required String newName,
    required String client,
  });
  Future<Map<String, Object?>> mcpKillTmuxSession({
    String? sessionId,
    required String name,
    required String client,
  });
  Future<Map<String, Object?>> mcpListForwardings({
    String? sessionId,
    String? hostId,
  });
  Future<Map<String, Object?>> mcpStartForward({
    String? sessionId,
    required String ruleId,
    required String client,
  });
  Future<Map<String, Object?>> mcpStopForward({
    String? sessionId,
    required String forwardId,
    required String client,
  });
  Future<List<Map<String, Object?>>> mcpListTabs();
  Future<List<Map<String, Object?>>> mcpListIdentities();
  Future<List<String>> mcpListFolders();
  Future<Map<String, Object?>> mcpSaveHost(
    Map<String, Object?> input, {
    required String client,
  });
  Future<Map<String, Object?>> mcpDeleteHost(
    String hostId, {
    required String client,
  });
  Future<Map<String, Object?>> mcpRunSync({required String client});
  Future<List<Map<String, Object?>>> mcpListSyncHistory();
  Future<Map<String, Object?>?> mcpSyncConflicts();
  Future<Map<String, Object?>> mcpResolveSyncConflict({
    required String reviewId,
    required List<Map<String, String>> choices,
    required String client,
  });
  Future<Map<String, Object?>> mcpRestoreSyncRevision({
    required String revision,
    required String client,
  });
}

class McpToolException implements Exception {
  final String message;
  const McpToolException(this.message);
  @override
  String toString() => message;
}

class _SseClient {
  final HttpResponse response;
  final Timer heartbeat;
  String clientName;
  _SseClient(this.response, this.heartbeat, this.clientName);
}

class _PendingConfirmation {
  final String toolName, argsJson, summary;
  final DateTime expiresAt;
  const _PendingConfirmation({
    required this.toolName,
    required this.argsJson,
    required this.summary,
    required this.expiresAt,
  });
}

/// Local-only MCP server embedded in the desktop workspace. Supports Streamable
/// HTTP at `/mcp` and legacy MCP SSE at `/sse` + `/messages`.
class McpServer extends ChangeNotifier {
  final FlutterSecureStorage storage;
  final int preferredPort;
  static const _tokenKey = 'wterm.mcp.token.v1';
  static const _approvalKey = 'wterm.mcp.approval.v1';

  McpServer({
    this.storage = const WTermSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.unlocked_this_device,
      ),
    ),
    this.preferredPort = mcpDefaultPort,
  });

  McpWorkspaceBridge? _bridge;
  HttpServer? _server;
  String _token = '';
  String _clientName = 'MCP';
  bool _requireConfirmation = true;
  String? error;
  Future<void>? _starting;
  int _generation = 0;
  final Map<String, _SseClient> _sseClients = {};
  final Map<String, _PendingConfirmation> _pendingConfirmations = {};
  static const _confirmationLifetime = Duration(minutes: 2);

  static const _alwaysConfirmTools = {
    'close_terminal',
    'write_file',
    'make_directory',
    'rename_path',
    'delete_path',
    'save_snippet',
    'delete_snippet',
    'kill_process',
    'docker_action',
    'rename_tmux_session',
    'kill_tmux_session',
    'start_forward',
    'stop_forward',
    'save_host',
    'delete_host',
    'run_sync',
    'resolve_sync_conflict',
    'restore_sync_revision',
  };

  bool get running => _server != null;
  bool get attached => _bridge != null;
  int? get port => _server?.port;
  String get token => _token;
  String get clientName => _clientName;
  bool get requireConfirmation => _requireConfirmation;

  Future<void> setRequireConfirmation(bool value) async {
    if (_requireConfirmation == value) return;
    _requireConfirmation = value;
    _pendingConfirmations.clear();
    notifyListeners();
    try {
      await storage.write(
        key: _approvalKey,
        value: value ? 'required' : 'none',
      );
    } catch (_) {
      // Keep the in-memory preference when secure storage is unavailable.
    }
  }

  String get streamableEndpoint =>
      running ? 'http://127.0.0.1:${_server!.port}/mcp' : '';
  String get sseEndpoint =>
      running ? 'http://127.0.0.1:${_server!.port}/sse' : '';

  Future<void> attach(McpWorkspaceBridge bridge) async {
    _bridge = bridge;
    if (_server == null) await _start();
    notifyListeners();
  }

  void detach(McpWorkspaceBridge bridge) {
    if (!identical(_bridge, bridge)) return;
    _bridge = null;
    _generation++;
    final server = _server;
    _server = null;
    _starting = null;
    for (final client in _sseClients.values) {
      client.heartbeat.cancel();
      unawaited(client.response.close().catchError((Object _) {}));
    }
    _sseClients.clear();
    _pendingConfirmations.clear();
    if (server != null) unawaited(server.close(force: true));
    notifyListeners();
  }

  Future<void> _start() async {
    if (_starting != null) return _starting;
    final starting = _startInner();
    _starting = starting;
    try {
      await starting;
    } finally {
      if (identical(_starting, starting)) _starting = null;
    }
  }

  Future<void> _startInner() async {
    if (_server != null) return;
    final generation = _generation;
    _token = await _loadOrCreateToken();
    try {
      final saved = await storage.read(key: _approvalKey);
      if (saved == 'none') _requireConfirmation = false;
      if (saved == 'required') _requireConfirmation = true;
    } catch (_) {
      // Default to requiring approval when the preference cannot be read.
    }
    HttpServer? bound;
    Object? lastError;
    final candidates = preferredPort == 0
        ? const [0]
        : [for (var offset = 0; offset < 6; offset++) preferredPort + offset];
    for (final candidate in candidates) {
      try {
        bound = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          candidate,
          shared: false,
        );
        break;
      } catch (e) {
        lastError = e;
      }
    }
    if (generation != _generation || _bridge == null) {
      if (bound != null) await bound.close(force: true);
      return;
    }
    if (bound == null) {
      error = '无法启动本地 MCP 服务：${lastError ?? '端口不可用'}';
      notifyListeners();
      return;
    }
    error = null;
    _server = bound;
    bound.listen((request) => unawaited(_handleRequest(request)));
    notifyListeners();
  }

  Future<String> _loadOrCreateToken() async {
    try {
      final existing = await storage.read(key: _tokenKey);
      if (existing != null && existing.length >= 24) return existing;
    } catch (_) {
      // A denied keychain read falls back to a per-launch token.
    }
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final generated = base64UrlEncode(bytes).replaceAll('=', '');
    try {
      await storage.write(key: _tokenKey, value: generated);
    } catch (_) {
      // Keep the generated token in memory when secure storage is unavailable.
    }
    return generated;
  }

  bool _authorized(HttpRequest request) {
    if (_token.isEmpty) return false;
    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final bearer = auth.startsWith('Bearer ') ? auth.substring(7).trim() : '';
    final header = request.headers.value('x-wterm-mcp-token') ?? '';
    final query = request.uri.queryParameters['token'] ?? '';
    return bearer == _token || header == _token || query == _token;
  }

  void _unauthorized(HttpResponse response) {
    response.statusCode = HttpStatus.unauthorized;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode({'error': 'unauthorized'}));
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (path == '/mcp') {
        if (request.method == 'POST') {
          await _handleMcpPost(request);
        } else if (request.method == 'DELETE') {
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
        } else {
          request.response.statusCode = HttpStatus.methodNotAllowed;
          request.response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
          await request.response.close();
        }
        return;
      }
      if (path == '/sse' && request.method == 'GET') {
        await _handleSse(request);
        return;
      }
      if (path == '/messages' && request.method == 'POST') {
        await _handleSseMessage(request);
        return;
      }
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (e) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'error': userFacingError(e)}));
        await request.response.close();
      } catch (_) {
        // Response may already be closed.
      }
    }
  }

  Future<Map<String, Object?>?> _readJsonRpc(HttpRequest request) async {
    final bytes = <int>[];
    await for (final chunk in request) {
      bytes.addAll(chunk);
      if (bytes.length > mcpMaxBodyBytes) {
        throw const FormatException('MCP 请求超过 4 MiB');
      }
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is Map) return Map<String, Object?>.from(decoded);
    if (decoded is List) {
      return {'__batch__': decoded};
    }
    throw const FormatException('MCP JSON-RPC 格式无效');
  }

  Future<void> _handleMcpPost(HttpRequest request) async {
    if (!_authorized(request)) {
      _unauthorized(request.response);
      await request.response.close();
      return;
    }
    final payload = await _readJsonRpc(request);
    if (payload == null) return;
    final client =
        request.headers.value('x-wterm-mcp-client') ??
        (request.uri.queryParameters['client'] ?? '');
    if (payload.containsKey('__batch__')) {
      final list = payload['__batch__'] as List;
      final responses = <Map<String, Object?>>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final response = await dispatch(
          Map<String, Object?>.from(raw),
          client: client.isEmpty ? null : client,
        );
        if (response != null) responses.add(response);
      }
      request.response.headers.contentType = ContentType.json;
      request.response.headers.set('Mcp-Session-Id', 'wterm-local');
      request.response.write(jsonEncode(responses));
      await request.response.close();
      return;
    }
    final response = await dispatch(
      payload,
      client: client.isEmpty ? null : client,
    );
    if (response == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    request.response.headers.contentType = ContentType.json;
    request.response.headers.set('Mcp-Session-Id', 'wterm-local');
    request.response.write(jsonEncode(response));
    await request.response.close();
  }

  Future<void> _handleSse(HttpRequest request) async {
    if (!_authorized(request)) {
      _unauthorized(request.response);
      await request.response.close();
      return;
    }
    final response = request.response;
    response.statusCode = HttpStatus.ok;
    response.bufferOutput = false;
    response.headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream');
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    response.headers.set(HttpHeaders.connectionHeader, 'keep-alive');
    final sessionId =
        'sse-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
    final heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      try {
        response.write(': ping\n\n');
        unawaited(response.flush().catchError((Object _) {}));
      } catch (_) {
        // Cleanup happens on response done/error.
      }
    });
    _sseClients[sessionId] = _SseClient(response, heartbeat, _clientName);
    response.write('event: endpoint\ndata: /messages?sessionId=$sessionId\n\n');
    await response.flush();
    unawaited(
      response.done
          .whenComplete(() {
            heartbeat.cancel();
            _sseClients.remove(sessionId);
          })
          .catchError((Object _) {}),
    );
  }

  Future<void> _handleSseMessage(HttpRequest request) async {
    if (!_authorized(request)) {
      _unauthorized(request.response);
      await request.response.close();
      return;
    }
    final sessionId = request.uri.queryParameters['sessionId'] ?? '';
    final sse = _sseClients[sessionId];
    if (sse == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final payload = await _readJsonRpc(request);
    if (payload == null) return;
    if (payload.containsKey('__batch__')) {
      for (final raw in payload['__batch__'] as List) {
        if (raw is! Map) continue;
        final response = await dispatch(
          Map<String, Object?>.from(raw),
          client: sse.clientName,
        );
        if (response != null) _writeSse(sse, response);
      }
    } else {
      final response = await dispatch(payload, client: sse.clientName);
      if (response != null) _writeSse(sse, response);
    }
    request.response.statusCode = HttpStatus.accepted;
    await request.response.close();
  }

  void _writeSse(_SseClient sse, Map<String, Object?> response) {
    try {
      sse.response.write('event: message\ndata: ${jsonEncode(response)}\n\n');
      unawaited(sse.response.flush().catchError((Object _) {}));
    } catch (_) {
      sse.heartbeat.cancel();
    }
  }

  Map<String, Object?> _errorResponse(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  @visibleForTesting
  Future<Map<String, Object?>?> dispatch(
    Map<String, Object?> rpc, {
    String? client,
  }) async {
    final hasId = rpc.containsKey('id');
    final id = rpc['id'];
    final method = rpc['method'];
    if (rpc['jsonrpc'] != '2.0' || method is! String) {
      return hasId ? _errorResponse(id, -32600, '无效的 JSON-RPC 请求') : null;
    }
    if (method.startsWith('notifications/')) return null;
    final params = rpc['params'] is Map
        ? Map<String, Object?>.from(rpc['params'] as Map)
        : <String, Object?>{};
    try {
      switch (method) {
        case 'initialize':
          final info = params['clientInfo'];
          if (info is Map && info['name'] is String) {
            final name = (info['name'] as String).trim();
            if (name.isNotEmpty) {
              _clientName = name.length > 64 ? name.substring(0, 64) : name;
            }
          }
          final requested = params['protocolVersion'];
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'protocolVersion': requested is String && requested.isNotEmpty
                  ? requested
                  : '2025-03-26',
              'capabilities': {
                'tools': {'listChanged': false},
                'resources': {'subscribe': false, 'listChanged': false},
                'prompts': {},
              },
              'serverInfo': {'name': 'wterm', 'version': appVersion},
              'instructions': 'W Term 本地 SSH/SFTP 工作区 MCP 服务。可通过 open_terminal 创建后台 AI 终端，通过 read_terminal 读取当前窗口或后台终端；用户可在 W Term 界面打开后台终端并接管，同一会话 ID 保持有效。危险操作首次调用会返回 structuredContent.requiresConfirmation 与 confirmationToken，请向用户确认后使用相同工具和参数并附加 confirmation_token 重试（120 秒内单次有效）；若用户已在 W Term 关闭危险操作确认，则工具直接执行。',
            },
          };
        case 'ping':
          return {'jsonrpc': '2.0', 'id': id, 'result': {}};
        case 'tools/list':
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': {'tools': _toolDefinitionsForList()},
          };
        case 'tools/call':
          final name = params['name'];
          if (name is! String) {
            return _errorResponse(id, -32602, '缺少工具名称');
          }
          final rawArgs = params['arguments'] is Map
              ? Map<String, Object?>.from(params['arguments'] as Map)
              : <String, Object?>{};
          final cleanArgs = Map<String, Object?>.from(rawArgs)
            ..remove('confirmation_token');
          final toolClient = client == null || client.trim().isEmpty
              ? _clientName
              : client.trim();
          if (_needsConfirmation(name, cleanArgs)) {
            final token = rawArgs['confirmation_token'];
            if (token is! String ||
                !_consumeConfirmation(token, name, cleanArgs)) {
              return {
                'jsonrpc': '2.0',
                'id': id,
                'result': _confirmationRequired(name, cleanArgs, toolClient),
              };
            }
          }
          final result = await _callTool(name, cleanArgs, toolClient);
          return {'jsonrpc': '2.0', 'id': id, 'result': result};
        case 'resources/list':
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'resources': [
                _resource('wterm://windows', '窗口与活动会话', '当前 W Term 窗口与活动终端信息'),
                _resource(
                  'wterm://windows/main/active-terminal',
                  '当前活动终端',
                  '当前活动窗口活动会话的终端内容',
                ),
                _resource('wterm://hosts', '主机列表', '已保存主机摘要（不含凭据）'),
                _resource('wterm://sessions', '终端会话列表', '当前窗口与 MCP 后台终端会话'),
                _resource(
                  'wterm://background-terminals',
                  'MCP 后台终端',
                  'MCP 创建的后台 AI 终端列表与尾部输出',
                ),
              ],
            },
          };
        case 'resources/templates/list':
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'resourceTemplates': [
                {
                  'uriTemplate': 'wterm://sessions/{sessionId}/terminal',
                  'name': '终端会话内容',
                  'description': '读取指定终端会话（含后台 MCP 终端），支持 ?tail=200 查询参数',
                  'mimeType': 'text/plain',
                },
              ],
            },
          };
        case 'resources/read':
          final uri = params['uri'];
          if (uri is! String) {
            return _errorResponse(id, -32602, '缺少资源 URI');
          }
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': await _readResource(uri),
          };
        case 'prompts/list':
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': {'prompts': _prompts},
          };
        case 'prompts/get':
          final promptName = params['name'];
          final prompt = _prompts
              .where((item) => item['name'] == promptName)
              .firstOrNull;
          if (prompt == null) {
            return _errorResponse(id, -32602, '提示词不存在：$promptName');
          }
          return {
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'description': prompt['description'],
              'messages': [
                {
                  'role': 'user',
                  'content': {
                    'type': 'text',
                    'text':
                        '${prompt['description']}。请先调用 get_active_context 和 read_terminal 获取当前终端状态，再进行操作；不要猜测未读取的信息。',
                  },
                },
              ],
            },
          };
        default:
          return _errorResponse(id, -32601, '不支持的方法：$method');
      }
    } on FormatException catch (e) {
      return _errorResponse(id, -32602, e.message);
    } catch (e) {
      return _errorResponse(id, -32603, userFacingError(e));
    }
  }

  bool _needsConfirmation(String tool, Map<String, Object?> args) {
    if (!_requireConfirmation) return false;
    if (_alwaysConfirmTools.contains(tool)) return true;
    if (tool == 'send_terminal') {
      if (args['enter'] == false) return false;
      final text = args['text'];
      return text is String && isHighRiskCommand(text.trim());
    }
    if (tool == 'run_command') {
      final command = args['command'];
      return command is String && isHighRiskCommand(command.trim());
    }
    return false;
  }

  Object? _canonicalValue(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => '$key').toList()..sort();
      return {for (final key in keys) key: _canonicalValue(value[key])};
    }
    if (value is List) return [for (final item in value) _canonicalValue(item)];
    return value;
  }

  String _argsFingerprint(Map<String, Object?> args) =>
      jsonEncode(_canonicalValue(args));

  String _confirmationSummary(String tool, Map<String, Object?> args) {
    final buffer = StringBuffer(tool);
    for (final entry in args.entries) {
      var value = '${entry.value}';
      value = value.replaceAll('\n', ' ');
      if (value.length > 300) value = '${value.substring(0, 300)}…';
      buffer.write(' ${entry.key}=$value');
    }
    return buffer.toString();
  }

  Map<String, Object?> _confirmationRequired(
    String tool,
    Map<String, Object?> args,
    String client,
  ) {
    final now = DateTime.now();
    _pendingConfirmations.removeWhere(
      (_, pending) => pending.expiresAt.isBefore(now),
    );
    if (_pendingConfirmations.length >= 200) {
      final oldest = _pendingConfirmations.entries.reduce(
        (a, b) => a.value.expiresAt.isBefore(b.value.expiresAt) ? a : b,
      );
      _pendingConfirmations.remove(oldest.key);
    }
    final random = Random.secure();
    String token;
    do {
      final bytes = List<int>.generate(18, (_) => random.nextInt(256));
      token = base64UrlEncode(bytes).replaceAll('=', '');
    } while (_pendingConfirmations.containsKey(token));
    final summary = _confirmationSummary(tool, args);
    _pendingConfirmations[token] = _PendingConfirmation(
      toolName: tool,
      argsJson: _argsFingerprint(args),
      summary: summary,
      expiresAt: now.add(_confirmationLifetime),
    );
    final text =
        '需要用户确认后执行：$summary\n'
        '请调用方 AI 向用户明确说明上述操作并取得同意；用户确认后，'
        '使用相同工具和相同参数，并额外传入 confirmation_token="$token" 再次调用。'
        '令牌 120 秒内有效且仅可使用一次。';
    return {
      'content': [
        {'type': 'text', 'text': text},
      ],
      'structuredContent': {
        'requiresConfirmation': true,
        'tool': tool,
        'client': client,
        'confirmationToken': token,
        'summary': summary,
        'expiresInSeconds': _confirmationLifetime.inSeconds,
      },
    };
  }

  bool _consumeConfirmation(
    String token,
    String tool,
    Map<String, Object?> args,
  ) {
    final now = DateTime.now();
    _pendingConfirmations.removeWhere(
      (_, pending) => pending.expiresAt.isBefore(now),
    );
    final pending = _pendingConfirmations[token];
    if (pending == null) return false;
    if (pending.toolName != tool) return false;
    if (pending.argsJson != _argsFingerprint(args)) return false;
    _pendingConfirmations.remove(token);
    return true;
  }

  List<Map<String, Object?>> _toolDefinitionsForList() {
    const tokenProperty = {
      'type': 'string',
      'description': '危险操作确认令牌。首次调用不要传；向用户确认后带上返回的 confirmation_token 重试。',
    };
    return [
      for (final tool in _tools)
        if (_alwaysConfirmTools.contains(tool['name']))
          {
            ...tool,
            'inputSchema': () {
              final schema = Map<String, Object?>.from(
                tool['inputSchema'] as Map,
              );
              final properties = Map<String, Object?>.from(
                schema['properties'] as Map,
              )..['confirmation_token'] = tokenProperty;
              return {...schema, 'properties': properties};
            }(),
          }
        else if (tool['name'] == 'send_terminal' ||
            tool['name'] == 'run_command')
          {
            ...tool,
            'inputSchema': () {
              final schema = Map<String, Object?>.from(
                tool['inputSchema'] as Map,
              );
              final properties = Map<String, Object?>.from(
                schema['properties'] as Map,
              )..['confirmation_token'] = tokenProperty;
              return {...schema, 'properties': properties};
            }(),
          }
        else
          tool,
    ];
  }

  Map<String, Object?> _resource(
    String uri,
    String name,
    String description,
  ) => {
    'uri': uri,
    'name': name,
    'description': description,
    'mimeType': uri.endsWith('terminal') ? 'text/plain' : 'application/json',
  };

  Future<Map<String, Object?>> _readResource(String uri) async {
    final bridge = _bridge;
    if (bridge == null) {
      throw const McpToolException('W Term 未连接或保险库已锁定');
    }
    final parsed = Uri.tryParse(uri);
    if (parsed == null || parsed.scheme != 'wterm') {
      throw const FormatException('不支持的资源 URI');
    }
    if (uri == 'wterm://windows') {
      return _textContents(
        uri,
        _pretty(await bridge.mcpListWindows()),
        'application/json',
      );
    }
    if (uri == 'wterm://hosts') {
      return _textContents(
        uri,
        _pretty(await bridge.mcpListHosts()),
        'application/json',
      );
    }
    if (uri == 'wterm://sessions') {
      return _textContents(
        uri,
        _pretty(await bridge.mcpListSessions()),
        'application/json',
      );
    }
    if (uri == 'wterm://background-terminals') {
      final tail = int.tryParse(parsed.queryParameters['tail'] ?? '') ?? 5;
      return _textContents(
        uri,
        _pretty(
          await bridge.mcpListBackgroundTerminals(tail: tail.clamp(1, 200)),
        ),
        'application/json',
      );
    }
    if (parsed.host == 'windows' &&
        parsed.pathSegments.join('/') == 'main/active-terminal') {
      final tail = int.tryParse(parsed.queryParameters['tail'] ?? '') ?? 200;
      final result = await bridge.mcpReadTerminal(
        tail: tail.clamp(1, 2000),
        visibleOnly: parsed.queryParameters['scope'] == 'visible',
        redact: parsed.queryParameters['redact'] != 'false',
      );
      return _textContents(uri, '${result['text'] ?? ''}', 'text/plain');
    }
    if (parsed.host == 'sessions') {
      final segments = parsed.pathSegments;
      if (segments.length >= 2 && segments.last == 'terminal') {
        final id = segments.first;
        final tail = int.tryParse(parsed.queryParameters['tail'] ?? '') ?? 200;
        final result = await bridge.mcpReadTerminal(
          sessionId: id,
          tail: tail.clamp(1, 2000),
          visibleOnly: parsed.queryParameters['scope'] == 'visible',
          redact: parsed.queryParameters['redact'] != 'false',
        );
        return _textContents(uri, '${result['text'] ?? ''}', 'text/plain');
      }
    }
    throw const FormatException('资源不存在或不支持');
  }

  Map<String, Object?> _textContents(String uri, String text, String mime) => {
    'contents': [
      {'uri': uri, 'mimeType': mime, 'text': text},
    ],
  };

  static String _pretty(Object? value) =>
      const JsonEncoder.withIndent('  ').convert(value);

  Map<String, Object?> _jsonResult(Object? value) {
    final structured = value is Map
        ? Map<String, Object?>.from(value)
        : <String, Object?>{'result': value};
    return {
      'content': [
        {'type': 'text', 'text': _pretty(value)},
      ],
      'structuredContent': structured,
    };
  }

  Map<String, Object?> _textResult(
    String text,
    Map<String, Object?> metadata,
  ) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'structuredContent': metadata,
  };

  Map<String, Object?> _toolError(Object error) => {
    'content': [
      {'type': 'text', 'text': '执行失败：${userFacingError(error)}'},
    ],
    'isError': true,
  };

  String? _stringArg(Map<String, Object?> args, String name) {
    final value = args[name];
    return value is String ? value : null;
  }

  String _requiredString(Map<String, Object?> args, String name) {
    final value = _stringArg(args, name)?.trim() ?? '';
    if (value.isEmpty) throw McpToolException('缺少参数 $name');
    return value;
  }

  int _intArg(Map<String, Object?> args, String name, int fallback) {
    final value = args[name];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? fallback;
  }

  bool _boolArg(Map<String, Object?> args, String name, bool fallback) {
    final value = args[name];
    if (value is bool) return value;
    if (value is String) {
      if (value.toLowerCase() == 'true') return true;
      if (value.toLowerCase() == 'false') return false;
    }
    return fallback;
  }

  Future<Map<String, Object?>> _callTool(
    String name,
    Map<String, Object?> args,
    String client,
  ) async {
    final bridge = _bridge;
    if (bridge == null) {
      return _toolError(const McpToolException('W Term 未连接或保险库已锁定'));
    }
    try {
      switch (name) {
        case 'app_status':
          final info = await bridge.mcpAppInfo();
          return _jsonResult({
            ...info,
            'mcpRunning': running,
            'mcpPort': port,
            'mcpTools': _tools.length,
            'requiresConfirmation': _requireConfirmation,
            'capabilities': [
              'current-window',
              'background-mcp-terminals',
              'foreground-takeover',
            ],
          });
        case 'list_windows':
          return _jsonResult(await bridge.mcpListWindows());
        case 'get_active_context':
          return _jsonResult(await bridge.mcpActiveContext());
        case 'list_hosts':
          return _jsonResult(await bridge.mcpListHosts());
        case 'get_host':
          final host = await bridge.mcpGetHost(_requiredString(args, 'hostId'));
          if (host == null) throw const McpToolException('主机不存在');
          return _jsonResult(host);
        case 'list_sessions':
          return _jsonResult(await bridge.mcpListSessions());
        case 'open_terminal':
          final result = await bridge.mcpOpenTerminal(
            hostId: _requiredString(args, 'hostId'),
            background: _boolArg(args, 'background', true),
            title: _stringArg(args, 'title'),
            client: _stringArg(args, 'client')?.trim().isNotEmpty == true
                ? _stringArg(args, 'client')!.trim()
                : client,
          );
          return _jsonResult(result);
        case 'read_terminal':
          final result = await bridge.mcpReadTerminal(
            sessionId: _stringArg(args, 'sessionId'),
            tail: _intArg(args, 'tail', 200).clamp(1, 2000),
            visibleOnly: _stringArg(args, 'scope') == 'visible',
            redact: _boolArg(args, 'redact', true),
          );
          final text = '${result['text'] ?? ''}';
          final meta = Map<String, Object?>.from(result)..remove('text');
          return _textResult(text, meta);
        case 'send_terminal':
          return _jsonResult(
            await bridge.mcpSendTerminal(
              sessionId: _requiredString(args, 'sessionId'),
              text: _requiredString(args, 'text'),
              enter: _boolArg(args, 'enter', true),
              client: client,
            ),
          );
        case 'run_command':
          final result = await bridge.mcpRunCommand(
            sessionId: _stringArg(args, 'sessionId'),
            command: _requiredString(args, 'command'),
            client: client,
          );
          final output = '${result['output'] ?? ''}';
          final meta = Map<String, Object?>.from(result)..remove('output');
          return _textResult(output, meta);
        case 'list_background_terminals':
          return _jsonResult(
            await bridge.mcpListBackgroundTerminals(
              tail: _intArg(args, 'tail', 5).clamp(1, 200),
            ),
          );
        case 'bring_terminal_to_front':
          return _jsonResult(
            await bridge.mcpFocusTerminal(_requiredString(args, 'sessionId')),
          );
        case 'close_terminal':
          return _jsonResult(
            await bridge.mcpCloseTerminal(
              _requiredString(args, 'sessionId'),
              client: client,
            ),
          );
        case 'list_files':
          return _jsonResult(
            await bridge.mcpListFiles(
              sessionId: _requiredString(args, 'sessionId'),
              path: _stringArg(args, 'path') ?? '.',
            ),
          );
        case 'read_file':
          final result = await bridge.mcpReadFile(
            sessionId: _requiredString(args, 'sessionId'),
            path: _requiredString(args, 'path'),
            maxBytes: _intArg(
              args,
              'maxBytes',
              262144,
            ).clamp(1024, 1024 * 1024),
          );
          final text = '${result['text'] ?? ''}';
          final meta = Map<String, Object?>.from(result)..remove('text');
          return _textResult(text, meta);
        case 'list_snippets':
          return _jsonResult(await bridge.mcpListSnippets());
        case 'list_processes':
          return _jsonResult(
            await bridge.mcpListProcesses(
              sessionId: _stringArg(args, 'sessionId'),
            ),
          );
        case 'list_docker_containers':
          return _jsonResult(
            await bridge.mcpListDockerContainers(
              sessionId: _stringArg(args, 'sessionId'),
            ),
          );
        case 'get_metrics':
          return _jsonResult(
            await bridge.mcpGetMetrics(
              sessionId: _stringArg(args, 'sessionId'),
            ),
          );
        case 'sync_status':
          return _jsonResult(await bridge.mcpSyncStatus());
        case 'write_file':
          return _jsonResult(
            await bridge.mcpWriteFile(
              sessionId: _requiredString(args, 'sessionId'),
              path: _requiredString(args, 'path'),
              text: _stringArg(args, 'text') ?? '',
              client: client,
            ),
          );
        case 'make_directory':
          return _jsonResult(
            await bridge.mcpMakeDirectory(
              sessionId: _requiredString(args, 'sessionId'),
              path: _requiredString(args, 'path'),
              client: client,
            ),
          );
        case 'rename_path':
          return _jsonResult(
            await bridge.mcpRenamePath(
              sessionId: _requiredString(args, 'sessionId'),
              path: _requiredString(args, 'path'),
              name: _requiredString(args, 'name'),
              client: client,
            ),
          );
        case 'delete_path':
          return _jsonResult(
            await bridge.mcpDeletePath(
              sessionId: _requiredString(args, 'sessionId'),
              path: _requiredString(args, 'path'),
              client: client,
            ),
          );
        case 'save_snippet':
          final tags = args['tags'];
          return _jsonResult(
            await bridge.mcpSaveSnippet(
              id: _stringArg(args, 'id') ?? '',
              name: _requiredString(args, 'name'),
              command: _requiredString(args, 'command'),
              tags: [
                if (tags is List)
                  for (final tag in tags)
                    if (tag is String) tag,
              ],
              client: client,
            ),
          );
        case 'delete_snippet':
          return _jsonResult(
            await bridge.mcpDeleteSnippet(
              _requiredString(args, 'id'),
              client: client,
            ),
          );
        case 'kill_process':
          return _jsonResult(
            await bridge.mcpKillProcess(
              sessionId: _stringArg(args, 'sessionId'),
              pid: _intArg(args, 'pid', 0),
              signal: _stringArg(args, 'signal') ?? 'TERM',
              client: client,
            ),
          );
        case 'docker_action':
          return _jsonResult(
            await bridge.mcpDockerAction(
              sessionId: _stringArg(args, 'sessionId'),
              container: _requiredString(args, 'container'),
              action: _requiredString(args, 'action'),
              client: client,
            ),
          );
        case 'list_tmux_sessions':
          return _jsonResult(
            await bridge.mcpListTmuxSessions(
              sessionId: _stringArg(args, 'sessionId'),
            ),
          );
        case 'capture_tmux_pane':
          return _jsonResult(
            await bridge.mcpCaptureTmuxPane(
              sessionId: _stringArg(args, 'sessionId'),
              target: _requiredString(args, 'target'),
              tail: _intArg(args, 'tail', 200).clamp(1, 2000),
            ),
          );
        case 'create_tmux_session':
          return _jsonResult(
            await bridge.mcpCreateTmuxSession(
              sessionId: _stringArg(args, 'sessionId'),
              name: _requiredString(args, 'name'),
              client: client,
            ),
          );
        case 'rename_tmux_session':
          return _jsonResult(
            await bridge.mcpRenameTmuxSession(
              sessionId: _stringArg(args, 'sessionId'),
              oldName: _requiredString(args, 'oldName'),
              newName: _requiredString(args, 'newName'),
              client: client,
            ),
          );
        case 'kill_tmux_session':
          return _jsonResult(
            await bridge.mcpKillTmuxSession(
              sessionId: _stringArg(args, 'sessionId'),
              name: _requiredString(args, 'name'),
              client: client,
            ),
          );
        case 'list_forwardings':
          return _jsonResult(
            await bridge.mcpListForwardings(
              sessionId: _stringArg(args, 'sessionId'),
              hostId: _stringArg(args, 'hostId'),
            ),
          );
        case 'start_forward':
          return _jsonResult(
            await bridge.mcpStartForward(
              sessionId: _stringArg(args, 'sessionId'),
              ruleId: _requiredString(args, 'ruleId'),
              client: client,
            ),
          );
        case 'stop_forward':
          return _jsonResult(
            await bridge.mcpStopForward(
              sessionId: _stringArg(args, 'sessionId'),
              forwardId: _requiredString(args, 'forwardId'),
              client: client,
            ),
          );
        case 'list_tabs':
          return _jsonResult(await bridge.mcpListTabs());
        case 'list_identities':
          return _jsonResult(await bridge.mcpListIdentities());
        case 'list_folders':
          return _jsonResult(await bridge.mcpListFolders());
        case 'save_host':
          return _jsonResult(await bridge.mcpSaveHost(args, client: client));
        case 'delete_host':
          return _jsonResult(
            await bridge.mcpDeleteHost(
              _requiredString(args, 'hostId'),
              client: client,
            ),
          );
        case 'run_sync':
          return _jsonResult(await bridge.mcpRunSync(client: client));
        case 'list_sync_history':
          return _jsonResult(await bridge.mcpListSyncHistory());
        case 'list_sync_conflicts':
          return _jsonResult(await bridge.mcpSyncConflicts());
        case 'resolve_sync_conflict':
          final choices = args['choices'];
          return _jsonResult(
            await bridge.mcpResolveSyncConflict(
              reviewId: _requiredString(args, 'reviewId'),
              choices: [
                if (choices is List)
                  for (final choice in choices)
                    if (choice is Map)
                      {
                        'kind': '${choice['kind'] ?? ''}',
                        'id': '${choice['id'] ?? ''}',
                        'side': '${choice['side'] ?? ''}',
                      },
              ],
              client: client,
            ),
          );
        case 'restore_sync_revision':
          return _jsonResult(
            await bridge.mcpRestoreSyncRevision(
              revision: _requiredString(args, 'revision'),
              client: client,
            ),
          );
        default:
          throw McpToolException('未知工具：$name');
      }
    } catch (e) {
      return _toolError(e);
    }
  }

  static const List<Map<String, Object?>> _tools = [
    {
      'name': 'app_status',
      'description': '返回 W Term 版本、平台、MCP 端口与权限能力。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_windows',
      'description': '列出当前 W Term 窗口、活动标签与活动会话。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'get_active_context',
      'description': '读取当前窗口的活动标签、分屏、主机、当前目录与连接状态。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_hosts',
      'description': '列出已保存主机摘要，不返回密码、私钥或 API Key。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'get_host',
      'description': '获取单台已保存主机摘要（不含凭据）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'hostId': {'type': 'string'},
        },
        'required': ['hostId'],
      },
    },
    {
      'name': 'list_sessions',
      'description': '列出当前窗口的终端会话和 MCP 后台终端（含会话 ID、主机、连接/前台/后台状态）。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'open_terminal',
      'description': '为已保存主机打开一个交互式 SSH 终端。默认在后台创建 MCP AI 终端（不占用标签页），用户可在 W Term 顶部 MCP 按钮将其打开到前台并接管，会话 ID 保持不变。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'hostId': {'type': 'string', 'description': '已保存主机 ID（list_hosts）'},
          'background': {
            'type': 'boolean',
            'default': true,
            'description': 'true 打开为后台 MCP 终端；false 直接打开前台标签',
          },
          'title': {'type': 'string', 'description': '可选显示标题'},
        },
        'required': ['hostId'],
      },
    },
    {
      'name': 'read_terminal',
      'description': '读取终端内容。不传 sessionId 时读取当前窗口活动终端；可读取后台 MCP 终端。支持 tail 与 scope=visible。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'tail': {
            'type': 'integer',
            'default': 200,
            'minimum': 1,
            'maximum': 2000,
          },
          'scope': {
            'type': 'string',
            'enum': ['scrollback', 'visible'],
            'default': 'scrollback',
          },
          'redact': {'type': 'boolean', 'default': true},
        },
      },
    },
    {
      'name': 'send_terminal',
      'description': '向指定交互式终端发送文本（默认追加回车）；默认确认模式下高危命令返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'text': {'type': 'string'},
          'enter': {'type': 'boolean', 'default': true},
        },
        'required': ['sessionId', 'text'],
      },
    },
    {
      'name': 'run_command',
      'description': '在指定会话的 SSH 连接上执行一条非交互命令并返回输出；不传 sessionId 时使用当前活动终端；默认确认模式下高危命令返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'command': {'type': 'string'},
        },
        'required': ['command'],
      },
    },
    {
      'name': 'list_background_terminals',
      'description': '列出 MCP 创建的后台 AI 终端及最新输出预览。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'tail': {
            'type': 'integer',
            'default': 5,
            'minimum': 1,
            'maximum': 200,
          },
        },
      },
    },
    {
      'name': 'bring_terminal_to_front',
      'description': '把指定 MCP 后台终端打开到前台标签并聚焦；同一会话与连接保持，MCP 会话不会丢失。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
        },
        'required': ['sessionId'],
      },
    },
    {
      'name': 'close_terminal',
      'description': '关闭 MCP 后台终端、前台会话或已断开会话；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
        },
        'required': ['sessionId'],
      },
    },
    {
      'name': 'list_files',
      'description': '列出指定会话远程目录中的文件与文件夹。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'path': {'type': 'string', 'default': '.'},
        },
        'required': ['sessionId'],
      },
    },
    {
      'name': 'read_file',
      'description': '读取远程文本文件（默认最大 256 KiB，最多 1 MiB）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'path': {'type': 'string'},
          'maxBytes': {
            'type': 'integer',
            'default': 262144,
            'minimum': 1024,
            'maximum': 1048576,
          },
        },
        'required': ['sessionId', 'path'],
      },
    },
    {
      'name': 'list_snippets',
      'description': '列出保存的命令片段。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_processes',
      'description': '读取指定/当前会话主机的 Top 进程。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
        },
      },
    },
    {
      'name': 'list_docker_containers',
      'description': '读取指定/当前会话主机的 Docker 容器列表与实时占用。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
        },
      },
    },
    {
      'name': 'get_metrics',
      'description': '读取指定/当前会话主机的内存、负载、根分区和网卡计数摘要。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
        },
      },
    },
    {
      'name': 'sync_status',
      'description': '返回 GitHub 加密同步状态摘要（不含令牌、恢复码或密钥）。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },

    {
      'name': 'write_file',
      'description': '新建或更新远程文本文件（≤256 KiB，已有文件使用乐观冲突检查）；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'path': {'type': 'string'},
          'text': {'type': 'string'},
        },
        'required': ['sessionId', 'path', 'text'],
      },
    },
    {
      'name': 'make_directory',
      'description':
          '创建远程目录；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'path': {'type': 'string'},
        },
        'required': ['sessionId', 'path'],
      },
    },
    {
      'name': 'rename_path',
      'description': '重命名远程文件或目录（同目录内；不覆盖已有项目）；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'path': {'type': 'string'},
          'name': {'type': 'string'},
        },
        'required': ['sessionId', 'path', 'name'],
      },
    },
    {
      'name': 'delete_path',
      'description':
          '删除远程文件、链接或空目录；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'path': {'type': 'string'},
        },
        'required': ['sessionId', 'path'],
      },
    },
    {
      'name': 'save_snippet',
      'description':
          '新增或更新命令片段；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'name': {'type': 'string'},
          'command': {'type': 'string'},
          'tags': {
            'type': 'array',
            'items': {'type': 'string'},
          },
        },
        'required': ['name', 'command'],
      },
    },
    {
      'name': 'delete_snippet',
      'description':
          '删除命令片段；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'kill_process',
      'description': '向指定 PID 发送信号（TERM/KILL/INT 等）；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'pid': {'type': 'integer'},
          'signal': {'type': 'string', 'default': 'TERM'},
        },
        'required': ['pid'],
      },
    },
    {
      'name': 'docker_action',
      'description': '启动/停止/重启/暂停/恢复 Docker 容器；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'container': {'type': 'string'},
          'action': {
            'type': 'string',
            'enum': ['start', 'stop', 'restart', 'pause', 'unpause'],
          },
        },
        'required': ['container', 'action'],
      },
    },
    {
      'name': 'list_tmux_sessions',
      'description': '列出指定/当前会话主机上的 tmux 会话。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
        },
      },
    },
    {
      'name': 'capture_tmux_pane',
      'description': '读取 tmux 指定会话/窗格最近输出。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'target': {'type': 'string'},
          'tail': {'type': 'integer', 'default': 200},
        },
        'required': ['target'],
      },
    },
    {
      'name': 'create_tmux_session',
      'description': '新建后台 tmux 会话。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'name': {'type': 'string'},
        },
        'required': ['name'],
      },
    },
    {
      'name': 'rename_tmux_session',
      'description':
          '重命名 tmux 会话；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'oldName': {'type': 'string'},
          'newName': {'type': 'string'},
        },
        'required': ['oldName', 'newName'],
      },
    },
    {
      'name': 'kill_tmux_session',
      'description':
          '结束 tmux 会话；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'name': {'type': 'string'},
        },
        'required': ['name'],
      },
    },
    {
      'name': 'list_forwardings',
      'description': '列出主机保存的转发规则与当前会话活动转发。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'hostId': {'type': 'string'},
        },
      },
    },
    {
      'name': 'start_forward',
      'description':
          '启动已保存的端口转发规则；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'ruleId': {'type': 'string'},
        },
        'required': ['ruleId'],
      },
    },
    {
      'name': 'stop_forward',
      'description':
          '停止当前会话的活动端口转发；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'sessionId': {'type': 'string'},
          'forwardId': {'type': 'string'},
        },
        'required': ['forwardId'],
      },
    },
    {
      'name': 'list_tabs',
      'description': '列出当前窗口标签与标签内会话。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_identities',
      'description': '列出已保存身份的名称、用户名与认证类型（不返回凭据）。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_folders',
      'description': '列出主机文件夹。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'save_host',
      'description': '新增或更新主机配置（只写主机元数据，不接收/不返回密码私钥；可绑定已有 identityId）；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'name': {'type': 'string'},
          'host': {'type': 'string'},
          'port': {'type': 'integer', 'default': 22},
          'username': {'type': 'string'},
          'group': {'type': 'string'},
          'tags': {
            'type': 'array',
            'items': {'type': 'string'},
          },
          'favorite': {'type': 'boolean'},
          'identityId': {'type': 'string'},
          'jumpHostIds': {
            'type': 'array',
            'items': {'type': 'string'},
          },
          'startupCommand': {'type': 'string'},
          'wiki': {'type': 'string'},
        },
        'required': ['name', 'host', 'username'],
      },
    },
    {
      'name': 'delete_host',
      'description':
          '删除已保存主机；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'hostId': {'type': 'string'},
        },
        'required': ['hostId'],
      },
    },
    {
      'name': 'run_sync',
      'description':
          '执行一次 GitHub 加密同步；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_sync_history',
      'description': '读取最近同步版本历史。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'list_sync_conflicts',
      'description': '读取待处理同步冲突摘要（不含完整敏感正文）。',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
    {
      'name': 'resolve_sync_conflict',
      'description': '按冲突审阅 ID 与选项处理同步冲突；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'reviewId': {'type': 'string'},
          'choices': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'kind': {'type': 'string'},
                'id': {'type': 'string'},
                'side': {
                  'type': 'string',
                  'enum': ['local', 'remote'],
                },
              },
            },
          },
        },
        'required': ['reviewId', 'choices'],
      },
    },
    {
      'name': 'restore_sync_revision',
      'description': '恢复同步历史版本（以新提交写入，不强制推送）；默认确认模式下返回 confirmation_token，需调用方 AI 向用户确认后携带令牌重试。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'revision': {'type': 'string'},
        },
        'required': ['revision'],
      },
    },
  ];

  static const List<Map<String, Object?>> _prompts = [
    {
      'name': 'diagnose_current_terminal',
      'description': '读取当前窗口终端并诊断问题',
      'arguments': <Object?>[],
    },
    {
      'name': 'inspect_background_ai_terminal',
      'description': '检查 MCP 后台终端输出并决定是否接管或继续',
      'arguments': <Object?>[],
    },
    {
      'name': 'inspect_host_health',
      'description': '检查指定终端主机的进程、容器与资源状态',
      'arguments': <Object?>[],
    },
  ];

  @visibleForTesting
  List<String> get toolNames => [
    for (final tool in _tools) tool['name'] as String,
  ];
}

final McpServer mcpServer = McpServer();
