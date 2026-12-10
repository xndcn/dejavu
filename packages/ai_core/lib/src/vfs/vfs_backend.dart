/// Pure-Dart virtual filesystem contract, entry models, and in-memory `/tmp`
/// overlay used by [VirtualShell] and [ForumVfs].
library;

/// Canonical normalized POSIX path helpers for virtual filesystems.
abstract final class VfsPath {
  /// Normalizes [raw] against [cwd], collapsing `.` / `..` and duplicate `/`.
  static String normalize(String raw, {String cwd = '/'}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return _clean(cwd);
    final combined = trimmed.startsWith('/') ? trimmed : '$cwd/$trimmed';
    return _clean(combined);
  }

  static String _clean(String path) {
    final segments = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isNotEmpty) segments.removeLast();
      } else {
        segments.add(part);
      }
    }
    return '/${segments.join('/')}';
  }

  /// Splits normalized [path] into path segments (`/` => `[]`).
  static List<String> segments(String path) {
    final norm = _clean(path);
    if (norm == '/') return const <String>[];
    return norm.substring(1).split('/');
  }

  /// Parent directory of [path] (`/` => `/`).
  static String dirname(String path) {
    final segs = segments(path);
    if (segs.length <= 1) return '/';
    return '/${segs.sublist(0, segs.length - 1).join('/')}';
  }

  /// Final component of [path] (`/` => `/`).
  static String basename(String path) {
    final segs = segments(path);
    if (segs.isEmpty) return '/';
    return segs.last;
  }

  /// Whether [path] is inside the writable `/tmp` scratch area.
  static bool isWritableTmp(String path) {
    final norm = _clean(path);
    return norm == '/tmp' || norm.startsWith('/tmp/');
  }

  /// Matches a simple shell glob pattern (`*`, `?`) against [text].
  static bool matchGlob(String pattern, String text) {
    final buf = StringBuffer('^');
    for (var i = 0; i < pattern.length; i++) {
      final ch = pattern[i];
      switch (ch) {
        case '*':
          buf.write('.*');
        case '?':
          buf.write('.');
        case r'\':
        case '.':
        case '+':
        case '^':
        case r'$':
        case '(':
        case ')':
        case '[':
        case ']':
        case '{':
        case '}':
        case '|':
          buf.write(r'\');
          buf.write(ch);
        default:
          buf.write(ch);
      }
    }
    buf.write(r'$');
    return RegExp(buf.toString()).hasMatch(text);
  }
}

/// Kind of a virtual filesystem node.
enum VfsNodeType { file, directory }

/// Metadata for a single directory entry or stat result.
final class VfsEntry {
  const VfsEntry({
    required this.name,
    required this.path,
    required this.type,
    this.size = 0,
    this.summary,
  });

  final String name;
  final String path;
  final VfsNodeType type;
  final int size;
  final String? summary;

  bool get isDirectory => type == VfsNodeType.directory;
  bool get isFile => type == VfsNodeType.file;
}

/// Single grep/search hit returned by optional backend-accelerated search.
final class VfsSearchHit {
  const VfsSearchHit({
    required this.path,
    required this.lineNumber,
    required this.line,
  });

  final String path;
  final int lineNumber;
  final String line;
}

/// Error raised by [VfsBackend] with POSIX-style code (`ENOENT`, `EROFS`,
/// `EISDIR`, `ENOTDIR`, `EACCES`, `ENOSPC`).
final class VfsException implements Exception {
  const VfsException(this.code, this.message, {this.path});

  final String code;
  final String message;
  final String? path;

  @override
  String toString() =>
      path == null ? '$code: $message' : '$code: $path: $message';
}

/// Abstract async virtual filesystem interface inspired by `just-bash`
/// (`IFileSystem`) plus optional backend search pushdown.
abstract class VfsBackend {
  /// Returns node metadata for normalized [path], or `null` when missing.
  Future<VfsEntry?> stat(String path);

  /// Lists immediate children of directory [path].
  Future<List<VfsEntry>> listDir(String path);

  /// Reads UTF-8 file contents at [path]. Throws [VfsException] if missing or
  /// if [path] is a directory.
  Future<String> readFile(String path);

  /// Writes UTF-8 [content] to [path] (creating parent directories inside
  /// writable mounts). Throws `EROFS` on read-only mounts.
  Future<void> writeFile(String path, String content, {bool append = false});

  /// Creates a directory inside writable mounts.
  Future<void> mkdir(String path, {bool recursive = false});

  /// Removes a file or directory inside writable mounts.
  Future<void> remove(String path, {bool recursive = false});

  /// Optional policy check invoked before recursive `grep -r` or `find` walks.
  /// Returns a non-null actionable message to deny overly broad scans (e.g. `/`).
  String? policyDenialForRecursiveWalk(String path, String command) => null;

