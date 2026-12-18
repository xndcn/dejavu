import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import 'database.dart';
import 'tables.dart';

enum ComposeDraftKind { reply, newThread, editPost }

/// Persistent local draft for either a reply (one per thread) or a new thread
/// (multiple drafts supported per board).
final class ComposeDraft {
  ComposeDraft({
    required this.id,
    required this.siteId,
    required this.kind,
    required this.boardId,
    required this.updatedAt,
    required this.createdAt,
    this.boardName = '',
    this.threadId,
    this.threadTitle = '',
    this.typeId,
    this.subject = '',
    this.markdownBody = '',
    this.target,
    this.targetMode = ReplyTargetMode.reply,
    List<ComposeAttachment> attachments = const <ComposeAttachment>[],
    this.options = const ComposeOptions(),
  }) : attachments = List<ComposeAttachment>.unmodifiable(attachments);

  final String id;
  final String siteId;
  final ComposeDraftKind kind;
  final String boardId;
  final String boardName;
  final String? threadId;
  final String threadTitle;
  final String? typeId;
  final String subject;
  final String markdownBody;
  final ComposeTarget? target;
  final ReplyTargetMode targetMode;
  final List<ComposeAttachment> attachments;
  final ComposeOptions options;
  final DateTime updatedAt;
  final DateTime createdAt;

  /// Canonical stable draft ID for a thread reply (`reply:<siteId>:<threadId>`).
  static String replyDraftId(String siteId, String threadId) =>
      'reply:$siteId:$threadId';

  /// Generates a unique draft ID for a new thread compose session.
  static String newThreadDraftId(
    String siteId,
    String boardId, {
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now().toUtc()).microsecondsSinceEpoch;
    return 'newthread:$siteId:$boardId:$ts';
  }

  /// Canonical stable draft ID for editing an existing post (`edit:<siteId>:<postId>`).
  static String editPostDraftId(String siteId, String postId) =>
      'edit:$siteId:$postId';

  /// Whether this draft contains any meaningful user input worth persisting.
  bool get hasContent =>
      subject.trim().isNotEmpty ||
      markdownBody.trim().isNotEmpty ||
      attachments.isNotEmpty ||
      target != null;

  /// Non-whitespace character count for compact pill summaries.
  int get bodyCharCount => markdownBody.trim().runes.length;

