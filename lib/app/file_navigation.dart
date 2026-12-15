import 'package:flutter/foundation.dart';

import '../features/file_browser_filter.dart';
import '../src/rust/api/client.dart' as native;
import 'directory_history.dart';

class FileNavigationIntent {
  final String target;
  final int seq;
  final bool automatic;
  final int? historyIndex;
  final bool fallbackOnError;
  final bool initialFallback;
  const FileNavigationIntent({
    required this.target,
    required this.seq,
    required this.automatic,
    this.historyIndex,
    this.fallbackOnError = false,
    this.initialFallback = false,
  });
}

/// Navigation, listing and selection state owned by one live connection
/// instance so pane remounts do not lose follow intent or selection.
class FileNavigationState {
  final String connectionId;
  FileNavigationState(this.connectionId);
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
  FileNavigationIntent? active;
  FileNavigationIntent? pending;
  VoidCallback? onChanged;
}

final Map<String, FileNavigationState> _fileNavigationStates = {};

FileNavigationState fileNavigationStateFor(String connectionId) =>
    _fileNavigationStates.putIfAbsent(
      connectionId,
      () => FileNavigationState(connectionId),
    );

/// Ends the session-scoped file navigation state when its connection closes.
void discardFilePaneState(String connectionId) {
  final state = _fileNavigationStates.remove(connectionId);
  if (state == null) return;
  state.disposed = true;
  state.onChanged = null;
}

bool isSelectableRemoteEntry(native.RemoteEntry entry) =>
    !entry.isSymlink && entry.name != '.' && entry.name != '..';
