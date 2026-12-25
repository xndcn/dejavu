import 'package:drift/drift.dart';

@DataClassName('PostCacheRow')
@TableIndex(
  name: 'post_cache_thread_idx',
  columns: {#siteId, #threadId, #sortKey},
)
@TableIndex(
  name: 'post_cache_author_idx',
  columns: {#siteId, #authorId, #postedAtMs},
)
class PostCacheTable extends Table {
  @override
  String get tableName => 'post_cache';

  TextColumn get siteId => text()();
  TextColumn get postId => text()();
  TextColumn get threadId => text()();
  IntColumn get sortKey => integer()();
  IntColumn get floor => integer().nullable()();
  TextColumn get authorName => text()();
  TextColumn get authorId => text()();
  IntColumn get postedAtMs => integer()();
  IntColumn get editedAtMs => integer().nullable()();
  TextColumn get editNote => text().nullable()();
  TextColumn get clientTag => text().nullable()();
  TextColumn get clientTagUrl => text().nullable()();
  TextColumn get authorPreviewJson => text().nullable()();
  TextColumn get rawHtml => text()();
  TextColumn get contentJson => text()();
  TextColumn get plainText => text().withDefault(const Constant(''))();
  IntColumn get parserVersion => integer()();
  TextColumn get contentHash => text()();
  IntColumn get changedAtMs => integer().nullable()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  BoolColumn get canEdit => boolean().withDefault(const Constant(false))();
  IntColumn get fetchedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, postId};
}

@DataClassName('ThreadPageRow')
class ThreadPageTable extends Table {
  @override
  String get tableName => 'thread_page';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  IntColumn get page => integer()();
  IntColumn get firstSortKey => integer()();
  IntColumn get lastSortKey => integer()();
  IntColumn get postCount => integer()();
  IntColumn get fetchedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{
    siteId,
    threadId,
    page,
  };
}

@DataClassName('ThreadMetaRow')
class ThreadMetaTable extends Table {
  @override
  String get tableName => 'thread_meta';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get boardId => text()();
  TextColumn get title => text()();
  TextColumn get typeLabel => text().nullable()();
  TextColumn get authorName => text()();
  TextColumn get authorId => text()();
  IntColumn get createdDateMs => integer()();
  IntColumn get replyCount => integer().withDefault(const Constant(0))();
  IntColumn get viewCount => integer().withDefault(const Constant(0))();
  IntColumn get lastPostAtMs => integer()();
  TextColumn get lastPosterName => text()();
  BoolColumn get isSticky => boolean().withDefault(const Constant(false))();
  BoolColumn get hasImage => boolean().withDefault(const Constant(false))();
  BoolColumn get hasAttachment =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isDigest => boolean().withDefault(const Constant(false))();
  BoolColumn get isRated => boolean().withDefault(const Constant(false))();
  TextColumn get titleStyleJson => text().nullable()();
  IntColumn get totalPages => integer().nullable()();
  IntColumn get listPage => integer().nullable()();
  IntColumn get listTotalPages => integer().nullable()();
  IntColumn get listFetchedAtMs => integer().nullable()();
  IntColumn get fetchedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, threadId};
}

@DataClassName('ThreadStatSnapshotRow')
class ThreadStatSnapshotTable extends Table {
  @override
  String get tableName => 'thread_stat_snapshot';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  IntColumn get tsMs => integer()();
  IntColumn get replyCount => integer()();
  IntColumn get viewCount => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{
    siteId,
    threadId,
    tsMs,
  };
}

@DataClassName('ReadStateRow')
class ReadStateTable extends Table {
  TextColumn get origin => text().withDefault(const Constant('feed'))();
  TextColumn get fullSeconds => text().withDefault(const Constant(''))();
  // Presentation override only. Never erase the reader's actual checkpoint.
  BoolColumn get markedUnread => boolean().withDefault(const Constant(false))();
  IntColumn get readVersion => integer().withDefault(const Constant(0))();

