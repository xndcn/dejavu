import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';
import 'reparser.dart';
import 'revalidation_policy.dart';

const kProtectedTables = {
  'read_state',
  'reading_activity',
  'ai_summary',
  'ai_thread_gist',
  'ai_image_reading',
  'local_image_text',
  'local_image_source',
  'ai_daily_digest',
  'ai_living_artifact',
  'llm_usage_log',
  'forum_favorite_thread',
  'local_post_note',
  'local_post_highlight',
  'compose_draft',
  'my_thread_mirror',
  'my_post_mirror',
  'authored_post_source',
};
const kEvictableTables = {'post_cache', 'thread_page'};
const _cacheTables = {
  ...kEvictableTables,
  'thread_meta',
  'thread_stat_snapshot',
  'ai_hot_radar',
  'user_profile_cache',
};
const _descriptions = {
  'post_cache': '楼层原文与 Content IR',
  'thread_page': '帖子分页索引',
  'thread_meta': '帖子列表元数据',
  'thread_stat_snapshot': '回复与浏览数快照',
  'ai_hot_radar': '热帖雷达缓存',
  'user_profile_cache': '成员档案缓存',
  'read_state': '阅读断点',
  'reading_activity': '阅读活动',
  'ai_image_reading': 'AI 读图档案',
  'local_image_text': '图片文字档案',
  'local_image_source': '图片文字来源',
  'ai_summary': '已保存摘要',
  'ai_thread_gist': '列表微摘要缓存',
  'ai_daily_digest': '社区简报',
  'ai_living_artifact': 'AI 活档案（日报/专题/问答）',
  'llm_usage_log': '模型用量账本',
  'forum_favorite_thread': '4D4Y 主题收藏镜像',
  'local_post_note': '本机楼层永久快照与批注',
  'local_post_highlight': '本机楼层多色划线与句级批注',
  'compose_draft': '本机发帖与回帖草稿',
  'my_thread_mirror': '4D4Y 我的已发主题镜像',
  'my_post_mirror': '4D4Y 我的已发回帖镜像',
  'authored_post_source': '本机发帖 Markdown 源码索引',
};

typedef TableStorageStat = ({
  String tableName,
  int rowCount,
  int estimatedBytes,
  String category,
  String description,
});
typedef PagedTableRows = ({List<Map<String, Object?>> rows, int total});
typedef SwrFreshnessEntry = ({
  String key,
  DateTime fetchedAt,
  int? remainingSeconds,
  bool stale,
});

class StorageInspector {
  StorageInspector(this.db);
  final DejavuDatabase db;

  TableInfo<Table, dynamic> _table(String name) {
    if (!_descriptions.containsKey(name)) {
      throw ArgumentError.value(name, 'tableName');
    }
    return db.allTables.firstWhere((t) => t.actualTableName == name);
  }

  Future<List<TableStorageStat>> listTableStats() => db.transaction(() async {
    final stats = <TableStorageStat>[];
    for (final entry in _descriptions.entries) {
      final name = entry.key;
      final columns = _table(name).$columns;
      final sizes = columns
          .map((c) => 'COALESCE(length(cast("${c.$name}" as blob)),0)')
          .join('+');
      final row = await db
          .customSelect(
            'SELECT count(*) n, coalesce(sum($sizes),0) bytes FROM "$name"',
          )
          .getSingle();
      stats.add((
        tableName: name,
        rowCount: row.read<int>('n'),
        estimatedBytes: row.read<int>('bytes'),
        category: kEvictableTables.contains(name)
            ? 'evictable'
            : kProtectedTables.contains(name)
            ? 'protected'
            : 'cache',
        description: entry.value,
      ));
    }
    return stats;
  });

  Future<PagedTableRows> queryTableRows(
    String tableName, {
    String? search,
    int limit = 30,
    int offset = 0,
  }) async {
    final columns = _table(tableName).$columns;
    if (limit < 1 || limit > 100 || offset < 0) throw ArgumentError('分页范围无效');
    final filtering = search != null && search.isNotEmpty;
    final conditions = [
      if (tableName == 'compose_draft') "site_id NOT LIKE 'pm:%'",
      if (filtering)
        '(${columns.map((c) => 'instr(lower(cast("${c.$name}" as text)),lower(?1)) > 0').join(' OR ')})',
    ];
    final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
    final variables = [if (filtering) Variable.withString(search)];
    return db.transaction(() async {
      final count = await db
          .customSelect(
            'SELECT count(*) n FROM "$tableName" $where',
            variables: variables,
          )
          .getSingle();
      final page = await db
          .customSelect(
            'SELECT * FROM "$tableName" $where ORDER BY rowid LIMIT ? OFFSET ?',
            variables: [
              ...variables,
              Variable.withInt(limit),
              Variable.withInt(offset),
            ],
          )
          .get();
      return (
        rows: page.map((r) => r.data).toList(),
        total: count.read<int>('n'),
      );
    });
  }

  Future<PostCacheRow?> loadPostForInspection(String siteId, String postId) =>
      (db.select(db.postCacheTable)
            ..where((t) => t.siteId.equals(siteId) & t.postId.equals(postId)))
          .getSingleOrNull();

  Future<ThreadMetaRow?> threadMeta(String siteId, String threadId) =>
      (db.select(db.threadMetaTable)..where(
            (r) => r.siteId.equals(siteId) & r.threadId.equals(threadId),
          ))
          .getSingleOrNull();

