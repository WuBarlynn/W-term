import 'font_catalog.dart';
import 'imported_fonts.dart';
import 'onboarding.dart';
import 'shortcuts.dart';
import 'interactive_auth.dart';
import 'connection_route.dart';
import 'forward_store.dart';
import 'plugins.dart';
import 'terminal_session.dart';
import 'temporary_directory.dart';
import 'local_names.dart';
import 'terminal_appearance.dart';
import 'command_history.dart';
import 'update_checker.dart';
import 'session_handoff.dart';

import 'package:window_manager/window_manager.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;

import 'workspace_layout.dart';
import 'proxy_store.dart';
import '../features/proxy_dialog.dart';
import '../features/plugin_settings_dialog.dart';
import '../features/settings_dialog.dart';
import '../features/onboarding_dialog.dart';
import '../features/shortcut_settings_dialog.dart';
import '../features/workspace_settings_dialog.dart';
import '../features/terminal_appearance_dialog.dart';
import '../features/auth_challenge_dialog.dart';
import '../features/forwarding_dialog.dart';
import 'errors.dart';
import 'app_version_label.dart';
import 'host_store.dart';
import 'recent_hosts.dart';
import 'identity_store.dart';
import 'snippet_store.dart';
import 'sync_store.dart';
import 'sync_status.dart';
import 'synced_settings.dart';
import '../features/sync_dialog.dart';
import '../features/sync_status_popover.dart';
import '../features/right_sidebar.dart';
import '../features/system_monitor_panel.dart';
import '../features/ai_assistant_dialog.dart';
import '../features/background_terminal_panel.dart';
import '../features/mcp_background_dialog.dart';
import 'background_terminal.dart';
import 'ai_history.dart';
import 'ai_assistant.dart';
import 'mcp_server.dart';
import 'system_metrics.dart';
import 'vault_store.dart';
import '../features/snippets_dialog.dart';
import '../features/command_history_dialog.dart';
import '../features/host_editor.dart';
import '../features/identities_pane.dart';
import '../features/vault_settings.dart';
import 'task_notifications.dart';
import 'auto_backup.dart';
import 'system_notifications.dart';
import 'sync_automation.dart';
import 'deep_links.dart';
import 'window_bridge.dart';
import 'window_controls.dart';
import 'app_keys.dart';
import 'file_export.dart';
import 'file_navigation.dart';
import 'desktop_tray.dart';
import '../features/hosts_page.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xterm/zmodem.dart';

import '../features/connect_dialog.dart';
import '../features/files_pane.dart';
import '../features/transfer_status_button.dart';
import '../features/terminal_pane.dart';
import '../features/tmux_dialog.dart';
import '../src/rust/api/client.dart' as native;
import '../src/rust/api/forward.dart' as forward_native;
import '../src/rust/api/proxy.dart' show ProxyProfile;
import 'trust_store.dart';

