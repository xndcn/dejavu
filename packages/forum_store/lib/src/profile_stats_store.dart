import 'dart:math' as math;
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'package:ai_core/ai_core.dart' show ReaderMemoryEdits;
import 'ai_stores.dart';
import 'collections_store.dart';
import 'database.dart';
import 'request_scheduler.dart';
import 'single_flight.dart';

/// Sort modes for local reading footprint history.
enum FootprintSort {
  /// Most recently opened first (`r.last_opened_at_ms DESC`).
  recentRead,

  /// Latest reply timestamp descending (`COALESCE(m.last_post_at_ms, r.last_opened_at_ms) DESC`).
  lastReply,
}

final class DailyReadingBucket {
  const DailyReadingBucket({
    required this.dateKey,
    required this.openedCount,
    required this.activeSeconds,
  });

  final String dateKey;
  final int openedCount;
  final int activeSeconds;

  int get intensityScore => openedCount * 60 + activeSeconds;
}

final class BoardReadingShare {
  const BoardReadingShare({
    required this.boardId,
    required this.label,
    required this.readCount,
    required this.fraction,
  });

  final String boardId;
  final String label;
  final int readCount;
  final double fraction;
}

final class FootprintItem {
  const FootprintItem({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.authorId,
    required this.authorName,
    required this.lastOpenedAt,
    required this.replyCount,
    this.lastReadPostId,
    this.lastReadReplyCount,
    this.tradeSignal,
    this.hasLocalMeta = false,
    this.createdDate,
    this.lastPostAt,
    this.lastPosterName = '',
    this.viewCount = 0,
    this.typeLabel,
    this.hasImage = false,
    this.hasAttachment = false,
    this.isDigest = false,
    this.hasAiSummary = false,
    this.noteCount = 0,
  });

  final String threadId;
  final String boardId;
  final String title;
  final String authorId;
  final String authorName;
  final DateTime lastOpenedAt;
  final int replyCount;
  final String? lastReadPostId;
  final int? lastReadReplyCount;
  final TradeSignal? tradeSignal;
  final bool hasLocalMeta;
  final DateTime? createdDate;
  final DateTime? lastPostAt;
  final String lastPosterName;
  final int viewCount;
  final String? typeLabel;
  final bool hasImage;
  final bool hasAttachment;
  final bool isDigest;
  final bool hasAiSummary;
  final int noteCount;

  /// Whether the thread has strictly more replies or newer activity than when last opened.
  bool get hasNewReplies {
    if (lastReadReplyCount != null && replyCount > lastReadReplyCount!) {
      return true;
    }
    if (lastPostAt != null &&
        lastPostAt!.toUtc().isAfter(lastOpenedAt.toUtc())) {
      return true;
    }
    return false;
  }

  /// Builds a [ThreadSummary] suitable for rendering with `EditorialFeedRow`.
  ThreadSummary toThreadSummary() {
    return ThreadSummary(
      id: threadId,
      boardId: boardId,
      title: title,
      typeLabel: typeLabel,
      authorName: authorName,
      authorId: authorId,
      createdDate:
          createdDate ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      replyCount: replyCount,
      viewCount: viewCount,
      lastPostAt:
          lastPostAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      lastPosterName: lastPosterName,
      hasImage: hasImage,
      hasAttachment: hasAttachment,
      isDigest: isDigest,
      tradeSignal: tradeSignal,
    );
  }
}

final class ReadingInsightsSnapshot {
  const ReadingInsightsSnapshot({
    required this.totalThreadsRead,
    required this.totalActiveSeconds,
    required this.weekActiveSeconds,
    required this.weekThreadsOpened,
    required this.hourlySeconds,
    required this.hourlyOpens,
    required this.dailyHeatmap,
    required this.boardShares,
    required this.aiSummaryCount,
    required this.aiDigestCount,
    this.currentStreakDays = 0,
    this.activeDaysInWindow = 0,
  });

  final int totalThreadsRead;
  final int totalActiveSeconds;
  final int weekActiveSeconds;
  final int weekThreadsOpened;
  final List<int> hourlySeconds;
  final List<int> hourlyOpens;
  final List<DailyReadingBucket> dailyHeatmap;
  final List<BoardReadingShare> boardShares;
  final int aiSummaryCount;
  final int aiDigestCount;
  final int currentStreakDays;
  final int activeDaysInWindow;

  /// Hour (0..23) with highest combined reading signal, or null if no activity yet.
  int? get peakHour {
    var bestHour = -1;
    var bestScore = 0;
    for (var h = 0; h < 24; h++) {
      final score = hourlySeconds[h] + hourlyOpens[h] * 45;
      if (score > bestScore) {
        bestScore = score;
        bestHour = h;
      }
    }
    return bestHour >= 0 ? bestHour : null;
  }

  /// Concise circadian rhythm persona derived from [peakHour].
  String get rhythmPersona {
    final h = peakHour;
    if (h == null) return '等待记录';
    if (h >= 22 || h < 4) return '深夜读者';
    if (h >= 5 && h < 11) return '晨间读报';
    if (h >= 11 && h < 15) return '午休摸鱼';
    if (h >= 15 && h < 19) return '午后漫游';
    return '晚间精选';
  }
}

final class LocalUserIntersection {
  const LocalUserIntersection({
    required this.userId,
    required this.readThreads,
    required this.readThreadCount,
    required this.cachedThreads,
    required this.cachedPostCount,
    required this.tradeThreadsByBoard,
  });

  final String userId;
  final List<FootprintItem> readThreads;
  final int readThreadCount;
  final List<ThreadSummary> cachedThreads;
  final int cachedPostCount;
  final Map<String, int> tradeThreadsByBoard;
}

/// Role of a cached member post relative to its thread.
enum MemberPostRole {
  /// Thread starter first floor (`floor == 1`).
  starterOp,

  /// Reply by the thread starter inside their own thread (`floor > 1 && threadMeta.authorId == post.authorId`).
  opReply,

  /// Reply inside another member's thread (`floor > 1 && threadMeta.authorId != post.authorId`).
  otherReply,
}

/// Role filter for querying cached member posts.
enum MemberPostRoleFilter { all, op, reply }

