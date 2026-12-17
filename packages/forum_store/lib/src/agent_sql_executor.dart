/// Site-scoped read-only SQL semantic layer & safety guard for AI Agents.
///
/// Exposes 11 curated semantic views (`v_threads`, `v_posts`,
/// `v_thread_snapshots`, `v_favorites`, `v_notes`, `v_highlights`,
/// `v_reading_log`, `v_summaries`, `v_artifacts`, plus FTS5 `post_cache_fts`
/// joined with `v_posts`) while physically preventing mutations, multi-statement
/// injections, cross-site leakage, or access to private/internal tables such as
/// `compose_draft`, `llm_usage_log`, and `ai_prompt_override`.
library;

import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';

/// Allowed semantic relation names exposed to the AI SQL tool.
const Set<String> kAgentAllowedSqlViews = <String>{
  'v_threads',
  'v_posts',
  'v_posts_fts',
  'v_thread_snapshots',
  'v_favorites',
  'v_notes',
  'v_highlights',
  'v_reading_log',
  'v_summaries',
  'v_artifacts',
  'v_image_readings',
  'ai_image_reading_fts',
  'post_cache_fts',
};

/// Result of static SQL safety validation before touching SQLite.
final class AgentSqlValidation {
  const AgentSqlValidation.ok(this.normalizedSql) : error = null;
  const AgentSqlValidation.denied(this.error) : normalizedSql = '';

  final String normalizedSql;
  final String? error;

  bool get isValid => error == null;
}

/// Validates and executes read-only SQL over [DejavuDatabase] via site-scoped
/// TEMP semantic views + `PRAGMA query_only = ON`, exclusively on
/// the Drift connection. The pragma and temporary FTS names must never leak
/// into other readers or writers, including recovery and cache updates.
class AgentSqlExecutor {
  AgentSqlExecutor(
    this.db, {
    required this.siteId,
    required this.catalog,
    this.maxCellChars = 600,
    this.hardRowLimit = 500,
    this.clock = DateTime.now,
  });

  final DejavuDatabase db;
  final String siteId;
  final BoardCatalog catalog;
  final int maxCellChars;
  final int hardRowLimit;
  final DateTime Function() clock;

  static const Set<String> _forbiddenKeywords = <String>{
    'insert',
    'update',
    'delete',
    'drop',
    'alter',
    'create',
    'replace',
    'pragma',
    'attach',
    'detach',
    'vacuum',
    'reindex',
    'analyze',
    'begin',
    'commit',
    'rollback',
    'savepoint',
    'release',
    'load_extension',
  };

  static const Set<String> _forbiddenIdentifiers = <String>{
    'sqlite_master',
    'sqlite_schema',
    'sqlite_temp_master',
    'sqlite_temp_schema',
    'compose_draft',
    'llm_usage_log',
    'ai_prompt_override',
    'post_cache',
    'thread_meta',
    'thread_page',
    'thread_stat_snapshot',
    'read_state',
    'reading_activity',
    'daily_read_log',
    'forum_favorite_thread',
    'local_post_note',
    'local_post_highlight',
    'ai_summary',
    'ai_thread_gist',
    'ai_image_reading',
    'local_image_text',
    'local_image_source',
    'image_cache_index',
    'video_metadata',
    'ai_task_draft',
    'local_image_text_fts',
    'ai_living_artifact',
    'ai_thread_qa_session',
    'user_profile_cache',
    'member_topic_page',
    'board_list_page_cache',
  };

