/// Explicit Linux-only capture. Replay and CI never import this entry point.
library;

import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import 'simulated_forum/capture.dart';

// PersistCookieJar may try to discard expired entries while restoring them.
// Never let such cleanup or response cookies change the running client's jar.
final class _ReadOnlyStorage extends FileStorage {
  _ReadOnlyStorage(super.dir);
  @override
  Future<void> delete(String key) async {}
  @override
  Future<void> deleteAll(List<String> keys) async {}
  @override
  Future<void> write(String key, String value) async {}
}

DateTime _midnight(String day) {
  final date = DateTime.tryParse('${day}T00:00:00Z');
  if (date == null || date.toIso8601String().split('T').first != day) {
    throw const FormatException('Expected YYYY-MM-DD');
  }
  return date.subtract(const Duration(hours: 8));
}

Future<void> main(List<String> args) async {
  if (args.length != 2 || !Platform.isLinux) {
    stderr.writeln(
      'Usage on Linux: dart run apps/dejavu/tool/capture_forum.dart FIRST_DAY LAST_DAY (YYYY-MM-DD, UTC+8, inclusive)',
    );
    if (args.singleOrNull != '--help') exitCode = 2;
    return;
  }
  try {
    final capture = ForumCapture(
      from: _midnight(args[0]),
      until: _midnight(args[1]).add(const Duration(days: 1)),
    );
    if (capture.until.isAfter(DateTime.now())) {
      throw const FormatException(
        'Only complete calendar days can be captured',
      );
    }
    final home = Platform.environment['HOME']!;
    final dir = Directory(
      '$home/.local/share/com.dejavu.reader.dejavu/cookies',
    );
    if (!await dir.exists()) throw const AuthRequiredException();
    final stored = PersistCookieJar(storage: _ReadOnlyStorage(dir.path));
    final uri = Uri.parse('https://www.4d4y.com/forum/');
    final jar = CookieJar();
    await jar.saveFromResponse(uri, await stored.loadForRequest(uri));
    final adapter = Discuz7Adapter(cookieJar: jar);
    final scheduler = RequestScheduler(
      maxConcurrent: 1,
      minSpacing: const Duration(milliseconds: 400),
      maxSpacing: const Duration(milliseconds: 650),
      maxRateLimitRetries: 0,
    );
    try {
      if (await adapter.restoreSession() == null) {
        throw const AuthRequiredException();
      }
      final candidates = await findCandidates(adapter, scheduler, capture);
      var denied = 0;
      for (final t in candidates) {
        try {
          final pages = await windowPages(adapter, scheduler, t, capture.from);
          capture.add(t, pages);
        } on ForbiddenException {
          denied++;
        }
      }
      final bytes = capture.encode();
      final parent = Directory('$home/.local/share/dejavu-labs');
      await parent.create(recursive: true);
      final private = await parent.createTemp('4d4y-');
      final file = File('${private.path}/${args.join("_")}.snapshot.json.gz');
      await file.create(exclusive: true);
      if ((await Process.run('chmod', ['600', file.path])).exitCode != 0) {
        throw const FileSystemException();
      }
      await file.writeAsBytes(bytes, flush: true);
      stdout.writeln(
        'candidates=${candidates.length} inaccessible=$denied threads=${capture.threadCount} posts=${capture.postCount} excludedLaterEdits=${capture.laterEdits} undated=${capture.missingTime}',
      );
      stdout.writeln(file.path);
    } finally {
      scheduler.close();
      await adapter.close();
    }
  } on FormatException {
    stderr.writeln(
      'Invalid dates or inconsistent forum data. No snapshot published.',
    );
    exitCode = 2;
  } catch (e) {
    stderr.writeln('Capture stopped (${e.runtimeType}).');
    exitCode = 1;
  }
}

/// List creation dates are date-only markers, stored as UTC midnight.
/// Read from the newest page to include threads bumped after the cutoff.
Future<List<ThreadSummary>> findCandidates(
  Discuz7Adapter adapter,
  RequestScheduler scheduler,
  ForumCapture window,
) async {
  final result = <String, ThreadSummary>{};
  final untilDay = window.until.add(const Duration(hours: 8));
  final boards = adapter.catalog.boards.toList();
  for (final board in boards) {
    var oldPages = 0;
    for (var n = 1; ; n++) {
      final list = await scheduler.schedule(
        () => adapter.fetchThreadList(board.id, page: n),
      );
      if (list.page != n) throw const ParseException('Unexpected list page');
      var recent = false;
      for (final t in list.threads) {
        if (t.lastPostAt.isBefore(window.from)) continue;
        if (!t.isSticky) recent = true;
        if (t.createdDate.isBefore(untilDay)) {
          if (!t.isSticky || !result.containsKey(t.id)) result[t.id] = t;
        }
      }
      oldPages = recent ? 0 : oldPages + 1;
      if (n >= list.totalPages || oldPages >= 2) break;
    }
  }
  return result.values.toList();
}

/// Walk backwards from the tail. Old threads may have thousands of pages.
Future<List<ThreadPage>> windowPages(
  ForumAdapter adapter,
  RequestScheduler scheduler,
  ThreadSummary t,
  DateTime from,
) async {
  Future<ThreadPage> read(PageLocator at) =>
      scheduler.schedule(() => adapter.fetchThreadPage(t.id, at));
  var page = await read(
    t.replyCount >= 50 ? const LastPage() : const PageNumber(1),
  );
  if (page.page < page.totalPages) {
    page = await read(PageNumber(page.totalPages));
  }
  final pages = <ThreadPage>[];
  while (true) {
    if (page.posts.isEmpty) throw const ParseException('Empty page');
    pages.add(page);
    if (page.page == 1 ||
        page.posts.any(
          (p) =>
              p.postedAt.millisecondsSinceEpoch != 0 &&
              p.postedAt.isBefore(from),
        )) {
      return pages;
    }
    final previous = page.page - 1;
    page = await read(PageNumber(previous));
    if (page.page != previous) {
      throw const ParseException('Unexpected thread page');
    }
  }
}
