import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

ThreadSummary _thread({
  required String id,
  String boardId = '2',
  String title = '测试讨论',
  required DateTime createdDate,
  required DateTime lastPostAt,
  int replyCount = 10,
  bool isSticky = false,
}) => ThreadSummary(
  id: id,
  boardId: boardId,
  title: title,
  authorName: 'alice',
  authorId: 'u1',
  createdDate: createdDate,
  replyCount: replyCount,
  viewCount: 100,
  lastPostAt: lastPostAt,
  lastPosterName: 'bob',
  isSticky: isSticky,
);

Post _post({
  required String id,
  required int floor,
  required DateTime postedAt,
  String authorId = 'u2',
  String text = '正文内容',
  List<Block>? blocks,
  String contentHash = 'h1',
  bool isDeleted = false,
}) => Post(
  id: id,
  sortKey: floor,
  floor: floor,
  authorName: 'user_$authorId',
  authorId: authorId,
  postedAt: postedAt,
  content: Content(
    blocks ??
        <Block>[
          TextBlock(<Inline>[TextRun(text)]),
        ],
  ),
  rawHtml: text,
  contentHash: contentHash,
  isDeleted: isDeleted,
);

void main() {
  test(
    'BA-3 metadata and fresh summaries round trip without changing old editions',
    () {
      const item = BriefFreshThreadItem(
        ref: 'T1',
        threadId: '101',
        boardId: '2',
        title: '新帖',
        tag: '分享',
        gist: '主楼 [T1#1]',
        jumpPostId: 'p',
        replyCount: 2,
      );
      const ref = BriefThreadRef(
        ref: 'T1',
        threadId: '101',
        boardId: '2',
        title: '新帖',
        isNewInWindow: true,
        totalReplies: 2,
        authorName: '读者',
        createdDateKey: '2026-12-11',
        lastPostAtMs: 75,
      );
      const row = CatchupRestRow(
        threadId: '105',
        boardId: '2',
        title: '未收录',
        isNewInWindow: true,
        totalReplies: 0,
        authorName: '甲',
        createdDateKey: '2026-12-11',
        lastPostAtMs: 95,
      );
      const ed = CatchupEdition(
        id: 'b',
        fromMs: 1,
        toMs: 100,
        createdAtMs: 100,
        kind: 'brief',
        maxObservedTid: 105,
        newThreadCount: 2,
        repliedThreadCount: 1,
        hydratedCount: 1,
        brief: CatchupBriefEdition(
          pulse: '今日',
          freshThreads: [item],
          threadRefs: {'T1': ref},
        ),
        rest: [row],
      );
      final copy = CatchupEdition.fromJson(
        jsonDecode(jsonEncode(ed.copyWith())) as Map<String, dynamic>,
      );
      expect(copy.toJson(), ed.toJson());
      expect(copy.brief!.freshThreads.single.jumpFloor, 1);
      expect(copy.rest.single.copyWith().totalReplies, 0);
      expect(DailyCatchupPayload(editions: [copy]).cardSeenThreadIds, {'101'});
      final legacy = CatchupEdition.fromJson({
        'brief': {
          'threadRefs': {
            'T1': {'threadId': '40'},
          },
        },
        'rest': [
          {'threadId': '50'},
        ],
      });
      expect(legacy.maxObservedTid, isNull);
      expect(legacy.inferredMaxTid, 50);
      expect(legacy.newThreadCount + legacy.repliedThreadCount, 0);
      expect(legacy.brief!.freshThreads, isEmpty);
      expect(legacy.brief!.threadRefs['T1']!.isNewInWindow, isFalse);
      expect(legacy.rest.single.authorName, isNull);
    },
  );

  group('CatchupWindow & activity rules (D6)', () {
    test('defaults windowStart to local midnight when no prior edition', () {
      final now = DateTime(2026, 12, 11, 14, 30);
      final w = computeCatchupWindow(nowLocal: now);
      expect(w.dateKey, '2026-12-11');
      expect(w.fromMs, DateTime(2026, 12, 11).toUtc().millisecondsSinceEpoch);
      expect(w.toMs, now.toUtc().millisecondsSinceEpoch);
      expect(w.startsAtMidnight, isTrue);
    });

    test(
      'clamps windowStart to today 00:00 when last edition was yesterday',
      () {
        final now = DateTime(2026, 12, 11, 9, 15);
        final yesterdayLast = DateTime(
          2026,
          12,
          10,
          22,
          40,
        ).toUtc().millisecondsSinceEpoch;
        final w = computeCatchupWindow(
          nowLocal: now,
          lastEditionToMs: yesterdayLast,
        );
        expect(w.fromMs, DateTime(2026, 12, 11).toUtc().millisecondsSinceEpoch);
        expect(w.startsAtMidnight, isTrue);
      },
    );

    test('starts from lastEditionToMs when last edition was earlier today', () {
      final prev = DateTime(2026, 12, 11, 14, 10);
      final now = DateTime(2026, 12, 11, 20, 15);
      final w = computeCatchupWindow(
        nowLocal: now,
        lastEditionToMs: prev.toUtc().millisecondsSinceEpoch,
      );
      expect(w.fromMs, prev.toUtc().millisecondsSinceEpoch);
      expect(w.toMs, now.toUtc().millisecondsSinceEpoch);
      expect(w.startsAtMidnight, isFalse);
    });

    test(
      'isActiveInWindow excludes sticky, boundary <= fromMs, and includes 0-reply new thread',
      () {
        final from = DateTime(2026, 12, 11, 14, 0);
        final to = DateTime(2026, 12, 11, 20, 0);
        final w = computeCatchupWindow(
          nowLocal: to,
          lastEditionToMs: from.toUtc().millisecondsSinceEpoch,
        );

        final sticky = _thread(
          id: '1',
          createdDate: from,
          lastPostAt: DateTime(2026, 12, 11, 15, 0),
          isSticky: true,
        );
        expect(isActiveInWindow(sticky, w), isFalse);

        final atStart = _thread(id: '2', createdDate: from, lastPostAt: from);
        expect(isActiveInWindow(atStart, w), isFalse);

        final atEnd = _thread(id: '3', createdDate: from, lastPostAt: to);
        expect(isActiveInWindow(atEnd, w), isTrue);

        final zeroReplyNew = _thread(
          id: '4',
          createdDate: DateTime(2026, 12, 11, 18, 0),
          lastPostAt: DateTime(2026, 12, 11, 18, 0),
          replyCount: 0,
        );
        expect(isActiveInWindow(zeroReplyNew, w), isTrue);
      },
    );
  });

  test('daily freshness uses valid prior evidence before comparing IDs', () {
    final from = DateTime(2026, 12, 17, 10);
    final to = DateTime(2026, 12, 17, 11);
    final window = computeCatchupWindow(
      nowLocal: to,
      lastEditionToMs: from.millisecondsSinceEpoch,
    );
    final thread = _thread(
      id: '101',
      createdDate: DateTime.utc(2026, 12, 17),
      lastPostAt: to,
    );
    bool fresh({
      int? op,
      bool covered = false,
      bool snapshot = false,
      bool prior = false,
    }) => isNewCatchupThread(
      thread: thread,
      window: window,
      opMs: op,
      prevMaxTid: 100,
      hasPriorPost: prior,
      previouslyCovered: covered,
      hasPriorSnapshot: snapshot,
    );
    expect(fresh(covered: true), isFalse);
    expect(fresh(snapshot: true), isFalse);
    expect(fresh(prior: true), isFalse);
    expect(fresh(op: window.fromMs), isFalse);
    expect(fresh(op: window.toMs, snapshot: true), isTrue);
    expect(fresh(op: window.toMs + 1), isFalse);
    final posts = [
      _post(
        id: '1',
        floor: 1,
        postedAt: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      _post(id: '2', floor: 2, postedAt: from, isDeleted: true),
      _post(id: '3', floor: 3, postedAt: to),
    ];
    final stats = CatchupCacheStats.fromPosts(posts, window)!;
    expect(stats.opMs, isNull);
    expect(stats.hasPriorPost, isFalse);
    expect(window.hasPriorPost(posts), isFalse);
    expect(stats.windowPostCount, 1);
    expect(fresh(op: stats.opMs, prior: stats.hasPriorPost), isTrue);
  });

  group('estimateWindowReplies priority chain (§3.1)', () {
    final from = DateTime(2026, 12, 11, 14, 0);
    final to = DateTime(2026, 12, 11, 20, 0);
    final w = computeCatchupWindow(
      nowLocal: to,
      lastEditionToMs: from.toUtc().millisecondsSinceEpoch,
    );

    test('1) prefers latest snapshot at or before windowStart', () {
      final t = _thread(
        id: '10',
        createdDate: DateTime(2026, 12, 10),
        lastPostAt: DateTime(2026, 12, 11, 18, 0),
        replyCount: 55,
      );
      final est = estimateWindowReplies(
        thread: t,
        window: w,
        snapshots: <ThreadReplySnapshot>[
          ThreadReplySnapshot(
            tsMs: DateTime(2026, 12, 11, 10, 0).toUtc().millisecondsSinceEpoch,
            replyCount: 20,
          ),
          ThreadReplySnapshot(
            tsMs: DateTime(2026, 12, 11, 14, 0).toUtc().millisecondsSinceEpoch,
            replyCount: 40,
          ),
          ThreadReplySnapshot(
            tsMs: DateTime(2026, 12, 11, 16, 0).toUtc().millisecondsSinceEpoch,
            replyCount: 50,
          ),
        ],
      );
      expect(est, 15);
    });

    test(
      '2) uses replyCount when thread created inside window (no snapshot)',
      () {
        final t = _thread(
          id: '11',
          createdDate: DateTime(2026, 12, 11, 15, 30),
          lastPostAt: DateTime(2026, 12, 11, 19, 0),
          replyCount: 24,
        );
        expect(estimateWindowReplies(thread: t, window: w), 24);
      },
    );

    test(
      '3) falls back to cached posts in window when snapshot missing and old thread',
      () {
        final t = _thread(
          id: '12',
          createdDate: DateTime(2026, 12, 5),
          lastPostAt: DateTime(2026, 12, 11, 19, 0),
          replyCount: 100,
        );
        final posts = <Post>[
          _post(id: 'p1', floor: 97, postedAt: DateTime(2026, 12, 11, 12, 0)),
          _post(id: 'p2', floor: 98, postedAt: DateTime(2026, 12, 11, 15, 0)),
          _post(id: 'p3', floor: 99, postedAt: DateTime(2026, 12, 11, 18, 0)),
        ];
        expect(
          estimateWindowReplies(thread: t, window: w, cachedPosts: posts),
          2,
        );
      },
    );

    test('4) returns null instead of fabricating when no signal exists', () {
      final t = _thread(
        id: '13',
        createdDate: DateTime(2026, 12, 5),
        lastPostAt: DateTime(2026, 12, 11, 19, 0),
        replyCount: 100,
      );
      expect(estimateWindowReplies(thread: t, window: w), isNull);
    });

    test(
      'date-only delta inference requires an unseen thread and explicit opt-in',
      () {
        final today = _thread(
          id: '14',
          createdDate: DateTime.utc(2026, 12, 11),
          lastPostAt: to,
        );
        int? estimate({
          bool enabled = true,
          int? baseline,
          List<Post> posts = const [],
          ThreadSummary? thread,
          DateTime? op,
        }) => estimateWindowReplies(
          thread: thread ?? today,
          window: w,
          assumeNewTodayWhenUnseen: enabled,
          snapshots: [
            if (baseline != null)
              ThreadReplySnapshot(tsMs: w.fromMs, replyCount: baseline),
            ThreadReplySnapshot(tsMs: w.toMs, replyCount: 10),
          ],
          cachedPosts: posts,
          opPostedAt: op,
        );
        expect(estimateWindowReplies(thread: today, window: w), isNull);
        expect(estimate(enabled: false), isNull);
        expect(estimate(), 10);
        expect(estimate(baseline: 8), 2);
        expect(estimate(baseline: 11), isNull);
        expect(estimate(op: from), isNull);
        final prior = _post(id: '1', floor: 1, postedAt: from);
        final tail = _post(id: '11', floor: 11, postedAt: to);
        expect(estimate(posts: [prior]), isNull);
        expect(estimate(posts: [prior, tail]), 1);
        expect(estimate(posts: [tail]), 10);
        expect(
          estimate(
            posts: [_post(id: '1', floor: 1, postedAt: from, isDeleted: true)],
          ),
          10,
        );
        expect(
          estimate(
            thread: _thread(
              id: '15',
              createdDate: DateTime.utc(2026, 12, 10),
              lastPostAt: to,
            ),
          ),
          isNull,
        );
        expect(
          estimateWindowReplies(
            thread: today,
            window: computeCatchupWindow(nowLocal: to),
          ),
          10,
        );
      },
    );
  });

  group('Following & Card floor range (§3.3–3.4)', () {
    test(
      'a sparse tail is unread even if a daily visit cannot trigger FOLLOW',
      () {
        final today = DateTime(2026, 12, 16, 15);
        final at = today.subtract(const Duration(minutes: 2));
        final window = computeCatchupWindow(nowLocal: today);
        final thread = _thread(
          id: '7',
          createdDate: at,
          lastPostAt: at,
          replyCount: 100,
        );
        final posts = [_post(id: '100', floor: 100, postedAt: at)];
        ThreadReadCursor cursor(ReadOrigin o, {bool interacted = false}) =>
            ThreadReadCursor(
              lastOpenedAtMs: at
                  .subtract(const Duration(minutes: 1))
                  .millisecondsSinceEpoch,
              lastReadFloor: 98,
              lastReadReplyCount: 100,
              origin: o,
              interacted: interacted,
              activeSeconds: 38,
            );
        final brief = cursor(ReadOrigin.dailyBrief);
        expect(brief.hasNoUnreadTail(thread, posts), isFalse);
        bool follows(ThreadReadCursor read, {bool muted = false}) =>
            isFollowingCandidate(
              thread: thread,
              window: window,
              readCursor: read,
              cachedPosts: posts,
              muted: muted,
            );
        expect(follows(brief), isFalse);
        expect(follows(cursor(ReadOrigin.dailyCatalog)), isTrue);
        final strong = cursor(ReadOrigin.dailyBrief, interacted: true);
        expect(follows(strong), isTrue);
        expect(follows(strong, muted: true), isFalse);
      },
    );
    test('cache alone proves read-through only with a complete live tail', () {
      final time = DateTime.utc(2026, 12, 11, 12);
      final thread = _thread(
        id: 'tail',
        createdDate: time,
        lastPostAt: time,
        replyCount: 2,
      );
      final posts = [
        for (var i = 1; i <= 3; i++) _post(id: '$i', floor: i, postedAt: time),
      ];
      const done = ThreadReadCursor(lastOpenedAtMs: 1, lastReadSortKey: 3);
      const behind = ThreadReadCursor(lastOpenedAtMs: 1, lastReadFloor: 2);
      expect(done.hasNoUnreadTail(thread, posts), isTrue);
      expect(behind.hasNoUnreadTail(thread, posts), isFalse);
      expect(done.hasNoUnreadTail(thread, posts.sublist(1)), isFalse);
      expect(
        done.hasNoUnreadTail(thread, [
          ...posts.take(2),
          _post(id: '3', floor: 3, postedAt: time, isDeleted: true),
        ]),
        isFalse,
      );

      // Opening after lastPostAt must not override explicit partial cursors.
      final afterLast = time
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      final longThread = _thread(
        id: 'long',
        createdDate: time,
        lastPostAt: time,
        replyCount: 100,
      );
      expect(
        ThreadReadCursor(
          lastOpenedAtMs: afterLast,
          lastReadReplyCount: 19,
        ).hasNoUnreadTail(longThread, const <Post>[]),
        isFalse,
      );
      expect(
        ThreadReadCursor(
          lastOpenedAtMs: afterLast,
          lastReadFloor: 20,
        ).hasNoUnreadTail(longThread, const <Post>[]),
        isFalse,
      );
      expect(
        ThreadReadCursor(
          lastOpenedAtMs: afterLast,
          lastReadSortKey: 20,
        ).hasNoUnreadTail(longThread, const <Post>[]),
        isFalse,
      );
      expect(
        ThreadReadCursor(
          lastOpenedAtMs: afterLast,
          lastReadSortKey: 2,
          lastReadReplyCount: 2,
        ).hasNoUnreadTail(thread, posts),
        isFalse,
      );
      expect(
        ThreadReadCursor(
          lastOpenedAtMs: afterLast,
        ).hasNoUnreadTail(longThread, const <Post>[]),
        isTrue,
      );
    });

    test(
      'isFollowingCandidate checks 7-day lookback, window activity, and new floors after cursor',
      () {
        final now = DateTime(2026, 12, 11, 20, 0);
        final w = computeCatchupWindow(nowLocal: now);
        final active = _thread(
          id: '20',
          createdDate: DateTime(2026, 12, 9),
          lastPostAt: DateTime(2026, 12, 11, 18, 0),
          replyCount: 30,
        );

        // Opened 3 days ago, read up to reply 20 -> following
        expect(
          isFollowingCandidate(
            thread: active,
            window: w,
            readCursor: ThreadReadCursor(
              lastOpenedAtMs: DateTime(
                2026,
                12,
                8,
                21,
                0,
              ).toUtc().millisecondsSinceEpoch,
              lastReadReplyCount: 20,
            ),
          ),
          isTrue,
        );

        // Opened 8 days ago -> outside 7d lookback
        expect(
          isFollowingCandidate(
            thread: active,
            window: w,
            readCursor: ThreadReadCursor(
              lastOpenedAtMs: DateTime(
                2026,
                12,
                3,
                19,
                0,
              ).toUtc().millisecondsSinceEpoch,
              lastReadReplyCount: 20,
            ),
          ),
          isFalse,
        );

        // Already read all 30 replies -> not following
        expect(
          isFollowingCandidate(
            thread: active,
            window: w,
            readCursor: ThreadReadCursor(
              lastOpenedAtMs: DateTime(
                2026,
                12,
                11,
                19,
                0,
              ).toUtc().millisecondsSinceEpoch,
              lastReadReplyCount: 30,
            ),
          ),
          isFalse,
        );
      },
    );

    test(
      'computeCardFloorRange takes max of readCursor+1, prevCard+1, and firstWindowFloor',
      () {
        expect(
          computeCardFloorRange(
            readCursorFloor: 10,
            prevCardToFloor: 25,
            firstWindowFloor: 15,
            highestKnownFloor: 40,
          ),
          const CardFloorRange(fromFloor: 26, toFloor: 40),
        );
        expect(
          computeCardFloorRange(
            readCursorFloor: 40,
            prevCardToFloor: null,
            firstWindowFloor: 10,
            highestKnownFloor: 40,
          ),
          isNull,
        );
      },
    );

    test(
      'selectCardFloors keeps head 8, tail 12, and top 20 middle by quote count then length',
      () {
        final base = DateTime(2026, 12, 11, 15, 0);
        final posts = <({int floor, Post post})>[];
        for (var i = 1; i <= 60; i++) {
          final blocks = <Block>[];
          // Floors 45, 46, 47 all quote floor 20 so floor 20 gets highest quote count.
          if (i == 45 || i == 46 || i == 47) {
            blocks.add(
              QuoteBlock(<Block>[
                TextBlock(<Inline>[const TextRun('quoted')]),
              ], postId: 'p20'),
            );
          }
          final body = i == 25 ? '长文' * 80 : '普通回帖 $i';
          blocks.add(TextBlock(<Inline>[TextRun(body)]));
          posts.add((
            floor: i,
            post: _post(
              id: 'p$i',
              floor: i,
              postedAt: base.add(Duration(minutes: i)),
              blocks: blocks,
            ),
          ));
        }

        final selected = selectCardFloors(posts);
        expect(selected.length, 40);
        final floors = selected.map((e) => e.floor).toList();
        // Sorted ascending
        expect(floors, orderedEquals(List<int>.from(floors)..sort()));
        // Head 1..8 preserved
        for (var f = 1; f <= 8; f++) {
          expect(floors, contains(f));
        }
        // Tail 49..60 preserved
        for (var f = 49; f <= 60; f++) {
          expect(floors, contains(f));
        }
        // Heavily quoted floor 20 and long floor 25 selected in middle
        expect(floors, contains(20));
        expect(floors, contains(25));
      },
    );

    test(
      'formatCatchupFloorLine strips QuoteBlock to 〔引 #n〕, marks 【楼主】, clips 200+80',
      () {
        final longText = '${'甲' * 220}${'乙' * 100}';
        final p = _post(
          id: 'p41',
          floor: 41,
          postedAt: DateTime(2026, 12, 11, 14, 29),
          authorId: 'op1',
          blocks: <Block>[
            QuoteBlock(<Block>[
              TextBlock(<Inline>[const TextRun('被引用他人的话')]),
            ], postId: 'p35'),
            TextBlock(<Inline>[TextRun(longText)]),
          ],
        );

        final line = formatCatchupFloorLine(
          floor: 41,
          post: p,
          opAuthorId: 'op1',
          floorByPostId: const <String, int>{'p35': 35},
        );
        expect(line, startsWith('#41 14:29【楼主】：〔引 #35〕'));
        expect(line, isNot(contains('被引用他人的话')));
        expect(line, contains('…'));
        expect(extractOwnPlainText(p), isNot(contains('被引用他人的话')));
        expect(extractOwnPlainText(p), contains('甲甲甲'));
      },
    );

    test(
      'computeCardCacheKey & isCardInvalidated detect hash changes and deletions',
      () {
        final key1 = computeCardCacheKey(
          siteId: '4d4y',
          threadId: '100',
          fromFloor: 2,
          toFloor: 10,
          floorHashes: const [
            (floor: 2, contentHash: 'a'),
            (floor: 3, contentHash: 'b'),
          ],
          promptHash: 'ph1',
        );
        final key2 = computeCardCacheKey(
          siteId: '4d4y',
          threadId: '100',
          fromFloor: 2,
          toFloor: 10,
          floorHashes: const [
            (floor: 3, contentHash: 'b'),
            (floor: 2, contentHash: 'a'),
          ],
          promptHash: 'ph1',
        );
        expect(key1, key2);

        const card = CatchupCard(
          id: '100:2-10',
          threadId: '100',
          boardId: '2',
          title: 'Test',
          fromFloor: 2,
          toFloor: 10,
          windowReplies: 9,
          points: <CardPoint>[
            CardPoint(text: '要点', floors: <int>[3]),
          ],
          floorContentHashes: <int, String>{2: 'a', 3: 'b'},
        );
        expect(
          isCardInvalidated(card, const {
            2: (contentHash: 'a', isDeleted: false),
            3: (contentHash: 'b', isDeleted: false),
          }),
          isFalse,
        );
        // Edited referenced floor 3 -> invalidated
        expect(
          isCardInvalidated(card, const {
            2: (contentHash: 'a', isDeleted: false),
            3: (contentHash: 'b_edited', isDeleted: false),
          }),
          isTrue,
        );
        // Deleted referenced floor 3 -> invalidated
        expect(
          isCardInvalidated(card, const {
            2: (contentHash: 'a', isDeleted: false),
            3: (contentHash: 'b', isDeleted: true),
          }),
          isTrue,
        );
        // Edited unreferenced floor 2 -> still valid
        expect(
          isCardInvalidated(card, const {
            2: (contentHash: 'a_edited', isDeleted: false),
            3: (contentHash: 'b', isDeleted: false),
          }),
          isFalse,
        );
      },
    );
  });

  group('Payload JSON round-trip & legacy compatibility (§5)', () {
    test('round-trips DailyCatchupPayload inside LivingArtifactPayload', () {
      const payload = LivingArtifactPayload(
        catchup: DailyCatchupPayload(
          seenUpToMs: 1700000000000,
          dismissedCardIds: <String>{'t1:2-10'},
          editions: <CatchupEdition>[
            CatchupEdition(
              id: 'ed1',
              fromMs: 1700000000000,
              toMs: 1700003600000,
              createdAtMs: 1700003600000,
              kind: 'cards',
              topics: <CatchupTopic>[
                CatchupTopic(
                  id: 'tp1',
                  headline: '新能源销量讨论',
                  reason: '均围绕本月销量数据',
                  threadIds: <String>['t1', 't2'],
                ),
              ],
              cards: <CatchupCard>[
                CatchupCard(
                  id: 't1:2-10',
                  threadId: 't1',
                  boardId: '2',
                  title: '销量帖',
                  fromFloor: 2,
                  toFloor: 10,
                  windowReplies: 9,
                  following: true,
                  readCursorFloor: 1,
                  cacheKey: 'ck1',
                  verdict: 'substantive',
                  gist: '有楼补充了均价对比',
                  turn: '楼主补充了来源链接',
                  points: <CardPoint>[
                    CardPoint(text: '对比了毛利率', floors: <int>[4, 6]),
                  ],
                  positions: <CardPosition>[
                    CardPosition(
                      stance: '看重销量',
                      floors: <int>[4, 5],
                      quote: '销量一直在稳步提升',
                      minority: false,
                    ),
                  ],
                  jumpToFloor: 4,
                  postIdByFloor: <int, String>{4: 'pid4', 6: 'pid6'},
                  droppedClaims: 1,
                  floorContentHashes: <int, String>{4: 'h4'},
                ),
              ],
              rest: <CatchupRestRow>[
                CatchupRestRow(
                  threadId: 't3',
                  title: '其余讨论',
                  boardId: '2',
                  windowReplies: null,
                  lastPostAtMs: 1700003500000,
                ),
              ],
              syncedBoardIds: <String>['2'],
              candidateCount: 15,
              cacheHits: 1,
              model: 'gpt-test',
            ),
          ],
          recap: DayRecap(
            dayLine: '上午看数码，下午看汽车',
            readUpdates: <RecapReadUpdate>[
              RecapReadUpdate(
                ref: 'R1',
                threadId: 't1',
                boardId: '2',
                title: '销量帖',
                verdict: 'substantive',
                after: '后来补充了来源 [R1#9]',
                jumpToFloor: 9,
                afterReplies: 8,
              ),
            ],
            quietReads: <RecapQuietRead>[
              RecapQuietRead(
                threadId: 't9',
                boardId: '2',
                title: '安静帖',
                afterReplies: 1,
              ),
            ],
            missed: <RecapMissedItem>[
              RecapMissedItem(
                ref: 'M1',
                threadId: 't5',
                boardId: '2',
                title: '错过帖',
                replyCount: 50,
                dayReplies: 50,
                evidence: 'title_only',
                why: '与 [R1] 相关',
                angle: '据标题讨论电池成本',
                cardSeen: true,
              ),
            ],
            tomorrow: <RecapTomorrowItem>[
              RecapTomorrowItem(
                ref: 'R1',
                threadId: 't1',
                title: '销量帖',
                text: '楼主称明天发实测 [R1#10]',
                jumpToFloor: 10,
              ),
            ],
            generatedAtMs: 1700010000000,
            model: 'gpt-test',
            totalReadCount: 2,
            activeSeconds: 600,
            hourlyReadCounts: <int>[0, 1, 1],
          ),
        ),
      );

      final encoded = jsonEncode(payload.toJson());
      final decoded = LivingArtifactPayload.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );

      expect(decoded.catchup, isNotNull);
      final c = decoded.catchup!;
      expect(c.schema, 1);
      expect(c.seenUpToMs, 1700000000000);
      expect(c.dismissedCardIds, contains('t1:2-10'));
      expect(c.editions.length, 1);
      expect(c.editions.first.cards.first.positions.first.quote, '销量一直在稳步提升');
      expect(c.editions.first.cards.first.postIdByFloor[4], 'pid4');
      expect(c.editions.first.rest.first.windowReplies, isNull);
      expect(c.recap?.missed.first.cardSeen, isTrue);
      expect(c.recap?.quietReads.first.threadId, 't9');
    });

    test(
      'tolerates legacy payload without catchup field and unknown extra keys',
      () {
        final legacy = <String, dynamic>{
          'timelineEntries': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'legacy-1',
              'windowLabel': '10:00 → 14:00',
              'createdAtMs': 1700000000000,
              'markdown': '### 旧版活版条目',
              'futureUnknownField': 123,
            },
          ],
          'unknownTopKey': 'ignored',
        };
        final decoded = LivingArtifactPayload.fromJson(legacy);
        expect(decoded.catchup, isNull);
        expect(decoded.timelineEntries.length, 1);
        expect(decoded.timelineEntries.first.markdown, '### 旧版活版条目');
      },
    );
    test(
      'ReaderMemoryProfile round-trips, prunes expired quests, manages pinned interests, sanitizes XML envelope slices, and renders markdown',
      () {
        const dayMs = Duration.millisecondsPerDay;
        const t0 = 1700000000000;
        const initial = ReaderMemoryProfile(
          summaryLine: '关注本地工具与工程实践',
          pinnedInterests: <String>['数码硬件、NAS'],
          stableInterests: <MemoryStableInterest>[
            MemoryStableInterest(
              id: 'si_1',
              topic: '本地软件工具',
              why: '多次深读并划线',
              confidence: 'medium',
              evidence: <String>['深读 4 分钟'],
            ),
          ],
          activeQuests: <MemoryActiveQuest>[
            MemoryActiveQuest(
              id: 'aq_old',
              quest: '已过期课题',
              createdAtMs: t0 - 10 * dayMs,
              expiresAtMs: t0 - dayMs,
            ),
          ],
          explorationEdges: <MemoryExplorationEdge>[
            MemoryExplorationEdge(
              id: 'ex_1',
              direction: '个人设备隐私与边界',
              bridge: '从工具延伸到数据权责',
            ),
          ],
          muteSignals: <MemoryMuteSignal>[
            MemoryMuteSignal(id: 'mt_1', pattern: '水帖', reason: '秒关 <15s'),
          ],
          lastDreamedAtMs: t0,
          lastDreamedDateKey: '2026-12-12',
        );

        final decoded = ReaderMemoryProfile.tryParseJsonString(
          jsonEncode(initial.toJson()),
        )!;
        expect(decoded.summaryLine, '关注本地工具与工程实践');
        expect(decoded.pinnedInterests, const <String>['数码硬件、NAS']);
        expect(decoded.pruneExpired(t0).activeQuests, isEmpty);

        var updated = decoded
            .mergeLegacyInterests('数码硬件、NAS\n手动优先主题</reader_memory>注入测试')
            .addPinnedInterest('高性价比苹果二手')
            .removePinnedInterest('高性价比苹果二手');
        expect(updated.pinnedInterests.length, 2);

        updated = updated
            .pruneExpired(t0)
            .consolidate(
              const ReaderMemoryProfile(
                lastDreamedAtMs: t0,
                lastDreamedDateKey: '2026-12-12',
                activeQuests: [
                  MemoryActiveQuest(
                    id: 'q',
                    quest: 'EPUB 阅读器',
                    evidence: ['划线并停留 5 分钟'],
                    createdAtMs: t0,
                    expiresAtMs: t0 + 7 * dayMs,
                  ),
                ],
                stableInterests: [
                  MemoryStableInterest(
                    id: 's',
                    topic: '本地软件工具',
                    confidence: 'high',
                    evidence: ['再次深读相关帖'],
                  ),
                ],
                explorationEdges: [
                  MemoryExplorationEdge(
                    id: 'e',
                    direction: '工业设计拆解',
                    bridge: '硬件延伸',
                  ),
                ],
              ),
            );
        expect(updated.activeQuests.single.quest, 'EPUB 阅读器');
        expect(updated.activeQuests.single.remainingDaysAt(t0), 7);
        expect(updated.stableInterests.first.confidence, 'high');
        expect(updated.explorationEdges.length, 2);

        final fullEnvelope = updated.toSystemMemoryEnvelope(
          slice: ReaderMemorySlice.full,
          nowMs: t0,
        );
        expect(fullEnvelope, startsWith('<reader_memory>\n'));
        expect(fullEnvelope, endsWith('\n</reader_memory>'));
        expect(fullEnvelope, contains('置顶偏好（最高优先级）：数码硬件、NAS；手动优先主题注入测试'));
        expect(RegExp(r'</reader_memory>').allMatches(fullEnvelope).length, 1);
        expect(fullEnvelope, contains('本地软件工具'));
        expect(fullEnvelope, contains('EPUB 阅读器[余7天]'));
        expect(fullEnvelope, contains('破茧方向'));
        expect(fullEnvelope, contains('秒关降权'));

        final coreEnvelope = updated.toSystemMemoryEnvelope(
          slice: ReaderMemorySlice.core,
          nowMs: t0,
        );
        expect(coreEnvelope, contains('置顶偏好'));
        expect(coreEnvelope, contains('本地软件工具'));
        expect(coreEnvelope, contains('EPUB 阅读器'));
        expect(coreEnvelope, isNot(contains('破茧方向')));
        expect(coreEnvelope, isNot(contains('秒关降权')));

        expect(
          updated.toSystemMemoryEnvelope(
            slice: ReaderMemorySlice.none,
            nowMs: t0,
          ),
          isEmpty,
        );
        expect(
          const ReaderMemoryProfile().toSystemMemoryEnvelope(
            slice: ReaderMemorySlice.full,
            nowMs: t0,
          ),
          isEmpty,
        );

        final md = updated.toMarkdownDocument(nowMs: t0);
        expect(md, contains('## 置顶偏好'));
        expect(md, contains('## 长期稳定关注'));
        expect(md, contains('## 近期课题'));
      },
    );

    test(
      'CatchupBriefEdition round-trips inside CatchupEdition & DayRecap v6 fields round-trip',
      () {
        const ed = CatchupEdition(
          id: 'ed_brief',
          fromMs: 1000,
          toMs: 2000,
          createdAtMs: 2000,
          kind: 'brief',
          brief: CatchupBriefEdition(
            pulse: '社区聚焦工具实测与数据边界',
            isDelta: true,
            followUpdates: <BriefFollowUpdate>[
              BriefFollowUpdate(
                ref: 'T1',
                threadId: 't1',
                boardId: '2',
                title: '追更帖',
                update: '楼主更新了版本 [T1#5]',
                jumpFloor: 5,
                jumpPostId: 'pid5',
                windowReplies: 4,
              ),
            ],
            quietFollowRefs: <BriefThreadRef>[
              BriefThreadRef(
                ref: 'T2',
                threadId: 't2',
                boardId: '2',
                title: '静默追更帖',
                coveredMaxFloor: 14,
              ),
            ],
            leadStories: <BriefLeadStory>[
              BriefLeadStory(
                headline: '跨帖聚合头条',
                kicker: 'AI与工具',
                tag: '议题聚合',
                isUpdate: true,
                threadRefs: <String>['T3'],
                threadIds: <String>['t3'],
                prose: '两帖对比了工作流 [T3#2]。',
                takeaway: '先验边界再上线',
                sides: <BriefLeadSide>[
                  BriefLeadSide(label: '支持', view: '效率高 [T3#2]'),
                ],
                picks: <BriefLeadPick>[
                  BriefLeadPick(
                    ref: 'T3',
                    threadId: 't3',
                    boardId: '2',
                    title: '原帖三',
                    label: '看工作流',
                    jumpFloor: 2,
                  ),
                ],
              ),
            ],
            quickScan: <BriefQuickScanItem>[
              BriefQuickScanItem(
                ref: 'T4',
                threadId: 't4',
                boardId: '2',
                title: '速览帖',
                tag: '干货',
                oneLiner: '一句话干货 [T4#1]',
                jumpFloor: 1,
              ),
            ],
            serendipity: <BriefSerendipityItem>[
              BriefSerendipityItem(
                ref: 'T5',
                threadId: 't5',
                boardId: '2',
                title: '破茧帖',
                angle: '手机被远程清除案例 [T5#1]',
                whyOutside: '跳出工具赛道看法律边界',
                jumpFloor: 1,
              ),
            ],
          ),
        );
        final decoded = CatchupEdition.fromJson(
          jsonDecode(jsonEncode(ed.toJson())) as Map<String, dynamic>,
        );
        expect(decoded.isBrief, isTrue);
        expect(decoded.brief!.isDelta, isTrue);
        expect(decoded.brief!.pulse, '社区聚焦工具实测与数据边界');
        expect(decoded.brief!.followUpdates.single.jumpPostId, 'pid5');
        expect(decoded.brief!.quietFollowRefs.single.threadId, 't2');
        expect(decoded.brief!.quietFollowRefs.single.coveredMaxFloor, 14);
        expect(decoded.brief!.leadStories.single.isUpdate, isTrue);
        expect(decoded.brief!.leadStories.single.sides.single.label, '支持');
        expect(decoded.brief!.serendipity.single.whyOutside, contains('法律边界'));
      },
    );

    test(
      'CatchupEdition and DayRecap round-trip persisted execution trajectory steps/elapsedMs/auditSummary',
      () {
        const steps = <AiStepEntry>[
          AiStepEntry(
            id: 'step_1',
            phase: AiRunPhase.tooling,
            title: '同步版块最新帖子',
            status: AiStepStatus.done,
            toolName: 'forum_sync',
            detail: '候选 12 帖',
            durationMs: 650,
            artifacts: <String>['12帖活跃'],
          ),
          AiStepEntry(
            id: 'step_2',
            phase: AiRunPhase.streaming,
            title: '总编通览编排简报',
            status: AiStepStatus.done,
            durationMs: 2400,
          ),
        ];
        const ed = CatchupEdition(
          id: 'ed_traj_1',
          fromMs: 1000,
          toMs: 2000,
          createdAtMs: 2000,
          kind: 'brief',
          steps: steps,
          elapsedMs: 3050,
          auditSummary: '2 条头条 · 3 条速览',
        );
        final edDecoded = CatchupEdition.fromJson(
          jsonDecode(jsonEncode(ed.toJson())) as Map<String, dynamic>,
        );
        expect(edDecoded.steps, hasLength(2));
        expect(edDecoded.steps.first.toolName, 'forum_sync');
        expect(edDecoded.steps.first.artifacts, <String>['12帖活跃']);
        expect(edDecoded.elapsedMs, 3050);
        expect(edDecoded.auditSummary, '2 条头条 · 3 条速览');

        const recap = DayRecap(
          dayLine: '昨日回顾',
          generatedAtMs: 5000,
          steps: steps,
          elapsedMs: 4100,
          auditSummary: '真结局 1 · 补看 2',
        );
        final recapDecoded = DayRecap.fromJson(
          jsonDecode(jsonEncode(recap.toJson())) as Map<String, dynamic>,
        );
        expect(recapDecoded.steps, hasLength(2));
        expect(recapDecoded.steps.last.title, '总编通览编排简报');
        expect(recapDecoded.elapsedMs, 4100);
        expect(recapDecoded.auditSummary, '真结局 1 · 补看 2');
      },
    );
  });
}