  /// Optional backend-accelerated search hook (e.g. SQLite FTS5 pushdown).
  /// Return `null` to let [VirtualShell] fall back to walking files via
  /// [listDir] + [readFile].
  Future<List<VfsSearchHit>?> searchAccelerated({
    required String rootPath,
    required String pattern,
    required bool ignoreCase,
    required bool isRegex,
    required int maxMatches,
  }) async => null;
}

/// Pure in-memory writable scratch store mounted at `/tmp`.
class MemoryScratchFs {
  MemoryScratchFs({
    this.maxTotalBytes = 4 * 1024 * 1024,
    this.maxFileCount = 128,
  });

  final int maxTotalBytes;
  final int maxFileCount;

  final Map<String, String> _files = <String, String>{};
  final Set<String> _dirs = <String>{'/tmp'};
  int _totalBytes = 0;

  Map<String, String> get files => Map<String, String>.unmodifiable(_files);

  VfsEntry? stat(String rawPath) {
    final path = VfsPath.normalize(rawPath);
    if (_dirs.contains(path)) {
      return VfsEntry(
        name: VfsPath.basename(path),
        path: path,
        type: VfsNodeType.directory,
      );
    }
    final content = _files[path];
    if (content != null) {
      return VfsEntry(
        name: VfsPath.basename(path),
        path: path,
        type: VfsNodeType.file,
        size: content.length,
      );
    }
    return null;
  }

  List<VfsEntry> listDir(String rawPath) {
    final dir = VfsPath.normalize(rawPath);
    if (!_dirs.contains(dir)) {
      throw VfsException('ENOENT', 'No such directory', path: dir);
    }
    final prefix = '$dir/';
    final children = <String, VfsEntry>{};
    for (final d in _dirs) {
      if (d == dir || !d.startsWith(prefix)) continue;
      final rest = d.substring(prefix.length);
      final name = rest.split('/').first;
      children.putIfAbsent(
        name,
        () => VfsEntry(
          name: name,
          path: '$dir/$name',
          type: VfsNodeType.directory,
        ),
      );
    }
    for (final e in _files.entries) {
      if (!e.key.startsWith(prefix)) continue;
      final rest = e.key.substring(prefix.length);
      if (rest.contains('/')) {
        final name = rest.split('/').first;
        children.putIfAbsent(
          name,
          () => VfsEntry(
            name: name,
            path: '$dir/$name',
            type: VfsNodeType.directory,
          ),
        );
      } else {
        children[rest] = VfsEntry(
          name: rest,
          path: e.key,
          type: VfsNodeType.file,
          size: e.value.length,
        );
      }
    }
    final result = children.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  String readFile(String rawPath) {
    final path = VfsPath.normalize(rawPath);
    if (_dirs.contains(path)) {
      throw VfsException('EISDIR', 'Is a directory', path: path);
    }
    final content = _files[path];
    if (content == null) {
      throw VfsException('ENOENT', 'No such file', path: path);
    }
    return content;
  }

  void writeFile(String rawPath, String content, {bool append = false}) {
    final path = VfsPath.normalize(rawPath);
    if (!VfsPath.isWritableTmp(path) || path == '/tmp') {
      throw VfsException(
        'EROFS',
        'Only files under /tmp/ are writable',
        path: path,
      );
    }
    if (_dirs.contains(path)) {
      throw VfsException('EISDIR', 'Cannot overwrite directory', path: path);
    }
    final existing = _files[path];
    if (existing == null && _files.length >= maxFileCount) {
      throw VfsException(
        'ENOSPC',
        'Scratch workspace file limit ($maxFileCount) reached',
        path: path,
      );
    }
    final nextContent = append && existing != null
        ? '$existing$content'
        : content;
    final nextTotal =
        _totalBytes - (existing?.length ?? 0) + nextContent.length;
    if (nextTotal > maxTotalBytes) {
      throw VfsException(
        'ENOSPC',
        'Scratch workspace memory limit exceeded',
        path: path,
      );
    }
    // Ensure parent directories inside /tmp exist.
    final parent = VfsPath.dirname(path);
    mkdir(parent, recursive: true);
    _files[path] = nextContent;
    _totalBytes = nextTotal;
  }

  void mkdir(String rawPath, {bool recursive = false}) {
    final path = VfsPath.normalize(rawPath);
    if (!VfsPath.isWritableTmp(path)) {
      throw VfsException(
        'EROFS',
        'Only directories under /tmp/ can be created',
        path: path,
      );
    }
    if (_files.containsKey(path)) {
      throw VfsException('EEXIST', 'File exists', path: path);
    }
    if (_dirs.contains(path)) return;
    final parent = VfsPath.dirname(path);
    if (!_dirs.contains(parent)) {
      if (!recursive) {
        throw VfsException(
          'ENOENT',
          'Parent directory does not exist',
          path: path,
        );
      }
      mkdir(parent, recursive: true);
    }
    _dirs.add(path);
  }

  void remove(String rawPath, {bool recursive = false}) {
    final path = VfsPath.normalize(rawPath);
    if (!VfsPath.isWritableTmp(path) || path == '/tmp') {
      throw VfsException(
        'EROFS',
        'Only entries under /tmp/ can be removed',
        path: path,
      );
    }
    if (_files.containsKey(path)) {
      final removed = _files.remove(path)!;
      _totalBytes -= removed.length;
      return;
    }
    if (_dirs.contains(path)) {
      final prefix = '$path/';
      final hasChildren =
          _files.keys.any((k) => k.startsWith(prefix)) ||
          _dirs.any((d) => d.startsWith(prefix));
      if (hasChildren && !recursive) {
        throw VfsException('ENOTEMPTY', 'Directory not empty', path: path);
      }
      final fileKeys = _files.keys.where((k) => k.startsWith(prefix)).toList();
      for (final k in fileKeys) {
        _totalBytes -= _files.remove(k)!.length;
      }
      _dirs.removeWhere((d) => d == path || d.startsWith(prefix));
      return;
    }
    throw VfsException('ENOENT', 'No such file or directory', path: path);
  }
}

/// Simple static in-memory VFS backend for unit testing [VirtualShell] cleanly.
class StaticMemoryVfs extends VfsBackend {
  StaticMemoryVfs({
    Map<String, String> initialFiles = const <String, String>{},
    MemoryScratchFs? scratch,
  }) : scratch = scratch ?? MemoryScratchFs() {
    for (final e in initialFiles.entries) {
      final norm = VfsPath.normalize(e.key);
      if (VfsPath.isWritableTmp(norm)) {
        this.scratch.writeFile(norm, e.value);
      } else {
        _roFiles[norm] = e.value;
        var parent = VfsPath.dirname(norm);
        while (true) {
          _roDirs.add(parent);
          if (parent == '/') break;
          parent = VfsPath.dirname(parent);
        }
      }
    }
  }