class Workspace extends StatefulWidget {
  final TrustStore? trustStore;
  final HostStore? hostStore;
  final RecentHosts? recentHosts;
  final VoidCallback? onLock;
  const Workspace({
    super.key,
    this.trustStore,
    this.hostStore,
    this.recentHosts,
    this.onLock,
  });
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _Session {
  final String id, host, username, hostId;
  final TerminalSession terminal;
  final HostProfile? profile;
  final String? mcpClient;
  final String? mcpTitle;
  bool background;
  _Session(
    this.id,
    this.host,
    this.username,
    this.hostId,
    this.terminal, {
    this.profile,
    this.mcpClient,
    this.mcpTitle,
    this.background = false,
  });
  bool get connected => !terminal.ended;
}

class _McpConnectRequest {
  final bool background;
  final String client;
  final String? title;
  final Completer<_Session> completer;
  const _McpConnectRequest({
    required this.background,
    required this.client,
    required this.title,
    required this.completer,
  });
}

class _ExternalSshPending {
  final String host, username;
  final int port;
  String secret;
  _ExternalSshPending({
    required this.host,
    required this.port,
    required this.username,
    required this.secret,
  });
}

enum _ConnectIntent { temporary, createSaved, linkPrefill }

class _RouteHop {
  final String name, host, username, identityId, trustKey, hostId;
  final int port;
  final List<String> via;
  const _RouteHop({
    required this.name,
    required this.host,
    required this.port,
    required this.username,
    required this.identityId,
    required this.trustKey,
    required this.via,
    required this.hostId,
  });
}

class _WorkspaceState extends State<Workspace>
    with WidgetsBindingObserver, WindowListener
    implements McpWorkspaceBridge {
  late final Future<void> Function() _appCloseHandler = _confirmWindowClose;
  late final TrustStore trust = widget.trustStore ?? KeychainTrustStore();
  late final HostStore hostStore = widget.hostStore ?? KeychainHostStore();
  late final RecentHosts recentHosts = widget.recentHosts ?? RecentHosts();
  final scaffoldKey = GlobalKey<ScaffoldState>();
  final hostPanelKey = GlobalKey<HostsPageState>();
  final FolderExpansionState _folderExpansion = FolderExpansionState();
  final Map<String, SidePanelState> _sidePanels = {};
  SidePanelState _sidePanelFor(String tabId) =>
      _sidePanels.putIfAbsent(tabId, SidePanelState.new);
  bool showIdentities = false, sidebarCollapsed = false, focusMode = false;

  /// Layout facts for the current frame, computed once in [build].
  bool _phone = false;
  bool _landscapePhone = false;
  bool _wideLayout = true;
  double sidebarWidth = 256;
  int identitiesEpoch = 0;
  final sessions = <_Session>[];
  final commandHistory = CommandHistory();
  final tabs = <WorkspaceTab>[];
  List<HostProfile> _favoriteHosts = [];
  List<HostProfile> _homeHosts = [];
  List<RecentHostEntry> _recentHosts = [];
  bool _homeHostsLoading = true;
  String? _homeHostsError;
  int selected = -1, attempt = 0;
  BroadcastScope broadcastScope = BroadcastScope.off;
  String? _broadcastTabId;
  final Set<String> _broadcastSessions = {};
  bool connecting = false, preparing = false;
  Timer? _layoutSaveTimer, _updateTimer, _autoSyncTimer, _syncStatusTimer;
  SyncProfile? _syncProfile;
  int _syncConflicts = 0;
  bool _syncStatusBusy = false;
  Future<String>? _syncTask;
  final ValueNotifier<SyncRunState> _syncRunState = ValueNotifier(
    const SyncRunState(),
  );
  final GlobalKey _syncButtonAnchorKey = GlobalKey();
  bool _syncPopoverVisible = false;
  bool _syncDialogVisible = false;
  bool _syncNotifyWhenDone = false;
  bool _restoredLayout = false;
  String status = '';
  String? pending;
  String? activeOperationId, connectionRootId;
  _McpConnectRequest? _pendingMcpConnect;
  _ExternalSshPending? _pendingExternalSsh;
  bool _externalSshDialogOpen = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appWindowCloseHandler = _appCloseHandler;
    if ((Platform.isMacOS || Platform.isWindows || Platform.isLinux) &&
        hostStore is VaultSession) {
      unawaited(mcpServer.attach(this));
    }
    unawaited(_loadCommandHistory());
    unawaited(pruneStalePreviewFiles());
    unawaited(_loadFavorites());
    unawaited(_loadHomeHosts());
    if (hostStore is VaultMaintenance) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_runAutoBackup()),
      );
    }
    if (hostStore case final SyncedSettingsHost syncHost) {
      syncHost.attachSyncedSettings(
        exportSettings: SyncedSettings.export,
        importSettings: (json) async {
          await SyncedSettings.import(json);
          if (mounted) setState(() {});
        },
      );
    }
    _restartAutoSync();
    if (hostStore is FirstRunHost && hostStore is SyncStore) {
      _syncStatusTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(_refreshSyncStatus());
        unawaited(_refreshExternalHosts());
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_refreshSyncStatus());
      });
    }
    if (hostStore is FirstRunHost && !onboarding.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || onboarding.completed) return;
        final fonts = {...commonTerminalFonts, ...importedFonts.names}.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => OnboardingDialog(
            appearance: terminalAppearance,
            plugins: pluginSettings,
            store: onboarding,
            fontChoices: fonts,
          ),
        );
      });
    }
    shortcutSettings.addListener(_shortcutsChanged);
    taskMonitor.addListener(_taskCompleted);
    trayConnectRequests.addListener(_trayConnectRequested);
    trayHostConnectRequests.addListener(_trayHostRequested);
    traySettingsRequests.addListener(_traySettingsRequested);
    traySyncRequests.addListener(_traySyncRequested);
    pendingDeepLink.addListener(_deepLinkReceived);
    if (pendingDeepLink.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _deepLinkReceived());
    }
    _syncRunState.addListener(_syncRunStateChanged);
    const MethodChannel('dev.wterm/biometrics')
        .setMethodCallHandler(_handleNativeMethod);
    if (Platform.isWindows || Platform.isLinux) {
      unawaited(
        const WindowMethodChannel(
          'dev.wterm/window-recall',
          mode: ChannelMode.unidirectional,
        ).setMethodCallHandler(_handleWindowRecall),
      );
    }
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      unawaited(windowManager.setPreventClose(true).catchError((Object _) {}));
      windowManager.addListener(this);
    }
    unawaited(_restoreLayout());
    unawaited(_refreshTrayHosts());
    _trayHostTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_refreshTrayHosts()),
    );
    if (supportsUpdateChecks) {
      _updateTimer = Timer(const Duration(seconds: 6), _autoCheckUpdates);
    }
  }

  @override
  void dispose() {
    if (mcpServer.attached) mcpServer.detach(this);
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      windowManager.removeListener(this);
    }
    if (appWindowCloseHandler == _appCloseHandler) {
      appWindowCloseHandler = null;
    }
    shortcutSettings.removeListener(_shortcutsChanged);
    taskMonitor.removeListener(_taskCompleted);
    taskMonitor.cancelAll();
    trayConnectRequests.removeListener(_trayConnectRequested);
    trayHostConnectRequests.removeListener(_trayHostRequested);
    traySettingsRequests.removeListener(_traySettingsRequested);
    traySyncRequests.removeListener(_traySyncRequested);
    _trayHostTimer?.cancel();
    pendingDeepLink.removeListener(_deepLinkReceived);
    _syncRunState.removeListener(_syncRunStateChanged);
    _syncRunState.dispose();
    for (final panel in _sidePanels.values) {
      panel.dispose();
    }
    _sidePanels.clear();
    const MethodChannel('dev.wterm/biometrics').setMethodCallHandler(null);
    if (Platform.isWindows || Platform.isLinux) {
      unawaited(
        const WindowMethodChannel(
          'dev.wterm/window-recall',
          mode: ChannelMode.unidirectional,
        ).setMethodCallHandler(null),
      );
    }
    _layoutSaveTimer?.cancel();
    _updateTimer?.cancel();
    _autoSyncTimer?.cancel();
    _syncStatusTimer?.cancel();
    unawaited(_saveLayout());
    attempt++;
    final operation = activeOperationId;
    if (operation != null && hostStore is ConnectionProxyStore) {
      unawaited(
        (hostStore as ConnectionProxyStore)
            .cancelProbe(operation)
            .catchError((Object _) {}),
      );
    }
    activeOperationId = null;
    final root = connectionRootId;
    connectionRootId = null;
    if (root != null) {
      unawaited(
        native.disconnect(connectionId: root).catchError((Object _) {}),
      );
    }
    if (pending != null && pending != root) {
      unawaited(
        native.disconnect(connectionId: pending!).catchError((Object _) {}),
      );
    }
    for (final s in sessions) {
      unawaited(s.terminal.close());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshExternalHosts());
      unawaited(_refreshSyncStatus());
    }
    if (state == AppLifecycleState.paused && Platform.isIOS) {
      cancelConnect();
      // Preview policy: close on background; do not promise an alive socket.
      for (final session in sessions) {
        unawaited(session.terminal.close());
      }
      if (mounted) setState(() {});
    }
  }

  @override
  void onWindowFocus() {
    unawaited(_refreshExternalHosts());
    unawaited(_refreshSyncStatus());
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 6)),
      );
    }
  }

  Future<void> _runAutoBackup({bool force = false}) async {
    final store = hostStore;
    if (store is! VaultMaintenance) return;
    final result = await autoBackup.ensureRecent(
      store as VaultMaintenance,
      force: force,
    );
    if (!mounted) return;
    if (result.status == AutoBackupStatus.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message ?? '自动备份失败'),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: '重试',
            onPressed: () => unawaited(_runAutoBackup(force: true)),
          ),
        ),
      );
    } else if (result.warning != null) {
      message(result.warning!);
    }
  }

  void cancelConnect() {
    attempt++;
    final operation = activeOperationId;
    activeOperationId = null;
    if (operation != null && hostStore is ConnectionProxyStore) {
      unawaited(
        (hostStore as ConnectionProxyStore)
            .cancelProbe(operation)
            .catchError((Object _) {}),
      );
    }
    final root = connectionRootId;
    connectionRootId = null;
    if (root != null) {
      unawaited(
        native.disconnect(connectionId: root).catchError((Object _) {}),
      );
    }
    final id = pending;
    pending = null;
    if (id != null && id != root) {
      unawaited(native.disconnect(connectionId: id).catchError((Object _) {}));
    }
    if (mounted) {
      setState(() {
        connecting = false;
        preparing = false;
        status = '';
      });
    }
  }

  Future<(ConnectionRequest, String, HostProfile?)?> prepareConnection(
    HostProfile? profile, {
    bool allowSave = true,
    bool newRecord = false,
  }) async {
    final credentials = hostStore is IdentityStore
        ? hostStore as IdentityStore
        : null;
    if (profile != null && profile.identityId.isEmpty && credentials != null) {
      var candidates = const <HostProfile>[];
      try {
        candidates = await hostStore.read();
      } catch (_) {}
      final proxyStore = hostStore is ConnectionProxyStore
          ? hostStore as ConnectionProxyStore
          : null;
      var proxyProfiles = const <ProxyProfile>[];
      var proxyBinding = '';
      if (proxyStore != null) {
        try {
          proxyProfiles = await proxyStore.proxyProfiles();
          proxyBinding = await proxyStore.hostProxyBinding(profile.id);
        } catch (e) {
          // Do not open the editor without the current binding: saving would
          // silently reset a named proxy to inherit.
          throw StateError('无法读取代理设置：${userFacingError(e)}');
        }
      }
      if (!mounted) return null;
      profile = await showDialog<HostProfile>(
        context: context,
        barrierDismissible: false,
        builder: (_) => HostEditor(
          profile: profile,
          credentials: credentials,
          candidates: candidates,
          proxies: proxyStore,
          proxyProfiles: proxyProfiles,
          proxyBinding: proxyBinding,
          startsAsNew: newRecord,
        ),
      );
      if (profile == null || !mounted) return null;
      await hostPanelKey.currentState?.load();
    }
    if (profile != null &&
        profile.identityId.isNotEmpty &&
        credentials != null) {
      return (
        ConnectionRequest(
          host: profile.host,
          port: profile.port,
          username: profile.username,
          password: '',
          privateKey: '',
          passphrase: '',
        ),
        profile.identityId,
        profile,
      );
    }
    if (!mounted) return null;
    final request = await showDialog<ConnectionRequest>(
      context: context,
      builder: (_) => ConnectDialog(
        profile: profile,
        persistCredentials: allowSave && credentials != null,
        temporary: !allowSave,
      ),
    );
    if (request == null) return null;
    if (!mounted) {
      request.clearSecrets();
      return null;
    }
    try {
      if (allowSave &&
          credentials != null &&
          (request.password.isNotEmpty || request.privateKey.isNotEmpty)) {
        final host = HostProfile(
          id: profile?.id ?? HostProfile.newId(),
          name: profile?.name ?? request.host,
          host: request.host,
          port: request.port,
          username: request.username,
          group: profile?.group ?? '',
          tags: profile?.tags ?? [],
          favorite: profile?.favorite ?? false,
          jumpHostIds: profile?.jumpHostIds ?? const [],
          startupCommand: profile?.startupCommand ?? '',
          environment: profile?.environment ?? const [],
          wiki: profile?.wiki ?? '',
          icon: profile?.icon ?? '',
        );
        final saved = await credentials.saveHost(
          host,
          IdentityDraft(
            name: '${host.name} · ${request.username}',
            username: request.username,
            kind: request.privateKey.isEmpty ? 'password' : 'key',
            password: request.password,
            privateKey: request.privateKey,
            passphrase: request.passphrase,
          ),
        );
        request.clearSecrets();
        await hostPanelKey.currentState?.load();
        return (request, saved.identityId, saved);
      }
      return (request, '', profile);
    } catch (_) {
      request.clearSecrets();
      rethrow;
    }
  }

  Future<void> connect([
    HostProfile? profile,
    _Session? replace,
    _ConnectIntent intent = _ConnectIntent.createSaved,
  ]) async {
    if (connecting) {
      final pending = _pendingMcpConnect;
      if (pending != null && !pending.completer.isCompleted) {
        pending.completer.completeError(StateError('已有连接正在进行，请稍后重试'));
      }
      _pendingExternalSsh?.secret = '';
      _pendingExternalSsh = null;
      return;
    }
    final mcpConnect = _pendingMcpConnect;
    _pendingMcpConnect = null;
    final externalSsh = _pendingExternalSsh;
    _pendingExternalSsh = null;
    final currentAttempt = ++attempt;
    bool active() => mounted && currentAttempt == attempt;
    final operationId = HostProfile.newId();
    activeOperationId = operationId;
    connectionRootId = null;
    setState(() {
      connecting = true;
      preparing = true;
      status = '准备连接…';
    });
    String? rootId, currentId, finalId;
    ConnectionRequest? cleanup;
    bool handedOff = false;
    try {
      if (profile != null &&
          intent == _ConnectIntent.createSaved &&
          profile.id.isNotEmpty) {
        final HostProfile latest;
        try {
          final found = (await hostStore.read())
              .where((host) => host.id == profile!.id)
              .firstOrNull;
          if (!active()) return;
          if (found == null) {
            message('主机「${profile.name}」已被删除或已移除。');
            _refreshHostSummaries();
            return;
          }
          latest = found;
        } catch (e) {
          message('无法读取主机配置：${userFacingError(e)}');
          return;
        }
        profile = latest;
      }
      if (mcpConnect != null &&
          mcpConnect.background &&
          (profile == null || profile.identityId.trim().isEmpty)) {
        throw StateError('MCP 连接需要在 W Term 中为该主机保存身份（密码或密钥）');
      }
      final prepared = externalSsh != null
          ? (
              ConnectionRequest(
                host: externalSsh.host,
                port: externalSsh.port,
                username: externalSsh.username,
                password: externalSsh.secret,
                privateKey: '',
                passphrase: '',
              ),
              externalSsh.secret.isEmpty &&
                      profile != null &&
                      profile.identityId.isNotEmpty &&
                      profile.username == externalSsh.username &&
                      profile.host == externalSsh.host &&
                      profile.port == externalSsh.port
                  ? profile.identityId
                  : '',
              profile,
            )
          : await prepareConnection(
              profile,
              allowSave: intent != _ConnectIntent.temporary,
              newRecord: intent == _ConnectIntent.linkPrefill,
            );
      if (prepared == null) return;
      final (request, savedIdentityId, savedProfile) = prepared;
      externalSsh?.secret = '';
      final sessionProfile = intent == _ConnectIntent.temporary
          ? null
          : (savedProfile ?? profile);
      cleanup = request;
      if (!active()) return;
      final store = hostStore is ConnectionProxyStore
          ? hostStore as ConnectionProxyStore
          : null;
      final hops = <_RouteHop>[];
      if (profile == null) {
        hops.add(
          _RouteHop(
            name: request.host,
            host: request.host,
            port: request.port,
            username: request.username,
            identityId: '',
            trustKey: endpointKey(request.host, request.port),
            via: const [],
            hostId: sessionProfile?.id ?? '',
          ),
        );
      } else {
        final currentProfile = profile;
        final allHosts = await hostStore.read();
        if (!active()) return;
        final target =
            allHosts.where((h) => h.id == currentProfile.id).firstOrNull ??
            currentProfile;
        final route = buildRoute(target, {for (final h in allHosts) h.id: h});
        for (final hop in route) {
          hops.add(
            _RouteHop(
              name: hop.host.name,
              host: hop.host.host,
              port: hop.host.port,
              username: hop.host.username,
              identityId: hop.host.identityId,
              trustKey: hop.trustKey,
              via: hop.via,
              hostId: hop.host.id,
            ),
          );
        }
        if (hops.length > 1 && store == null) {
          throw const RouteException('当前存储不支持跳板连接');
        }
        // The user may edit the address in the connection dialog.
        final target0 = hops.removeLast();
        hops.add(
          _RouteHop(
            name: target0.name,
            host: request.host,
            port: request.port,
            username: request.username,
            identityId: target0.identityId,
            trustKey: [
              ...target0.via,
              endpointKey(request.host, request.port),
            ].join(' > '),
            via: target0.via,
            hostId: target0.hostId,
          ),
        );
      }
      for (var index = 0; index < hops.length - 1; index++) {
        if (hops[index].identityId.isEmpty) {
          throw RouteException('跳板主机「${hops[index].name}」还没有保存身份，请先编辑该主机');
        }
      }
      setState(() => preparing = false);
      String? parent;
      var connectedUsername = '';
      for (var index = 0; index < hops.length; index++) {
        final hop = hops[index];
        final isTarget = index == hops.length - 1;
        if (!active()) return;
        setState(() {
          status = hops.length == 1
              ? '正在与 ${hop.host}:${hop.port} 建立连接…'
              : '第 ${index + 1}/${hops.length} 跳：正在连接 ${hop.host}:${hop.port}…';
        });
        final identity = index == 0
            ? (store != null
                  ? await store.probeWithHostProxy(
                      hop.hostId,
                      hop.host,
                      hop.port,
                      operationId: operationId,
                    )
                  : await native.probeServer(host: hop.host, port: hop.port))
            : await store!.probeThrough(
                parent!,
                hop.host,
                hop.port,
                operationId: operationId,
              );
        currentId = identity.connectionId;
        pending = currentId;
        if (index == 0) {
          rootId = currentId;
          connectionRootId = rootId;
        }
        if (!mounted || !active()) return;
        final known = (await trust.read())[hop.trustKey];
        if (!mounted || !active()) return;
        if (known != null && known != identity.fingerprint) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('服务器指纹发生变化'),
              content: SelectableText(
                '${hops.length == 1 ? '' : '第 ${index + 1}/${hops.length} 跳：'}\n'
                '已阻止认证，未发送密码或私钥签名。\n请先向服务器管理员核实。\n\n'
                '信任上下文\n${hop.trustKey}\n\n原指纹\n$known\n\n当前指纹\n${identity.fingerprint}',
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回'),
                ),
              ],
            ),
          );
          return;
        }
        if (known == null) {
          final allow = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text(
                hops.length == 1
                    ? '验证服务器身份'
                    : '验证第 ${index + 1}/${hops.length} 跳服务器',
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hops.length == 1
                          ? '首次连接 ${hop.trustKey}，请通过可信渠道核对 SHA256 指纹。'
                          : '经 ${hop.via.join(' → ')} 连接 ${hop.host}:${hop.port}。请逐跳核对 SHA256 指纹。',
                    ),
                    const SizedBox(height: 20),
                    SelectableText(
                      identity.fingerprint,
                      style: const TextStyle(
                        fontFamily: 'Menlo',
                        fontFamilyFallback: monoFontFallback,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '确认后，指纹将保存在此设备的钥匙串中，仅用于这条路线。',
                      style: TextStyle(fontSize: 12),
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
                  child: const Text('信任并继续'),
                ),
              ],
            ),
          );
          if (allow != true || !active()) return;
          await trust.remember(hop.trustKey, identity.fingerprint);
        }
        if (!mounted || !active()) return;
        setState(() {
          status = hops.length == 1
              ? '正在认证 ${hop.username}@${hop.host}…'
              : '第 ${index + 1}/${hops.length} 跳：正在认证 ${hop.username}@${hop.host}…';
        });
        final username = await runInteractiveAuthentication(
          authenticate: () async {
            if (!isTarget) {
              final credentials = hostStore is IdentityStore
                  ? hostStore as IdentityStore
                  : null;
              if (credentials == null) {
                throw const RouteException('跳板认证需要保险库身份');
              }
              return credentials.authenticateJumpIdentity(
                hop.identityId,
                currentId!,
                identity.fingerprint,
              );
            }
            if (savedIdentityId.isNotEmpty && hostStore is IdentityStore) {
              return (hostStore as IdentityStore).authenticateIdentity(
                savedIdentityId,
                currentId!,
                identity.fingerprint,
                environment: sessionProfile?.environment ?? const [],
              );
            }
            final authentication = native.authenticate(
              connectionId: currentId!,
              approvedFingerprint: identity.fingerprint,
              username: request.username,
              password: request.password,
              privateKey: request.privateKey,
              passphrase: request.passphrase,
              environment: profile?.environment ?? const [],
            );
            request.clearSecrets();
            await authentication;
            return request.username;
          },
          poll: () => native.authChallenge(connectionId: currentId!),
          reply: (challengeId, answers) => native.answerAuthChallenge(
            connectionId: currentId!,
            challengeId: challengeId,
            answers: answers,
          ),
          cancel: () => native.disconnect(connectionId: currentId!),
          ask: (challenge, finished) async {
            if (!active()) return null;
            return showDialog<List<String>>(
              context: context,
              barrierDismissible: false,
              builder: (_) => AuthChallengeDialog(
                challenge: challenge,
                endpoint: hops.length == 1
                    ? '${hop.username}@${hop.host}'
                    : '第 ${index + 1}/${hops.length} 跳 · ${hop.username}@${hop.host}',
                finished: finished,
              ),
            );
          },
        );
        if (!mounted || !active()) return;
        if (!isTarget) {
          parent = currentId;
          pending = null;
          continue;
        }
        connectedUsername = username;
        finalId = currentId;
      }
      if (!mounted || !active() || finalId == null) return;
      final connectedId = finalId;
      final terminal = TerminalSession(
        connectionId: connectedId,
        host: hops.last.host,
        username: connectedUsername,
        hostId: hops.last.hostId,
        port: hops.last.port,
        onEnded: () {
          taskMonitor.sessionClosed(connectedId);
          _terminalEnded(connectedId);
        },
        onActivity: () => taskMonitor.activity(connectedId),
        onCommandFinished: (exitCode) =>
            taskMonitor.commandFinished(connectedId, exitCode: exitCode),
        onZmodemOffer: (offer) => unawaited(_handleZmodemOffer(offer)),
        onZmodemRequest: _requestZmodemFiles,
        onCommand: (command) {
          unawaited(
            commandHistory.record(
              command: command,
              host: hops.last.host,
              username: connectedUsername,
            ),
          );
          taskMonitor.commandSubmitted(
            connectedId,
            command,
            title: '$connectedUsername@${hops.last.host}',
          );
        },
      );
      final backgroundMcp = mcpConnect?.background ?? false;
      final session = _Session(
        connectedId,
        hops.last.host,
        connectedUsername,
        hops.last.hostId,
        terminal,
        profile: sessionProfile,
        mcpClient: mcpConnect?.client,
        mcpTitle: mcpConnect?.title,
        background: backgroundMcp,
      );
      _bindInputRouting(session);
      final replacedTab = replace == null ? null : _tabForSession(replace.id);
      setState(() {
        if (replace != null && replacedTab != null) {
          sessions.remove(replace);
          sessions.add(session);
          replacedTab.root = replaceSession(
            replacedTab.root,
            replace.id,
            session.id,
          );
          if (replacedTab.activeSessionId == replace.id) {
            replacedTab.activeSessionId = session.id;
          }
          selected = tabs.indexOf(replacedTab);
        } else if (backgroundMcp) {
          sessions.add(session);
        } else {
          sessions.add(session);
          tabs.add(
            WorkspaceTab(
              id: HostProfile.newId(),
              root: SessionPane(session.id),
              activeSessionId: session.id,
            ),
          );
          selected = tabs.length - 1;
        }
      });
      if (replace != null && replacedTab != null) {
        await replace.terminal.close();
        discardFilePaneState(replace.id);
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => replace.terminal.dispose(),
        );
      }
      if (sessionProfile != null) _applyStartup(session, sessionProfile);
      if (sessionProfile != null && sessionProfile.id.isNotEmpty) {
        unawaited(_recordRecentHost(sessionProfile.id));
      }
      if (!backgroundMcp) _scheduleLayoutSave();
      if (mcpConnect != null && !mcpConnect.completer.isCompleted) {
        mcpConnect.completer.complete(session);
      }
      handedOff = true;
      activeOperationId = null;
      connectionRootId = null;
      pending = null;
    } catch (e) {
      if (mcpConnect != null && !mcpConnect.completer.isCompleted) {
        mcpConnect.completer.completeError(e);
      }
      if (active()) message('连接失败：${userFacingError(e)}');
    } finally {
      if (mcpConnect != null && !mcpConnect.completer.isCompleted) {
        mcpConnect.completer.completeError(StateError('连接已取消或未完成'));
      }
      externalSsh?.secret = '';
      cleanup?.clearSecrets();
      // A superseded attempt must not clear the identifiers of the attempt
      // that replaced it.
      if (currentAttempt == attempt) {
        pending = null;
        activeOperationId = null;
      }
      if (!handedOff) {
        final cleanupId = rootId ?? currentId;
        if (cleanupId != null) {
          await native
              .disconnect(connectionId: cleanupId)
              .catchError((Object _) {});
        }
        if (currentAttempt == attempt) connectionRootId = null;
      }
      if (active()) {
        setState(() {
          connecting = false;
          preparing = false;
          status = '';
        });
      }
    }
  }

  _Session? _sessionById(String id) =>
      sessions.where((session) => session.id == id).firstOrNull;

  WorkspaceTab? _tabForSession(String sessionId) =>
      tabs.where((tab) => containsSession(tab.root, sessionId)).firstOrNull;

  List<_Session> get _mcpBackgroundSessions => [
    for (final session in sessions)
      if (session.background && session.mcpClient != null) session,
  ];

  _Session? get _activeSession {
    final index = _activeTabIndex;
    if (index < 0) return null;
    final tab = tabs[index];
    return _sessionById(tab.activeSessionId) ??
        _sessionById(firstSession(tab.root) ?? '');
  }

  _Session? get _singleActiveSession {
    final session = _activeSession;
    if (session != null) return session;
    final foreground = sessions.where((item) => !item.background).firstOrNull;
    if (foreground != null) return foreground;
    return sessions.length == 1 ? sessions.first : null;
  }

  _Session _requireMcpSession(String? id) {
    final session = id == null || id.trim().isEmpty
        ? _singleActiveSession
        : _sessionById(id.trim());
    if (session == null) {
      throw StateError(
        id == null || id.trim().isEmpty ? '当前没有活动终端会话' : '终端会话不存在：$id',
      );
    }
    return session;
  }

  _Session _requireConnectedMcpSession(String? id) {
    final session = _requireMcpSession(id);
    if (!session.connected) throw StateError('终端会话已断开：${session.id}');
    return session;
  }

  Map<String, Object?> _mcpSessionInfo(_Session session) {
    final tab = _tabForSession(session.id);
    final activeTab = _activeTabIndex >= 0 ? tabs[selected] : null;
    final active =
        tab != null &&
        identical(tab, activeTab) &&
        tab.activeSessionId == session.id;
    final profileName = session.profile?.name.trim() ?? '';
    final title = session.mcpTitle?.trim().isNotEmpty == true
        ? session.mcpTitle!.trim()
        : profileName.isNotEmpty
        ? profileName
        : session.host;
    return {
      'id': session.id,
      'title': title,
      'host': session.host,
      'username': session.username,
      'hostId': session.hostId,
      'connected': session.connected,
      'background': session.background,
      'foreground': tab != null,
      'active': active,
      'origin': session.mcpClient != null ? 'mcp' : 'user',
      'mcpClient': session.mcpClient,
      'tabId': tab?.id,
      'windowId': 'main',
    };
  }

  Map<String, Object?> _mcpHostInfo(HostProfile host) => {
    'id': host.id,
    'name': host.name,
    'host': host.host,
    'port': host.port,
    'username': host.username,
    'group': host.group,
    'tags': host.tags,
    'favorite': host.favorite,
    'identityConfigured': host.identityId.trim().isNotEmpty,
    'jumpHostIds': host.jumpHostIds,
    'startupCommand': host.startupCommand,
  };

  String _mcpBackgroundPreview(_Session session) {
    final commands = backgroundTerminal
        .entriesFor(session.id)
        .where(
          (entry) => entry.source == 'AI' || entry.source.startsWith('MCP'),
        )
        .toList(growable: false);
    final recentCommands = commands.reversed
        .take(2)
        .toList()
        .reversed
        .map((entry) {
          final status = entry.running
              ? ' · 执行中'
              : entry.error != null
              ? ' · 失败'
              : '';
          return '[${entry.source}] \$ ${entry.command}$status';
        })
        .toList(growable: false);
    final terminalTail = redactAiSensitive(
      session.terminal.readBufferText(tail: 2),
    ).trim().split(RegExp(r'\r?\n')).where((line) => line.trim().isNotEmpty);
    final lines = <String>[
      ...recentCommands,
      if (terminalTail.isNotEmpty) terminalTail.last,
    ];
    return redactAiSensitive(lines.join('\n')).trim();
  }

  List<McpBackgroundTerminalView> _mcpBackgroundViews() {
    return [
      for (final session in _mcpBackgroundSessions)
        () {
          final info = _mcpSessionInfo(session);
          return McpBackgroundTerminalView(
            id: session.id,
            title: info['title'] as String,
            client: session.mcpClient ?? 'MCP',
            host: session.host,
            username: session.username,
            preview: _mcpBackgroundPreview(session),
            connected: session.connected,
            foreground: info['foreground'] as bool,
            active: info['active'] as bool,
          );
        }(),
    ];
  }

  Future<void> _promoteMcpSession(_Session session) async {
    if (!mounted) return;
    final existing = _tabForSession(session.id);
    if (existing != null) {
      setState(() {
        session.background = false;
        focusMode = false;
        existing.activeSessionId = session.id;
        selected = tabs.indexOf(existing);
      });
    } else {
      final customTitle = session.mcpTitle?.trim() ?? '';
      final tab = WorkspaceTab(
        id: HostProfile.newId(),
        root: SessionPane(session.id),
        activeSessionId: session.id,
        customName: customTitle.isEmpty ? null : customTitle,
      );
      setState(() {
        session.background = false;
        focusMode = false;
        tabs.add(tab);
        selected = tabs.length - 1;
      });
    }
    _scheduleLayoutSave();
  }

  Future<void> _openMcpBackgroundDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => McpBackgroundDialog(
        entries: _mcpBackgroundViews,
        onOpen: (id) async {
          final session = _sessionById(id);
          if (session == null) {
            message('MCP 后台终端已不存在');
            return;
          }
          await _promoteMcpSession(session);
          if (mounted) message('已打开 MCP 后台终端，可直接接管输入；MCP 会话保持有效');
        },
        onClose: (id) async {
          await mcpCloseTerminal(id, client: 'W Term 界面');
        },
        onShowInfo: () {
          Navigator.of(dialogContext).pop();
          unawaited(_showMcpInfoDialog());
        },
      ),
    );
  }

  Future<void> _showMcpInfoDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('mcp-info-dialog'),
        title: const Row(
          children: [
            Icon(Icons.hub_outlined, size: 20),
            SizedBox(width: 8),
            Text('MCP 服务'),
          ],
        ),
        content: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 48).clamp(300.0, 560.0),
          child: ListenableBuilder(
            listenable: mcpServer,
            builder: (context, _) {
              final colors = Theme.of(context).colorScheme;
              const mono = TextStyle(
                fontFamily: 'monospace',
                fontFamilyFallback: monoFontFallback,
                fontSize: 11,
              );
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: mcpServer.running
                                ? colors.primary
                                : colors.error,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          mcpServer.running ? '本地 MCP 服务运行中' : '本地 MCP 服务未运行',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (mcpServer.error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          mcpServer.error!,
                          style: TextStyle(fontSize: 11, color: colors.error),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const ValueKey('mcp-require-confirmation-switch'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        '危险操作需要确认',
                        style: TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(
                        mcpServer.requireConfirmation
                            ? '开启：危险工具返回 confirmation_token，由调用方 AI 向用户确认后重试'
                            : '关闭（无需审批模式）：危险工具直接执行，不返回 confirmation_token',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: mcpServer.requireConfirmation
                              ? colors.onSurfaceVariant
                              : colors.error,
                        ),
                      ),
                      value: mcpServer.requireConfirmation,
                      onChanged: (value) =>
                          unawaited(mcpServer.setRequireConfirmation(value)),
                    ),
                    if (mcpServer.running) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Streamable HTTP',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(mcpServer.streamableEndpoint, style: mono),
                      const SizedBox(height: 10),
                      const Text(
                        'SSE（兼容旧客户端）',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(mcpServer.sseEndpoint, style: mono),
                      const SizedBox(height: 10),
                      const Text(
                        '访问令牌',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(mcpServer.token, style: mono),
                      const SizedBox(height: 10),
                      Text(
                        '请求头：Authorization: Bearer <访问令牌>。'
                        '仅监听本机回环地址；保险库锁定或应用退出后服务自动停止。',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '当前 MCP 后台终端：${_mcpBackgroundSessions.length} 个；'
                        '支持当前窗口终端、后台 AI 终端与前台接管。',
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'MCP 服务仅在桌面端解锁保险库后启动。',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          if (mcpServer.running)
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(
                    text:
                        'URL: ${mcpServer.streamableEndpoint}\n'
                        'SSE: ${mcpServer.sseEndpoint}\n'
                        'Authorization: Bearer ${mcpServer.token}',
                  ),
                );
                if (mounted) message('已复制 MCP 连接信息');
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('复制连接信息'),
            ),
          if (Platform.isMacOS || Platform.isWindows || Platform.isLinux)
            TextButton.icon(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                unawaited(_openMcpBackgroundDialog());
              },
              icon: const Icon(Icons.smart_toy_outlined, size: 16),
              label: const Text('后台终端'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Future<Map<String, Object?>> mcpAppInfo() async => {
    'version': appVersion,
    'build': appBuild,
    'platform': Platform.operatingSystem,
    'windowId': 'main',
    'windowTitle': 'W Term',
    'vaultUnlocked': true,
    'backgroundMcpTerminals': _mcpBackgroundSessions.length,
  };

  @override
  Future<List<Map<String, Object?>>> mcpListWindows() async {
    final active = _activeSession;
    final activeTab = _activeTabIndex >= 0 ? tabs[selected] : null;
    return [
      {
        'id': 'main',
        'title': 'W Term',
        'active': true,
        'tabCount': tabs.length,
        'activeTabId': activeTab?.id,
        'activeTabTitle': activeTab == null ? null : _tabTitle(activeTab),
        'activeSessionId': active?.id,
        'backgroundMcpTerminals': _mcpBackgroundSessions.length,
        'windowType': 'main',
      },
    ];
  }

  @override
  Future<List<Map<String, Object?>>> mcpListHosts() async {
    final hosts = await hostStore.read();
    return [for (final host in hosts) _mcpHostInfo(host)];
  }

  @override
  Future<Map<String, Object?>?> mcpGetHost(String hostId) async {
    final hosts = await hostStore.read();
    final host = hosts.where((item) => item.id == hostId).firstOrNull;
    return host == null ? null : _mcpHostInfo(host);
  }

  @override
  Future<List<Map<String, Object?>>> mcpListSessions() async => [
    for (final session in sessions) _mcpSessionInfo(session),
  ];

  @override
  Future<Map<String, Object?>> mcpActiveContext() async {
    final active = _activeSession;
    final activeTab = _activeTabIndex >= 0 ? tabs[selected] : null;
    final panes = activeTab == null
        ? const <Map<String, Object?>>[]
        : [
            for (final id in sessionIdsOrdered(activeTab.root))
              if (_sessionById(id) case final session?)
                _mcpSessionInfo(session),
          ];
    return {
      'windowId': 'main',
      'windowTitle': 'W Term',
      'activeTabId': activeTab?.id,
      'activeTabTitle': activeTab == null ? null : _tabTitle(activeTab),
      'activeSession': active == null ? null : _mcpSessionInfo(active),
      'panes': panes,
      'backgroundMcpTerminals': _mcpBackgroundSessions.length,
    };
  }

  @override
  Future<Map<String, Object?>> mcpOpenTerminal({
    required String hostId,
    required bool background,
    String? title,
    required String client,
  }) async {
    final hosts = await hostStore.read();
    final host = hosts.where((item) => item.id == hostId).firstOrNull;
    if (host == null) throw StateError('主机不存在或已删除：$hostId');
    if (host.identityId.trim().isEmpty) {
      throw StateError('该主机未保存身份，请先在 W Term 中编辑主机并保存密码或私钥');
    }
    if (connecting) throw StateError('已有连接正在进行，请稍后重试');
    final completer = Completer<_Session>();
    _pendingMcpConnect = _McpConnectRequest(
      background: background,
      client: client.trim().isEmpty ? 'MCP' : client.trim(),
      title: title?.trim().isEmpty == true ? null : title?.trim(),
      completer: completer,
    );
    unawaited(connect(host));
    // Bind the wait to this exact connection attempt so a late confirm or
    // handoff cannot create a session after the caller already timed out.
    final requestAttempt = attempt;
    final _Session session;
    try {
      session = await completer.future.timeout(const Duration(minutes: 3));
    } on TimeoutException {
      if (requestAttempt == attempt) {
        cancelConnect();
        if (mounted) message('MCP 连接等待超时，已取消本次连接。');
      }
      throw StateError('连接超时或等待确认超时');
    }
    return _mcpSessionInfo(session);
  }

  @override
  Future<Map<String, Object?>> mcpReadTerminal({
    String? sessionId,
    required int tail,
    required bool visibleOnly,
    required bool redact,
  }) async {
    final session = _requireMcpSession(sessionId);
    var text = session.terminal.readBufferText(
      tail: tail,
      visibleOnly: visibleOnly,
    );
    if (redact) text = redactAiSensitive(text);
    return {
      ..._mcpSessionInfo(session),
      'text': text,
      'redacted': redact,
      'scope': visibleOnly ? 'visible' : 'scrollback',
      'tail': tail,
    };
  }

  @override
  Future<Map<String, Object?>> mcpSendTerminal({
    required String sessionId,
    required String text,
    required bool enter,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    if (text.isEmpty) throw StateError('输入不能为空');
    if (utf8.encode(text).length > 16 * 1024) {
      throw StateError('输入超过 16 KiB 上限');
    }
    if (enter) {
      session.terminal.sendCommandToCurrentSession(text, record: true);
    } else {
      session.terminal.sendToCurrentSession(text, record: false);
    }
    return {
      ..._mcpSessionInfo(session),
      'sent': true,
      'bytes': utf8.encode(text).length,
    };
  }

  @override
  Future<Map<String, Object?>> mcpRunCommand({
    String? sessionId,
    required String command,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final trimmed = command.trim();
    if (trimmed.isEmpty) throw StateError('命令不能为空');
    if (utf8.encode(trimmed).length > 16 * 1024) {
      throw StateError('命令超过 16 KiB 上限');
    }
    final output = await backgroundTerminal.run(
      session.terminal.connectionId,
      trimmed,
      source: 'MCP',
    );
    return {..._mcpSessionInfo(session), 'output': output};
  }

  @override
  Future<List<Map<String, Object?>>> mcpListBackgroundTerminals({
    required int tail,
  }) async => [
    for (final session in _mcpBackgroundSessions)
      {
        ..._mcpSessionInfo(session),
        'preview': redactAiSensitive(
          session.terminal.readBufferText(tail: tail),
        ),
      },
  ];

  @override
  Future<Map<String, Object?>> mcpFocusTerminal(String sessionId) async {
    final session = _requireMcpSession(sessionId);
    await _promoteMcpSession(session);
    return {..._mcpSessionInfo(session), 'foreground': true, 'focused': true};
  }

  @override
  Future<Map<String, Object?>> mcpCloseTerminal(
    String sessionId, {
    required String client,
  }) async {
    final session = _sessionById(sessionId);
    if (session == null) throw StateError('终端会话不存在：$sessionId');
    final tab = _tabForSession(session.id);
    if (tab != null) {
      final activeId = _activeTabIndex >= 0 ? tabs[selected].id : null;
      setState(() {
        sessions.remove(session);
        final remaining = removeSession(tab.root, session.id);
        if (remaining == null) {
          tabs.remove(tab);
        } else {
          tab.root = remaining;
          if (tab.activeSessionId == session.id) {
            tab.activeSessionId = firstSession(remaining)!;
          }
        }
        final index = activeId == null
            ? -1
            : tabs.indexWhere((item) => item.id == activeId);
        selected = tabs.isEmpty
            ? -1
            : index >= 0
            ? index
            : tabs.length - 1;
      });
      _scheduleLayoutSave();
    } else {
      setState(() => sessions.remove(session));
    }
    if (_broadcastSessions.remove(session.id)) _pruneBroadcastState();
    discardFilePaneState(session.id);
    await session.terminal.close();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => session.terminal.dispose(),
    );
    return {'sessionId': session.id, 'closed': true};
  }

  @override
  Future<Map<String, Object?>> mcpListFiles({
    required String sessionId,
    required String path,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final target = path.trim().isEmpty ? '.' : path.trim();
    if (target.contains('\x00')) throw StateError('路径包含控制字符');
    final listing = await native.listDirectory(
      connectionId: session.terminal.connectionId,
      path: target,
    );
    return {
      'sessionId': session.id,
      'path': listing.path,
      'entries': [
        for (final entry in listing.entries.take(500))
          {
            'name': entry.name,
            'path': entry.path,
            'isDirectory': entry.isDirectory,
            'isSymlink': entry.isSymlink,
            'size': entry.size,
            'modifiedAt': entry.modifiedAt,
          },
      ],
    };
  }

  @override
  Future<Map<String, Object?>> mcpReadFile({
    required String sessionId,
    required String path,
    required int maxBytes,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final target = path.trim();
    if (target.isEmpty || target.contains('\x00')) {
      throw StateError('文件路径无效');
    }
    // The native read enforces the limit before and during the transfer, so an
    // oversized file never lands in a temporary file or the UI heap.
    final bytes = await native.readRemoteFileLimited(
      connectionId: session.terminal.connectionId,
      path: target,
      maxBytes: maxBytes,
    );
    return {
      'sessionId': session.id,
      'path': target,
      'bytes': bytes.length,
      'text': utf8.decode(bytes, allowMalformed: true),
    };
  }

  @override
  Future<List<Map<String, Object?>>> mcpListSnippets() async {
    if (hostStore is! SnippetStore) return const [];
    final snippets = await (hostStore as SnippetStore).readSnippets();
    return [
      for (final snippet in snippets)
        {
          'id': snippet.id,
          'name': snippet.name,
          'command': snippet.command,
          'tags': snippet.tags,
        },
    ];
  }

  @override
  Future<List<Map<String, Object?>>> mcpListProcesses({
    String? sessionId,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final raw = await backgroundTerminal.run(
      session.terminal.connectionId,
      "sh -c 'ps -eo pid,comm,%cpu,%mem --sort=-%cpu 2>/dev/null | head -11'",
      source: 'MCP',
    );
    return [
      for (final process in parseProcessUsage(raw))
        {
          'pid': process.pid,
          'command': process.command,
          'cpuPercent': process.cpu,
          'memoryPercent': process.mem,
        },
    ];
  }

  @override
  Future<List<Map<String, Object?>>> mcpListDockerContainers({
    String? sessionId,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    const listCommand =
        "sh -c 'docker ps --format \"{{.Names}}\t{{.Image}}\t{{.Status}}\" 2>/dev/null | head -20'";
    const statsCommand =
        "sh -c 'docker stats --no-stream --format \"{{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\" 2>/dev/null | head -20'";
    final raw = await backgroundTerminal.run(
      session.terminal.connectionId,
      listCommand,
      source: 'MCP',
    );
    if (raw.trim().isEmpty) return const [];
    final stats = await backgroundTerminal.run(
      session.terminal.connectionId,
      statsCommand,
      source: 'MCP',
    );
    return [
      for (final container in parseDockerContainers(raw, statsOutput: stats))
        {
          'name': container.name,
          'image': container.image,
          'status': container.status,
          'cpu': container.cpu,
          'memoryUsage': container.memoryUsage,
          'memoryPercent': container.memoryPercent,
        },
    ];
  }

  @override
  Future<Map<String, Object?>> mcpGetMetrics({String? sessionId}) async {
    final session = _requireConnectedMcpSession(sessionId);
    const command =
        "sh -c 'head -1 /proc/stat; grep -E \"^(MemTotal|MemAvailable|MemFree|Buffers|Cached):\" /proc/meminfo; cat /proc/loadavg 2>/dev/null || sysctl -n vm.loadavg 2>/dev/null; df -P / 2>/dev/null | tail -1; cat /proc/net/dev 2>/dev/null'";
    final raw = await backgroundTerminal.run(
      session.terminal.connectionId,
      command,
      source: 'MCP',
    );
    final snapshot = ProcSnapshot.parse(raw);
    final host = HostMetrics.parse(raw);
    final counters = NetworkCounters.parse(raw);
    return {
      'sessionId': session.id,
      'host': session.host,
      'memoryUsedPercent': snapshot?.memoryUsedPercent,
      'memoryTotalKb': snapshot?.memTotalKb,
      'memoryAvailableKb': snapshot?.memAvailableKb,
      'load1': host?.load1,
      'diskUsedPercent': host?.diskUsedPercent,
      'interfaces': [
        for (final entry in counters.interfaces.entries)
          {
            'name': entry.key,
            'rxBytes': entry.value.$1,
            'txBytes': entry.value.$2,
          },
      ],
    };
  }

  @override
  Future<Map<String, Object?>> mcpSyncStatus() async {
    final profile = _syncProfile;
    return {
      'configured': profile?.configured ?? false,
      'tokenSaved': profile?.tokenSaved ?? false,
      'initialized': profile?.initialized ?? false,
      'recoveryConfirmed': profile?.recoveryConfirmed ?? false,
      'pending': profile?.pending ?? false,
      'conflicts': _syncConflicts,
      'owner': profile?.owner ?? '',
      'repository': profile?.repository ?? '',
      'branch': profile?.branch ?? 'main',
      'revision': profile?.revision ?? '',
      'running': _syncRunState.value.running,
    };
  }

  @override
  Future<Map<String, Object?>> mcpWriteFile({
    required String sessionId,
    required String path,
    required String text,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final target = path.trim();
    if (target.isEmpty || target.contains('\x00')) {
      throw StateError('文件路径无效');
    }
    final bytes = utf8.encode(text);
    if (bytes.length > 256 * 1024) {
      throw StateError('文本文件最多支持 256 KiB');
    }
    native.RemoteTextSnapshot? snapshot;
    try {
      snapshot = await native.readRemoteText(
        connectionId: session.terminal.connectionId,
        path: target,
      );
    } catch (_) {
      snapshot = null;
    }
    if (snapshot != null) {
      await native.saveRemoteText(
        connectionId: session.terminal.connectionId,
        path: target,
        expected: snapshot,
        text: text,
      );
      return {
        'sessionId': session.id,
        'path': target,
        'bytes': bytes.length,
        'created': false,
      };
    }
    final directory = await Directory.systemTemp.createTemp('wterm-mcp-write-');
    try {
      final local = '${directory.path}/payload';
      await File(local).writeAsBytes(bytes, flush: true);
      final result = await native.uploadFileWithPolicy(
        connectionId: session.terminal.connectionId,
        localPath: local,
        remotePath: target,
        policy: 'reject',
      );
      return {
        'sessionId': session.id,
        'path': result.remotePath,
        'bytes': result.bytes,
        'created': true,
      };
    } finally {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException {
        // Temporary directory may already be gone.
      }
    }
  }

  @override
  Future<Map<String, Object?>> mcpMakeDirectory({
    required String sessionId,
    required String path,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final target = path.trim();
    if (target.isEmpty || target.contains('\x00')) {
      throw StateError('目录路径无效');
    }
    await native.createDirectory(
      connectionId: session.terminal.connectionId,
      path: target,
    );
    return {'sessionId': session.id, 'path': target, 'created': true};
  }

  @override
  Future<Map<String, Object?>> mcpRenamePath({
    required String sessionId,
    required String path,
    required String name,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final target = path.trim();
    final nextName = name.trim();
    if (target.isEmpty || target.contains('\x00') || nextName.isEmpty) {
      throw StateError('路径或新名称无效');
    }
    await native.renameRemoteEntry(
      connectionId: session.terminal.connectionId,
      path: target,
      name: nextName,
    );
    return {'sessionId': session.id, 'path': target, 'name': nextName};
  }

  @override
  Future<Map<String, Object?>> mcpDeletePath({
    required String sessionId,
    required String path,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final target = path.trim();
    if (target.isEmpty || target.contains('\x00')) {
      throw StateError('路径无效');
    }
    await native.deleteRemoteEntry(
      connectionId: session.terminal.connectionId,
      path: target,
    );
    return {'sessionId': session.id, 'path': target, 'deleted': true};
  }

  @override
  Future<Map<String, Object?>> mcpSaveSnippet({
    required String id,
    required String name,
    required String command,
    required List<String> tags,
    required String client,
  }) async {
    if (hostStore is! SnippetStore) throw StateError('当前存储不支持命令片段');
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || trimmedName.length > 128) {
      throw StateError('片段名称无效');
    }
    final invalid = validateSnippetCommand(command);
    if (invalid != null) throw StateError(invalid);
    final normalizedTags = [
      for (final tag in tags)
        if (tag.trim().isNotEmpty) tag.trim(),
    ];
    if (normalizedTags.length > 20 ||
        normalizedTags.any((tag) => tag.length > 48)) {
      throw StateError('片段标签无效');
    }
    await (hostStore as SnippetStore).saveSnippet(
      id.trim(),
      trimmedName,
      command,
      tags: normalizedTags,
    );
    return {
      'saved': true,
      'id': id.trim(),
      'name': trimmedName,
      'command': command,
      'tags': normalizedTags,
    };
  }

  @override
  Future<Map<String, Object?>> mcpDeleteSnippet(
    String id, {
    required String client,
  }) async {
    if (hostStore is! SnippetStore) throw StateError('当前存储不支持命令片段');
    final target = id.trim();
    if (target.isEmpty) throw StateError('缺少片段 ID');
    final snippets = await (hostStore as SnippetStore).readSnippets();
    final snippet = snippets.where((item) => item.id == target).firstOrNull;
    if (snippet == null) throw StateError('命令片段不存在');
    await (hostStore as SnippetStore).deleteSnippet(target);
    return {'id': target, 'deleted': true};
  }

  @override
  Future<Map<String, Object?>> mcpKillProcess({
    String? sessionId,
    required int pid,
    required String signal,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    if (pid < 1 || pid > 999999999) throw StateError('PID 无效');
    final normalized = signal.trim().toUpperCase();
    const allowedSignals = {
      'TERM',
      'KILL',
      'INT',
      'HUP',
      'QUIT',
      'USR1',
      'USR2',
      'STOP',
      'CONT',
    };
    if (!allowedSignals.contains(normalized)) {
      throw StateError('不支持的信号：$signal');
    }
    final output = await backgroundTerminal.run(
      session.terminal.connectionId,
      'kill -$normalized $pid',
      source: 'MCP',
    );
    return {
      'sessionId': session.id,
      'pid': pid,
      'signal': normalized,
      'output': output,
    };
  }

  @override
  Future<Map<String, Object?>> mcpDockerAction({
    String? sessionId,
    required String container,
    required String action,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    final name = container.trim();
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$').hasMatch(name)) {
      throw StateError('容器名称无效');
    }
    final normalizedAction = action.trim().toLowerCase();
    const actions = {'start', 'stop', 'restart', 'pause', 'unpause'};
    if (!actions.contains(normalizedAction)) {
      throw StateError('不支持的容器操作：$action');
    }
    final output = await backgroundTerminal.run(
      session.terminal.connectionId,
      "sh -c 'docker $normalizedAction -- $name'",
      source: 'MCP',
    );
    return {
      'sessionId': session.id,
      'container': name,
      'action': normalizedAction,
      'output': output,
    };
  }

  static final _tmuxName = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
  static final _tmuxTarget = RegExp(r'^[A-Za-z0-9_.:@-]{1,128}$');

  Future<({_Session session, String output})> _mcpRunRemote(
    String? sessionId,
    String command,
  ) async {
    final session = _requireConnectedMcpSession(sessionId);
    final output = await backgroundTerminal.run(
      session.terminal.connectionId,
      command,
      source: 'MCP',
    );
    return (session: session, output: output);
  }

  @override
  Future<List<Map<String, Object?>>> mcpListTmuxSessions({
    String? sessionId,
  }) async {
    final result = await _mcpRunRemote(
      sessionId,
      'tmux list-sessions -F "#{session_name}\t#{session_windows}\t#{session_attached}" 2>&1',
    );
    final sessions = <Map<String, Object?>>[];
    for (final line in const LineSplitter().convert(result.output)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split('\t');
      if (parts.length < 3) continue;
      final name = parts[0].trim();
      if (name.isEmpty) continue;
      sessions.add({
        'name': name,
        'windows': int.tryParse(parts[1].trim()) ?? 0,
        'attached': parts[2].trim() == '1',
      });
    }
    return sessions;
  }

  @override
  Future<Map<String, Object?>> mcpCaptureTmuxPane({
    String? sessionId,
    required String target,
    required int tail,
  }) async {
    final normalized = target.trim();
    if (!_tmuxTarget.hasMatch(normalized)) throw StateError('tmux 目标无效');
    final result = await _mcpRunRemote(
      sessionId,
      "tmux capture-pane -p -t '$normalized' -S -${tail.clamp(1, 2000)} 2>&1",
    );
    return {
      'sessionId': result.session.id,
      'target': normalized,
      'text': result.output,
    };
  }

  @override
  Future<Map<String, Object?>> mcpCreateTmuxSession({
    String? sessionId,
    required String name,
    required String client,
  }) async {
    final normalized = name.trim();
    if (!_tmuxName.hasMatch(normalized)) throw StateError('tmux 会话名称无效');
    final result = await _mcpRunRemote(
      sessionId,
      "tmux new-session -d -s '$normalized'",
    );
    return {
      'sessionId': result.session.id,
      'name': normalized,
      'output': result.output,
    };
  }

  @override
  Future<Map<String, Object?>> mcpRenameTmuxSession({
    String? sessionId,
    required String oldName,
    required String newName,
    required String client,
  }) async {
    final oldNormalized = oldName.trim();
    final newNormalized = newName.trim();
    if (!_tmuxName.hasMatch(oldNormalized) ||
        !_tmuxName.hasMatch(newNormalized)) {
      throw StateError('tmux 会话名称无效');
    }
    final result = await _mcpRunRemote(
      sessionId,
      "tmux rename-session -t '$oldNormalized' '$newNormalized'",
    );
    return {
      'sessionId': result.session.id,
      'oldName': oldNormalized,
      'newName': newNormalized,
      'output': result.output,
    };
  }

  @override
  Future<Map<String, Object?>> mcpKillTmuxSession({
    String? sessionId,
    required String name,
    required String client,
  }) async {
    final normalized = name.trim();
    if (!_tmuxName.hasMatch(normalized)) throw StateError('tmux 会话名称无效');
    final result = await _mcpRunRemote(
      sessionId,
      "tmux kill-session -t '$normalized'",
    );
    return {
      'sessionId': result.session.id,
      'name': normalized,
      'killed': true,
      'output': result.output,
    };
  }

  @override
  Future<Map<String, Object?>> mcpListForwardings({
    String? sessionId,
    String? hostId,
  }) async {
    final session = sessionId == null || sessionId.trim().isEmpty
        ? null
        : _requireMcpSession(sessionId);
    final targetHostId = hostId?.trim().isNotEmpty == true
        ? hostId!.trim()
        : (session?.hostId ?? '');
    final rules = <Map<String, Object?>>[];
    if (targetHostId.isNotEmpty && hostStore is ForwardRuleStore) {
      final saved = await (hostStore as ForwardRuleStore).forwardRules(
        targetHostId,
      );
      for (final rule in saved) {
        rules.add({
          'id': rule.id,
          'hostId': rule.hostId,
          'name': rule.name,
          'kind': rule.kind,
          'listenHost': rule.listenHost,
          'listenPort': rule.listenPort,
          'targetHost': rule.targetHost,
          'targetPort': rule.targetPort,
        });
      }
    }
    final active = <Map<String, Object?>>[];
    if (session != null && session.connected) {
      final entries = await forward_native.listForwards(
        connectionId: session.terminal.connectionId,
      );
      for (final entry in entries) {
        active.add({
          'id': entry.id,
          'kind': entry.kind,
          'listenHost': entry.listenHost,
          'listenPort': entry.listenPort,
          'targetHost': entry.targetHost,
          'targetPort': entry.targetPort,
          'listenRemote': entry.listenRemote,
          'lastError': entry.lastError,
        });
      }
    }
    return {
      'hostId': targetHostId,
      'sessionId': session?.id,
      'rules': rules,
      'active': active,
    };
  }

  @override
  Future<Map<String, Object?>> mcpStartForward({
    String? sessionId,
    required String ruleId,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    if (hostStore is! ForwardRuleStore) throw StateError('当前存储不支持端口转发规则');
    final rules = await (hostStore as ForwardRuleStore).forwardRules(
      session.hostId,
    );
    final rule = rules.where((item) => item.id == ruleId).firstOrNull;
    if (rule == null) throw StateError('端口转发规则不存在：$ruleId');
    final entry = await forward_native.startForward(
      connectionId: session.terminal.connectionId,
      kind: rule.kind,
      listenHost: rule.listenHost,
      listenPort: rule.listenPort,
      targetHost: rule.targetHost,
      targetPort: rule.targetPort,
    );
    return {
      'sessionId': session.id,
      'id': entry.id,
      'kind': entry.kind,
      'listenHost': entry.listenHost,
      'listenPort': entry.listenPort,
      'targetHost': entry.targetHost,
      'targetPort': entry.targetPort,
      'listenRemote': entry.listenRemote,
    };
  }

  @override
  Future<Map<String, Object?>> mcpStopForward({
    String? sessionId,
    required String forwardId,
    required String client,
  }) async {
    final session = _requireConnectedMcpSession(sessionId);
    await forward_native.stopForward(
      connectionId: session.terminal.connectionId,
      forwardId: forwardId,
    );
    return {'sessionId': session.id, 'forwardId': forwardId, 'stopped': true};
  }

  @override
  Future<List<Map<String, Object?>>> mcpListTabs() async => [
    for (var index = 0; index < tabs.length; index++)
      {
        'id': tabs[index].id,
        'title': _tabTitle(tabs[index]),
        'selected': index == selected,
        'activeSessionId': tabs[index].activeSessionId,
        'sessionIds': sessionIdsOrdered(tabs[index].root),
      },
  ];

  @override
  Future<List<Map<String, Object?>>> mcpListIdentities() async {
    if (hostStore is! IdentityStore) return const [];
    final identities = await (hostStore as IdentityStore).identities();
    return [
      for (final identity in identities)
        {
          'id': identity.id,
          'name': identity.name,
          'username': identity.username,
          'kind': identity.kind,
        },
    ];
  }

  @override
  Future<List<String>> mcpListFolders() async {
    if (hostStore is! FolderStore) return const [];
    return (hostStore as FolderStore).readFolders();
  }

  @override
  Future<Map<String, Object?>> mcpSaveHost(
    Map<String, Object?> input, {
    required String client,
  }) async {
    final existingId = (input['id'] is String ? input['id'] as String : '')
        .trim();
    final hosts = await hostStore.read();
    final existing = existingId.isEmpty
        ? null
        : hosts.where((item) => item.id == existingId).firstOrNull;
    if (existingId.isNotEmpty && existing == null) {
      throw StateError('主机不存在：$existingId');
    }
    String textInput(String key, String fallback) {
      final value = input[key];
      return value is String ? value.trim() : fallback;
    }

    final name = textInput('name', existing?.name ?? '');
    final host = textInput('host', existing?.host ?? '');
    final username = textInput('username', existing?.username ?? '');
    final port = input['port'] is int
        ? input['port'] as int
        : int.tryParse('${input['port'] ?? existing?.port ?? 22}') ??
              existing?.port ??
              22;
    final group = textInput('group', existing?.group ?? '');
    final identityId = input.containsKey('identityId')
        ? textInput('identityId', '')
        : (existing?.identityId ?? '');
    final startupCommand = textInput(
      'startupCommand',
      existing?.startupCommand ?? '',
    );
    final wiki = textInput('wiki', existing?.wiki ?? '');
    List<String> stringList(String key, List<String> fallback) {
      final raw = input[key];
      if (raw is! List) return fallback;
      return [
        for (final item in raw)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
    }

    final tags = stringList('tags', existing?.tags ?? const []);
    final jumpHostIds = stringList(
      'jumpHostIds',
      existing?.jumpHostIds ?? const [],
    );
    final favorite = input['favorite'] is bool
        ? input['favorite'] as bool
        : (existing?.favorite ?? false);
    if (identityId.isNotEmpty && hostStore is IdentityStore) {
      final identities = await (hostStore as IdentityStore).identities();
      if (!identities.any((item) => item.id == identityId)) {
        throw StateError('身份不存在：$identityId');
      }
    }
    final profile = HostProfile(
      id: existing?.id ?? HostProfile.newId(),
      name: name,
      host: host,
      port: port,
      username: username,
      group: group,
      tags: tags,
      favorite: favorite,
      identityId: identityId,
      jumpHostIds: jumpHostIds,
      startupCommand: startupCommand,
      environment: existing?.environment ?? const [],
      wiki: wiki,
      icon: existing?.icon ?? '',
    );
    final next = [
      for (final item in hosts)
        if (item.id == profile.id) profile else item,
      if (existing == null) profile,
    ];
    if (hostStore case final HostMutationStore mutation) {
      await mutation.writeHostsChecked(expected: hosts, next: next);
    } else {
      await hostStore.write(next);
    }
    _refreshHostSummaries();
    return _mcpHostInfo(profile);
  }

  @override
  Future<Map<String, Object?>> mcpDeleteHost(
    String hostId, {
    required String client,
  }) async {
    final hosts = await hostStore.read();
    final host = hosts.where((item) => item.id == hostId).firstOrNull;
    if (host == null) throw StateError('主机不存在：$hostId');
    if (hostStore case final HostMutationStore mutation) {
      await mutation.deleteHosts({hostId});
    } else {
      await hostStore.write(hosts.where((item) => item.id != hostId).toList());
    }
    _refreshHostSummaries();
    return {'id': hostId, 'deleted': true};
  }

  @override
  Future<Map<String, Object?>> mcpRunSync({required String client}) async {
    if (hostStore is! SyncStore) throw StateError('GitHub 同步不可用');
    final result = await _runSyncTask();
    return {'message': result, 'status': await mcpSyncStatus()};
  }

  @override
  Future<List<Map<String, Object?>>> mcpListSyncHistory() async {
    if (hostStore is! SyncStore) throw StateError('GitHub 同步不可用');
    final entries = await (hostStore as SyncStore).syncHistory();
    return [
      for (final entry in entries)
        {
          'revision': entry.revision,
          'committedAt': entry.committedAt,
          'message': entry.message,
        },
    ];
  }

  @override
  Future<Map<String, Object?>?> mcpSyncConflicts() async {
    if (hostStore is! SyncStore) throw StateError('GitHub 同步不可用');
    final review = await (hostStore as SyncStore).syncConflicts();
    if (review == null) return null;
    return {
      'id': review.id,
      'items': [
        for (final item in review.items)
          {
            'kind': item.kind,
            'id': item.id,
            'localSummary': item.localSummary,
            'remoteSummary': item.remoteSummary,
            'localDeleted': item.localDeleted,
            'remoteDeleted': item.remoteDeleted,
            'changedFields': item.changedFields,
          },
      ],
    };
  }

  @override
  Future<Map<String, Object?>> mcpResolveSyncConflict({
    required String reviewId,
    required List<Map<String, String>> choices,
    required String client,
  }) async {
    if (hostStore is! SyncStore) throw StateError('GitHub 同步不可用');
    final result = await (hostStore as SyncStore).resolveSync(reviewId, [
      for (final choice in choices)
        SyncChoice(
          choice['kind'] ?? '',
          choice['id'] ?? '',
          choice['side'] ?? '',
        ),
    ]);
    if (mounted) await _refreshHostState();
    unawaited(_refreshSyncStatus());
    return {'message': result};
  }

  @override
  Future<Map<String, Object?>> mcpRestoreSyncRevision({
    required String revision,
    required String client,
  }) async {
    if (hostStore is! SyncStore) throw StateError('GitHub 同步不可用');
    final target = revision.trim();
    if (!RegExp(r'^[0-9a-f]{40}$').hasMatch(target)) {
      throw StateError('同步版本编号无效');
    }
    final result = await (hostStore as SyncStore).restoreSync(target);
    if (mounted) await _refreshHostState();
    unawaited(_refreshSyncStatus());
    return {'message': result, 'revision': target};
  }

  String _tabTitle(WorkspaceTab tab) {
    final names = <String>[];
    for (final id in sessionIdsOrdered(tab.root)) {
      final session = _sessionById(id);
      final profileName = session?.profile?.name.trim() ?? '';
      names.add(profileName.isNotEmpty ? profileName : (session?.host ?? ''));
    }
    return tabDisplayTitle(
      customName: tab.customName,
      hostNames: names,
      fallback: '会话',
    );
  }

  Future<void> _handleZmodemOffer(ZModemOffer offer) async {
    if (!mounted) {
      offer.skip();
      return;
    }
    final info = offer.info;
    final rawName = info.pathname.split(RegExp(r'[/\\]')).last.trim();
    final name = safeLocalFileName(
      rawName,
      maxLength: 120,
      fallback: 'zmodem-file',
    );
    final size = info.length;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('接收 ZMODEM 文件'),
        content: Text(
          '远端请求发送文件：\n\n$name'
          '${size == null ? '' : '\n${_formatZmodemSize(size)}'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('跳过'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('接收'),
          ),
        ],
      ),
    );
    if (accepted != true) {
      offer.skip();
      return;
    }
    try {
      String? path;
      if (usesFileShareSheet) {
        final directory = await getTemporaryDirectory();
        path =
            '${directory.path}/wterm-zmodem-${DateTime.now().microsecondsSinceEpoch}-$name';
      } else {
        final location = await getSaveLocation(suggestedName: name);
        path = location?.path;
      }
      if (path == null) {
        offer.skip();
        return;
      }
      final file = File(path);
      await file.parent.create(recursive: true);
      final sink = file.openWrite();
      try {
        await for (final chunk in offer.accept(0)) {
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (!mounted) return;
      if (usesFileShareSheet) {
        final box = context.findRenderObject() as RenderBox;
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
        if (result.status == ShareResultStatus.success) {
          scheduleSharedFileCleanup(file);
        } else {
          await file.delete().catchError((Object _) => file);
        }
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('ZMODEM 文件已保存：$path')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ZMODEM 接收失败：${userFacingError(e)}')),
        );
      }
    }
  }

  String _formatZmodemSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    return '$bytes B';
  }

  Future<Iterable<ZModemOffer>> _requestZmodemFiles() async {
    final files = await openFiles();
    final offers = <ZModemOffer>[];
    for (final file in files) {
      final length = await file.length();
      offers.add(
        ZModemCallbackOffer(
          ZModemFileInfo(pathname: file.name, length: length),
          onAccept: (offset) => file.openRead(offset),
        ),
      );
    }
    return offers;
  }

  void _deepLinkReceived() {
    final uri = pendingDeepLink.value;
    if (uri == null || !mounted) return;
    pendingDeepLink.value = null;
    final external = parseExternalSshUri(uri);
    if (external != null) {
      if (connecting) {
        external.clearSecrets();
        message('已有连接正在进行，请稍后重试外部 SSH 链接。');
        return;
      }
      unawaited(_openExternalSsh(external));
      return;
    }
    final profile = hostProfileFromDeepLink(uri);
    if (profile == null) return;
    if (connecting) {
      message('已有连接正在进行，请稍后重试深链接。');
      return;
    }
    // A link only prefills a new connection form. It is not a saved-host
    // launch, so the deleted-host guard must not reject it.
    unawaited(connect(profile, null, _ConnectIntent.linkPrefill));
  }

  Future<void> _openExternalSsh(ExternalSshRequest request) async {
    if (!mounted || _externalSshDialogOpen) {
      request.clearSecrets();
      return;
    }
    _externalSshDialogOpen = true;
    try {
      HostProfile? saved;
      try {
        final hosts = await hostStore.read();
        final matches = hosts
            .where(
              (host) =>
                  host.host.toLowerCase() == request.host.toLowerCase() &&
                  host.port == request.port &&
                  (request.username.isEmpty ||
                      host.username == request.username),
            )
            .toList();
        if (matches.length == 1 && matches.first.identityId.isNotEmpty) {
          saved = matches.first;
        }
      } catch (_) {
        // A vault read failure falls back to the one-time link credentials.
      }
      if (!mounted) {
        request.clearSecrets();
        return;
      }
      if (saved != null && !request.hasSecret) {
        request.clearSecrets();
        await connect(saved);
        return;
      }
      final usernameController = TextEditingController(
        text: request.username.isNotEmpty
            ? request.username
            : (saved?.username ?? ''),
      );
      final secretController = TextEditingController(text: request.secret);
      final result = await showDialog<({String username, String secret})>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          key: const ValueKey('external-ssh-dialog'),
          title: Text('打开 ${request.source} SSH 链接'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  '${request.name} · ${request.host}:${request.port}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('external-ssh-username'),
                  controller: usernameController,
                  autofocus: request.username.isEmpty,
                  decoration: const InputDecoration(labelText: '用户名'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('external-ssh-secret'),
                  controller: secretController,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: '一次性密码 / Token（不保存）',
                    helperText: saved?.identityId.isNotEmpty == true
                        ? '留空可使用该主机已保存身份'
                        : '仅用于本次连接，不写入主机库',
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
            FilledButton(
              onPressed: () {
                final username = usernameController.text.trim();
                if (username.isEmpty ||
                    username.length > 128 ||
                    RegExp(r'[\x00-\x1f\x7f]').hasMatch(username)) {
                  return;
                }
                Navigator.pop(context, (
                  username: username,
                  secret: secretController.text,
                ));
              },
              child: const Text('连接'),
            ),
          ],
        ),
      );
      final username = result?.username ?? '';
      final secret = result?.secret ?? '';
      secretController.text = '';
      usernameController.clear();
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        usernameController.dispose();
        secretController.dispose();
      });
      request.clearSecrets();
      if (result == null || !mounted) return;
      final matchesSaved =
          saved != null &&
          saved.username == username &&
          saved.host.toLowerCase() == request.host.toLowerCase() &&
          saved.port == request.port;
      if (connecting) {
        message('已有连接正在进行，请稍后重试外部 SSH 链接。');
        return;
      }
      if (matchesSaved && secret.isEmpty) {
        await connect(saved);
        return;
      }
      final profile = matchesSaved
          ? saved
          : HostProfile(
              id: HostProfile.newId(),
              name: request.name,
              host: request.host,
              port: request.port,
              username: username,
            );
      _pendingExternalSsh = _ExternalSshPending(
        host: request.host,
        port: request.port,
        username: username,
        secret: secret,
      );
      await connect(profile, null, _ConnectIntent.temporary);
    } finally {
      request.clearSecrets();
      _externalSshDialogOpen = false;
    }
  }

  bool _allowWindowClose = false, _closeDialogOpen = false;
  final _tabItemKeys = <String, GlobalKey>{};
  DateTime? _lastEmptyTabTap;
  Offset? _lastEmptyTabPointer;
  String? _lastTabTapId;
  DateTime? _lastTabTapAt;
  int? _emptyTabPointer;
  Offset? _emptyTabStart;
  bool _emptyTabDragging = false;

  @override
  void onWindowClose() {
    unawaited(_confirmWindowClose());
  }

  Future<void> _destroyWindow() async {
    if (Platform.isWindows) {
      try {
        await windowManager.hide();
      } catch (_) {
        // Destroy still closes the window if hiding is unavailable.
      }
    }
    await windowManager.destroy();
  }

  Future<void> _confirmWindowClose() async {
    if (_allowWindowClose || _closeDialogOpen) return;
    if (!mounted) {
      await _destroyWindow();
      return;
    }
    if (sessions.isEmpty) {
      _allowWindowClose = true;
      await _destroyWindow();
      return;
    }
    _closeDialogOpen = true;
    try {
      final keepLayout = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('退出 W Term'),
          content: const Text('当前仍有打开的终端。下次启动是否恢复标签与分屏布局？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('直接退出'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保留布局并退出'),
            ),
          ],
        ),
      );
      if (keepLayout == null || !mounted) return;
      await pluginSettings.save(
        json: pluginSettings.jsonFormatter,
        ip: pluginSettings.ipLookup,
        preview: pluginSettings.filePreview,
        restoreLayoutNext: keepLayout,
      );
      _allowWindowClose = true;
      await _destroyWindow();
    } finally {
      _closeDialogOpen = false;
    }
  }

  void _trayConnectRequested() {
    if (!mounted || connecting) return;
    unawaited(connect());
  }

  Timer? _trayHostTimer;

  Future<void> _refreshTrayHosts() async {
    try {
      final hosts = await hostStore.read();
      await desktopTray.updateHosts(hosts);
    } catch (_) {
      // The tray is optional and must not affect the workspace.
    }
  }

  void _trayHostRequested() {
    final id = trayHostConnectRequests.value;
    if (!mounted || connecting || id.isEmpty) return;
    unawaited(_connectTrayHost(id));
  }

  Future<void> _connectTrayHost(String id) async {
    try {
      final host = (await hostStore.read())
          .where((h) => h.id == id)
          .firstOrNull;
      if (host != null && mounted) await connect(host);
    } catch (_) {}
  }

  void _traySettingsRequested() {
    if (mounted) unawaited(_openSettings(false));
  }

  void _traySyncRequested() {
    if (mounted) unawaited(_openSyncStatus());
  }

  Future<bool> _handleNativeMethod(MethodCall call) async {
    if (call.method != 'attachTerminalWindow') return false;
    final args = call.arguments;
    final raw = args is Map ? args['payload'] : null;
    if (raw is! String) return false;
    return _attachReturnedTerminal(raw);
  }

  Future<bool> _handleWindowRecall(MethodCall call) async {
    if (call.method != 'recall') {
      throw MissingPluginException('Unknown recall method ${call.method}');
    }
    final raw = call.arguments;
    if (raw is! String) return false;
    final accepted = await _attachReturnedTerminal(raw);
    if (accepted && mounted && (Platform.isWindows || Platform.isLinux)) {
      unawaited(windowManager.show().catchError((Object _) {}));
      unawaited(windowManager.focus().catchError((Object _) {}));
    }
    return accepted;
  }

  Future<bool> _attachReturnedTerminal(String raw) async {
    final handoff = SessionHandoffPayload.decode(raw);
    if (handoff == null) return false;
    try {
      final connectionId = handoff.connectionId;
      final host = handoff.host;
      final username = handoff.username;
      final snapshot = handoff.snapshot;
      final existing = _sessionById(connectionId);
      if (existing != null) {
        final tab = _tabForSession(connectionId);
        if (tab != null && mounted) {
          setState(() => selected = tabs.indexOf(tab));
        }
        return true;
      }
      late final TerminalSession terminal;
      terminal = TerminalSession.attach(
        connectionId: connectionId,
        host: host,
        username: username,
        hostId: handoff.hostId,
        port: handoff.port,
        snapshot: snapshot,
        onEnded: () => _terminalEnded(connectionId),
        onActivity: () => taskMonitor.activity(connectionId),
        onCommandFinished: (exitCode) =>
            taskMonitor.commandFinished(connectionId, exitCode: exitCode),
        onZmodemOffer: (offer) => unawaited(_handleZmodemOffer(offer)),
        onZmodemRequest: _requestZmodemFiles,
        onCommand: (command) {
          unawaited(
            commandHistory.record(
              command: command,
              host: host,
              username: username,
            ),
          );
          taskMonitor.commandSubmitted(
            connectionId,
            command,
            title: username.isEmpty ? host : '$username@$host',
          );
        },
      );
      HostProfile? profile;
      if (handoff.hostId.isNotEmpty) {
        try {
          profile = (await hostStore.read())
              .where((item) => item.id == handoff.hostId)
              .firstOrNull;
        } catch (_) {
          // The host may have been deleted; keep the live session.
        }
      }
      final session = _Session(
        connectionId,
        host,
        username,
        handoff.hostId,
        terminal,
        profile: profile,
      );
      _bindInputRouting(session);
      if (!mounted) {
        terminal.dispose();
        return false;
      }
      setState(() {
        sessions.add(session);
        tabs.add(
          WorkspaceTab(
            id: HostProfile.newId(),
            root: SessionPane(session.id),
            activeSessionId: session.id,
          ),
        );
        selected = tabs.length - 1;
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  void _restartAutoSync() {
    _autoSyncTimer?.cancel();
    if (!syncAutomation.enabled || hostStore is! SyncStore) return;
    _autoSyncTimer = Timer.periodic(
      Duration(minutes: syncAutomation.intervalMinutes),
      (_) => unawaited(_runAutoSync()),
    );
    unawaited(_runAutoSync());
  }

  Future<void> _loadCommandHistory() async {
    await commandHistory.load();
    if (!mounted || !commandHistory.legacyPlaintext) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && commandHistory.legacyPlaintext) {
        unawaited(_promptHistoryMigration());
      }
    });
  }

  Future<void> _promptHistoryMigration() async {
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('旧命令历史未加密'),
        content: const Text(
          '检测到旧版本保存的明文命令历史。迁移后历史将使用系统安全存储中的本机密钥加密；'
          '也可以删除旧历史。选择前不会写入新的历史文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('删除旧历史'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'migrate'),
            child: const Text('加密迁移'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'delete') {
      try {
        await commandHistory.resolveLegacy(migrate: false);
        if (mounted) message('旧命令历史已删除');
      } catch (e) {
        if (mounted) message('删除旧命令历史失败：${userFacingError(e)}');
      }
      return;
    }
    try {
      await commandHistory.resolveLegacy(migrate: true);
      if (mounted) message('命令历史已加密迁移');
    } catch (e) {
      if (!mounted) return;
      final fallback = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('加密迁移失败'),
          content: Text(
            '系统钥匙串未能保存命令历史密钥。可以重试，或直接删除旧明文历史；'
            '删除不依赖钥匙串。\n\n${userFacingError(e)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('稍后处理'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('删除旧历史'),
            ),
          ],
        ),
      );
      if (fallback == 'delete' && mounted) {
        try {
          await commandHistory.resolveLegacy(migrate: false);
          if (mounted) message('旧命令历史已删除');
        } catch (error) {
          if (mounted) message('删除旧命令历史失败：${userFacingError(error)}');
        }
      }
    }
  }

  Future<void> _refreshSyncStatus() async {
    if (!mounted || _syncStatusBusy || hostStore is! SyncStore) return;
    _syncStatusBusy = true;
    try {
      final store = hostStore as SyncStore;
      final profile = await store.syncSettings();
      SyncReview? review;
      if (profile.initialized && !profile.pending) {
        try {
          review = await store.syncConflicts();
        } catch (_) {
          // A pending batch may legitimately hide the conflict review.
        }
      }
      if (!mounted) return;
      final old = _syncProfile;
      final conflicts = review?.items.length ?? 0;
      final changed =
          old == null ||
          old.configured != profile.configured ||
          old.owner != profile.owner ||
          old.repository != profile.repository ||
          old.branch != profile.branch ||
          old.tokenSaved != profile.tokenSaved ||
          old.initialized != profile.initialized ||
          old.recoveryConfirmed != profile.recoveryConfirmed ||
          old.pending != profile.pending ||
          old.revision != profile.revision ||
          conflicts != _syncConflicts;
      if (!changed) return;
      setState(() {
        _syncProfile = profile;
        _syncConflicts = conflicts;
      });
    } catch (_) {
      // The sync dialog reports configuration errors when opened.
    } finally {
      _syncStatusBusy = false;
    }
  }

  Future<void> _runAutoSync() async {
    if (!mounted ||
        _syncTask != null ||
        !syncAutomation.enabled ||
        hostStore is! SyncStore) {
      return;
    }
    try {
      final store = hostStore as SyncStore;
      final profile = await store.syncSettings();
      SyncReview? before;
      try {
        before = await store.syncConflicts();
      } catch (_) {
        // Pending batches take precedence over a conflict review.
      }
      final status = summarizeSyncStatus(profile, before?.items.length ?? 0);
      if (!status.canAutoSync) {
        unawaited(_refreshSyncStatus());
        return;
      }
      await _runSyncTask();
      if (!mounted) return;
      final review = await store.syncConflicts();
      if (review != null && review.items.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('自动同步发现 ${review.items.length} 项冲突，需要手动审阅'),
            action: SnackBarAction(
              label: '审阅',
              onPressed: () => unawaited(_openSyncStatus()),
            ),
          ),
        );
      }
    } catch (e) {
      final text = userFacingError(e);
      // Local edits made while a sync is in flight invalidate that merge.
      // Keep the app usable and let the next automatic run pick them up.
      final transient =
          text.contains('本机数据已变化') ||
          text.contains('请重新合并') ||
          text.contains('已有待处理批次');
      if (mounted && !transient) message('自动同步失败：$text');
    } finally {
      unawaited(_refreshSyncStatus());
    }
  }

  void _syncRunStateChanged() {
    if (mounted) setState(() {});
  }

  Future<String> _runSyncTask({bool notifyWhenHidden = false}) {
    if (notifyWhenHidden) _syncNotifyWhenDone = true;
    final existing = _syncTask;
    if (existing != null) return existing;
    final task = _performSyncTask();
    _syncTask = task;
    _syncRunState.value = const SyncRunState(running: true);
    unawaited(_watchSyncTask(task));
    return task;
  }

  Future<void> _watchSyncTask(Future<String> task) async {
    try {
      final result = await task;
      if (!mounted) return;
      _syncRunState.value = SyncRunState(
        message: result,
        finishedAt: DateTime.now(),
      );
      if (_syncNotifyWhenDone && !_syncPopoverVisible && !_syncDialogVisible) {
        _showBackgroundSyncResult(result, false);
      }
    } catch (error) {
      if (!mounted) return;
      final text = userFacingError(error);
      _syncRunState.value = SyncRunState(
        message: text,
        isError: true,
        finishedAt: DateTime.now(),
      );
      if (_syncNotifyWhenDone && !_syncPopoverVisible && !_syncDialogVisible) {
        _showBackgroundSyncResult(text, true);
      }
    } finally {
      if (identical(_syncTask, task)) {
        _syncTask = null;
        _syncNotifyWhenDone = false;
      }
    }
  }

  void _showBackgroundSyncResult(String text, bool error) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: Duration(seconds: error ? 8 : 5),
        action: SnackBarAction(
          label: '查看',
          onPressed: () => unawaited(_openSyncStatus()),
        ),
      ),
    );
  }

  Future<String> _performSyncTask() async {
    if (hostStore is! SyncStore) throw StateError('GitHub 同步不可用');
    try {
      return await (hostStore as SyncStore).runSync();
    } finally {
      // Merged data can be applied even when publishing fails and leaves a
      // pending batch, so the visible host list must refresh either way.
      if (mounted) {
        try {
          await _refreshHostState();
        } catch (_) {
          // Keep the original sync result or error visible.
        }
      }
    }
  }

  void _taskCompleted() {
    if (!mounted) return;
    for (final completion in taskMonitor.drain()) {
      final fullCommand = completion.command;
      final command = fullCommand.length > 48
          ? '${fullCommand.substring(0, 48)}…'
          : fullCommand;
      if (pluginSettings.taskNotifications) {
        unawaited(
          systemNotifications.showTask(
            title: completion.title,
            body:
                '$fullCommand（${completion.elapsed.inSeconds} 秒'
                '${completion.exitCode == null ? '' : '，退出码 ${completion.exitCode}'}）',
          ),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '任务完成 · ${completion.title} · $command（${completion.elapsed.inSeconds} 秒'
            '${completion.exitCode == null ? '' : '，退出码 ${completion.exitCode}'}）',
          ),
          action: SnackBarAction(
            label: '查看',
            onPressed: () {
              final tab = _tabForSession(completion.sessionId);
              if (tab == null) return;
              setState(() => selected = tabs.indexOf(tab));
              _scheduleLayoutSave();
            },
          ),
        ),
      );
    }
  }

  void _terminalEnded(String id) {
    if (_broadcastSessions.remove(id)) _pruneBroadcastState();
    backgroundTerminal.clear(id);
    if (mounted) setState(() {});
  }

  int get _activeTabIndex =>
      selected >= 0 && selected < tabs.length ? selected : -1;

  bool get _activePanelOpen {
    final index = _activeTabIndex;
    return index >= 0 && _sidePanelFor(tabs[index].id).open;
  }

  /// Adds an in-memory session so widget tests can exercise the real tab and
  /// pane layout without a native connection.
  @visibleForTesting
  void debugAddSession() {
    // ignore: invalid_use_of_visible_for_testing_member
    final terminal = TerminalSession.inMemory(
      host: 'demo.example',
      username: 'demo',
      onEnded: () {},
    );
    final session = _Session(
      terminal.connectionId,
      'demo.example',
      'demo',
      '',
      terminal,
    );
    _bindInputRouting(session);
    setState(() {
      sessions.add(session);
      tabs.add(
        WorkspaceTab(
          id: HostProfile.newId(),
          root: SessionPane(session.id),
          activeSessionId: session.id,
        ),
      );
      selected = tabs.length - 1;
    });
  }

  /// Splits the current tab with the next opened session without dialogs.
  @visibleForTesting
  void debugSplitCurrentTab() {
    if (selected < 0 || selected >= tabs.length) return;
    final tab = tabs[selected];
    final inside = sessionIds(tab.root);
    final other = sessions.where((s) => !inside.contains(s.id)).firstOrNull;
    if (other == null) return;
    _moveSessionToSplit(other.id, tab.activeSessionId, SplitEdge.right);
  }

  void _reorderTab(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= tabs.length) return;
    if (newIndex < 0 || newIndex >= tabs.length) return;
    final activeId = _activeTabIndex >= 0 ? tabs[selected].id : null;
    setState(() {
      final tab = tabs.removeAt(oldIndex);
      tabs.insert(newIndex, tab);
      final index = activeId == null
          ? -1
          : tabs.indexWhere((item) => item.id == activeId);
      selected = index >= 0 ? index : newIndex.clamp(0, tabs.length - 1);
    });
    _scheduleLayoutSave();
  }

  Future<void> closeTab(WorkspaceTab tab) async {
    if (!tabs.contains(tab)) return;
    final ids = sessionIds(tab.root);
    final doomed = ids.map(_sessionById).whereType<_Session>().toList();
    final connected = doomed.where((session) => session.connected).length;
    if (connected > 0) {
      final close = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('断开此标签中的 $connected 个会话？'),
          content: Text(
            '将断开以下会话：\n\n'
            '${doomed.map((s) => '· ${s.username}@${s.host}').join('\n')}\n\n'
            '当前窗格、文件传输和转发将结束。需要保留远端工作时，请先使用 tmux。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('断开'),
            ),
          ],
        ),
      );
      if (close != true) return;
    }
    if (!mounted) return;
    final activeId = _activeTabIndex >= 0 ? tabs[selected].id : null;
    // Remove the views and tab first: closing one tab must never rebuild or
    // dispose another tab's terminal session.
    setState(() {
      tabs.remove(tab);
      sessions.removeWhere((session) => ids.contains(session.id));
      final index = activeId == null
          ? -1
          : tabs.indexWhere((item) => item.id == activeId);
      selected = tabs.isEmpty
          ? -1
          : index >= 0
          ? index
          : tabs.length - 1;
    });
    _scheduleLayoutSave();
    await _disposeSessions(doomed);
  }

  Future<void> _closePane(String sessionId) async {
    final tab = _tabForSession(sessionId);
    if (tab == null) return;
    final ids = sessionIds(tab.root);
    if (ids.length <= 1) {
      await closeTab(tab);
      return;
    }
    final session = _sessionById(sessionId);
    if (session?.connected == true) {
      final close = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('关闭此窗格？'),
          content: const Text('此窗格的 SSH 会话将断开，其他窗格保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('关闭并断开'),
            ),
          ],
        ),
      );
      if (close != true) return;
    }
    if (!mounted) return;
    final activeId = _activeTabIndex >= 0 ? tabs[selected].id : null;
    setState(() {
      if (session != null) {
        sessions.remove(session);
      }
      final remaining = removeSession(tab.root, sessionId);
      if (remaining == null) {
        tabs.remove(tab);
      } else {
        tab.root = remaining;
        if (tab.activeSessionId == sessionId) {
          tab.activeSessionId = firstSession(remaining)!;
        }
      }
      final index = activeId == null
          ? -1
          : tabs.indexWhere((item) => item.id == activeId);
      selected = tabs.isEmpty
          ? -1
          : index >= 0
          ? index
          : tabs.length - 1;
    });
    _scheduleLayoutSave();
    if (session != null) {
      await session.terminal.close();
      discardFilePaneState(session.id);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => session.terminal.dispose(),
      );
    }
  }

  void _splitBack(String sessionId) {
    final tab = _tabForSession(sessionId);
    if (tab == null || sessionIds(tab.root).length <= 1) return;
    final remaining = removeSession(tab.root, sessionId);
    if (remaining == null) return;
    setState(() {
      tab.root = remaining;
      if (tab.activeSessionId == sessionId) {
        tab.activeSessionId = firstSession(remaining)!;
      }
      tabs.add(
        WorkspaceTab(
          id: HostProfile.newId(),
          root: SessionPane(sessionId),
          activeSessionId: sessionId,
        ),
      );
      selected = tabs.length - 1;
    });
    _scheduleLayoutSave();
  }

  void _moveSessionToSplit(
    String sessionId,
    String targetSessionId,
    SplitEdge edge,
  ) {
    final source = _tabForSession(sessionId);
    final target = _tabForSession(targetSessionId);
    if (source == null || target == null || source.id == target.id) return;
    if (!containsSession(target.root, targetSessionId)) return;
    final activeId = _activeTabIndex >= 0 ? tabs[selected].id : null;
    setState(() {
      target.root = splitAt(
        target.root,
        targetSessionId,
        edge,
        SessionPane(sessionId),
      );
      target.activeSessionId = sessionId;
      final remaining = removeSession(source.root, sessionId);
      if (remaining == null) {
        tabs.remove(source);
      } else {
        source.root = remaining;
        if (source.activeSessionId == sessionId) {
          source.activeSessionId = firstSession(remaining)!;
        }
      }
      var index = activeId == null
          ? -1
          : tabs.indexWhere((item) => item.id == activeId);
      if (index < 0) {
        index = tabs.indexWhere((item) => item.id == target.id);
      }
      selected = tabs.isEmpty ? -1 : (index >= 0 ? index : 0);
    });
    _scheduleLayoutSave();
  }

  void _dropTab(String sourceTabId, String targetSessionId, SplitEdge edge) {
    final source = tabs.where((tab) => tab.id == sourceTabId).firstOrNull;
    final target = _tabForSession(targetSessionId);
    if (source == null || target == null || source.id == target.id) return;
    final activeId = _activeTabIndex >= 0 ? tabs[selected].id : null;
    setState(() {
      target.root = splitAt(target.root, targetSessionId, edge, source.root);
      target.activeSessionId =
          firstSession(source.root) ?? target.activeSessionId;
      tabs.remove(source);
      var index = activeId == null
          ? -1
          : tabs.indexWhere((item) => item.id == activeId);
      if (index < 0) {
        index = tabs.indexWhere((item) => item.id == target.id);
      }
      selected = tabs.isEmpty ? -1 : (index >= 0 ? index : 0);
    });
  }

  void _handleTabDrop(String source, String targetSessionId, SplitEdge edge) {
    final paneSessionId = paneDragSessionId(source);
    if (paneSessionId != null) {
      _movePaneToSplit(paneSessionId, targetSessionId, edge);
      return;
    }
    final sourceTabId = source;
    final target = _tabForSession(targetSessionId);
    if (target != null && target.id == sourceTabId) {
      // Dropping the current tab on one of its own panes means "split this
      // pane with another open session"; a tab cannot be merged with itself.
      unawaited(_splitSessionAt(targetSessionId, edge));
      return;
    }
    _dropTab(sourceTabId, targetSessionId, edge);
  }

  /// Moves a pane onto another pane's edge. Works inside one tab (drag to
  /// rearrange/resize a split) and across tabs (merge the pane into a tab).
  void _movePaneToSplit(
    String sessionId,
    String targetSessionId,
    SplitEdge edge,
  ) {
    if (sessionId == targetSessionId) return;
    final source = _tabForSession(sessionId);
    final target = _tabForSession(targetSessionId);
    if (source == null || target == null) return;
    if (source.id != target.id) {
      _moveSessionToSplit(sessionId, targetSessionId, edge);
      return;
    }
    if (sessionIdsOrdered(source.root).length <= 1) return;
    final remaining = removeSession(source.root, sessionId);
    if (remaining == null) return;
    setState(() {
      source.root = splitAt(
        remaining,
        targetSessionId,
        edge,
        SessionPane(sessionId),
      );
      source.activeSessionId = sessionId;
      selected = tabs.indexOf(source);
    });
    _scheduleLayoutSave();
  }

  /// Dissolves a split without disconnecting anything: the active pane stays
  /// in this tab and every other pane becomes its own tab.
  void _unsplitAll(WorkspaceTab tab) {
    final ids = sessionIdsOrdered(tab.root);
    if (ids.length <= 1) return;
    final keep = tab.activeSessionId;
    final active = ids.contains(keep) ? keep : ids.first;
    setState(() {
      tab.root = SessionPane(active);
      tab.activeSessionId = active;
      for (final id in ids) {
        if (id == active) continue;
        tabs.add(
          WorkspaceTab(
            id: HostProfile.newId(),
            root: SessionPane(id),
            activeSessionId: id,
          ),
        );
      }
    });
    _scheduleLayoutSave();
  }

  Future<void> _reconnect(_Session session) async {
    if (session.connected) return;
    final stored = session.profile;
    if (stored == null) {
      message('临时连接不保存凭据，请通过“新建连接”重新输入。');
      return;
    }
    HostProfile? latest;
    try {
      latest = (await hostStore.read())
          .where((host) => host.id == stored.id)
          .firstOrNull;
    } catch (e) {
      message('无法读取主机配置：${userFacingError(e)}');
      return;
    }
    if (latest == null) {
      message('主机「${stored.name}」已被删除，无法重连。');
      return;
    }
    await connect(latest, session);
  }

  void _reconnectById(String id) {
    final session = _sessionById(id);
    if (session == null) return;
    if (session.terminal.isLocal) {
      message('本地终端不支持重连，请新建本地终端。');
      return;
    }
    unawaited(_reconnect(session));
  }

  static String _shellQuote(String value) =>
      "'${value.replaceAll("'", "'\\''")}'";

  void _applyStartup(_Session session, HostProfile profile) {
    for (final line in profile.environment) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final separator = line.indexOf('=');
      if (separator <= 0) continue;
      final key = line.substring(0, separator);
      final value = line.substring(separator + 1);
      session.terminal.send(
        ' export $key=${_shellQuote(value)}\n',
        record: false,
      );
    }
    final command = profile.startupCommand.trim();
    if (command.isNotEmpty) {
      session.terminal.send(' $command\n', record: false);
    }
  }

  final List<HostProfile> _batchQueue = [];
  bool _batchConnecting = false;

  String _batchHostSignature(HostProfile host) => jsonEncode([
    host.id,
    host.name,
    host.host,
    host.port,
    host.username,
    host.group,
    host.identityId,
    host.jumpHostIds,
    host.startupCommand,
  ]);

  Future<bool> _confirmedBatchUnchanged(List<HostProfile> shown) async {
    try {
      final latest = await hostStore.read();
      final byId = {for (final host in latest) host.id: host};
      final current = [
        for (final host in shown)
          if (byId[host.id] != null) byId[host.id]!,
      ];
      if (current.length != shown.length) return false;
      for (var index = 0; index < shown.length; index++) {
        if (_batchHostSignature(current[index]) !=
            _batchHostSignature(shown[index])) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _queueBatchConnections(List<HostProfile> profiles) async {
    if (profiles.isEmpty) return;
    var shown = profiles;
    var changedNotice = false;
    while (mounted) {
      final List<HostProfile> current;
      try {
        final latest = await hostStore.read();
        if (!mounted) return;
        final byId = {for (final host in latest) host.id: host};
        current = [
          for (final host in profiles)
            if (byId[host.id] != null) byId[host.id]!,
        ];
      } catch (e) {
        message('无法读取主机配置：${userFacingError(e)}');
        return;
      }
      if (current.isEmpty) {
        message('选中的主机已被删除或不再存在。');
        return;
      }
      if (!mounted) return;
      shown = current;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            changedNotice ? '主机清单已变化，请重新确认' : '批量连接 ${shown.length} 台主机？',
          ),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('将按顺序逐个连接以下主机：'),
                const SizedBox(height: 8),
                for (final host in shown)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      host.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${host.username}@${host.host}:${host.port}'
                      '${host.group.isEmpty ? '' : ' · ${host.group}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  '确认后若端点或清单发生变化，会重新展示确认，不沿用旧确认。',
                  style: TextStyle(fontSize: 12),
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
              child: Text('连接 ${shown.length} 台'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      if (!await _confirmedBatchUnchanged(shown)) {
        if (!mounted) return;
        changedNotice = true;
        continue;
      }
      break;
    }
    _batchQueue.addAll(shown);
    if (_batchConnecting) return;
    _batchConnecting = true;
    try {
      while (_batchQueue.isNotEmpty && mounted) {
        final next = _batchQueue.removeAt(0);
        await connect(next);
      }
    } finally {
      _batchConnecting = false;
    }
  }

  Future<void> _detachToWindow(String id) async {
    if (!Platform.isMacOS && !Platform.isWindows && !Platform.isLinux) {
      message('独立终端窗口目前仅支持 macOS、Windows 和 Linux。');
      return;
    }
    final session = _sessionById(id);
    final tab = _tabForSession(id);
    if (session == null || tab == null || !session.connected) return;

    String snapshot;
    try {
      snapshot = await session.terminal.detachForHandoff();
    } catch (e) {
      message('无法转移终端：${userFacingError(e)}');
      return;
    }
    if (!mounted) {
      session.terminal.dispose();
      return;
    }

    final title = '${session.username}@${session.host}';
    final payload = jsonEncode({
      'connectionId': session.id,
      'host': session.host,
      'username': session.username,
      'hostId': session.hostId,
      'port': session.terminal.port,
      'snapshot': snapshot,
      'title': title,
    });
    var opened = false;
    try {
      if (Platform.isWindows || Platform.isLinux) {
        await WindowController.create(
          WindowConfiguration(arguments: payload, hiddenAtLaunch: false),
        );
        opened = true;
      } else {
        opened =
            await const MethodChannel('dev.wterm/biometrics')
                .invokeMethod<bool>('openTerminalWindow', {
                  'payload': payload,
                  'title': title,
                }) ??
            false;
      }
    } catch (e) {
      message('无法打开独立窗口：${userFacingError(e)}');
    }

    if (!opened) {
      final replacement = TerminalSession.attach(
        connectionId: session.id,
        host: session.host,
        username: session.username,
        hostId: session.hostId,
        port: session.terminal.port,
        snapshot: snapshot,
        onEnded: () => _terminalEnded(session.id),
        onActivity: () => taskMonitor.activity(session.id),
        onCommandFinished: (exitCode) =>
            taskMonitor.commandFinished(session.id, exitCode: exitCode),
        onZmodemOffer: (offer) => unawaited(_handleZmodemOffer(offer)),
        onZmodemRequest: _requestZmodemFiles,
        onCommand: (command) {
          unawaited(
            commandHistory.record(
              command: command,
              host: session.host,
              username: session.username,
            ),
          );
          taskMonitor.commandSubmitted(session.id, command, title: title);
        },
      );
      final next = _Session(
        session.id,
        session.host,
        session.username,
        session.hostId,
        replacement,
        profile: session.profile,
      );
      _bindInputRouting(next);
      setState(() {
        final index = sessions.indexOf(session);
        if (index >= 0) sessions[index] = next;
      });
      session.terminal.dispose();
      message('无法打开独立窗口，终端已保留在当前窗口。');
      return;
    }

    setState(() {
      sessions.remove(session);
      final remaining = removeSession(tab.root, id);
      if (remaining == null) {
        tabs.remove(tab);
        selected = tabs.isEmpty ? -1 : selected.clamp(0, tabs.length - 1);
      } else {
        tab.root = remaining;
        if (tab.activeSessionId == id) {
          tab.activeSessionId = firstSession(remaining)!;
        }
      }
    });
    session.terminal.dispose();
    _scheduleLayoutSave();
  }

  Future<File> _layoutFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/workspace-layout.json',
  );

  void _scheduleLayoutSave() {
    _pruneBroadcastState();
    _layoutSaveTimer?.cancel();
    _layoutSaveTimer = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_saveLayout()),
    );
  }

  Future<void> _saveLayout() async {
    try {
      final descriptors = <String, Map<String, Object?>>{};
      for (final session in sessions) {
        if (session.hostId.isEmpty || session.profile == null) continue;
        descriptors[session.id] = {
          'hostId': session.hostId,
          'host': session.host,
          'username': session.username,
        };
      }
      final savedTabs = <Map<String, Object?>>[];
      int? savedSelected;
      for (var index = 0; index < tabs.length; index++) {
        final tab = tabs[index];
        final ids = sessionIdsOrdered(tab.root);
        if (ids.any((id) => !descriptors.containsKey(id))) continue;
        if (index == selected) savedSelected = savedTabs.length;
        final active = descriptors[tab.activeSessionId];
        savedTabs.add({
          if (tab.customName != null && tab.customName!.isNotEmpty)
            'name': tab.customName,
          'activeHostId': active?['hostId'],
          'root': encodePaneNode(tab.root, (id) => descriptors[id]!),
        });
      }
      final file = await _layoutFile();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'version': 1,
          'tabs': savedTabs,
          'selected': savedSelected ?? 0,
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } catch (_) {
      // Layout persistence is best-effort and never blocks the workspace.
    }
  }

  Future<void> _restoreLayout() async {
    if (_restoredLayout) return;
    _restoredLayout = true;
    try {
      if (!pluginSettings.restoreLayout) return;
      if (tabs.isNotEmpty || sessions.isNotEmpty) return;
      final file = await _layoutFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || decoded['version'] != 1) return;
      final rawTabs = decoded['tabs'];
      if (rawTabs is! List || rawTabs.isEmpty) return;
      final hosts = await hostStore.read();
      if (!mounted || tabs.isNotEmpty || sessions.isNotEmpty) return;
      final byId = {for (final host in hosts) host.id: host};
      final restoredSessions = <_Session>[];
      final restoredTabs = <WorkspaceTab>[];
      for (final raw in rawTabs) {
        if (raw is! Map) continue;
        final tabSessions = <_Session>[];
        final root = decodePaneNode(raw['root'], (descriptor) {
          final hostId = descriptor['hostId'];
          final host = hostId is String ? byId[hostId] : null;
          if (host == null) return null;
          final terminal = TerminalSession.offline(
            host: host.host,
            username: host.username,
            hostId: host.id,
            port: host.port,
            onEnded: () {},
          );
          final session = _Session(
            terminal.connectionId,
            host.host,
            host.username,
            host.id,
            terminal,
            profile: host,
          );
          _bindInputRouting(session);
          tabSessions.add(session);
          return session.id;
        });
        if (root == null) continue;
        final ids = sessionIdsOrdered(root);
        final activeHostId = raw['activeHostId'];
        final active = tabSessions
            .where(
              (session) =>
                  ids.contains(session.id) && session.hostId == activeHostId,
            )
            .firstOrNull;
        restoredSessions.addAll(tabSessions);
        restoredTabs.add(
          WorkspaceTab(
            id: HostProfile.newId(),
            root: root,
            activeSessionId: active?.id ?? ids.first,
            customName: raw['name'] is String ? raw['name'] as String : null,
          ),
        );
      }
      if (restoredTabs.isEmpty || !mounted) return;
      final selectedRaw = decoded['selected'];
      setState(() {
        sessions.addAll(restoredSessions);
        tabs.addAll(restoredTabs);
        selected = selectedRaw is num
            ? selectedRaw.toInt().clamp(0, tabs.length - 1)
            : 0;
      });
    } catch (_) {
      // A corrupt or unavailable layout must not prevent manual use.
    }
  }

  Future<void> _loadFavorites() async {
    try {
      final hosts = await hostStore.read();
      if (!mounted) return;
      final favorites = hosts.where((host) => host.favorite).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      var same = favorites.length == _favoriteHosts.length;
      if (same) {
        for (var i = 0; i < favorites.length; i++) {
          if (jsonEncode(favorites[i].toJson()) !=
              jsonEncode(_favoriteHosts[i].toJson())) {
            same = false;
            break;
          }
        }
      }
      if (same) return;
      setState(() => _favoriteHosts = favorites);
    } catch (_) {
      // Favorites are a shortcut; the host list still reports its own errors.
    }
  }

  Future<void> _recordRecentHost(String hostId) async {
    try {
      final entries = await recentHosts.record(hostId);
      if (mounted) setState(() => _recentHosts = entries);
    } catch (_) {
      // Recording a convenience timestamp must never fail a connection.
    }
  }

  Future<void> _clearRecentHosts() async {
    try {
      await recentHosts.clear();
      if (mounted) setState(() => _recentHosts = []);
    } catch (_) {}
  }

  Future<void> _loadHomeHosts() async {
    try {
      final hosts = await hostStore.read();
      var recent = const <RecentHostEntry>[];
      try {
        recent = await recentHosts.read();
        final valid = {for (final host in hosts) host.id};
        if (recent.any((entry) => !valid.contains(entry.hostId))) {
          recent = await recentHosts.prune(valid);
        }
      } catch (_) {
        // Recent hosts are optional; host loading must still succeed.
      }
      if (!mounted) return;
      final same =
          !_homeHostsLoading &&
          _homeHostsError == null &&
          _homeHosts.length == hosts.length &&
          List.generate(
            hosts.length,
            (index) =>
                jsonEncode(_homeHosts[index].toJson()) ==
                jsonEncode(hosts[index].toJson()),
          ).every((unchanged) => unchanged) &&
          _recentHosts.length == recent.length &&
          List.generate(
            recent.length,
            (index) =>
                _recentHosts[index].hostId == recent[index].hostId &&
                _recentHosts[index].lastUsedMs == recent[index].lastUsedMs,
          ).every((unchanged) => unchanged);
      if (same) return;
      setState(() {
        _homeHosts = hosts;
        _homeHostsLoading = false;
        _homeHostsError = null;
        _recentHosts = recent;
      });
    } catch (e) {
      if (!mounted) return;
      final message = userFacingError(e);
      if (!_homeHostsLoading && _homeHostsError == message) return;
      setState(() {
        _homeHostsLoading = false;
        _homeHostsError = message;
      });
    }
  }

  void _refreshHostSummaries() {
    unawaited(_loadFavorites());
    unawaited(_loadHomeHosts());
    unawaited(_refreshTrayHosts());
  }

  Future<void> _refreshHostState({bool reloadPanel = true}) async {
    if (!mounted) return;
    setState(() => identitiesEpoch++);
    if (reloadPanel) {
      final panel = hostPanelKey.currentState;
      if (panel != null && !panel.saving) await panel.load(silent: true);
    }
    if (!mounted) return;
    await Future.wait([
      _loadFavorites(),
      _loadHomeHosts(),
      _refreshTrayHosts(),
    ]);
    unawaited(_refreshSyncStatus());
  }

  Future<void> _refreshExternalHosts() async {
    if (!mounted) return;
    final panel = hostPanelKey.currentState;
    if (panel != null && !panel.saving && !panel.loading) {
      await panel.load(silent: true);
      return;
    }
    _refreshHostSummaries();
  }

  void _shortcutsChanged() {
    if (mounted) setState(() {});
  }

  Map<ShortcutActivator, VoidCallback> _shortcutBindings() {
    final result = <ShortcutActivator, VoidCallback>{};
    const globalActions = {
      'new',
      'close-tab',
      'prev-tab',
      'next-tab',
      'sessions',
      'history',
      'settings',
    };
    for (final action in shortcutActions) {
      if (!globalActions.contains(action.id)) continue;
      final binding = shortcutSettings.bindings[action.id];
      if (binding == null || !binding.enabled) continue;
      final key = LogicalKeyboardKey.findKeyByKeyId(binding.keyId);
      if (key == null) continue;
      result[SingleActivator(
        key,
        meta: binding.meta,
        control: binding.control,
        shift: binding.shift,
        alt: binding.alt,
      )] = () {
        if (action.id == 'new') {
          unawaited(connect());
        } else {
          _handleShortcut(action.id, null);
        }
      };
    }
    return result;
  }

  void _handleShortcut(String action, int? index) {
    if (!mounted) return;
    if (action == 'new') {
      unawaited(connect());
    } else if (action == 'close-tab') {
      if (_activeTabIndex >= 0) unawaited(closeTab(tabs[selected]));
    } else if (action == 'favorite' && index != null) {
      if (index >= 0 && index < _favoriteHosts.length) {
        unawaited(connect(_favoriteHosts[index]));
      } else if (index >= 0 && index < tabs.length) {
        setState(() => selected = index);
        _scheduleLayoutSave();
      }
    } else if (action == 'tab' && index != null) {
      if (index >= 0 && index < tabs.length) {
        setState(() => selected = index);
        _scheduleLayoutSave();
      }
    } else if (action == 'next-tab' || action == 'prev-tab') {
      if (tabs.length < 2) return;
      final step = action == 'next-tab' ? 1 : -1;
      setState(() => selected = (selected + step + tabs.length) % tabs.length);
      _scheduleLayoutSave();
    } else if (action == 'sessions') {
      unawaited(showSessionPicker());
    } else if (action == 'focus') {
      setState(() => focusMode = !focusMode);
    } else if (action == 'history') {
      unawaited(sidebarAction('history', false));
    } else if (action == 'settings') {
      unawaited(_openSettings(false));
    }
  }

  Future<void> _autoCheckUpdates() async {
    if (!supportsUpdateChecks || !mounted) return;
    final info = await checkForUpdate();
    if (!mounted || info == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('发现 W Term 新版本 ${info.version}'),
        duration: const Duration(seconds: 12),
        action: SnackBarAction(
          label: '立即更新',
          onPressed: () => unawaited(_promptUpdate(info)),
        ),
      ),
    );
  }

  Future<void> _checkUpdates() async {
    if (!supportsUpdateChecks) {
      message('当前平台不支持应用内更新；iOS 请通过签名渠道重新安装。');
      return;
    }
    Object? failure;
    final info = await checkForUpdate(onError: (error) => failure = error);
    if (!mounted) return;
    if (info == null && failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('检查更新失败：${userFacingError(failure!)}'),
          action: SnackBarAction(
            label: '重试',
            onPressed: () => unawaited(_checkUpdates()),
          ),
        ),
      );
      return;
    }
    if (info == null) {
      message('当前已是最新版本（$appVersion）。');
      return;
    }
    await _promptUpdate(info);
  }

  Future<void> _promptUpdate(UpdateInfo info) async {
    if (!mounted) return;
    final platform = Platform.isWindows
        ? 'windows'
        : Platform.isMacOS
        ? 'macos'
        : Platform.isLinux
        ? 'linux'
        : Platform.isAndroid
        ? 'android'
        : null;
    final asset = platform == null
        ? null
        : info.assetFor(
            platform,
            arch: platform == 'macos'
                ? currentMacArchitecture
                : platform == 'linux'
                ? currentLinuxArchitecture
                : '',
          );
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('发现新版本 ${info.version}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SelectableText(
                  info.notes.trim().isEmpty ? '请前往发布页查看更新内容。' : info.notes,
                ),
                if (platform != null && asset == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      '未找到匹配当前平台或架构的更新包，请打开发布页手动下载。',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'later'),
            child: const Text('稍后'),
          ),
          if (asset != null)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'download'),
              child: Text(
                Platform.isMacOS || Platform.isLinux ? '下载并打开' : '下载并安装',
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: const Text('打开发布页'),
          ),
        ],
      ),
    );
    if (choice == 'download' && asset != null) {
      if (!mounted) return;
      if (Platform.isWindows) {
        final install = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('安装更新并重启？'),
            content: const Text(
              '安装程序将静默运行，W Term 会退出并在安装完成后重启。'
              '请先保存正在填写的连接或编辑内容。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('安装并重启'),
              ),
            ],
          ),
        );
        if (install != true) return;
      }
      message('正在下载 ${asset.name}…');
      try {
        final file = await downloadUpdateAsset(
          asset,
          directory: Platform.isAndroid
              ? Directory('${(await getTemporaryDirectory()).path}/updates')
              : null,
        );
        final verified = await verifyUpdateDownload(file, info);
        if (!mounted) return;
        if (!verified) {
          await file.parent
              .delete(recursive: true)
              .catchError((Object _) => file.parent);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('安装包 SHA256 校验失败或缺少校验文件，未打开。请前往发布页手动下载。'),
              action: SnackBarAction(
                label: '打开发布页',
                onPressed: () => unawaited(
                  launchUrl(
                    Uri.parse(info.url),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ),
          );
          return;
        }
        if (Platform.isMacOS) {
          await clearMacUpdateQuarantine(file.path);
          final opened = await Process.run('/usr/bin/open', [file.path]);
          if (opened.exitCode != 0) {
            throw StateError('无法打开更新安装包，请前往发布页手动下载');
          }
          message('更新包已打开；将 W Term 拖入 Applications 替换后重新打开。');
        } else if (Platform.isLinux) {
          await Process.run('xdg-open', [file.parent.path]);
          message('更新包已下载：${file.path}');
        } else if (Platform.isAndroid) {
          await const MethodChannel('dev.wterm/updater')
              .invokeMethod<bool>('installApk', {'path': file.path});
          message('系统安装程序已打开；确认安装后 W Term 会被新版本替换。');
        } else if (Platform.isWindows) {
          // Launch a detached helper first, then exit: the installer must not
          // race a still-running app (which would keep file locks and fail
          // silently under /VERYSILENT). The helper waits briefly, installs,
          // and the installer's [Run] entry starts the new app.
          await Process.start(
            'powershell.exe',
            [
              '-NoProfile',
              '-NonInteractive',
              '-WindowStyle',
              'Hidden',
              '-ExecutionPolicy',
              'Bypass',
              '-Command',
              r'Start-Sleep -Seconds 2; Start-Process -FilePath $env:WTERM_UPDATE_EXE -ArgumentList @("/VERYSILENT","/SUPPRESSMSGBOXES","/CLOSEAPPLICATIONS","/RESTARTAPPLICATIONS") -Wait',
            ],
            environment: {'WTERM_UPDATE_EXE': file.path},
          );
          message('更新程序已启动，W Term 将退出并自动安装…');
          await Future<void>.delayed(const Duration(milliseconds: 500));
          exit(0);
        }
      } on PlatformException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.message ?? '无法启动系统安装程序'),
              action: SnackBarAction(
                label: '重试',
                onPressed: () => unawaited(_promptUpdate(info)),
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('下载更新失败：${userFacingError(e)}'),
              action: SnackBarAction(
                label: '重试',
                onPressed: () => unawaited(_promptUpdate(info)),
              ),
            ),
          );
        }
      }
    } else if (choice == 'open') {
      await launchUrl(
        Uri.parse(info.url),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  Future<void> showSessionPicker() async {
    if (sessions.isEmpty) {
      message('当前没有已打开的终端。');
      return;
    }
    final activeId = _activeTabIndex >= 0
        ? tabs[selected].activeSessionId
        : null;
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('已打开的终端'),
        content: SizedBox(
          width: 480,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final session in sessions)
                ListTile(
                  leading: Icon(
                    session.connected ? Icons.terminal : Icons.link_off,
                    size: 18,
                  ),
                  title: Text(
                    '${session.username}@${session.host}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${_tabForSession(session.id) == null ? '未分组' : _tabTitle(_tabForSession(session.id)!)}'
                    '${session.connected ? '' : ' · 已断开'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: session.id == activeId
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  onTap: () => Navigator.pop(context, session.id),
                ),
            ],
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
    if (chosen == null || !mounted) return;
    final tab = _tabForSession(chosen);
    if (tab == null) return;
    setState(() {
      selected = tabs.indexOf(tab);
      tab.activeSessionId = chosen;
    });
    _scheduleLayoutSave();
  }

  BroadcastScope _effectiveBroadcastScope(_Session source) {
    if (broadcastScope == BroadcastScope.off ||
        !source.connected ||
        !_broadcastSessions.contains(source.id)) {
      return BroadcastScope.off;
    }
    if (broadcastScope == BroadcastScope.tab) {
      final tab = _tabForSession(source.id);
      if (tab == null || tab.id != _broadcastTabId) {
        return BroadcastScope.off;
      }
    }
    return broadcastScope;
  }

  List<TerminalSession> _broadcastTargetsFor(_Session source) {
    final scope = _effectiveBroadcastScope(source);
    if (scope == BroadcastScope.off) return const [];
    final tab = scope == BroadcastScope.tab ? _tabForSession(source.id) : null;
    if (scope == BroadcastScope.tab && tab == null) return const [];
    final connected = {
      for (final session in sessions)
        if (session.connected) session.id,
    };
    final candidates = scope == BroadcastScope.tab
        ? sessionIdsOrdered(tab!.root)
              .where(_broadcastSessions.contains)
              .toList()
        : _broadcastSessions.toList();
    final ids = broadcastTargetIds(
      sourceId: source.id,
      scope: scope,
      tabSessionIds: candidates,
      allSessionIds: candidates,
      connectedSessionIds: connected,
    );
    final byId = {for (final session in sessions) session.id: session};
    return [
      for (final id in ids)
        if (byId[id] != null) byId[id]!.terminal,
    ];
  }

  void _bindInputRouting(_Session session) {
    session.terminal.broadcastTargets = () => _broadcastTargetsFor(session);
  }

  void _clearBroadcastState() {
    broadcastScope = BroadcastScope.off;
    _broadcastTabId = null;
    _broadcastSessions.clear();
  }

  void _pruneBroadcastState() {
    if (broadcastScope == BroadcastScope.off) return;
    if (tabs.isEmpty || sessions.isEmpty) {
      _clearBroadcastState();
      return;
    }
    final connected = {
      for (final session in sessions)
        if (session.connected) session.id,
    };
    if (broadcastScope == BroadcastScope.tab) {
      final tab = tabs.where((tab) => tab.id == _broadcastTabId).firstOrNull;
      if (tab == null) {
        _clearBroadcastState();
        return;
      }
      final inTab = sessionIds(tab.root);
      final alive = _broadcastSessions
          .where((id) => inTab.contains(id) && connected.contains(id))
          .toSet();
      _broadcastSessions
        ..clear()
        ..addAll(alive);
    } else {
      final alive = _broadcastSessions.where(connected.contains).toSet();
      _broadcastSessions
        ..clear()
        ..addAll(alive);
    }
    if (_broadcastSessions.length < 2) _clearBroadcastState();
  }

  Future<void> _setBroadcastScope(BroadcastScope scope, {String? tabId}) async {
    if (scope == BroadcastScope.off) {
      if (broadcastScope == BroadcastScope.off) return;
      setState(_clearBroadcastState);
      return;
    }
    if (scope == BroadcastScope.tab) {
      final targetTabId =
          tabId ?? (_activeTabIndex >= 0 ? tabs[selected].id : null);
      final tab = tabs.where((item) => item.id == targetTabId).firstOrNull;
      if (tab == null) return;
      final connected = sessionIdsOrdered(tab.root)
          .where((id) => _sessionById(id)?.connected == true)
          .toSet();
      if (connected.length < 2) {
        message('当前标签没有其他已连接会话可广播。');
        return;
      }
      if (broadcastScope == BroadcastScope.tab &&
          _broadcastTabId == tab.id &&
          connected.length == _broadcastSessions.length &&
          connected.every(_broadcastSessions.contains)) {
        return;
      }
      setState(() {
        broadcastScope = BroadcastScope.tab;
        _broadcastTabId = tab.id;
        _broadcastSessions
          ..clear()
          ..addAll(connected);
      });
      return;
    }
    if (scope != BroadcastScope.all) return;
    if (broadcastScope == BroadcastScope.all) return;
    final connected = sessions.where((session) => session.connected).toList();
    if (connected.length < 2) {
      message('没有其他已连接的会话可广播。');
      return;
    }
    // Freeze the confirmed members (ids plus the exact session and connection
    // instances) before asking. The dialog can stay open while background
    // sessions connect or a pane reconnects; those must never receive input
    // that the user did not confirm.
    final confirmed = <String, _Session>{
      for (final session in connected) session.id: session,
    };
    final total = confirmed.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('向全部 $total 台已连接会话广播输入？'),
        content: Text(
          '键盘输入将同时写入共 $total 台已连接会话（含当前）。'
          '新连接、重连或新拆分窗格需重新开启广播。'
          '请确认没有正在执行的敏感命令，可随时从工具栏或紧凑栏直接停止广播。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('开始广播'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final current = <String, _Session>{
      for (final session in sessions)
        if (session.connected) session.id: session,
    };
    final unchanged =
        current.length == confirmed.length &&
        confirmed.entries.every((entry) {
          final live = current[entry.key];
          return live != null &&
              identical(live, entry.value) &&
              identical(live.terminal, entry.value.terminal);
        });
    if (!unchanged) {
      message('已连接会话在确认期间发生变化，本次广播未开启；请重新确认。');
      return;
    }
    if (confirmed.length < 2) {
      message('已连接的会话不足，未开启广播。');
      return;
    }
    setState(() {
      broadcastScope = BroadcastScope.all;
      _broadcastTabId = null;
      _broadcastSessions
        ..clear()
        ..addAll(confirmed.keys);
    });
  }

  Future<void> _splitSession(String targetSessionId, Axis axis) =>
      _splitSessionAt(targetSessionId, edgeForAxis(axis));

  Future<void> _splitSessionAt(String targetSessionId, SplitEdge edge) async {
    final targetTab = _tabForSession(targetSessionId);
    if (targetTab == null) return;
    final inside = sessionIds(targetTab.root);
    final candidates = sessions
        .where((session) => !inside.contains(session.id))
        .toList();
    if (candidates.isEmpty) {
      message('没有其他已打开的会话。请先连接另一台主机，或把另一个标签拖到当前窗格边缘。');
      return;
    }
    final horizontal = edge == SplitEdge.left || edge == SplitEdge.right;
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(horizontal ? '左右双分屏' : '上下双分屏'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final session in candidates)
                ListTile(
                  leading: Icon(
                    session.connected ? Icons.dns_outlined : Icons.link_off,
                    size: 18,
                  ),
                  title: Text(
                    '${session.username}@${session.host}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(session.connected ? '已连接' : '已断开（可查看保留输出）'),
                  onTap: () => Navigator.pop(context, session.id),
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
    if (chosen == null || !mounted) return;
    _moveSessionToSplit(chosen, targetSessionId, edge);
  }

  Future<void> _splitFour(WorkspaceTab tab) async {
    final inside = sessionIdsOrdered(tab.root);
    if (inside.length >= 4) {
      message('当前标签已有 4 个窗格。');
      return;
    }
    final need = 4 - inside.length;
    final candidates = sessions
        .where((session) => !inside.contains(session.id))
        .toList();
    if (candidates.length < need) {
      message('四宫格需要 4 个已打开会话，当前还缺 $need 个。请先打开更多连接。');
      return;
    }
    final chosen = await _pickSessions(candidates, need);
    if (chosen == null || !mounted) return;
    final activeId = tab.activeSessionId;
    setState(() {
      for (final id in chosen) {
        _detachSession(id);
      }
      final existing = sessionIdsOrdered(tab.root);
      final ordered = <String>[
        if (existing.contains(activeId)) activeId,
        ...existing.where((id) => id != activeId),
        ...chosen,
      ].take(4).toList();
      tab.root = fourPane(ordered);
      tab.activeSessionId = ordered.first;
      selected = tabs.indexOf(tab);
    });
    _scheduleLayoutSave();
  }

  Future<List<String>?> _pickSessions(List<_Session> candidates, int need) {
    final selected = <String>{};
    return showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('四宫格分屏'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('还需选择 $need 个已打开会话，确认后将移动到当前标签。'),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final session in candidates)
                        CheckboxListTile(
                          value: selected.contains(session.id),
                          onChanged:
                              !selected.contains(session.id) &&
                                  selected.length >= need
                              ? null
                              : (value) => update(() {
                                  if (value == true) {
                                    selected.add(session.id);
                                  } else {
                                    selected.remove(session.id);
                                  }
                                }),
                          secondary: Icon(
                            session.connected
                                ? Icons.dns_outlined
                                : Icons.link_off,
                            size: 18,
                          ),
                          title: Text(
                            '${session.username}@${session.host}',
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            session.connected ? '已连接' : '已断开（可查看保留输出）',
                          ),
                        ),
                    ],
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
            FilledButton(
              onPressed: selected.length == need
                  ? () => Navigator.pop(context, selected.toList())
                  : null,
              child: const Text('创建四宫格'),
            ),
          ],
        ),
      ),
    );
  }

  void _detachSession(String id) {
    final source = _tabForSession(id);
    if (source == null) return;
    final remaining = removeSession(source.root, id);
    if (remaining == null) {
      tabs.remove(source);
      return;
    }
    source.root = remaining;
    if (source.activeSessionId == id) {
      source.activeSessionId = firstSession(remaining)!;
    }
  }

  Widget _menuRow(IconData icon, String label, {Widget? trailing}) => Row(
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: 10),
      Expanded(child: Text(label)),
      ?trailing,
    ],
  );

  RelativeRect _menuPosition(Offset origin) {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final size = overlay?.size ?? MediaQuery.sizeOf(context);
    const menuWidth = 220.0, menuHeight = 340.0;
    final dx = origin.dx.clamp(
      8.0,
      (size.width - menuWidth).clamp(8.0, size.width),
    );
    final dy = origin.dy.clamp(
      8.0,
      (size.height - menuHeight).clamp(8.0, size.height),
    );
    return RelativeRect.fromLTRB(dx, dy, size.width - dx, size.height - dy);
  }

  Future<void> _showTabMenu(WorkspaceTab tab, Offset position) async {
    final index = tabs.indexOf(tab);
    if (index < 0) return;
    if (selected != index) setState(() => selected = index);
    final paneCount = sessionIds(tab.root).length;
    final choice = await showMenu<String>(
      context: context,
      position: _menuPosition(position),
      items: [
        PopupMenuItem(
          value: 'rename',
          child: _menuRow(Icons.edit_outlined, '重命名标签'),
        ),
        PopupMenuItem(
          value: 'locate',
          child: _menuRow(Icons.my_location, '定位当前连接'),
        ),
        if (Platform.isMacOS || Platform.isWindows || Platform.isLinux)
          PopupMenuItem(
            value: 'detach',
            child: _menuRow(Icons.open_in_new, '在新窗口打开'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'split',
          child: _menuRow(
            Icons.call_split,
            '分屏',
            trailing: const Icon(Icons.chevron_right, size: 18),
          ),
        ),
        if (paneCount > 1)
          PopupMenuItem(
            value: 'unsplit',
            child: _menuRow(Icons.close_fullscreen, '拆回当前窗格（移到新标签）'),
          ),
        if (paneCount > 1)
          PopupMenuItem(
            value: 'unsplit-all',
            child: _menuRow(Icons.dashboard_customize_outlined, '拆分所有窗格为标签'),
          ),
        if (paneCount > 1)
          PopupMenuItem(
            value: 'close-pane',
            child: _menuRow(Icons.grid_off_outlined, '关闭当前窗格'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'close', child: _menuRow(Icons.close, '关闭标签')),
        if (tabs.length > 1)
          PopupMenuItem(
            value: 'close-others',
            child: _menuRow(Icons.tab_unselected, '关闭其他标签'),
          ),
        PopupMenuItem(value: 'new', child: _menuRow(Icons.add, '新建连接')),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'rename') {
      await _renameTab(tab);
    } else if (choice == 'detach') {
      await _detachToWindow(tab.activeSessionId);
    } else if (choice == 'locate') {
      final hostId = _sessionById(tab.activeSessionId)?.hostId ?? '';
      if (hostId.isEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('临时终端没有对应的主机记录')));
        return;
      }
      setState(() {
        focusMode = false;
        showIdentities = false;
        sidebarCollapsed = false;
      });
      // On phones the host tree lives in the drawer. Open it first, then locate
      // once the list is mounted instead of silently doing nothing.
      if (hostPanelKey.currentState == null) {
        scaffoldKey.currentState?.openDrawer();
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
      }
      await hostPanelKey.currentState?.locateHost(hostId);
    } else if (choice == 'split') {
      await _showSplitMenu(tab, position);
    } else if (choice == 'unsplit') {
      _splitBack(tab.activeSessionId);
    } else if (choice == 'unsplit-all') {
      _unsplitAll(tab);
    } else if (choice == 'close-pane') {
      await _closePane(tab.activeSessionId);
    } else if (choice == 'close') {
      await closeTab(tab);
    } else if (choice == 'close-left') {
      await _closeTabs(tabs.sublist(0, tabs.indexOf(tab)));
    } else if (choice == 'close-right') {
      await _closeTabs(tabs.sublist(tabs.indexOf(tab) + 1));
    } else if (choice == 'close-others') {
      await _closeOtherTabs(tab);
    } else if (choice == 'close-disconnected') {
      await _closeTabs(
        tabs
            .where(
              (item) =>
                  sessionIds(item.root)
                      .every((id) => _sessionById(id)?.connected != true),
            )
            .toList(),
      );
    } else if (choice == 'new') {
      await connect();
    }
  }

  Future<void> _showSplitMenu(WorkspaceTab tab, Offset position) async {
    final choice = await showMenu<String>(
      context: context,
      position: _menuPosition(position + const Offset(200, 24)),
      items: [
        PopupMenuItem(
          value: 'horizontal',
          child: _menuRow(Icons.vertical_split, '左右双分屏'),
        ),
        PopupMenuItem(
          value: 'vertical',
          child: _menuRow(Icons.horizontal_split, '上下双分屏'),
        ),
        PopupMenuItem(value: 'grid', child: _menuRow(Icons.grid_view, '四宫格分屏')),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'grid') {
      await _splitFour(tab);
      return;
    }
    await _splitSessionAt(
      tab.activeSessionId,
      choice == 'horizontal' ? SplitEdge.right : SplitEdge.bottom,
    );
  }

  Future<void> _closeTabs(List<WorkspaceTab> doomedTabs) async {
    if (doomedTabs.isEmpty) return;
    final ids = doomedTabs.expand((tab) => sessionIds(tab.root)).toSet();
    final doomed = ids.map(_sessionById).whereType<_Session>().toList();
    final connected = doomed.where((session) => session.connected).length;
    if (connected > 0) {
      final close = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('关闭 ${doomedTabs.length} 个标签并断开 $connected 个会话？'),
          content: const Text('这些标签中的窗格、文件传输和转发将结束。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('断开'),
            ),
          ],
        ),
      );
      if (close != true || !mounted) return;
    }
    final selectedId = _activeTabIndex >= 0 ? tabs[selected].id : null;
    setState(() {
      tabs.removeWhere(doomedTabs.contains);
      sessions.removeWhere((session) => ids.contains(session.id));
      if (tabs.isEmpty) {
        selected = -1;
      } else {
        final index = selectedId == null
            ? -1
            : tabs.indexWhere((tab) => tab.id == selectedId);
        selected = index >= 0 ? index : 0;
      }
    });
    _scheduleLayoutSave();
    await _disposeSessions(doomed);
  }

  Future<void> _closeOtherTabs(WorkspaceTab keep) async {
    final others = tabs.where((tab) => tab.id != keep.id).toList();
    if (others.isEmpty) return;
    final ids = others.expand((tab) => sessionIds(tab.root)).toSet();
    final doomed = ids.map(_sessionById).whereType<_Session>().toList();
    final connected = doomed.where((session) => session.connected).length;
    if (connected > 0) {
      final close = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('断开其他标签中的 $connected 个会话？'),
          content: const Text('当前标签将保留，其余标签及其 SSH 会话会被断开。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('断开'),
            ),
          ],
        ),
      );
      if (close != true || !mounted) return;
    }
    setState(() {
      tabs.removeWhere((tab) => tab.id != keep.id);
      sessions.removeWhere((session) => ids.contains(session.id));
      selected = tabs.indexOf(keep);
    });
    _scheduleLayoutSave();
    await _disposeSessions(doomed);
  }

  Future<void> _disposeSessions(Iterable<_Session> doomed) async {
    for (final session in doomed) {
      await session.terminal.close();
      discardFilePaneState(session.id);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => session.terminal.dispose(),
      );
    }
  }

  Future<void> _renameTab(WorkspaceTab tab) async {
    final controller = TextEditingController(
      text: tab.customName ?? _tabTitle(tab),
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名标签'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '标签名称',
            helperText: '留空恢复为当前主机名',
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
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
    if (name == null || !mounted) return;
    setState(() {
      final value = name.trim();
      tab.customName = value.isEmpty ? null : value;
    });
    _scheduleLayoutSave();
  }

  Future<void> showKnownHosts() async {
    try {
      final entries = await trust.read();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: const Text('已信任的服务器'),
            content: SizedBox(
              width: 560,
              child: entries.isEmpty
                  ? const Text('连接并验证服务器后，其指纹将保存在这里。')
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final entry in entries.entries)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(entry.key),
                              subtitle: SelectableText(
                                entry.value,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: IconButton(
                                tooltip: '忘记指纹',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  final allow = await showDialog<bool>(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                      title: const Text('忘记此服务器指纹？'),
                                      content: const Text(
                                        '仅在已核实服务器身份变化时操作。下次连接需要重新验证。',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context, false),
                                          child: const Text('取消'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(context, true),
                                          child: const Text('忘记'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (allow != true) return;
                                  try {
                                    await trust.forget(entry.key);
                                    if (context.mounted) {
                                      update(() => entries.remove(entry.key));
                                    }
                                  } catch (e) {
                                    message('钥匙串操作失败：${userFacingError(e)}');
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('完成'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      message('无法读取钥匙串：${userFacingError(e)}');
    }
  }

  PopupMenuItem<String> popupItem(String value, IconData icon, String label) =>
      PopupMenuItem<String>(
        value: value,
        child: Row(
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 10),
            Text(label),
          ],
        ),
      );

  Future<void> sidebarAction(String action, bool drawer) async {
    if (drawer) scaffoldKey.currentState?.closeDrawer();
    switch (action) {
      case 'snippets':
        if (hostStore is SnippetStore) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => SnippetsDialog(
              store: hostStore as SnippetStore,
              allowInsert: false,
            ),
          );
        }
      case 'auto-sync':
        if (hostStore is SyncStore) {
          final profile = await (hostStore as SyncStore).syncSettings();
          if (!profile.configured || !profile.initialized) {
            message('请先在 设置 → 同步 → GitHub 同步设置 中完成初始化。');
            return;
          }
          try {
            await syncAutomation.setEnabled(!syncAutomation.enabled);
          } catch (e) {
            message('无法保存自动同步设置：${userFacingError(e)}');
            return;
          }
          _restartAutoSync();
          message(syncAutomation.enabled ? '已启用自动同步' : '已关闭自动同步');
        }
      case 'sync':
        await _openSyncSettings();
      case 'proxy':
        if (hostStore is ConnectionProxyStore) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) =>
                ProxyDialog(store: hostStore as ConnectionProxyStore),
          );
        }
      case 'vault':
        if (hostStore is VaultMaintenance) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => VaultSettings(store: hostStore as VaultMaintenance),
          );
          if (mounted) await _refreshHostState();
        }
      case 'known':
        await showKnownHosts();
      case 'sessions':
        await showSessionPicker();
      case 'history':
        await showDialog<void>(
          context: context,
          builder: (_) => CommandHistoryDialog(history: commandHistory),
        );
      case 'update':
        await _checkUpdates();
      case 'temporary':
        await connect(null, null, _ConnectIntent.temporary);
      case 'lock':
        widget.onLock?.call();
      case 'focus':
        if (mounted) setState(() => focusMode = !focusMode);
      case 'new-window':
        final opened = await WindowBridge.openNewWindow();
        if (!opened && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('当前设备不支持新建窗口')));
        }
    }
  }

  List<SettingsSection> _settingsSections() => [
    SettingsSection(
      title: '常规',
      icon: Icons.tune,
      entries: [
        SettingsEntry(
          action: 'appearance',
          title: '终端外观',
          subtitle: '配色、字体、字号与选中即复制',
          icon: Icons.palette_outlined,
        ),
        SettingsEntry(
          action: 'plugins',
          title: '插件设置',
          subtitle: 'JSON、IP 查询、文件预览、补全、通知与输入',
          icon: Icons.extension_outlined,
        ),
        SettingsEntry(
          action: 'focus',
          title: focusMode ? '退出聚焦模式' : '聚焦模式',
          subtitle: '隐藏侧栏，仅显示终端',
          icon: focusMode ? Icons.fullscreen_exit : Icons.fullscreen,
        ),
        SettingsEntry(action: 'sessions', title: '已打开终端', icon: Icons.list_alt),
        SettingsEntry(action: 'history', title: '命令历史', icon: Icons.history),
        if (Platform.isMacOS || Platform.isWindows || Platform.isLinux)
          SettingsEntry(
            action: 'mcp',
            title: 'MCP 服务',
            subtitle: '外部 AI 接入、当前窗口与后台终端接管',
            icon: Icons.hub_outlined,
          ),
      ],
    ),
    SettingsSection(
      title: '快捷键',
      icon: Icons.keyboard_outlined,
      entries: [
        SettingsEntry(
          action: 'shortcuts',
          title: '快捷键',
          subtitle: '录制、禁用或恢复连接与标签快捷键',
          icon: Icons.keyboard_outlined,
        ),
      ],
    ),
    SettingsSection(
      title: '工作区',
      icon: Icons.dashboard_customize_outlined,
      entries: [
        SettingsEntry(
          action: 'workspace',
          title: '工作区偏好',
          subtitle: '标签密度、收藏栏、启动恢复与标签定位',
          icon: Icons.dashboard_customize_outlined,
        ),
        if (Theme.of(context).platform == TargetPlatform.iOS &&
            MediaQuery.sizeOf(context).shortestSide >= 600)
          SettingsEntry(
            action: 'new-window',
            title: '新建窗口',
            subtitle: '在独立窗口中打开另一个工作区',
            icon: Icons.open_in_new,
            closeOnAction: true,
          ),
      ],
    ),
    SettingsSection(
      title: '连接与文件',
      icon: Icons.link,
      entries: [
        if (hostStore is ConnectionProxyStore)
          SettingsEntry(
            action: 'proxy',
            title: '连接代理',
            subtitle: '命名 HTTP CONNECT / SOCKS5 代理',
            icon: Icons.route_outlined,
          ),
        SettingsEntry(
          action: 'known',
          title: '服务器指纹',
          icon: Icons.verified_user_outlined,
        ),
        if (hostStore is SnippetStore)
          SettingsEntry(action: 'snippets', title: '命令片段', icon: Icons.code),
        SettingsEntry(action: 'temporary', title: '临时终端', icon: Icons.bolt),
      ],
    ),
    if (hostStore is SyncStore)
      SettingsSection(
        title: '同步',
        icon: Icons.sync,
        entries: [
          SettingsEntry(
            action: 'sync',
            title: 'GitHub 同步设置',
            subtitle: '仓库、令牌、恢复码与冲突审阅',
            icon: Icons.sync,
          ),
        ],
      ),
    if (hostStore is VaultMaintenance || widget.onLock != null)
      SettingsSection(
        title: '安全',
        icon: Icons.security,
        entries: [
          if (hostStore is VaultMaintenance)
            SettingsEntry(
              action: 'vault',
              title: '保险库与备份',
              subtitle: '修改主密码、导出与恢复备份',
              icon: Icons.security_outlined,
            ),
          if (widget.onLock != null)
            SettingsEntry(
              action: 'lock',
              title: '锁定保险库',
              icon: Icons.lock_outline,
              closeOnAction: true,
            ),
        ],
      ),
    if (supportsUpdateChecks)
      SettingsSection(
        title: '更新',
        icon: Icons.system_update,
        entries: [
          SettingsEntry(
            action: 'update',
            title: '检查更新',
            subtitle: 'GitHub Release',
            icon: Icons.system_update,
          ),
        ],
      ),
  ];

  Future<void> _openSettings(bool drawer, {String? section}) async {
    if (drawer) {
      scaffoldKey.currentState?.closeDrawer();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppSettingsDialog(
        sections: _settingsSections(),
        autoSyncEnabled: syncAutomation.enabled,
        showAutoSync: hostStore is SyncStore,
        version: '$appVersion ($appBuild)',
        initialSection: section,
        onAutoSyncChanged: (enabled) async {
          if (hostStore is! SyncStore) return false;
          final profile = await (hostStore as SyncStore).syncSettings();
          if (!profile.configured || !profile.initialized) {
            message('请先在 设置 → 同步 → GitHub 同步设置 中完成初始化。');
            return false;
          }
          try {
            await syncAutomation.setEnabled(enabled);
          } catch (e) {
            message('无法保存自动同步设置：${userFacingError(e)}');
            return false;
          }
          _restartAutoSync();
          return true;
        },
        onAction: (action) async {
          if (action == 'appearance') {
            await showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) =>
                  TerminalAppearanceDialog(store: terminalAppearance),
            );
          } else if (action == 'plugins') {
            await showDialog<void>(
              context: context,
              builder: (_) => const PluginSettingsDialog(),
            );
          } else if (action == 'shortcuts') {
            await showDialog<void>(
              context: context,
              builder: (_) => const ShortcutSettingsDialog(),
            );
          } else if (action == 'workspace') {
            await showDialog<void>(
              context: context,
              builder: (_) => const WorkspaceSettingsDialog(),
            );
            if (mounted) setState(() {});
          } else if (action == 'mcp') {
            await _showMcpInfoDialog();
          } else {
            await sidebarAction(action, false);
          }
        },
      ),
    );
  }

  Widget _favoriteMenu() => PopupMenuButton<String>(
    key: const ValueKey('favorites-menu'),
    tooltip: '收藏连接',
    enabled: !connecting,
    padding: EdgeInsets.zero,
    iconSize: 18,
    style: IconButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      fixedSize: const Size(32, 32),
    ),
    icon: const Icon(Icons.star_outline, size: 18),
    onSelected: (id) {
      for (final host in _favoriteHosts) {
        if (host.id == id) {
          connect(host);
          return;
        }
      }
    },
    itemBuilder: (_) => [
      for (var index = 0; index < _favoriteHosts.length; index++)
        PopupMenuItem(
          value: _favoriteHosts[index].id,
          child: Row(
            children: [
              const Icon(Icons.star, size: 14),
              const SizedBox(width: 8),
              Text(_favoriteHosts[index].name),
              const Spacer(),
              if (index < 9)
                Text(
                  Platform.isMacOS
                      ? '⌘${index + 1}'
                      : 'Ctrl+Shift+${index + 1}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
            ],
          ),
        ),
    ],
  );

  Rect? _syncButtonAnchor() {
    final render = _syncButtonAnchorKey.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return null;
    return render.localToGlobal(Offset.zero) & render.size;
  }

  Future<void> _openSyncStatus() async {
    if (hostStore is! SyncStore) return;
    final store = hostStore as SyncStore;
    _syncPopoverVisible = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.28),
        builder: (_) => SyncStatusPopover(
          store: store,
          initialProfile: _syncProfile,
          initialConflicts: _syncConflicts,
          autoSyncEnabled: syncAutomation.enabled,
          autoSyncIntervalMinutes: syncAutomation.intervalMinutes,
          anchorRect: _syncButtonAnchor(),
          runState: _syncRunState,
          onRunSync: () => _runSyncTask(notifyWhenHidden: true),
          onDataChanged: () async {
            if (mounted) await _refreshHostState();
          },
          onStatusChanged: (profile, conflicts) {
            if (!mounted) return;
            setState(() {
              _syncProfile = profile;
              _syncConflicts = conflicts;
            });
          },
          onOpenSettings: () => unawaited(_openSettings(false, section: '同步')),
        ),
      );
    } finally {
      _syncPopoverVisible = false;
    }
    if (mounted) unawaited(_refreshSyncStatus());
  }

  Future<void> _openSyncSettings() async {
    if (hostStore is! SyncStore) return;
    _syncDialogVisible = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SyncDialog(
          store: hostStore as SyncStore,
          runState: _syncRunState,
          onRunSync: () => _runSyncTask(notifyWhenHidden: true),
        ),
      );
    } finally {
      _syncDialogVisible = false;
    }
    if (!mounted) return;
    await _refreshHostState();
  }

  IconData _syncStatusIcon(SyncStatusSummary status) => switch (status.state) {
    SyncAvailability.ready => Icons.cloud_done_outlined,
    SyncAvailability.pending => Icons.cloud_sync_outlined,
    SyncAvailability.conflicts => Icons.priority_high,
    _ => Icons.cloud_off_outlined,
  };

  Widget _syncSidebarButton() {
    final status = summarizeSyncStatus(_syncProfile, _syncConflicts);
    final colors = Theme.of(context).colorScheme;
    final error = status.state == SyncAvailability.conflicts;
    final attention =
        error ||
        status.state == SyncAvailability.pending ||
        status.state == SyncAvailability.missingToken ||
        status.state == SyncAvailability.needsRecovery;
    final dotColor = error
        ? colors.error
        : status.state == SyncAvailability.pending
        ? colors.tertiary
        : colors.secondary;
    final syncing = _syncRunState.value.running;
    return KeyedSubtree(
      key: _syncButtonAnchorKey,
      child: IconButton(
        key: const ValueKey('sidebar-sync-button'),
        tooltip: syncing ? '正在后台同步… · 查看同步状态' : '${status.label} · 查看同步状态',
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        icon: syncing
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    _syncStatusIcon(status),
                    size: 18,
                    color: error ? colors.error : null,
                  ),
                  if (attention)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.surface, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
        onPressed: () => unawaited(_openSyncStatus()),
      ),
    );
  }

  Widget _sessionOverflowMenu() {
    return PopupMenuButton<String>(
      key: const ValueKey('session-overflow-menu'),
      tooltip: '更多入口',
      padding: EdgeInsets.zero,
      iconSize: 18,
      style: IconButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
      ),
      onSelected: (value) {
        final host = _favoriteHosts.where((h) => h.id == value).firstOrNull;
        if (host != null) unawaited(connect(host));
      },
      itemBuilder: (_) => [
        for (final host in _favoriteHosts)
          PopupMenuItem(
            value: host.id,
            child: Row(
              children: [
                const Icon(Icons.star, size: 14),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(host.name, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
      ],
      child: const SizedBox(
        width: 34,
        height: 34,
        child: Icon(Icons.more_horiz, size: 19),
      ),
    );
  }

  Widget _collapsedSidebar() => Container(
    width: 48,
    decoration: BoxDecoration(
      border: Border(
        right: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: Column(
      children: [
        if (Platform.isMacOS)
          const MacWindowDragArea(child: SizedBox(height: 28, width: 48)),
        if (Platform.isWindows)
          const DragToMoveArea(child: SizedBox(height: 24, width: 48)),
        const SizedBox(height: 8),
        IconButton(
          tooltip: '展开主机列表',
          icon: const Icon(Icons.chevron_right, size: 20),
          onPressed: () => setState(() => sidebarCollapsed = false),
        ),
        IconButton(
          tooltip: '新建连接',
          icon: const Icon(Icons.add, size: 20),
          onPressed: connecting ? null : connect,
        ),
        const Spacer(),
        if (hostStore is SyncStore) _syncSidebarButton(),
        IconButton(
          key: const ValueKey('sidebar-settings-button'),
          tooltip: '设置',
          icon: const Icon(Icons.tune, size: 18),
          onPressed: () => _openSettings(false),
        ),
        if (widget.onLock != null)
          IconButton(
            tooltip: '锁定保险库',
            icon: const Icon(Icons.lock_outline, size: 18),
            onPressed: widget.onLock,
          ),
        const SizedBox(height: 8),
      ],
    ),
  );

  Widget _sidebarResizeHandle() => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) => setState(() {
        sidebarWidth = (sidebarWidth + details.delta.dx).clamp(200, 480);
      }),
      child: SizedBox(
        width: 6,
        child: Center(
          child: Container(
            width: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
    ),
  );

  Widget sidebar({bool drawer = false, double width = 272}) => SizedBox(
    width: width,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (Platform.isMacOS && !drawer)
              const MacWindowDragArea(child: SizedBox(height: 28)),
            if (Platform.isWindows && !drawer)
              const DragToMoveArea(child: SizedBox(height: 24)),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 2, 4),
              child: Row(
                children: [
                  const Icon(Icons.terminal, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'W Term',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!drawer)
                    IconButton(
                      tooltip: '收起主机列表',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      icon: const Icon(Icons.chevron_left, size: 19),
                      onPressed: () => setState(() => sidebarCollapsed = true),
                    ),
                ],
              ),
            ),
            if (hostStore is IdentityStore)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment(value: false, label: Text('主机')),
                    ButtonSegment(value: true, label: Text('身份 / 密钥')),
                  ],
                  selected: {showIdentities},
                  onSelectionChanged: (v) =>
                      setState(() => showIdentities = v.first),
                ),
              ),
            Expanded(
              child: showIdentities && hostStore is IdentityStore
                  ? IdentitiesPane(
                      key: ValueKey(identitiesEpoch),
                      store: hostStore as IdentityStore,
                    )
                  : HostsPage(
                      key: hostPanelKey,
                      expansion: _folderExpansion,
                      onChanged: _refreshHostSummaries,
                      store: hostStore,
                      embedded: true,
                      onConnect: (profile) {
                        if (drawer) scaffoldKey.currentState?.closeDrawer();
                        connect(profile);
                      },
                      onBatchConnect: (profiles) {
                        if (drawer) scaffoldKey.currentState?.closeDrawer();
                        unawaited(_queueBatchConnections(profiles));
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 2, 0),
              child: Row(
                children: [
                  const AppVersionLabel(),
                  const Spacer(),
                  if (hostStore is SyncStore) _syncSidebarButton(),
                  IconButton(
                    key: const ValueKey('sidebar-settings-button'),
                    tooltip: '设置',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    icon: const Icon(Icons.tune, size: 17),
                    onPressed: () => _openSettings(drawer),
                  ),
                  if (widget.onLock != null)
                    IconButton(
                      tooltip: '锁定保险库',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      icon: const Icon(Icons.lock_outline, size: 17),
                      onPressed: () {
                        if (drawer) scaffoldKey.currentState?.closeDrawer();
                        widget.onLock?.call();
                      },
                    ),
                ],
              ),
            ),
          ],
        );
        return constraints.maxHeight < 480
            ? SingleChildScrollView(
                child: SizedBox(height: 600, child: content),
              )
            : content;
      },
    ),
  );

  Widget _tabItem(WorkspaceTab tab, int index, bool wide) {
    final count = sessionIds(tab.root).length;
    final active = _sessionById(tab.activeSessionId);
    final isSelected = selected == index;
    final scheme = Theme.of(context).colorScheme;
    final stateLabel = active == null
        ? '无会话'
        : active.connected
        ? '已连接'
        : connecting
        ? '连接中'
        : '已断开，可重新连接';
    final draggable = MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Draggable<String>(
        data: tab.id,
        rootOverlay: true,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          elevation: 4,
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              _tabTitle(tab),
              style: TextStyle(fontSize: 12, color: scheme.onInverseSurface),
            ),
          ),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: (details) =>
              _showTabMenu(tab, details.globalPosition),
          onLongPressStart: Platform.isIOS || Platform.isAndroid
              ? (details) => _showTabMenu(tab, details.globalPosition)
              : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () {
              final now = DateTime.now();
              final previousAt = _lastTabTapAt;
              final doubleTap =
                  _lastTabTapId == tab.id &&
                  previousAt != null &&
                  now.difference(previousAt) < kDoubleTapTimeout;
              _lastTabTapId = tab.id;
              _lastTabTapAt = now;
              if (doubleTap) {
                _lastTabTapId = null;
                _lastTabTapAt = null;
                _renameTab(tab);
                return;
              }
              if (selected != index) {
                setState(() => selected = index);
              }
              if (pluginSettings.clickTabLocates &&
                  active?.hostId.isNotEmpty == true) {
                hostPanelKey.currentState?.locateHost(active!.hostId);
              }
              _scheduleLayoutSave();
            },
            child: Tooltip(
              message:
                  '${active?.username ?? ''}@${active?.host ?? ''}\n'
                  '$stateLabel\n拖动标签到窗格边缘分屏；双击重命名；右键或长按更多',
              child: Container(
                constraints: BoxConstraints(maxWidth: wide ? 150 : 120),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active?.connected == true)
                      Icon(Icons.circle, size: 6, color: scheme.primary)
                    else
                      Icon(
                        Icons.link_off,
                        size: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _tabTitle(tab),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: isSelected
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (count > 1) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(fontSize: 9),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      key: _tabItemKeys.putIfAbsent(tab.id, GlobalKey.new),
      padding: const EdgeInsets.fromLTRB(3, 3, 0, 3),
      child: DragTarget<String>(
        onWillAcceptWithDetails: (details) =>
            paneDragSessionId(details.data) != null || details.data != tab.id,
        onAcceptWithDetails: (details) =>
            _handleTabDrop(details.data, tab.activeSessionId, SplitEdge.right),
        builder: (context, candidate, rejected) => Material(
          color: candidate.isNotEmpty
              ? scheme.primary.withValues(alpha: .22)
              : isSelected
              ? scheme.primaryContainer
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: Tooltip(
                      message: '拖动排序',
                      child: SizedBox(
                        width: 18,
                        height: 32,
                        child: Center(
                          child: Icon(
                            Icons.drag_indicator,
                            size: 12,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: .55,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  draggable,
                  IconButton(
                    tooltip: '关闭标签',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints.tightFor(
                      width: wide ? 28 : 40,
                      height: wide ? 28 : 38,
                    ),
                    icon: const Icon(Icons.close, size: 14),
                    onPressed: () => closeTab(tab),
                  ),
                ],
              ),
              if (isSelected)
                Positioned(
                  left: 8,
                  right: 8,
                  top: 0,
                  height: 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabView(WorkspaceTab tab) => _TabView(
    key: ValueKey('tabview-${tab.id}'),
    tab: tab,
    active: _activeTabIndex >= 0 && tabs[selected] == tab,
    sessions: sessions,
    snippets: hostStore is SnippetStore ? hostStore as SnippetStore : null,
    history: commandHistory,
    ruleStore: hostStore is ForwardRuleStore
        ? hostStore as ForwardRuleStore
        : null,
    historyStore: hostStore is AiHistoryStorage
        ? hostStore as AiHistoryStorage
        : null,
    broadcastScope: broadcastScope,
    broadcastSessions: {..._broadcastSessions},
    broadcastTabId: _broadcastTabId,
    onBroadcastChanged: (scope) =>
        unawaited(_setBroadcastScope(scope, tabId: tab.id)),
    onShortcut: _handleShortcut,
    onReconnect: _reconnectById,
    onActivate: (sessionId) {
      if (tab.activeSessionId != sessionId) {
        setState(() => tab.activeSessionId = sessionId);
        _scheduleLayoutSave();
      }
    },
    onSplit: _splitSession,
    onSplitBack: _splitBack,
    onClosePane: _closePane,
    onDropTab: _handleTabDrop,
    onLayoutCommitted: _scheduleLayoutSave,
    focusMode: focusMode,
    phone: _phone,
    landscapePhone: _landscapePhone,
    onExitFocus: () {
      if (mounted) setState(() => focusMode = false);
    },
    sidePanel: _sidePanelFor(tab.id),
  );

  bool _pointerOverTab(Offset position) {
    for (final key in _tabItemKeys.values) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(position)) return true;
    }
    return false;
  }

  void _tabStripDown(PointerDownEvent event) {
    if (event.buttons & kPrimaryButton == 0) return;
    if (_pointerOverTab(event.position)) {
      _lastEmptyTabTap = null;
      _lastEmptyTabPointer = null;
      _emptyTabPointer = null;
      _emptyTabStart = null;
      _emptyTabDragging = false;
      return;
    }
    if (Platform.isWindows) {
      _emptyTabPointer = event.pointer;
      _emptyTabStart = event.position;
      _emptyTabDragging = false;
      return;
    }
    if (!Platform.isMacOS) return;
    final now = DateTime.now();
    final previous = _lastEmptyTabTap;
    final pointer = _lastEmptyTabPointer;
    if (previous != null &&
        pointer != null &&
        now.difference(previous) < const Duration(milliseconds: 400) &&
        (event.position - pointer).distance < 8) {
      _lastEmptyTabTap = null;
      _lastEmptyTabPointer = null;
      unawaited(macToggleWindowZoom());
      return;
    }
    _lastEmptyTabTap = now;
    _lastEmptyTabPointer = event.position;
    unawaited(beginNativeWindowDrag());
  }

  void _tabStripMove(PointerMoveEvent event) {
    if (!Platform.isWindows || event.pointer != _emptyTabPointer) return;
    final start = _emptyTabStart;
    if (start == null || _emptyTabDragging) return;
    if ((event.position - start).distance < 4) return;
    _emptyTabDragging = true;
    _lastEmptyTabTap = null;
    _lastEmptyTabPointer = null;
    unawaited(windowManager.startDragging().catchError((Object _) {}));
  }

  void _tabStripUp(PointerUpEvent event) {
    if (!Platform.isWindows || event.pointer != _emptyTabPointer) return;
    final start = _emptyTabStart;
    final dragging = _emptyTabDragging;
    _emptyTabPointer = null;
    _emptyTabStart = null;
    _emptyTabDragging = false;
    if (start == null || dragging) return;
    final now = DateTime.now();
    final previous = _lastEmptyTabTap;
    final pointer = _lastEmptyTabPointer;
    if (previous != null &&
        pointer != null &&
        now.difference(previous) < kDoubleTapTimeout &&
        (event.position - pointer).distance < 8) {
      _lastEmptyTabTap = null;
      _lastEmptyTabPointer = null;
      unawaited(macToggleWindowZoom());
      return;
    }
    _lastEmptyTabTap = now;
    _lastEmptyTabPointer = event.position;
  }

  void _tabStripCancel(PointerCancelEvent event) {
    if (event.pointer != _emptyTabPointer) return;
    _emptyTabPointer = null;
    _emptyTabStart = null;
    _emptyTabDragging = false;
  }

  List<Widget> _panelQuickButtons() {
    final tab = selected >= 0 && selected < tabs.length ? tabs[selected] : null;
    if (tab == null) return const [];
    final active =
        _sessionById(tab.activeSessionId) ??
        _sessionById(firstSession(tab.root) ?? '');
    if (active == null || active.terminal.isLocal) return const [];
    return [
      if (Platform.isMacOS || Platform.isWindows || Platform.isLinux)
        ListenableBuilder(
          listenable: mcpServer,
          builder: (context, _) {
            final count = _mcpBackgroundSessions.length;
            if (!mcpServer.running && count == 0) {
              return const SizedBox.shrink();
            }
            return IconButton(
              key: const ValueKey('top-mcp-background-button'),
              tooltip: 'MCP 后台终端${count > 0 ? '（$count）' : ''}',
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              icon: Badge.count(
                count: count,
                isLabelVisible: count > 0,
                child: const Icon(Icons.smart_toy_outlined, size: 18),
              ),
              onPressed: () => unawaited(_openMcpBackgroundDialog()),
            );
          },
        ),
    ];
  }

  Widget sessionBar(bool wide) => LayoutBuilder(
    builder: (context, constraints) {
      final tight = constraints.maxWidth < 430;
      final showFavorites =
          _favoriteHosts.isNotEmpty && pluginSettings.showFavoritesBar;
      return SizedBox(
        key: const ValueKey('session-bar'),
        // Landscape phones keep a 38-high first row and leave 44 for the pane
        // second row, unless the compact tab preference asks for less.
        height: pluginSettings.compactTabs
            ? (wide
                  ? (Platform.isWindows ? 32 : 30)
                  : (_landscapePhone ? 30 : 38))
            : (wide ? 36 : (_landscapePhone ? 38 : 44)),
        child: Row(
          children: [
            if (Platform.isMacOS && !focusMode && (sidebarCollapsed || !wide))
              SizedBox(width: sidebarCollapsed && wide ? 32 : 76),
            if (!wide)
              IconButton(
                tooltip: '主机管理',
                icon: const Icon(Icons.menu, size: 20),
                onPressed: () => scaffoldKey.currentState?.openDrawer(),
              ),
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: _tabStripDown,
                onPointerMove: _tabStripMove,
                onPointerUp: _tabStripUp,
                onPointerCancel: _tabStripCancel,
                child: tabs.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14),
                        child: Text('工作区', style: TextStyle(fontSize: 12)),
                      )
                    : ReorderableListView.builder(
                        scrollDirection: Axis.horizontal,
                        buildDefaultDragHandles: false,
                        itemCount: tabs.length,
                        onReorderItem: _reorderTab,
                        itemBuilder: (context, index) =>
                            _tabItem(tabs[index], index, wide),
                      ),
              ),
            ),
            const TransferStatusButton(),
            ..._panelQuickButtons(),
            if (tight) ...[
              if (showFavorites) _sessionOverflowMenu(),
            ] else ...[
              if (showFavorites) _favoriteMenu(),
            ],
            IconButton(
              tooltip: focusMode ? '退出聚焦模式' : '进入聚焦模式',
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              icon: Icon(
                focusMode ? Icons.fullscreen_exit : Icons.fullscreen,
                size: 19,
              ),
              onPressed: () => setState(() => focusMode = !focusMode),
            ),
            IconButton(
              tooltip: '新建连接',
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              icon: const Icon(Icons.add, size: 19),
              onPressed: connecting ? null : connect,
            ),
            if (Platform.isWindows)
              _WindowCaptionControls(
                onClose: () => unawaited(_confirmWindowClose()),
              ),
          ],
        ),
      );
    },
  );
  Future<void> _homeImport(bool config) async {
    final panel = hostPanelKey.currentState;
    if (panel == null) {
      scaffoldKey.currentState?.openDrawer();
      message('已打开主机列表，请使用顶部导入按钮');
      return;
    }
    if (config) {
      await panel.importConfig();
    } else {
      await panel.importCsv();
    }
    _refreshHostSummaries();
  }

  Widget emptyState() {
    if (_homeHostsLoading && _homeHosts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_homeHostsError != null && _homeHosts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 40),
              const SizedBox(height: 12),
              const Text(
                '无法读取主机配置',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                _homeHostsError!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _homeHostsLoading = true;
                    _homeHostsError = null;
                  });
                  unawaited(_loadHomeHosts());
                },
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final sortedHosts = [..._homeHosts]
      ..sort((a, b) {
        final favorite = (b.favorite ? 1 : 0) - (a.favorite ? 1 : 0);
        return favorite != 0
            ? favorite
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final homeHosts = sortedHosts.take(6).toList();
    final byId = {for (final host in _homeHosts) host.id: host};
    final recentHosts = [
      for (final entry in _recentHosts)
        if (byId[entry.hostId] != null) byId[entry.hostId]!,
    ].take(5).toList();
    final shownHosts = recentHosts.isNotEmpty ? recentHosts : homeHosts;
    final narrow = !_wideLayout;
    void temporary() =>
        unawaited(connect(null, null, _ConnectIntent.temporary));
    final actions = <Widget>[
      FilledButton.icon(
        onPressed: connecting ? null : connect,
        icon: const Icon(Icons.add),
        label: const Text('新建 SSH 连接'),
      ),
      if (homeHosts.isNotEmpty && narrow)
        OutlinedButton.icon(
          onPressed: connecting
              ? null
              : () => scaffoldKey.currentState?.openDrawer(),
          icon: const Icon(Icons.dns_outlined),
          label: const Text('选择已有主机'),
        ),
      OutlinedButton.icon(
        onPressed: connecting ? null : temporary,
        icon: const Icon(Icons.bolt),
        label: const Text('临时连接'),
      ),
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.terminal_rounded,
                size: 38,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                _homeHosts.isEmpty ? '连接你的第一台服务器' : '连接到主机',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _homeHosts.isEmpty
                    ? '保存主机后会显示在这里；也可以直接新建临时连接。'
                    : '选择已保存的主机，或新建一个连接。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: actions,
              ),
              if (shownHosts.isNotEmpty) ...[
                const SizedBox(height: 20),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Text(
                              recentHosts.isNotEmpty ? '最近使用' : '已保存主机',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            if (recentHosts.isNotEmpty)
                              TextButton(
                                onPressed: _clearRecentHosts,
                                child: const Text('清除最近使用'),
                              ),
                          ],
                        ),
                      ),
                      for (final host in shownHosts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Material(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerLow,
                            borderRadius: BorderRadius.circular(10),
                            child: ListTile(
                              dense: true,
                              minTileHeight: 42,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              leading: Icon(
                                host.favorite
                                    ? Icons.star_rounded
                                    : Icons.dns_outlined,
                                size: 18,
                                color: host.favorite
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                              title: Text(
                                host.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                              subtitle: Text(
                                '${host.username}@${host.host}'
                                '${host.port == 22 ? '' : ':${host.port}'}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: IconButton(
                                tooltip: '连接 ${host.name}',
                                icon: const Icon(Icons.play_arrow_rounded),
                                onPressed: connecting
                                    ? null
                                    : () => connect(host),
                              ),
                              onTap: connecting ? null : () => connect(host),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (_homeHosts.isEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => _homeImport(false),
                      icon: const Icon(Icons.upload_file_outlined, size: 16),
                      label: const Text('导入主机'),
                    ),
                    TextButton.icon(
                      onPressed: () => _homeImport(true),
                      icon: const Icon(Icons.file_open_outlined, size: 16),
                      label: const Text('导入 OpenSSH'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                '密码与私钥加密保存在本地保险库。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final windowSize = media.size;
    final viewPadding = media.viewPadding;
    final safeWidth = windowSize.width - viewPadding.horizontal;
    // Keep the real platform for devices, while allowing widget tests to
    // simulate a phone through the standard Flutter platform override.
    final platformOverride = debugDefaultTargetPlatformOverride;
    final mobile =
        Platform.isIOS ||
        Platform.isAndroid ||
        platformOverride == TargetPlatform.iOS ||
        platformOverride == TargetPlatform.android;
    // A phone is a compact *window*, not a desktop that happens to be rotated:
    // the host tree belongs in the drawer in both orientations.
    _phone = mobile && windowSize.shortestSide < 600;
    _landscapePhone = _phone && windowSize.width > windowSize.height;
    final wide = !_phone && (mobile ? safeWidth : windowSize.width) >= 760;
    _wideLayout = wide;
    // The drawer keeps a 292 logical content column next to the left safe area
    // and always leaves a sliver of the page visible for closing it.
    final drawerWidth = math.min(
      292 + viewPadding.left,
      math.max(200.0, windowSize.width - 48),
    );
    final drawerContent = math.max(200.0, drawerWidth - viewPadding.left);
    return CallbackShortcuts(
      bindings: _shortcutBindings(),
      child: Scaffold(
        key: scaffoldKey,
        drawer: wide
            ? null
            : Drawer(
                width: drawerWidth,
                backgroundColor: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xff1b2128)
                    : const Color(0xfffafbfc),
                child: SafeArea(
                  right: false,
                  child: sidebar(drawer: true, width: drawerContent),
                ),
              ),
        drawerEnableOpenDragGesture: true,
        drawerEdgeDragWidth: 40,
        body: SafeArea(
          top: !(Platform.isMacOS || Platform.isWindows),
          child: Column(
            children: [
              if (connecting && !preparing)
                Material(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            status,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        TextButton(
                          onPressed: cancelConnect,
                          child: const Text('取消'),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: Row(
                  children: [
                    if (wide && !focusMode) ...[
                      if (sidebarCollapsed)
                        _collapsedSidebar()
                      else ...[
                        sidebar(width: sidebarWidth),
                        _sidebarResizeHandle(),
                      ],
                    ],
                    Expanded(
                      child: Column(
                        children: [
                          if (!focusMode) ...[
                            sessionBar(wide),
                            const Divider(height: 1),
                          ],
                          Expanded(
                            child: Stack(
                              children: [
                                tabs.isEmpty
                                    ? emptyState()
                                    : IndexedStack(
                                        index: selected.clamp(
                                          0,
                                          tabs.length - 1,
                                        ),
                                        children: [
                                          for (final tab in tabs) _tabView(tab),
                                        ],
                                      ),
                                // The pane second row owns the exit action while
                                // a terminal is visible; the floating button
                                // only covers the empty state and a full-screen
                                // panel. The empty state keeps the labelled
                                // button because nothing is covered there.
                                if (focusMode && tabs.isEmpty)
                                  Positioned(
                                    top: 42,
                                    right: 12,
                                    child: Tooltip(
                                      message: '退出聚焦模式（F11）',
                                      child: Material(
                                        key: const ValueKey(
                                          'focus-exit-button',
                                        ),
                                        color: Colors.black.withValues(
                                          alpha: 0.45,
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          onTap: () =>
                                              setState(() => focusMode = false),
                                          child: const Padding(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 6,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.fullscreen_exit,
                                                  size: 15,
                                                  color: Colors.white,
                                                ),
                                                SizedBox(width: 5),
                                                Text(
                                                  '退出聚焦模式',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                else if (focusMode && _activePanelOpen)
                                  Positioned(
                                    top: 8,
                                    right: 8,
                                    child: Tooltip(
                                      message: '退出聚焦模式（F11）',
                                      child: Material(
                                        key: const ValueKey(
                                          'focus-exit-button',
                                        ),
                                        color: Colors.black.withValues(
                                          alpha: 0.45,
                                        ),
                                        shape: const CircleBorder(),
                                        child: IconButton(
                                          onPressed: () =>
                                              setState(() => focusMode = false),
                                          tooltip: '退出聚焦模式',
                                          icon: const Icon(
                                            Icons.fullscreen_exit,
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WindowCaptionControls extends StatefulWidget {
  final VoidCallback onClose;
  const _WindowCaptionControls({required this.onClose});

  @override
  State<_WindowCaptionControls> createState() => _WindowCaptionControlsState();
}

class _WindowCaptionControlsState extends State<_WindowCaptionControls>
    with WindowListener {
  bool maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    unawaited(_sync());
  }

  Future<void> _sync() async {
    try {
      final value = await windowManager.isMaximized();
      if (mounted && value != maximized) setState(() => maximized = value);
    } catch (_) {
      // The native titlebar remains usable if window state is unavailable.
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => maximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => maximized = false);
  }

  Widget _button(String tooltip, IconData icon, VoidCallback action) =>
      IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 30, height: 32),
        icon: Icon(icon, size: 16),
        onPressed: action,
      );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _button('最小化', Icons.remove, windowManager.minimize),
      _button(
        maximized ? '还原' : '最大化',
        maximized ? Icons.filter_none : Icons.crop_square,
        () async {
          final value = await windowManager.isMaximized();
          if (value) {
            await windowManager.unmaximize();
          } else {
            await windowManager.maximize();
          }
        },
      ),
      _button('关闭', Icons.close, widget.onClose),
    ],
  );
}

class _TabView extends StatefulWidget {
  final WorkspaceTab tab;
  final List<_Session> sessions;
  final SnippetStore? snippets;
  final ForwardRuleStore? ruleStore;
  final AiHistoryStorage? historyStore;
  final CommandHistory? history;
  final bool active;
  final BroadcastScope broadcastScope;
  final Set<String> broadcastSessions;
  final String? broadcastTabId;
  final ValueChanged<BroadcastScope> onBroadcastChanged;
  final void Function(String action, int? index)? onShortcut;
  final ValueChanged<String> onReconnect;
  final ValueChanged<String> onActivate;
  final void Function(String sessionId, Axis axis) onSplit;
  final ValueChanged<String> onSplitBack;
  final ValueChanged<String> onClosePane;
  final void Function(
    String sourceTabId,
    String targetSessionId,
    SplitEdge edge,
  )
  onDropTab;
  final VoidCallback onLayoutCommitted;
  final bool focusMode;
  final bool phone;
  final bool landscapePhone;
  final VoidCallback onExitFocus;
  final SidePanelState sidePanel;
  const _TabView({
    super.key,
    required this.tab,
    required this.sessions,
    this.snippets,
    this.ruleStore,
    this.historyStore,
    this.history,
    required this.active,
    required this.broadcastScope,
    required this.broadcastSessions,
    required this.broadcastTabId,
    required this.onBroadcastChanged,
    this.onShortcut,
    required this.onReconnect,
    required this.onActivate,
    required this.onSplit,
    required this.onSplitBack,
    required this.onClosePane,
    required this.onDropTab,
    required this.onLayoutCommitted,
    required this.sidePanel,
    this.focusMode = false,
    this.phone = false,
    this.landscapePhone = false,
    required this.onExitFocus,
  });
  @override
  State<_TabView> createState() => _TabViewState();
}

class _TabViewState extends State<_TabView> {
  final Set<RightSidebarPanel> _visitedPanels = {};
  bool _compactFilesLayout = false;
  bool _splitLayout = false;

  /// Session whose panel content is currently shown. Needed because tapping a
  /// pane button activates that pane before the button's onPressed runs.
  String? _panelSessionId;
  double sidePanelWidth = 360;
  final _filesKeys = <String, GlobalKey<FilesPaneState>>{};

  _Session? _byId(String id) =>
      widget.sessions.where((session) => session.id == id).firstOrNull;

  GlobalKey<FilesPaneState> _filesKey(String id) =>
      _filesKeys.putIfAbsent(id, GlobalKey<FilesPaneState>.new);

  bool _hasSftpCapability(_Session session) =>
      !session.terminal.isLocal && session.connected;

  @override
  void initState() {
    super.initState();
    widget.sidePanel.addListener(_sidePanelChanged);
    backgroundTerminal.addListener(_backgroundChanged);
  }

  @override
  void didUpdateWidget(covariant _TabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sidePanel != widget.sidePanel) {
      oldWidget.sidePanel.removeListener(_sidePanelChanged);
      widget.sidePanel.addListener(_sidePanelChanged);
    }
  }

  @override
  void dispose() {
    widget.sidePanel.removeListener(_sidePanelChanged);
    backgroundTerminal.removeListener(_backgroundChanged);
    super.dispose();
  }

  void _sidePanelChanged() {
    if (widget.sidePanel.open) _visitedPanels.add(widget.sidePanel.panel);
    if (mounted) setState(() {});
  }

  void _backgroundChanged() {
    if (mounted) setState(() {});
  }

  void _showPanel(RightSidebarPanel panel, {String? sessionId}) {
    final targetSession = sessionId ?? widget.tab.activeSessionId;
    if (sessionId != null && widget.tab.activeSessionId != sessionId) {
      widget.onActivate(sessionId);
    }
    _visitedPanels.add(panel);
    _panelSessionId = targetSession;
    // A full-screen panel hides the terminal; release the keyboard before the
    // grid is covered so keystrokes cannot reach an invisible shell.
    if (!_splitLayout) FocusManager.instance.primaryFocus?.unfocus();
    widget.sidePanel.show(panel);
  }

  /// Panel ownership follows the session whose content is on screen. A tap on
  /// another pane's terminal switches the shown content, so the same pane's
  /// toolbar button must hide it on the first press.
  void _togglePanel(RightSidebarPanel panel, {required String sessionId}) {
    final sameTarget =
        widget.sidePanel.open &&
        widget.sidePanel.panel == panel &&
        widget.tab.activeSessionId == sessionId;
    if (sameTarget) {
      widget.sidePanel.hide();
      return;
    }
    _showPanel(panel, sessionId: sessionId);
  }

  void _hidePanel(RightSidebarPanel panel) {
    if (widget.sidePanel.open && widget.sidePanel.panel == panel) {
      widget.sidePanel.hide();
    }
  }

  bool _panelAvailable(_Session active, RightSidebarPanel panel) =>
      switch (panel) {
        RightSidebarPanel.files ||
        RightSidebarPanel.monitor ||
        RightSidebarPanel.tmux ||
        RightSidebarPanel.background => _hasSftpCapability(active),
        RightSidebarPanel.ai => !active.terminal.isLocal,
      };

  void _openDefaultPanel(_Session active) {
    final preferred = widget.sidePanel.lastPanel;
    final order = [
      preferred,
      RightSidebarPanel.files,
      RightSidebarPanel.monitor,
      RightSidebarPanel.ai,
      RightSidebarPanel.background,
      RightSidebarPanel.tmux,
    ];
    for (final panel in order) {
      if (_panelAvailable(active, panel)) {
        _showPanel(panel, sessionId: active.id);
        return;
      }
    }
  }

  /// Phone second-row sidebar switch: opens the remembered panel, or closes
  /// the panel that is already covering the terminal.
  void _openPanelFor(String sessionId) {
    final target = _byId(sessionId);
    if (target == null) return;
    if (widget.sidePanel.open) {
      widget.sidePanel.hide();
      return;
    }
    _openDefaultPanel(target);
  }

  void _openFilesAt(String sessionId, String path) {
    final target = _byId(sessionId);
    if (target == null || !_hasSftpCapability(target)) return;
    _showPanel(RightSidebarPanel.files, sessionId: sessionId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _filesKeys[sessionId]?.currentState?.showDirectory(path);
    });
  }

  void _openFilesFor(String sessionId, {bool open = true}) {
    final target = _byId(sessionId);
    if (target == null || !_hasSftpCapability(target)) return;
    if (!open) {
      if (widget.sidePanel.open &&
          widget.sidePanel.panel == RightSidebarPanel.files) {
        widget.sidePanel.hide();
      }
      return;
    }
    final cwd = target.terminal.currentDirectory;
    final wasOpen =
        widget.sidePanel.open &&
        widget.sidePanel.panel == RightSidebarPanel.files &&
        _panelSessionId == sessionId;
    if (_compactFilesLayout) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _showPanel(RightSidebarPanel.files, sessionId: sessionId);
    if (wasOpen || cwd == null || cwd.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = _filesKeys[sessionId]?.currentState;
      if (state != null && state.listing?.path != cwd) {
        state.showDirectory(cwd);
      }
    });
  }

  void _toggleFilesFor(String sessionId) {
    final target = _byId(sessionId);
    if (target == null || !_hasSftpCapability(target)) return;
    final sameTarget =
        widget.sidePanel.open &&
        widget.sidePanel.panel == RightSidebarPanel.files &&
        widget.tab.activeSessionId == sessionId;
    if (sameTarget) {
      widget.sidePanel.hide();
      return;
    }
    _openFilesFor(sessionId, open: true);
  }

  void _openForwardingFor(String sessionId) {
    final target = _byId(sessionId);
    if (target == null || !_hasSftpCapability(target)) return;
    final forwarding = SessionForwardingStore(
      connectionId: target.id,
      hostId: target.hostId,
      rules: widget.ruleStore,
    );
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ForwardingDialog(
        store: forwarding,
        hostId: target.hostId.isEmpty ? null : target.hostId,
        hostName: target.host,
      ),
    );
  }

  Widget _sidePanelResizeHandle() => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) => setState(() {
        sidePanelWidth = (sidePanelWidth - details.delta.dx).clamp(280, 620);
      }),
      child: SizedBox(
        width: 6,
        child: Center(
          child: Container(
            width: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final active =
        _byId(widget.tab.activeSessionId) ??
        _byId(firstSession(widget.tab.root) ?? '');
    if (active == null) return const SizedBox.shrink();
    final sessionById = {
      for (final session in widget.sessions) session.id: session,
    };
    final connectedSessionIds = {
      for (final session in widget.sessions)
        if (session.connected) session.id,
    };
    return LayoutBuilder(
      builder: (context, size) {
        // Phones never split the right sidebar next to the terminal: the panel
        // always covers it, so a landscape phone cannot lose its width twice.
        final split = !widget.phone && size.maxWidth >= 850;
        _splitLayout = split;
        _compactFilesLayout = !split;
        final panelOpen = widget.sidePanel.open;
        final requestedPanel = widget.sidePanel.panel;
        final fileAvailable = _hasSftpCapability(active);
        final items = <RightSidebarItem>[
          if (fileAvailable)
            RightSidebarItem(
              panel: RightSidebarPanel.files,
              title: '文件',
              icon: Icons.folder_outlined,
              child: _visitedPanels.contains(RightSidebarPanel.files)
                  ? ValueListenableBuilder<String?>(
                      valueListenable: active.terminal.currentDirectoryNotifier,
                      builder: (context, cwd, _) => FilesPane(
                        key: _filesKey(active.id),
                        connectionId: active.id,
                        hostId: active.hostId,
                        endpointKey:
                            '${active.host}:${active.profile?.port ?? 22}'
                            ':${active.username}'
                            ':${active.profile?.identityId ?? ''}'
                            ':${active.profile?.jumpHostIds.join(',') ?? ''}',
                        dropActive:
                            widget.active &&
                            panelOpen &&
                            requestedPanel == RightSidebarPanel.files &&
                            active.connected,
                        followedPath: cwd,
                        onCollapse: widget.sidePanel.hide,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          if (fileAvailable)
            RightSidebarItem(
              panel: RightSidebarPanel.monitor,
              title: '监控',
              icon: Icons.monitor_heart_outlined,
              child: _visitedPanels.contains(RightSidebarPanel.monitor)
                  ? SystemMonitorPanel(
                      connectionId: active.id,
                      title: active.terminal.title,
                      active:
                          widget.active &&
                          panelOpen &&
                          requestedPanel == RightSidebarPanel.monitor,
                    )
                  : const SizedBox.shrink(),
            ),
          if (!active.terminal.isLocal)
            RightSidebarItem(
              panel: RightSidebarPanel.ai,
              title: 'AI',
              icon: Icons.auto_awesome,
              child: _visitedPanels.contains(RightSidebarPanel.ai)
                  ? AiAssistantPanel(
                      session: active.terminal,
                      backgroundTerminal: backgroundTerminal,
                      historyStore: widget.historyStore,
                      onOpenBackground: () => _showPanel(
                        RightSidebarPanel.background,
                        sessionId: active.id,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          if (fileAvailable)
            RightSidebarItem(
              panel: RightSidebarPanel.background,
              title: '后台',
              icon: Icons.terminal_rounded,
              badge: backgroundTerminal.unreadFor(active.id) > 0,
              child: _visitedPanels.contains(RightSidebarPanel.background)
                  ? BackgroundTerminalPanel(
                      connectionId: active.id,
                      connected: active.connected,
                      terminal: backgroundTerminal,
                      active:
                          widget.active &&
                          panelOpen &&
                          requestedPanel == RightSidebarPanel.background,
                    )
                  : const SizedBox.shrink(),
            ),
          if (fileAvailable)
            RightSidebarItem(
              panel: RightSidebarPanel.tmux,
              title: 'tmux',
              icon: Icons.view_agenda_outlined,
              child: _visitedPanels.contains(RightSidebarPanel.tmux)
                  ? TmuxDialog(
                      connectionId: active.id,
                      title: active.terminal.title,
                      embedded: true,
                      active:
                          widget.active &&
                          panelOpen &&
                          requestedPanel == RightSidebarPanel.tmux,
                      onAttached: widget.sidePanel.hide,
                    )
                  : const SizedBox.shrink(),
            ),
        ];
        final hasPanels = items.isNotEmpty;
        final availablePanels = items.map((item) => item.panel).toSet();
        final effectivePanel = availablePanels.contains(requestedPanel)
            ? requestedPanel
            : (hasPanels ? items.first.panel : null);
        final panes = _PaneTree(
          node: widget.tab.root,
          tab: widget.tab,
          sessions: widget.sessions,
          sessionById: sessionById,
          connectedSessionIds: connectedSessionIds,
          snippets: widget.snippets,
          history: widget.history,
          active: widget.active,
          broadcastScope: widget.broadcastScope,
          broadcastSessions: widget.broadcastSessions,
          broadcastTabId: widget.broadcastTabId,
          onBroadcastChanged: widget.onBroadcastChanged,
          onShortcut: widget.onShortcut,
          onReconnect: widget.onReconnect,
          onActivate: widget.onActivate,
          onSplit: widget.onSplit,
          onSplitBack: widget.onSplitBack,
          onClosePane: widget.onClosePane,
          onDropTab: widget.onDropTab,
          onOpenFiles: _openFilesFor,
          onOpenDirectoryAt: _openFilesAt,
          onToggleFiles: _toggleFilesFor,
          onOpenForwarding: _openForwardingFor,
          onToggleAi: (id) => _togglePanel(RightSidebarPanel.ai, sessionId: id),
          onShowAi: (id) => _showPanel(RightSidebarPanel.ai, sessionId: id),
          onToggleMonitor: (id) =>
              _togglePanel(RightSidebarPanel.monitor, sessionId: id),
          onShowMonitor: (id) =>
              _showPanel(RightSidebarPanel.monitor, sessionId: id),
          onOpenBackground: (id) =>
              _showPanel(RightSidebarPanel.background, sessionId: id),
          onToggleTmux: (id) =>
              _togglePanel(RightSidebarPanel.tmux, sessionId: id),
          onShowTmux: (id) => _showPanel(RightSidebarPanel.tmux, sessionId: id),
          onOpenPanel: _openPanelFor,
          onHidePanel: _hidePanel,
          filesOpen: panelOpen && effectivePanel == RightSidebarPanel.files,
          openSidePanel: panelOpen ? effectivePanel : null,
          phone: widget.phone,
          landscapePhone: widget.landscapePhone,
          panelCovered: panelOpen && !split,
          panelOpen: panelOpen,
          focusMode: widget.focusMode,
          onExitFocus: widget.onExitFocus,
          onLayoutChanged: () {
            if (mounted) setState(() {});
          },
          onLayoutCommitted: widget.onLayoutCommitted,
        );
        final sidebar = hasPanels
            ? RightSidebar(
                selected: effectivePanel ?? items.first.panel,
                items: items,
                onSelected: (panel) => _showPanel(panel),
                onHide: widget.sidePanel.hide,
                // A full-screen panel hides the pane toolbar, so focus mode
                // needs its exit action in the panel header.
                onExitFocus: widget.focusMode && panelOpen && !split
                    ? widget.onExitFocus
                    : null,
              )
            : null;
        // One stable subtree for every mode: closing the panel, entering focus
        // mode or rotating only changes padding and visibility, so the pane
        // widgets (drafts, focus, scroll offsets, selections) keep their state.
        // Only an overlay panel hides the terminal; a side-by-side panel leaves
        // it visible and focused.
        final covered = panelOpen && !split;
        return Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(
                  right: split && panelOpen ? sidePanelWidth + 6 : 0,
                ),
                child: Offstage(
                  offstage: covered,
                  child: ExcludeFocus(excluding: covered, child: panes),
                ),
              ),
            ),
            if (split && panelOpen)
              Positioned(
                right: sidePanelWidth,
                top: 0,
                bottom: 0,
                width: 6,
                child: _sidePanelResizeHandle(),
              ),
            if (sidebar != null)
              Positioned(
                left: split ? null : 0,
                right: 0,
                top: 0,
                bottom: 0,
                width: split ? sidePanelWidth : null,
                child: Offstage(offstage: !panelOpen, child: sidebar),
              ),
            if (!panelOpen && hasPanels && !widget.phone)
              Positioned(
                right: 0,
                top: 48,
                child: SidePanelFloatingToggle(
                  onPressed: () => _openDefaultPanel(active),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PaneTree extends StatelessWidget {
  final PaneNode node;
  final WorkspaceTab tab;
  final List<_Session> sessions;
  final Map<String, _Session> sessionById;
  final Set<String> connectedSessionIds;
  final SnippetStore? snippets;
  final CommandHistory? history;
  final bool active;
  final BroadcastScope broadcastScope;
  final Set<String> broadcastSessions;
  final String? broadcastTabId;
  final ValueChanged<BroadcastScope> onBroadcastChanged;
  final void Function(String action, int? index)? onShortcut;
  final ValueChanged<String> onReconnect;
  final ValueChanged<String> onActivate;
  final void Function(String sessionId, Axis axis) onSplit;
  final ValueChanged<String> onSplitBack;
  final ValueChanged<String> onClosePane;
  final void Function(
    String sourceTabId,
    String targetSessionId,
    SplitEdge edge,
  )
  onDropTab;
  final ValueChanged<String>? onOpenFiles;
  final void Function(String sessionId, String path)? onOpenDirectoryAt;
  final ValueChanged<String>? onToggleFiles;
  final ValueChanged<String>? onOpenForwarding;
  final ValueChanged<String>? onToggleAi;
  final ValueChanged<String>? onShowAi;
  final ValueChanged<String>? onToggleMonitor;
  final ValueChanged<String>? onShowMonitor;
  final ValueChanged<String>? onOpenBackground;
  final ValueChanged<String>? onToggleTmux;
  final ValueChanged<String>? onShowTmux;
  final ValueChanged<String>? onOpenPanel;
  final ValueChanged<RightSidebarPanel>? onHidePanel;
  final bool phone;
  final bool landscapePhone;
  final bool panelCovered;
  final bool panelOpen;
  final bool focusMode;
  final VoidCallback? onExitFocus;
  final RightSidebarPanel? openSidePanel;
  final bool filesOpen;
  final VoidCallback onLayoutChanged;
  final VoidCallback onLayoutCommitted;
  const _PaneTree({
    required this.node,
    required this.tab,
    required this.sessions,
    required this.sessionById,
    required this.connectedSessionIds,
    this.snippets,
    this.history,
    required this.active,
    required this.broadcastScope,
    required this.broadcastSessions,
    required this.broadcastTabId,
    required this.onBroadcastChanged,
    this.onShortcut,
    required this.onReconnect,
    required this.onActivate,
    required this.onSplit,
    required this.onSplitBack,
    required this.onClosePane,
    required this.onDropTab,
    this.onOpenFiles,
    this.onOpenDirectoryAt,
    this.onToggleFiles,
    this.onOpenForwarding,
    this.onToggleAi,
    this.onShowAi,
    this.onToggleMonitor,
    this.onShowMonitor,
    this.onOpenBackground,
    this.onToggleTmux,
    this.onShowTmux,
    this.onOpenPanel,
    this.onHidePanel,
    this.phone = false,
    this.landscapePhone = false,
    this.panelCovered = false,
    this.panelOpen = false,
    this.focusMode = false,
    this.onExitFocus,
    this.openSidePanel,
    this.filesOpen = false,
    required this.onLayoutChanged,
    required this.onLayoutCommitted,
  });

  _Session? _byId(String id) => sessionById[id];

  BroadcastScope _broadcastScopeFor(_Session session) {
    if (broadcastScope == BroadcastScope.off ||
        !session.connected ||
        !broadcastSessions.contains(session.id)) {
      return BroadcastScope.off;
    }
    if (broadcastScope == BroadcastScope.tab && broadcastTabId != tab.id) {
      return BroadcastScope.off;
    }
    return broadcastScope;
  }

  Widget _leaf(String sessionId) {
    final session = _byId(sessionId);
    if (session == null) return const SizedBox.shrink();
    final count = sessionIds(tab.root).length;
    final scope = _broadcastScopeFor(session);
    final candidates = scope == BroadcastScope.tab
        ? sessionIdsOrdered(tab.root).where(broadcastSessions.contains).toList()
        : broadcastSessions.toList();
    final targetIds = broadcastTargetIds(
      sourceId: session.id,
      scope: scope,
      tabSessionIds: candidates,
      allSessionIds: candidates,
      connectedSessionIds: connectedSessionIds,
    );
    final targets = [
      for (final id in targetIds)
        if (sessionById[id] != null) sessionById[id]!.terminal,
    ];
    final canSftp = !session.terminal.isLocal && session.connected;
    final pane = TerminalPane(
      key: ValueKey(session.id),
      session: session.terminal,
      snippets: snippets,
      history: history,
      active: active && tab.activeSessionId == session.id,
      broadcastScope: scope,
      broadcastSessionCount: scope == BroadcastScope.off
          ? 0
          : targets.length + 1,
      paneDragData: paneDragData(session.id),
      hostTags: session.profile?.tags ?? const [],
      onBroadcastChanged: onBroadcastChanged,
      onShortcut: onShortcut,
      onReconnect: () => onReconnect(session.id),
      onOpenFiles: canSftp && onOpenFiles != null
          ? () => onOpenFiles!(session.id)
          : null,
      onOpenDirectory: canSftp && onOpenDirectoryAt != null
          ? (path) => onOpenDirectoryAt!(session.id, path)
          : null,
      onToggleFiles: canSftp && onToggleFiles != null
          ? () => onToggleFiles!(session.id)
          : null,
      onOpenForwarding: canSftp && onOpenForwarding != null
          ? () => onOpenForwarding!(session.id)
          : null,
      onOpenAi: !session.terminal.isLocal && onToggleAi != null
          ? () => onToggleAi!(session.id)
          : null,
      onShowAi: !session.terminal.isLocal && onShowAi != null
          ? () => onShowAi!(session.id)
          : null,
      onOpenMonitor: canSftp && onToggleMonitor != null
          ? () => onToggleMonitor!(session.id)
          : null,
      onShowMonitor: canSftp && onShowMonitor != null
          ? () => onShowMonitor!(session.id)
          : null,
      onOpenBackground: canSftp && onOpenBackground != null
          ? () => onOpenBackground!(session.id)
          : null,
      onOpenTmux: canSftp && onToggleTmux != null
          ? () => onToggleTmux!(session.id)
          : null,
      onShowTmux: canSftp && onShowTmux != null
          ? () => onShowTmux!(session.id)
          : null,
      onOpenPanel: phone && onOpenPanel != null
          ? () => onOpenPanel!(session.id)
          : null,
      onHideFiles: canSftp && onHidePanel != null
          ? () => onHidePanel!(RightSidebarPanel.files)
          : null,
      onHideAi: !session.terminal.isLocal && onHidePanel != null
          ? () => onHidePanel!(RightSidebarPanel.ai)
          : null,
      onHideMonitor: canSftp && onHidePanel != null
          ? () => onHidePanel!(RightSidebarPanel.monitor)
          : null,
      onHideTmux: canSftp && onHidePanel != null
          ? () => onHidePanel!(RightSidebarPanel.tmux)
          : null,
      phone: phone,
      landscapePhone: landscapePhone,
      panelCovered: panelCovered,
      panelOpen: panelOpen,
      focusMode: focusMode,
      onExitFocus: onExitFocus,
      filesOpen: filesOpen && tab.activeSessionId == session.id,
      aiOpen:
          openSidePanel == RightSidebarPanel.ai &&
          tab.activeSessionId == session.id,
      monitorOpen:
          openSidePanel == RightSidebarPanel.monitor &&
          tab.activeSessionId == session.id,
      backgroundOpen:
          openSidePanel == RightSidebarPanel.background &&
          tab.activeSessionId == session.id,
      tmuxOpen:
          openSidePanel == RightSidebarPanel.tmux &&
          tab.activeSessionId == session.id,
      onActivate: () => onActivate(session.id),
      onSplitHorizontal: () => onSplit(session.id, Axis.horizontal),
      onSplitVertical: () => onSplit(session.id, Axis.vertical),
      onSplitBack: count > 1 ? () => onSplitBack(session.id) : null,
      onClosePane: () => onClosePane(session.id),
    );
    return _PaneDropSurface(
      targetSessionId: session.id,
      onDrop: onDropTab,
      child: pane,
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = node;
    if (current is SessionPane) return _leaf(current.sessionId);
    final split = current as SplitPane;
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = split.axis == Axis.horizontal;
        final extent = horizontal
            ? constraints.maxWidth
            : constraints.maxHeight;
        if (extent <= 0) return const SizedBox.shrink();
        final first = (split.fraction * 1000).round().clamp(20, 980);
        final second = 1000 - first;
        final divider = _SplitDivider(
          axis: split.axis,
          fraction: split.fraction,
          extent: extent,
          onChanged: (value) {
            split.fraction = value;
            onLayoutChanged();
          },
          onCommitted: onLayoutCommitted,
        );
        final firstChild = Expanded(
          flex: first,
          child: _PaneTree(
            node: split.first,
            tab: tab,
            sessions: sessions,
            sessionById: sessionById,
            connectedSessionIds: connectedSessionIds,
            snippets: snippets,
            history: history,
            active: active,
            broadcastScope: broadcastScope,
            broadcastSessions: broadcastSessions,
            broadcastTabId: broadcastTabId,
            onBroadcastChanged: onBroadcastChanged,
            onShortcut: onShortcut,
            onReconnect: onReconnect,
            onActivate: onActivate,
            onSplit: onSplit,
            onSplitBack: onSplitBack,
            onClosePane: onClosePane,
            onDropTab: onDropTab,
            onOpenFiles: onOpenFiles,
            onOpenDirectoryAt: onOpenDirectoryAt,
            onToggleFiles: onToggleFiles,
            onOpenForwarding: onOpenForwarding,
            onToggleAi: onToggleAi,
            onShowAi: onShowAi,
            onToggleMonitor: onToggleMonitor,
            onShowMonitor: onShowMonitor,
            onOpenBackground: onOpenBackground,
            onToggleTmux: onToggleTmux,
            onShowTmux: onShowTmux,
            onOpenPanel: onOpenPanel,
            onHidePanel: onHidePanel,
            phone: phone,
            landscapePhone: landscapePhone,
            panelCovered: panelCovered,
            panelOpen: panelOpen,
            focusMode: focusMode,
            onExitFocus: onExitFocus,
            openSidePanel: openSidePanel,
            filesOpen: filesOpen,
            onLayoutChanged: onLayoutChanged,
            onLayoutCommitted: onLayoutCommitted,
          ),
        );
        final secondChild = Expanded(
          flex: second,
          child: _PaneTree(
            node: split.second,
            tab: tab,
            sessions: sessions,
            sessionById: sessionById,
            connectedSessionIds: connectedSessionIds,
            snippets: snippets,
            history: history,
            active: active,
            broadcastScope: broadcastScope,
            broadcastSessions: broadcastSessions,
            broadcastTabId: broadcastTabId,
            onBroadcastChanged: onBroadcastChanged,
            onShortcut: onShortcut,
            onReconnect: onReconnect,
            onActivate: onActivate,
            onSplit: onSplit,
            onSplitBack: onSplitBack,
            onClosePane: onClosePane,
            onDropTab: onDropTab,
            onOpenFiles: onOpenFiles,
            onOpenDirectoryAt: onOpenDirectoryAt,
            onToggleFiles: onToggleFiles,
            onOpenForwarding: onOpenForwarding,
            onToggleAi: onToggleAi,
            onShowAi: onShowAi,
            onToggleMonitor: onToggleMonitor,
            onShowMonitor: onShowMonitor,
            onOpenBackground: onOpenBackground,
            onToggleTmux: onToggleTmux,
            onShowTmux: onShowTmux,
            onOpenPanel: onOpenPanel,
            onHidePanel: onHidePanel,
            phone: phone,
            landscapePhone: landscapePhone,
            panelCovered: panelCovered,
            panelOpen: panelOpen,
            focusMode: focusMode,
            onExitFocus: onExitFocus,
            openSidePanel: openSidePanel,
            filesOpen: filesOpen,
            onLayoutChanged: onLayoutChanged,
            onLayoutCommitted: onLayoutCommitted,
          ),
        );
        return horizontal
            ? Row(children: [firstChild, divider, secondChild])
            : Column(children: [firstChild, divider, secondChild]);
      },
    );
  }
}

class _SplitDivider extends StatefulWidget {
  final Axis axis;
  final double fraction;
  final double extent;
  final ValueChanged<double> onChanged;
  final VoidCallback onCommitted;
  const _SplitDivider({
    required this.axis,
    required this.fraction,
    required this.extent,
    required this.onChanged,
    required this.onCommitted,
  });
  @override
  State<_SplitDivider> createState() => _SplitDividerState();
}

class _SplitDividerState extends State<_SplitDivider> {
  bool hovering = false;
  double? _liveFraction;

  @override
  void initState() {
    super.initState();
    terminalAppearance.addListener(_appearanceChanged);
  }

  @override
  void dispose() {
    terminalAppearance.removeListener(_appearanceChanged);
    super.dispose();
  }

  void _appearanceChanged() {
    if (mounted) setState(() {});
  }

  bool get horizontal => widget.axis == Axis.horizontal;

  double _clamp(double value) {
    final minimum = (72 / widget.extent).clamp(.02, .45);
    return value.clamp(minimum, 1 - minimum);
  }

  void _update(double delta) {
    if (widget.extent <= 0) return;
    final next = _clamp(
      (_liveFraction ?? widget.fraction) + delta / widget.extent,
    );
    setState(() => _liveFraction = next);
    widget.onChanged(next);
  }

  void _commit() {
    _liveFraction = null;
    widget.onCommitted();
  }

  @override
  Widget build(BuildContext context) {
    final active = hovering || _liveFraction != null;
    final theme = terminalAppearance.activeTheme;
    final background = Color.alphaBlend(
      theme.background,
      Theme.of(context).colorScheme.surface,
    );
    final line = theme.foreground.withValues(alpha: active ? .36 : .14);
    return MouseRegion(
      cursor: horizontal
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () {
          widget.onChanged(.5);
          widget.onCommitted();
        },
        onHorizontalDragStart: horizontal ? (_) => _commitDrag() : null,
        onHorizontalDragUpdate: horizontal
            ? (details) => _update(details.delta.dx)
            : null,
        onHorizontalDragEnd: horizontal ? (_) => _commit() : null,
        onHorizontalDragCancel: horizontal ? _commit : null,
        onVerticalDragStart: horizontal ? null : (_) => _commitDrag(),
        onVerticalDragUpdate: horizontal
            ? null
            : (details) => _update(details.delta.dy),
        onVerticalDragEnd: horizontal ? null : (_) => _commit(),
        onVerticalDragCancel: horizontal ? null : _commit,
        child: Tooltip(
          message: '拖动调整窗格大小，双击恢复均分',
          child: Container(
            width: horizontal ? 8 : double.infinity,
            height: horizontal ? double.infinity : 8,
            color: background,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: horizontal ? (active ? 2 : 1) : double.infinity,
                height: horizontal ? double.infinity : (active ? 2 : 1),
                color: line,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _commitDrag() {
    _liveFraction = null;
  }
}

class _PaneDropSurface extends StatefulWidget {
  final String targetSessionId;
  final void Function(
    String sourceTabId,
    String targetSessionId,
    SplitEdge edge,
  )
  onDrop;
  final Widget child;
  const _PaneDropSurface({
    required this.targetSessionId,
    required this.onDrop,
    required this.child,
  });
  @override
  State<_PaneDropSurface> createState() => _PaneDropSurfaceState();
}

class _PaneDropSurfaceState extends State<_PaneDropSurface> {
  final _boxKey = GlobalKey();
  SplitEdge? _hovering;

  RenderBox? get _box =>
      _boxKey.currentContext?.findRenderObject() as RenderBox?;

  Offset? _localOffset(Offset global) {
    final box = _box;
    if (box == null || !box.hasSize) return null;
    return box.globalToLocal(global);
  }

  SplitEdge _edgeAt(Offset local) =>
      nearestSplitEdge(local, _box?.size ?? Size.zero);

  void _track(Offset global) {
    final local = _localOffset(global);
    if (local == null) return;
    final edge = _edgeAt(local);
    if (edge != _hovering) setState(() => _hovering = edge);
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final edge = _hovering;
    return DragTarget<String>(
      onWillAcceptWithDetails: (_) => true,
      onMove: (details) => _track(details.offset),
      onLeave: (_) {
        if (_hovering != null) setState(() => _hovering = null);
      },
      onAcceptWithDetails: (details) {
        final target = _hovering ?? SplitEdge.right;
        setState(() => _hovering = null);
        widget.onDrop(details.data, widget.targetSessionId, target);
      },
      builder: (context, candidate, rejected) => Stack(
        key: _boxKey,
        fit: StackFit.expand,
        children: [
          widget.child,
          if (edge != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: switch (edge) {
                    SplitEdge.left => Alignment.centerLeft,
                    SplitEdge.right => Alignment.centerRight,
                    SplitEdge.top => Alignment.topCenter,
                    SplitEdge.bottom => Alignment.bottomCenter,
                  },
                  child: FractionallySizedBox(
                    widthFactor:
                        edge == SplitEdge.left || edge == SplitEdge.right
                        ? .5
                        : 1,
                    heightFactor:
                        edge == SplitEdge.top || edge == SplitEdge.bottom
                        ? .5
                        : 1,
                    child: Container(
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: .2),
                        border: Border.all(color: color, width: 2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
