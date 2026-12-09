/// Immutable search view over a terminal snapshot. The lowercase copy and the
/// last result are reused so dialog rebuilds do not rescan the history.
class TerminalSearchIndex {
  final List<String> lines;
  List<String>? _lower;
  String? _lastKey;
  List<int>? _lastResult;

  TerminalSearchIndex(Iterable<String> snapshot)
    : lines = List.unmodifiable(snapshot);

  List<int> search(String rawQuery, {required bool caseSensitive}) {
    final needle = caseSensitive ? rawQuery : rawQuery.toLowerCase();
    if (needle.isEmpty) return const [];
    final key = '${caseSensitive ? 1 : 0}\u0000$needle';
    final cached = _lastResult;
    if (_lastKey == key && cached != null) return cached;
    final source = caseSensitive
        ? lines
        : (_lower ??= [for (final line in lines) line.toLowerCase()]);
    final matches = <int>[];
    for (var index = 0; index < source.length; index++) {
      if (source[index].contains(needle)) matches.add(index);
    }
    _lastKey = key;
    _lastResult = matches;
    return matches;
  }
}