/// Sort/sampling strategy for [ProfileStatsStore.loadMemberCachedPosts].
enum MemberPostSort {
  /// Newest posts first (`posted_at_ms DESC`).
  recent,

  /// Longest posts first (`charCount DESC`, then `postedAt DESC`).
  longest,

  /// Cross-thread stratified round-robin sampling.
  diverse,
}

/// A single locally cached post (OP or reply) authored by a forum member.
final class CachedMemberPost {
  const CachedMemberPost({
    required this.postId,
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.floor,
    required this.role,
    required this.postedAt,
    this.editedAt,
    this.clientTag,
    required this.plainText,
    this.quotedAuthor,
    this.quotedExcerpt,
    required this.imageCount,
    required this.charCount,
  });

  final String postId;
  final String threadId;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final int? floor;
  final MemberPostRole role;
  final DateTime postedAt;
  final DateTime? editedAt;
  final String? clientTag;
  final String plainText;
  final String? quotedAuthor;
  final String? quotedExcerpt;
  final int imageCount;
  final int charCount;
}

/// Per-board post count breakdown for a member's local cache.
final class MemberBoardBreakdown {
  const MemberBoardBreakdown({
    required this.boardId,
    required this.boardName,
    required this.totalPosts,
    required this.starterOpCount,
    required this.replyCount,
  });

  final String boardId;
  final String boardName;
  final int totalPosts;
  final int starterOpCount;
  final int replyCount;
}

/// Top thread participated in by a member (cached posts).
final class MemberParticipatedThread {
  const MemberParticipatedThread({
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.postCount,
    required this.latestPostAt,
    required this.isAuthorOp,
  });

  final String threadId;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final int postCount;
  final DateTime latestPostAt;
  final bool isAuthorOp;
}

/// Pure-local statistical portrait baseline aggregated from `post_cache` and
/// optional cached `user_profile_cache`.
final class MemberActivityStats {
  const MemberActivityStats({
    required this.userId,
    this.profile,
    required this.cachedTotalPosts,
    required this.starterOpCount,
    required this.opReplyCount,
    required this.otherReplyCount,
    required this.distinctThreadCount,
    this.coverageRatio,
    this.earliestPostAt,
    this.latestPostAt,
    required this.boardBreakdown,
    required this.hourlyCounts,
    required this.avgChars,
    required this.medianChars,
    required this.quoteReplyRatio,
    required this.imagePostRatio,
    required this.editRatio,
    required this.topClients,
    required this.topParticipatedThreads,
    required this.latestCachedPostAtMs,
  });

  final String userId;
  final UserProfile? profile;
  final int cachedTotalPosts;
  final int starterOpCount;
  final int opReplyCount;
  final int otherReplyCount;
  final int distinctThreadCount;
  final double? coverageRatio;
  final DateTime? earliestPostAt;
  final DateTime? latestPostAt;
  final List<MemberBoardBreakdown> boardBreakdown;
  final List<int> hourlyCounts;
  final double avgChars;
  final int medianChars;
  final double quoteReplyRatio;
  final double imagePostRatio;
  final double editRatio;
  final List<({String client, int count})> topClients;
  final List<MemberParticipatedThread> topParticipatedThreads;
  final int latestCachedPostAtMs;

  int get totalReplyCount => opReplyCount + otherReplyCount;
}