  /// Pure static SQL validator (safe to run without a DB handle).
  static AgentSqlValidation validateSql(String rawSql) {
    final trimmed = rawSql.trim();
    if (trimmed.isEmpty) {
      return const AgentSqlValidation.denied('SQL 不能为空。');
    }
    final stripped = _stripCommentsAndLiterals(trimmed);
    // Reject multiple statements (only an optional single trailing semicolon is allowed).
    final withoutTrailingSemi = stripped.replaceFirst(RegExp(r';\s*$'), '');
    if (withoutTrailingSemi.contains(';')) {
      return const AgentSqlValidation.denied('禁止多语句执行（不允许包含分号分隔的多条 SQL）。');
    }

    final leadMatch = RegExp(
      r'^\s*([A-Za-z_]+)',
    ).firstMatch(withoutTrailingSemi);
    final leadWord = leadMatch?.group(1)?.toLowerCase() ?? '';
    if (leadWord != 'select' && leadWord != 'with') {
      return const AgentSqlValidation.denied(
        '只允许只读 SELECT 或 WITH ... SELECT 查询。',
      );
    }

    // SQLite also accepts a single-quoted table identifier in a relation
    // position. Do not let the literal scrubber hide physical image tables.
    final lower = trimmed.toLowerCase();
    if (_forbiddenIdentifiers.any((id) => lower.contains("'$id'")) ||
        RegExp(
          r'\b(?:post_cache_fts|ai_image_reading_fts|local_image_text_fts)_\w+\b',
        ).hasMatch(lower)) {
      return const AgentSqlValidation.denied('请使用语义视图');
    }
    final words = RegExp(
      r'\b([A-Za-z_][A-Za-z0-9_]*)\b',
    ).allMatches(withoutTrailingSemi).map((m) => m.group(1)!.toLowerCase());

    for (final w in words) {
      if (_forbiddenKeywords.contains(w)) {
        return AgentSqlValidation.denied('禁止使用只读策略外的 SQL 关键字：$w');
      }
      if (_forbiddenIdentifiers.contains(w)) {
        return AgentSqlValidation.denied(
          '禁止直接访问底层物理表或系统目录「$w」，请改用语义视图（${kAgentAllowedSqlViews.join(', ')}）。',
        );
      }
    }

    // In SQLite, quoted identifiers and comments can also qualify a table.
    // Keep the image index unqualified so TEMP isolation cannot be skipped.
    if (RegExp(
          r'\b(?:post_cache_fts|ai_image_reading_fts)\b',
          caseSensitive: false,
        ).hasMatch(trimmed) &&
        RegExp(r'\bmain\b', caseSensitive: false).hasMatch(trimmed)) {
      return const AgentSqlValidation.denied('请使用当前范围的全文索引');
    }
    // Collect CTE names declared in WITH clauses so FROM/JOIN checks allow them.
    final cteNames = <String>{};
    for (final m in RegExp(
      r'(?:\bwith\b(?:\s+recursive)?|,)\s*([A-Za-z_][A-Za-z0-9_]*)\s*(?:\([^)]*\))?\s+as\s*\(',
      caseSensitive: false,
    ).allMatches(withoutTrailingSemi)) {
      cteNames.add(m.group(1)!.toLowerCase());
    }

    // Validate every FROM / JOIN target identifier.
    for (final m in RegExp(
      r'\b(?:from|join)\s+(?:([A-Za-z_][A-Za-z0-9_]*)\s*\.\s*)?("?[A-Za-z_][A-Za-z0-9_]*"?)',
      caseSensitive: false,
    ).allMatches(withoutTrailingSemi)) {
      final schema = m.group(1)?.toLowerCase();
      final rawName = m.group(2)!.replaceAll('"', '').toLowerCase();
      if (schema != null && schema != 'temp' && schema != 'main') {
        return AgentSqlValidation.denied('禁止跨 schema 访问：$schema.$rawName');
      }
      if (rawName == 'select') continue; // subquery `FROM (SELECT ...)`
      if (cteNames.contains(rawName)) continue;
      if (!kAgentAllowedSqlViews.contains(rawName)) {
        return AgentSqlValidation.denied(
          '未知或未开放的数据视图「$rawName」。可用只读视图：${kAgentAllowedSqlViews.join(', ')}。',
        );
      }
    }

    final cleanSql = trimmed.replaceFirst(RegExp(r';\s*$'), '').trim();
    return AgentSqlValidation.ok(cleanSql);
  }

  /// Strips SQL line/block comments and replaces single-quoted literals with
  /// empty quotes so keyword/table checks never false-positive on data strings.
  static String _stripCommentsAndLiterals(String sql) {
    final out = StringBuffer();
    var i = 0;
    final n = sql.length;
    while (i < n) {
      if (sql[i] == '-' && i + 1 < n && sql[i + 1] == '-') {
        while (i < n && sql[i] != '\n') {
          i++;
        }
        out.write(' ');
      } else if (sql[i] == '/' && i + 1 < n && sql[i + 1] == '*') {
        i += 2;
        while (i + 1 < n && !(sql[i] == '*' && sql[i + 1] == '/')) {
          i++;
        }
        i += 2;
        out.write(' ');
      } else if (sql[i] == "'") {
        out.write("''");
        i++;
        while (i < n) {
          if (sql[i] == "'") {
            if (i + 1 < n && sql[i + 1] == "'") {
              i += 2;
              continue;
            }
            i++;
            break;
          }
          i++;
        }
      } else {
        out.write(sql[i]);
        i++;
      }
    }
    return out.toString();
  }

