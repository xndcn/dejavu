import 'models.dart';

/// Site configuration binds compiled extensions to board subtrees.
class BoardCatalog {
  BoardCatalog(
    this.siteId,
    Iterable<Board> boards, {
    String? displayName,
    this.bindings = const {},
    this.defaultLenses = const {},
    this.defaultVisibleRootIds = const [],
    List<String>? intelligenceBoardIds,
  }) : displayName = displayName ?? siteId,
       _boards = {for (final board in boards) board.id: board},
       _intelligenceBoardIds = intelligenceBoardIds;

  int _revision = 0;
  int get revision => _revision;
  final String siteId;
  final String displayName;
  final Map<String, Board> _boards;
  final Map<String, Set<String>> bindings;
  final Map<String, String> defaultLenses;

  /// Initial subscriptions. An empty list leaves all roots visible.
  final List<String> defaultVisibleRootIds;
  final List<String>? _intelligenceBoardIds;
  List<Board> get roots =>
      _boards.values.where((b) => b.parentId == null).toList();
  Iterable<Board> get boards => _boards.values;
  Iterable<Board> children(String parent) =>
      boards.where((b) => b.parentId == parent);
  List<String> get intelligenceBoardIds =>
      _intelligenceBoardIds ??
      [if (roots.firstOrNull case final board?) board.id];
  String label(String? id) =>
      _boards[id]?.name ?? (id == null || id.isEmpty ? '未知版块' : '版块 #$id');

  /// Resolves a board identifier or human-readable name/subtitle (case- and
  /// whitespace-insensitive) to a canonical board ID in this catalog.
  String? resolveBoardId(String? input) {
    final trimmed = input?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (_boards.containsKey(trimmed)) return trimmed;
    final stripped = trimmed
        .replaceFirst(RegExp(r'^(版块\s*#|#|fid=)', caseSensitive: false), '')
        .trim();
    if (_boards.containsKey(stripped)) return stripped;
    final needle = _normalizeBoardToken(stripped);
    if (needle.isEmpty) return null;
    for (final board in _boards.values) {
      if (_normalizeBoardToken(board.name) == needle) return board.id;
    }
    for (final board in _boards.values) {
      final sub = board.subtitle;
      if (sub != null && _normalizeBoardToken(sub) == needle) return board.id;
    }
    return null;
  }

  static String _normalizeBoardToken(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  Iterable<String> _ancestors(String id) sync* {
    final seen = <String>{};
    String? current = id;
    while (current != null && seen.add(current)) {
      yield current;
      current = _boards[current]?.parentId;
    }
  }

  String rootOf(String id) => _ancestors(id).last;
  bool supports(String extensionId, String? boardId) {
    final roots = bindings[extensionId];
    return boardId != null &&
        roots != null &&
        _ancestors(boardId).any(roots.contains);
  }

  String? defaultLens(String? boardId) => boardId == null
      ? null
      : _ancestors(boardId).map((id) => defaultLenses[id]).nonNulls.firstOrNull;
  bool register(Iterable<Board> discovered) {
    var changed = false;
    for (final board in discovered) {
      if (board.id.isEmpty || _boards[board.id] == board) continue;
      _boards[board.id] = board;
      changed = true;
    }
    if (changed) _revision++;
    return changed;
  }
}

abstract interface class BoardCatalogSource {
  BoardCatalog get catalog;
}