  ComposeDraft copyWith({
    String? id,
    String? siteId,
    ComposeDraftKind? kind,
    String? boardId,
    String? boardName,
    String? threadId,
    String? threadTitle,
    String? typeId,
    bool clearTypeId = false,
    String? subject,
    String? markdownBody,
    ComposeTarget? target,
    bool clearTarget = false,
    ReplyTargetMode? targetMode,
    List<ComposeAttachment>? attachments,
    ComposeOptions? options,
    DateTime? updatedAt,
    DateTime? createdAt,
  }) {
    return ComposeDraft(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      kind: kind ?? this.kind,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      threadId: threadId ?? this.threadId,
      threadTitle: threadTitle ?? this.threadTitle,
      typeId: clearTypeId ? null : (typeId ?? this.typeId),
      subject: subject ?? this.subject,
      markdownBody: markdownBody ?? this.markdownBody,
      target: clearTarget ? null : (target ?? this.target),
      targetMode: targetMode ?? this.targetMode,
      attachments: attachments ?? this.attachments,
      options: options ?? this.options,
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Reactive Drift store for `compose_draft` (protected from `CacheEvictor` and
/// `HistoryPruner`).
class ComposeDraftStore {
  ComposeDraftStore(this._db);

  final DejavuDatabase _db;

  /// Watches all drafts for [siteId] ordered by most recently updated first,
  /// optionally filtered by [boardId] or [kind].
  Stream<List<ComposeDraft>> watchAllDrafts(
    String siteId, {
    String? boardId,
    ComposeDraftKind? kind,
  }) {
    final query = _db.select(_db.composeDraftTable)
      ..where((t) {
        Expression<bool> pred = t.siteId.equals(siteId);
        if (boardId != null && boardId.isNotEmpty) {
          pred = pred & t.boardId.equals(boardId);
        }
        if (kind != null) {
          pred = pred & t.kind.equals(_kindToDb(kind));
        }
        return pred;
      })
      ..orderBy(<OrderingTerm Function(ComposeDraftTable)>[
        (t) => OrderingTerm.desc(t.updatedAtMs),
      ]);
    return query.watch().map((rows) => rows.map(_rowToDraft).toList());
  }

  /// Watches the total number of saved drafts for [siteId].
  Stream<int> watchDraftCount(String siteId) {
    final table = _db.composeDraftTable;
    final count = table.id.count();
    final query = _db.selectOnly(table)
      ..addColumns([count])
      ..where(table.siteId.equals(siteId));
    return query.watchSingle().map((row) => row.read(count)!);
  }

  /// Watches the active reply draft for a single thread (`null` if none).
  Stream<ComposeDraft?> watchThreadDraft(String siteId, String threadId) {
    final query = _db.select(_db.composeDraftTable)
      ..where(
        (t) =>
            t.siteId.equals(siteId) &
            t.kind.equals('reply') &
            t.threadId.equals(threadId),
      )
      ..orderBy(<OrderingTerm Function(ComposeDraftTable)>[
        (t) => OrderingTerm.desc(t.updatedAtMs),
      ])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _rowToDraft(row),
    );
  }

  /// Lightweight table-change notification stream (zero active Drift query
  /// subscription) so callers can refresh draft counts without holding an open
  /// Drift `watch` query during test teardown.
  Stream<void> get draftChanges => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.composeDraftTable))
      .map((_) {});

  /// Loads a single draft by primary key.
  Future<ComposeDraft?> getDraft(String draftId) async {
    final row = await (_db.select(
      _db.composeDraftTable,
    )..where((t) => t.id.equals(draftId))).getSingleOrNull();
    return row == null ? null : _rowToDraft(row);
  }

  /// Loads the reply draft for a thread if present.
  Future<ComposeDraft?> getThreadDraft(String siteId, String threadId) async {
    final row =
        await (_db.select(_db.composeDraftTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.kind.equals('reply') &
                    t.threadId.equals(threadId),
              )
              ..orderBy(<OrderingTerm Function(ComposeDraftTable)>[
                (t) => OrderingTerm.desc(t.updatedAtMs),
              ])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _rowToDraft(row);
  }

  /// Watches the set of thread IDs that currently have a saved reply draft
  /// (used by `EditorialFeedRow` to render a crisp draft badge).
  Stream<Set<String>> watchDraftThreadIds(String siteId) {
    final table = _db.composeDraftTable;
    final query = _db.selectOnly(table)
      ..addColumns([table.threadId])
      ..where(table.siteId.equals(siteId) & table.kind.equals('reply'));
    return query.watch().map(
      (rows) => {
        for (final row in rows)
          if (row.read(table.threadId) case final String id when id.isNotEmpty)
            id,
      },
    );
  }

  /// Watches non-zero draft counts grouped by board ID for filter chips.
  Stream<Map<String, int>> watchDraftBoardCounts(String siteId) {
    final table = _db.composeDraftTable;
    final count = table.id.count();
    final query = _db.selectOnly(table)
      ..addColumns([table.boardId, count])
      ..where(table.siteId.equals(siteId) & table.boardId.equals('').not())
      ..groupBy([table.boardId]);
    return query.watch().map(
      (rows) => {
        for (final row in rows) row.read(table.boardId)!: row.read(count)!,
      },
    );
  }

  /// Inserts or replaces a [ComposeDraft].
  Future<void> upsertDraft(ComposeDraft draft) async {
    await _db
        .into(_db.composeDraftTable)
        .insertOnConflictUpdate(
          ComposeDraftTableCompanion.insert(
            id: draft.id,
            siteId: draft.siteId,
            kind: _kindToDb(draft.kind),
            boardId: draft.boardId,
            boardName: Value<String>(draft.boardName),
            threadId: Value<String?>(draft.threadId),
            threadTitle: Value<String>(draft.threadTitle),
            typeId: Value<String?>(draft.typeId),
            subject: Value<String>(draft.subject),
            markdownBody: Value<String>(draft.markdownBody),
            targetPostId: Value<String?>(draft.target?.postId),
            targetFloor: Value<int?>(draft.target?.floor),
            targetAuthor: Value<String?>(draft.target?.authorName),
            targetTimeText: Value<String?>(draft.target?.timeText),
            targetExcerpt: Value<String>(draft.target?.excerpt ?? ''),
            targetMode: Value<String>(
              draft.targetMode == ReplyTargetMode.quote ? 'quote' : 'reply',
            ),
            attachmentsJson: Value<String>(
              jsonEncode(draft.attachments.map((a) => a.toJson()).toList()),
            ),
            optionsJson: Value<String>(jsonEncode(draft.options.toJson())),
            updatedAtMs: draft.updatedAt.toUtc().millisecondsSinceEpoch,
            createdAtMs: draft.createdAt.toUtc().millisecondsSinceEpoch,
          ),
        );
  }

  /// Deletes a single draft by ID and returns the removed draft if it existed
  /// (allowing callers to clean up staged attachment files on disk).
  Future<ComposeDraft?> deleteDraft(String draftId) async {
    final existing = await getDraft(draftId);
    await (_db.delete(
      _db.composeDraftTable,
    )..where((t) => t.id.equals(draftId))).go();
    return existing;
  }

  /// Strips remote `remoteAid` / `uploadHash` values from all drafts of
  /// [siteId] upon logout so a subsequent user session never submits stale
  /// server attachment IDs belonging to another account.
  Future<int> clearRemoteAttachmentAids(String siteId) async {
    final rows = await (_db.select(
      _db.composeDraftTable,
    )..where((t) => t.siteId.equals(siteId))).get();
    var updated = 0;
    await _db.transaction(() async {
      for (final row in rows) {
        final draft = _rowToDraft(row);
        final hasRemote = draft.attachments.any(
          (a) =>
              (a.remoteAid != null && a.remoteAid!.isNotEmpty) ||
              (a.uploadHash != null && a.uploadHash!.isNotEmpty),
        );
        if (!hasRemote) continue;
        final scrubbed = draft.attachments
            .map(
              (a) => a.copyWith(
                clearRemoteAid: true,
                clearUploadHash: true,
                status: ComposeAttachmentStatus.pending,
                progress: 0,
              ),
            )
            .toList();
        await (_db.update(
          _db.composeDraftTable,
        )..where((t) => t.id.equals(draft.id))).write(
          ComposeDraftTableCompanion(
            attachmentsJson: Value<String>(
              jsonEncode(scrubbed.map((a) => a.toJson()).toList()),
            ),
          ),
        );
        updated++;
      }
    });
    return updated;
  }

  /// 0ms SQLite substring search over subject, threadTitle, markdownBody,
  /// targetAuthor, and boardName for `CollectionsPage` cross-tab search.
  Future<List<ComposeDraft>> searchDrafts(
    String siteId,
    String query, {
    String? boardId,
    int limit = 60,
  }) async {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) {
      final rows =
          await (_db.select(_db.composeDraftTable)
                ..where((t) {
                  Expression<bool> pred = t.siteId.equals(siteId);
                  if (boardId != null && boardId.isNotEmpty) {
                    pred = pred & t.boardId.equals(boardId);
                  }
                  return pred;
                })
                ..orderBy(<OrderingTerm Function(ComposeDraftTable)>[
                  (t) => OrderingTerm.desc(t.updatedAtMs),
                ])
                ..limit(limit))
              .get();
      return rows.map(_rowToDraft).toList();
    }

    final boardClause = (boardId != null && boardId.isNotEmpty)
        ? ' AND board_id = ?3 '
        : '';
    final vars = <Variable<Object>>[
      Variable.withString(siteId),
      Variable.withString(needle),
      if (boardId != null && boardId.isNotEmpty) Variable.withString(boardId),
      Variable.withInt(limit),
    ];
    final limitParam = (boardId != null && boardId.isNotEmpty) ? '?4' : '?3';

    final rows = await _db
        .customSelect(
          'SELECT * FROM compose_draft '
          'WHERE site_id = ?1 $boardClause '
          'AND ('
          '  instr(lower(subject), ?2) > 0 '
          '  OR instr(lower(thread_title), ?2) > 0 '
          '  OR instr(lower(markdown_body), ?2) > 0 '
          "  OR instr(lower(coalesce(target_author, '')), ?2) > 0 "
          '  OR instr(lower(board_name), ?2) > 0'
          ') '
          'ORDER BY updated_at_ms DESC LIMIT $limitParam',
          variables: vars,
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            _db.composeDraftTable,
          },
        )
        .get();
    return rows.map((r) {
      final mapped = _db.composeDraftTable.map(r.data);
      return _rowToDraft(mapped);
    }).toList();
  }

