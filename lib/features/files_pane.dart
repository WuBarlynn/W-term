import '../app/plugins.dart';
import '../app/font_catalog.dart';
import '../app/errors.dart';
import '../app/file_export.dart';
import '../app/directory_history.dart';
import 'directory_history_bar.dart';
import '../app/upload_conflict.dart';
import '../app/folder_upload.dart';
import 'folder_upload_preview.dart';
import '../app/folder_access.dart';
import '../app/download_task.dart';
import 'download_task_dialog.dart';
import '../app/download_batch.dart';
import '../app/transfer_center.dart';
import '../app/transfer_cancel.dart';
import '../app/app_keys.dart';
import 'download_tasks_dialog.dart';
import '../app/upload_batch.dart';
import 'upload_tasks_dialog.dart';
import 'upload_conflict_dialog.dart';
import 'remote_entry_actions.dart';
import 'file_browser_filter.dart';
import 'remote_permissions_dialog.dart';
import 'remote_text_editor.dart';
import 'image_preview_dialog.dart';

import 'package:desktop_drop/desktop_drop.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:pdfrx/pdfrx.dart';

import '../app/office_preview.dart';
import '../app/preview_policy.dart';
import '../app/native_image.dart';

import 'package:url_launcher/url_launcher.dart';

import '../app/temporary_directory.dart';
import '../app/share_archive.dart';

import 'package:share_plus/share_plus.dart';

import '../src/rust/api/client.dart' as native;

class _ShareCancelled implements Exception {
  const _ShareCancelled();
}

class FilesPane extends StatefulWidget {
  final String connectionId;
  final String hostId;
  final String endpointKey;
  final bool dropActive;
  final String? followedPath;
  final VoidCallback? onCollapse;
  const FilesPane({
    super.key,
    required this.connectionId,
    this.hostId = '',
    this.endpointKey = '',
    this.dropActive = true,
    this.followedPath,
    this.onCollapse,
  });
  @override
  State<FilesPane> createState() => FilesPaneState();
}

class _NavigationIntent {
  final String target;
  final int seq;
  final bool automatic;
  final int? historyIndex;
  final bool fallbackOnError;
  final bool initialFallback;
  const _NavigationIntent({
    required this.target,
    required this.seq,
    required this.automatic,
    this.historyIndex,
    this.fallbackOnError = false,
    this.initialFallback = false,
  });
}

class _FilePaneSessionState {
  final String connectionId;
  _FilePaneSessionState(this.connectionId);
  bool initialized = false, disposed = false;
  bool follow = true, awaitingInitial = false;
  String? initialFallbackPath;
  String? latestTerminalDirectory;
  native.DirectoryListing? listing;
  final history = DirectoryHistory();
  String pathText = '.';
  String searchText = '';
  bool showHidden = true, descending = false, selecting = false;
  final selected = <String>{};
  FileSort sort = FileSort.name;
  int latestSeq = 0;
  bool reading = false, processing = false;
  _NavigationIntent? active;
  _NavigationIntent? pending;
  VoidCallback? onChanged;
}

final Map<String, _FilePaneSessionState> _filePaneSessionStates = {};

_FilePaneSessionState _filePaneStateFor(String connectionId) =>
    _filePaneSessionStates.putIfAbsent(
      connectionId,
      () => _FilePaneSessionState(connectionId),
    );

/// Ends the session-scoped file navigation state when its connection closes.
void discardFilePaneState(String connectionId) {
  final state = _filePaneSessionStates.remove(connectionId);
  if (state == null) return;
  state.disposed = true;
  state.onChanged = null;
}

bool isSelectableRemoteEntry(native.RemoteEntry entry) =>
    !entry.isSymlink && entry.name != '.' && entry.name != '..';

class FilesPaneState extends State<FilesPane> {
  String? error;
  VoidCallback? _retry;
  String? _retryError;
  bool busy = false, dragging = false;
  String activity = '';
  bool scanningFolder = false, cancelFolderScan = false;
  bool importingFolder = false, cancelFolderImport = false;
  bool preparingShare = false, cancelShare = false;
  String? _shareOperationId;
  UploadBatch? uploadBatch;
  FolderAccess? folderAccess;
  DownloadTask? downloadTask;
  native.RemoteEntry? downloadEntry;
  List<XFile> uploadSources = const [];
  late _FilePaneSessionState _session;
  late final TextEditingController search;
  late final TextEditingController path;
  late final FocusNode _pathFocus;
  native.DirectoryListing? _cacheListing;
  String? _cacheQuery;
  bool? _cacheHidden;
  bool? _cacheDescending;
  FileSort? _cacheSort;
  List<native.RemoteEntry> _cacheEntries = const [];
  late final VoidCallback _stateChangeHandler = _handleStateChange;
  void _handleStateChange() {
    if (mounted) setState(() {});
  }

  native.DirectoryListing? get listing => _session.listing;
  set listing(native.DirectoryListing? value) => _session.listing = value;
  DirectoryHistory get history => _session.history;
  bool get follow => _session.follow;
  set follow(bool value) => _session.follow = value;
  bool get showHidden => _session.showHidden;
  set showHidden(bool value) => _session.showHidden = value;
  bool get descending => _session.descending;
  set descending(bool value) => _session.descending = value;
  bool get selecting => _session.selecting;
  set selecting(bool value) => _session.selecting = value;
  Set<String> get selected => _session.selected;
  FileSort get sort => _session.sort;
  set sort(FileSort value) => _session.sort = value;

  @override
  void initState() {
    super.initState();
    _session = _filePaneStateFor(widget.connectionId);
    _session.onChanged = _stateChangeHandler;
    search = TextEditingController(text: _session.searchText);
    path = TextEditingController(text: _session.pathText);
    _pathFocus = FocusNode();
    _attachSession();
  }

  void _attachSession() {
    final state = _session;
    final next = widget.followedPath;
    if (next != null && next.isNotEmpty) {
      state.latestTerminalDirectory = next;
    }
    if (!state.initialized) {
      state.initialized = true;
      if (next == null || next.isEmpty) {
        state.awaitingInitial = true;
        _requestDirectory('.', automatic: false, initialFallback: true);
      } else {
        _requestDirectory(next, automatic: false, fallbackOnError: true);
      }
      return;
    }
    if (state.listing == null && !state.reading && !state.processing) {
      _requestDirectory(
        next == null || next.isEmpty ? '.' : next,
        automatic: false,
        fallbackOnError: true,
        initialFallback: next == null || next.isEmpty,
      );
      return;
    }
    if (next != null && next.isNotEmpty && next != state.listing?.path) {
      _onFollowedPath(next);
    }
  }

