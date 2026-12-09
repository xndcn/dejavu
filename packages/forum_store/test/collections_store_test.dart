import 'dart:io';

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
      expect(v12.schemaVersion, 13);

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

      final syncResult = await store.syncRemoteFavorites();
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

      // Optimistic add succeeds
      adapter.failAdd = false;
      await store.addFavoriteThread(threadId: '300', title: '新帖', boardId: '2');
      expect(await store.watchFavoriteThreadIds().first, contains('300'));

      // Optimistic remove rollback on failure
      adapter.failRemove = true;
      await expectLater(
        store.removeFavoriteThread('300'),
        throwsA(isA<NetworkException>()),
      );
      expect(await store.watchFavoriteThreadIds().first, contains('300'));

      // Logout clears remote favorites mirror
      await store.clearRemoteFavoritesMirror();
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
}
