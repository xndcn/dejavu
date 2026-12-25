import 'dart:io';

import 'package:ai_core/ai_core.dart'
    show ReaderMemoryEdits, ReaderMemoryProfile;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _StubFavoriteAdapter implements FavoriteForumAdapter {
  _StubFavoriteAdapter({
    this.pages = const <int, FavoriteThreadsPage>{},
    this.threadPages = const <int, ThreadPage>{},
  });

  Map<int, FavoriteThreadsPage> pages;
  Map<int, ThreadPage> threadPages;
  bool failAdd = false;
  bool failRemove = false;
  final List<String> addedTids = <String>[];
  final List<String> removedTids = <String>[];

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.favorites,
  };
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return threadPages[1]!;
  }

  @override
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    return pages[page] ??
        FavoriteThreadsPage(
          items: const <FavoriteThreadEntry>[],
          page: page,
          totalPages: page,
        );
  }

  @override
  Future<void> addThreadFavorite(
    String threadId, {
    ForumCancellation? cancellation,
  }) async {
    if (failAdd) throw const NetworkException('add failed');
    addedTids.add(threadId);
  }

  @override
  Future<void> removeThreadFavorite(
    String threadId, {
    String? favId,
    ForumCancellation? cancellation,
  }) async {
    if (failRemove) throw const NetworkException('remove failed');
    removedTids.add(threadId);
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _UpgradingReparser implements RawHtmlReparser {
  @override
  int get currentParserVersion => 3;

  @override
  Future<ReparsedPost> reparse(String rawHtml) async {
    return ReparsedPost(
      content: Content(<Block>[
        TextBlock(<Inline>[TextRun('reparsed:$rawHtml')]),
      ]),
      contentHash: 'hash:$rawHtml',
    );
  }
}

void main() {
  test(
    'v23 migration is repeatable and AI edits preserve snapshot, selector and origin through undo and VFS',
    () async {
      final dir = await Directory.systemTemp.createTemp('highlight_v23_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      var db = DejavuDatabase(NativeDatabase(file));
      CollectionsStore store() =>
          CollectionsStore(db: db, adapter: _StubFavoriteAdapter());
      final now = DateTime.utc(2026);
      final post = Post(
        id: 'p',
        sortKey: 1,
        authorId: 'u',
        authorName: '作者',
        postedAt: now,
        content: Content([
          TextBlock([const TextRun('甲乙丙')]),
        ]),
        rawHtml: '',
        contentHash: 'h',
      );
      Future<LocalPostHighlight> save(bool ai) => store().upsertHighlight(
        id: 'line',
        threadId: 't',
        threadTitle: '标题',
        boardId: '2',
        post: post,
        color: ai ? HighlightColor.c4 : HighlightColor.c2,
        blockIndex: 0,
        startOffset: 1,
        endOffset: 2,
        exactText: '乙',
        prefix: '甲',
        suffix: '丙',
        origin: ai ? HighlightOrigin.ai : HighlightOrigin.user,
        aiMode: ai ? 'explain' : '',
        noteText: ai ? '释义' : '',
      );
      await save(false);
      for (final column in ['origin', 'ai_mode']) {
        await db.customStatement(
          'ALTER TABLE local_post_highlight DROP COLUMN $column',
        );
      }
      for (var i = 0; i < 2; i++) {
        await db.customStatement('PRAGMA user_version=23');
        await db.close();
        db = DejavuDatabase(NativeDatabase(file));
        final old = (await store().loadHighlightsForPost('p')).single;
        expect(old.origin, HighlightOrigin.user);
        expect(old.aiMode, isEmpty);
        expect(old.exactText, '乙');
      }
      addTearDown(db.close);
      await save(true);
      final saved = (await store().loadHighlightsForPost('p')).single;
      expect(saved.isAi, isTrue);
      expect(saved.aiMode, 'explain');
      await store().updateHighlightAiContent(
        saved.id,
        noteText: '补充',
        aiMode: 'check',
      );
      final row = (await store().loadHighlightsForPost('p')).single;
      expect(
        row,
        saved.copyWith(
          noteText: '补充',
          aiMode: 'check',
          updatedAt: row.updatedAt,
        ),
      );
      Future<void> staleWrite(LocalPostHighlight old) =>
          store().updateHighlightAiContent(
            old.id,
            noteText: '迟到的解读',
            aiMode: 'simplify',
            expected: old,
          );
      final conflict = throwsA(isA<HighlightConflictException>());
      await expectLater(staleWrite(saved), conflict);
      expect((await store().loadHighlightsForPost('p')).single, row);
      await expectLater(
        store().upsertHighlight(
          id: 'other',
          threadId: 't',
          threadTitle: '标题',
          boardId: '2',
          post: post,
          color: HighlightColor.c4,
          blockIndex: 0,
          startOffset: 1,
          endOffset: 2,
          exactText: '乙',
          origin: HighlightOrigin.ai,
          noteText: '不同请求',
        ),
        conflict,
      );
      final deleted = await store().deleteHighlight(row.id);
      await expectLater(staleWrite(row), conflict);
      await store().restoreHighlight(deleted!.highlight);
      expect((await store().loadHighlightsForPost('p')).single, row);
      final executor = AgentSqlExecutor(
        db,
        siteId: '4d4y',
        catalog: siteBoardCatalog('4d4y'),
      );
      expect((await executor.loadLocalPostHighlights()).single.origin, 'ai');
      expect(
        await store()
            .watchNotesWithHighlights(origin: HighlightOrigin.user)
            .first,
        isEmpty,
      );
      final note =
          (await store()
                  .watchNotesWithHighlights(origin: HighlightOrigin.ai)
                  .first)
              .single
              .note;
      await store().upsertHighlightOnSnapshot(
        id: 'line',
        note: note,
        color: HighlightColor.c4,
        origin: HighlightOrigin.ai,
        aiMode: 'simplify',
        noteText: '简单',
        blockIndex: 0,
        startOffset: 1,
        endOffset: 2,
        exactText: '乙',
      );
      expect(
        (await store().loadHighlightsForPost('p')).single.aiMode,
        'simplify',
      );
      await store().deletePostNote(note.postId);
      await expectLater(
        store().upsertHighlightOnSnapshot(
          id: 'orphan',
          note: note,
          color: HighlightColor.c4,
          blockIndex: 0,
          startOffset: 1,
          endOffset: 2,
          exactText: '乙',
          origin: HighlightOrigin.ai,
          noteText: '已删除',
        ),
        conflict,
      );
      expect(await store().loadHighlightsForPost('p'), isEmpty);
    },
  );

  test(
    'v11 to v12 migrates cleanly and creates protected tables & indices',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_v12_migrate_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v11.sqlite');

      final v11 = DejavuDatabase(NativeDatabase(file));
      await v11.customStatement('DROP TABLE forum_favorite_thread');
      await v11.customStatement('DROP TABLE local_post_note');
      await v11.customStatement('PRAGMA user_version = 11');
      await v11.close();

      final v12 = DejavuDatabase(NativeDatabase(file));
      addTearDown(v12.close);
      expect(v12.schemaVersion, 34);

      final tables = await v12
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('forum_favorite_thread', 'local_post_note')",
          )
          .get();
      expect(tables.map((r) => r.read<String>('name')).toSet(), const {
        'forum_favorite_thread',
        'local_post_note',
      });
      expect(
        kProtectedTables,
        containsAll(<String>['forum_favorite_thread', 'local_post_note']),
      );
    },
  );

  test(
    'syncRemoteFavorites joins thread_meta/read_state/ai_summary, degrades uncached meta honestly, and supports optimistic add/remove + rollback + logout clear',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 8, 12, 0);
      final adapter = _StubFavoriteAdapter(
        pages: <int, FavoriteThreadsPage>{
          1: FavoriteThreadsPage(
            page: 1,
            totalPages: 2,
            nextPagePath: 'my.php?item=favorites&type=thread&page=2',
            items: <FavoriteThreadEntry>[
              FavoriteThreadEntry(
                threadId: '100',
                favId: '100',
                title: '[出] ThinkPad X1 Carbon ¥3500 包邮',
                boardId: '6',
                boardName: 'Buy & Sell',
                replyCount: 15,
                lastPostAt: now,
                lastPoster: 'bob',
              ),
            ],
          ),
          2: FavoriteThreadsPage(
            page: 2,
            totalPages: 2,
            items: <FavoriteThreadEntry>[
              const FavoriteThreadEntry(
                threadId: '200',
                favId: '200',
                title: '远端历史老收藏',
                boardId: '2',
                boardName: 'Discovery',
                replyCount: 80,
                lastPostAt: null,
                lastPoster: null,
              ),
            ],
          ),
        },
      );
      final catalog = siteBoardCatalog('4d4y');
      final store = CollectionsStore(
        db: db,
        adapter: adapter,
        catalog: catalog,
        clock: () => now,
      );

      // Seed local metadata, read_state, and ai_summary only for thread 100.
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: '100',
              boardId: '6',
              title: '[出] ThinkPad X1 Carbon ¥3500 包邮',
              authorName: 'alice',
              authorId: '42',
              createdDateMs: now
                  .subtract(const Duration(days: 2))
                  .millisecondsSinceEpoch,
              lastPostAtMs: now.millisecondsSinceEpoch,
              lastPosterName: 'bob',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.readStateTable)
          .insert(
            ReadStateTableCompanion.insert(
              siteId: '4d4y',
              threadId: '100',
              lastOpenedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.aiSummaryTable)
          .insert(
            AiSummaryTableCompanion.insert(
              siteId: '4d4y',
              threadId: '100',
              coveredUntilSortKey: 10,
              coveredPostCount: 5,
              summaryMd: 'ok',
              postIdsBySequenceJson: '{}',
              model: 'm',
              promptVersion: 1,
              createdAtMs: now.millisecondsSinceEpoch,
            ),
          );

      final memory = DriftLivingArtifactStore(db);
      final ms = now.millisecondsSinceEpoch;
      Future<ReaderMemoryProfile> profile() async => (await memory.load(
        '4d4y',
        ReaderMemoryProfile.artifactId,
      ))!.payload.readerMemory!;
      await Future.wait([
        memory.editMemory(
          '4d4y',
          ms,
          (p) => p.setMuted('100', '已收藏', ms, true),
        ),
        memory.editMemory('4d4y', ms, (p) => p.setMuted('300', '新帖', ms, true)),
        memory.editMemory(
          '4d4y',
          ms,
          (p) => p.setFeedback('100', '相机', '夜拍', true),
        ),
      ]);
      final syncResult = await store.syncRemoteFavorites();
      expect((await profile()).muted('100', ms), isTrue);
      expect((await profile()).feedback('100'), isTrue);
      expect((await profile()).recentFavoriteAtMs, isEmpty);
      expect(syncResult.totalSynced, 2);
      expect(syncResult.pagesFetched, 2);
      expect(syncResult.addedCount, 2);
      expect(await store.loadLastFavoritesSyncedAt(), now);

      final list = await store.watchFavoriteThreads().first;
      expect(list, hasLength(2));

      final enriched = list.firstWhere((e) => e.threadId == '100');
      expect(enriched.hasLocalMeta, isTrue);
      expect(enriched.authorName, 'alice');
      expect(enriched.hasAiSummary, isTrue);
      expect(enriched.tradeSignal?.priceText, '¥3500');
      expect(enriched.tradeSignal?.isFreeShipping, isTrue);

      final legacy = list.firstWhere((e) => e.threadId == '200');
      expect(legacy.hasLocalMeta, isFalse);
      expect(legacy.authorName, isNull);
      expect(legacy.lastPostAt, isNull);
      expect(legacy.isUnread, isTrue);

      // Optimistic add + rollback on failure
      adapter.failAdd = true;
      await expectLater(
        store.addFavoriteThread(threadId: '300', title: '新帖', boardId: '2'),
        throwsA(isA<NetworkException>()),
      );
      expect(
        await store.watchFavoriteThreadIds().first,
        isNot(contains('300')),
      );

      // Offline guard blocks remote mutations
      await expectLater(
        store.addFavoriteThread(
          threadId: '300',
          title: '新帖',
          boardId: '2',
          isOffline: true,
        ),
        throwsA(isA<NetworkException>()),
      );

      expect((await profile()).muted('300', ms), isTrue);
      expect((await profile()).recentFavoriteAtMs, isEmpty);
      // Optimistic add succeeds
      adapter.failAdd = false;
      await store.addFavoriteThread(threadId: '300', title: '新帖', boardId: '2');
      expect((await profile()).recentFavoriteAtMs, {'300': ms});
      expect(await store.watchFavoriteThreadIds().first, contains('300'));
      expect((await profile()).muted('300', ms), isFalse);
      expect((await profile()).muted('100', ms), isTrue);

      // Optimistic remove rollback on failure
      adapter.failRemove = true;
      await expectLater(
        store.removeFavoriteThread('300'),
        throwsA(isA<NetworkException>()),
      );
      expect(await store.watchFavoriteThreadIds().first, contains('300'));

      expect((await profile()).recentFavoriteAtMs, {'300': ms});
      adapter.failRemove = false;
      await store.removeFavoriteThread('300');
      expect((await profile()).recentFavoriteAtMs, isEmpty);
      await memory.editMemory('4d4y', ms, (p) => p.recordFavorite('100', ms));
      // Logout clears remote favorites mirror
      await store.clearRemoteFavoritesMirror();
      expect((await profile()).recentFavoriteAtMs, isEmpty);
      expect(await store.watchFavoriteThreadIds().first, isEmpty);
    },
  );

  test(
    'local_post_note survives CacheEvictor & HistoryPruner, stays immutable when live post is edited or deleted, reparses old parserVersion, and powers 0ms cross-tab search',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 8, 12, 0);

      final p1 = Post(
        id: 'p1',
        sortKey: 1,
        floor: 1,
        authorName: 'op_user',
        authorId: '10',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('原始首楼正文 胶片相机评测')]),
          const ImageBlock(url: 'https://img.example/a.jpg'),
        ]),
        rawHtml: '<p>原始首楼正文 胶片相机评测</p>',
        contentHash: 'hash_v1',
      );
      final p2 = Post(
        id: 'p2',
        sortKey: 2,
        floor: 2,
        authorName: 'reply_user',
        authorId: '20',
        postedAt: now.add(const Duration(minutes: 5)),
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('将被删除的二楼干货')]),
        ]),
        rawHtml: '<p>将被删除的二楼干货</p>',
        contentHash: 'hash_p2',
      );
      final p3 = Post(
        id: 'p3',
        sortKey: 3,
        floor: 3,
        authorName: 'third_user',
        authorId: '30',
        postedAt: now.add(const Duration(minutes: 10)),
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('三楼')]),
        ]),
        rawHtml: '<p>三楼</p>',
        contentHash: 'hash_p3',
      );

      final adapter = _StubFavoriteAdapter(
        threadPages: <int, ThreadPage>{
          1: ThreadPage(
            threadId: 't1',
            title: '胶片相机长期体验',
            boardId: '2',
            page: 1,
            totalPages: 1,
            posts: <Post>[p1, p2, p3],
          ),
        },
      );
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        clock: () => now,
      );
      final store = CollectionsStore(
        db: db,
        adapter: adapter,
        catalog: siteBoardCatalog('4d4y'),
        clock: () => now,
      );

      // Load initial page into post_cache
      await repo.refreshThreadPage('t1', const PageNumber(1));

      // Save p1 & p2 as permanent local snapshots
      final saved1 = await store.savePostNote(
        threadId: 't1',
        threadTitle: '胶片相机长期体验',
        boardId: '2',
        post: p1,
        page: 1,
        isOp: true,
        noteText: '镜头素质极佳',
      );
      await store.savePostNote(
        threadId: 't1',
        threadTitle: '胶片相机长期体验',
        boardId: '2',
        post: p2,
        page: 1,
      );
      expect(saved1.imageCount, 1);
      expect(saved1.coverImageUrl, 'https://img.example/a.jpg');
      expect(saved1.hasNote, isTrue);

      // Evict & prune caches aggressively: local_post_note MUST survive untouched.
      final evictor = CacheEvictor(db, maxBytes: 1);
      await evictor.evictIfNeeded();
      await evictor.clearPostCache();
      await HistoryPruner(db).prune(now.add(const Duration(days: 400)));

      final survived = await store.watchThreadPostNotes('t1').first;
      expect(survived, hasLength(2));

      // Re-seed p1/p2/p3 then simulate server edit on p1 and deletion of p2.
      await repo.refreshThreadPage('t1', const PageNumber(1));
      adapter.threadPages = <int, ThreadPage>{
        1: ThreadPage(
          threadId: 't1',
          title: '胶片相机长期体验',
          boardId: '2',
          page: 1,
          totalPages: 1,
          posts: <Post>[
            p1.copyWith(
              content: Content(<Block>[
                TextBlock(<Inline>[const TextRun('楼主编辑后的新正文')]),
              ]),
              contentHash: 'hash_v2_edited',
            ),
            // p2 is strictly inside (sortKey 1, sortKey 3) and missing -> deleted!
            p3,
          ],
        ),
      };
      await repo.refreshThreadPage('t1', const PageNumber(1));

      final afterReconcile = await store.watchThreadPostNotes('t1').first;
      final note1 = afterReconcile.firstWhere((n) => n.postId == 'p1');
      final note2 = afterReconcile.firstWhere((n) => n.postId == 'p2');
      // Anti-rot contract: saved plainText & noteText MUST remain original!
      expect(note1.plainText, contains('原始首楼正文'));
      expect(note1.noteText, '镜头素质极佳');
      expect(note1.liveStatus, LocalPostNoteLiveStatus.edited);
      expect(await store.loadLiveCachedPlainText('p1'), contains('楼主编辑后的新正文'));

      expect(note2.plainText, contains('将被删除的二楼干货'));
      expect(note2.liveStatus, LocalPostNoteLiveStatus.deleted);

      // 0ms cross-tab instant search (by annotation, floor #1, and body text)
      await store.addFavoriteThread(
        threadId: 't1',
        title: '胶片相机长期体验',
        boardId: '2',
      );
      final searchByNote = await store.searchLocal(query: '镜头素质');
      expect(searchByNote.favoriteMatchCount, 0);
      expect(searchByNote.noteMatchCount, 1);

      final searchByFloor = await store.searchLocal(query: '#2');
      expect(searchByFloor.noteMatchCount, 1);
      expect(searchByFloor.notes.single.postId, 'p2');

      final counts = await store.watchCollectionCounts().first;
      expect(counts.favoriteCount, 1);
      expect(counts.noteCount, 2);
      expect(counts.annotatedNoteCount, 1);

      // Reparse upgrade on read when parserVersion < currentParserVersion
      final upgradingStore = CollectionsStore(
        db: db,
        adapter: adapter,
        catalog: siteBoardCatalog('4d4y'),
        reparser: _UpgradingReparser(),
        clock: () => now,
      );
      final reparsed = await upgradingStore.loadPostNote('p1');
      expect(reparsed!.plainText, startsWith('reparsed:'));
      expect(reparsed.parserVersion, 3);
      expect(reparsed.noteText, '镜头素质极佳');

      // Delete + restore undo roundtrip
      final deleted = await store.deletePostNote('p2');
      expect(deleted, isNotNull);
      expect(await store.loadPostNote('p2'), isNull);
      await store.restorePostNote(deleted!);
      expect(await store.loadPostNote('p2'), isNotNull);
    },
  );

  test(
    'watchNoteCountsByThread, board-filtered watchPostNotes, FavoriteThreadSort, and board counts return accurate unfiltered summaries',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 8, 15, 0);
      final adapter = _StubFavoriteAdapter(
        pages: <int, FavoriteThreadsPage>{
          1: FavoriteThreadsPage(
            page: 1,
            totalPages: 1,
            items: <FavoriteThreadEntry>[
              FavoriteThreadEntry(
                threadId: 'fav_a',
                favId: 'fav_a',
                title: 'Discovery 收藏一（较早回复）',
                boardId: '2',
                boardName: 'Discovery',
                replyCount: 10,
                lastPostAt: now.subtract(const Duration(hours: 3)),
                lastPoster: 'user_a',
              ),
              FavoriteThreadEntry(
                threadId: 'fav_b',
                favId: 'fav_b',
                title: 'Buy & Sell 收藏二（最新回复）',
                boardId: '6',
                boardName: 'Buy & Sell',
                replyCount: 25,
                lastPostAt: now.subtract(const Duration(minutes: 5)),
                lastPoster: 'user_b',
              ),
              FavoriteThreadEntry(
                threadId: 'fav_c',
                favId: 'fav_c',
                title: 'Discovery 收藏三（居中回复）',
                boardId: '2',
                boardName: 'Discovery',
                replyCount: 4,
                lastPostAt: now.subtract(const Duration(hours: 1)),
                lastPoster: 'user_c',
              ),
            ],
          ),
        },
      );
      final store = CollectionsStore(
        db: db,
        adapter: adapter,
        catalog: siteBoardCatalog('4d4y'),
        clock: () => now,
      );

      await store.syncRemoteFavorites();

      // Saved order follows page_order ASC (fav_a, fav_b, fav_c)
      final bySaved = await store
          .watchFavoriteThreads(sort: FavoriteThreadSort.savedOrder)
          .first;
      expect(bySaved.map((e) => e.threadId).toList(), <String>[
        'fav_a',
        'fav_b',
        'fav_c',
      ]);

      // Last reply order follows COALESCE(f.last_post_at_ms, m.last_post_at_ms, 0) DESC
      final byLastReply = await store
          .watchFavoriteThreads(sort: FavoriteThreadSort.lastReply)
          .first;
      expect(byLastReply.map((e) => e.threadId).toList(), <String>[
        'fav_b',
        'fav_c',
        'fav_a',
      ]);

      // Favorite board counts only list boards with count > 0, sorted by count DESC
      final favBoardCounts = await store.watchFavoriteBoardCounts().first;
      expect(favBoardCounts, hasLength(2));
      expect(favBoardCounts[0].boardId, '2');
      expect(favBoardCounts[0].count, 2);
      expect(favBoardCounts[1].boardId, '6');
      expect(favBoardCounts[1].count, 1);

      // Save notes across two boards and two threads
      Post mkPost(String id, int floor) => Post(
        id: id,
        sortKey: floor,
        floor: floor,
        authorName: 'author_$floor',
        authorId: '$floor',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(<Inline>[TextRun('正文 $id')]),
        ]),
        rawHtml: '<p>正文 $id</p>',
        contentHash: 'h_$id',
      );
      await store.savePostNote(
        threadId: 'fav_a',
        threadTitle: 'Discovery 收藏一',
        boardId: '2',
        boardName: 'Discovery',
        post: mkPost('n1', 1),
        page: 1,
        noteText: '重点批注',
      );
      await store.savePostNote(
        threadId: 'fav_a',
        threadTitle: 'Discovery 收藏一',
        boardId: '2',
        boardName: 'Discovery',
        post: mkPost('n2', 5),
        page: 1,
      );
      await store.savePostNote(
        threadId: 'fav_b',
        threadTitle: 'Buy & Sell 收藏二',
        boardId: '6',
        boardName: 'Buy & Sell',
        post: mkPost('n3', 2),
        page: 1,
      );

      // watchNoteCountsByThread returns exact per-thread counts
      final noteCountsByThread = await store.watchNoteCountsByThread().first;
      expect(noteCountsByThread, <String, int>{'fav_a': 2, 'fav_b': 1});

      // watchPostNotes(boardId:) filters accurately without losing board counts
      final bsNotes = await store.watchPostNotes(boardId: '6').first;
      expect(bsNotes.map((n) => n.postId).toList(), <String>['n3']);
      final annotatedDisc = await store
          .watchPostNotes(boardId: '2', annotatedOnly: true)
          .first;
      expect(annotatedDisc.map((n) => n.postId).toList(), <String>['n1']);

      // watchNoteBoardCounts lists only boards with notes > 0
      final noteBoardCounts = await store.watchNoteBoardCounts().first;
      expect(noteBoardCounts, hasLength(2));
      expect(noteBoardCounts[0].boardId, '2');
      expect(noteBoardCounts[0].count, 2);
      expect(noteBoardCounts[1].boardId, '6');
      expect(noteBoardCounts[1].count, 1);
    },
  );

  test(
    'v13 to v14 migration adds explicit_bookmark (default true for legacy rows) and local_post_highlight table & indices',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_v14_migrate_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v13.sqlite');

      // Seed a legacy v13 database with an existing local_post_note row lacking explicit_bookmark.
      final v13 = DejavuDatabase(NativeDatabase(file));
      await v13.customStatement('DROP TABLE local_post_highlight');
      await v13.customStatement('DROP TABLE local_post_note');
      await v13.customStatement('''
        CREATE TABLE local_post_note (
          site_id TEXT NOT NULL,
          thread_id TEXT NOT NULL,
          post_id TEXT NOT NULL,
          floor INTEGER NULL,
          page INTEGER NULL,
          board_id TEXT NOT NULL,
          board_name TEXT NOT NULL,
          thread_title TEXT NOT NULL,
          author_id TEXT NOT NULL,
          author_name TEXT NOT NULL,
          is_op INTEGER NOT NULL DEFAULT 0,
          posted_at_ms INTEGER NOT NULL,
          saved_at_ms INTEGER NOT NULL,
          updated_at_ms INTEGER NOT NULL,
          content_json TEXT NOT NULL,
          raw_html TEXT NOT NULL DEFAULT '',
          parser_version INTEGER NOT NULL DEFAULT 1,
          content_hash TEXT NOT NULL,
          plain_text TEXT NOT NULL,
          note_text TEXT NOT NULL DEFAULT '',
          image_count INTEGER NOT NULL DEFAULT 0,
          cover_image_url TEXT NULL,
          client_tag TEXT NULL,
          live_status TEXT NOT NULL DEFAULT 'ok',
          live_checked_at_ms INTEGER NULL,
          PRIMARY KEY (site_id, post_id)
        )
      ''');
      final contentJson = ContentCodec.encode(
        Content(<Block>[
          TextBlock(<Inline>[const TextRun('老版本收藏正文')]),
        ]),
      );
      await v13.customStatement(
        '''
        INSERT INTO local_post_note (
          site_id, thread_id, post_id, floor, page, board_id, board_name,
          thread_title, author_id, author_name, is_op, posted_at_ms,
          saved_at_ms, updated_at_ms, content_json, content_hash, plain_text
        ) VALUES (
          '4d4y', 't_old', 'p_old', 1, 1, '2', 'Discovery', '旧帖',
          'u1', '老王', 1, 1700000000000, 1700000000000, 1700000000000,
          ?, 'h_old', '老版本收藏正文'
        )
        ''',
        <Object>[contentJson],
      );
      await v13.customStatement('PRAGMA user_version = 13');
      await v13.close();

      final v14 = DejavuDatabase(NativeDatabase(file));
      addTearDown(v14.close);
      expect(v14.schemaVersion, 34);

      final store = CollectionsStore(db: v14, adapter: _StubFavoriteAdapter());
      final legacy = await store.loadPostNote('p_old');
      expect(legacy, isNotNull);
      expect(legacy!.explicitBookmark, isTrue);
      expect(legacy.plainText, '老版本收藏正文');

      final indices = await v14
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' AND name IN ('local_post_highlight_post_idx', 'local_post_highlight_thread_idx')",
          )
          .get();
      expect(indices.map((r) => r.read<String>('name')).toSet(), const {
        'local_post_highlight_post_idx',
        'local_post_highlight_thread_idx',
      });
      expect(kProtectedTables, contains('local_post_highlight'));
    },
  );

  test(
    'local_post_highlight CRUD, implicit/explicit snapshot transaction, 0ms cross-table search, color/explicit filters, and CacheEvictor immunity',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final adapter = _StubFavoriteAdapter();
      final store = CollectionsStore(
        db: db,
        adapter: adapter,
        clock: () => now,
      );

      Post makePost(String id, int floor, String text) => Post(
        id: id,
        sortKey: floor,
        floor: floor,
        authorId: 'u$floor',
        authorName: '作者$floor',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(<Inline>[TextRun(text)]),
        ]),
        rawHtml: '<p>$text</p>',
        contentHash: 'hash-$id',
      );

      // 1. Highlighting an unbookmarked floor creates an implicit snapshot (`explicitBookmark == false`).
      final p1 = makePost('p1', 1, '第一楼正文包含关键参数与实测续航表现。');
      final hl1 = await store.upsertHighlight(
        id: 'hl-1',
        threadId: 't1',
        threadTitle: '相机长测',
        boardId: '2',
        boardName: 'Discovery',
        post: p1,
        color: HighlightColor.c2,
        blockIndex: 0,
        startOffset: 6,
        endOffset: 10,
        exactText: '关键参数',
        prefix: '第一楼正文包含',
        suffix: '与实测续航表现。',
        noteText: '待和上代对比',
        page: 1,
      );
      expect(hl1.color, HighlightColor.c2);
      final implicitNote = await store.loadPostNote('p1');
      expect(implicitNote, isNotNull);
      expect(implicitNote!.explicitBookmark, isFalse);
      expect(implicitNote.noteText, isEmpty);

      // 2. Highlighting an already explicit-bookmarked floor keeps `explicitBookmark == true` and floor `noteText`.
      final p2 = makePost('p2', 2, '第二楼正文给出详细拆解步骤与避坑提示。');
      await store.savePostNote(
        threadId: 't1',
        threadTitle: '相机长测',
        boardId: '2',
        boardName: 'Discovery',
        post: p2,
        noteText: '整楼总评',
        page: 1,
      );
      await store.upsertHighlight(
        id: 'hl-2',
        threadId: 't1',
        threadTitle: '相机长测',
        boardId: '2',
        boardName: 'Discovery',
        post: p2,
        color: HighlightColor.c3,
        blockIndex: 0,
        startOffset: 7,
        endOffset: 13,
        exactText: '详细拆解步骤',
        page: 1,
      );
      final explicitNote = await store.loadPostNote('p2');
      expect(explicitNote!.explicitBookmark, isTrue);
      expect(explicitNote.noteText, '整楼总评');

      // 3. Color update and sentence note update work atomically.
      await store.updateHighlightColor('hl-2', HighlightColor.c4);
      await store.updateHighlightNote('hl-2', '拆解图很清晰');
      final threadHighlights = await store.watchHighlightsForThread('t1').first;
      expect(threadHighlights, hasLength(2));
      expect(
        threadHighlights.firstWhere((h) => h.id == 'hl-2').color,
        HighlightColor.c4,
      );
      expect(
        threadHighlights.firstWhere((h) => h.id == 'hl-2').noteText,
        '拆解图很清晰',
      );

      // 4. Rail counts & 0ms cross-table search (matching highlight noteText & exactText).
      final rail = await store.watchNoteHighlightRailCounts().first;
      expect(rail.totalFloors, 2);
      expect(rail.explicitBookmarkFloors, 1);
      expect(rail.totalHighlights, 2);
      expect(rail.countForColor(HighlightColor.c2), 1);
      expect(rail.countForColor(HighlightColor.c4), 1);
      expect(rail.countForColor(HighlightColor.c1), 0);

      final bySentenceNote = await store
          .watchNotesWithHighlights(search: '和上代对比')
          .first;
      expect(bySentenceNote.map((e) => e.note.postId), <String>['p1']);

      final byExplicitOnly = await store
          .watchNotesWithHighlights(explicitBookmarkOnly: true)
          .first;
      expect(byExplicitOnly.map((e) => e.note.postId), <String>['p2']);

      final byColor = await store
          .watchNotesWithHighlights(highlightColor: HighlightColor.c4)
          .first;
      expect(byColor.map((e) => e.note.postId), <String>['p2']);

      // 5. CacheEvictor & HistoryPruner MUST never touch local_post_highlight.
      await CacheEvictor(db, maxBytes: 0).clearPostCache();
      await HistoryPruner(db).prune(now.add(const Duration(days: 400)));
      expect(await store.watchHighlightsForPost('p1').first, hasLength(1));
      expect(await store.watchHighlightsForPost('p2').first, hasLength(1));

      // 6. Deleting the last highlight on an implicit snapshot flags `implicitSnapshotBecameEmpty`.
      final del = await store.deleteHighlight(
        'hl-1',
        cleanupEmptyImplicitSnapshot: true,
      );
      expect(del, isNotNull);
      expect(del!.implicitSnapshotBecameEmpty, isTrue);
      expect(await store.loadPostNote('p1'), isNull);

      // Undo restores both snapshot and highlight.
      await store.restoreHighlight(del.highlight, fallbackNote: implicitNote);
      expect(await store.loadPostNote('p1'), isNotNull);
      expect(await store.watchHighlightsForPost('p1').first, hasLength(1));

      // Explicit bookmark can be toggled off without dropping highlights.
      await store.setExplicitBookmark('p2', false);
      expect((await store.loadPostNote('p2'))!.explicitBookmark, isFalse);
      expect(await store.watchHighlightsForPost('p2').first, hasLength(1));
    },
  );
}