  /// Executes [sql] inside a read-only guarded context after ensuring the
  /// 11 site-scoped TEMP semantic views exist.
  Future<AgentSqlResult> execute(
    String sql, {
    Set<String>? allowedBoardIds,
    int maxRows = 500,
    LlmCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    final validation = validateSql(sql);
    if (!validation.isValid) {
      return AgentSqlResult(
        columns: const <String>[],
        rows: const <List<Object?>>[],
        error: validation.error,
      );
    }

    final effectiveLimit = maxRows.clamp(1, hardRowLimit);
    final watch = Stopwatch()..start();

    try {
      final queryRows = await db.exclusively<List<QueryRow>>(() async {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        await _ensureTempSemanticViews(allowedBoardIds);
        // MATCH must operate on a virtual table. Keep raw and JOIN
        // queries on exactly the same scoped rows and restore name lookup
        // for non-agent searches even on a cancelled or invalid query.
        final indexes = <String, (String, String)>{
          'post_cache_fts': ('v_posts', 'plain_text,author_name'),
          'ai_image_reading_fts': (
            'v_image_readings',
            'short_label,summary_text,ocr_text',
          ),
        };
        final created = <String>[];
        try {
          for (final entry in indexes.entries) {
            final table = entry.key;
            if (!validation.normalizedSql.toLowerCase().contains(table)) {
              continue;
            }
            final (view, columns) = entry.value;
            await db.customStatement(
              "CREATE VIRTUAL TABLE temp.$table USING fts5($columns,tokenize='trigram')",
            );
            created.add(table);
            await db.customStatement(
              'INSERT INTO temp.$table(rowid,$columns) SELECT rowid,$columns FROM temp.$view',
            );
          }
          if (cancelToken?.isCancelled == true) {
            throw const LlmCancelledException();
          }
          final wrappedSql =
              'SELECT * FROM (${validation.normalizedSql}) LIMIT ${effectiveLimit + 1}';

          await db.customStatement('PRAGMA query_only = ON');
          try {
            return await db.customSelect(wrappedSql).get();
          } finally {
            await db.customStatement('PRAGMA query_only = OFF');
          }
        } finally {
          for (final table in created) {
            await db.customStatement('DROP TABLE IF EXISTS temp.$table');
          }
        }
      });
      watch.stop();

      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }

      final truncated = queryRows.length > effectiveLimit;
      final kept = truncated ? queryRows.sublist(0, effectiveLimit) : queryRows;
      final columns = kept.isEmpty
          ? const <String>[]
          : kept.first.data.keys.toList(growable: false);
      final rows = <List<Object?>>[
        for (final row in kept)
          <Object?>[for (final col in columns) _sanitizeCell(row.data[col])],
      ];

      return AgentSqlResult(
        columns: columns,
        rows: rows,
        truncated: truncated,
        elapsedMs: watch.elapsedMilliseconds,
      );
    } on LlmCancelledException {
      rethrow;
    } catch (e) {
      watch.stop();
      return AgentSqlResult(
        columns: const <String>[],
        rows: const <List<Object?>>[],
        elapsedMs: watch.elapsedMilliseconds,
        error: 'SQL 执行失败：${DiagnosticText.redact(e.toString())}',
      );
    }
  }

  Object? _sanitizeCell(Object? raw) {
    if (raw == null) return null;
    if (raw is num || raw is bool) return raw;
    final redacted = DiagnosticText.redact(raw.toString());
    if (redacted.length <= maxCellChars) return redacted;
    return '${redacted.substring(0, maxCellChars)}…';
  }

  String _sqlQuote(String raw) => "'${raw.replaceAll("'", "''")}'";

  String _boardNameCaseExpr(String columnExpr) {
    if (catalog.boards.isEmpty) return columnExpr;
    final cases = <String>[
      for (final b in catalog.boards)
        'WHEN ${_sqlQuote(b.id)} THEN ${_sqlQuote(b.name)}',
    ];
    return 'CASE $columnExpr ${cases.join(' ')} ELSE $columnExpr END';
  }