  @override
  String get tableName => 'read_state';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get lastReadPostId => text().nullable()();
  IntColumn get lastReadSortKey => integer().nullable()();
  IntColumn get lastOpenedAtMs => integer()();
  IntColumn get lastReadReplyCount => integer().nullable()();
  IntColumn get lastTailPage => integer().nullable()();
  TextColumn get lastTailPostId => text().nullable()();
  IntColumn get activeSeconds => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, threadId};
}

@DataClassName('AiSummaryRow')
class AiSummaryTable extends Table {
  @override
  String get tableName => 'ai_summary';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  IntColumn get coveredUntilSortKey => integer()();
  IntColumn get coveredPostCount => integer()();
  TextColumn get summaryMd => text()();
  TextColumn get postIdsBySequenceJson => text()();
  TextColumn get citationsJson => text().withDefault(const Constant('[]'))();
  TextColumn get suggestedFollowupsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get auditSummary => text().withDefault(const Constant(''))();
  TextColumn get stepsJson => text().withDefault(const Constant('[]'))();
  IntColumn get elapsedMs => integer().withDefault(const Constant(0))();
  TextColumn get mode => text().withDefault(const Constant('standard'))();
  TextColumn get model => text()();
  TextColumn get promptHash => text().withDefault(const Constant(''))();
  IntColumn get promptVersion => integer()();
  IntColumn get createdAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{
    siteId,
    threadId,
    mode,
  };
}

@DataClassName('AiHotRadarRow')
@TableIndex(
  name: 'ai_hot_radar_lookup_idx',
  columns: {#siteId, #boardScope, #generatedAtMs},
)
class AiHotRadarTable extends Table {
  @override
  String get tableName => 'ai_hot_radar';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get siteId => text()();
  TextColumn get boardScope => text()();
  IntColumn get generatedAtMs => integer()();
  TextColumn get itemsJson => text()();
  TextColumn get model => text().nullable()();
}

@DataClassName('AiDailyDigestRow')
class AiDailyDigestTable extends Table {
  @override
  String get tableName => 'ai_daily_digest';

  TextColumn get siteId => text()();
  TextColumn get dateKey => text()();
  TextColumn get boardScope => text()();
  TextColumn get digestMd => text()();
  TextColumn get highlightsJson => text()();
  IntColumn get coveredThreadCount => integer()();
  TextColumn get model => text()();
  IntColumn get createdAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{
    siteId,
    dateKey,
    boardScope,
  };
}

@DataClassName('LlmUsageLogRow')
@TableIndex(name: 'llm_usage_log_ts_idx', columns: {#tsMs})
class LlmUsageLogTable extends Table {
  @override
  String get tableName => 'llm_usage_log';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get tsMs => integer()();
  TextColumn get siteId => text().nullable()();
  TextColumn get provider => text()();
  TextColumn get model => text()();
  TextColumn get feature => text()();
  IntColumn get estimatedPromptTokens => integer()();
  IntColumn get promptTokens => integer()();
  IntColumn get completionTokens => integer()();
  IntColumn get cachedTokens => integer().nullable()();
  RealColumn get estimatedCost => real().nullable()();
}

@DataClassName('ReadingActivityRow')
class ReadingActivityTable extends Table {
  @override
  String get tableName => 'reading_activity';

  TextColumn get siteId => text()();
  TextColumn get dateKey => text()();
  IntColumn get hourBucket => integer()();
  IntColumn get openedCount => integer().withDefault(const Constant(0))();
  IntColumn get activeSeconds => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{
    siteId,
    dateKey,
    hourBucket,
  };
}

@DataClassName('UserProfileCacheRow')
class UserProfileCacheTable extends Table {
  @override
  String get tableName => 'user_profile_cache';

  TextColumn get siteId => text()();
  TextColumn get userId => text()();
  TextColumn get profileJson => text()();
  IntColumn get fetchedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, userId};
}

@DataClassName('MemberTopicPageRow')
class MemberTopicPageTable extends Table {
  @override
  String get tableName => 'member_topic_page';
  TextColumn get siteId => text()();
  TextColumn get userId => text()();
  IntColumn get page => integer()();
  TextColumn get resultJson => text()();
  IntColumn get fetchedAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, userId, page};
}

@DataClassName('BoardListPageRow')
class BoardListPageTable extends Table {
  @override
  String get tableName => 'board_list_page_cache';

  TextColumn get siteId => text()();
  TextColumn get boardId => text()();
  IntColumn get page => integer()();
  TextColumn get resultJson => text()();
  IntColumn get fetchedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, boardId, page};
}