  @override
  void dispose() {
    if (identical(_session.onChanged, _stateChangeHandler)) {
      _session.onChanged = null;
    }
    folderAccess?.release().catchError((Object _) {});
    path.dispose();
    search.dispose();
    _pathFocus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FilesPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectionId != widget.connectionId) {
      if (identical(_session.onChanged, _stateChangeHandler)) {
        _session.onChanged = null;
      }
      _session = _filePaneStateFor(widget.connectionId);
      _session.onChanged = _stateChangeHandler;
      search.text = _session.searchText;
      path.text = _session.pathText;
      _attachSession();
      return;
    }
    final next = widget.followedPath;
    if (next != null && next.isNotEmpty) {
      _session.latestTerminalDirectory = next;
      if (next != oldWidget.followedPath) _onFollowedPath(next);
    }
  }

  void _onFollowedPath(String next) {
    final state = _session;
    state.latestTerminalDirectory = next;
    if (!state.follow || next.isEmpty) return;
    if (state.awaitingInitial) {
      if (_pathFocus.hasFocus) return;
      final atFallback =
          state.listing != null &&
          state.initialFallbackPath != null &&
          state.listing!.path == state.initialFallbackPath;
      if (!atFallback) {
        state.awaitingInitial = false;
        return;
      }
      state.awaitingInitial = false;
      if (state.listing?.path == next) return;
      _requestDirectory(next, automatic: true);
      return;
    }
    if (_pathFocus.hasFocus) return;
    if (state.listing?.path == next) return;
    _requestDirectory(next, automatic: true);
  }

  List<native.RemoteEntry> get entries {
    final current = listing;
    final query = search.text;
    if (!identical(_cacheListing, current) ||
        _cacheQuery != query ||
        _cacheHidden != showHidden ||
        _cacheDescending != descending ||
        _cacheSort != sort) {
      _cacheListing = current;
      _cacheQuery = query;
      _cacheHidden = showHidden;
      _cacheDescending = descending;
      _cacheSort = sort;
      _cacheEntries = filterRemoteEntries(
        current?.entries ?? [],
        query: query,
        showHidden: showHidden,
        sort: sort,
        descending: descending,
      );
    }
    return _cacheEntries;
  }

  Future<void> refresh() async {
    _requestDirectory(
      _session.listing?.path ?? _session.pathText,
      automatic: false,
    );
  }

  String _safeLocalName(String name) {
    final clean = name.replaceAll(RegExp(r'[/\\\x00]'), '_').trim();
    if (clean.isEmpty || clean == '.' || clean == '..') return 'unnamed';
    return clean;
  }

  String _uniqueLocal(String directory, String name) {
    final safe = _safeLocalName(name);
    var candidate = '$directory/$safe';
    final dot = safe.lastIndexOf('.');
    final stem = dot > 0 ? safe.substring(0, dot) : safe;
    final extension = dot > 0 ? safe.substring(dot) : '';
    var index = 1;
    while (FileSystemEntity.typeSync(candidate) !=
        FileSystemEntityType.notFound) {
      candidate = '$directory/$stem ($index)$extension';
      index++;
    }
    return candidate;
  }

  /// Downloads a remote directory tree, skipping symlinks so cycles cannot
  /// escape the selected tree. [skipExisting] is used by retries: files that
  /// already finished stay untouched, while failed partial files have already
  /// been removed by the Rust downloader.
  Future<({int downloaded, int skipped})> _downloadTree(
    String remoteRoot,
    String localRoot, {
    required void Function(String name, int count) onProgress,
    bool skipExisting = false,
    bool Function()? cancelled,
    void Function(String? operationId)? onOperation,
  }) async {
    var downloaded = 0;
    var skipped = 0;
    void checkCancelled() {
      if (cancelled?.call() ?? false) {
        throw DownloadCancelled(downloaded: downloaded, skipped: skipped);
      }
    }

    await Directory(localRoot).create(recursive: true);
    final queue = <(String, String)>[(remoteRoot, localRoot)];
    while (queue.isNotEmpty) {
      checkCancelled();
      final (remote, local) = queue.removeAt(0);
      final listing = await native.listDirectory(
        connectionId: widget.connectionId,
        path: remote,
      );
      for (final entry in listing.entries) {
        checkCancelled();
        if (entry.name == '.' || entry.name == '..' || entry.isSymlink) {
          continue;
        }
        final name = _safeLocalName(entry.name);
        final target = '$local/$name';
        if (entry.isDirectory) {
          await Directory(target).create(recursive: true);
          queue.add((entry.path, target));
          continue;
        }
        if (downloaded + skipped >= 10000) {
          throw StateError('目录内文件超过 10000 个，已停止下载');
        }
        if (skipExisting &&
            FileSystemEntity.typeSync(target) == FileSystemEntityType.file) {
          skipped++;
          onProgress(entry.name, downloaded + skipped);
          continue;
        }
        onProgress(entry.name, downloaded + skipped);
        final operationId = onOperation == null
            ? null
            : 'tree-${DateTime.now().microsecondsSinceEpoch}-$downloaded';
        onOperation?.call(operationId);
        try {
          if (operationId == null) {
            await native.downloadFile(
              connectionId: widget.connectionId,
              remotePath: entry.path,
              localPath: _uniqueLocal(local, entry.name),
            );
          } else {
            await native.downloadFileProgress(
              connectionId: widget.connectionId,
              remotePath: entry.path,
              localPath: _uniqueLocal(local, entry.name),
              operationId: operationId,
            );
          }
        } finally {
          onOperation?.call(null);
        }
        downloaded++;
      }
    }
    return (downloaded: downloaded, skipped: skipped);
  }

  Future<void> downloadSelected() async {
    final items = entries
        .where(
          (entry) =>
              selected.contains(entry.path) &&
              isSelectableRemoteEntry(entry),
        )
        .toList();
    if (items.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请选择要下载的文件或目录')));
      return;
    }
    if (usesFileShareSheet) {
      final hasFolders = items.any((entry) => entry.isDirectory);
      Directory temp = await createAppTemporaryDirectory('wterm-batch-');
      setState(() {
        busy = true;
        preparingShare = true;
        cancelShare = false;
        activity = hasFolders ? '准备打包下载…' : '准备批量下载…';
        error = null;
      });
      var keepForShare = false;
      try {
        var downloadedFiles = 0;
        final localPaths = <String>[];
        for (var index = 0; index < items.length; index++) {
          if (cancelShare) throw const _ShareCancelled();
          if (!mounted) return;
          final entry = items[index];
          final localPath = _uniqueLocal(temp.path, entry.name);
          localPaths.add(localPath);
          setState(
            () => activity = '下载 ${index + 1}/${items.length}：${entry.name}',
          );
          if (entry.isDirectory) {
            final result = await _downloadTree(
              entry.path,
              localPath,
              cancelled: () => cancelShare,
              onOperation: (id) => _shareOperationId = id,
              onProgress: (name, count) {
                if (mounted) {
                  setState(() => activity = '${entry.name}：$name（$count 个文件）');
                }
              },
            );
            downloadedFiles += result.downloaded + result.skipped;
            if (downloadedFiles > 10000) {
              throw StateError('批量分享文件超过 10000 个，请分批下载');
            }
          } else {
            if (downloadedFiles >= 10000) {
              throw StateError('批量分享文件超过 10000 个，请分批下载');
            }
            final operationId =
                'share-${DateTime.now().microsecondsSinceEpoch}-$index';
            _shareOperationId = operationId;
            final total = entry.size;
            var polling = false;
            final timer = Timer.periodic(const Duration(milliseconds: 200), (
              _,
            ) async {
              if (polling) return;
              polling = true;
              try {
                final sent = await native.transferProgress(
                  operationId: operationId,
                );
                if (total > 0 && mounted) {
                  final percent = (sent * 100 / total).clamp(0, 100).round();
                  setState(
                    () => activity =
                        '下载 ${index + 1}/${items.length}：${entry.name} '
                        '$percent% · ${formatSize(sent)} / ${formatSize(total)}',
                  );
                }
              } catch (_) {
                // Progress is best-effort; the transfer result is authoritative.
              } finally {
                polling = false;
              }
            });
            try {
              await native.downloadFileProgress(
                connectionId: widget.connectionId,
                remotePath: entry.path,
                localPath: localPath,
                operationId: operationId,
              );
            } finally {
              timer.cancel();
            }
            _shareOperationId = null;
            downloadedFiles++;
          }
        }
        if (cancelShare) throw const _ShareCancelled();
        final shared = <XFile>[];
        if (hasFolders) {
          if (mounted) setState(() => activity = '正在打包 ZIP…');
          final archiveName = items.length == 1
              ? '${_safeLocalName(items.single.name)}.zip'
              : 'W Term 导出.zip';
          final zipPath = '${temp.path}/share/$archiveName';
          var lastArchivePercent = -1;
          await createShareArchive(
            zipPath,
            [
              for (var index = 0; index < items.length; index++)
                ShareArchiveEntry(
                  localPath: localPaths[index],
                  name: _safeLocalName(items[index].name),
                  isDirectory: items[index].isDirectory,
                ),
            ],
            isCancelled: () => cancelShare,
            onProgress: (value) {
              final percent = (value * 100).clamp(0, 100).round();
              if (percent == lastArchivePercent || !mounted) return;
              lastArchivePercent = percent;
              setState(() => activity = '正在打包 ZIP… $percent%');
            },
          );
          shared.add(XFile(zipPath));
        } else {
          for (final localPath in localPaths) {
            shared.add(XFile(localPath));
          }
        }
        if (!mounted) return;
        final box = context.findRenderObject() as RenderBox;
        final result = await SharePlus.instance.share(
          ShareParams(
            files: shared,
            text: hasFolders
                ? 'W Term · ${items.length} 项'
                : 'W Term · ${items.length} 个文件',
            sharePositionOrigin: Platform.isIOS
                ? box.localToGlobal(Offset.zero) & box.size
                : null,
          ),
        );
        keepForShare = result.status == ShareResultStatus.success;
        if (mounted) {
          setState(() {
            selecting = false;
            selected.clear();
          });
        }
      } on _ShareCancelled {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('已取消分享')));
        }
      } on DownloadCancelled {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('已取消分享')));
        }
      } catch (e) {
        if (isTransferCancelled(e)) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('已取消分享')));
          }
        } else if (mounted) {
          setState(() => error = '批量下载失败：${userFacingError(e)}');
        }
      } finally {
        _shareOperationId = null;
        if (mounted) {
          setState(() {
            busy = false;
            preparingShare = false;
            cancelShare = false;
          });
        }
        if (keepForShare) {
          scheduleSharedFileCleanup(temp);
        } else {
          await temp.delete(recursive: true).catchError((Object _) => temp);
        }
      }
      return;
    }
    if (downloadQueue.running) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已有下载队列正在运行，请等待或取消剩余任务')));
      return;
    }
    final directory = await getDirectoryPath();
    if (directory == null || !mounted) return;
    if (downloadQueue.running) return;
    final batch = DownloadBatch(directory, [
      for (final entry in items)
        DownloadItem(
          entry.name,
          entry.path,
          isDirectory: entry.isDirectory,
          size: entry.size,
        ),
    ]);
    downloadQueue.begin(
      batch,
      connectionId: widget.connectionId,
      hostId: widget.hostId,
      endpointKey: widget.endpointKey,
    );
    setState(() {
      selecting = false;
      selected.clear();
      error = null;
    });
    unawaited(_runDownloadBatch(batch));
    unawaited(showDownloadTasks());
  }

  void _cancelShare() {
    setState(() {
      cancelShare = true;
      activity = '正在取消分享…';
    });
    final operationId = _shareOperationId;
    if (operationId != null) {
      unawaited(native.cancelTransfer(operationId: operationId));
    }
  }

  Future<void> _runDownloadBatch(DownloadBatch batch) async {
    for (var index = 0; index < batch.tasks.length; index++) {
      if (batch.cancelRequested) break;
      if (!batch.start(index)) continue;
      final item = batch.tasks[index];
      try {
        if (item.isDirectory) {
          final resuming = item.localPath != null;
          final localRoot =
              item.localPath ?? _uniqueLocal(batch.destination, item.name);
          item.localPath = localRoot;
          final result = await _downloadTree(
            item.remotePath,
            localRoot,
            skipExisting: resuming,
            cancelled: () => batch.cancelRequested,
            onOperation: (id) => item.operationId = id,
            onProgress: (name, completed) {
              batch.progress(index, '$name（$completed 个文件）');
            },
          );
          batch.complete(
            index,
            result.skipped == 0
                ? '已下载 ${result.downloaded} 个文件'
                : '已下载 ${result.downloaded} 个文件，保留 ${result.skipped} 个已有文件',
          );
        } else {
          final operationId =
              'download-${DateTime.now().microsecondsSinceEpoch}-$index';
          item.operationId = operationId;
          final total = item.size;
          var polling = false;
          final timer = Timer.periodic(const Duration(milliseconds: 200), (
            _,
          ) async {
            if (polling) return;
            polling = true;
            try {
              final sent = await native.transferProgress(
                operationId: operationId,
              );
              if (total > 0) {
                final percent = (sent * 100 / total).clamp(0, 100).round();
                batch.progress(
                  index,
                  '$percent% · ${formatSize(sent)} / ${formatSize(total)}',
                  sent: sent,
                );
              }
            } catch (_) {
              // Progress is best-effort; the transfer result remains authoritative.
            } finally {
              polling = false;
            }
          });
          try {
            await native.downloadFileProgress(
              connectionId: widget.connectionId,
              remotePath: item.remotePath,
              localPath: _uniqueLocal(batch.destination, item.name),
              operationId: operationId,
            );
          } finally {
            timer.cancel();
          }
          batch.complete(index, '已保存');
        }
      } on DownloadCancelled catch (cancel) {
        final kept = cancel.downloaded + cancel.skipped;
        batch.cancelCurrent(
          index,
          kept == 0 ? '已取消剩余文件' : '已取消，保留 $kept 个已完成文件',
        );
        break;
      } catch (e) {
        if (isTransferCancelled(e)) {
          batch.cancelCurrent(index);
          batch.cancelRemaining();
          break;
        }
        batch.fail(index, userFacingError(e));
      }
    }
    batch.finish();
    downloadQueue.finish();
    final completed = batch.count(DownloadState.completed);
    final failed = batch.count(DownloadState.failed);
    _notify('下载队列结束：成功 $completed${failed == 0 ? '' : '，失败 $failed'}');
  }

  void _stopFollowing() {
    final state = _session;
    state.follow = false;
    state.awaitingInitial = false;
    if (state.active?.automatic == true) {
      state.latestSeq++;
    }
    if (state.pending?.automatic == true) state.pending = null;
  }

  void _manualNavigate(String target, {int? historyIndex}) {
    if (target.isEmpty || _session.disposed) return;
    _pathFocus.unfocus();
    _stopFollowing();
    if (mounted) setState(() {});
    _requestDirectory(target, automatic: false, historyIndex: historyIndex);
  }

  Future<void> load(String target, {int? historyIndex}) async {
    _manualNavigate(target, historyIndex: historyIndex);
  }

  Future<void> showDirectory(String target) async {
    if (target.isEmpty || _session.disposed) return;
    _session.awaitingInitial = false;
    _requestDirectory(target, automatic: false);
  }

  void _toggleFollow() {
    final state = _session;
    if (state.follow) {
      _stopFollowing();
      if (mounted) setState(() {});
      return;
    }
    state.follow = true;
    final target = state.latestTerminalDirectory ?? widget.followedPath;
    if (mounted) setState(() {});
    if (target != null &&
        target.isNotEmpty &&
        state.listing?.path != target) {
      _requestDirectory(target, automatic: true);
    }
  }

  void _toggleSelecting() {
    if (busy) return;
    setState(() {
      if (_session.selecting) {
        _session.selecting = false;
        _session.selected.clear();
      } else {
        _session.selecting = true;
        _stopFollowing();
      }
    });
  }

  void _requestDirectory(
    String target, {
    bool automatic = false,
    int? historyIndex,
    bool fallbackOnError = false,
    bool initialFallback = false,
  }) {
    final state = _session;
    if (state.disposed || target.isEmpty) return;
    if (automatic) {
      final active = state.active;
      final pending = state.pending;
      if (active != null &&
          !active.automatic &&
          active.seq == state.latestSeq) {
        return;
      }
      if (pending != null &&
          !pending.automatic &&
          pending.seq == state.latestSeq) {
        return;
      }
    }
    final seq = ++state.latestSeq;
    final intent = _NavigationIntent(
      target: target,
      seq: seq,
      automatic: automatic,
      historyIndex: historyIndex,
      fallbackOnError: fallbackOnError,
      initialFallback: initialFallback,
    );
    if (state.reading || state.processing) {
      state.pending = intent;
      state.onChanged?.call();
      return;
    }
    state.reading = true;
    state.active = intent;
    unawaited(_processRequests());
  }

  Future<void> _processRequests() async {
    final state = _session;
    if (state.processing) return;
    state.processing = true;
    try {
      while (!state.disposed) {
        var intent = state.active;
        if (intent == null) {
          intent = state.pending;
          state.pending = null;
        } else {
          state.active = null;
        }
        if (intent == null) break;
        if (intent.seq != state.latestSeq) continue;
        state.active = intent;
        final fallback = await _executeIntent(intent);
        if (identical(state.active, intent)) state.active = null;
        if (state.disposed) break;
        if (fallback != null &&
            state.pending == null &&
            state.latestSeq == intent.seq) {
          state.latestSeq++;
          state.active = _NavigationIntent(
            target: fallback.target,
            seq: state.latestSeq,
            automatic: false,
            initialFallback: true,
          );
        }
        if (state.pending != null && state.pending!.seq != state.latestSeq) {
          state.pending = null;
        }
      }
    } finally {
      state.processing = false;
      state.reading = false;
      state.active = null;
      state.onChanged?.call();
    }
  }

  Future<_NavigationIntent?> _executeIntent(
    _NavigationIntent intent,
  ) async {
    final state = _session;
    if (mounted) {
      setState(() {
        busy = true;
        error = null;
        _retry = null;
        _retryError = null;
        activity = '读取目录…';
      });
    }
    try {
      final result = await native.listDirectory(
        connectionId: state.connectionId,
        path: intent.target,
      );
      if (state.disposed || intent.seq != state.latestSeq) return null;
      final previousPath = state.listing?.path;
      state.history.commit(result.path, historyIndex: intent.historyIndex);
      state.listing = result;
      state.pathText = result.path;
      if (previousPath != null && previousPath != result.path) {
        state.selected.clear();
        state.searchText = '';
        if (mounted) search.clear();
      } else {
        final operable = {
          for (final entry in result.entries)
            if (isSelectableRemoteEntry(entry)) entry.path,
        };
        state.selected.removeWhere((path) => !operable.contains(path));
      }
      if (intent.initialFallback) {
        state.initialFallbackPath = result.path;
        state.awaitingInitial = true;
        final latest = state.latestTerminalDirectory;
        if (state.follow &&
            latest != null &&
            latest.isNotEmpty &&
            latest != result.path) {
          state.latestSeq++;
          state.pending = _NavigationIntent(
            target: latest,
            seq: state.latestSeq,
            automatic: true,
          );
        }
      } else {
        state.awaitingInitial = false;
        state.initialFallbackPath = null;
      }
      if (mounted) {
        setState(() => path.text = result.path);
      }
      state.onChanged?.call();
      return null;
    } catch (e) {
      if (state.disposed || intent.seq != state.latestSeq) return null;
      if (intent.fallbackOnError && state.listing == null) {
        if (state.latestTerminalDirectory == intent.target) {
          state.latestTerminalDirectory = null;
        }
        return const _NavigationIntent(
          target: '.',
          seq: 0,
          automatic: false,
          initialFallback: true,
        );
      }
      final message = userFacingError(e);
      if (mounted) {
        setState(() {
          error = '无法打开 ${intent.target}：$message';
          _retryError = error;
          _retry = () => _requestDirectory(
            intent.target,
            automatic: false,
            historyIndex: intent.historyIndex,
          );
          path.text = state.listing?.path ?? state.pathText;
        });
      }
      state.onChanged?.call();
      return null;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          activity = '';
        });
      }
    }
  }

  void _onFilterChanged() {
    setState(() {
      _session.searchText = search.text;
      _pruneSelectionToVisible();
    });
  }

  void _pruneSelectionToVisible() {
    if (_session.selected.isEmpty) return;
    final visible = {
      for (final entry in entries)
        if (isSelectableRemoteEntry(entry)) entry.path,
    };
    _session.selected.removeWhere((path) => !visible.contains(path));
  }

  void _toggleHidden() {
    setState(() {
      _session.showHidden = !_session.showHidden;
      _pruneSelectionToVisible();
    });
  }

  Future<String?> nameDialog(String title, String initial) async {
    final input = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: input,
          autofocus: true,
          decoration: const InputDecoration(labelText: '名称'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    // Dialog dismissal transition can still use the controller until next frame.
    Future<void>.delayed(const Duration(milliseconds: 350), input.dispose);
    if (value == null) return null;
    if (value.trim().isEmpty ||
        value.contains('/') ||
        value.contains('\x00') ||
        value == '.' ||
        value == '..') {
      if (mounted) setState(() => error = '请输入不含 / 的有效名称');
      return null;
    }
    return value;
  }

  String remote(String name) =>
      '${listing!.path == '/' ? '' : listing!.path}/$name';

  void _notify(String text) {
    final messenger = mounted
        ? ScaffoldMessenger.maybeOf(context)
        : appScaffoldMessengerKey.currentState;
    messenger?.showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _headerIcon({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    Color? color,
  }) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 32, height: 32),
    onPressed: onPressed,
    icon: Icon(icon, size: 18, color: color),
  );
  Future<void> upload() async {
    if (listing == null || busy) return;
    final destination = listing!.path;
    setState(() {
      busy = true;
      error = null;
      activity = '选择上传文件…';
    });
    try {
      final files = await openFiles();
      if (!mounted) return;
      setState(() => busy = false);
      await uploadFiles(files, destination: destination);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = userFacingError(e);
        });
      }
    }
  }

  Future<void> uploadFolder({DropItemDirectory? dropped}) async {
    if (busy || listing == null) return;
    final destination = listing!.path;
    setState(() {
      busy = true;
      error = null;
      dragging = false;
      activity = '选择并扫描文件夹…';
    });
    List<FolderUploadItem>? plan;
    FolderAccess? selectedAccess;
    try {
      final String? selected;
      if (dropped != null) {
        selectedAccess = await FolderAccess.fromDrop(dropped);
        selected = selectedAccess.path;
      } else if (nativeFolderAccessRequired(defaultTargetPlatform)) {
        if (Platform.isAndroid) {
          setState(() {
            importingFolder = true;
            cancelFolderImport = false;
          });
        }
        selectedAccess = await FolderAccess.pick();
        selected = selectedAccess?.path;
        if (mounted) setState(() => importingFolder = false);
        if (cancelFolderImport) {
          await selectedAccess?.release();
          selectedAccess = null;
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('已取消文件夹导入')));
          }
          return;
        }
      } else {
        selected = await getDirectoryPath();
      }
      if (selected == null || !mounted) return;
      setState(() {
        scanningFolder = true;
        cancelFolderScan = false;
        activity = '正在扫描文件夹…';
      });
      plan = await planFolderUpload(
        selected,
        isCancelled: () => !mounted || cancelFolderScan,
        onProgress: (count) {
          if (mounted && (count == 1 || count % 20 == 0)) {
            setState(() => activity = '已扫描 $count 项…');
          }
        },
      );
      if (mounted) setState(() => scanningFolder = false);
      if (!mounted) return;
      final snapshot = plan;
      final selection = await showDialog<FolderUploadSelection>(
        context: context,
        builder: (_) =>
            FolderUploadPreview(items: snapshot, destination: destination),
      );
      plan = selection == null
          ? null
          : renameUploadRoot(
              selectFolderUploadItems(
                snapshot,
                includeHidden: selection.includeHidden,
              ),
              selection.targetName,
            );
    } on FolderScanCancelled {
      plan = null;
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已取消文件夹扫描，未上传任何项目')));
      }
    } catch (e) {
      plan = null;
      if (e is PlatformException && e.code == 'folder_cancelled') {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('已取消文件夹导入')));
        }
      } else if (mounted) {
        setState(() => error = userFacingError(e));
      }
    } finally {
      if (!mounted || plan == null) {
        await selectedAccess?.release();
        selectedAccess = null;
      }
      if (mounted) {
        setState(() {
          busy = false;
          scanningFolder = false;
          importingFolder = false;
          cancelFolderImport = false;
        });
      }
    }
    if (mounted && plan != null) {
      await uploadFiles(
        plan,
        destination: destination,
        newFolderAccess: selectedAccess,
      );
    }
  }

  void _cancelFolderImport() {
    setState(() {
      cancelFolderImport = true;
      activity = '正在取消导入…';
    });
    unawaited(
      FolderAccess.cancelPick().catchError((Object _) {
        // iOS and desktop do not expose a native import to cancel.
      }),
    );
  }

  Future<void> showUploadTasks() async {
    final batch = uploadQueue.batch;
    if (batch == null) return;
    bool canRetry() => uploadQueue.canRetry(
      batch,
      connectionId: widget.connectionId,
      hostId: widget.hostId,
      endpointKey: widget.endpointKey,
      busy: busy,
    );
    final retry = await showDialog<bool>(
      context: context,
      builder: (_) => UploadTasksDialog(
        batch: batch,
        canRetry: canRetry,
      ),
    );
    if (retry == true && mounted && uploadQueue.running == false) {
      final pending = uploadQueue.batch;
      if (pending != null &&
          uploadQueue.canRetry(
            pending,
            connectionId: widget.connectionId,
            hostId: widget.hostId,
            endpointKey: widget.endpointKey,
            busy: busy,
          )) {
        final sources = uploadQueue.sources;
        final access = uploadQueue.retryAccess;
        await uploadFiles(sources, retryBatch: pending, retryAccess: access);
      }
    }
  }

  Future<void> showDownloadTasks() async {
    final batch = downloadQueue.batch;
    if (batch == null) return;
    bool canRetry() => downloadQueue.canRetry(
      batch,
      connectionId: widget.connectionId,
      hostId: widget.hostId,
      endpointKey: widget.endpointKey,
      busy: busy,
    );
    final retry = await showDialog<bool>(
      context: context,
      builder: (_) => DownloadTasksDialog(
        batch: batch,
        canRetry: canRetry,
      ),
    );
    if (retry != true || !mounted || downloadQueue.running) return;
    final pending = downloadQueue.batch;
    if (pending == null ||
        !downloadQueue.canRetry(
          pending,
          connectionId: widget.connectionId,
          hostId: widget.hostId,
          endpointKey: widget.endpointKey,
          busy: busy,
        )) {
      return;
    }
    final indices = pending.retryFailures();
    if (indices.isEmpty) return;
    downloadQueue.begin(
      pending,
      connectionId: widget.connectionId,
      hostId: widget.hostId,
      endpointKey: widget.endpointKey,
    );
    setState(() => error = null);
    unawaited(_runDownloadBatch(pending));
    unawaited(showDownloadTasks());
  }

  Future<void> uploadFiles(
    List<XFile> files, {
    String? destination,
    UploadBatch? retryBatch,
    FolderAccess? newFolderAccess,
    FolderAccess? retryAccess,
  }) async {
    if (listing == null || busy || files.isEmpty) {
      newFolderAccess?.release().catchError((Object _) {});
      return;
    }
    if (retryBatch == null && uploadQueue.running) {
      newFolderAccess?.release().catchError((Object _) {});
      _notify('请先等待当前上传队列完成');
      return;
    }
    final directory = retryBatch?.destination ?? destination ?? listing!.path;
    final batch =
        retryBatch ??
        UploadBatch(
          directory,
          files.map(
            (file) => file is FolderUploadItem ? file.relativePath : file.name,
          ),
        );
    final indices = retryBatch == null
        ? List.generate(files.length, (i) => i)
        : batch.retryFailures();
    if (indices.isEmpty) return;
    if (retryBatch == null) {
      final previous = folderAccess;
      folderAccess = newFolderAccess;
      previous?.release().catchError((Object _) {});
    }
    final transferAccess = retryBatch == null
        ? folderAccess
        : retryAccess ?? folderAccess;
    uploadQueue.begin(
      batch,
      connectionId: widget.connectionId,
      hostId: widget.hostId,
      endpointKey: widget.endpointKey,
      sources: files,
      access: transferAccess,
    );
    transferAccess?.retain();
    setState(() {
      dragging = false;
      error = null;
    });
    uploadBatch = batch;
    uploadSources = List.unmodifiable(files);
    if (mounted) setState(() {});
    final conflictDecisions = UploadConflictDecisions();
    var uploaded = 0;
    var skipped = 0;
    var cancelled = false;
    final failures = <String>[];
    try {
      for (final index in indices) {
        if (!batch.start(index)) break;
        final file = files[index];
        Directory? temporary;
        var scoped = false;
        final bookmark = file is DropItem ? file.extraAppleBookmark : null;
        try {
          final name = file.name;
          final relative = file is FolderUploadItem ? file.relativePath : name;
          if (file is FolderUploadItem) {
            final parent = file.parentIndex;
            if (parent != null &&
                batch.tasks[parent].state != UploadState.completed) {
              throw const FormatException('父文件夹未创建，未上传此项目');
            }
            var ancestor = parent;
            while (ancestor != null) {
              final parentFile = files[ancestor] as FolderUploadItem;
              if (await FileSystemEntity.type(
                    parentFile.path,
                    followLinks: false,
                  ) !=
                  FileSystemEntityType.directory) {
                throw const FormatException('本地父目录类型已变化，请重新选择文件夹');
              }
              ancestor = parentFile.parentIndex;
            }
            if (await FileSystemEntity.type(file.path, followLinks: false) !=
                (file.isDirectory
                    ? FileSystemEntityType.directory
                    : FileSystemEntityType.file)) {
              throw const FormatException('本地项目类型已变化，请重新选择文件夹');
            }
            if (file.isDirectory) {
              await native.createDirectory(
                connectionId: widget.connectionId,
                path: '${directory == '/' ? '' : directory}/$relative',
              );
              batch.complete(index, '已创建文件夹');
              continue;
            }
          }
          if (name.isEmpty ||
              name.contains('/') ||
              name.contains('\x00') ||
              name == '.' ||
              name == '..') {
            throw const FormatException('无效的文件名');
          }
          if (Platform.isMacOS && bookmark != null && bookmark.isNotEmpty) {
            scoped = await DesktopDrop.instance
                .startAccessingSecurityScopedResource(bookmark: bookmark);
            if (!scoped) {
              throw const FileSystemException('无法获得拖入文件的访问权限，请使用上传按钮选择文件');
            }
          }
          if (await FileSystemEntity.type(file.path) !=
              FileSystemEntityType.file) {
            throw const FormatException('此入口仅支持文件；文件夹请通过上传菜单选择');
          }
          final uploadBytes = await File(file.path).length();
          if (uploadTooLarge(uploadBytes, pluginSettings.maxUploadSizeMb)) {
            throw FormatException(
              '文件超过上传上限 ${pluginSettings.maxUploadSizeMb} MB',
            );
          }
          batch.tasks[index].totalBytes = uploadBytes;
          temporary = await createAppTemporaryDirectory('wterm-upload-');
          final local = File('${temporary.path}/payload');
          await file.openRead().cast<List<int>>().pipe(local.openWrite());
          final operationId =
              'upload-${DateTime.now().microsecondsSinceEpoch}-$index';
          batch.tasks[index].operationId = operationId;
          var polling = false;
          final progressTimer = Timer.periodic(
            const Duration(milliseconds: 200),
            (_) async {
              if (polling) return;
              polling = true;
              try {
                final sent = await native.transferProgress(
                  operationId: operationId,
                );
                if (uploadBytes > 0) {
                  final percent = (sent * 100 / uploadBytes)
                      .clamp(0, 100)
                      .round();
                  batch.progress(
                    index,
                    '$percent% · ${formatSize(sent)} / ${formatSize(uploadBytes)}',
                    sent: sent,
                    total: uploadBytes,
                  );
                }
              } catch (_) {
                // Progress is best-effort; the transfer result remains authoritative.
              } finally {
                polling = false;
              }
            },
          );
          var policy = 'reject';
          try {
            while (true) {
              try {
                final result = await native.uploadFileWithPolicyProgress(
                  connectionId: widget.connectionId,
                  localPath: local.path,
                  remotePath: '${directory == '/' ? '' : directory}/$relative',
                  policy: policy,
                  operationId: operationId,
                );
                uploaded++;
                batch.complete(
                  index,
                  '${result.remotePath} · ${formatSize(result.bytes)}',
                );
                break;
              } catch (e) {
                if (policy != 'reject' ||
                    !e.toString().contains('Destination already exists')) {
                  rethrow;
                }
                final dialogContext = mounted
                    ? context
                    : appNavigatorKey.currentContext;
                if (dialogContext == null) {
                  throw StateError('主窗口已关闭，同名文件需重新发起上传');
                }
                final choice = await conflictDecisions.resolve(
                  () => chooseUploadConflict(dialogContext, relative),
                );
                if (choice == null) {
                  cancelled = true;
                  batch.cancelCurrent(index);
                  batch.cancelRemaining();
                  break;
                }
                if (choice == 'skip') {
                  batch.skip(index);
                  skipped++;
                  break;
                }
                policy = choice;
              }
            }
          } finally {
            progressTimer.cancel();
          }
        } catch (e) {
          if (isTransferCancelled(e)) {
            batch.cancelCurrent(index);
            batch.cancelRemaining();
            cancelled = true;
          } else {
            final message = userFacingError(e);
            batch.fail(index, message);
            failures.add('${file.name}：$message');
          }
        } finally {
          if (scoped && bookmark != null) {
            try {
              await DesktopDrop.instance.stopAccessingSecurityScopedResource(
                bookmark: bookmark,
              );
            } catch (_) {
              /* Transfer result remains visible. */
            }
          }
          if (temporary != null) {
            try {
              await temporary.delete(recursive: true);
            } on FileSystemException {
              /* OS cleanup may have removed it. */
            }
          }
        }
        if (cancelled) break;
      }
    } finally {
      cancelled = cancelled || batch.cancelRequested;
      final keepForRetry = batch.failedIndices.isNotEmpty;
      batch.finish();
      uploadQueue.finish(keepForRetry: keepForRetry);
      await transferAccess?.release();
      if (!keepForRetry) {
        final owner = folderAccess;
        folderAccess = null;
        await owner?.release();
      }
      final summary =
          '后台上传结束：成功 $uploaded 个文件'
          '${skipped == 0 ? '' : '，跳过 $skipped 个'}'
          '${cancelled ? '，已取消剩余上传' : ''}'
          '${failures.isEmpty ? '' : '，${failures.length} 个失败'}';
      if (mounted) {
        if (failures.isNotEmpty) {
          setState(() => error = failures.join('\n'));
        }
        if (listing?.path == directory && !busy) {
          _requestDirectory(directory, automatic: false);
        }
      }
      _notify(summary);
    }
  }

  Future<void> showDownloadTask() async {
    final task = downloadTask;
    final entry = downloadEntry;
    if (task == null || entry == null) return;
    final retry = await showDialog<bool>(
      context: context,
      builder: (_) =>
          DownloadTaskDialog(task: task, allowRetry: !busy || task.active),
    );
    if (retry == true && mounted && !busy) await download(entry);
  }

  Future<void> download(native.RemoteEntry entry) async {
    if (busy) return;
    if (transferCenter.singleDownload?.active ?? false) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已有单个下载正在进行，请等待完成')));
      return;
    }
    Directory? temporary;
    String? local;
    final task = DownloadTask(entry.name, entry.path);
    setState(() {
      error = null;
      downloadTask = task;
      downloadEntry = entry;
    });
    if (!usesFileShareSheet) {
      final destination = await getSaveLocation(suggestedName: entry.name);
      if (destination == null || !mounted) return;
      transferCenter.trackSingleDownload(task);
      try {
        await task.run(
          fetch: () async {
            temporary = await createAppTemporaryDirectory('wterm-download-');
            local = '${temporary!.path}/download';
            final operationId =
                'download-single-${DateTime.now().microsecondsSinceEpoch}';
            task.operationId = operationId;
            final total = entry.size;
            task.updateProgress(0, total);
            var polling = false;
            final timer = Timer.periodic(const Duration(milliseconds: 200), (
              _,
            ) async {
              if (polling) return;
              polling = true;
              try {
                final sent = await native.transferProgress(
                  operationId: operationId,
                );
                task.updateProgress(sent, total);
              } catch (_) {
                // Progress is best-effort; the result remains authoritative.
              } finally {
                polling = false;
              }
            });
            try {
              return await native.downloadFileProgress(
                connectionId: widget.connectionId,
                remotePath: entry.path,
                localPath: local!,
                operationId: operationId,
              );
            } finally {
              timer.cancel();
            }
          },
          deliver: () async {
            await XFile(local!).saveTo(destination.path);
            return DownloadOutcome.saved;
          },
          cleanup: () async {
            if (temporary != null && await temporary!.exists()) {
              await temporary!.delete(recursive: true);
            }
          },
        );
      } finally {
        transferCenter.untrackSingleDownload(task);
      }
      if (isTransferCancelled(task.error)) task.markCancelled();
      if (mounted) {
        setState(() {
          error = [
            task.error,
            task.cleanupWarning,
          ].whereType<String>().join('\n');
          if (error!.isEmpty) error = null;
        });
      }
      _notify(task.status);
      return;
    }
    setState(() => busy = true);
    await task.run(
      fetch: () async {
        temporary = await createAppTemporaryDirectory('wterm-download-');
        // Never use a remote name as a local path.
        local = '${temporary!.path}/download';
        return native.downloadFile(
          connectionId: widget.connectionId,
          remotePath: entry.path,
          localPath: local!,
        );
      },
      deliver: () async {
        if (!mounted) return DownloadOutcome.cancelled;
        final box = context.findRenderObject() as RenderBox;
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(local!)],
            fileNameOverrides: [entry.name],
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
        return switch (result.status) {
          ShareResultStatus.success => DownloadOutcome.shared,
          ShareResultStatus.dismissed => DownloadOutcome.cancelled,
          ShareResultStatus.unavailable => DownloadOutcome.unconfirmed,
        };
      },
      cleanup: () async {
        if (temporary != null && await temporary!.exists()) {
          if (task.outcome == DownloadOutcome.shared ||
              task.outcome == DownloadOutcome.unconfirmed) {
            scheduleSharedFileCleanup(temporary!);
          } else {
            await temporary!.delete(recursive: true);
          }
        }
      },
    );
    if (mounted) {
      setState(() {
        busy = false;
        error = [
          task.error,
          task.cleanupWarning,
        ].whereType<String>().join('\n');
        if (error!.isEmpty) error = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(task.status)));
    }
  }

  Future<void> preview(native.RemoteEntry entry) async {
    _retry = null;
    _retryError = null;
    if (isPdfPreviewName(entry.name)) {
      await previewPdf(entry);
      return;
    }
    if (isOfficePreviewName(entry.name)) {
      await previewOffice(entry);
      return;
    }
    if (isImagePath(entry.name)) {
      await previewImage(entry);
      return;
    }
    if (isPlatformImagePath(entry.name)) {
      await previewPlatformImage(entry);
      return;
    }
    setState(() {
      busy = true;
      error = null;
      activity = '读取预览…';
    });
    try {
      final text = await native.previewText(
        connectionId: widget.connectionId,
        path: entry.path,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _FilePreviewDialog(
          title: entry.name,
          text: text,
          markdown: isMarkdownPreviewName(entry.name),
        ),
      );
    } catch (e) {
      if (mounted) {
        final message = userFacingError(e);
        setState(() {
          error = message;
          _retryError = message;
          _retry = () => preview(entry);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _confirmLargePreview(String name, int size) async {
    if (!previewNeedsConfirmation(size)) return true;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('预览较大文件？'),
        content: Text(
          '$name 大小为 ${formatSize(size)}，超过 5 MB。预览会下载到临时目录，'
          '可能占用网络和磁盘空间。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('继续预览'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> previewImage(native.RemoteEntry entry) async {
    final limit = imagePreviewLimit(entry.name);
    if (entry.size > limit) {
      setState(() => error = '图片超过 ${limit ~/ (1024 * 1024)} MB，请先下载到本地再打开');
      return;
    }
    if (!await _confirmLargePreview(entry.name, entry.size)) return;
    if (!mounted) return;
    Directory? temporary;
    setState(() {
      busy = true;
      error = null;
      activity = '准备图片预览…';
    });
    try {
      temporary = await createAppTemporaryDirectory('wterm-image-');
      final extension = entry.name.contains('.')
          ? entry.name.substring(entry.name.lastIndexOf('.'))
          : '.img';
      final local = '${temporary.path}/preview$extension';
      await native.downloadFile(
        connectionId: widget.connectionId,
        remotePath: entry.path,
        localPath: local,
      );
      if (await File(local).length() > limit) {
        throw StateError('图片超过 ${limit ~/ (1024 * 1024)} MB，请先下载到本地再打开');
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => ImagePreviewDialog(title: entry.name, path: local),
      );
    } catch (e) {
      if (mounted) {
        final message = userFacingError(e);
        setState(() {
          error = message;
          _retryError = message;
          _retry = () => preview(entry);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
      if (temporary != null) {
        await temporary
            .delete(recursive: true)
            .catchError((Object _) => temporary!);
      }
    }
  }

  Future<void> previewPlatformImage(native.RemoteEntry entry) async {
    final limit = imagePreviewLimit(entry.name);
    if (entry.size > limit) {
      setState(() => error = '图片超过 ${limit ~/ (1024 * 1024)} MB，请先下载到本地再打开');
      return;
    }
    if (!await _confirmLargePreview(entry.name, entry.size)) return;
    if (!mounted) return;
    Directory? temporary;
    var keepForSystem = false;
    setState(() {
      busy = true;
      error = null;
      activity = '准备图片预览…';
    });
    try {
      temporary = await createAppTemporaryDirectory('wterm-image-');
      final extension = entry.name.contains('.')
          ? entry.name.substring(entry.name.lastIndexOf('.'))
          : '.img';
      final local = '${temporary.path}/source$extension';
      await native.downloadFile(
        connectionId: widget.connectionId,
        remotePath: entry.path,
        localPath: local,
      );
      if (await File(local).length() > limit) {
        throw StateError('图片超过 ${limit ~/ (1024 * 1024)} MB，请先下载到本地再打开');
      }
      final png = await NativeImageDecoder.decodeToPng(local);
      if (png == null || png.isEmpty) {
        if (!mounted) return;
        if (Platform.isIOS || Platform.isAndroid) {
          final box = context.findRenderObject() as RenderBox?;
          final result = await SharePlus.instance.share(
            ShareParams(
              files: [XFile(local)],
              fileNameOverrides: [entry.name],
              sharePositionOrigin: Platform.isIOS && box != null
                  ? box.localToGlobal(Offset.zero) & box.size
                  : null,
            ),
          );
          keepForSystem = result.status != ShareResultStatus.dismissed;
        } else if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
          await Process.run(Platform.isWindows ? 'explorer' : 'open', [local]);
          keepForSystem = true;
        } else {
          throw StateError('当前设备无法解码该图片，请先下载到本地再打开');
        }
        return;
      }
      if (png.length > limit) {
        throw StateError('转换后的图片超过 ${limit ~/ (1024 * 1024)} MB，请先下载到本地再打开');
      }
      final preview = File('${temporary.path}/preview.png');
      await preview.writeAsBytes(png, flush: true);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) =>
            ImagePreviewDialog(title: entry.name, path: preview.path),
      );
    } catch (e) {
      if (mounted) {
        final message = userFacingError(e);
        setState(() {
          error = message;
          _retryError = message;
          _retry = () => preview(entry);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
      if (temporary != null) {
        if (keepForSystem) {
          scheduleSharedFileCleanup(temporary);
        } else {
          await temporary
              .delete(recursive: true)
              .catchError((Object _) => temporary!);
        }
      }
    }
  }

  Future<void> previewOffice(native.RemoteEntry entry) async {
    if (entry.size > maxOfficePreviewBytes) {
      if (mounted) {
        setState(() => error = 'Office 文件超过 50 MB，请先下载到本地再打开');
      }
      return;
    }
    if (!await _confirmLargePreview(entry.name, entry.size)) return;
    if (!mounted) return;
    Directory? temporary;
    setState(() {
      busy = true;
      error = null;
      activity = '准备 Office 预览…';
    });
    try {
      temporary = await createAppTemporaryDirectory('wterm-office-');
      final local = '${temporary.path}/${_safeLocalName(entry.name)}';
      await native.downloadFile(
        connectionId: widget.connectionId,
        remotePath: entry.path,
        localPath: local,
      );
      if (await File(local).length() > maxOfficePreviewBytes) {
        throw StateError('Office 文件超过 50 MB，请先下载到本地再打开');
      }
      final text = officePreviewText(
        entry.name,
        await File(local).readAsBytes(),
      );
      if (!mounted) return;
      if (text == null || text.trim().isEmpty) {
        setState(() => error = '无法从该 Office 文件提取可预览文本');
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (_) => _FilePreviewDialog(
          title: '${entry.name}（文本预览）',
          text: 'Office 文本/表格预览，复杂排版、图片和公式不会保留。\n\n$text',
          markdown: false,
          openPath: local,
        ),
      );
    } catch (e) {
      if (mounted) {
        final message = userFacingError(e);
        setState(() {
          error = message;
          _retryError = message;
          _retry = () => preview(entry);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
      if (temporary != null) {
        await temporary
            .delete(recursive: true)
            .catchError((Object _) => temporary!);
      }
    }
  }

  Future<void> previewPdf(native.RemoteEntry entry) async {
    if (entry.size > maxInlinePdfBytes) {
      if (mounted) {
        setState(() => error = 'PDF 超过 100 MB，请先下载到本地再打开');
      }
      return;
    }
    Directory? temporary;
    setState(() {
      busy = true;
      error = null;
      activity = '准备 PDF 预览…';
    });
    try {
      temporary = await createAppTemporaryDirectory('wterm-pdf-');
      final local = '${temporary.path}/${_safeLocalName(entry.name)}';
      await native.downloadFile(
        connectionId: widget.connectionId,
        remotePath: entry.path,
        localPath: local,
      );
      if (await File(local).length() > maxInlinePdfBytes) {
        throw StateError('PDF 超过 100 MB，请先下载到本地再打开');
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => _PdfPreviewDialog(title: entry.name, path: local),
      );
    } catch (e) {
      if (mounted) {
        final message = userFacingError(e);
        setState(() {
          error = message;
          _retryError = message;
          _retry = () => preview(entry);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
      if (temporary != null) {
        await temporary
            .delete(recursive: true)
            .catchError((Object _) => temporary!);
      }
    }
  }

  Future<void> mkdir() async {
    final name = await nameDialog('新建文件夹', '');
    if (name == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      activity = '创建文件夹…';
    });
    try {
      await native.createDirectory(
        connectionId: widget.connectionId,
        path: remote(name),
      );
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (error == null) {
          _requestDirectory(listing!.path, automatic: false);
        }
      }
    }
  }

  Future<void> mutateEntry(
    native.RemoteEntry entry, {
    required bool delete,
  }) async {
    if (busy || listing == null) return;
    final directory = listing!.path;
    String? name;
    if (delete) {
      final confirmed = await confirmRemoteDelete(
        context,
        name: entry.name,
        isDirectory: entry.isDirectory,
        isSymlink: entry.isSymlink,
      );
      if (!confirmed || !mounted) return;
    } else {
      name = await nameDialog('重命名', entry.name);
      if (name == null || name == entry.name || !mounted) return;
    }
    setState(() {
      busy = true;
      error = null;
      activity = delete ? '删除项目…' : '重命名…';
    });
    String? failure;
    try {
      if (delete) {
        await native.deleteRemoteEntry(
          connectionId: widget.connectionId,
          path: entry.path,
        );
      } else {
        await native.renameRemoteEntry(
          connectionId: widget.connectionId,
          path: entry.path,
          name: name!,
        );
      }
    } catch (e) {
      failure = userFacingError(e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _requestDirectory(directory, automatic: false);
        if (mounted) {
          if (failure != null) {
            setState(() => error = failure);
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(delete ? '已删除 ${entry.name}' : '已重命名为 $name'),
              ),
            );
          }
        }
      }
    }
  }

  Future<void> editPermissions(native.RemoteEntry entry) async {
    if (busy || listing == null || entry.isSymlink) return;
    final directory = listing!.path;
    setState(() {
      busy = true;
      error = null;
      activity = '读取权限…';
    });
    var changed = false;
    try {
      final permissions = await native.remotePermissions(
        connectionId: widget.connectionId,
        path: entry.path,
      );
      if (!mounted) return;
      changed =
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => RemotePermissionsDialog(
              name: entry.name,
              permissions: permissions,
              onSave: (value) => native.changeRemotePermissions(
                connectionId: widget.connectionId,
                path: entry.path,
                expected: permissions,
                permissions: value,
              ),
            ),
          ) ??
          false;
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (changed) {
          _requestDirectory(directory, automatic: false);
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('权限已更新')));
          }
        }
      }
    }
  }

  Future<void> editText(native.RemoteEntry entry) async {
    if (busy || listing == null || entry.isDirectory || entry.isSymlink) return;
    final directory = listing!.path;
    setState(() {
      busy = true;
      error = null;
      activity = '读取文本…';
    });
    var saved = false;
    try {
      final snapshot = await native.readRemoteText(
        connectionId: widget.connectionId,
        path: entry.path,
      );
      if (!mounted) return;
      saved =
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => RemoteTextEditor(
              name: entry.name,
              text: snapshot.text,
              onSave: (text) => native.saveRemoteText(
                connectionId: widget.connectionId,
                path: entry.path,
                expected: snapshot,
                text: text,
              ),
            ),
          ) ??
          false;
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (saved) {
          _requestDirectory(directory, automatic: false);
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('文本已保存')));
          }
        }
      }
    }
  }

  void setDragging(bool value) {
    Future.microtask(() {
      if (mounted) setState(() => dragging = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = this.entries;
    final selectedCount = entries
        .where((entry) => selected.contains(entry.path))
        .length;
    return DropTarget(
      enable:
          (Platform.isMacOS || Platform.isWindows) &&
          pluginSettings.dragUpload &&
          widget.dropActive &&
          (ModalRoute.of(context)?.isCurrent ?? true) &&
          !busy &&
          listing != null,
      onDragEntered: (_) => setDragging(true),
      onDragExited: (_) => setDragging(false),
      onDragDone: (details) {
        if (widget.dropActive && (ModalRoute.of(context)?.isCurrent ?? true)) {
          if (busy || listing == null) return;
          try {
            final folder = droppedFolder(details.files);
            if (folder != null) {
              uploadFolder(dropped: folder);
            } else {
              uploadFiles(details.files);
            }
          } catch (e) {
            setState(() {
              dragging = false;
              error = userFacingError(e);
            });
          }
        }
      },
      child: Stack(
        children: [
          Column(
            children: [
              DirectoryHistoryBar(
                history: history,
                busy: busy,
                onNavigate: (index) => _manualNavigate(
                  history.paths[index],
                  historyIndex: index,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    if (widget.onCollapse != null)
                      _headerIcon(
                        tooltip: '收起文件面板',
                        icon: Icons.keyboard_double_arrow_right,
                        onPressed: widget.onCollapse,
                      ),
                    _headerIcon(
                      tooltip: '上级目录',
                      icon: Icons.arrow_upward,
                      onPressed: busy || listing == null
                          ? null
                          : () => _manualNavigate(remote('..')),
                    ),
                    Expanded(
                      child: TextField(
                        controller: path,
                        focusNode: _pathFocus,
                        enabled: !busy,
                        style: const TextStyle(
                          fontSize: 12,
                          fontFamily: 'Menlo',
                          fontFamilyFallback: monoFontFallback,
                        ),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.folder_outlined, size: 18),
                        ),
                        onSubmitted: (value) => _manualNavigate(value),
                      ),
                    ),
                    _headerIcon(
                      tooltip: follow ? '停止跟随终端目录' : '跟随终端目录',
                      icon: follow ? Icons.link : Icons.link_off,
                      color: follow
                          ? Theme.of(context).colorScheme.primary
                          : null,
                      onPressed: _toggleFollow,
                    ),
                    _headerIcon(
                      tooltip: selecting ? '取消多选' : '多选文件',
                      icon: selecting ? Icons.close : Icons.checklist,
                      color: selecting
                          ? Theme.of(context).colorScheme.primary
                          : null,
                      onPressed: busy ? null : _toggleSelecting,
                    ),
                    _headerIcon(
                      tooltip: '刷新',
                      icon: Icons.refresh,
                      onPressed: busy ? null : refresh,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Text(
                      '${entries.length} / ${listing?.entries.length ?? 0} 个项目',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const Spacer(),
                    _headerIcon(
                      tooltip: '新建文件夹',
                      icon: Icons.create_new_folder_outlined,
                      onPressed: busy || listing == null ? null : mkdir,
                    ),
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        uploadQueue,
                        downloadQueue,
                      ]),
                      builder: (context, _) {
                        if (uploadQueue.batch == null &&
                            downloadQueue.batch == null &&
                            downloadTask == null) {
                          return const SizedBox.shrink();
                        }
                        final running = uploadQueue.running
                            ? Icons.cloud_upload_outlined
                            : downloadQueue.running
                            ? Icons.downloading
                            : Icons.playlist_add_check;
                        return PopupMenuButton<String>(
                          tooltip: '传输任务',
                          onSelected: (value) {
                            if (value == 'upload') {
                              showUploadTasks();
                            } else if (value == 'download-batch') {
                              showDownloadTasks();
                            } else {
                              showDownloadTask();
                            }
                          },
                          itemBuilder: (_) => [
                            if (uploadQueue.batch != null)
                              const PopupMenuItem(
                                value: 'upload',
                                child: Text('上传队列'),
                              ),
                            if (downloadQueue.batch != null)
                              const PopupMenuItem(
                                value: 'download-batch',
                                child: Text('下载队列'),
                              ),
                            if (downloadTask != null)
                              const PopupMenuItem(
                                value: 'download',
                                child: Text('最近下载'),
                              ),
                          ],
                          child: SizedBox(
                            width: 30,
                            height: 30,
                            child: Icon(
                              running,
                              size: 19,
                              color:
                                  uploadQueue.running || downloadQueue.running
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                    PopupMenuButton<String>(
                      tooltip: '上传',
                      enabled: !busy && listing != null,
                      onSelected: (value) {
                        if (value == 'folder') {
                          uploadFolder();
                        } else {
                          upload();
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'files',
                          child: Text('上传文件'),
                        ),
                        if (folderPickerSupported(defaultTargetPlatform))
                          const PopupMenuItem(
                            value: 'folder',
                            child: Text('上传文件夹'),
                          ),
                      ],
                      child: const SizedBox(
                        width: 30,
                        height: 30,
                        child: Icon(Icons.upload_outlined, size: 19),
                      ),
                    ),
                  ],
                ),
              ),
              FileBrowserControls(
                search: search,
                showHidden: showHidden,
                descending: descending,
                sort: sort,
                onFilterChanged: _onFilterChanged,
                onToggleHidden: _toggleHidden,
                onToggleDirection: () =>
                    setState(() => _session.descending = !_session.descending),
                onSort: (value) => setState(() => _session.sort = value),
              ),
              if (selecting)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Row(
                    children: [
                      Text(
                        '已选 ${selected.length} 项',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const Spacer(),
                      Tooltip(
                        message: '全选当前筛选结果中的可下载项目',
                        child: TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  selected.addAll(
                                    entries
                                        .where(isSelectableRemoteEntry)
                                        .map((entry) => entry.path),
                                  );
                                }),
                          child: const Text('全选'),
                        ),
                      ),
                      FilledButton(
                        onPressed: busy || selectedCount == 0
                            ? null
                            : downloadSelected,
                        child: Text('下载 $selectedCount 项'),
                      ),
                    ],
                  ),
                ),
              if (busy) const LinearProgressIndicator(minHeight: 2),
              if (busy)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    activity,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              if (scanningFolder)
                TextButton(
                  onPressed: cancelFolderScan
                      ? null
                      : () => setState(() {
                          cancelFolderScan = true;
                          activity = '正在取消扫描…';
                        }),
                  child: Text(cancelFolderScan ? '正在取消…' : '取消扫描'),
                ),
              if (importingFolder)
                TextButton(
                  onPressed: cancelFolderImport ? null : _cancelFolderImport,
                  child: Text(cancelFolderImport ? '正在取消…' : '取消导入'),
                ),
              if (preparingShare)
                TextButton(
                  onPressed: cancelShare ? null : _cancelShare,
                  child: Text(cancelShare ? '正在取消…' : '取消分享'),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 96),
                          child: SingleChildScrollView(
                            child: SelectableText(
                              error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_retry != null && _retryError == error)
                        TextButton.icon(
                          onPressed: () {
                            final action = _retry!;
                            setState(() {
                              _retry = null;
                              _retryError = null;
                            });
                            action();
                          },
                          icon: const Icon(Icons.refresh, size: 16),
                          label: const Text('重试'),
                        ),
                    ],
                  ),
                ),
              const Divider(height: 1),
              Expanded(
                child: listing == null
                    ? Center(child: Text(busy ? '连接 SFTP…' : '无法读取目录'))
                    : entries.isEmpty
                    ? Center(
                        child: Text(
                          listing!.entries.isEmpty
                              ? '此文件夹为空'
                              : '没有匹配项目，请调整搜索或隐藏文件设置',
                        ),
                      )
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return ListTile(
                            dense: true,
                            enabled: !busy,
                            leading: selecting
                                ? Checkbox(
                                    value:
                                        selected.contains(entry.path) &&
                                        isSelectableRemoteEntry(entry),
                                    onChanged: busy ||
                                            !isSelectableRemoteEntry(entry)
                                        ? null
                                        : (_) => setState(() {
                                            if (!selected.remove(entry.path)) {
                                              selected.add(entry.path);
                                            }
                                          }),
                                  )
                                : Icon(
                                    entry.isDirectory
                                        ? Icons.folder_outlined
                                        : entry.isSymlink
                                        ? Icons.link
                                        : Icons.insert_drive_file_outlined,
                                    size: 21,
                                    color: entry.isDirectory
                                        ? Theme.of(context).colorScheme.primary
                                        : null,
                                  ),
                            title: Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${entry.isDirectory ? "" : "${formatSize(entry.size)} · "}${remoteModifiedLabel(entry.modifiedAt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: selecting
                                ? () {
                                    if (!isSelectableRemoteEntry(entry)) return;
                                    setState(() {
                                      if (!selected.remove(entry.path)) {
                                        selected.add(entry.path);
                                      }
                                    });
                                  }
                                : () => entry.isDirectory
                                      ? _manualNavigate(entry.path)
                                      : preview(entry),
                            trailing: RemoteEntryActions(
                              enabled: !busy,
                              isDirectory: entry.isDirectory,
                              onDownload: () => download(entry),
                              onEdit: entry.isDirectory || entry.isSymlink
                                  ? null
                                  : () => editText(entry),
                              onPermissions: entry.isSymlink
                                  ? null
                                  : () => editPermissions(entry),
                              onRename: () => mutateEntry(entry, delete: false),
                              onDelete: () => mutateEntry(entry, delete: true),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
          if (dragging && widget.dropActive && !busy)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Theme.of(context).colorScheme.primaryContainer
                      .withValues(alpha: .93),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '松开上传文件或单个文件夹到\n${listing?.path ?? ""}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
}

bool isMarkdownPreviewName(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.md') ||
      lower.endsWith('.markdown') ||
      lower.endsWith('.mdown');
}

class _FilePreviewDialog extends StatefulWidget {
  final String title;
  final String text;
  final bool markdown;
  final String? openPath;
  const _FilePreviewDialog({
    required this.title,
    required this.text,
    required this.markdown,
    this.openPath,
  });
  @override
  State<_FilePreviewDialog> createState() => _FilePreviewDialogState();
}

class _FilePreviewDialogState extends State<_FilePreviewDialog> {
  late bool preview = widget.markdown;

  Future<void> _openLink(String? href) async {
    final uri = href == null ? null : Uri.tryParse(href);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(widget.title, overflow: TextOverflow.ellipsis)),
          if (widget.markdown)
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('预览')),
                ButtonSegment(value: false, label: Text('源码')),
              ],
              selected: {preview},
              onSelectionChanged: (value) =>
                  setState(() => preview = value.first),
            ),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 520,
        child: preview
            ? Markdown(
                data: widget.text,
                selectable: true,
                padding: const EdgeInsets.all(4),
                styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                  codeblockDecoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  blockquoteDecoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: theme.colorScheme.primary,
                        width: 3,
                      ),
                    ),
                  ),
                ),
                onTapLink: (_, href, _) => _openLink(href),
              )
            : SingleChildScrollView(
                child: SelectableText(
                  widget.text,
                  style: const TextStyle(
                    fontFamily: 'Menlo',
                    fontFamilyFallback: monoFontFallback,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ),
      ),
      actions: [
        if (widget.openPath != null &&
            (Platform.isMacOS || Platform.isWindows || Platform.isLinux))
          TextButton.icon(
            onPressed: () => Process.run(
              Platform.isWindows ? 'explorer' : 'open',
              [widget.openPath!],
            ),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('用系统应用打开'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

const maxInlinePdfBytes = maxInlinePdfPreviewBytes;

bool isPdfPreviewName(String name) => name.toLowerCase().endsWith('.pdf');

class _PdfPreviewDialog extends StatelessWidget {
  final String title;
  final String path;
  const _PdfPreviewDialog({required this.title, required this.path});

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = screen.width >= 960
        ? 920.0
        : (screen.width - 32).clamp(280.0, 920.0).toDouble();
    final height = screen.height >= 780
        ? 720.0
        : (screen.height - 32).clamp(280.0, 720.0).toDouble();
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭预览',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: PdfViewer.file(
                path,
                params: const PdfViewerParams(
                  backgroundColor: Color(0xff171c22),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