  /// Creates or refreshes the 11 site-scoped TEMP semantic views (`v_*`).
  /// TEMP views are session-local and do not mutate schema version or disk tables.
  Future<void> _ensureTempSemanticViews(Set<String>? ids) async {
    String board(String column) => ids == null
        ? ''
        : ids.isEmpty
        ? ' AND 0'
        : ' AND $column IN (${ids.map(_sqlQuote).join(',')})';
    final artifactBoard = ids == null
        ? ''
        : ids.isEmpty
        ? ' AND 0'
        : () {
            final allowed = ids.map(_sqlQuote).join(',');
            return ' AND (board_scope IN ($allowed) OR ('
                "board_scope LIKE '[%' AND json_valid(board_scope) "
                "AND json_type(board_scope) = 'array' "
                'AND json_array_length(board_scope) > 0 '
                'AND NOT EXISTS (SELECT 1 FROM json_each(board_scope) je '
                "WHERE je.type != 'text' OR je.value NOT IN ($allowed))"
                '))';
          }();
    final byThread = ids == null
        ? ''
        : ' AND thread_id IN (SELECT tid FROM temp.v_threads)';
    final s = _sqlQuote(siteId);
    final boardCase = _boardNameCaseExpr('tm.board_id');
    final favBoardCase = _boardNameCaseExpr('f.board_id');

    final statements = <String>[
      'DROP VIEW IF EXISTS temp.v_threads',
      '''
      CREATE TEMP VIEW temp.v_threads AS
      SELECT
        tm.thread_id AS tid,
        tm.board_id AS board_id,
        $boardCase AS board_name,
        tm.title AS title,
        COALESCE(tm.type_label, '') AS type_label,
        tm.author_id AS author_id,
        tm.author_name AS author_name,
        datetime(tm.created_date_ms / 1000, 'unixepoch', 'localtime') AS created_at,
        tm.created_date_ms AS created_ms,
        tm.reply_count AS reply_count,
        tm.view_count AS view_count,
        datetime(tm.last_post_at_ms / 1000, 'unixepoch', 'localtime') AS last_post_at,
        tm.last_post_at_ms AS last_post_ms,
        tm.is_sticky AS is_sticky,
        tm.is_digest AS is_digest,
        tm.has_image AS has_image,
        tm.has_attachment AS has_attachment,
        (SELECT COUNT(*) FROM post_cache pc
          WHERE pc.site_id = tm.site_id AND pc.thread_id = tm.thread_id AND pc.is_deleted = 0) AS cached_posts,
        CASE WHEN fav.thread_id IS NOT NULL THEN 1 ELSE 0 END AS is_favorite,
        CASE WHEN rs.thread_id IS NOT NULL THEN 1 ELSE 0 END AS is_read,
        COALESCE(rs.last_read_reply_count, 0) AS last_read_replies,
        CASE
          WHEN rs.last_read_reply_count IS NOT NULL AND tm.reply_count > rs.last_read_reply_count
          THEN tm.reply_count - rs.last_read_reply_count
          ELSE 0
        END AS unread_reply_delta
      FROM thread_meta tm
      LEFT JOIN forum_favorite_thread fav
        ON fav.site_id = tm.site_id AND fav.thread_id = tm.thread_id
      LEFT JOIN read_state rs
        ON rs.site_id = tm.site_id AND rs.thread_id = tm.thread_id
      WHERE tm.site_id = $s${board('tm.board_id')}
      ''',
      'DROP VIEW IF EXISTS temp.v_posts',
      '''
      CREATE TEMP VIEW temp.v_posts AS
      SELECT
        pc.rowid AS rowid,
        pc.post_id AS post_id,
        pc.thread_id AS tid,
        pc.floor AS floor,
        pc.sort_key AS sort_key,
        pc.author_id AS author_id,
        pc.author_name AS author_name,
        datetime(pc.posted_at_ms / 1000, 'unixepoch', 'localtime') AS posted_at,
        pc.posted_at_ms AS posted_ms,
        CASE WHEN pc.floor = 1 OR pc.author_id = tm.author_id THEN 1 ELSE 0 END AS is_op,
        pc.plain_text AS plain_text,
        COALESCE(pc.edit_note, '') AS edit_note,
        COALESCE(pc.client_tag, '') AS client_tag
      FROM post_cache pc
      LEFT JOIN thread_meta tm
        ON tm.site_id = pc.site_id AND tm.thread_id = pc.thread_id
      WHERE pc.site_id = $s AND pc.is_deleted = 0${board('tm.board_id')}
      ''',
      'DROP VIEW IF EXISTS temp.v_posts_fts',
      'CREATE TEMP VIEW temp.v_posts_fts AS SELECT rowid,tid,post_id,plain_text,author_name FROM temp.v_posts',
      'DROP VIEW IF EXISTS temp.v_thread_snapshots',
      '''
      CREATE TEMP VIEW temp.v_thread_snapshots AS
      SELECT
        thread_id AS tid,
        datetime(ts_ms / 1000, 'unixepoch', 'localtime') AS ts,
        ts_ms AS ts_ms,
        reply_count AS reply_count,
        view_count AS view_count
      FROM thread_stat_snapshot
      WHERE site_id = $s$byThread
      ''',
      'DROP VIEW IF EXISTS temp.v_favorites',
      '''
      CREATE TEMP VIEW temp.v_favorites AS
      SELECT
        f.thread_id AS tid,
        f.board_id AS board_id,
        CASE WHEN f.board_name != '' THEN f.board_name ELSE $favBoardCase END AS board_name,
        f.title AS title,
        f.reply_count AS reply_count,
        CASE WHEN f.last_post_at_ms IS NOT NULL
          THEN datetime(f.last_post_at_ms / 1000, 'unixepoch', 'localtime')
          ELSE '' END AS last_post_at,
        COALESCE(f.last_poster, '') AS last_poster,
        datetime(f.synced_at_ms / 1000, 'unixepoch', 'localtime') AS synced_at
      FROM forum_favorite_thread f
      WHERE f.site_id = $s${board('f.board_id')}
      ''',
      'DROP VIEW IF EXISTS temp.v_notes',
      '''
      CREATE TEMP VIEW temp.v_notes AS
      SELECT
        post_id AS post_id,
        thread_id AS tid,
        floor AS floor,
        board_id AS board_id,
        board_name AS board_name,
        thread_title AS thread_title,
        author_id AS author_id,
        author_name AS author_name,
        is_op AS is_op,
        explicit_bookmark AS explicit_bookmark,
        note_text AS note_text,
        plain_text AS plain_text,
        datetime(saved_at_ms / 1000, 'unixepoch', 'localtime') AS saved_at,
        saved_at_ms AS saved_ms
      FROM local_post_note
      WHERE site_id = $s${board('board_id')}
      ''',
      'DROP VIEW IF EXISTS temp.v_highlights',
      '''
      CREATE TEMP VIEW temp.v_highlights AS
      SELECT
        id AS id,
        thread_id AS tid,
        post_id AS post_id,
        color AS color,
        origin AS origin,
        exact_text AS exact_text,
        prefix AS prefix,
        suffix AS suffix,
        note_text AS note_text,
        datetime(created_at_ms / 1000, 'unixepoch', 'localtime') AS created_at,
        created_at_ms AS created_ms
      FROM local_post_highlight
      WHERE site_id = $s$byThread
      ''',
      'DROP VIEW IF EXISTS temp.v_reading_log',
      '''
      CREATE TEMP VIEW temp.v_reading_log AS
      SELECT
        d.date_key AS date_key,
        d.thread_id AS tid,
        COALESCE(tm.title, '') AS title,
        COALESCE(tm.board_id, '') AS board_id,
        datetime(d.first_opened_at_ms / 1000, 'unixepoch', 'localtime') AS first_opened_at,
        datetime(d.last_opened_at_ms / 1000, 'unixepoch', 'localtime') AS last_opened_at,
        d.origin AS origin,
        COALESCE(d.active_seconds, 0) AS active_seconds,
        COALESCE(d.last_reply_count_seen, 0) AS last_seen_replies,
        COALESCE(tm.reply_count, 0) AS current_replies,
        CASE
          WHEN d.last_reply_count_seen IS NOT NULL AND tm.reply_count > d.last_reply_count_seen
          THEN tm.reply_count - d.last_reply_count_seen
          ELSE 0
        END AS reply_delta
      FROM daily_read_log d
      LEFT JOIN thread_meta tm
        ON tm.site_id = d.site_id AND tm.thread_id = d.thread_id
      WHERE d.site_id = $s${board('tm.board_id')}
      ''',
      'DROP VIEW IF EXISTS temp.v_summaries',
      '''
      CREATE TEMP VIEW temp.v_summaries AS
      SELECT
        s.thread_id AS tid,
        COALESCE(tm.title, '') AS title,
        s.mode AS mode,
        s.covered_post_count AS covered_posts,
        s.summary_md AS summary_md,
        datetime(s.created_at_ms / 1000, 'unixepoch', 'localtime') AS created_at,
        s.created_at_ms AS created_ms
      FROM ai_summary s
      LEFT JOIN thread_meta tm
        ON tm.site_id = s.site_id AND tm.thread_id = s.thread_id
      WHERE s.site_id = $s${board('tm.board_id')}
      ''',
      'DROP VIEW IF EXISTS temp.v_image_readings',
      '''
      CREATE TEMP VIEW temp.v_image_readings AS
      SELECT rowid,image_key,thread_id AS tid,post_id,floor,image_index,short_label,
       summary_text,ocr_text,detail_level,source,model,
       datetime(updated_at_ms / 1000,'unixepoch','localtime') AS updated_at,
       updated_at_ms AS updated_ms
      FROM ai_image_reading WHERE site_id=$s$byThread
      ''',
      'DROP VIEW IF EXISTS temp.v_artifacts',
      '''
      CREATE TEMP VIEW temp.v_artifacts AS
      SELECT
        id AS id,
        kind AS kind,
        title AS title,
        brief AS brief,
        pinned AS pinned,
        board_scope AS board_scope,
        datetime(updated_at_ms / 1000, 'unixepoch', 'localtime') AS updated_at,
        updated_at_ms AS updated_ms,
        CASE WHEN id = '${ReaderMemoryProfile.artifactId}' THEN brief
             ELSE substr(payload_json, 1, 600) END AS body_excerpt
      FROM ai_living_artifact
      WHERE site_id = $s$artifactBoard
      ''',
    ];

    for (final stmt in statements) {
      await db.customStatement(stmt);
    }
  }

