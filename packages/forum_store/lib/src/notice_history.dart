import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'forum_repository.dart';

enum NoticeFilter { all, unread, read }

typedef NoticeEntry = ({ThreadNotice notice, int? floor, String excerpt});

/// Only the newest two eligible entries travel with a topic. Counts cover the
/// account's entire local history, independent of remote pagination.
class NoticeGroup {
  const NoticeGroup({
    required this.latest,
    required this.total,
    required this.unread,
    required this.preview,
  });

  final ThreadNotice latest;
  final int total;
  final int unread;
  final List<NoticeEntry> preview;
  int get read => total - unread;
}

typedef NoticeHistoryPage = ({List<NoticeEntry> items, int total, int page});

const noticeHistoryPageSize = 20;

NoticeEntry _entry(QueryRow row) {
  final ms = row.read<int>('sort_key');
  return (
    notice: (
      threadId: row.read<String>('thread_id'),
      postId: row.readNullable<String>('post_id'),
      author: row.read<String>('author'),
      title: row.read<String>('title'),
      time: row.read<String>('time_label'),
      postedAtMs: ms > 0 ? ms : null,
      isNew: row.read<bool>('is_new'),
    ),
    floor: row.readNullable<int>('floor'),
    excerpt: (row.readNullable<String>('excerpt') ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim(),
  );
}

const _join = '''
  LEFT JOIN post_cache p ON p.site_id = n.site_id AND p.thread_id = n.thread_id
    AND p.post_id = n.post_id AND p.is_deleted = 0
''';
const _projection = 'p.floor, substr(p.plain_text, 1, 320) AS excerpt';

extension NoticeHistory on ForumRepository {
  Future<InboxPage<NoticeGroup>> loadNoticeGroups(
    String owner, {
    int limit = 50,
    bool onlyNew = false,
  }) async {
    final rows = await db
        .customSelect(
          '''
      WITH topics AS (
        SELECT site_id, owner, thread_id, count(*) AS total, sum(is_new) AS unread,
               max(sort_key) AS latest
        FROM thread_notice WHERE site_id = ? AND owner = ?
        GROUP BY thread_id
        HAVING sum(is_new) >= ?
        ORDER BY latest DESC, thread_id DESC LIMIT ?
      ), ranked AS (
        SELECT n.*, t.total, t.unread, t.latest,
          row_number() OVER (PARTITION BY n.thread_id ORDER BY n.sort_key DESC, n.notice_key DESC) AS recent,
          row_number() OVER (PARTITION BY n.thread_id ORDER BY n.is_new DESC, n.sort_key DESC, n.notice_key DESC) AS priority
        FROM topics t JOIN thread_notice n USING (site_id,owner,thread_id)
      )
      SELECT n.*, $_projection FROM ranked n $_join
      WHERE n.recent = 1 OR (n.priority <= 2 AND (n.unread = 0 OR n.is_new = 1))
      ORDER BY n.latest DESC, n.thread_id DESC, n.recent
    ''',
          variables: [
            Variable.withString(siteId),
            Variable.withString(owner),
            Variable.withInt(onlyNew ? 1 : 0),
            Variable.withInt(limit + 1),
          ],
        )
        .get();
    final groups = <NoticeGroup>[];
    for (final row in rows) {
      final entry = _entry(row);
      if (row.read<int>('recent') == 1) {
        if (groups.length == limit) return (items: groups, hasMore: true);
        groups.add(
          NoticeGroup(
            latest: entry.notice,
            total: row.read<int>('total'),
            unread: row.read<int>('unread'),
            preview: [],
          ),
        );
      }
      if (groups.last.unread == 0 || entry.notice.isNew) {
        groups.last.preview.add(entry);
      }
    }
    return (items: groups, hasMore: false);
  }

  /// Read a bounded page without decoding HTML or fetching missing posts.
  /// When a visit moves entries out of the unread filter, follow the opened
  /// identity into its new page instead of returning to the top of the thread.
  Future<NoticeHistoryPage> loadNoticeHistory(
    String owner,
    String threadId, {
    NoticeFilter filter = NoticeFilter.all,
    int page = 1,
    bool oldestFirst = false,
    String query = '',
    bool privacy = false,
    String? anchorKey,
  }) async {
    final term = query.trim();
    final args = <Variable<Object>>[
      Variable.withString(siteId),
      Variable.withString(owner),
      Variable.withString(threadId),
    ];
    final state = switch (filter) {
      NoticeFilter.all => '',
      NoticeFilter.unread => 'AND n.is_new = 1',
      NoticeFilter.read => 'AND n.is_new = 0',
    };
    var search = '';
    if (term.isNotEmpty) {
      final fields = [
        'n.time_label',
        "strftime('%Y-%m-%d %H:%M', nullif(n.sort_key, 0) / 1000, 'unixepoch', 'localtime')",
        if (!privacy) ...['n.author', 'p.plain_text', "'#' || p.floor"],
      ];
      search =
          'AND (${fields.map((f) => 'instr(lower($f), lower(?)) > 0').join(' OR ')})';
      args.addAll(List.filled(fields.length, Variable.withString(term)));
    }
    final where =
        'WHERE n.site_id = ? AND n.owner = ? AND n.thread_id = ? $state $search';
    final dir = oldestFirst ? 'ASC' : 'DESC';
    final order = 'n.sort_key $dir, n.notice_key $dir';
    final countFrom =
        'FROM thread_notice n ${term.isEmpty || privacy ? '' : _join} $where';
    return db.transaction(() async {
      final total =
          (await db
                  .customSelect(
                    'SELECT count(*) AS total $countFrom',
                    variables: args,
                  )
                  .getSingle())
              .read<int>('total');
      if (total == 0) return (items: <NoticeEntry>[], total: 0, page: 1);
      var current = page.clamp(
        1,
        (total + noticeHistoryPageSize - 1) ~/ noticeHistoryPageSize,
      );
      if (anchorKey != null) {
        final pos = await db
            .customSelect(
              '''
          SELECT pos FROM (
            SELECT n.notice_key, row_number() OVER (ORDER BY $order) AS pos $countFrom
          ) WHERE notice_key = ?
        ''',
              variables: [...args, Variable.withString(anchorKey)],
            )
            .getSingleOrNull();
        if (pos != null) {
          current = (pos.read<int>('pos') - 1) ~/ noticeHistoryPageSize + 1;
        }
      }
      final rows = await db
          .customSelect(
            '''
        SELECT n.*, $_projection FROM thread_notice n $_join $where
        ORDER BY $order LIMIT ? OFFSET ?
      ''',
            variables: [
              ...args,
              Variable.withInt(noticeHistoryPageSize),
              Variable.withInt((current - 1) * noticeHistoryPageSize),
            ],
          )
          .get();
      return (items: rows.map(_entry).toList(), total: total, page: current);
    });
  }
}