  final MemoryScratchFs scratch;
  final Map<String, String> _roFiles = <String, String>{};
  final Set<String> _roDirs = <String>{'/', '/tmp'};

  @override
  Future<VfsEntry?> stat(String path) async {
    final norm = VfsPath.normalize(path);
    if (VfsPath.isWritableTmp(norm)) return scratch.stat(norm);
    if (_roDirs.contains(norm)) {
      return VfsEntry(
        name: VfsPath.basename(norm),
        path: norm,
        type: VfsNodeType.directory,
      );
    }
    final content = _roFiles[norm];
    if (content != null) {
      return VfsEntry(
        name: VfsPath.basename(norm),
        path: norm,
        type: VfsNodeType.file,
        size: content.length,
      );
    }
    return null;
  }

  @override
  Future<List<VfsEntry>> listDir(String path) async {
    final norm = VfsPath.normalize(path);
    if (VfsPath.isWritableTmp(norm)) return scratch.listDir(norm);
    if (!_roDirs.contains(norm)) {
      throw VfsException('ENOENT', 'No such directory', path: norm);
    }
    final prefix = norm == '/' ? '/' : '$norm/';
    final children = <String, VfsEntry>{};
    for (final d in _roDirs) {
      if (d == norm || !d.startsWith(prefix)) continue;
      final rest = d.substring(prefix.length);
      final name = rest.split('/').first;
      children.putIfAbsent(
        name,
        () => VfsEntry(
          name: name,
          path: norm == '/' ? '/$name' : '$norm/$name',
          type: VfsNodeType.directory,
        ),
      );
    }
    for (final e in _roFiles.entries) {
      if (!e.key.startsWith(prefix)) continue;
      final rest = e.key.substring(prefix.length);
      if (!rest.contains('/')) {
        children[rest] = VfsEntry(
          name: rest,
          path: e.key,
          type: VfsNodeType.file,
          size: e.value.length,
        );
      }
    }
    final result = children.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  @override
  Future<String> readFile(String path) async {
    final norm = VfsPath.normalize(path);
    if (VfsPath.isWritableTmp(norm)) return scratch.readFile(norm);
    if (_roDirs.contains(norm)) {
      throw VfsException('EISDIR', 'Is a directory', path: norm);
    }
    final content = _roFiles[norm];
    if (content == null) {
      throw VfsException('ENOENT', 'No such file', path: norm);
    }
    return content;
  }

  @override
  Future<void> writeFile(
    String path,
    String content, {
    bool append = false,
  }) async {
    scratch.writeFile(path, content, append: append);
  }

  @override
  Future<void> mkdir(String path, {bool recursive = false}) async {
    scratch.mkdir(path, recursive: recursive);
  }

  @override
  Future<void> remove(String path, {bool recursive = false}) async {
    scratch.remove(path, recursive: recursive);
  }
}
