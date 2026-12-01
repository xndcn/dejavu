import 'dart:convert';

/// A site-local selection of exact board IDs. Only an explicit all scope is unrestricted.
class BoardScope {
  const BoardScope.all() : ids = null;

  BoardScope.only(Iterable<String> ids) : ids = Set.unmodifiable(ids);

  final Set<String>? ids;
  bool get isAll => ids == null;
  bool includes(String boardId) => ids?.contains(boardId) ?? true;

  /// Existing single-board records use the bare ID. A JSON list also supports
  /// multiple IDs and IDs that would otherwise look like a reserved value.
  factory BoardScope.decode(String value) {
    if (value == 'all') return const BoardScope.all();
    if (value.startsWith('[')) {
      try {
        final list = jsonDecode(value);
        if (list is List && list.every((id) => id is String)) {
          return BoardScope.only(list.cast<String>());
        }
      } on FormatException {
        // A bare board ID can itself begin with a bracket.
      }
    }
    return BoardScope.only([value]);
  }

  String encode() {
    final selected = ids;
    if (selected == null) return 'all';
    if (selected.length == 1 &&
        selected.single != 'all' &&
        !selected.single.startsWith('[')) {
      return selected.single;
    }
    return jsonEncode(selected.toList()..sort());
  }
}