/// Manages local reading telemetry (`reading_activity`), footprint history,
/// local member cross-references, and SWR `UserProfile` caching.
class ProfileStatsStore {
  ProfileStatsStore(
    this._db, {
    this.catalog,
    this.tradeEnabled,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DejavuDatabase _db;
  final bool Function()? tradeEnabled;
  final BoardCatalog? catalog;
  BoardCatalog _catalog(String siteId) =>
      catalog?.siteId == siteId ? catalog! : siteBoardCatalog(siteId);
  final DateTime Function() _clock;
  final SingleFlight<String, UserProfile> _profileFlights =
      SingleFlight<String, UserProfile>();

  Stream<void> get readingChanges => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.readStateTable,
          _db.threadMetaTable,
          _db.readingActivityTable,
        ]),
      )
      .map((_) {});

  static String formatLocalDateKey(DateTime dt) {
    final local = dt.isUtc ? dt.toLocal() : dt;
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Atomically increments local reading activity for the given timestamp's local date & hour.
  Future<void> recordReadingActivity({
    required String siteId,
    DateTime? at,
    int openedDelta = 0,
    int activeSecondsDelta = 0,
  }) async {
    if (openedDelta <= 0 && activeSecondsDelta <= 0) return;
    final local = (at ?? _clock()).toLocal();
    final dateKey = formatLocalDateKey(local);
    final hour = local.hour.clamp(0, 23);

    await _db.customUpdate(
      '''
      INSERT INTO reading_activity (site_id, date_key, hour_bucket, opened_count, active_seconds)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(site_id, date_key, hour_bucket) DO UPDATE SET
        opened_count = opened_count + excluded.opened_count,
        active_seconds = active_seconds + excluded.active_seconds
      ''',
      variables: [
        Variable.withString(siteId),
        Variable.withString(dateKey),
        Variable.withInt(hour),
        Variable.withInt(openedDelta < 0 ? 0 : openedDelta),
        Variable.withInt(activeSecondsDelta < 0 ? 0 : activeSecondsDelta),
      ],
      updates: {_db.readingActivityTable},
    );
  }

  /// Computes complete local reading insights (heatmap, 24h distribution, board share, AI counts).
  ///
  /// When [heatmapDays] is omitted, returns a Monday-aligned window spanning
  /// [heatmapWeeks] weeks ending on today (default 12 weeks; desktop may pass 16).
  Future<ReadingInsightsSnapshot> loadReadingInsights(
    String siteId, {
    DateTime? now,
    int? heatmapDays,
    int heatmapWeeks = 12,
  }) async {
    final localNow = (now ?? _clock()).toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    final weekCutoffKey = formatLocalDateKey(
      DateTime(today.year, today.month, today.day - 6),
    );

    final readCountRow = await _db
        .customSelect(
          'SELECT COUNT(*) AS cnt FROM read_state WHERE site_id = ?',
          variables: <Variable<Object>>[Variable.withString(siteId)],
        )
        .getSingle();
    final totalThreadsRead = readCountRow.read<int>('cnt');

    final activityRows = await (_db.select(
      _db.readingActivityTable,
    )..where((t) => t.siteId.equals(siteId))).get();

    var totalActiveSeconds = 0;
    var weekActiveSeconds = 0;
    var weekThreadsOpened = 0;
    final hourlySeconds = List<int>.filled(24, 0);
    final hourlyOpens = List<int>.filled(24, 0);
    final dailyOpens = <String, int>{};
    final dailySeconds = <String, int>{};

    for (final row in activityRows) {
      totalActiveSeconds += row.activeSeconds;
      if (row.dateKey.compareTo(weekCutoffKey) >= 0) {
        weekActiveSeconds += row.activeSeconds;
        weekThreadsOpened += row.openedCount;
      }
      if (row.hourBucket >= 0 && row.hourBucket < 24) {
        hourlySeconds[row.hourBucket] += row.activeSeconds;
        hourlyOpens[row.hourBucket] += row.openedCount;
      }
      dailyOpens[row.dateKey] =
          (dailyOpens[row.dateKey] ?? 0) + row.openedCount;
      dailySeconds[row.dateKey] =
          (dailySeconds[row.dateKey] ?? 0) + row.activeSeconds;
    }

    // Backfill sparse read_state timestamps into heatmap/hourly if reading_activity is empty
    if (activityRows.isEmpty && totalThreadsRead > 0) {
      final readRows = await (_db.select(
        _db.readStateTable,
      )..where((t) => t.siteId.equals(siteId))).get();
      for (final r in readRows) {
        final local = DateTime.fromMillisecondsSinceEpoch(
          r.lastOpenedAtMs,
          isUtc: true,
        ).toLocal();
        final key = formatLocalDateKey(local);
        dailyOpens[key] = (dailyOpens[key] ?? 0) + 1;
        hourlyOpens[local.hour] += 1;
        if (key.compareTo(weekCutoffKey) >= 0) {
          weekThreadsOpened += 1;
        }
      }
    }

    bool hasReadingOn(String dateKey) =>
        (dailyOpens[dateKey] ?? 0) > 0 || (dailySeconds[dateKey] ?? 0) > 0;

    final int effectiveDays;
    if (heatmapDays != null) {
      effectiveDays = heatmapDays < 1 ? 1 : heatmapDays;
    } else {
      final clampedWeeks = heatmapWeeks < 1 ? 1 : heatmapWeeks;
      final daysSinceMonday = today.weekday - DateTime.monday;
      effectiveDays = (clampedWeeks - 1) * 7 + daysSinceMonday + 1;
    }

    final heatmap = <DailyReadingBucket>[];
    var activeDaysInWindow = 0;
    for (var i = 0; i < effectiveDays; i++) {
      final day = DateTime(
        today.year,
        today.month,
        today.day - effectiveDays + 1 + i,
      );
      final key = formatLocalDateKey(day);
      final opens = dailyOpens[key] ?? 0;
      final seconds = dailySeconds[key] ?? 0;
      if (opens > 0 || seconds > 0) {
        activeDaysInWindow++;
      }
      heatmap.add(
        DailyReadingBucket(
          dateKey: key,
          openedCount: opens,
          activeSeconds: seconds,
        ),
      );
    }

    var currentStreakDays = 0;
    final todayKey = formatLocalDateKey(today);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final yesterdayKey = formatLocalDateKey(yesterday);
    DateTime? cursor;
    if (hasReadingOn(todayKey)) {
      cursor = today;
    } else if (hasReadingOn(yesterdayKey)) {
      cursor = yesterday;
    }
    while (cursor != null && hasReadingOn(formatLocalDateKey(cursor))) {
      currentStreakDays++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }

    // Board reading share from read_state joined with thread_meta
    final boardRows = await _db
        .customSelect(
          '''
          SELECT COALESCE(m.board_id, '') AS board_id, COUNT(*) AS cnt
          FROM read_state r
          LEFT JOIN thread_meta m
            ON m.site_id = r.site_id AND m.thread_id = r.thread_id
          WHERE r.site_id = ?
          GROUP BY COALESCE(m.board_id, '')
          ''',
          variables: <Variable<Object>>[Variable.withString(siteId)],
        )
        .get();

    final directory = _catalog(siteId);
    final total = boardRows.fold(0, (sum, row) => sum + row.read<int>('cnt'));
    final boardShares = [
      for (final row in boardRows)
        BoardReadingShare(
          boardId: row.read<String>('board_id'),
          label: directory.label(row.read<String>('board_id')),
          readCount: row.read<int>('cnt'),
          fraction: row.read<int>('cnt') / total,
        ),
    ];

    final aiSummaryCount =
        (await _db
                .customSelect(
                  'SELECT COUNT(DISTINCT thread_id) AS cnt FROM ai_summary WHERE site_id = ?',
                  variables: <Variable<Object>>[Variable.withString(siteId)],
                )
                .getSingle())
            .read<int>('cnt');
    final aiDigestCount =
        (await _db
                .customSelect(
                  'SELECT COUNT(*) AS cnt FROM ai_daily_digest WHERE site_id = ?',
                  variables: <Variable<Object>>[Variable.withString(siteId)],
                )
                .getSingle())
            .read<int>('cnt');

    return ReadingInsightsSnapshot(
      totalThreadsRead: totalThreadsRead,
      totalActiveSeconds: totalActiveSeconds,
      weekActiveSeconds: weekActiveSeconds,
      weekThreadsOpened: weekThreadsOpened,
      hourlySeconds: hourlySeconds,
      hourlyOpens: hourlyOpens,
      dailyHeatmap: heatmap,
      boardShares: boardShares,
      aiSummaryCount: aiSummaryCount,
      aiDigestCount: aiDigestCount,
      currentStreakDays: currentStreakDays,
      activeDaysInWindow: activeDaysInWindow,
    );
  }

  /// Loads local reading footprint joined with `thread_meta`, `ai_summary`, and
  /// `local_post_note` count, with optional board, search, uncaught-up, and sort filters.
  Future<List<FootprintItem>> loadFootprint(
    String siteId, {
    int limit = 100,
    int offset = 0,
    BoardScope scope = const BoardScope.all(),
    String? searchQuery,
    bool hasNewRepliesOnly = false,
    FootprintSort sort = FootprintSort.recentRead,
  }) async {
    final trade = TradeExtension(
      _catalog(siteId),
      enabled: tradeEnabled?.call() ?? true,
    );
    final whereParts = <String>['r.site_id = ?'];
    final vars = <Variable<Object>>[Variable.withString(siteId)];

    final ids = scope.ids;
    if (ids != null) {
      if (ids.isEmpty) return [];
      whereParts.add(
        "COALESCE(m.board_id, '') IN (${List.filled(ids.length, '?').join(',')})",
      );
      vars.addAll(ids.map(Variable.withString));
    }

    final q = searchQuery?.trim() ?? '';
    if (q.isNotEmpty) {
      final terms = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
      for (final term in terms) {
        whereParts.add(
          '('
          "instr(lower(COALESCE(m.title, '帖子 #' || r.thread_id)), lower(?)) > 0 OR "
          "instr(lower(COALESCE(m.author_name, '')), lower(?)) > 0 OR "
          "instr(lower(COALESCE(m.last_poster_name, '')), lower(?)) > 0"
          ')',
        );
        vars.add(Variable.withString(term));
        vars.add(Variable.withString(term));
        vars.add(Variable.withString(term));
      }
    }

    if (hasNewRepliesOnly) {
      whereParts.add(
        '('
        '(r.last_read_reply_count IS NOT NULL AND '
        'CASE WHEN m.list_fetched_at_ms IS NULL THEN COALESCE(r.last_read_reply_count, m.reply_count, 0) '
        'ELSE m.reply_count END > r.last_read_reply_count) '
        'OR (m.last_post_at_ms IS NOT NULL AND m.last_post_at_ms > r.last_opened_at_ms)'
        ')',
      );
    }

    final orderByClause = switch (sort) {
      FootprintSort.recentRead => 'r.last_opened_at_ms DESC, r.thread_id',
      FootprintSort.lastReply =>
        'COALESCE(m.last_post_at_ms, r.last_opened_at_ms) DESC, r.last_opened_at_ms DESC, r.thread_id',
    };

    vars.add(Variable.withInt(limit));
    vars.add(Variable.withInt(offset));

    final rows = await _db.customSelect('''
          SELECT r.thread_id, r.last_read_post_id, r.last_read_reply_count, r.last_opened_at_ms,
                 m.thread_id AS meta_tid,
                 COALESCE(m.board_id, '') AS board_id, COALESCE(m.title, '帖子 #' || r.thread_id) AS title,
                 COALESCE(m.author_id, '') AS author_id, COALESCE(m.author_name, '未知作者') AS author_name,
                 m.type_label AS type_label,
                 m.created_date_ms AS created_date_ms,
                 m.last_post_at_ms AS last_post_at_ms,
                 COALESCE(m.last_poster_name, '') AS last_poster_name,
                 COALESCE(m.view_count, 0) AS view_count,
                 COALESCE(m.has_image, 0) AS has_image,
                 COALESCE(m.has_attachment, 0) AS has_attachment,
                 COALESCE(m.is_digest, 0) AS is_digest,
                 CASE WHEN m.list_fetched_at_ms IS NULL THEN COALESCE(r.last_read_reply_count, m.reply_count, 0)
                      ELSE m.reply_count END AS reply_count,
                EXISTS(
                  SELECT 1 FROM ai_summary s
                  WHERE s.site_id = r.site_id AND s.thread_id = r.thread_id
                ) AS has_ai_summary,
                (SELECT COUNT(*) FROM local_post_note n
                 WHERE n.site_id = r.site_id AND n.thread_id = r.thread_id) AS note_count
          FROM read_state r
          LEFT JOIN thread_meta m
            ON m.site_id = r.site_id AND m.thread_id = r.thread_id
          WHERE ${whereParts.join(' AND ')}
          ORDER BY $orderByClause
          LIMIT ? OFFSET ?
          ''', variables: vars).get();

    return rows.map((row) {
      final boardId = row.read<String>('board_id');
      final title = row.read<String>('title');
      final hasMeta = row.readNullable<String>('meta_tid') != null;
      final createdMs = row.readNullable<int>('created_date_ms');
      final lastPostMs = row.readNullable<int>('last_post_at_ms');
      return FootprintItem(
        threadId: row.read<String>('thread_id'),
        boardId: boardId,
        title: title,
        authorId: row.read<String>('author_id'),
        authorName: row.read<String>('author_name'),
        lastReadPostId: row.readNullable<String>('last_read_post_id'),
        lastReadReplyCount: row.readNullable<int>('last_read_reply_count'),
        lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(
          row.read<int>('last_opened_at_ms'),
          isUtc: true,
        ),
        replyCount: row.read<int>('reply_count'),
        tradeSignal: trade.signal(boardId, title),
        hasLocalMeta: hasMeta,
        createdDate: createdMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(createdMs, isUtc: true),
        lastPostAt: lastPostMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastPostMs, isUtc: true),
        lastPosterName: row.read<String>('last_poster_name'),
        viewCount: row.read<int>('view_count'),
        typeLabel: row.readNullable<String>('type_label'),
        hasImage: row.read<int>('has_image') != 0,
        hasAttachment: row.read<int>('has_attachment') != 0,
        isDigest: row.read<int>('is_digest') != 0,
        hasAiSummary: row.read<int>('has_ai_summary') != 0,
        noteCount: row.read<int>('note_count'),
      );
    }).toList();
  }

  /// Loads per-board reading footprint counts (strictly `count > 0`) for filter menus.
  Future<List<BoardCollectionCount>> loadFootprintBoardCounts(
    String siteId,
  ) async {
    const sql = '''
      SELECT
        COALESCE(m.board_id, '') AS board_id,
        COUNT(*) AS cnt
      FROM read_state r
      LEFT JOIN thread_meta m
        ON m.site_id = r.site_id AND m.thread_id = r.thread_id
      WHERE r.site_id = ?
      GROUP BY COALESCE(m.board_id, '')
      HAVING cnt > 0
      ORDER BY cnt DESC, board_id ASC
    ''';
    final rows = await _db
        .customSelect(
          sql,
          variables: <Variable<Object>>[Variable.withString(siteId)],
        )
        .get();
    final directory = _catalog(siteId);
    final out = <BoardCollectionCount>[];
    for (final row in rows) {
      final bid = row.read<String>('board_id').trim();
      if (bid.isEmpty) continue;
      out.add(
        BoardCollectionCount(
          boardId: bid,
          boardName: directory.label(bid),
          count: row.read<int>('cnt'),
        ),
      );
    }
    return out;
  }

  Future<void> deleteFootprintEntry(
    String siteId,
    String threadId,
  ) => _db.transaction(() async {
    await (_db.delete(_db.dailyReadLogTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
    await DriftLivingArtifactStore(_db).editMemory(
      siteId,
      DateTime.now().millisecondsSinceEpoch,
      (profile) => profile.discoveries.any((e) => e.threadId == threadId)
          ? profile.copyWith(
              discoveries: profile.discoveries
                  .where((e) => e.threadId != threadId)
                  .toList(),
            )
          : profile,
    );
    await (_db.delete(_db.readStateTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
  });

  /// Queries local cache for threads authored by [userId] that I read or cached, plus Buy & Sell signals.
  Future<LocalUserIntersection> loadLocalUserIntersection(
    String siteId,
    String userId,
  ) async {
    final trade = TradeExtension(
      _catalog(siteId),
      enabled: tradeEnabled?.call() ?? true,
    );
    final readRows = await _db
        .customSelect(
          '''
          SELECT r.thread_id, r.last_read_post_id, r.last_opened_at_ms,
                 m.board_id, m.title, m.author_id, m.author_name,
                 CASE WHEN m.list_fetched_at_ms IS NULL THEN COALESCE(r.last_read_reply_count, m.reply_count)
                      ELSE m.reply_count END AS reply_count
          FROM read_state r
          LEFT JOIN thread_meta m
            ON m.site_id = r.site_id AND m.thread_id = r.thread_id
          WHERE r.site_id = ? AND m.author_id = ?
          ORDER BY r.last_opened_at_ms DESC, r.thread_id
          LIMIT 30
          ''',
          variables: <Variable<Object>>[
            Variable.withString(siteId),
            Variable.withString(userId),
          ],
        )
        .get();

    final readThreads = readRows.map((row) {
      final boardId = row.read<String>('board_id');
      final title = row.read<String>('title');
      return FootprintItem(
        threadId: row.read<String>('thread_id'),
        boardId: boardId,
        title: title,
        authorId: row.read<String>('author_id'),
        authorName: row.read<String>('author_name'),
        lastReadPostId: row.readNullable<String>('last_read_post_id'),
        lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(
          row.read<int>('last_opened_at_ms'),
          isUtc: true,
        ),
        replyCount: row.read<int>('reply_count'),
        tradeSignal: trade.signal(boardId, title),
      );
    }).toList();

    final metaRows =
        await (_db.select(_db.threadMetaTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.authorId.equals(userId),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.lastPostAtMs)])
              ..limit(40))
            .get();

    final cachedThreads = metaRows.map((row) {
      return ThreadSummary(
        id: row.threadId,
        boardId: row.boardId,
        title: row.title,
        typeLabel: row.typeLabel,
        authorName: row.authorName,
        authorId: row.authorId,
        createdDate: DateTime.fromMillisecondsSinceEpoch(
          row.createdDateMs,
          isUtc: true,
        ),
        replyCount: row.replyCount,
        viewCount: row.viewCount,
        lastPostAt: DateTime.fromMillisecondsSinceEpoch(
          row.lastPostAtMs,
          isUtc: true,
        ),
        lastPosterName: row.lastPosterName,
        isSticky: row.isSticky,
        hasImage: row.hasImage,
        hasAttachment: row.hasAttachment,
        isDigest: row.isDigest,
        tradeSignal: trade.signal(row.boardId, row.title),
      );
    }).toList();

    final variables = [
      Variable.withString(siteId),
      Variable.withString(userId),
    ];
    final posts = await _db
        .customSelect(
          'SELECT COUNT(*) AS count FROM post_cache WHERE site_id = ? AND author_id = ?',
          variables: variables,
        )
        .getSingle();
    final byBoard = await _db.customSelect(
      '''SELECT m.board_id, COUNT(*) AS topics, COUNT(r.thread_id) AS reads
         FROM thread_meta m LEFT JOIN read_state r
           ON r.site_id = m.site_id AND r.thread_id = m.thread_id
         WHERE m.site_id = ? AND m.author_id = ? GROUP BY m.board_id''',
      variables: variables,
    ).get();
    final boardTrades = TradeExtension(_catalog(siteId));

    return LocalUserIntersection(
      userId: userId,
      readThreads: readThreads,
      cachedThreads: cachedThreads,
      cachedPostCount: posts.read<int>('count'),
      readThreadCount: byBoard.fold(
        0,
        (sum, row) => sum + row.read<int>('reads'),
      ),
      tradeThreadsByBoard: {
        for (final row in byBoard)
          if (boardTrades.applies(row.read<String>('board_id')))
            row.read<String>('board_id'): row.read<int>('topics'),
      },
    );
  }

  Future<UserProfile?> readCachedProfile(String siteId, String userId) async {
    final row =
        await (_db.select(_db.userProfileCacheTable)
              ..where((t) => t.siteId.equals(siteId) & t.userId.equals(userId)))
            .getSingleOrNull();
    if (row == null) return null;
    try {
      final map = jsonDecode(row.profileJson) as Map<String, Object?>;
      return UserProfile.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedProfile(String siteId, UserProfile profile) async {
    await _db
        .into(_db.userProfileCacheTable)
        .insertOnConflictUpdate(
          UserProfileCacheTableCompanion.insert(
            siteId: siteId,
            userId: profile.userId,
            profileJson: jsonEncode(profile.toJson()),
            fetchedAtMs: profile.fetchedAt.toUtc().millisecondsSinceEpoch,
          ),
        );
  }

  /// SWR stream for a member's [UserProfile]: yields cached immediately if present,
  /// then revalidates from [adapter] when stale or [force] is true.
  Stream<UserProfile> watchUserProfile(
    String siteId,
    String userId, {
    required UserProfileAdapter adapter,
    required RequestScheduler scheduler,
    bool force = false,
    Duration ttl = const Duration(minutes: 15),
    String? scope,
  }) async* {
    final cached = await readCachedProfile(siteId, userId);
    if (cached != null) {
      yield cached;
    }
    final isStale =
        cached == null || _clock().toUtc().difference(cached.fetchedAt) >= ttl;
    if (!force && !isStale) return;

    // The dossier sheet, settings and hover cards share one request per member,
    // and the response is written once.
    final fresh = await _profileFlights.run(
      '$siteId:$userId',
      (flight) async {
        final profile = await scheduler.schedule(
          () {
            flight.markDispatched();
            return adapter.fetchUserProfile(userId);
          },
          cancellation: flight.cancellation,
          promotion: flight.promotion,
        );
        await saveCachedProfile(siteId, profile);
        return profile;
      },
      queuedCancellation: scope == null ? null : scheduler.scopeSignal(scope),
      joinDispatched: !force,
    );
    yield fresh;
  }

  /// Pure-local member activity & behavioral statistics computed solely from
  /// `post_cache LEFT JOIN thread_meta` (excluding `is_deleted = 1`) and
  /// optional cached `user_profile_cache`.
  Future<MemberActivityStats> loadMemberActivityStats(
    String siteId,
    String userId,
  ) async {
    final profile = await readCachedProfile(siteId, userId);
    final rawPosts = await _loadAllMemberPostsRaw(siteId, userId);

    if (rawPosts.isEmpty) {
      return MemberActivityStats(
        userId: userId,
        profile: profile,
        cachedTotalPosts: 0,
        starterOpCount: 0,
        opReplyCount: 0,
        otherReplyCount: 0,
        distinctThreadCount: 0,
        coverageRatio: _computeCoverageRatio(0, profile),
        boardBreakdown: const <MemberBoardBreakdown>[],
        hourlyCounts: List<int>.filled(24, 0),
        avgChars: 0,
        medianChars: 0,
        quoteReplyRatio: 0,
        imagePostRatio: 0,
        editRatio: 0,
        topClients: const <({String client, int count})>[],
        topParticipatedThreads: const <MemberParticipatedThread>[],
        latestCachedPostAtMs: 0,
      );
    }

    var starterOpCount = 0;
    var opReplyCount = 0;
    var otherReplyCount = 0;
    var replyDenominator = 0;
    var quoteReplyNumerator = 0;
    var imagePosts = 0;
    var editedPosts = 0;
    var totalChars = 0;
    final charCounts = <int>[];
    final hourlyCounts = List<int>.filled(24, 0);
    final clientCounts = <String, int>{};
    final boardMap = <String, _BoardAcc>{};
    final threadMap = <String, _ThreadAcc>{};

    DateTime? earliest;
    DateTime? latest;
    var latestMs = 0;

    for (final entry in rawPosts) {
      final p = entry.post;
      switch (p.role) {
        case MemberPostRole.starterOp:
          starterOpCount++;
        case MemberPostRole.opReply:
          opReplyCount++;
        case MemberPostRole.otherReply:
          otherReplyCount++;
      }

      final isReplyFloor = p.floor != null && p.floor! > 1;
      if (isReplyFloor) {
        replyDenominator++;
        if (entry.hasQuoteBlock) {
          quoteReplyNumerator++;
        }
      }

      if (p.imageCount > 0) imagePosts++;
      if (p.editedAt != null) editedPosts++;

      totalChars += p.charCount;
      charCounts.add(p.charCount);

      final localDt = p.postedAt.toLocal();
      hourlyCounts[localDt.hour.clamp(0, 23)]++;

      final ms = p.postedAt.toUtc().millisecondsSinceEpoch;
      if (earliest == null || p.postedAt.isBefore(earliest)) {
        earliest = p.postedAt;
      }
      if (latest == null || p.postedAt.isAfter(latest)) {
        latest = p.postedAt;
      }
      if (ms > latestMs) latestMs = ms;

      final client = p.clientTag?.trim();
      if (client != null && client.isNotEmpty) {
        clientCounts[client] = (clientCounts[client] ?? 0) + 1;
      }

      final bAcc = boardMap.putIfAbsent(
        p.boardId,
        () => _BoardAcc(boardId: p.boardId, boardName: p.boardName),
      );
      bAcc.total++;
      if (p.role == MemberPostRole.starterOp) {
        bAcc.starterOp++;
      } else {
        bAcc.reply++;
      }

      final tAcc = threadMap.putIfAbsent(
        p.threadId,
        () => _ThreadAcc(
          threadId: p.threadId,
          boardId: p.boardId,
          boardName: p.boardName,
          threadTitle: p.threadTitle,
          latestPostAt: p.postedAt,
          isAuthorOp:
              p.role == MemberPostRole.starterOp ||
              p.role == MemberPostRole.opReply,
        ),
      );
      tAcc.count++;
      if (p.postedAt.isAfter(tAcc.latestPostAt)) {
        tAcc.latestPostAt = p.postedAt;
      }
      if (p.role == MemberPostRole.starterOp ||
          p.role == MemberPostRole.opReply) {
        tAcc.isAuthorOp = true;
      }
    }

    charCounts.sort();
    final medianChars = charCounts.length.isOdd
        ? charCounts[charCounts.length ~/ 2]
        : ((charCounts[charCounts.length ~/ 2 - 1] +
                      charCounts[charCounts.length ~/ 2]) /
                  2)
              .round();

    final boardBreakdown =
        boardMap.values
            .map(
              (b) => MemberBoardBreakdown(
                boardId: b.boardId,
                boardName: b.boardName,
                totalPosts: b.total,
                starterOpCount: b.starterOp,
                replyCount: b.reply,
              ),
            )
            .toList()
          ..sort((a, b) {
            final c = b.totalPosts.compareTo(a.totalPosts);
            if (c != 0) return c;
            return a.boardId.compareTo(b.boardId);
          });

    final topClients =
        clientCounts.entries
            .map((e) => (client: e.key, count: e.value))
            .toList()
          ..sort((a, b) {
            final c = b.count.compareTo(a.count);
            if (c != 0) return c;
            return a.client.compareTo(b.client);
          });

    final topThreads =
        threadMap.values
            .map(
              (t) => MemberParticipatedThread(
                threadId: t.threadId,
                boardId: t.boardId,
                boardName: t.boardName,
                threadTitle: t.threadTitle,
                postCount: t.count,
                latestPostAt: t.latestPostAt,
                isAuthorOp: t.isAuthorOp,
              ),
            )
            .toList()
          ..sort((a, b) {
            final c = b.postCount.compareTo(a.postCount);
            if (c != 0) return c;
            return b.latestPostAt.compareTo(a.latestPostAt);
          });

    final total = rawPosts.length;
    return MemberActivityStats(
      userId: userId,
      profile: profile,
      cachedTotalPosts: total,
      starterOpCount: starterOpCount,
      opReplyCount: opReplyCount,
      otherReplyCount: otherReplyCount,
      distinctThreadCount: threadMap.length,
      coverageRatio: _computeCoverageRatio(total, profile),
      earliestPostAt: earliest,
      latestPostAt: latest,
      boardBreakdown: boardBreakdown,
      hourlyCounts: hourlyCounts,
      avgChars: totalChars / total,
      medianChars: medianChars,
      quoteReplyRatio: replyDenominator == 0
          ? 0
          : quoteReplyNumerator / replyDenominator,
      imagePostRatio: imagePosts / total,
      editRatio: editedPosts / total,
      topClients: topClients.take(5).toList(),
      topParticipatedThreads: topThreads.take(8).toList(),
      latestCachedPostAtMs: latestMs,
    );
  }

  /// Loads locally cached posts authored by [userId] with optional role,
  /// board, multi-term keyword search, and sort/sampling strategy.
  Future<List<CachedMemberPost>> loadMemberCachedPosts(
    String siteId,
    String userId, {
    MemberPostRoleFilter role = MemberPostRoleFilter.all,
    String? boardId,
    MemberPostSort sort = MemberPostSort.recent,
    String? query,
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit <= 0) return const <CachedMemberPost>[];
    final safeOffset = offset < 0 ? 0 : offset;
    final rawPosts = await _loadAllMemberPostsRaw(
      siteId,
      userId,
      boardId: boardId,
    );

    final terms = (query ?? '')
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final filtered = <CachedMemberPost>[];
    for (final entry in rawPosts) {
      final p = entry.post;
      if (role == MemberPostRoleFilter.op &&
          p.role != MemberPostRole.starterOp) {
        continue;
      }
      if (role == MemberPostRoleFilter.reply &&
          p.role == MemberPostRole.starterOp) {
        continue;
      }
      if (terms.isNotEmpty) {
        final hay =
            '${p.threadTitle}\n${p.plainText}\n${p.quotedAuthor ?? ''}\n${p.quotedExcerpt ?? ''}'
                .toLowerCase();
        if (!terms.every(hay.contains)) {
          continue;
        }
      }
      filtered.add(p);
    }

    if (filtered.isEmpty) return const <CachedMemberPost>[];

    final List<CachedMemberPost> ordered;
    switch (sort) {
      case MemberPostSort.recent:
        ordered = filtered
          ..sort((a, b) {
            final c = b.postedAt.compareTo(a.postedAt);
            if (c != 0) return c;
            return b.postId.compareTo(a.postId);
          });
      case MemberPostSort.longest:
        ordered = filtered
          ..sort((a, b) {
            final c = b.charCount.compareTo(a.charCount);
            if (c != 0) return c;
            return b.postedAt.compareTo(a.postedAt);
          });
      case MemberPostSort.diverse:
        ordered = _sampleDiverseMemberPosts(filtered);
    }

    if (safeOffset >= ordered.length) return const <CachedMemberPost>[];
    return ordered.skip(safeOffset).take(limit).toList(growable: false);
  }

  /// Counts locally cached posts by [userId] posted strictly after [sinceMs].
  Future<int> countNewMemberPostsSince(
    String siteId,
    String userId,
    int sinceMs,
  ) async {
    final row = await _db
        .customSelect(
          '''
          SELECT COUNT(*) AS cnt
          FROM post_cache
          WHERE site_id = ?
            AND author_id = ?
            AND is_deleted = 0
            AND posted_at_ms > ?
          ''',
          variables: <Variable<Object>>[
            Variable.withString(siteId),
            Variable.withString(userId),
            Variable.withInt(sinceMs),
          ],
        )
        .getSingle();
    return row.read<int>('cnt');
  }

  Future<List<({CachedMemberPost post, bool hasQuoteBlock})>>
  _loadAllMemberPostsRaw(
    String siteId,
    String userId, {
    String? boardId,
  }) async {
    final trimmedBoard = boardId?.trim();
    final filterBoard = trimmedBoard != null && trimmedBoard.isNotEmpty;
    final vars = <Variable<Object>>[
      Variable.withString(siteId),
      Variable.withString(userId),
      if (filterBoard) Variable.withString(trimmedBoard),
    ];
    final rows = await _db.customSelect('''
          SELECT p.post_id,
                 p.thread_id,
                 p.floor,
                 p.author_id,
                 p.posted_at_ms,
                 p.edited_at_ms,
                 p.client_tag,
                 p.content_json,
                 COALESCE(m.board_id, '') AS board_id,
                 COALESCE(m.title, '帖子 #' || p.thread_id) AS thread_title,
                 COALESCE(m.author_id, '') AS thread_author_id
          FROM post_cache p
          LEFT JOIN thread_meta m
            ON m.site_id = p.site_id AND m.thread_id = p.thread_id
          WHERE p.site_id = ?
            AND p.author_id = ?
            AND p.is_deleted = 0
            ${filterBoard ? "AND COALESCE(m.board_id, '') = ?" : ''}
          ORDER BY p.posted_at_ms DESC, p.post_id DESC
          ''', variables: vars).get();

    final directory = _catalog(siteId);
    final out = <({CachedMemberPost post, bool hasQuoteBlock})>[];
    for (final row in rows) {
      final postId = row.read<String>('post_id');
      final threadId = row.read<String>('thread_id');
      final floor = row.readNullable<int>('floor');
      final authorId = row.read<String>('author_id');
      final postedAt = DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('posted_at_ms'),
        isUtc: true,
      );
      final editedMs = row.readNullable<int>('edited_at_ms');
      final editedAt = editedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(editedMs, isUtc: true);
      final clientTag = row.readNullable<String>('client_tag');
      final bid = row.read<String>('board_id');
      final boardName = bid.isEmpty ? '未知版块' : directory.label(bid);
      final threadTitle = row.read<String>('thread_title');
      final threadAuthorId = row.read<String>('thread_author_id');
      final contentJson = row.read<String>('content_json');

      final parsed = _extractMemberPostContent(contentJson);
      final MemberPostRole role;
      if (floor == 1) {
        role = MemberPostRole.starterOp;
      } else if (threadAuthorId.isNotEmpty && threadAuthorId == authorId) {
        role = MemberPostRole.opReply;
      } else {
        role = MemberPostRole.otherReply;
      }

      out.add((
        post: CachedMemberPost(
          postId: postId,
          threadId: threadId,
          boardId: bid,
          boardName: boardName,
          threadTitle: threadTitle,
          floor: floor,
          role: role,
          postedAt: postedAt,
          editedAt: editedAt,
          clientTag: clientTag,
          plainText: parsed.plainText,
          quotedAuthor: parsed.quotedAuthor,
          quotedExcerpt: parsed.quotedExcerpt,
          imageCount: parsed.imageCount,
          charCount: parsed.plainText.runes.length,
        ),
        hasQuoteBlock: parsed.hasQuoteBlock,
      ));
    }
    return out;
  }

  static double? _computeCoverageRatio(int cachedTotal, UserProfile? profile) {
    final totalPosts = profile?.postCount;
    if (totalPosts == null || totalPosts <= 0) return null;
    return (cachedTotal / totalPosts).clamp(0.0, 1.0);
  }

  static ({
    String plainText,
    String? quotedAuthor,
    String? quotedExcerpt,
    int imageCount,
    bool hasQuoteBlock,
  })
  _extractMemberPostContent(String contentJson) {
    try {
      final content = ContentCodec.decode(contentJson);
      String? quotedAuthor;
      String? quotedExcerpt;
      var hasQuoteBlock = false;
      var imageCount = 0;
      final bodyBlocks = <Block>[];

      for (final block in content.blocks) {
        if (block is QuoteBlock) {
          hasQuoteBlock = true;
          if (quotedExcerpt == null) {
            quotedAuthor = block.authorName?.trim();
            if (quotedAuthor != null && quotedAuthor.isEmpty) {
              quotedAuthor = null;
            }
            final rawQuote = Content(
              block.blocks,
            ).plainText().replaceAll(RegExp(r'\s+'), ' ').trim();
            if (rawQuote.isNotEmpty) {
              quotedExcerpt = _clipRunes(rawQuote, 70);
            }
          }
        } else {
          if (block is ImageBlock) imageCount++;
          bodyBlocks.add(block);
        }
      }

      final bodyText = Content(bodyBlocks).plainText().trim();
      return (
        plainText: bodyText,
        quotedAuthor: quotedAuthor,
        quotedExcerpt: quotedExcerpt,
        imageCount: imageCount,
        hasQuoteBlock: hasQuoteBlock,
      );
    } catch (_) {
      return (
        plainText: '',
        quotedAuthor: null,
        quotedExcerpt: null,
        imageCount: 0,
        hasQuoteBlock: false,
      );
    }
  }

  /// Cross-thread stratified round-robin sampling:
  /// 1. Group posts by `threadId`.
  /// 2. Within each group, prioritize substantial posts (`charCount >= 10`),
  ///    ordered by `min(charCount, 400)` DESC then `postedAt` DESC.
  /// 3. Order thread groups by their latest post time DESC.
  /// 4. Round-robin pick one post per thread group per pass so a single heated
  ///    thread cannot crowd out cross-thread diversity.
  static List<CachedMemberPost> _sampleDiverseMemberPosts(
    List<CachedMemberPost> posts,
  ) {
    final groups = <String, List<CachedMemberPost>>{};
    final groupLatest = <String, DateTime>{};
    for (final p in posts) {
      groups.putIfAbsent(p.threadId, () => <CachedMemberPost>[]).add(p);
      final prev = groupLatest[p.threadId];
      if (prev == null || p.postedAt.isAfter(prev)) {
        groupLatest[p.threadId] = p.postedAt;
      }
    }

    int compareWithinGroup(CachedMemberPost a, CachedMemberPost b) {
      final aSub = a.charCount >= 10 ? 1 : 0;
      final bSub = b.charCount >= 10 ? 1 : 0;
      if (aSub != bSub) return bSub.compareTo(aSub);
      final aWeight = math.min(a.charCount, 400);
      final bWeight = math.min(b.charCount, 400);
      if (aWeight != bWeight) return bWeight.compareTo(aWeight);
      return b.postedAt.compareTo(a.postedAt);
    }

    final orderedThreadIds = groups.keys.toList()
      ..sort((a, b) {
        final c = groupLatest[b]!.compareTo(groupLatest[a]!);
        if (c != 0) return c;
        return b.compareTo(a);
      });
    for (final list in groups.values) {
      list.sort(compareWithinGroup);
    }

    final result = <CachedMemberPost>[];
    var round = 0;
    var added = true;
    while (added) {
      added = false;
      for (final tid in orderedThreadIds) {
        final list = groups[tid]!;
        if (round < list.length) {
          result.add(list[round]);
          added = true;
        }
      }
      round++;
    }
    return result;
  }

  static String _clipRunes(String text, int maxRunes) {
    final runes = text.runes.toList();
    if (runes.length <= maxRunes) return text;
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }
}

final class _BoardAcc {
  _BoardAcc({required this.boardId, required this.boardName});

  final String boardId;
  final String boardName;
  int total = 0;
  int starterOp = 0;
  int reply = 0;
}

final class _ThreadAcc {
  _ThreadAcc({
    required this.threadId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.latestPostAt,
    required this.isAuthorOp,
  });

  final String threadId;
  final String boardId;
  final String boardName;
  final String threadTitle;
  DateTime latestPostAt;
  bool isAuthorOp;
  int count = 0;
}
