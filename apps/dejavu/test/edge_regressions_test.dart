import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/ai_studio/daily_today_view.dart';
import 'package:dejavu/features/ai_studio/thread_summary_panel.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/settings/settings_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EdgeStubAdapter implements ForumAdapter {
  _EdgeStubAdapter();

  final StreamController<SessionState> sessionCtrl =
      StreamController<SessionState>.broadcast();
  bool throwNetworkOnList = false;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => sessionCtrl.stream;
  @override
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '1',
    username: request.username,
    restoredAt: DateTime.utc(2026, 11, 27),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 11, 27),
  );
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
    if (throwNetworkOnList) {
      throw const NetworkException('offline');
    }
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: <ThreadSummary>[
        ThreadSummary(
          id: 'edge_1',
          boardId: boardId,
          title: '离线缓存可用性与双栏实时同步测试帖',
          authorName: 'ExtraordinarilyLongForumMemberNameForTesting',
          authorId: '77',
          createdDate: DateTime.utc(2026, 11, 27),
          replyCount: 12,
          viewCount: 300,
          lastPostAt: DateTime.utc(2026, 11, 27, 10, 0),
          lastPosterName: 'AnotherVeryLongPosterName',
        ),
      ],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => ThreadPage(
    threadId: threadId,
    boardId: '2',
    title: '极端 320px 与 1.5x 字号缩放压测长标题帖',
    page: 1,
    totalPages: 3,
    posts: <Post>[
      Post(
        id: 'ep1',
        sortKey: 1,
        floor: 1,
        authorName: 'ExtraordinarilyLongAuthorNameWithoutSpaces',
        authorId: '77',
        postedAt: DateTime.utc(2026, 11, 27, 8, 0),
        clientTag: '来自 4D4Y Linux Desktop 客户端',
        rawHtml: '<p>edge</p>',
        contentHash: 'h1',
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('正文内容在窄屏与大字号下应平滑换行无溢出。')]),
          const EmbedBlock(
            kind: EmbedKind.video,
            platform: VideoPlatform.youtube,
            url: 'https://youtu.be/dQw4w9WgXcQ',
            mediaId: 'dQw4w9WgXcQ',
            title: 'Very Long Video Title For Narrow Screen Stress Testing',
          ),
          const FallbackBlock(source: 'table', text: '复杂表格降级内容'),
        ]),
      ),
      Post(
        id: 'ep2',
        sortKey: 2,
        floor: 2,
        authorName: 'mod',
        authorId: '78',
        postedAt: DateTime.utc(2026, 11, 27, 9, 0),
        rawHtml: '',
        contentHash: 'h2',
        isDeleted: true,
        content: Content(const <Block>[]),
      ),
    ],
  );

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() => sessionCtrl.close();
}

Future<AppDependencies> _makeDeps(
  _EdgeStubAdapter adapter,
  Directory tmp,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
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
  return AppDependencies(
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
    secretStore: MemorySecretStore(),
    supportDirPath: tmp.path,
  );
}