@DataClassName('DailyReadLogRow')
@TableIndex(name: 'daily_read_log_date_idx', columns: {#siteId, #dateKey})
class DailyReadLogTable extends Table {
  TextColumn get origin => text().withDefault(const Constant('feed'))();
  TextColumn get fullSeconds => text().withDefault(const Constant(''))();
  IntColumn get readVersion => integer().withDefault(const Constant(0))();

  @override
  String get tableName => 'daily_read_log';
  TextColumn get siteId => text()();
  TextColumn get dateKey => text()();
  TextColumn get threadId => text()();
  IntColumn get firstOpenedAtMs => integer()();
  IntColumn get lastOpenedAtMs => integer()();
  IntColumn get lastReplyCountSeen => integer().nullable()();
  TextColumn get lastReadPostId => text().nullable()();
  IntColumn get activeSeconds => integer().withDefault(const Constant(0))();
  @override
  Set<Column<Object>> get primaryKey => {siteId, dateKey, threadId};
}

@DataClassName('AiThreadQaSessionRow')
class AiThreadQaSessionTable extends Table {
  @override
  String get tableName => 'ai_thread_qa_session';
  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get turnsJson => text()();
  TextColumn get postIdsBySequenceJson => text()();
  TextColumn get suggestedFollowupsJson => text()();
  IntColumn get coveredUntilSortKey => integer()();
  TextColumn get model => text()();
  TextColumn get promptHash => text()();
  IntColumn get updatedAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, threadId};
}

@DataClassName('AiPromptOverrideRow')
class AiPromptOverrideTable extends Table {
  @override
  String get tableName => 'ai_prompt_override';
  TextColumn get promptKey => text()();
  TextColumn get customInstruction => text()();
  BoolColumn get fullOverride => boolean().withDefault(const Constant(false))();
  TextColumn get fullSystemPrompt => text().nullable()();
  IntColumn get updatedAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {promptKey};
}

@DataClassName('AiWatchlistTopicRow')
class AiWatchlistTopicTable extends Table {
  @override
  String get tableName => 'ai_watchlist_topic';
  TextColumn get siteId => text()();
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get keywordsJson => text()();
  TextColumn get boardScope => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer()();
  IntColumn get createdAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, id};
}

@DataClassName('AiDailyRecapRow')
class AiDailyRecapTable extends Table {
  @override
  String get tableName => 'ai_daily_recap';
  TextColumn get siteId => text()();
  TextColumn get dateKey => text()();
  TextColumn get recapMd => text()();
  TextColumn get readHighlightsJson => text()();
  TextColumn get missedHighlightsJson => text()();
  TextColumn get followupAlertsJson => text()();
  TextColumn get statsJson => text()();
  TextColumn get webCitationsJson => text().withDefault(const Constant('[]'))();
  TextColumn get auditSummary => text().withDefault(const Constant(''))();
  TextColumn get stepsJson => text().withDefault(const Constant('[]'))();
  IntColumn get elapsedMs => integer().withDefault(const Constant(0))();
  TextColumn get model => text()();
  TextColumn get promptHash => text()();
  IntColumn get createdAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, dateKey};
}

@DataClassName('AiTopicBroadsheetRow')
class AiTopicBroadsheetTable extends Table {
  @override
  String get tableName => 'ai_topic_broadsheet';
  TextColumn get siteId => text()();
  TextColumn get dateKey => text()();
  TextColumn get broadsheetMd => text()();
  TextColumn get topicsJson => text()();
  IntColumn get coveredThreadCount => integer()();
  TextColumn get model => text()();
  TextColumn get promptHash => text()();
  IntColumn get createdAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, dateKey};
}