  Future<List<PostCacheRow>> threadPosts(String siteId, String threadId) =>
      (db.select(db.postCacheTable)
            ..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
          .get();
  Future<List<({String id, String title, String boardId})>> cachedThreads(
    String siteId, {
    String search = '',
    int offset = 0,
  }) async {
    final rows = await db
        .customSelect(
          '''
      SELECT p.thread_id id,coalesce(m.title,p.thread_id) title, coalesce(m.board_id,'') board FROM post_cache p
      LEFT JOIN thread_meta m ON p.site_id=m.site_id AND p.thread_id=m.thread_id
      WHERE p.site_id=? AND NOT p.is_deleted AND (instr(p.thread_id,?)>0 OR instr(lower(m.title),lower(?))>0)
      GROUP BY p.thread_id ORDER BY max(p.fetched_at_ms) DESC,p.thread_id LIMIT 30 OFFSET ?
    ''',
          variables: [
            Variable.withString(siteId),
            Variable.withString(search),
            Variable.withString(search),
            Variable.withInt(offset),
          ],
        )
        .get();
    return rows
        .map(
          (r) => (
            id: r.read<String>('id'),
            title: r.read<String>('title'),
            boardId: r.read<String>('board'),
          ),
        )
        .toList();
  }

  Future<int> clearCacheTable(String tableName) async {
    if (kProtectedTables.contains(tableName) ||
        !_cacheTables.contains(tableName)) {
      throw ArgumentError.value(tableName, 'tableName');
    }
    if (tableName == 'thread_meta') {
      return db.transaction(() async {
        await db.customUpdate(
          'DELETE FROM "board_list_page_cache"',
          updates: {db.boardListPageTable},
        );
        return db.customUpdate(
          'DELETE FROM "$tableName"',
          updates: {_table(tableName)},
        );
      });
    }
    return db.customUpdate(
      'DELETE FROM "$tableName"',
      updates: {_table(tableName)},
    );
  }

  Future<void> clearThreadCache(
    String siteId,
    String threadId,
  ) => db.transaction(() async {
    await (db.delete(db.postCacheTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
    await (db.delete(db.threadPageTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
  });

  Future<void> applyReparsedPost(
    String siteId,
    String postId,
    ReparsedPost reparsed,
    int parserVersion, {
    String? expectedHtml,
  }) async {
    final changed =
        await (db.update(db.postCacheTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.postId.equals(postId) &
                  (expectedHtml == null
                      ? const Constant(true)
                      : t.rawHtml.equals(expectedHtml)),
            ))
            .write(
              PostCacheTableCompanion(
                contentJson: Value(ContentCodec.encode(reparsed.content)),
                contentHash: Value(reparsed.contentHash),
                parserVersion: Value(parserVersion),
                editedAtMs: Value(reparsed.editedAt?.millisecondsSinceEpoch),
                editNote: Value(reparsed.editNote),
                clientTag: Value(reparsed.clientTag),
                clientTagUrl: Value(reparsed.clientTagUrl),
              ),
            );
    if (changed != 1) throw StateError('楼层缓存已变化，请重新预览');
  }

  Future<List<SwrFreshnessEntry>> inspectSwrFreshness(
    String siteId, {
    RevalidationPolicy policy = const RevalidationPolicy(),
    int limit = 20,
  }) async {
    final rows = await db
        .customSelect(
          """
      SELECT 'thread' kind,p.thread_id id,p.page,p.fetched_at_ms ts,m.total_pages total FROM thread_page p
      LEFT JOIN thread_meta m ON m.site_id=p.site_id AND m.thread_id=p.thread_id WHERE p.site_id=?1
      UNION ALL SELECT 'list',board_id,list_page,max(list_fetched_at_ms),null FROM thread_meta
      WHERE site_id=?1 AND list_fetched_at_ms IS NOT NULL AND list_page IS NOT NULL GROUP BY board_id,list_page
      ORDER BY ts DESC LIMIT ?2
    """,
          variables: [
            Variable.withString(siteId),
            Variable.withInt(limit.clamp(0, 100)),
          ],
        )
        .get();
    final now = DateTime.now().toUtc();
    return rows.map((r) {
      final page = r.read<int>('page');
      final kind = r.read<String>('kind');
      final at = DateTime.fromMillisecondsSinceEpoch(
        r.read<int>('ts'),
        isUtc: true,
      );
      final ttl = kind == 'list'
          ? (page == 1 ? policy.listFirstPageTtl : null)
          : (page >= (r.readNullable<int>('total') ?? 0x7fffffff)
                ? policy.threadLastPageTtl
                : policy.threadOtherPageTtl);
      final left = ttl == null ? null : at.add(ttl).difference(now);
      return (
        key: '$kind/${r.read<String>('id')}/$page',
        fetchedAt: at,
        remainingSeconds: left?.inSeconds,
        stale: left?.isNegative ?? false,
      );
    }).toList();
  }
}

extension InspectablePost on PostCacheRow {
  Post get storedPost => Post(
    id: postId,
    sortKey: sortKey,
    floor: floor,
    authorName: authorName,
    authorId: authorId,
    postedAt: DateTime.fromMillisecondsSinceEpoch(postedAtMs, isUtc: true),
    content: ContentCodec.decode(contentJson),
    rawHtml: rawHtml,
    contentHash: contentHash,
    clientTag: clientTag,
    clientTagUrl: clientTagUrl,
    editNote: editNote,
    isDeleted: isDeleted,
    editedAt: editedAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(editedAtMs!, isUtc: true),
  );
}
