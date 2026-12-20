import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/features/reader/thread_peek_sheet.dart';
import 'package:dejavu/features/ai_studio/daily_window_catalog.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu/features/ai_studio/daily_reading.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/daily_brief_view.dart';
import 'package:dejavu/features/ai_studio/daily_recap_view.dart';
import 'package:dejavu/features/ai_studio/daily_today_view.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingAdapter implements ForumAdapter, ForumLinkResolver {
  int networkCalls = 0;
  final Map<String, ThreadPage> threadPages = <String, ThreadPage>{};
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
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
  }) async {
    networkCalls++;
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: const <ThreadSummary>[],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    networkCalls++;
    final stub = threadPages[threadId];
    if (stub != null) return stub;
    return ThreadPage(
      threadId: threadId,
      title: 'T',
      boardId: '2',
      page: 1,
      totalPages: 1,
      posts: const <Post>[],
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  ForumLinkTarget? resolveForumLink(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.host.contains('4d4y.com')) return null;
    final tid = uri.queryParameters['tid'];
    if (tid == null || tid.isEmpty) return null;
    return ThreadLinkTarget(
      threadId: tid,
      canonicalUri: uri,
      postId: uri.queryParameters['pid'],
    );
  }

  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _CountingLlmProvider implements LlmProvider {
  int calls = 0;

  @override
  String get id => 'counting';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    calls++;
    return const LlmResponse(
      text: '{}',
      usage: LlmUsage(promptTokens: 30, completionTokens: 20),
      finishReason: 'stop',
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    final res = await chat(messages, opts: opts, cancelToken: cancelToken);
    yield LlmChunk(
      text: res.text,
      usage: res.usage,
      finishReason: res.finishReason,
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-test'];
  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;
  @override
  void close() {}
}

Future<
  ({
    AppDependencies deps,
    SharedPreferences prefs,
    _CountingAdapter adapter,
    Directory tmp,
    DejavuDatabase db,
  })
>
_setupEnv() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'llmModel': 'gpt-test',
  });
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final tmp = Directory.systemTemp.createTempSync('dejavu_catchup_hub_');
  final adapter = _CountingAdapter();
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    reparser: const DiscuzIsolateReparser(useIsolate: false),
  );
  final secretStore = MemorySecretStore();
  await secretStore.writeApiKey('sk-test-key');
  final deps = AppDependencies(
    adapter: adapter,
    database: db,
    scheduler: scheduler,
    repository: repo,
    prefetcher: Prefetcher(repo),
    summaryStore: DriftSummaryStore(db),
    hotRadarStore: DriftHotRadarStore(db),
    dailyDigestStore: DriftDailyDigestStore(db),
    usageLedger: DriftUsageLedger(db),
    cacheEvictor: CacheEvictor(db),
    historyPruner: HistoryPruner(db),
    avatarCache: AvatarDiskCache(tmp),
    prefs: prefs,
    secretStore: secretStore,
  );
  return (deps: deps, prefs: prefs, adapter: adapter, tmp: tmp, db: db);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  test(
    'catalog attribution uses the selected edition, not T numbers, board, date, or rest membership',
    () {
      const ref = BriefThreadRef(
        ref: 'T1',
        threadId: '1',
        boardId: '2',
        title: '同帖',
      );
      const issue = CatchupEdition(
        id: 'board-2-20261210',
        fromMs: 1,
        toMs: 2,
        createdAtMs: 2,
        kind: 'brief',
        newThreadCount: 1,
        brief: CatchupBriefEdition(pulse: '', threadRefs: {'T1': ref}),
        rest: [
          CatchupRestRow(
            threadId: '1',
            title: '同帖',
            boardId: '2',
            windowReplies: 0,
            lastPostAtMs: 1,
            isNewInWindow: true,
          ),
        ],
      );
      final newer = issue.copyWith(
        id: 'board-2-20261211',
        brief: const CatchupBriefEdition(
          pulse: '新刊',
          threadRefs: {'T1': ref},
          serendipity: [
            BriefSerendipityItem(
              ref: 'T1',
              threadId: '1',
              boardId: '2',
              title: '同帖',
              angle: '角度',
              whyOutside: '跨界',
              jumpFloor: 1,
            ),
          ],
        ),
      );
      final old = DailyPeekContext.issue(issue, '1', '同帖', '2', catalog: true);
      expect(
        [old.edition, old.board, old.origin],
        [issue.id, '2', ReadOrigin.dailyCatalog],
      );
      expect(
        DailyPeekContext.issue(newer, '1', '同帖', '2', catalog: true).origin,
        ReadOrigin.dailySerendipity,
      );
      expect(
        DailyPeekContext.issue(newer, '1', '同帖', '2', surprise: false).origin,
        ReadOrigin.dailyBrief,
      );
      expect(
        DailyPeekContext.issue(
          issue.copyWith(newThreadCount: 0),
          '1',
          '同帖',
          '2',
          catalog: true,
        ).origin,
        ReadOrigin.dailyBrief,
      );
      expect(
        DailyPeekContext.issue(newer, '2', '其他帖', '6').origin,
        ReadOrigin.dailyBrief,
      );
    },
  );

  test(
    'preview requires actual contiguous live IDs, including the increment',
    () {
      final posts = List.generate(
        6,
        (i) => Post(
          id: 'p$i',
          sortKey: i + 1,
          floor: i + 1,
          authorName: 'a',
          authorId: 'u',
          postedAt: DateTime(2026),
          rawHtml: '',
          content: Content([]),
          contentHash: 'h',
        ),
      );
      ThreadPage page(List<Post> data, {int n = 1}) => ThreadPage(
        threadId: '7',
        title: 'test',
        page: n,
        totalPages: n,
        posts: data,
      );
      final five = posts.take(5).toList();
      expect(coveredPeekTail(page(five), five, 4, null), five.last);
      expect(coveredPeekTail(page(posts), five, 5, null), isNull);
      expect(
        coveredPeekTail(page(five), five.skip(1).toList(), 4, null),
        isNull,
      );
      expect(coveredPeekTail(page(five), five, 6, null), isNull);
      expect(coveredPeekTail(page(five, n: 2), five, 4, null), isNull);
      final entry = ReadProgress(
        siteId: '4d4y',
        threadId: '7',
        lastOpenedAt: DateTime(2026),
        lastReadPostId: 'p3',
        lastReadSortKey: 4,
      );
      expect(
        coveredPeekTail(page(posts), posts.skip(4).toList(), 5, entry),
        posts.last,
      );
      expect(coveredPeekTail(page(posts), [posts.last], 5, entry), isNull);
      expect(
        coveredPeekTail(
          page([...posts.take(4), posts.last]),
          [posts.last],
          5,
          entry,
        ),
        isNull,
      );
      expect(
        coveredPeekTail(
          page([posts.first.copyWith(isDeleted: true)]),
          [posts.first],
          0,
          null,
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'catalog keeps three-digit filters inline and ticks clear of the title',
    (tester) async {
      final catalog = DailyWindowCatalog(
        CatchupEdition(
          id: 'layout',
          kind: 'brief',
          fromMs: 1,
          toMs: 2,
          createdAtMs: 2,
          newThreadCount: 35,
          repliedThreadCount: 89,
          rest: [
            for (var i = 1; i <= 124; i++)
              CatchupRestRow(
                threadId: '$i',
                boardId: '2',
                title: '第$i篇值得细看的长标题，比较标记前后标题宽度',
                isNewInWindow: i <= 35,
                lastPostAtMs: 1,
                totalReplies: 0,
                windowReplies: 3,
              ),
          ],
        ),
      );
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [320.0, 390.0, 412.0, 440.0, 680.0]) {
        tester.view.physicalSize = Size(width, 800);
        Future<void> show(bool read) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: DailyReads(
                  read: read ? {'35'} : {},
                  open: (_, _, _) {},
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: DailyWindowCatalogView(
                      catalog: catalog,
                      initialFilter: DailyWindowFilter.all,
                      onOpen: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await show(false);
        final control = find.byKey(const Key('daily_hide_featured'));
        final center = tester.getCenter(control).dy;
        for (final f in DailyWindowFilter.values) {
          expect(
            tester.getCenter(find.byKey(Key('daily_filter_${f.name}'))).dy,
            closeTo(center, 1),
            reason: 'width $width',
          );
        }
        if (width >= 390) {
          final text = tester.widget<Text>(
            find.descendant(of: control, matching: find.byType(Text)),
          );
          expect(text.data, '隐藏已入选', reason: 'width $width');
        }
        final row = find.byKey(const Key('window_thread_35'));
        final title = find.descendant(
          of: row,
          matching: find.textContaining('第35篇'),
        );
        final before = tester.getRect(title);
        await show(true);
        expect(tester.getRect(title).width, before.width);
        final tick = tester.getRect(
          find.descendant(of: row, matching: find.byType(ReadCheck)),
        );
        final badge = tester.getRect(
          find.descendant(of: row, matching: find.byType(DailyStamp)),
        );
        expect(tick.center.dy, closeTo(badge.center.dy, 0.1));
        expect(badge.left - tick.right, closeTo(5, 0.1));
      }
    },
  );

  for (final scenario in [
    'history',
    'phone',
    'dismiss',
    'expiry',
    'barrier',
    'quick',
    'manual',
    'surprise',
    'scroll',
  ]) {
    testWidgets('daily preview exact timer and storage · $scenario', (
      tester,
    ) async {
      final env = await _setupEnv();
      final repo = env.deps.repository;
      final isSurprise = scenario == 'surprise';
      final mobile = scenario == 'manual' || isSurprise;
      final phone = scenario == 'phone' || scenario == 'history';
      final size = mobile
          ? const Size(320, 740)
          : phone
          ? const Size(390, 844)
          : const Size(1280, 880);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        env.tmp.deleteSync(recursive: true);
      });
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final posted = DateTime.now().subtract(const Duration(hours: 1));
      const tid = '620';
      if (scenario == 'history') {
        await repo.saveReadProgress(
          threadId: tid,
          lastReadPostId: 'op',
          lastReadSortKey: 1,
          lastReadReplyCount: 0,
          activeSecondsDelta: 38,
          origin: ReadOrigin.dailyCatalog,
        );
      }
      final body = scenario == 'scroll' ? '下滑阅读。' * 800 : '阴天的街角，等一束光。';
      env.adapter.threadPages[tid] = ThreadPage(
        threadId: tid,
        title: '街角的光',
        boardId: '2',
        page: 1,
        totalPages: isSurprise ? 3 : 1,
        posts: [
          Post(
            id: 'op',
            floor: 1,
            sortKey: 1,
            authorName: '光',
            authorId: '1',
            postedAt: posted,
            rawHtml: body,
            contentHash: 'x',
            content: Content([
              TextBlock([TextRun(body)]),
            ]),
          ),
        ],
      );
      final key = GlobalKey<DailyReadingLayerState>();
      final target = DailyPeekContext(
        tid,
        '街角的光',
        '2',
        origin: isSurprise
            ? ReadOrigin.dailySerendipity
            : ReadOrigin.dailyBrief,
        replies: isSurprise ? 120 : 0,
      );
      final theme = mobile
          ? (isSurprise ? DejavuThemeTokens.xuanQi : DejavuThemeTokens.songYan)
          : DejavuThemeTokens.xuanPaper;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(theme),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(mobile ? 1.5 : 1),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: DailyReadingLayer(
                key: key,
                payload: null,
                open: (t, f, p) {},
                child: Builder(
                  builder: (ctx) => Center(
                    child: InkWell(
                      onTap: () => showThreadPeekSheet(
                        ctx,
                        target: ThreadLinkTarget(
                          threadId: tid,
                          canonicalUri: env.adapter.threadWebUri(tid),
                        ),
                        targetFloor: 1,
                        daily: target,
                        onPeekUndo: (receipt, title) =>
                            key.currentState!.offer(receipt, title),
                        onEnterFullThread: (_) {},
                      ),
                      child: const Text('打开速览'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开速览'));
      // Finish the bottom sheet animation before starting the timed interval.
      // No body has had a visible frame yet.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      for (
        var i = 0;
        i < 60 &&
            find
                .textContaining('全帖仅主楼', findRichText: true)
                .evaluate()
                .isEmpty &&
            find.text('✦ 对味').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(env.adapter.networkCalls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      if (scenario == 'history') {
        final before = await env.db.select(env.db.readStateTable).getSingle();
        final log = await env.db.select(env.db.dailyReadLogTable).getSingle();
        expect(find.text('已读'), findsOneWidget);
        final readButton = find.byKey(const Key('daily_peek_read'));
        expect(
          tester.getCenter(find.text('已读')).dy,
          tester.getCenter(find.text('撤销')).dy,
        );
        await tester.tap(find.text('已读'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 10));
        expect(find.text('标已读'), findsOneWidget);
        expect(
          find.textContaining('本次不再自动已读', findRichText: true),
          findsOneWidget,
        );
        expect(
          await env.db.select(env.db.readStateTable).getSingle(),
          before.copyWith(
            markedUnread: true,
            readVersion: before.readVersion + 1,
          ),
        );
        expect(await env.db.select(env.db.dailyReadLogTable).getSingle(), log);
        expect(
          readVisualStateAt(
            posted.millisecondsSinceEpoch,
            await repo.loadReadProgress(tid),
          ),
          ThreadReadVisualState.neverRead,
        );
        await tester.tap(readButton);
        await tester.pump();
        await tester.pump();
        expect((await repo.loadReadProgress(tid))!.markedUnread, isFalse);
        await tester.tap(find.text('撤销'));
        await tester.pump();
        expect((await repo.loadReadProgress(tid))!.markedUnread, isTrue);
      } else if (scenario == 'quick') {
        await tester.pump(const Duration(seconds: 2));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 10));
        expect(await repo.loadReadProgress(tid), isNull);
      } else if (isSurprise) {
        expect(find.text('✦ 对味'), findsOneWidget);
        await tester.pump(const Duration(seconds: 19));
        final store = DriftLivingArtifactStore(env.db);
        expect(
          await store.load('4d4y', ReaderMemoryProfile.artifactId),
          isNull,
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(
          (await store.load(
            '4d4y',
            ReaderMemoryProfile.artifactId,
          ))!.payload.readerMemory!.discoveries.single.threadId,
          tid,
        );
        await tester.tap(find.text('✦ 对味'));
        await tester.pump();
        await tester.pump();
        expect(
          (await store.load(
            '4d4y',
            ReaderMemoryProfile.artifactId,
          ))!.payload.readerMemory!.feedback(tid),
          isTrue,
        );
        expect(await repo.loadReadProgress(tid), isNull);
      } else {
        expect(
          find.textContaining('全帖仅主楼', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('thread_peek_enter_full_btn')),
            matching: find.text('完整阅读 →'),
          ),
          findsOneWidget,
        );
        final mark = find.byKey(const Key('daily_peek_read'));
        final location = find.byKey(const Key('daily_peek_location'));
        final strip = find.byKey(const Key('daily_peek_strip'));
        final sizeBefore = tester.getSize(strip);
        final right = tester.getRect(mark).right;
        expect(
          tester.getCenter(mark).dy,
          closeTo(tester.getCenter(location).dy, 1),
        );
        expect(find.textContaining('6s', findRichText: true), findsWidgets);
        if (scenario == 'scroll') {
          final ctrl = tester
              .widget<SingleChildScrollView>(
                find.byKey(const Key('thread_peek_scroll_view')),
              )
              .controller!;
          expect(ctrl.position.maxScrollExtent, greaterThan(0));
          await tester.drag(
            find.byKey(const Key('thread_peek_scroll_view')),
            Offset(0, -ctrl.position.maxScrollExtent - 100),
          );
          await tester.pump();
        }
        if (scenario == 'manual') {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump(const Duration(seconds: 10));
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pump(
          Duration(milliseconds: scenario == 'scroll' ? 2990 : 5990),
        );
        expect(await repo.loadReadProgress(tid), isNull);
        expect(find.textContaining('1s', findRichText: true), findsWidgets);
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(find.text('自动已读'), findsOneWidget);
        expect(tester.getRect(mark).right, right);
        expect(
          tester.getCenter(find.text('自动已读')).dy,
          tester.getCenter(find.text('撤销')).dy,
        );
        if (phone || mobile) expect(tester.getSize(strip), sizeBefore);
        final state = await repo.loadReadProgress(tid);
        expect(
          [state?.origin, state?.lastReadPostId, state?.readVersion],
          [ReadOrigin.peek, 'op', 1],
        );
        expect(
          (await env.db.select(env.db.dailyReadLogTable).getSingle())
              .activeSeconds,
          0,
        );
        if (const {'dismiss', 'expiry', 'barrier'}.contains(scenario)) {
          if (scenario == 'expiry') {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          } else if (scenario == 'barrier') {
            await tester.tapAt(const Offset(42, 180));
          } else {
            await tester.tap(find.byKey(const Key('thread_peek_close_btn')));
          }
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 4000));
          expect(find.textContaining('已自动标为已读'), findsOneWidget);
        }
        if (scenario == 'expiry') {
          await tester.pump(const Duration(milliseconds: 501));
          expect(find.textContaining('已自动标为已读'), findsNothing);
          expect((await repo.loadReadProgress(tid))?.origin, ReadOrigin.peek);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 10));
          return;
        }
        await tester.tap(find.text('撤销'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 10));
        expect(await repo.loadReadProgress(tid), isNull);
        expect(await env.db.select(env.db.dailyReadLogTable).get(), isEmpty);
        if (scenario == 'manual') {
          expect(tester.getSize(strip), sizeBefore);
          await tester.tap(find.text('标已读'));
          await tester.pump();
          await tester.pump();
          expect(tester.getSize(strip), sizeBefore);
          expect(tester.getRect(mark).right, right);
          expect((await repo.loadReadProgress(tid))?.origin, ReadOrigin.peek);
        }
      }
      expect(env.adapter.networkCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  }

  testWidgets('saved daily image chip opens its own thread, floor and post', (
    tester,
  ) async {
    final opened = <(String, String, String, int?, String?)>[];
    const brief = CatchupBriefEdition(
      pulse: '控制台显示磁盘只读 [I1]，另附报价表 [I2]，有人猜测断网 [T1#1]。',
      threadRefs: {
        'T1': BriefThreadRef(
          ref: 'T1',
          threadId: 'other',
          boardId: '6',
          title: '猜测',
        ),
        'T2': BriefThreadRef(
          ref: 'T2',
          threadId: '9201',
          boardId: '2',
          title: '备份求助',
        ),
      },
      imageRefs: {
        'I1': AiCitationSource(
          kind: AiCitationKind.floor,
          key: 'I1',
          imageKey: 'console',
          label: '图1·#4',
          title: '控制台截图',
          threadId: '9201',
          floor: 4,
          postId: 'p4',
        ),
        'I2': AiCitationSource(
          kind: AiCitationKind.floor,
          key: 'I2',
          imageKey: 'quote',
          label: '报价表',
          title: '报价截图',
          threadId: '9201',
          floor: 7,
          postId: 'p7',
        ),
      },
    );
    final restored = await tester.runAsync(() async {
      final db = DejavuDatabase(NativeDatabase.memory());
      try {
        final store = DriftLivingArtifactStore(db);
        await store.save(
          const LivingArtifact(
            siteId: '4d4y',
            id: 'daily:2026-12-12',
            dateKey: '2026-12-12',
            kind: LivingArtifactKind.daily,
            title: '今日追平',
            createdAtMs: 2,
            updatedAtMs: 2,
            payload: LivingArtifactPayload(
              catchup: DailyCatchupPayload(
                editions: [
                  CatchupEdition(
                    id: 'ed',
                    fromMs: 1,
                    toMs: 2,
                    createdAtMs: 2,
                    kind: 'brief',
                    brief: brief,
                  ),
                ],
              ),
            ),
          ),
        );
        final saved = await store.loadDaily('4d4y', '2026-12-12');
        return saved!.payload.catchup!.editions.single.brief!;
      } finally {
        await db.close();
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(
          DejavuThemeTokens.builtInThemes.first,
        ),
        home: Scaffold(
          body: DailyBriefEditionView(
            brief: restored!,
            boardLabel: (id) => id,
            onOpenThreadFloor: (tid, title, board, floor, pid) =>
                opened.add((tid, title, board, floor, pid)),
          ),
        ),
      ),
    );
    final image = find.byWidgetPredicate(
      (w) => w is AiCitationChip && w.label == 'I1',
    );
    final imageChip = tester.widget<AiCitationChip>(image);
    expect(imageChip.code, 'I1');
    expect(imageChip.contextLabel, '图1·#4');
    final image2 = find.byWidgetPredicate(
      (w) => w is AiCitationChip && w.label == 'I2',
    );
    final imageChip2 = tester.widget<AiCitationChip>(image2);
    expect(imageChip2.code, 'I2·#7');
    expect(imageChip2.contextLabel, '报价表');
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(opened, [('9201', '备份求助', '2', 4, 'p4')]);
  });

  testWidgets(
    'multi-source shorts open each original and preserve surprise attribution',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final refs = {
        for (var i = 1; i <= 4; i++)
          'T$i': BriefThreadInputMeta(
            ref: 'T$i',
            threadId: 't$i',
            boardId: '2',
            title: '原帖$i的详细观测记录与补充说明',
            following: false,
            isNewInWindow: i <= 2,
            validFloors: {1, 2},
            postIdByFloor: {1: 'p$i', 2: 'r$i'},
          ),
      };
      final brief = validateDailyBriefOutput(
        threadsByRef: refs,
        rawText:
            '{"pulse":"今日","fresh_threads":[{"ref":"T1","threads":["T1","T2"],"tag":"工具","gist":"原片[T1#1]，压缩[T2#2]"}],"serendipity":[{"ref":"T3","threads":["T3","T4"],"angle":"早[T3#1]晚[T4#2]","topic":"看鸟"}]}',
      ).brief!;
      final ed = CatchupEdition(
        id: 'ed',
        fromMs: 1,
        toMs: 2,
        createdAtMs: 2,
        kind: 'brief',
        brief: brief,
      );
      final secondary = DailyPeekContext.issue(
        ed,
        't4',
        '晚',
        '2',
        catalog: true,
      );
      expect(secondary.origin, ReadOrigin.dailySerendipity);
      expect(secondary.topic, '看鸟');
      final opened = <(String, int?, String?)>[];
      for (final theme in DejavuThemeTokens.builtInThemes) {
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(theme),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: SingleChildScrollView(
                  child: DailyBriefEditionView(
                    brief: brief,
                    edition: ed,
                    boardLabel: (id) => id,
                    onOpenThreadFloor: (tid, _, _, floor, pid) =>
                        opened.add((tid, floor, pid)),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final (a, b) in [(1, 2), (3, 4)]) {
          final link = find.byKey(Key('brief_short_T${a}_T$b'));
          await tester.ensureVisible(link);
          await tester.tap(link);
          expect(opened.last, ('t$b', 2, 'r$b'));
          final chip = find.byWidgetPredicate(
            (w) => w is AiCitationChip && w.code == 'T$b#2',
          );
          await tester.ensureVisible(chip);
          await tester.tap(chip);
          expect(opened.removeLast(), ('t$b', 2, 'r$b'));
          expect(opened.removeLast(), ('t$b', 2, 'r$b'));
        }
      }
    },
  );

  testWidgets(
    'empty scan uses a standalone fresh link without stacked quiet boxes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var opens = 0;
      for (final theme in DejavuThemeTokens.builtInThemes) {
        for (final count in [0, 2]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(theme),
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.5),
                  ),
                  child: DailyBriefEditionView(
                    brief: const CatchupBriefEdition(
                      pulse: '暂无头条',
                      isDelta: true,
                    ),
                    unfeaturedFresh: count,
                    onShowFresh: () => opens++,
                    boardLabel: (id) => id,
                    onOpenThreadFloor: (_, _, _, _, _) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('速览电报'), findsNothing);
          expect(find.byKey(const Key('daily_brief_quick_scan')), findsNothing);
          expect(
            find.byKey(const Key('daily_brief_delta_quiet_note')),
            count == 0 ? findsOneWidget : findsNothing,
          );
          if (count > 0) {
            expect(find.text('本窗还有 2 篇新帖未入选'), findsOneWidget);
            final before = opens;
            await tester.tap(find.text('切至「窗内全貌」查看 →'));
            expect(opens, before + 1);
          }
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets('structured daily pages keep saved issues readable while streaming', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const older = CatchupEdition(
      id: 'older',
      fromMs: 0,
      toMs: 1,
      createdAtMs: 1,
      kind: 'brief',
      brief: CatchupBriefEdition(pulse: '更早刊期'),
    );
    const old = CatchupEdition(
      id: 'old',
      fromMs: 1,
      toMs: 2,
      createdAtMs: 2,
      kind: 'brief',
      brief: CatchupBriefEdition(
        pulse: '先前刊期',
        leadStories: [
          BriefLeadStory(
            headline: '上期头条',
            tag: '讨论',
            threadRefs: [],
            threadIds: [],
            prose: '先读完上期头条，再查看更新。读到这里时，正在续编的新稿已经完全滚出了阅读区。',
          ),
        ],
      ),
    );
    const saved = DayRecap(
      dayLine: '先前手账',
      generatedAtMs: 1,
      dreamProposals: [
        MemoryDreamProposal(
          id: '1',
          action: 'add_quest',
          label: '已核对的提议',
          because: '说明',
        ),
      ],
    );
    const refs = {
      'T1': BriefThreadInputMeta(
        ref: 'T1',
        threadId: 'a',
        boardId: '2',
        title: '原帖',
        following: true,
        validFloors: {2},
      ),
    };
    const reads = {
      'R1': RecapReadRefInput(
        ref: 'R1',
        threadId: 'a',
        boardId: '2',
        title: '原帖',
        afterReplies: 3,
        validFloors: {2},
      ),
    };
    const missed = {
      'M1': RecapMissedRefInput(
        ref: 'M1',
        threadId: 'b',
        boardId: '2',
        title: '补看',
        replyCount: 3,
        hasExcerpts: false,
      ),
    };
    for (final theme in DejavuThemeTokens.builtInThemes) {
      var running = false;
      var yesterday = false;
      var published = false;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> render(String raw) async {
        final partial = parsePartialJsonObject(raw);
        final brief = previewDailyBriefPartial(
          partial: partial,
          threadsByRef: refs,
        );
        final recap = previewDayRecapPartial(
          partial: partial,
          readRefs: reads,
          missedRefs: missed,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(theme),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  controller: controller,
                  child: yesterday
                      ? DailyRecapView(
                          dateKey: '2026-12-10',
                          recap: saved,
                          streamingRecap: recap,
                          streamingActiveSection: partial.activeTopLevelKey,
                          localStats: const PastDayLocalStats(
                            footprints: [],
                            afterActivityCount: 1,
                            sameBoardActiveCount: 1,
                          ),
                          running: running,
                          stageProgress: null,
                          boardLabel: (id) => id,
                          onGenerateRecap: () {},
                          onStopRecap: () => running = false,
                          onJumpThread: (_, _, _, _, _) {},
                        )
                      : DailyTodayView(
                          editions: [
                            older,
                            old,
                            if (published)
                              const CatchupEdition(
                                id: 'new',
                                fromMs: 2,
                                toMs: 3,
                                createdAtMs: 3,
                                kind: 'brief',
                                brief: CatchupBriefEdition(pulse: '正式成稿'),
                              ),
                          ],
                          dismissedCardIds: const {},
                          preOpenSeenUpToMs: 1,
                          localActiveCount: 2,
                          lastEditionToMs: published ? 3 : 2,
                          showCatchupBar: true,
                          running: running,
                          stageProgress: null,
                          streamingEdition: brief == null
                              ? null
                              : CatchupEdition(
                                  id: 'new',
                                  fromMs: 2,
                                  toMs: 3,
                                  createdAtMs: 3,
                                  kind: 'brief',
                                  partial: true,
                                  brief: brief,
                                  streamingActiveSection:
                                      partial.activeTopLevelKey,
                                ),
                          legacyEntries: const [
                            TimelineDeltaEntry(
                              id: 'legacy',
                              windowLabel: '旧版刊期',
                              createdAtMs: 1,
                              watermarkFromMs: 0,
                              watermarkToMs: 1,
                              markdown: '旧版正文',
                            ),
                          ],
                          focusedCardId: null,
                          developerMode: false,
                          currentMaxFloorByTid: const {},
                          invalidatedCardIds: const {},
                          regeneratingCardIds: const {},
                          boardLabel: (id) => id,
                          onTriggerCatchup: () => running = true,
                          onStopCatchup: () => running = false,
                          onDiscardPartialEdition: (_) {},
                          onJumpFloor: (_, _, _) {},
                          onOpenThread: (_, _, _) {},
                          onToggleDismiss: (_) {},
                        ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
          expect(
            text.text.toPlainText(),
            isNot(matches(RegExp(r'\[([TRM]\d*#?)|\{|\x22|```json'))),
          );
        }
      }

      final latest = find.byKey(const Key('catchup_edition_old'));
      final expand = find.byKey(const Key('catchup_edition_expand_older'));
      final expanded = find.byKey(const Key('catchup_edition_older'));
      final draft = find.byKey(const Key('catchup_edition_new'));
      final pulse = find.descendant(
        of: draft,
        matching: find.byKey(const Key('daily_brief_pulse')),
      );
      await render('');
      expect(latest, findsOneWidget);
      expect(expand, findsOneWidget);
      await tester.tap(find.text('追平'));
      await render('查证中');
      expect(find.byType(EditorialLiveStepLedger), findsOneWidget);
      expect(draft, findsNothing);
      expect(latest, findsOneWidget);
      expect(expand, findsOneWidget);
      expect(find.byKey(const Key('daily_last_visit_divider')), findsOneWidget);
      expect(find.byKey(const Key('daily_legacy_toggle')), findsOneWidget);
      await render('```json\n{"pulse":"首行[T1#');
      expect(find.textContaining('首行', findRichText: true), findsOneWidget);
      expect(find.byType(EditorialStreamingCaret), findsOneWidget);
      expect(find.text('✦ 正在续编后续版面…'), findsOneWidget);
      final top = tester.getTopLeft(pulse);
      expect(
        tester.getBottomLeft(draft).dy,
        lessThan(tester.getTopLeft(latest).dy),
      );
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pump();
      expect(expanded, findsOneWidget);
      controller.jumpTo(0);
      await tester.pump();
      const lead =
          '{"pulse":"首行","follow_updates":[{"ref":"T1","update":"追更"}],"lead_stories":[{"headline":"头条","threads":["T1"],"prose":"';
      await render(lead);
      expect(find.text('头条'), findsOneWidget);
      expect(find.byKey(const Key('daily_brief_quick_scan')), findsNothing);
      expect(tester.getTopLeft(pulse), top);
      expect(expanded, findsOneWidget);
      final body = '长段落' * 100;
      await render('$lead$body[T1#');
      expect(find.byType(EditorialStreamingCaret), findsOneWidget);
      controller.jumpTo(80);
      await tester.pump();
      await render(
        '$lead$body"}],"quick_scan":[{"ref":"T1","one_liner":"速览"}],"serendipity":[{"ref":"T1","angle":"跨界收获"}]}',
      );
      expect(controller.offset, 80);
      expect(find.text('速览'), findsOneWidget);
      expect(find.text('跨界收获'), findsOneWidget);
      // A fixed scroll offset alone lets a growing draft push old text away.
      await tester.ensureVisible(expanded);
      await tester.pump();
      final readingY = tester.getTopLeft(expanded).dy;
      expect(readingY, inInclusiveRange(0, 640));
      await render(lead);
      expect(tester.getTopLeft(expanded).dy, closeTo(readingY, 0.5));
      await render('$lead$body');
      expect(tester.getTopLeft(expanded).dy, closeTo(readingY, 0.5));
      await render('查证中');
      expect(tester.getTopLeft(expanded).dy, closeTo(readingY, 0.5));
      await render(lead);
      expect(tester.getTopLeft(expanded).dy, closeTo(readingY, 0.5));
      controller.jumpTo(0);
      await tester.pump();
      await tester.tap(find.text('停止'));
      await render('');
      expect(draft, findsNothing);
      expect(find.text('先前刊期'), findsOneWidget);
      expect(expanded, findsOneWidget);
      await tester.tap(find.text('追平'));
      await render(lead);
      expect(latest, findsOneWidget);
      running = false;
      published = true;
      await render('');
      expect(find.text('正式成稿'), findsOneWidget);
      expect(find.byType(EditorialStreamingCaret), findsNothing);
      expect(
        find.byKey(const Key('catchup_edition_collapsed_old')),
        findsOneWidget,
      );
      expect(expanded, findsOneWidget);
      yesterday = true;
      running = true;
      await render('{"journal_title":"新手账","journal_prose":"昨日阅读[R1#');
      expect(find.text('新手账'), findsOneWidget);
      expect(find.text('先前手账'), findsNothing);
      expect(find.byType(EditorialStreamingCaret), findsOneWidget);
      await render(
        '{"journal_title":"新手账","journal_prose":"昨日阅读[R1#2]","day_line":"一句回望[M1#',
      );
      expect(find.textContaining('一句回望', findRichText: true), findsOneWidget);
      expect(find.byType(EditorialStreamingCaret), findsOneWidget);
      await render(
        '{"journal_title":"新手账","journal_prose":"昨日阅读[R1#2]","day_line":"一句回望","closures":[{"ref":"R1","conclusion":"后续"}],"worth_picking_up":[{"ref":"M1","hook":"惊喜[M1#',
      );
      expect(find.text('后续'), findsOneWidget);
      expect(find.text('惊喜'), findsOneWidget);
      expect(
        find.byKey(const Key('daily_recap_dream_proposals')),
        findsNothing,
      );
      await tester.tap(find.text('停止'));
      await render('');
      expect(find.text('先前手账'), findsOneWidget);
      expect(
        find.byKey(const Key('daily_recap_dream_proposals')),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'Daily Catchup Hub: zero-network open, last-visit divider & seenUpToMs advance, topic folding, dismiss/undo without touching read_state (D5), 4 card states, floor chip jump, recap ungenerated/frozen, shortcuts, 3 breakpoints & 3 themes at 320px 1.5x',
    (tester) async {
      final env = await _setupEnv();
      addTearDown(() async {
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });

      final now = DateTime(2026, 12, 11, 18, 0);
      final todayKey = localDateKey(now);
      final yesterday = DateTime(now.year, now.month, now.day - 1, 14, 0);
      final yesterdayKey = localDateKey(yesterday);
      final twoDaysAgoKey = localDateKey(
        DateTime(now.year, now.month, now.day - 2, 12),
      );

      final ed1ToMs = DateTime(
        now.year,
        now.month,
        now.day,
        10,
        0,
      ).toUtc().millisecondsSinceEpoch;
      final ed2ToMs = DateTime(
        now.year,
        now.month,
        now.day,
        15,
        30,
      ).toUtc().millisecondsSinceEpoch;

      // Seed local thread_meta (t_stale has higher replyCount -> triggers +N 楼未纳入 badge;
      // t_inv has edited contentHash -> triggers 原楼已变动 invalidated state;
      // t_local_new is active after ed2ToMs -> counted in zero-network catchup bar).
      await tester.runAsync(() async {
        final db = env.db;
        Future<void> insertMeta(
          String tid,
          String title,
          int replies,
          int lastPostMs,
        ) => db
            .into(db.threadMetaTable)
            .insertOnConflictUpdate(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: tid,
                boardId: '2',
                title: title,
                authorName: 'alice',
                authorId: 'u1',
                createdDateMs: tid == 't_replied'
                    ? yesterday.millisecondsSinceEpoch
                    : ed1ToMs,
                replyCount: Value<int>(replies),
                viewCount: const Value<int>(200),
                lastPostAtMs: lastPostMs,
                lastPosterName: 'bob',
                fetchedAtMs: lastPostMs,
              ),
            );

        await insertMeta('t_replied', '既有讨论', 20, now.millisecondsSinceEpoch);
        await insertMeta('t_follow', '我在追的实测帖', 15, ed2ToMs);
        await insertMeta('t_inv', '原楼已改的帖', 8, ed2ToMs);
        await insertMeta(
          't_local_new',
          '窗内新活跃帖',
          12,
          now.toUtc().millisecondsSinceEpoch,
        );
        await insertMeta(
          't_yest_read',
          '昨日读过的帖',
          20,
          yesterday.toUtc().millisecondsSinceEpoch,
        );

        // Insert cached post for t_inv with CHANGED hash so card becomes invalidated!
        await db
            .into(db.postCacheTable)
            .insertOnConflictUpdate(
              PostCacheTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_inv',
                postId: 'p_inv_4',
                sortKey: 4,
                floor: const Value<int>(4),
                authorName: 'bob',
                authorId: 'u2',
                postedAtMs: ed2ToMs,
                contentJson: '{"blocks":[]}',
                plainText: const Value<String>('编辑后的内容'),
                rawHtml: '编辑后的内容',
                contentHash: 'NEW_HASH_CHANGED',
                parserVersion: 1,
                fetchedAtMs: ed2ToMs,
              ),
            );

        // Seed yesterday's footprint ONLY (twoDaysAgo has none).
        await db
            .into(db.dailyReadLogTable)
            .insertOnConflictUpdate(
              DailyReadLogTableCompanion.insert(
                siteId: '4d4y',
                dateKey: yesterdayKey,
                threadId: 't_yest_read',
                firstOpenedAtMs: yesterday.toUtc().millisecondsSinceEpoch,
                lastOpenedAtMs: yesterday.toUtc().millisecondsSinceEpoch,
                lastReplyCountSeen: const Value<int>(10),
              ),
            );
      });

      final livingStore = DriftLivingArtifactStore(env.db);
      // Seed today with TWO editions; seenUpToMs = ed1ToMs so ed2 is UNSEEN -> divider appears!
      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(todayKey),
          kind: LivingArtifactKind.daily,
          dateKey: todayKey,
          title: '$todayKey 日报',
          watermarkMs: ed2ToMs,
          payload: LivingArtifactPayload(
            timelineEntries: <TimelineDeltaEntry>[
              TimelineDeltaEntry(
                id: 'legacy_old',
                windowLabel: '旧版 08:00–09:00',
                createdAtMs: ed1ToMs,
                watermarkFromMs: ed1ToMs - 3600000,
                watermarkToMs: ed1ToMs,
                markdown: '### 旧版 Markdown 只读条目',
                auditSummary: '今日归档摘要',
              ),
            ],
            catchup: DailyCatchupPayload(
              seenUpToMs: ed1ToMs,
              editions: <CatchupEdition>[
                CatchupEdition(
                  id: 'ed_1',
                  fromMs: ed1ToMs - 3600000,
                  toMs: ed1ToMs,
                  createdAtMs: ed1ToMs,
                  kind: 'cards',
                  candidateCount: 4,
                  syncedBoardIds: const <String>['2'],
                  cards: const <CatchupCard>[
                    CatchupCard(
                      id: 't_zero:1-2',
                      threadId: 't_zero',
                      boardId: '2',
                      title: '少量新回复的零Token卡',
                      fromFloor: 1,
                      toFloor: 2,
                      windowReplies: 2,
                      status: 'zeroToken',
                      jumpToFloor: 2,
                    ),
                  ],
                ),
                CatchupEdition(
                  id: 'ed_2',
                  fromMs: ed1ToMs,
                  toMs: ed2ToMs,
                  createdAtMs: ed2ToMs,
                  kind: 'cards',
                  candidateCount: 12,
                  cacheHits: 1,
                  promptTokens: 320,
                  completionTokens: 140,
                  syncedBoardIds: const <String>['2'],
                  topics: const <CatchupTopic>[
                    CatchupTopic(
                      id: 'tp_1',
                      headline: '合成议题折叠组',
                      reason: '同场发布会的不同角度',
                      threadIds: <String>['t_tp_a', 't_tp_b'],
                    ),
                  ],
                  cards: const <CatchupCard>[
                    CatchupCard(
                      id: 't_follow:6-10',
                      threadId: 't_follow',
                      boardId: '2',
                      title: '我在追的实测帖',
                      fromFloor: 6,
                      toFloor:
                          10, // thread_meta has replyCount 15 (16 floors) -> +6 楼未纳入!
                      windowReplies: 5,
                      following: true,
                      readCursorFloor: 5,
                      status: 'ok',
                      verdict: 'substantive',
                      gist: '有楼补充了长测功耗曲线',
                      points: <CardPoint>[
                        CardPoint(text: '实测续航十小时', floors: <int>[8]),
                      ],
                      positions: <CardPosition>[
                        CardPosition(
                          stance: '认可续航',
                          floors: <int>[8, 9],
                          quote: '实测十小时很稳',
                          minority: false,
                        ),
                      ],
                      turn: '楼主公布了完整测试数据',
                      jumpToFloor: 8,
                      postIdByFloor: <int, String>{8: 'pid_follow_8'},
                    ),
                    CatchupCard(
                      id: 't_tp_a:2-9',
                      threadId: 't_tp_a',
                      boardId: '2',
                      title: '议题帖甲',
                      fromFloor: 2,
                      toFloor: 9,
                      windowReplies: 8,
                      status: 'ok',
                      verdict: 'minor',
                      gist: '议题帖甲的核心进展摘要',
                      jumpToFloor: 3,
                    ),
                    CatchupCard(
                      id: 't_inv:2-6',
                      threadId: 't_inv',
                      boardId: '2',
                      title: '原楼已改的帖',
                      fromFloor: 2,
                      toFloor: 6,
                      windowReplies: 5,
                      status: 'ok',
                      verdict: 'minor',
                      gist: '旧要点必须被隐藏',
                      points: <CardPoint>[
                        CardPoint(text: '引用四楼', floors: <int>[4]),
                      ],
                      floorContentHashes: <int, String>{4: 'OLD_HASH'},
                    ),
                    CatchupCard(
                      id: 't_fail:1-5',
                      threadId: 't_fail',
                      boardId: '2',
                      title: '生成失败的帖',
                      fromFloor: 1,
                      toFloor: 5,
                      windowReplies: 5,
                      status: 'failed',
                      errorMessage: '上游超时',
                    ),
                  ],
                  rest: <CatchupRestRow>[
                    CatchupRestRow(
                      threadId: 't_tp_b',
                      title: '议题帖乙（标题行）',
                      boardId: '2',
                      windowReplies: 4,
                      lastPostAtMs: ed2ToMs,
                    ),
                    CatchupRestRow(
                      threadId: 't_rest_1',
                      title: '其余普通帖',
                      boardId: '2',
                      windowReplies: null,
                      lastPostAtMs: ed2ToMs,
                    ),
                  ],
                ),
              ],
            ),
          ),
          createdAtMs: ed1ToMs,
          updatedAtMs: ed2ToMs,
        ),
      );

      final llm = _CountingLlmProvider();
      ThreadSelection? opened;
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // ── 1. Expanded (1280x860) desktop walkthrough ───────────────────────
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      container.read(activeNavTabProvider.notifier).set(1);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: DejavuKeyboardShortcutsLayer(
              onOpenCommandPalette: () {},
              child: Scaffold(
                body: IntelligenceHubPage(
                  onOpenThread: (sel) => opened = sel,
                  onOpenSettings: () {},
                  providerBuilder: (_) => llm,
                  clock: () => now,
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      // Zero network & zero LLM calls on open (D3)
      expect(env.adapter.networkCalls, 0);
      expect(llm.calls, 0);

      // Masthead, catchup bar, Expanded 276px rail panel, and last-visit divider
      expect(find.byKey(const Key('hub_masthead_title')), findsOneWidget);
      expect(find.byKey(const Key('daily_catchup_bar')), findsOneWidget);
      expect(find.byKey(const Key('daily_rail_panel')), findsOneWidget);
      expect(find.byKey(const Key('daily_last_visit_divider')), findsOneWidget);
      expect(
        find.textContaining('本地已知 1 篇新发表 · 1 帖有新回复', findRichText: true),
        findsOneWidget,
      );

      // seenUpToMs advanced to ed2ToMs ONLY after the page rendered it (D2)
      final afterView = await tester.runAsync(
        () => livingStore.loadDaily('4d4y', todayKey),
      );
      expect(afterView?.payload.catchup?.seenUpToMs, ed2ToMs);

      // All 4 card states rendered accurately:
      // 1) Stale badge +6 楼未纳入 on t_follow
      expect(find.text('+6 楼未纳入'), findsOneWidget);
      // 2) Invalidated card hides old gist and shows 原楼已变动
      expect(find.text('旧要点必须被隐藏'), findsNothing);
      expect(find.textContaining('原楼已变动'), findsOneWidget);
      // 3) Failed card shows error & retry
      expect(find.textContaining('生成失败 · 上游超时'), findsOneWidget);
      // 4) Older edition (ed_1) auto-collapsed to a single row -> tap expands zero-token card
      expect(
        find.byKey(const Key('catchup_edition_collapsed_ed_1')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const Key('catchup_edition_expand_ed_1')),
      );
      await tester.tap(find.byKey(const Key('catchup_edition_expand_ed_1')));
      await tester.pumpAndSettle();
      expect(find.text('少量新回复的零Token卡'), findsOneWidget);
      // Topic B-folding: collapsed by default -> tap expands full card
      expect(find.byKey(const Key('catchup_card_t_tp_a:2-9')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const Key('catchup_topic_toggle_tp_1')),
      );
      await tester.tap(find.byKey(const Key('catchup_topic_toggle_tp_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('catchup_card_t_tp_a:2-9')), findsOneWidget);

      // Floor chip tap opens C1 Thread Peek drawer first (no abrupt jump),
      // and confirming "完整阅读 →" promotes to reader at pid_follow_8.
      final chip = find.byKey(const Key('floor_chip_t_follow_8')).first;
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await _settle(tester);
      expect(opened, isNull);
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );
      final enterFull = find.byKey(const Key('thread_peek_enter_full_btn'));
      await tester.ensureVisible(enterFull);
      await tester.tap(enterFull);
      await _settle(tester);
      expect(opened?.threadId, 't_follow');
      expect(opened?.locator, const ContainingPost('pid_follow_8'));
      // Dismiss ("已追平") & Undo: MUST NOT modify read_state or daily_read_log (D5)!
      final dismissBtn = find.byKey(
        const Key('catchup_card_dismiss_t_follow:6-10'),
      );
      await tester.ensureVisible(dismissBtn);
      await tester.tap(dismissBtn);
      await _settle(tester);
      expect(
        find.byKey(const Key('catchup_card_dismissed_t_follow:6-10')),
        findsOneWidget,
      );
      final readStateAfterDismiss = await tester.runAsync(
        () => env.deps.repository.loadReadProgress('t_follow'),
      );
      expect(readStateAfterDismiss, isNull);
      final todayReadsAfterDismiss = await tester.runAsync(
        () => env.deps.repository.loadDailyReads(todayKey),
      );
      expect(todayReadsAfterDismiss, isEmpty);

      // Undo restores full card
      final undoBtn = find.byKey(const Key('catchup_card_undo_t_follow:6-10'));
      await tester.ensureVisible(undoBtn);
      await tester.tap(undoBtn);
      await _settle(tester);
      expect(
        find.byKey(const Key('catchup_card_t_follow:6-10')),
        findsOneWidget,
      );

      // Keyboard shortcuts: J focuses first card, E dismisses it, Esc clears focus
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await _settle(tester);
      expect(
        find.byKey(const Key('catchup_card_dismissed_t_follow:6-10')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Legacy Markdown section is preserved read-only at footer
      await tester.ensureVisible(find.byKey(const Key('daily_legacy_toggle')));
      await tester.tap(find.byKey(const Key('daily_legacy_toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('旧版 Markdown 只读条目'), findsOneWidget);

      expect(find.text('今日归档摘要'), findsOneWidget);
      // ── 2. Past day with footprint (ungenerated -> frozen recap) ─────────
      await tester.tap(find.byKey(Key('date_ruler_$yesterdayKey')));
      await tester.pump();
      expect(find.byKey(const Key('daily_legacy_toggle')), findsNothing);
      expect(find.text('今日归档摘要'), findsNothing);
      await _settle(tester);
      expect(
        find.byKey(Key('daily_recap_ungenerated_$yesterdayKey')),
        findsOneWidget,
      );
      expect(find.textContaining('读了 1 帖'), findsOneWidget);
      expect(find.byKey(const Key('daily_recap_generate_btn')), findsOneWidget);

      // Seed frozen DayRecap and reload date to verify frozen rendering
      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(yesterdayKey),
          kind: LivingArtifactKind.daily,
          dateKey: yesterdayKey,
          title: '$yesterdayKey 日报',
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              recap: DayRecap(
                dayLine: '下午浏览了系统优化讨论',
                readUpdates: const <RecapReadUpdate>[
                  RecapReadUpdate(
                    ref: 'R1',
                    threadId: 't_yest_read',
                    boardId: '2',
                    title: '昨日读过的帖',
                    verdict: 'substantive',
                    after: '后续补充了补丁方案 [R1#12]',
                    jumpToFloor: 12,
                    afterReplies: 6,
                  ),
                ],
                quietReads: const <RecapQuietRead>[
                  RecapQuietRead(
                    threadId: 't_quiet_y',
                    boardId: '2',
                    title: '安静足迹帖',
                    afterReplies: 0,
                  ),
                ],
                missed: const <RecapMissedItem>[
                  RecapMissedItem(
                    ref: 'M1',
                    threadId: 't_missed_y',
                    boardId: '2',
                    title: '同版块错过帖',
                    replyCount: 30,
                    dayReplies: 30,
                    evidence: 'title_only',
                    why: '与 [R1] 主题相关',
                    angle: '据标题讨论同领域方案',
                    cardSeen: true,
                  ),
                ],
                generatedAtMs: ed1ToMs,
                totalReadCount: 2,
                hourlyReadCounts: List<int>.generate(
                  24,
                  (h) => h == 14 ? 2 : 0,
                ),
                footprintBoardIds: const <String>['2'],
              ),
            ),
          ),
          createdAtMs: ed1ToMs,
          updatedAtMs: ed1ToMs,
        ),
      );
      // Switch away to empty past day via Archive picker (verifies empty state) then back to yesterday
      await tester.tap(find.byKey(const Key('daily_archive_picker_btn')));
      await _settle(tester);
      await tester.tap(find.byKey(Key('date_ruler_$twoDaysAgoKey')));
      await _settle(tester);
      expect(find.byKey(const Key('past_day_empty_state')), findsOneWidget);
      await tester.tap(find.byKey(Key('date_ruler_$yesterdayKey')));
      await _settle(tester);
      expect(
        find.byKey(Key('daily_recap_frozen_$yesterdayKey')),
        findsOneWidget,
      );
      expect(find.text('下午浏览了系统优化讨论'), findsOneWidget);
      expect(find.text('仅据标题'), findsOneWidget);
      expect(find.text('看过 AI 卡片'), findsOneWidget);
      expect(find.textContaining('已冻结'), findsOneWidget);

      // ── 3. Medium (900px) & Compact 320px + 1.5x across all 3 themes ────
      await tester.tap(find.byKey(Key('date_ruler_$todayKey')));
      await _settle(tester);

      // Medium hides fixed rail panel and exposes sheet button
      await tester.binding.setSurfaceSize(const Size(900, 800));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_rail_panel')), findsNothing);
      expect(find.byKey(const Key('hub_rail_sheet_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Compact 320px + 1.5x across 素宣 / 松烟 / 玄漆: zero overflow!
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      await tester.binding.setSurfaceSize(const Size(320, 640));
      for (final themeTokens in DejavuThemeTokens.builtInThemes) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(themeTokens),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: Scaffold(
                  body: IntelligenceHubPage(
                    onOpenThread: (_) {},
                    onOpenSettings: () {},
                    providerBuilder: (_) => llm,
                    clock: () => now,
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
    },
  );

  testWidgets(
    'Daily Catchup mobile polish: floor-based read cursor, clickable title, zeroToken dismiss, rest-only topic flattened, and compact floor chip tap-to-preview',
    (tester) async {
      final env = await _setupEnv();
      addTearDown(() async {
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });
      final livingStore = DriftLivingArtifactStore(env.db);
      final now = DateTime.now();
      final todayKey = localDateKey(now);
      final todayStartMs = DateTime(
        now.year,
        now.month,
        now.day,
      ).toUtc().millisecondsSinceEpoch;
      final edToMs = todayStartMs + const Duration(hours: 10).inMilliseconds;

      await env.db
          .into(env.db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_op_read',
              postId: 'pid_5',
              floor: const Value<int>(5),
              sortKey: 5,
              authorId: 'u5',
              authorName: 'alice',
              postedAtMs: edToMs - 1000,
              rawHtml: '<p>原楼实测摘录</p>',
              contentJson:
                  '{"schema":1,"blocks":[{"type":"text","inlines":[{"type":"text","text":"原楼实测摘录"}]}]}',
              contentHash: 'h5',
              parserVersion: 1,
              fetchedAtMs: edToMs,
            ),
          );

      const cardMain = CatchupCard(
        id: 't_op_read:2-6',
        threadId: 't_op_read',
        boardId: '2',
        title: '只读过主楼的测试帖',
        fromFloor: 2,
        toFloor: 6,
        windowReplies: 5,
        following: true,
        readCursorFloor: 1,
        status: 'ok',
        verdict: 'substantive',
        gist: '新回复补充了实测数据。',
        points: <CardPoint>[
          CardPoint(text: '五楼给出实测结论', floors: <int>[5]),
        ],
        jumpToFloor: 5,
        postIdByFloor: <int, String>{5: 'pid_5'},
      );
      const cardZero = CatchupCard(
        id: 't_zero:10-11',
        threadId: 't_zero',
        boardId: '2',
        title: '零Token边界卡片',
        fromFloor: 10,
        toFloor: 11,
        windowReplies: 2,
        following: false,
        readCursorFloor: 9,
        status: 'zeroToken',
        jumpToFloor: 10,
        postIdByFloor: <int, String>{10: 'pid_10'},
      );
      final edition = CatchupEdition(
        id: 'ed_mobile',
        fromMs: todayStartMs,
        toMs: edToMs,
        createdAtMs: edToMs,
        kind: 'cards',
        topics: const <CatchupTopic>[
          CatchupTopic(
            id: 'tp_rest_only',
            headline: '纯标题议题组',
            threadIds: <String>['t_r1', 't_r2'],
            reason: '两帖均未生成AI卡',
          ),
        ],
        cards: const <CatchupCard>[cardMain, cardZero],
        rest: <CatchupRestRow>[
          CatchupRestRow(
            threadId: 't_r1',
            boardId: '2',
            title: '纯标题帖一',
            windowReplies: 1,
            lastPostAtMs: edToMs - 2000,
          ),
          CatchupRestRow(
            threadId: 't_r2',
            boardId: '2',
            title: '纯标题帖二',
            windowReplies: 2,
            lastPostAtMs: edToMs - 1000,
          ),
        ],
        candidateCount: 4,
      );
      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: 'daily:$todayKey',
          kind: LivingArtifactKind.daily,
          title: '$todayKey · AI 日报',
          watermarkMs: edToMs,
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              seenUpToMs: edToMs,
              editions: <CatchupEdition>[edition],
            ),
          ),
          createdAtMs: edToMs,
          updatedAtMs: edToMs,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      ThreadSelection? opened;
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: Scaffold(
                body: IntelligenceHubPage(
                  onOpenThread: (s) => opened = s,
                  onOpenSettings: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      // 1. Read cursor renders natural floor wording, never "你读到第 0 回".
      expect(find.text('仅读过主楼'), findsOneWidget);
      expect(find.text('读到 #9'), findsOneWidget);
      expect(find.textContaining('第 0 回'), findsNothing);

      // 2. Rest-only topic group is flattened (no redundant toggle header).
      expect(find.text('纯标题议题组'), findsOneWidget);
      expect(
        find.byKey(const Key('catchup_topic_toggle_tp_rest_only')),
        findsNothing,
      );

      // 3. Zero-token card exposes dismiss button and omits duplicate "+2 回".
      expect(find.text('+2 回'), findsNWidgets(2));
      expect(
        find.byKey(const Key('catchup_card_dismiss_t_zero:10-11')),
        findsOneWidget,
      );

      // 4. Compact width tap on #5 opens C1 Thread Peek sheet directly (no double-modal trap),
      // then tapping "完整阅读 →" enters full reader at pid_5; long press opens quick excerpt preview.
      final chip = find.byKey(const Key('floor_chip_t_op_read_5')).first;
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await _settle(tester);
      expect(opened, isNull);
      expect(
        find.byKey(const Key('thread_peek_enter_full_btn')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await _settle(tester);
      expect(opened?.threadId, 't_op_read');
      expect(opened?.locator, const ContainingPost('pid_5'));
      // Long press on #5 opens cached excerpt sheet with "速览 #5" action.
      opened = null;
      await tester.longPress(chip);
      await _settle(tester);
      expect(find.text('#5 原楼摘录'), findsOneWidget);
      expect(find.textContaining('原楼实测摘录'), findsOneWidget);
      expect(find.text('速览 #5'), findsOneWidget);
      Navigator.of(tester.element(find.text('#5 原楼摘录'))).pop();
      await _settle(tester);
      // 5. Tapping card title opens C1 Thread Peek first, then promotes to full thread.
      opened = null;
      await tester.ensureVisible(
        find.byKey(const Key('catchup_card_title_t_op_read:2-6')),
      );
      await tester.tap(
        find.byKey(const Key('catchup_card_title_t_op_read:2-6')),
      );
      await _settle(tester);
      expect(opened, isNull);
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await _settle(tester);
      expect(opened?.threadId, 't_op_read');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'v6 Hybrid Daily Brief, older edition auto-collapse, Journal proposals + automatic memory correction and undo',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      final env = await _setupEnv();
      addTearDown(() async {
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final livingStore = DriftLivingArtifactStore(env.db);
      // The memory sheet prunes seven-day quests against the device clock.
      final today = DateTime.now();
      final now = DateTime(today.year, today.month, today.day, 18);
      final yesterday = DateTime(today.year, today.month, today.day - 1, 20);
      final todayKey = localDateKey(now);
      final yestKey = localDateKey(yesterday);
      final ed1ToMs = now.copyWith(hour: 10).millisecondsSinceEpoch;
      final ed2ToMs = now.millisecondsSinceEpoch;

      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(todayKey, boardId: '2'),
          kind: LivingArtifactKind.daily,
          dateKey: todayKey,
          title: '$todayKey · Discovery 日报',
          boardScope: BoardScope.only(const <String>['2']),
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              seenUpToMs: ed1ToMs,
              editions: <CatchupEdition>[
                CatchupEdition(
                  id: 'ed_brief_1',
                  fromMs: ed1ToMs - 3600000,
                  toMs: ed1ToMs,
                  createdAtMs: ed1ToMs,
                  kind: 'brief',
                  brief: const CatchupBriefEdition(pulse: '早盘实测与价格对比为主'),
                ),
                CatchupEdition(
                  id: 'ed_brief_2',
                  fromMs: ed1ToMs,
                  toMs: ed2ToMs,
                  createdAtMs: ed2ToMs,
                  kind: 'brief',
                  newThreadCount: 2,
                  repliedThreadCount: 4,
                  hydratedCount: 5,
                  candidateCount: 6,
                  rest: [
                    CatchupRestRow(
                      threadId: '103',
                      title: '刚发表的遗珠',
                      boardId: '2',
                      lastPostAtMs: now
                          .copyWith(hour: 17, minute: 48)
                          .millisecondsSinceEpoch,
                      authorName: '晚风',
                      isNewInWindow: true,
                      totalReplies: 0,
                    ),
                  ],
                  brief: const CatchupBriefEdition(
                    pulse: '自动化玩法加速落地，数据边界引热议。',
                    isDelta: true,
                    followUpdates: <BriefFollowUpdate>[
                      BriefFollowUpdate(
                        ref: 'T1',
                        threadId: 't_follow_1',
                        boardId: '2',
                        title: 'Muse 玩法分享',
                        update: '有楼分享接入网盘检索经验 [T1#8]',
                        jumpFloor: 8,
                        jumpPostId: 'pid_8',
                      ),
                    ],
                    quietFollowRefs: <BriefThreadRef>[
                      BriefThreadRef(
                        ref: 'T5',
                        threadId: 't_quiet_1',
                        boardId: '2',
                        title: '静默追更帖甲：NAS 静音机箱挑选',
                      ),
                      BriefThreadRef(
                        ref: 'T6',
                        threadId: 't_quiet_2',
                        boardId: '2',
                        title: '静默追更帖乙：Type-C 扩展坞实测',
                      ),
                    ],
                    leadStories: <BriefLeadStory>[
                      BriefLeadStory(
                        kicker: 'AI与工具',
                        headline: 'Muse 从助手走向移动开发台',
                        tag: '议题聚合',
                        isUpdate: true,
                        threadRefs: <String>['T1', 'T2'],
                        threadIds: <String>['t_follow_1', 't_lead_2'],
                        prose: '两帖合议移动开发部署链与数据授权边界 [T2#1]。',
                        takeaway: '效率提升但需控制授权范围',
                        sides: <BriefLeadSide>[
                          BriefLeadSide(label: '支持', view: '迭代速度快 [T2#1]'),
                          BriefLeadSide(label: '顾虑', view: '质疑自动审核 [T2#3]'),
                        ],
                        picks: <BriefLeadPick>[
                          BriefLeadPick(
                            ref: 'T2',
                            threadId: 't_lead_2',
                            boardId: '2',
                            title: 'Muse 产品讨论',
                            label: '看移动开发链',
                            jumpFloor: 1,
                            jumpPostId: 'pid_lead_1',
                          ),
                        ],
                      ),
                    ],
                    freshThreads: [
                      BriefFreshThreadItem(
                        ref: 'T7',
                        threadId: '102',
                        boardId: '2',
                        title: '首楼测评',
                        tag: '分享',
                        gist: '延迟降低 [T7#1]',
                        replyCount: 3,
                      ),
                    ],
                    quickScan: <BriefQuickScanItem>[
                      BriefQuickScanItem(
                        ref: 'T3',
                        threadId: 't_q3',
                        boardId: '2',
                        title: 'Rust EPUB 阅读器',
                        tag: '干货',
                        oneLiner: '开源原生阅读器不套 WebView [T3#1]',
                        jumpFloor: 1,
                      ),
                    ],
                    serendipity: <BriefSerendipityItem>[
                      BriefSerendipityItem(
                        ref: 'T4',
                        threadId: 't_s4',
                        boardId: '2',
                        title: '离职手机被公司远程格式化',
                        angle: '法院判公司赔偿并书面道歉 [T4#1]',
                        whyOutside: '跳出工具赛道看个人设备边界',
                        jumpFloor: 1,
                      ),
                    ],
                    threadRefs: <String, BriefThreadRef>{
                      'T7': BriefThreadRef(
                        ref: 'T7',
                        threadId: '102',
                        boardId: '2',
                        title: '首楼测评',
                        isNewInWindow: true,
                        totalReplies: 3,
                      ),
                      'T1': BriefThreadRef(
                        ref: 'T1',
                        threadId: 't_follow_1',
                        boardId: '2',
                        title: 'Muse 玩法分享',
                        postIdByFloor: <int, String>{8: 'pid_8'},
                      ),
                      'T2': BriefThreadRef(
                        ref: 'T2',
                        threadId: 't_lead_2',
                        boardId: '2',
                        title: 'Muse 产品讨论',
                        postIdByFloor: <int, String>{1: 'pid_lead_1'},
                      ),
                      'T3': BriefThreadRef(
                        ref: 'T3',
                        threadId: 't_q3',
                        boardId: '2',
                        title: 'Rust EPUB 阅读器',
                      ),
                      'T4': BriefThreadRef(
                        ref: 'T4',
                        threadId: 't_s4',
                        boardId: '2',
                        title: '离职手机被公司远程格式化',
                      ),
                    },
                  ),
                ),
              ],
            ),
          ),
          createdAtMs: ed1ToMs,
          updatedAtMs: ed2ToMs,
        ),
      );

      // Seed yesterday's footprint + v6 journal recap with semi-auto dream proposal
      final yestOpenMs = yesterday.millisecondsSinceEpoch;
      await env.db
          .into(env.db.threadMetaTable)
          .insertOnConflictUpdate(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_yest_1',
              boardId: '2',
              title: 'Rust 离线阅读器实测',
              authorName: 'alice',
              authorId: 'u1',
              createdDateMs: yestOpenMs,
              replyCount: const Value(20),
              viewCount: const Value(300),
              lastPostAtMs: yestOpenMs + 600000,
              lastPosterName: 'bob',
              fetchedAtMs: yestOpenMs,
            ),
          );
      await env.db
          .into(env.db.dailyReadLogTable)
          .insertOnConflictUpdate(
            DailyReadLogTableCompanion.insert(
              siteId: '4d4y',
              dateKey: yestKey,
              threadId: 't_yest_1',
              firstOpenedAtMs: yestOpenMs,
              lastOpenedAtMs: yestOpenMs + 300000,
              activeSeconds: const Value(240),
            ),
          );
      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(yestKey, boardId: '2'),
          kind: LivingArtifactKind.daily,
          dateKey: yestKey,
          title: '$yestKey · Discovery 日报',
          boardScope: BoardScope.only(const <String>['2']),
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              recap: DayRecap(
                dayLine: '聚焦离线工具实测',
                journalTitle: '从自动化到离线阅读',
                journalProse: '昨天深读了 Rust 离线阅读器实测，离开后楼主更新了安装包 [R1#12]。',
                deepReadCount: 1,
                bouncedReadCount: 1,
                readUpdates: const <RecapReadUpdate>[
                  RecapReadUpdate(
                    ref: 'R1',
                    threadId: 't_yest_1',
                    boardId: '2',
                    title: 'Rust 离线阅读器实测',
                    verdict: 'substantive',
                    badge: '楼主更新',
                    after: '楼主放出新版安装包 [R1#12]',
                    jumpToFloor: 12,
                  ),
                ],
                missed: const <RecapMissedItem>[
                  RecapMissedItem(
                    ref: 'M1',
                    threadId: 't_s4',
                    boardId: '2',
                    title: '离职手机被公司远程格式化',
                    evidence: 'read',
                    slot: 'serendipity',
                    why: '跳出工具赛道看边界',
                    angle: '法院判赔并要求书面道歉 [M1#1]',
                    jumpToFloor: 1,
                  ),
                ],
                dreamProposals: const <MemoryDreamProposal>[
                  MemoryDreamProposal(
                    id: 'dream_1',
                    action: 'add_quest',
                    label: '轻量 EPUB 阅读器设计',
                    because: '昨天深读超过 4 分钟',
                    ttlDays: 7,
                  ),
                  MemoryDreamProposal(
                    id: 'dream_2',
                    action: 'add_exploration',
                    label: '电子墨水',
                    because: '划线',
                  ),
                ],
                generatedAtMs: yestOpenMs + 7200000,
                totalReadCount: 2,
                footprintBoardIds: const <String>['2'],
              ),
            ),
          ),
          createdAtMs: yestOpenMs,
          updatedAtMs: yestOpenMs,
        ),
      );

      ThreadSelection? opened;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (s) => opened = s,
                onOpenSettings: () {},
                clock: () => now,
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('✦ 总编简报'), findsOneWidget);
      expect(find.text('窗内全貌'), findsOneWidget);
      expect(find.textContaining('本窗新帖首发 (1)'), findsOneWidget);
      expect(find.textContaining('既有帖新回复 (1)'), findsOneWidget);
      // An archived row without a reply delta still shows the original title.
      final quick = find.byKey(const Key('brief_quick_t_q3'));
      expect(
        find.descendant(
          of: quick,
          matching: find.textContaining('Rust EPUB 阅读器'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: quick, matching: find.byType(DailyReplyBadge)),
        findsNothing,
      );
      expect(find.text('本窗新发速览 (2)'), findsOneWidget);
      expect(find.text('还有 1 篇本窗新发表未入选简报'), findsOneWidget);
      final beforeCalls = env.adapter.networkCalls;
      Future<void> choose(String label) async {
        final f = find.text(label);
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await choose('切至「窗内全貌」查看 →');
      for (final key in ['window_thread_103', 'rail_fresh_103']) {
        expect(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.text('17:48 · 晚风'),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('✦ 新帖首发'), findsOneWidget);
      expect(find.byKey(const Key('window_thread_t_q3')), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(const Key('window_thread_103'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('window_thread_102'))).dy,
        ),
      );
      await choose('隐藏已入选简报');
      expect(find.byKey(const Key('window_thread_103')), findsOneWidget);
      expect(find.byKey(const Key('window_thread_102')), findsNothing);
      await choose('✦ 总编简报');
      await choose('窗内全貌');
      expect(find.byKey(const Key('window_thread_102')), findsNothing);
      expect(find.byKey(const Key('window_thread_t_q3')), findsNothing);
      await choose('隐藏已入选简报');
      await choose('✦ 总编简报');
      await choose('展开全貌 →');
      expect(find.text('✦ 新帖首发'), findsOneWidget);
      await choose('新回复 (4)');
      expect(find.byKey(const Key('window_thread_t_q3')), findsOneWidget);
      await choose('✦ 总编简报');
      await choose('窗内全貌');
      expect(find.byKey(const Key('window_thread_103')), findsNothing);
      expect(find.text('✦ 速览'), findsOneWidget);
      await choose('✦ 总编简报');
      expect(env.adapter.networkCalls, beforeCalls);
      // Latest brief edition expanded on top (delta edition renders "✦ 本窗变化" + "续报" badge), older edition auto-collapsed to single row
      expect(find.byKey(const Key('daily_brief_pulse')), findsOneWidget);
      expect(find.text('✦ 本窗变化'), findsOneWidget);
      expect(
        find.byKey(const Key('brief_lead_update_badge_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('daily_brief_quiet_follows')),
        findsOneWidget,
      );
      expect(find.text('暂无实质更新 (2)'), findsOneWidget);
      expect(
        find.byKey(const Key('brief_quiet_follow_t_quiet_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('brief_quiet_follow_t_quiet_2')),
        findsOneWidget,
      );
      // Verify quiet follow items sit on separate stacked rows (first item below header)
      final quietHeaderRect = tester.getRect(find.text('暂无实质更新 (2)'));
      final quietRow1Rect = tester.getRect(
        find.byKey(const Key('brief_quiet_follow_t_quiet_1')),
      );
      final quietRow2Rect = tester.getRect(
        find.byKey(const Key('brief_quiet_follow_t_quiet_2')),
      );
      expect(quietRow1Rect.top, greaterThanOrEqualTo(quietHeaderRect.bottom));
      expect(quietRow2Rect.top, greaterThanOrEqualTo(quietRow1Rect.bottom));

      // Cross-thread lead story explicitly labels source threads + pick thread title
      expect(find.text('Muse 从助手走向移动开发台'), findsOneWidget);
      expect(
        find.byKey(const Key('brief_lead_source_0_t_follow_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('brief_lead_source_0_t_lead_2')),
        findsOneWidget,
      );
      expect(find.text('Muse 产品讨论'), findsWidgets);
      expect(find.text('离职手机被公司远程格式化'), findsOneWidget);
      expect(
        find.byKey(const Key('catchup_edition_collapsed_ed_brief_1')),
        findsOneWidget,
      );

      // Tap lead pick opens C1 Thread Peek drawer first (does NOT abruptly leave Daily),
      // then tapping "完整阅读 →" enters the thread at pid_lead_1.
      final leadPick = find.byKey(const Key('brief_lead_pick_t_lead_2_1'));
      await tester.ensureVisible(leadPick);
      await tester.tap(leadPick);
      await _settle(tester);
      expect(opened, isNull);
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );
      final promoteBtn = find.byKey(const Key('thread_peek_enter_full_btn'));
      await tester.ensureVisible(promoteBtn);
      await tester.tap(promoteBtn);
      await _settle(tester);
      expect(opened?.threadId, 't_lead_2');
      expect(opened?.locator, const ContainingPost('pid_lead_1'));
      // Reply count must NOT be fabricated as 0 when thread meta is uncached.
      expect(opened?.replyCount, isNot(0));

      // Verify quiet-follow touch target height >= 40dp.
      expect(
        tester
            .getRect(find.byKey(const Key('brief_quiet_follow_t_quiet_1')))
            .height,
        greaterThanOrEqualTo(40),
      );

      // Switch to yesterday -> verify journal + closure + serendipity + recap peek sourceLabel with #floor
      await tester.tap(find.byKey(Key('date_ruler_$yestKey')));
      await _settle(tester);
      expect(find.text('从自动化到离线阅读'), findsOneWidget);
      expect(find.text('楼主更新'), findsOneWidget);
      expect(find.text('破茧惊喜'), findsOneWidget);
      // Tap recap action -> opens C1 Thread Peek with floor context in sourceLabel
      opened = null;
      final recapMissedChip = find.text('从 #1 读起');
      await tester.ensureVisible(recapMissedChip);
      await tester.tap(recapMissedChip);
      await _settle(tester);
      expect(opened, isNull);
      expect(find.textContaining('昨日回顾 · #1'), findsOneWidget);
      Navigator.of(
        tester.element(find.byKey(const Key('thread_peek_desktop_drawer'))),
      ).pop();
      await _settle(tester);
      Future<void> press(String key) async {
        final button = find.byKey(Key(key));
        await tester.ensureVisible(button);
        await _settle(tester);
        await tester.tap(button);
        await _settle(tester);
      }

      expect(
        find.byKey(const Key('daily_recap_dream_proposals')),
        findsOneWidget,
      );
      await press('dream_proposal_dismiss_dream_2');
      expect(find.text('已忽略'), findsOneWidget);
      await press('dream_proposal_accept_dream_1');
      expect(find.text('✓ 已记入'), findsOneWidget);
      final frozen = await livingStore.loadDaily('4d4y', yestKey, boardId: '2');
      expect(
        frozen!.payload.catchup!.recap!.dreamProposals.map((p) => p.status),
        ['accepted', 'dismissed'],
      );
      await tester.tap(find.byKey(const Key('hub_reader_memory_btn')));
      await _settle(tester);
      expect(find.text('✦ 阅读记忆档案'), findsOneWidget);
      expect(find.text('轻量 EPUB 阅读器设计'), findsOneWidget);
      expect(find.textContaining('待确认'), findsNothing);
      final ms = today.millisecondsSinceEpoch;
      await livingStore.editMemory(
        '4d4y',
        ms,
        (p) => p.consolidate(
          ReaderMemoryProfile(
            lastDreamedAtMs: ms,
            lastDreamedDateKey: todayKey,
            stableInterests: const [
              MemoryStableInterest(
                id: 'a1',
                topic: '底片扫描',
                evidence: ['昨天和前天深读'],
              ),
            ],
            activeQuests: const [
              MemoryActiveQuest(id: 'a2', quest: '清理书库', evidence: ['收藏']),
            ],
          ),
        ),
      );
      container.read(readerMemoryRevisionProvider.notifier).bump();
      await _settle(tester);
      expect(find.textContaining('新增 2 条 · 更新 0 条'), findsOneWidget);
      expect(find.textContaining('昨天和前天深读'), findsOneWidget);
      await press('memory_edit_a1');
      await tester.enterText(
        find.byKey(const Key('memory_edit_input')),
        '胶片冲洗',
      );
      await _settle(tester);
      await press('memory_edit_save');
      await tester.drag(find.text('胶片冲洗'), const Offset(0, 480));
      await _settle(tester);
      await press('memory_undo_dream');
      final profile = (await livingStore.load(
        '4d4y',
        ReaderMemoryProfile.artifactId,
      ))!.payload.readerMemory!;
      expect(profile.stableInterests.single.topic, '胶片冲洗');
      expect(profile.activeQuests.single.quest, '轻量 EPUB 阅读器设计');
      expect(profile.explorationEdges, isEmpty);
      expect(profile.revision, isNull);
      Navigator.of(tester.element(find.text('✦ 阅读记忆档案'))).pop();
      await _settle(tester);

      // Dual-platform layout audit: Compact 320dp × 1.5x across all 3 themes
      for (final themeTokens in const <DejavuThemeTokens>[
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 760),
                textScaler: TextScaler.linear(1.5),
              ),
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(themeTokens),
                home: Scaffold(
                  body: IntelligenceHubPage(
                    onOpenThread: (s) => opened = s,
                    onOpenSettings: () {},
                    clock: () => now,
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.byKey(Key('date_ruler_$todayKey')));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        // Verify lead headline retains full card width (> 180dp) instead of squashing next to badges at 320dp × 1.5x.
        final leadHeadlineFinder = find.text('Muse 从助手走向移动开发台');
        expect(leadHeadlineFinder, findsOneWidget);
        expect(tester.getRect(leadHeadlineFinder).width, greaterThan(180));
        // Also audit Yesterday Recap view at 320dp × 1.5x.
        await tester.tap(find.byKey(Key('date_ruler_$yestKey')));
        await _settle(tester);
        expect(tester.takeException(), isNull);
      }
      // Expanded Desktop 1280dp: right rail brief metrics + Desktop Dialog framing
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (s) => opened = s,
                onOpenSettings: () {},
                clock: () => now,
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(Key('date_ruler_$todayKey')));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('daily_rail_panel')), findsOneWidget);
      expect(find.text('增量续刊简报'), findsOneWidget);
      await tester.tap(find.byKey(const Key('hub_reader_memory_btn')));
      await _settle(tester);
      expect(find.text('✦ 阅读记忆档案'), findsOneWidget);
      expect(find.byTooltip('关闭 (Esc)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Live EditorialLiveStepLedger at 320dp × 1.5x and nested ThreadPeekSheet link respects inner threadId/locator',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      final env = await _setupEnv();
      addTearDown(() async {
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });

      // 1. Live EditorialLiveStepLedger at 320dp × 1.5x (should stack cleanly without overflow).
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 760),
            textScaler: TextScaler.linear(1.5),
          ),
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: EditorialLiveStepLedger(
                  phase: EditorialAiProgressPhase.tooling,
                  headline: '生成今日混合情报简报',
                  effortLabel: '深度',
                  elapsedMs: 12400,
                  steps: const <EditorialLiveStep>[
                    EditorialLiveStep(
                      id: 'stage_1',
                      title: '同步目标版块最新帖子与回复',
                      status: EditorialStepStatus.done,
                      durationMs: 2100,
                    ),
                    EditorialLiveStep(
                      id: 'stage_2',
                      title: '撰写跨帖头条深读与单行速览',
                      detail: '已读取 6 帖上下文',
                      status: EditorialStepStatus.running,
                    ),
                  ],
                  onStop: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('撰写跨帖头条深读与单行速览'), findsOneWidget);
      expect(find.textContaining('2.1s'), findsOneWidget);
      expect(find.textContaining('思考：深度'), findsOneWidget);

      // 2. Nested link inside ThreadPeekSheet opened from Daily must NOT inherit outer postId/title.
      final now = DateTime(2026, 4, 17, 14, 0);
      final todayKey = localDateKey(now);
      final t1Ms = DateTime(2026, 4, 17, 10, 0).toUtc().millisecondsSinceEpoch;
      final nestedLinkUrl =
          'https://www.4d4y.com/forum/viewthread.php?tid=t_nested_2&pid=pid_nested_9#pidpid_nested_9';
      env.adapter.threadPages['t_outer_1'] = ThreadPage(
        threadId: 't_outer_1',
        title: '外层日报来源帖',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: 'pid_outer_1',
            authorId: 'u1',
            authorName: 'alice',
            rawHtml: nestedLinkUrl,
            postedAt: DateTime.fromMillisecondsSinceEpoch(t1Ms, isUtc: true),
            sortKey: 1,
            floor: 1,
            content: Content(<Block>[
              TextBlock(<Inline>[TextRun(nestedLinkUrl, href: nestedLinkUrl)]),
            ]),
            contentHash: 'h_outer_1',
          ),
        ],
      );
      env.adapter.threadPages['t_nested_2'] = ThreadPage(
        threadId: 't_nested_2',
        title: '内嵌真实目标帖',
        boardId: '6',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: 'pid_nested_9',
            authorId: 'u2',
            authorName: 'bob',
            rawHtml: '内嵌帖实测内容',
            postedAt: DateTime.fromMillisecondsSinceEpoch(
              t1Ms + 1000,
              isUtc: true,
            ),
            sortKey: 1,
            floor: 1,
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('内嵌帖实测内容')]),
            ]),
            contentHash: 'h_nested_9',
          ),
        ],
      );
      await tester.runAsync(() async {
        await env.db
            .into(env.db.postCacheTable)
            .insertOnConflictUpdate(
              PostCacheTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_outer_1',
                postId: 'pid_outer_1',
                sortKey: 1,
                floor: const Value<int>(1),
                authorId: 'u1',
                authorName: 'alice',
                postedAtMs: t1Ms,
                contentJson: ContentCodec.encode(
                  Content(<Block>[
                    TextBlock(<Inline>[
                      TextRun(nestedLinkUrl, href: nestedLinkUrl),
                    ]),
                  ]),
                ),
                plainText: const Value<String>('参见另一帖 内嵌目标帖'),
                rawHtml: '参见另一帖 内嵌目标帖',
                contentHash: 'h_outer_1',
                parserVersion: 1,
                fetchedAtMs: t1Ms,
              ),
            );
        await env.db
            .into(env.db.threadPageTable)
            .insertOnConflictUpdate(
              ThreadPageTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_outer_1',
                page: 1,
                firstSortKey: 1,
                lastSortKey: 1,
                postCount: 1,
                fetchedAtMs: t1Ms,
              ),
            );
        await env.db
            .into(env.db.threadMetaTable)
            .insertOnConflictUpdate(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_outer_1',
                boardId: '2',
                title: '外层日报来源帖',
                authorId: 'u1',
                authorName: 'alice',
                createdDateMs: t1Ms,
                lastPostAtMs: t1Ms,
                lastPosterName: 'alice',
                replyCount: const Value<int>(18),
                viewCount: const Value<int>(300),
                totalPages: const Value<int>(1),
                fetchedAtMs: t1Ms,
              ),
            );
        await env.db
            .into(env.db.postCacheTable)
            .insertOnConflictUpdate(
              PostCacheTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_nested_2',
                postId: 'pid_nested_9',
                sortKey: 1,
                floor: const Value<int>(1),
                authorId: 'u2',
                authorName: 'bob',
                postedAtMs: t1Ms + 1000,
                contentJson: ContentCodec.encode(
                  Content(<Block>[
                    TextBlock(const <Inline>[TextRun('内嵌帖实测内容')]),
                  ]),
                ),
                plainText: const Value<String>('内嵌帖实测内容'),
                rawHtml: '内嵌帖实测内容',
                contentHash: 'h_nested_9',
                parserVersion: 1,
                fetchedAtMs: t1Ms + 1000,
              ),
            );
        await env.db
            .into(env.db.threadPageTable)
            .insertOnConflictUpdate(
              ThreadPageTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_nested_2',
                page: 1,
                firstSortKey: 1,
                lastSortKey: 1,
                postCount: 1,
                fetchedAtMs: t1Ms + 1000,
              ),
            );
        await env.db
            .into(env.db.threadMetaTable)
            .insertOnConflictUpdate(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't_nested_2',
                boardId: '6',
                title: '内嵌真实目标帖',
                authorId: 'u2',
                authorName: 'bob',
                createdDateMs: t1Ms + 1000,
                lastPostAtMs: t1Ms + 1000,
                lastPosterName: 'bob',
                replyCount: const Value<int>(42),
                viewCount: const Value<int>(800),
                totalPages: const Value<int>(1),
                fetchedAtMs: t1Ms + 1000,
              ),
            );
      });

      final livingStore = DriftLivingArtifactStore(env.db);
      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(todayKey, boardId: '2'),
          kind: LivingArtifactKind.daily,
          dateKey: todayKey,
          title: '$todayKey · Discovery 日报',
          boardScope: BoardScope.only(const <String>['2']),
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              editions: <CatchupEdition>[
                CatchupEdition(
                  id: 'ed_nested',
                  fromMs: t1Ms,
                  toMs: t1Ms + 60000,
                  createdAtMs: t1Ms + 60000,
                  kind: 'brief',
                  candidateCount: 1,
                  brief: const CatchupBriefEdition(
                    pulse: '测试外层速览 [T1#1]',
                    leadStories: <BriefLeadStory>[
                      BriefLeadStory(
                        kicker: '测试',
                        headline: '外层日报头条',
                        tag: '实测',
                        prose: '点击进入外层速览 [T1#1]',
                        threadIds: <String>['t_outer_1'],
                        threadRefs: <String>['T1'],
                        picks: <BriefLeadPick>[
                          BriefLeadPick(
                            ref: 'T1',
                            threadId: 't_outer_1',
                            title: '外层日报来源帖',
                            boardId: '2',
                            label: '外层楼层',
                            jumpFloor: 1,
                            jumpPostId: 'pid_outer_1',
                          ),
                        ],
                      ),
                    ],
                    threadRefs: <String, BriefThreadRef>{
                      'T1': BriefThreadRef(
                        ref: 'T1',
                        threadId: 't_outer_1',
                        title: '外层日报来源帖',
                        boardId: '2',
                        postIdByFloor: <int, String>{1: 'pid_outer_1'},
                      ),
                    },
                  ),
                ),
              ],
            ),
          ),
          createdAtMs: t1Ms,
          updatedAtMs: t1Ms + 60000,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      ThreadSelection? opened;
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (s) => opened = s,
                onOpenSettings: () {},
                clock: () => now,
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      // Open outer peek sheet from lead pick (outer postId = pid_outer_1, replyCount = 18).
      final outerPick = find.byKey(const Key('brief_lead_pick_t_outer_1_1'));
      await tester.ensureVisible(outerPick);
      await tester.tap(outerPick);
      await _settle(tester);
      expect(opened, isNull);
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );

      // Tap standalone nested forum link card inside the outer peek sheet -> pushes in-place peek for t_nested_2!
      final nestedCard = find.text('内嵌真实目标帖').first;
      await tester.ensureVisible(nestedCard);
      await tester.tap(nestedCard);
      await _settle(tester);
      expect(find.text('内嵌帖实测内容'), findsOneWidget);
      // Promote nested peek -> MUST open t_nested_2 at pid_nested_9 with replyCount 42 (NOT pid_outer_1 / 0)!
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await _settle(tester);
      expect(opened?.threadId, 't_nested_2');
      expect(opened?.locator, const ContainingPost('pid_nested_9'));
      expect(opened?.replyCount, 42);
      expect(opened?.boardId, '6');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Dual-platform walkthrough: Hybrid VFS StepLedger (with canSkip tool action + Stop) renders cleanly across Compact 320px/1.5x & Expanded desktop in all 3 themes',
    (tester) async {
      const longTitle = '按需拉取冷门候选帖并核对当日的楼层与后续回复';
      const longDetail = '预注入 12 帖 · VFS 目录待命 30 帖，已读取主楼及当天讨论，剩余候选仅有标题';
      const liveLedger = AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        headline: '正在同步远端帖子正文',
        effortLabel: '均衡',
        elapsedMs: 4200,
        steps: <AiStepEntry>[
          AiStepEntry(
            id: 's1',
            phase: AiRunPhase.tooling,
            title: '同步版块最新帖子',
            detail: '候选 42 帖（追更 3）',
            status: AiStepStatus.done,
            toolName: 'forum_sync',
            durationMs: 620,
          ),
          AiStepEntry(
            id: 's2',
            phase: AiRunPhase.tooling,
            title: '预抓核心活跃帖正文',
            detail: longDetail,
            status: AiStepStatus.done,
            toolName: 'forum_sync',
            durationMs: 910,
          ),
          AiStepEntry(
            id: 's3',
            phase: AiRunPhase.tooling,
            title: longTitle,
            detail: 'forum_sync · fetch_thread(T15)',
            status: AiStepStatus.running,
            toolName: 'forum_sync',
            canSkip: true,
          ),
        ],
      );

      for (final theme in const <DejavuThemeTokens>[
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        for (final viewport in const <({Size size, double textScale})>[
          (size: Size(320, 760), textScale: 1.5),
          (size: Size(1280, 860), textScale: 1.0),
        ]) {
          String? skippedTool;
          var stopped = false;
          await tester.binding.setSurfaceSize(viewport.size);
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: viewport.size,
                textScaler: TextScaler.linear(viewport.textScale),
                disableAnimations: true,
              ),
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(theme),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: Column(
                      children: <Widget>[
                        DailyTodayView(
                          editions: const <CatchupEdition>[],
                          dismissedCardIds: const <String>{},
                          preOpenSeenUpToMs: 0,
                          localActiveCount: 5,
                          lastEditionToMs: null,
                          showCatchupBar: true,
                          running: true,
                          stageProgress: null,
                          stepLedger: liveLedger,
                          elapsedMs: 4200,
                          streamingEdition: null,
                          legacyEntries: const <TimelineDeltaEntry>[],
                          focusedCardId: null,
                          developerMode: false,
                          currentMaxFloorByTid: const <String, int>{},
                          invalidatedCardIds: const <String>{},
                          regeneratingCardIds: const <String>{},
                          boardLabel: (id) => id == '2' ? 'Discovery' : id,
                          onTriggerCatchup: () {},
                          onStopCatchup: () => stopped = true,
                          onSkipTool: (tool) => skippedTool = tool,
                          onDiscardPartialEdition: (_) {},
                          onJumpFloor: (_, _, _) {},
                          onOpenThread: (_, _, _) {},
                          onToggleDismiss: (_) {},
                        ),
                        const SizedBox(height: 16),
                        DailyRecapView(
                          dateKey: '2026-12-10',
                          recap: null,
                          localStats: const PastDayLocalStats(
                            footprints: <AgentDailyFootprintDetail>[],
                            afterActivityCount: 2,
                            sameBoardActiveCount: 15,
                          ),
                          running: true,
                          stageProgress: null,
                          stepLedger: liveLedger,
                          elapsedMs: 4200,
                          boardLabel: (id) => id == '2' ? 'Discovery' : id,
                          onGenerateRecap: () {},
                          onStopRecap: () => stopped = true,
                          onSkipTool: (tool) => skippedTool = tool,
                          onJumpThread: (_, _, _, _, _) {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          for (final id in [
            'daily_catchup_progress_card',
            'daily_recap_progress_card',
          ]) {
            final ledger = find.byKey(Key(id));
            expect(ledger, findsOneWidget);
            for (final text in [longTitle, longDetail]) {
              final paragraph = tester.renderObject<RenderParagraph>(
                find.descendant(of: ledger, matching: find.text(text)),
              );
              expect(paragraph.didExceedMaxLines, isFalse);
            }
          }
          // Verify `跳过` button is rendered for the `canSkip: true` running
          // VFS tool step and triggers `onSkipTool('forum_sync')`.
          final skipBtn = find.text('跳过');
          expect(skipBtn, findsAtLeastNWidgets(1));
          await tester.ensureVisible(skipBtn.first);
          await tester.tap(skipBtn.first);
          await tester.pump();
          expect(skippedTool, 'forum_sync');
          // Stop button triggers onStopCatchup cleanly.
          final stopBtn = find.text('停止').first;
          await tester.ensureVisible(stopBtn);
          await tester.tap(stopBtn);
          await tester.pump();
          expect(stopped, isTrue);
        }
      }
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Today slip opens Yesterday with a single scoped ledger and a background completion bookmark, per-day dismiss persistence, and Archive picker (desktop popover & compact sheet)',
    (tester) async {
      final env = await _setupEnv();
      addTearDown(() async {
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });

      final now = DateTime(2026, 12, 14, 9, 30);
      final todayKey = localDateKey(now);
      final yesterday = DateTime(now.year, now.month, now.day - 1, 20, 0);
      final yesterdayKey = localDateKey(yesterday);
      final twoDaysAgoKey = localDateKey(
        DateTime(now.year, now.month, now.day - 2, 12, 0),
      );
      final yestMs = yesterday.toUtc().millisecondsSinceEpoch;

      await env.db
          .into(env.db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_yest_slip',
              boardId: '2',
              title: '松下 S9 实拍两周体验',
              authorName: 'photo_fan',
              authorId: 'u_photo',
              createdDateMs: yestMs,
              replyCount: const Value<int>(38),
              viewCount: const Value<int>(210),
              lastPostAtMs: yestMs + 3600000,
              lastPosterName: 'replier',
              fetchedAtMs: yestMs,
            ),
          );
      await env.db
          .into(env.db.dailyReadLogTable)
          .insert(
            DailyReadLogTableCompanion.insert(
              siteId: '4d4y',
              dateKey: yesterdayKey,
              threadId: 't_yest_slip',
              firstOpenedAtMs: yestMs,
              lastOpenedAtMs: yestMs,
              lastReplyCountSeen: const Value<int>(19),
            ),
          );

      final llmCompleter = Completer<LlmResponse>();
      final controlledLlm = _ControllableRecapLlm(llmCompleter);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      Future<void> pumpHub(
        Size size, {
        double textScale = 1.0,
        DejavuThemeTokens theme = DejavuThemeTokens.xuanPaper,
        DateTime? clockNow,
      }) async {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
                disableAnimations: true,
              ),
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(theme).copyWith(
                  platform: size.shortestSide < 600
                      ? TargetPlatform.android
                      : TargetPlatform.linux,
                ),
                home: DejavuKeyboardShortcutsLayer(
                  onOpenCommandPalette: () {},
                  child: Scaffold(
                    body: IntelligenceHubPage(
                      onOpenThread: (_) {},
                      onOpenSettings: () {},
                      providerBuilder: (_) => controlledLlm,
                      clock: () => clockNow ?? now,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
      }

      // 1. Desktop (1280px): Today view shows Plan B dual tabs + Archive picker
      // and Plan A Yesterday ungenerated slip with zero-network stats.
      await pumpHub(const Size(1280, 820));
      expect(find.byKey(const Key('daily_date_nav_strip')), findsOneWidget);
      expect(find.text('今日追平'), findsOneWidget);
      expect(find.text('昨日回顾'), findsOneWidget);
      expect(find.byKey(const Key('daily_archive_picker_btn')), findsOneWidget);
      expect(find.byKey(const Key('daily_yesterday_slip')), findsOneWidget);
      expect(find.textContaining('昨天读了 1 帖，其中 1 帖在你走后有新回复'), findsOneWidget);
      expect(env.adapter.networkCalls, 0);

      // 2. Desktop Archive popover traps single-key shortcuts, closes on Esc,
      // and selects 2 days ago cleanly without nested-scroll clipping.
      container.read(activeNavTabProvider.notifier).set(1);
      await tester.tap(find.byKey(const Key('daily_archive_picker_btn')));
      await _settle(tester);
      expect(find.byKey(const Key('daily_archive_popover')), findsOneWidget);
      expect(IntelligenceHubPage.hasActiveArchivePopover, isTrue);
      // Single-key R must NOT fire while archive popover is open.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump(const Duration(milliseconds: 40));
      expect(env.adapter.networkCalls, 0);
      // Esc peels back the archive popover cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.byKey(const Key('daily_archive_popover')), findsNothing);
      expect(IntelligenceHubPage.hasActiveArchivePopover, isFalse);

      await tester.tap(find.byKey(const Key('daily_archive_picker_btn')));
      await _settle(tester);
      await tester.tap(find.byKey(Key('date_ruler_$twoDaysAgoKey')));
      await _settle(tester);
      expect(find.byKey(const Key('past_day_empty_state')), findsOneWidget);
      expect(find.text('12/12'), findsOneWidget);

      await tester.tap(find.byKey(Key('date_ruler_$todayKey')));
      await _settle(tester);
      expect(find.byKey(const Key('daily_yesterday_slip')), findsOneWidget);
      // 3. Open yesterday immediately. No duplicate sticky ledger on rotation.
      await tester.tap(
        find.byKey(const Key('daily_yesterday_slip_generate_btn')),
      );
      await tester.pump();
      expect(container.read(selectedHubDateProvider), yesterdayKey);
      final live = find.byKey(const Key('daily_recap_progress_card'));
      expect(live, findsOneWidget);
      expect(find.byType(DailyTodayView), findsNothing);
      expect(
        find.byKey(const Key('yesterday_tab_running_dot')),
        findsOneWidget,
      );

      Future<void> switchDate(String date) async {
        await tester.tap(find.byKey(Key('date_ruler_$date')));
        await tester.pump(const Duration(milliseconds: 100));
      }

      for (final size in const [
        Size(1280, 820),
        Size(360, 800),
        Size(800, 360),
        Size(320, 700),
      ]) {
        await pumpHub(
          size,
          textScale: size.width == 320 ? 1.5 : 1,
          theme: DejavuThemeTokens.xuanQi,
        );
        expect(tester.takeException(), isNull);
        expect(live, findsOneWidget);
        expect(find.byType(EditorialLiveStepLedger), findsOneWidget);
        expect(
          find.byKey(const Key('editorial_step_ledger_stop')).hitTestable(),
          findsOneWidget,
        );
        await switchDate(todayKey);
        expect(find.byType(EditorialLiveStepLedger), findsNothing);
        expect(find.byKey(const Key('daily_yesterday_slip')), findsNothing);
        expect(
          find.byKey(const Key('yesterday_tab_running_dot')),
          findsOneWidget,
        );
        await switchDate(yesterdayKey);
        expect(live, findsOneWidget);
      }
      await switchDate(todayKey);
      await pumpHub(const Size(1280, 820));

      // Complete the LLM call -> sealed bookmark appears on Today slip and opens Yesterday tab.
      llmCompleter.complete(
        const LlmResponse(
          text:
              '{"journal_title":"相机与质感的晚间漫游","journal_prose":"你昨晚深入读了松下 S9 体验贴。","day_line":"昨晚浏览了相机实拍讨论","read_updates":[],"missed":[],"tomorrow":[],"dream_proposals":[]}',
          usage: LlmUsage(promptTokens: 40, completionTokens: 30),
          finishReason: 'stop',
        ),
      );
      await _settle(tester);
      expect(
        find.byKey(const Key('daily_yesterday_slip_sealed')),
        findsOneWidget,
      );
      expect(find.textContaining('相机与质感的晚间漫游'), findsOneWidget);

      await tester.tap(find.byKey(const Key('daily_yesterday_slip_open_btn')));
      await _settle(tester);
      expect(
        find.byKey(Key('daily_recap_frozen_$yesterdayKey')),
        findsOneWidget,
      );

      expect(
        find.byKey(Key('daily_recap_ledger_$yesterdayKey')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('editorial_step_ledger_header')));
      await _settle(tester);
      expect(find.text('整理当日阅读足迹'), findsOneWidget);
      expect(find.text('整理同版块讨论'), findsOneWidget);

      // Returning to Today after reading sealed recap hides the one-shot bookmark.
      await tester.tap(find.byKey(Key('date_ruler_$todayKey')));
      await _settle(tester);
      expect(
        find.byKey(const Key('daily_yesterday_slip_sealed')),
        findsNothing,
      );
      expect(find.byKey(const Key('daily_yesterday_slip')), findsNothing);

      expect(find.byType(EditorialLiveStepLedger), findsNothing);

      // 4. Verify "dismiss for today" persists across page rebuilds (remount).
      // Clear yesterday's recap so the ungenerated slip appears again.
      final store = container.read(livingArtifactStoreProvider);
      await store.delete(
        '4d4y',
        LivingArtifact.dailyId(yesterdayKey, boardId: '2'),
      );
      await store.delete('4d4y', LivingArtifact.dailyId(yesterdayKey));
      // Dual-platform × 3-theme walkthrough (素宣 / 松烟 / 玄漆) on Mobile 320px×1.5x & Desktop 900px/1280px.
      for (final theme in DejavuThemeTokens.builtInThemes) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        await pumpHub(const Size(320, 700), textScale: 1.5, theme: theme);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('daily_yesterday_slip')), findsOneWidget);
        // Verify dismiss touch target >= 36dp and generate button does not clip.
        final dismissRect = tester.getRect(
          find.byKey(const Key('daily_yesterday_slip_dismiss_btn')),
        );
        expect(dismissRect.width, greaterThanOrEqualTo(36));
        expect(dismissRect.height, greaterThanOrEqualTo(36));

        // Compact Archive picker opens bottom sheet cleanly at 320px x 1.5x.
        await tester.tap(find.byKey(const Key('daily_archive_picker_btn')));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('往期日报与足迹'), findsOneWidget);
        Navigator.of(tester.element(find.text('往期日报与足迹'))).pop();
        await _settle(tester);
      }

      // Tap dismiss button -> hidden immediately and stays hidden after remount on both mobile & desktop.
      await tester.tap(
        find.byKey(const Key('daily_yesterday_slip_dismiss_btn')),
      );
      await _settle(tester);
      expect(find.byKey(const Key('daily_yesterday_slip')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      await pumpHub(const Size(1280, 820), theme: DejavuThemeTokens.songYan);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('daily_yesterday_slip')), findsNothing);
      // Yesterday tab remains reachable in Plan B eyebrow strip even after dismissing slip.
      expect(find.byKey(Key('date_ruler_$yesterdayKey')), findsOneWidget);

      // Next calendar day: yesterday's dismissal expires automatically and stale pref keys are pruned.
      final nextDay = DateTime(2026, 12, 15, 9, 30);
      final nextDayYesterdayKey = localDateKey(now); // 2026-12-14
      await env.db
          .into(env.db.dailyReadLogTable)
          .insert(
            DailyReadLogTableCompanion.insert(
              siteId: '4d4y',
              dateKey: nextDayYesterdayKey,
              threadId: 't_yest_slip',
              firstOpenedAtMs: now.toUtc().millisecondsSinceEpoch,
              lastOpenedAtMs: now.toUtc().millisecondsSinceEpoch,
              lastReplyCountSeen: const Value<int>(38),
            ),
          );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      container
          .read(selectedHubDateProvider.notifier)
          .set(localDateKey(nextDay));
      await pumpHub(
        const Size(900, 760),
        theme: DejavuThemeTokens.xuanQi,
        clockNow: nextDay,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('daily_yesterday_slip')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
    },
  );

  testWidgets(
    'Persisted trajectory ledgers expand/collapse for every Daily edition and Recap, compact running trajectory scrolls, and floor chip opens ThreadPeekSheet scrolled to focused floor',
    (tester) async {
      final env = await _setupEnv();
      addTearDown(() async {
        env.deps.scheduler.close();
        await tester.runAsync(env.db.close);
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });

      final now = DateTime(2026, 12, 14, 15, 30);
      final todayKey = localDateKey(now);
      final yesterdayKey = localDateKey(DateTime(2026, 12, 13));
      final fromMs = DateTime(
        2026,
        12,
        14,
        9,
        0,
      ).toUtc().millisecondsSinceEpoch;
      final toMs = DateTime(2026, 12, 14, 14, 0).toUtc().millisecondsSinceEpoch;
      final yestMs = DateTime(
        2026,
        12,
        13,
        21,
        0,
      ).toUtc().millisecondsSinceEpoch;

      // Seed a multi-floor thread whose #1 OP is tall so #3 is initially below fold.
      final longOpBody = List<String>.filled(
        18,
        '主楼长文段落，用来把后续楼层推到站内速览视口下方以验证点击楼层链接自动滚动定位。',
      ).join('\n\n');
      final posts = <Post>[
        Post(
          id: 'pid_scroll_1',
          authorId: 'u1',
          authorName: 'op_alice',
          rawHtml: longOpBody,
          postedAt: DateTime.fromMillisecondsSinceEpoch(fromMs, isUtc: true),
          sortKey: 1,
          floor: 1,
          content: Content(<Block>[
            TextBlock(<Inline>[TextRun(longOpBody)]),
          ]),
          contentHash: 'h_s1',
        ),
        Post(
          id: 'pid_scroll_2',
          authorId: 'u2',
          authorName: 'bob',
          rawHtml: '二楼过渡回复内容' * 30,
          postedAt: DateTime.fromMillisecondsSinceEpoch(
            fromMs + 60000,
            isUtc: true,
          ),
          sortKey: 2,
          floor: 2,
          content: Content(<Block>[
            TextBlock(<Inline>[TextRun('二楼过渡回复内容' * 30)]),
          ]),
          contentHash: 'h_s2',
        ),
        Post(
          id: 'pid_scroll_3',
          authorId: 'u3',
          authorName: 'target_carol',
          rawHtml: '三楼关键结论：定位楼层必须滚动到视口顶部可见。',
          postedAt: DateTime.fromMillisecondsSinceEpoch(
            fromMs + 120000,
            isUtc: true,
          ),
          sortKey: 3,
          floor: 3,
          content: Content(<Block>[
            TextBlock(<Inline>[const TextRun('三楼关键结论：定位楼层必须滚动到视口顶部可见。')]),
          ]),
          contentHash: 'h_s3',
        ),
      ];
      env.adapter.threadPages['t_scroll_floor'] = ThreadPage(
        threadId: 't_scroll_floor',
        title: '验证点击楼层滚动定位帖',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: posts,
      );
      await env.db
          .into(env.db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_scroll_floor',
              boardId: '2',
              title: '验证点击楼层滚动定位帖',
              authorName: 'op_alice',
              authorId: 'u1',
              createdDateMs: fromMs,
              replyCount: const Value<int>(3),
              viewCount: const Value<int>(100),
              lastPostAtMs: toMs,
              lastPosterName: 'target_carol',
              fetchedAtMs: toMs,
            ),
          );
      await env.db
          .into(env.db.dailyReadLogTable)
          .insert(
            DailyReadLogTableCompanion.insert(
              siteId: '4d4y',
              dateKey: yesterdayKey,
              threadId: 't_scroll_floor',
              firstOpenedAtMs: yestMs,
              lastOpenedAtMs: yestMs,
            ),
          );

      final editionSteps = <AiStepEntry>[
        const AiStepEntry(
          id: 'ed_s1',
          phase: AiRunPhase.tooling,
          title: '同步 Discovery 最新帖子',
          detail: '候选 8 帖（追更 1）',
          status: AiStepStatus.done,
          toolName: 'forum_sync',
          durationMs: 420,
        ),
        const AiStepEntry(
          id: 'ed_s2',
          phase: AiRunPhase.tooling,
          title: 'VFS 查阅核心楼层',
          detail: '核验 t_scroll_floor #3',
          status: AiStepStatus.done,
          toolName: 'sh',
          durationMs: 780,
        ),
      ];
      final recapSteps = <AiStepEntry>[
        const AiStepEntry(
          id: 'rc_s1',
          phase: AiRunPhase.tooling,
          title: '收集昨日足迹与同版讨论',
          detail: '深读 1 帖',
          status: AiStepStatus.done,
          durationMs: 310,
        ),
        const AiStepEntry(
          id: 'rc_s2',
          phase: AiRunPhase.streaming,
          title: '撰写昨日手账与结局',
          status: AiStepStatus.done,
          durationMs: 1290,
        ),
      ];

      final todayArtifact = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId(todayKey, boardId: '2'),
        kind: LivingArtifactKind.daily,
        dateKey: todayKey,
        title: '$todayKey · Discovery 日报',
        createdAtMs: fromMs,
        updatedAtMs: toMs,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            editions: <CatchupEdition>[
              CatchupEdition(
                id: 'ed_1',
                fromMs: fromMs,
                toMs: toMs,
                createdAtMs: toMs,
                kind: 'brief',
                steps: editionSteps,
                elapsedMs: 1200,
                auditSummary: '1 条头条 · 1.2s',
                brief: const CatchupBriefEdition(
                  pulse: '测试楼层定位 [T1#3]',
                  threadRefs: <String, BriefThreadRef>{
                    'T1': BriefThreadRef(
                      ref: 'T1',
                      threadId: 't_scroll_floor',
                      boardId: '2',
                      title: '验证点击楼层滚动定位帖',
                      postIdByFloor: <int, String>{
                        1: 'pid_scroll_1',
                        2: 'pid_scroll_2',
                        3: 'pid_scroll_3',
                      },
                    ),
                  },
                  leadStories: <BriefLeadStory>[
                    BriefLeadStory(
                      headline: '三楼定位验证',
                      kicker: '社区焦点',
                      tag: '实测',
                      threadRefs: <String>['T1'],
                      threadIds: <String>['t_scroll_floor'],
                      prose: '三楼提出了核心结论 [T1#3]。',
                      picks: <BriefLeadPick>[
                        BriefLeadPick(
                          ref: 'T1',
                          threadId: 't_scroll_floor',
                          boardId: '2',
                          title: '验证点击楼层滚动定位帖',
                          label: '三楼关键结论',
                          jumpFloor: 3,
                          jumpPostId: 'pid_scroll_3',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(env.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: env.prefs,
              initialSecretStore: env.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final store = container.read(livingArtifactStoreProvider);
      await store.save(todayArtifact);

      final yesterdayArtifact = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId(yesterdayKey, boardId: '2'),
        kind: LivingArtifactKind.daily,
        dateKey: yesterdayKey,
        title: '$yesterdayKey · Discovery 日报',
        createdAtMs: yestMs,
        updatedAtMs: yestMs,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            recap: DayRecap(
              dayLine: '昨日手账一句话',
              journalTitle: '昨日复盘手账',
              journalProse: '昨天读了定位验证帖。',
              generatedAtMs: yestMs,
              steps: recapSteps,
              elapsedMs: 1600,
              auditSummary: '真结局 1 · 1.6s',
            ),
          ),
        ),
      );
      await store.save(yesterdayArtifact);
      container.read(selectedHubDateProvider.notifier).set(todayKey);
      container.read(selectedHubBoardIdProvider.notifier).set('2');

      await tester.binding.setSurfaceSize(const Size(900, 620));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: IntelligenceHubPage(
                clock: () => now,
                onOpenThread: (_) {},
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(tester.takeException(), isNull);

      // 1. Today's persisted edition trajectory is collapsed initially and expandable.
      final edLedger = find.byKey(const Key('catchup_edition_ledger_ed_1'));
      expect(edLedger, findsOneWidget);
      expect(find.text('VFS 查阅核心楼层'), findsNothing);
      await tester.tap(
        find.descendant(
          of: edLedger,
          matching: find.byKey(const Key('editorial_step_ledger_header')),
        ),
      );
      await _settle(tester);
      expect(find.text('VFS 查阅核心楼层'), findsOneWidget);

      // 2. Clicking floor link opens ThreadPeekSheet and scrolls to focused #3 floor.
      final desktopPick = find.byKey(
        const Key('brief_lead_pick_t_scroll_floor_3'),
      );
      // The expanded ledger can push the pick below a short desktop viewport.
      await tester.ensureVisible(desktopPick);
      await tester.pumpAndSettle();
      expect(desktopPick.hitTestable(), findsOneWidget);
      await tester.tap(desktopPick);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );
      final peekScrollFinder = find.byKey(const Key('thread_peek_scroll_view'));
      expect(peekScrollFinder, findsOneWidget);
      final peekScroll = tester.widget<SingleChildScrollView>(peekScrollFinder);
      expect(peekScroll.controller!.position.pixels, greaterThan(0));
      final focusRect = tester.getRect(find.text('定位楼层'));
      final scrollRect = tester.getRect(peekScrollFinder);
      expect(focusRect.top, greaterThanOrEqualTo(scrollRect.top - 2));
      expect(focusRect.bottom, lessThanOrEqualTo(scrollRect.bottom + 2));
      await tester.tap(find.byKey(const Key('thread_peek_close_btn')));
      await _settle(tester);

      // 3. Yesterday's frozen Recap persisted trajectory is collapsed initially and expandable.
      await tester.tap(find.byKey(Key('date_ruler_$yesterdayKey')));
      await _settle(tester);
      final recapLedger = find.byKey(Key('daily_recap_ledger_$yesterdayKey'));
      expect(recapLedger, findsOneWidget);
      expect(find.text('撰写昨日手账与结局'), findsNothing);
      await tester.tap(
        find.descendant(
          of: recapLedger,
          matching: find.byKey(const Key('editorial_step_ledger_header')),
        ),
      );
      await _settle(tester);
      expect(find.text('撰写昨日手账与结局'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 4. Mobile compact (360×640, 1.5x text scale) walkthrough:
      //    - Running compact sticky trajectory with 10 steps scrolls without overflow.
      //    - Clicking floor link with null jumpPostId resolves targetFloor (#3) in mobile
      //      DraggableScrollableSheet and scrolls to the focused floor.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      // Seed an edition with a missing jumpPostId to verify targetFloor fallback + mobile scroll.
      final mobileTodayArtifact = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId(todayKey, boardId: '2'),
        kind: LivingArtifactKind.daily,
        dateKey: todayKey,
        title: '$todayKey · Discovery 日报',
        createdAtMs: fromMs,
        updatedAtMs: toMs,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            editions: <CatchupEdition>[
              CatchupEdition(
                id: 'ed_older',
                fromMs: fromMs - 3600000,
                toMs: fromMs,
                createdAtMs: fromMs,
                kind: 'brief',
                steps: editionSteps,
                elapsedMs: 950,
                auditSummary: '早期期 · 0.9s',
                brief: const CatchupBriefEdition(pulse: '早盘简报气象'),
              ),
              CatchupEdition(
                id: 'ed_1',
                fromMs: fromMs,
                toMs: toMs,
                createdAtMs: toMs,
                kind: 'brief',
                steps: editionSteps,
                elapsedMs: 1200,
                auditSummary: '1 条头条 · 1.2s',
                brief: const CatchupBriefEdition(
                  pulse: '移动速览定位验证',
                  threadRefs: <String, BriefThreadRef>{
                    'T1': BriefThreadRef(
                      ref: 'T1',
                      threadId: 't_scroll_floor',
                      boardId: '2',
                      title: '验证点击楼层滚动定位帖',
                    ),
                  },
                  leadStories: <BriefLeadStory>[
                    BriefLeadStory(
                      headline: '无 postId 楼层定位验证',
                      kicker: '社区焦点',
                      tag: '实测',
                      threadRefs: <String>['T1'],
                      threadIds: <String>['t_scroll_floor'],
                      prose: '三楼提出了核心结论 [T1#3]。',
                      picks: <BriefLeadPick>[
                        BriefLeadPick(
                          ref: 'T1',
                          threadId: 't_scroll_floor',
                          boardId: '2',
                          title: '验证点击楼层滚动定位帖',
                          label: '三楼关键结论',
                          jumpFloor: 3,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await store.save(mobileTodayArtifact);

      // Inject a live 10-step running task into the orchestrator to verify
      // compact sticky catchup bar scrolling at 320×568 @ 1.5x across themes.
      final liveTaskId = AiTaskOrchestrator.dailyKey(todayKey, boardId: '2');
      final longLiveSteps = <AiStepEntry>[
        for (var i = 1; i <= 10; i++)
          AiStepEntry(
            id: 'live_s_$i',
            phase: AiRunPhase.tooling,
            title: '实时步骤 $i · VFS 检索与交叉核验',
            detail: 'sh cat /threads/t_$i/posts.md',
            status: i == 10 ? AiStepStatus.running : AiStepStatus.done,
            toolName: i.isEven ? 'sh' : 'sql',
            durationMs: i == 10 ? null : 240 + i * 30,
          ),
      ];
      container.read(selectedHubDateProvider.notifier).set(todayKey);
      container.read(selectedHubBoardIdProvider.notifier).set('2');

      for (final theme in DejavuThemeTokens.builtInThemes) {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(theme),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: DailyTodayView(
                      editions: mobileTodayArtifact.payload.catchup!.editions,
                      dismissedCardIds: const <String>{},
                      preOpenSeenUpToMs: 0,
                      localActiveCount: 0,
                      lastEditionToMs: toMs,
                      showCatchupBar: true,
                      running: true,
                      stageProgress: null,
                      stepLedger: AiStepLedgerSnapshot(
                        phase: AiRunPhase.tooling,
                        headline: '实时步骤 10 · VFS 检索与交叉核验',
                        steps: longLiveSteps,
                        elapsedMs: 4200,
                      ),
                      elapsedMs: 4200,
                      streamingEdition: null,
                      legacyEntries: const <TimelineDeltaEntry>[],
                      focusedCardId: null,
                      developerMode: false,
                      currentMaxFloorByTid: const <String, int>{},
                      invalidatedCardIds: const <String>{},
                      regeneratingCardIds: const <String>{},
                      boardLabel: (id) => id == '2' ? 'Discovery' : id,
                      onTriggerCatchup: () {},
                      onStopCatchup: () {},
                      onDiscardPartialEdition: (_) {},
                      onJumpFloor: (_, _, _) {},
                      onOpenThread: (_, _, _) {},
                      onToggleDismiss: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
        final liveScrollFinder = find.byKey(
          const Key('editorial_step_ledger_scroll'),
        );
        expect(liveScrollFinder, findsOneWidget);
        final liveScroll = tester.widget<SingleChildScrollView>(
          liveScrollFinder,
        );
        expect(liveScroll.controller!.position.maxScrollExtent, greaterThan(0));
        if (theme == DejavuThemeTokens.builtInThemes.first) {
          // Auto-scrolled to bottom on first mount when running with multi-steps.
          expect(
            liveScroll.controller!.position.pixels,
            closeTo(liveScroll.controller!.position.maxScrollExtent, 2.0),
          );
        }
        // User can scroll back up to inspect earlier steps (and theme rebuild
        // respects their manual scroll position without snatching back).
        final beforeDrag = liveScroll.controller!.position.pixels;
        await tester.drag(liveScrollFinder, const Offset(0, 140));
        await tester.pump();
        expect(liveScroll.controller!.position.pixels, lessThan(beforeDrag));
        expect(tester.takeException(), isNull);
      }

      // Mobile IntelligenceHubPage walkthrough (390×700):
      // 1) Older collapsed edition expands and exposes its own persisted trajectory ledger.
      // 2) Floor pick WITHOUT jumpPostId opens mobile DraggableScrollableSheet and scrolls to #3.
      // 3) Entering full thread promotes resolved ContainingPost('pid_scroll_3').
      ThreadSelection? promotedFromMobile;
      await tester.binding.setSurfaceSize(const Size(390, 700));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 700),
              disableAnimations: true,
            ),
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.songYan,
              ),
              home: Scaffold(
                body: IntelligenceHubPage(
                  clock: () => now,
                  onOpenThread: (sel) => promotedFromMobile = sel,
                  onOpenSettings: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(tester.takeException(), isNull);
      // Verify liveTaskId unused warning avoided.
      expect(liveTaskId, isNotEmpty);

      // Expand collapsed older edition and expand its persisted trajectory ledger.
      final expandOlder = find.byKey(
        const Key('catchup_edition_expand_ed_older'),
      );
      await tester.ensureVisible(expandOlder);
      await tester.tap(expandOlder);
      await _settle(tester);
      final olderLedger = find.byKey(
        const Key('catchup_edition_ledger_ed_older'),
      );
      expect(olderLedger, findsOneWidget);
      await tester.ensureVisible(olderLedger);
      await tester.tap(
        find.descendant(
          of: olderLedger,
          matching: find.byKey(const Key('editorial_step_ledger_header')),
        ),
      );
      await _settle(tester);
      expect(find.text('VFS 查阅核心楼层'), findsOneWidget);

      // Tap floor link (no jumpPostId, only jumpFloor=3) -> opens mobile peek sheet & scrolls to #3.
      final pickFinder = find.byKey(
        const Key('brief_lead_pick_t_scroll_floor_3'),
      );
      await tester.ensureVisible(pickFinder);
      await tester.tap(pickFinder);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final mobilePeekScroll = find.byKey(const Key('thread_peek_scroll_view'));
      expect(mobilePeekScroll, findsOneWidget);
      final mobileScrollWidget = tester.widget<SingleChildScrollView>(
        mobilePeekScroll,
      );
      expect(mobileScrollWidget.controller!.position.pixels, greaterThan(0));
      final mobileFocusRect = tester.getRect(find.text('定位楼层'));
      final mobileViewportRect = tester.getRect(mobilePeekScroll);
      expect(
        mobileFocusRect.top,
        greaterThanOrEqualTo(mobileViewportRect.top - 2),
      );
      expect(
        mobileFocusRect.bottom,
        lessThanOrEqualTo(mobileViewportRect.bottom + 2),
      );
      expect(find.text('完整阅读 →'), findsOneWidget);

      // Promote to full thread -> passes resolved ContainingPost('pid_scroll_3').
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await _settle(tester);
      expect(promotedFromMobile?.threadId, 't_scroll_floor');
      expect(promotedFromMobile?.locator, const ContainingPost('pid_scroll_3'));
      expect(promotedFromMobile?.spotlightOnEnter, isTrue);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
    },
  );
}

class _ControllableRecapLlm implements LlmProvider {
  _ControllableRecapLlm(this.completer);
  final Completer<LlmResponse> completer;

  @override
  String get id => 'controllable-recap';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => completer.future;

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    final res = await chat(messages, opts: opts, cancelToken: cancelToken);
    yield LlmChunk(
      text: res.text,
      usage: res.usage,
      finishReason: res.finishReason,
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-test'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  void close() {}
}