@DataClassName('AiWatchlistBriefingRow')
class AiWatchlistBriefingTable extends Table {
  @override
  String get tableName => 'ai_watchlist_briefing';
  TextColumn get siteId => text()();
  TextColumn get briefingMd => text()();
  TextColumn get hitsJson => text()();
  TextColumn get model => text()();
  TextColumn get promptHash => text()();
  IntColumn get createdAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId};
}

@DataClassName('AiLivingArtifactRow')
@TableIndex(
  name: 'ai_living_artifact_kind_idx',
  columns: {#siteId, #kind, #updatedAtMs},
)
class AiLivingArtifactTable extends Table {
  @override
  String get tableName => 'ai_living_artifact';

  TextColumn get siteId => text()();
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get dateKey => text().nullable()();
  TextColumn get title => text()();
  TextColumn get brief => text().withDefault(const Constant(''))();
  TextColumn get boardScope => text().withDefault(const Constant('all'))();
  BoolColumn get pinned => boolean().withDefault(const Constant(false))();
  IntColumn get watermarkMs => integer().withDefault(const Constant(0))();
  IntColumn get unreadDeltaCount => integer().withDefault(const Constant(0))();
  TextColumn get payloadJson => text().withDefault(const Constant('{}'))();
  TextColumn get qaTurnsJson => text().withDefault(const Constant('[]'))();
  TextColumn get promptHash => text().withDefault(const Constant(''))();
  IntColumn get createdAtMs => integer()();
  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, id};
}

@DataClassName('ForumFavoriteThreadRow')
@TableIndex(
  name: 'forum_favorite_thread_order_idx',
  columns: {#siteId, #pageOrder},
)
class ForumFavoriteThreadTable extends Table {
  @override
  String get tableName => 'forum_favorite_thread';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get favId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get boardId => text()();
  TextColumn get boardName => text()();
  IntColumn get replyCount => integer().withDefault(const Constant(0))();
  IntColumn get lastPostAtMs => integer().nullable()();
  TextColumn get lastPoster => text().nullable()();
  IntColumn get pageOrder => integer().withDefault(const Constant(0))();
  IntColumn get syncedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, threadId};
}