void main() {
  testWidgets(
    'BA-3 paper switch, both counts and both tracks fit 320dp at 1.5x in every theme',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const edition = CatchupEdition(
        id: 'ba3',
        fromMs: 1,
        toMs: 2,
        createdAtMs: 3,
        kind: 'brief',
        newThreadCount: 1,
        repliedThreadCount: 1,
        runId: 'run',
        brief: CatchupBriefEdition(
          pulse: '午间',
          isDelta: true,
          freshThreads: [
            BriefFreshThreadItem(
              ref: 'T1',
              threadId: '101',
              boardId: '2',
              title: '窄屏长标题阅读体验和工具使用心得',
              tag: '工具',
              gist: '主楼有工具的安装教程 [T1#1]',
            ),
          ],
          quickScan: [
            BriefQuickScanItem(
              ref: 'T2',
              threadId: '100',
              boardId: '2',
              title: '旧讨论的工具版本和兼容性问题',
              tag: '讨论',
              oneLiner: '版本更新了 [T2#3] [T2#4]',
              jumpFloor: 3,
            ),
          ],
          threadRefs: {
            'T1': BriefThreadRef(
              ref: 'T1',
              threadId: '101',
              boardId: '2',
              title: '窄屏长标题阅读体验和工具使用心得',
              isNewInWindow: true,
              totalReplies: 0,
            ),
            'T2': BriefThreadRef(
              ref: 'T2',
              threadId: '100',
              boardId: '2',
              title: '旧讨论的工具版本和兼容性问题',
              createdDateKey: '2026-12-16',
              totalReplies: 2345,
              windowReplies: 30,
              readCursorFloor: 12,
            ),
          },
        ),
      );
      for (final theme in DejavuThemeTokens.builtInThemes) {
        int? floor;
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(theme),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: DailyTodayView(
                    key: ValueKey(theme),
                    editions: const [edition],
                    dismissedCardIds: const {},
                    preOpenSeenUpToMs: 1,
                    localActiveCount: 18,
                    localNewCount: 10,
                    lastEditionToMs: 1,
                    showCatchupBar: true,
                    running: false,
                    stageProgress: null,
                    streamingEdition: null,
                    legacyEntries: const [],
                    focusedCardId: null,
                    developerMode: true,
                    onInspectRunId: (_) {},
                    currentMaxFloorByTid: const {},
                    invalidatedCardIds: const {},
                    regeneratingCardIds: const {},
                    boardLabel: (id) => id,
                    onTriggerCatchup: () {},
                    onStopCatchup: () {},
                    onDiscardPartialEdition: (_) {},
                    onJumpFloor: (_, _, _) {},
                    onOpenThread: (_, _, _) {},
                    onToggleDismiss: (_) {},
                    onOpenThreadFloor: (_, _, _, n, _) => floor = n,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining(
            '上次追平 · 本地已知\n10 篇新发表 · 8 帖有新回复',
            findRichText: true,
          ),
          findsOneWidget,
        );
        expect(find.text('0 回'), findsOneWidget);
        final title = find.textContaining('旧讨论的工具版本和兼容性问题');
        final summary = find.textContaining('版本更新了');
        expect(title, findsOneWidget);
        expect(
          tester.widget<Text>(title).style,
          tester.widget<Text>(find.textContaining('窄屏长标题阅读体验')).style,
        );
        expect(
          tester.getBottomLeft(title).dy,
          lessThan(tester.getTopLeft(summary).dy),
        );
        expect(
          tester.getBottomLeft(summary).dy,
          lessThan(tester.getTopLeft(find.text('2026-12-16')).dy),
        );
        expect(find.text('+30 回'), findsOneWidget);
        await tester.ensureVisible(title);
        await tester.tap(title);
        expect(floor, 3);
        final citation = find.byWidgetPredicate(
          (w) => w is AiCitationChip && w.code == '#4',
        );
        await tester.ensureVisible(citation);
        await tester.tap(citation);
        expect(floor, 4);
        await tester.ensureVisible(find.text('窗内全貌'));
        final left = tester.getRect(find.byKey(const Key('daily_editor_ba3')));
        final right = tester.getRect(
          find.byKey(const Key('daily_catalog_ba3')),
        );
        expect(left.width, right.width);
        expect(left.height, right.height);
        expect(right.height, greaterThanOrEqualTo(44));
        await tester.tap(find.text('窗内全貌'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('+30 回'), findsOneWidget);
        final fresh = find.byKey(const Key('window_thread_101'));
        await tester.ensureVisible(fresh);
        await tester.tap(fresh);
        expect(floor, 1);
        expect(find.text('共 0 回'), findsNothing);
        expect(find.text('按发帖时间倒序'), findsOneWidget);
        expect(find.text('按增量降序'), findsOneWidget);
        Future<void> choose(String text) async {
          final target = find.text(text);
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        final hide = find.byKey(const Key('daily_hide_featured'));
        await tester.ensureVisible(hide);
        await tester.tap(hide);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(fresh, findsNothing);
        expect(find.text('此分类下的帖子都已入选简报'), findsOneWidget);
        await choose('显示已入选');
        expect(fresh, findsOneWidget);
        await choose('✦ 总编简报');
      }
    },
  );

  testWidgets(
    '320px + 1.5x text scale produces zero overflow across Reader, Intelligence Hub, and Settings',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_edge_320_');
      final adapter = _EdgeStubAdapter();
      final deps = await _makeDeps(adapter, tmp);
      addTearDown(() async {
        deps.scheduler.close();
        await adapter.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      await tester.binding.setSurfaceSize(const Size(320, 720));

      Widget wrap(Widget child) {
        return ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(body: child),
            ),
          ),
        );
      }

      // 1. Reader at 320px / 1.5x
      await tester.pumpWidget(
        wrap(
          ThreadReaderPane(
            selection: const ThreadSelection(
              threadId: 'edge_1',
              locator: PageNumber(1),
              initialTitle: '极端 320px 与 1.5x 字号缩放压测长标题帖',
              boardId: '2',
            ),
            isWide: false,
            onBack: () {},
            onOpenAiSummary: () {},
            imageWidgetBuilder: (ctx, b, w, h) => SizedBox(width: w, height: h),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('复杂表格降级内容'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('复杂表格降级内容'), findsOneWidget);

      // 2. Daily Catchup Hub at 320px / 1.5x (zero overflow, no legacy dossier/composer)
      await tester.pumpWidget(
        wrap(IntelligenceHubPage(onOpenThread: (_) {}, onOpenSettings: () {})),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('hub_tab_dossiers')), findsNothing);
      expect(find.byKey(const Key('hub_masthead_title')), findsOneWidget);
      expect(find.byKey(const Key('hub_goto_ai_search_btn')), findsOneWidget);
      expect(find.byKey(const Key('daily_catchup_bar')), findsOneWidget);
      expect(
        find.byKey(const Key('daily_catchup_trigger_btn')),
        findsOneWidget,
      );
      expect(find.text('联网'), findsNothing);
      expect(find.text('联网关'), findsNothing);
      expect(tester.takeException(), isNull);
      // Cached summary header with effort selector + refresh button at 320dp + 1.5x -> zero overflow.
      await deps.summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 'edge_1',
          coveredUntilSortKey: 1,
          coveredPostCount: 1,
          summaryMd: '## 窄屏缓存摘要\n- 正常换行无溢出',
          postIdsBySequence: const <int, String>{1: 'ep1'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      );
      await tester.pumpWidget(
        wrap(
          ThreadSummaryPanel(
            selection: const ThreadSelection(
              threadId: 'edge_1',
              locator: PageNumber(1),
              boardId: '2',
            ),
            onLocatePost: (_) {},
            onOpenSettings: () {},
            onClose: () {},
            providerBuilder: (_) => null,
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai_summary_header_effort_selector')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ai_summary_refresh')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await deps.summaryStore.delete('4d4y', 'edge_1');

      // A partially open mobile sheet leaves less height for the summary body.
      await tester.pumpWidget(
        wrap(
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 390,
              child: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 'edge_1',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                onLocatePost: (_) {},
                onOpenSettings: () {},
                providerBuilder: (_) => null,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      final generate = find.text('开始 AI 总结');
      await tester.ensureVisible(generate);
      await tester.pumpAndSettle();
      expect(generate.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      // No-key C1-B split button & spec badge at 320dp + 1.5x text scale: zero overflow.
      await tester.pumpWidget(
        wrap(
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 410,
              child: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 'edge_1',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                onLocatePost: (_) {},
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      final splitBtn = find.byKey(const Key('external_summary_split_button'));
      await tester.ensureVisible(splitBtn);
      await tester.pumpAndSettle();
      expect(splitBtn.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch to Q&A at 320dp + 1.5x with soft keyboard viewInsets active:
      // verify two-row composer & followups hide with zero overflow.
      await DriftThreadQaStore(deps.database).save(
        StoredThreadQaSession(
          siteId: '4d4y',
          threadId: 'edge_1',
          model: 'gpt-6.1-terra',
          promptHash: 'test-hash',
          turns: const <ThreadQaTurn>[
            ThreadQaTurn(question: '窄屏大字号追问测试', answer: '窄屏大字号下回复保持清晰可读。'),
          ],
          suggestedFollowups: const <String>['后续追问一？', '后续追问二？'],
          postIdsBySequence: const <int, String>{1: 'ep1'},
          coveredUntilSortKey: 1,
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
        previousUpdate: null,
      );
      await tester.pumpWidget(
        wrap(
          ThreadSummaryPanel(
            selection: const ThreadSelection(
              threadId: 'edge_1',
              locator: PageNumber(1),
              boardId: '2',
            ),
            initialTab: AiStudioTab.qa,
            onLocatePost: (_) {},
            onOpenSettings: () {},
            providerBuilder: (_) => null,
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('qa_followups_strip')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_input')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_effort_selector')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_send')), findsOneWidget);
      expect(find.text('联网'), findsNothing);
      expect(find.text('联网关'), findsNothing);
      expect(tester.takeException(), isNull);

      // Also verify Q&A split send button + focused floor pill coexist at 320dp + 1.5x with zero overflow.
      await tester.pumpWidget(
        wrap(
          ThreadSummaryPanel(
            key: const Key('edge_qa_focused_panel'),
            selection: const ThreadSelection(
              threadId: 'edge_1',
              locator: PageNumber(1),
              boardId: '2',
            ),
            initialTab: AiStudioTab.qa,
            initialFocusedPostId: 'ep1',
            initialFocusedFloor: 1,
            onLocatePost: (_) {},
            onOpenSettings: () {},
            providerBuilder: (_) => null,
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_qa_focused_floor_pill')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_effort_selector')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_send')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Simulate soft keyboard opening in 320dp + 1.5x viewport
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
                viewInsets: EdgeInsets.only(bottom: 240),
              ),
              child: Scaffold(
                body: ThreadSummaryPanel(
                  selection: const ThreadSelection(
                    threadId: 'edge_1',
                    locator: PageNumber(1),
                    boardId: '2',
                  ),
                  initialTab: AiStudioTab.qa,
                  onLocatePost: (_) {},
                  onOpenSettings: () {},
                  providerBuilder: (_) => null,
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('qa_followups_strip')), findsNothing);
      expect(
        find.byKey(const Key('ai_qa_input')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // 3. Settings at 320px / 1.5x
      await tester.pumpWidget(wrap(SettingsPage(onLoggedOut: () {})));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => deps.database.close());
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Offline refresh keeps cached feed + shows offline banner; SessionState.expired redirects once without losing read progress or AI summaries',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_edge_offline_');
      final adapter = _EdgeStubAdapter();
      final deps = await _makeDeps(adapter, tmp);
      addTearDown(() async {
        deps.scheduler.close();
        await adapter.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      // Seed cached list, read progress, and AI summary
      await deps.repository.refreshThreadList('2', page: 1);
      await deps.repository.saveReadProgress(
        threadId: 'edge_1',
        lastReadPostId: 'ep1',
        lastReadSortKey: 1,
      );
      await deps.summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 'edge_1',
          coveredUntilSortKey: 1,
          coveredPostCount: 1,
          summaryMd: '## 保留的摘要\n- 永不丢失',
          postIdsBySequence: const <int, String>{1: 'ep1'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 11, 27),
        ),
      );

      // Expire page one so opening the feed really does attempt revalidation.
      await deps.database.customStatement(
        'UPDATE board_list_page_cache SET fetched_at_ms = 1',
      );
      // Go offline and open Feed -> cached thread remains readable with offline banner!
      adapter.throwNetworkOnList = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: EditorialFeedPane(isWide: false, onOpenThread: (_) {}),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pump();
      expect(find.text('离线缓存可用性与双栏实时同步测试帖'), findsOneWidget);
      expect(find.textContaining('离线模式'), findsOneWidget);

      // Now mount full DejavuApp and fire duplicate SessionState.expired events
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      adapter.sessionCtrl.add(SessionState.expired);
      adapter.sessionCtrl.add(SessionState.expired);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('登录状态已过期'), findsOneWidget);

      // Verify read progress and AI summary are completely intact!
      final progress = await tester.runAsync(
        () => deps.repository.loadReadProgress('edge_1'),
      );
      final summary = await tester.runAsync(
        () => deps.summaryStore.load('4d4y', 'edge_1'),
      );
      expect(progress?.lastReadPostId, 'ep1');
      expect(summary?.summaryMd, contains('保留的摘要'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => deps.database.close());
    },
  );
}