  /// Pure-local personal favorite threads for [siteId].
  Future<List<AgentFavoriteThread>> loadFavoriteThreads({
    int limit = 200,
  }) async {
    final rows =
        await (db.select(db.forumFavoriteThreadTable)
              ..where((t) => t.siteId.equals(siteId))
              ..orderBy([(t) => OrderingTerm.asc(t.pageOrder)])
              ..limit(limit.clamp(1, 500)))
            .get();
    return <AgentFavoriteThread>[
      for (final r in rows)
        AgentFavoriteThread(
          threadId: r.threadId,
          boardId: r.boardId,
          boardName: r.boardName.isNotEmpty
              ? r.boardName
              : catalog.label(r.boardId),
          title: r.title,
          replyCount: r.replyCount,
          lastPostAt: r.lastPostAtMs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  r.lastPostAtMs!,
                  isUtc: true,
                ),
          lastPoster: r.lastPoster,
          syncedAt: DateTime.fromMillisecondsSinceEpoch(
            r.syncedAtMs,
            isUtc: true,
          ),
        ),
    ];
  }

  /// Pure-local post notes & bookmarks for [siteId].
  Future<List<AgentLocalPostNote>> loadLocalPostNotes({
    String? threadId,
    int limit = 200,
  }) async {
    final query = db.select(db.localPostNoteTable)
      ..where((t) {
        final siteMatch = t.siteId.equals(siteId);
        if (threadId == null || threadId.trim().isEmpty) return siteMatch;
        return siteMatch & t.threadId.equals(threadId.trim());
      })
      ..orderBy([(t) => OrderingTerm.desc(t.savedAtMs)])
      ..limit(limit.clamp(1, 500));
    final rows = await query.get();
    return <AgentLocalPostNote>[
      for (final r in rows)
        AgentLocalPostNote(
          postId: r.postId,
          threadId: r.threadId,
          boardId: r.boardId,
          boardName: r.boardName.isNotEmpty
              ? r.boardName
              : catalog.label(r.boardId),
          threadTitle: r.threadTitle,
          authorId: r.authorId,
          authorName: r.authorName,
          plainText: r.plainText,
          noteText: r.noteText,
          explicitBookmark: r.explicitBookmark,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            r.updatedAtMs,
            isUtc: true,
          ),
          savedAt: DateTime.fromMillisecondsSinceEpoch(
            r.savedAtMs,
            isUtc: true,
          ),
          floor: r.floor,
          isOp: r.isOp,
        ),
    ];
  }

  /// Pure-local inline post highlights for [siteId].
  Future<List<AgentLocalPostHighlight>> loadLocalPostHighlights({
    String? threadId,
    int limit = 300,
  }) async {
    final query = db.select(db.localPostHighlightTable)
      ..where((t) {
        final siteMatch = t.siteId.equals(siteId);
        if (threadId == null || threadId.trim().isEmpty) return siteMatch;
        return siteMatch & t.threadId.equals(threadId.trim());
      })
      ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)])
      ..limit(limit.clamp(1, 500));
    final rows = await query.get();
    return <AgentLocalPostHighlight>[
      for (final r in rows)
        AgentLocalPostHighlight(
          id: r.id,
          threadId: r.threadId,
          postId: r.postId,
          color: r.color,
          origin: r.origin,
          exactText: r.exactText,
          prefix: r.prefix,
          suffix: r.suffix,
          noteText: r.noteText,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            r.createdAtMs,
            isUtc: true,
          ),
        ),
    ];
  }

  /// Pure-local AI summaries for [siteId].
  Future<List<AgentCachedSummary>> loadCachedSummaries({
    String? threadId,
    int limit = 100,
  }) async {
    final query = db.select(db.aiSummaryTable)
      ..where((t) {
        final siteMatch = t.siteId.equals(siteId);
        if (threadId == null || threadId.trim().isEmpty) return siteMatch;
        return siteMatch & t.threadId.equals(threadId.trim());
      })
      ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)])
      ..limit(limit.clamp(1, 200));
    final rows = await query.get();
    final out = <AgentCachedSummary>[];
    for (final r in rows) {
      final meta =
          await (db.select(db.threadMetaTable)..where(
                (t) => t.siteId.equals(siteId) & t.threadId.equals(r.threadId),
              ))
              .getSingleOrNull();
      out.add(
        AgentCachedSummary(
          threadId: r.threadId,
          title: meta?.title ?? '帖子 #${r.threadId}',
          mode: r.mode,
          coveredPostCount: r.coveredPostCount,
          summaryMd: r.summaryMd,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            r.createdAtMs,
            isUtc: true,
          ),
        ),
      );
    }
    return out;
  }

  /// Pure-local AI living artifacts for [siteId].
  Future<List<AgentLivingArtifactView>> loadLivingArtifacts({
    String? kind,
    String? id,
    int limit = 100,
  }) async {
    final query = db.select(db.aiLivingArtifactTable)
      ..where((t) {
        var expr = t.siteId.equals(siteId);
        if (kind != null && kind.trim().isNotEmpty) {
          expr = expr & t.kind.equals(kind.trim());
        }
        if (id != null && id.trim().isNotEmpty) {
          expr = expr & t.id.equals(id.trim());
        }
        return expr;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAtMs)])
      ..limit(limit.clamp(1, 200));
    final rows = await query.get();
    return <AgentLivingArtifactView>[
      for (final r in rows)
        AgentLivingArtifactView(
          id: r.id,
          kind: r.kind,
          title: r.title,
          brief: r.brief,
          boardScope: r.boardScope,
          pinned: r.pinned,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            r.updatedAtMs,
            isUtc: true,
          ),
          markdownBody: _extractArtifactMarkdown(
            r.payloadJson,
            r.title,
            r.brief,
          ),
        ),
    ];
  }

  String _extractArtifactMarkdown(
    String payloadJson,
    String title,
    String brief,
  ) {
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is Map<String, dynamic>) {
        // LivingArtifactPayload serializes summaryMd / consensusMd / minorityMd
        // (dossiers, memberProfile, adHocQa) and timelineEntries[].markdown (daily).
        // Keep legacy `bodyMd` fallback for hand-crafted fixtures.
        final summary =
            (decoded['summaryMd'] ?? decoded['bodyMd'])?.toString().trim() ??
            '';
        final consensus = decoded['consensusMd']?.toString().trim() ?? '';
        final minority = decoded['minorityMd']?.toString().trim() ?? '';
        final deltaNote = decoded['deltaNote']?.toString().trim() ?? '';
        if (summary.isNotEmpty || consensus.isNotEmpty || minority.isNotEmpty) {
          final buf = StringBuffer();
          if (deltaNote.isNotEmpty) {
            buf
              ..writeln('> 增量速报：$deltaNote')
              ..writeln();
          }
          if (summary.isNotEmpty) buf.writeln(summary);
          if (consensus.isNotEmpty) {
            buf
              ..writeln()
              ..writeln('## 主流共识')
              ..writeln(consensus);
          }
          if (minority.isNotEmpty) {
            buf
              ..writeln()
              ..writeln('## 少数派与反方亲历')
              ..writeln(minority);
          }
          return buf.toString().trim();
        }
        final entries = decoded['timelineEntries'];
        if (entries is List && entries.isNotEmpty) {
          final buf = StringBuffer()..writeln('# $title');
          for (final item in entries) {
            if (item is Map) {
              final md =
                  (item['markdown'] ?? item['bodyMd'])?.toString().trim() ?? '';
              final win = item['windowLabel']?.toString() ?? '';
              if (md.isNotEmpty) {
                buf
                  ..writeln()
                  ..writeln('## $win')
                  ..writeln(md);
              }
            }
          }
          final rendered = buf.toString().trim();
          if (rendered.length > title.length + 2) return rendered;
        }
        final catchup = decoded['catchup'];
        if (catchup is Map) {
          final buf = StringBuffer()..writeln('# $title');
          final editions = catchup['editions'];
          if (editions is List) {
            for (final ed in editions.reversed) {
              if (ed is! Map) continue;
              final br = ed['brief'];
              if (br is Map) {
                final pulse = br['pulse']?.toString().trim() ?? '';
                if (pulse.isNotEmpty) {
                  buf
                    ..writeln()
                    ..writeln('> $pulse');
                }
                final leads = br['leadStories'];
                if (leads is List) {
                  for (final s in leads) {
                    if (s is! Map) continue;
                    final h = s['headline']?.toString().trim() ?? '';
                    final p = s['prose']?.toString().trim() ?? '';
                    if (h.isNotEmpty) {
                      buf
                        ..writeln()
                        ..writeln('## $h');
                    }
                    if (p.isNotEmpty) buf.writeln(p);
                  }
                }
                for (final (field, copy) in [
                  ('freshThreads', 'gist'),
                  ('serendipity', 'angle'),
                ]) {
                  if (br[field] case final List<dynamic> rows) {
                    for (final item in rows) {
                      if (item is! Map || item[copy] is! String) continue;
                      if (item['related'] case final List<dynamic> others) {
                        for (final src in [
                          item,
                          ...others.whereType<Map<dynamic, dynamic>>(),
                        ]) {
                          buf.writeln('[${src['ref']}] ${src['title']}');
                        }
                      }
                      buf.writeln(item[copy]);
                    }
                  }
                }
                final quicks = br['quickScan'];
                if (quicks is List && quicks.isNotEmpty) {
                  buf
                    ..writeln()
                    ..writeln('### 速览');
                  for (final q in quicks) {
                    if (q is Map && q['oneLiner'] != null) {
                      buf.writeln('- ${q['oneLiner']}');
                    }
                  }
                }
              }
            }
          }
          final recap = catchup['recap'];
          if (recap is Map) {
            final jp = recap['journalProse']?.toString().trim() ?? '';
            final dl = recap['dayLine']?.toString().trim() ?? '';
            if (jp.isNotEmpty || dl.isNotEmpty) {
              buf
                ..writeln()
                ..writeln('## 日终回顾')
                ..writeln(jp.isNotEmpty ? jp : dl);
            }
          }
          final rendered = buf.toString().trim();
          if (rendered.length > title.length + 2) return rendered;
        }
        final readerMemory = decoded['readerMemory'];
        if (readerMemory is Map) {
          final profile = ReaderMemoryProfile.fromJson(
            readerMemory.cast<String, dynamic>(),
          );
          return profile.toMarkdownDocument(
            nowMs: clock().millisecondsSinceEpoch,
          );
        }
      }
    } catch (_) {}
    return brief.isNotEmpty ? '# $title\n\n$brief' : '# $title';
  }
}