  static String _kindToDb(ComposeDraftKind kind) => switch (kind) {
    ComposeDraftKind.newThread => 'newthread',
    ComposeDraftKind.editPost => 'editpost',
    ComposeDraftKind.reply => 'reply',
  };

  static ComposeDraftKind _kindFromDb(String raw) => switch (raw) {
    'newthread' => ComposeDraftKind.newThread,
    'editpost' => ComposeDraftKind.editPost,
    _ => ComposeDraftKind.reply,
  };

  static ComposeDraft _rowToDraft(ComposeDraftRow row) {
    final attachments = <ComposeAttachment>[];
    try {
      final decoded = jsonDecode(row.attachmentsJson);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            attachments.add(
              ComposeAttachment.fromJson(
                item.map((k, v) => MapEntry(k.toString(), v)),
              ),
            );
          }
        }
      }
    } catch (_) {}

    var options = const ComposeOptions();
    try {
      final decoded = jsonDecode(row.optionsJson);
      if (decoded is Map) {
        options = ComposeOptions.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {}

    final targetPid = row.targetPostId;
    final target = (targetPid != null && targetPid.isNotEmpty)
        ? ComposeTarget(
            postId: targetPid,
            floor: row.targetFloor,
            authorName: row.targetAuthor ?? '',
            timeText: row.targetTimeText,
            excerpt: row.targetExcerpt,
          )
        : null;

    return ComposeDraft(
      id: row.id,
      siteId: row.siteId,
      kind: _kindFromDb(row.kind),
      boardId: row.boardId,
      boardName: row.boardName,
      threadId: row.threadId,
      threadTitle: row.threadTitle,
      typeId: row.typeId,
      subject: row.subject,
      markdownBody: row.markdownBody,
      target: target,
      targetMode: row.targetMode == 'quote'
          ? ReplyTargetMode.quote
          : ReplyTargetMode.reply,
      attachments: attachments,
      options: options,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.updatedAtMs,
        isUtc: true,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.createdAtMs,
        isUtc: true,
      ),
    );
  }
}