@DataClassName('LocalPostNoteRow')
@TableIndex(
  name: 'local_post_note_thread_idx',
  columns: {#siteId, #threadId, #floor},
)
@TableIndex(name: 'local_post_note_saved_idx', columns: {#siteId, #savedAtMs})
class LocalPostNoteTable extends Table {
  @override
  String get tableName => 'local_post_note';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get postId => text()();
  IntColumn get floor => integer().nullable()();
  IntColumn get page => integer().nullable()();
  TextColumn get boardId => text()();
  TextColumn get boardName => text()();
  TextColumn get threadTitle => text()();
  TextColumn get authorId => text()();
  TextColumn get authorName => text()();
  BoolColumn get isOp => boolean().withDefault(const Constant(false))();
  IntColumn get postedAtMs => integer()();
  IntColumn get savedAtMs => integer()();
  IntColumn get updatedAtMs => integer()();
  TextColumn get contentJson => text()();
  TextColumn get rawHtml => text().withDefault(const Constant(''))();
  IntColumn get parserVersion => integer().withDefault(const Constant(1))();
  TextColumn get contentHash => text()();
  TextColumn get plainText => text()();
  TextColumn get noteText => text().withDefault(const Constant(''))();
  BoolColumn get explicitBookmark =>
      boolean().withDefault(const Constant(true))();
  IntColumn get imageCount => integer().withDefault(const Constant(0))();
  TextColumn get coverImageUrl => text().nullable()();
  TextColumn get clientTag => text().nullable()();
  TextColumn get liveStatus => text().withDefault(const Constant('ok'))();
  IntColumn get liveCheckedAtMs => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, postId};
}

@DataClassName('LocalPostHighlightRow')
@TableIndex(name: 'local_post_highlight_post_idx', columns: {#siteId, #postId})
@TableIndex(
  name: 'local_post_highlight_thread_idx',
  columns: {#siteId, #threadId},
)
class LocalPostHighlightTable extends Table {
  @override
  String get tableName => 'local_post_highlight';

  TextColumn get id => text()();
  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get postId => text()();
  TextColumn get color => text()();
  TextColumn get origin => text().withDefault(const Constant('user'))();
  TextColumn get aiMode => text().withDefault(const Constant(''))();
  IntColumn get blockIndex => integer()();
  IntColumn get startOffset => integer()();
  IntColumn get endOffset => integer()();
  TextColumn get exactText => text()();
  TextColumn get prefix => text().withDefault(const Constant(''))();
  TextColumn get suffix => text().withDefault(const Constant(''))();
  TextColumn get noteText => text().withDefault(const Constant(''))();
  IntColumn get createdAtMs => integer()();
  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

@DataClassName('ComposeDraftRow')
@TableIndex(
  name: 'compose_draft_site_updated_idx',
  columns: {#siteId, #updatedAtMs},
)
@TableIndex(
  name: 'compose_draft_lookup_idx',
  columns: {#siteId, #kind, #threadId},
)
class ComposeDraftTable extends Table {
  @override
  String get tableName => 'compose_draft';

  TextColumn get id => text()();
  TextColumn get siteId => text()();
  TextColumn get kind => text()();
  TextColumn get boardId => text()();
  TextColumn get boardName => text().withDefault(const Constant(''))();
  TextColumn get threadId => text().nullable()();
  TextColumn get threadTitle => text().withDefault(const Constant(''))();
  TextColumn get typeId => text().nullable()();
  TextColumn get subject => text().withDefault(const Constant(''))();
  TextColumn get markdownBody => text().withDefault(const Constant(''))();
  TextColumn get targetPostId => text().nullable()();
  IntColumn get targetFloor => integer().nullable()();
  TextColumn get targetAuthor => text().nullable()();
  TextColumn get targetTimeText => text().nullable()();
  TextColumn get targetExcerpt => text().withDefault(const Constant(''))();
  TextColumn get targetMode => text().withDefault(const Constant('reply'))();
  TextColumn get attachmentsJson => text().withDefault(const Constant('[]'))();
  TextColumn get optionsJson => text().withDefault(const Constant('{}'))();
  IntColumn get updatedAtMs => integer()();
  IntColumn get createdAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

@DataClassName('MyThreadMirrorRow')
@TableIndex(name: 'my_thread_mirror_order_idx', columns: {#siteId, #pageOrder})
class MyThreadMirrorTable extends Table {
  @override
  String get tableName => 'my_thread_mirror';

  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get title => text()();
  TextColumn get boardId => text()();
  TextColumn get boardName => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('common'))();
  TextColumn get statusLabel => text().withDefault(const Constant('正常'))();
  TextColumn get lastPosterName => text().withDefault(const Constant(''))();
  IntColumn get lastPostAtMs => integer().nullable()();
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();
  IntColumn get pageOrder => integer().withDefault(const Constant(0))();
  IntColumn get syncedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, threadId};
}

@DataClassName('MyPostMirrorRow')
@TableIndex(name: 'my_post_mirror_order_idx', columns: {#siteId, #pageOrder})
class MyPostMirrorTable extends Table {
  @override
  String get tableName => 'my_post_mirror';

  TextColumn get siteId => text()();
  TextColumn get postId => text()();
  TextColumn get threadId => text()();
  TextColumn get threadTitle => text()();
  TextColumn get boardId => text()();
  TextColumn get boardName => text().withDefault(const Constant(''))();
  TextColumn get excerpt => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('common'))();
  TextColumn get statusLabel => text().withDefault(const Constant('正常'))();
  IntColumn get postedAtMs => integer().nullable()();
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();
  IntColumn get pageOrder => integer().withDefault(const Constant(0))();
  IntColumn get syncedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, postId};
}

@DataClassName('AuthoredPostSourceRow')
@TableIndex(
  name: 'authored_post_source_thread_idx',
  columns: {#siteId, #threadId},
)
class AuthoredPostSourceTable extends Table {
  @override
  String get tableName => 'authored_post_source';

  TextColumn get siteId => text()();
  TextColumn get postId => text()();
  TextColumn get threadId => text()();
  TextColumn get subject => text().withDefault(const Constant(''))();
  TextColumn get markdownBody => text()();
  TextColumn get bbcodeHash => text().withDefault(const Constant(''))();
  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{siteId, postId};
}

@DataClassName('ImageReadingRow')
@TableIndex(name: 'ai_image_reading_thread_idx', columns: {#siteId, #threadId})
@TableIndex(name: 'ai_image_reading_post_idx', columns: {#siteId, #postId})
@TableIndex(
  name: 'ai_image_reading_updated_idx',
  columns: {#siteId, #updatedAtMs},
)
class AiImageReadingTable extends Table {
  @override
  String get tableName => 'ai_image_reading';
  TextColumn get siteId => text()();
  TextColumn get imageKey => text()();
  TextColumn get imageUrl => text()();
  TextColumn get attachmentId => text().nullable()();
  TextColumn get threadId => text()();
  TextColumn get postId => text()();
  IntColumn get floor => integer().nullable()();
  IntColumn get imageIndex => integer()();
  TextColumn get shortLabel => text()();
  TextColumn get summaryText => text()();
  TextColumn get ocrText => text()();
  TextColumn get detailLevel => text()();
  TextColumn get source => text()();
  TextColumn get model => text()();
  IntColumn get promptVersion => integer().withDefault(const Constant(1))();
  IntColumn get createdAtMs => integer()();
  IntColumn get updatedAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, imageKey};
}

@DataClassName('AiThreadGistRow')
@TableIndex(
  name: 'ai_thread_gist_updated_idx',
  columns: {#siteId, #updatedAtMs},
)
class AiThreadGistTable extends Table {
  @override
  String get tableName => 'ai_thread_gist';
  TextColumn get siteId => text()();
  TextColumn get threadId => text()();
  TextColumn get gist => text()();
  TextColumn get source => text()();
  IntColumn get coveredReplyCount => integer().withDefault(const Constant(0))();
  IntColumn get coveredUntilSortKey => integer().nullable()();
  TextColumn get model => text().withDefault(const Constant(''))();
  TextColumn get promptHash => text().withDefault(const Constant(''))();
  IntColumn get createdAtMs => integer()();
  IntColumn get updatedAtMs => integer()();
  @override
  Set<Column<Object>> get primaryKey => {siteId, threadId};
}

/// Account-specific history. No raw HTML, actionable links or PM content.
@DataClassName('ThreadNoticeRow')
@TableIndex(
  name: 'thread_notice_order_idx',
  columns: {#siteId, #owner, #sortKey, #noticeKey},
)
@TableIndex(
  name: 'thread_notice_unread_idx',
  columns: {#siteId, #owner, #isNew, #threadId},
)
class ThreadNoticeTable extends Table {
  @override
  String get tableName => 'thread_notice';
  TextColumn get siteId => text()();
  TextColumn get owner => text()();
  TextColumn get noticeKey => text()();
  TextColumn get threadId => text()();
  TextColumn get postId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get author => text()();
  TextColumn get timeLabel => text()();
  BoolColumn get isNew => boolean().withDefault(const Constant(false))();
  IntColumn get sortKey => integer()();

  @override
  Set<Column<Object>> get primaryKey => {siteId, owner, noticeKey};
}

/// Forum notices about the account, in the forum's own words. Same scope and
/// protection as [ThreadNoticeTable].
@DataClassName('SystemNoticeRow')
class SystemNoticeTable extends Table {
  @override
  String get tableName => 'system_notice';
  TextColumn get siteId => text()();
  TextColumn get owner => text()();
  TextColumn get noticeKey => text()();
  TextColumn get message => text()();
  TextColumn get title => text().nullable()();
  TextColumn get threadId => text().nullable()();
  TextColumn get actor => text()();
  TextColumn get action => text()();
  TextColumn get reason => text()();
  TextColumn get timeLabel => text()();
  BoolColumn get isNew => boolean()();
  IntColumn get sortKey => integer()();

  @override
  Set<Column<Object>> get primaryKey => {siteId, owner, noticeKey};
}

/// Visits while the forum menu has an unresolved count but no target IDs yet.
@DataClassName('PendingNoticeVisit')
class PendingNoticeVisitTable extends Table {
  @override
  String get tableName => 'pending_notice_visit';
  TextColumn get siteId => text()();
  TextColumn get owner => text()();
  TextColumn get threadId => text()();
  IntColumn get openedAtMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {siteId, owner, threadId};
}

/// One recognition per site, input byte digest and model revision.
@DataClassName('LocalImageTextRow')
class LocalImageTextTable extends Table {
  @override
  String get tableName => 'local_image_text';
  TextColumn get siteId => text()();
  TextColumn get imageHash => text()();
  TextColumn get model => text()();
  TextColumn get revision => text()();
  TextColumn get originalText => text()();
  TextColumn get correctedText => text().nullable()();
  TextColumn get metadataJson => text()();
  IntColumn get updatedAtMs => integer()();
  // Virtual, also used by the external-content FTS index.
  TextColumn get ocrText =>
      text().generatedAs(coalesce([correctedText, originalText]))();

  @override
  Set<Column<Object>> get primaryKey => {siteId, imageHash, model};
}

@DataClassName('LocalImageSourceRow')
@TableIndex(
  name: 'local_image_source_thread_idx',
  columns: {#siteId, #threadId},
)
@TableIndex(
  name: 'local_image_source_archive_idx',
  columns: {#siteId, #imageHash, #model},
)
class LocalImageSourceTable extends Table {
  @override
  String get tableName => 'local_image_source';
  TextColumn get siteId => text()();
  TextColumn get imageKey => text()();
  TextColumn get imageUrl => text()();
  TextColumn get threadId => text()();
  TextColumn get postId => text()();
  IntColumn get floor => integer().nullable()();
  IntColumn get imageIndex => integer()();
  TextColumn get imageHash => text()();
  TextColumn get model => text()();
  // Quality belongs to the binding. The same bytes can serve as another
  // attachment's original, and both should share one recognition.
  BoolColumn get thumbnail => boolean().withDefault(const Constant(false))();
  @override
  Set<Column<Object>> get primaryKey => {siteId, imageKey, postId};
}

/// A file may outlive its layout hint or vice versa. Null fileBytes means
/// only the dimensions survived eviction (or came from a thumbnail).
@DataClassName('ImageIndexRow')
class ImageIndexTable extends Table {
  @override
  String get tableName => 'image_cache_index';
  TextColumn get siteId => text()();
  TextColumn get imageKey => text()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();
  TextColumn get mimeExt => text()();
  BoolColumn get animated => boolean()();
  BoolColumn get thumbnail => boolean()();
  IntColumn get fileBytes => integer().nullable()();
  IntColumn get layoutOrder => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {siteId, imageKey};
}

@DataClassName('VideoMetadataRow')
class VideoMetadataTable extends Table {
  @override
  String get tableName => 'video_metadata';
  TextColumn get siteId => text()();
  TextColumn get cacheKey => text()();
  IntColumn get cacheOrder => integer()();
  TextColumn get metadataJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {siteId, cacheKey};
}

@DataClassName('AiTaskDraftRow')
class AiTaskDraftTable extends Table {
  @override
  String get tableName => 'ai_task_draft';
  TextColumn get siteId => text()();
  TextColumn get taskId => text()();
  TextColumn get draftJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {siteId, taskId};
}
