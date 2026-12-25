import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/board_directory.dart';
import 'package:dejavu/features/ai_studio/forum_intelligence_source.dart';
import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu/features/feed/feed_velocity.dart';
import 'package:dejavu/features/feed/feed_velocity_widgets.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'feed_gist_cases.dart';

class _FeedStubAdapter implements UserProfileAdapter {
  _FeedStubAdapter(this.handler, {this.memberItems = const []});

  TransferProgressCallback? progress;
  final List<UserThreadItem> memberItems;

  final Future<ThreadListPage> Function(
    String boardId,
    int page,
    ThreadListMode mode,
  )
  handler;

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
  }) {
    progress = onProgress;
    return handler(boardId, page, mode);
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<UserProfile> fetchUserProfile(String userId) =>
      throw UnimplementedError();
  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => UserThreadsPage(
    userId: userId,
    page: 1,
    totalPages: 1,
    totalCount: memberItems.length,
    items: memberItems,
  );
  @override
  Uri userProfileWebUri(String userId) =>
      Uri.parse('https://www.4d4y.com/forum/space.php?uid=$userId');
  @override
  Future<void> close() async {}
}

ThreadSummary _datedThread(String id, DateTime lastPostAt) => ThreadSummary(
  id: id,
  boardId: '2',
  title: '主题 $id',
  authorName: '作者',
  authorId: '42',
  createdDate: DateTime.utc(2025),
  replyCount: 2,
  viewCount: 10,
  lastPostAt: lastPostAt.toUtc(),
  lastPosterName: '末回人',
);

EditorialFeedRow _feedRow({
  String title = '短帖',
  String author = '发帖人',
  String lastPoster = '末回人',
  int count = 5,
  ThreadReadVisualState state = ThreadReadVisualState.neverRead,
  DateTime? createdDate,
  DateTime? now,
  bool selected = false,
  bool highlighted = false,
  bool image = false,
  bool attachment = false,
  StoredThreadGist? gist,
  bool showGist = false,
  VoidCallback? onGist,
  VoidCallback? stopGist,
  bool ai = false,
  bool digest = false,
  bool rated = false,
  ThreadTitleStyle? titleStyle,
  bool enableSwipeActions = false,
  String? category,
  TradeSignal? trade,
  VoidCallback? openThread,
  VoidCallback? openReplies,
  VoidCallback? openInBrowser,
}) {
  return EditorialFeedRow(
    thread: ThreadSummary(
      id: 's2',
      boardId: '2',
      title: title,
      authorName: author,
      authorId: '1',
      createdDate: createdDate ?? DateTime.utc(2024, 3, 5),
      replyCount: count,
      viewCount: 10,
      lastPostAt: DateTime(2024, 4, 11, 9).toUtc(),
      lastPosterName: lastPoster,
      hasImage: image,
      hasAttachment: attachment,
      isDigest: digest,
      isRated: rated,
      titleStyle: titleStyle,
      typeLabel: category,
      tradeSignal: trade,
    ),
    readState: state,
    now: now ?? DateTime(2026, 11, 26, 12),
    selected: selected,
    highlighted: highlighted,
    threadGist: gist,
    showGistInline: showGist,
    onGenerateGist: onGist,
    gistGenerating: stopGist != null,
    onStopGist: stopGist,
    hasAiSummary: ai,
    avatarCache: AvatarDiskCache(Directory.systemTemp),
    avatarUri: null,
    enableSwipeActions: enableSwipeActions,
    onOpenThread: openThread ?? () {},
    onOpenReplies: openReplies ?? () {},
    onPrefetchIntent: () {},
    onOpenInBrowser: openInBrowser,
    onQuickAiSummary: () {},
    onMarkRead: () {},
    onCopyLink: () {},
  );
}

Future<void> _pumpFeedRows(
  WidgetTester tester,
  List<EditorialFeedRow> rows, {
  double scale = 1,
  DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: DejavuThemeFactory.materialTheme(tokens),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Material(
          color: tokens.bgSurface,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 320, child: Column(children: rows)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _tooltipWithMessage(String message) => find.byWidgetPredicate(
  (widget) => widget is Tooltip && widget.message == message,
);

Finder _replyRail() => find.byWidgetPredicate(
  (widget) =>
      widget is Tooltip &&
      const {'跳到第一条新回复', '跳到最后一条回复', '查看首楼'}.contains(widget.message),
);

void main() {
  _gistCases();
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'discovered trade boards survive a restart and a third root participates in AI and footprints',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      BoardCatalog directory() => BoardCatalog(
        '4d4y',
        const [
          Board(id: '2', name: '讨论'),
          Board(id: '6', name: '买卖'),
          Board(id: 'photo', name: '摄影'),
        ],
        intelligenceBoardIds: const ['2', '6', 'photo'],
        bindings: const {
          TradeExtension.id: {'6'},
        },
      );
      final adapter = _FeedStubAdapter(
        (board, page, mode) async => ThreadListPage(
          boardId: board,
          page: page,
          totalPages: 1,
          subforums: [
            if (board == '6')
              const Board(
                id: 'child',
                name: '镜头交易',
                parentId: '6',
                isSubforum: true,
              ),
          ],
          threads: [
            ThreadSummary(
              id: 'thread-$board',
              boardId: board,
              title: '[出] 镜头 ¥4800 包邮',
              authorName: '作者',
              authorId: 'a',
              createdDate: DateTime.now(),
              replyCount: 3,
              viewCount: 9,
              lastPostAt: DateTime.now(),
              lastPosterName: 'a',
            ),
          ],
        ),
      );
      ForumRepository open() => ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        catalog: directory(),
      );
      final repo = open();
      await initializeBoardDirectory(repo, prefs);
      for (final id in ['6', 'child', 'photo']) {
        final page = await repo.refreshThreadList(id);
        await repo.markThreadRead(page.threads.single);
      }
      final reopened = open();
      await initializeBoardDirectory(reopened, prefs);
      final catalog = reopened.catalog;
      expect(catalog.label('child'), '镜头交易');
      expect(catalog.rootOf('child'), '6');
      final cached = await reopened.watchThreadList('child').first;
      expect(cached.threads.single.tradeSignal?.priceText, '¥4800');
      expect(
        (await reopened.watchThreadList('photo').first)
            .threads
            .single
            .tradeSignal,
        isNull,
      );
      final store = ProfileStatsStore(db, catalog: catalog);
      final member = await store.loadLocalUserIntersection('4d4y', 'a');
      expect(member.tradeThreadsByBoard, {'6': 1, 'child': 1});
      final insights = await store.loadReadingInsights('4d4y');
      expect(
        {
          for (final share in insights.boardShares)
            share.boardId: share.readCount,
        },
        {'6': 1, 'child': 1, 'photo': 1},
      );
      expect(
        (await store.loadFootprint(
          '4d4y',
          scope: BoardScope.only(['child']),
        )).single.threadId,
        'thread-child',
      );
      expect(
        (await store.loadFootprint(
          '4d4y',
          scope: BoardScope.only(['6', 'child']),
        )).map((item) => item.threadId),
        unorderedEquals(['thread-6', 'thread-child']),
      );
      expect((await store.loadFootprint('4d4y')).length, 3);
      expect(
        (await store.loadFootprint(
          '4d4y',
          scope: BoardScope.only(['photo']),
        )).single.threadId,
        'thread-photo',
      );
      expect(
        (await store.loadFootprint(
          '4d4y',
          scope: BoardScope.only(['6']),
        )).map((t) => t.boardId),
        ['6'],
      );
      expect(
        await store.loadFootprint('4d4y', scope: BoardScope.only(['absent'])),
        isEmpty,
      );
      final source = ForumIntelligenceSource(
        reopened,
        DriftSummaryStore(db),
        DriftHotRadarStore(db),
        () => BoardIntelligence(catalog, []),
      );
      expect(
        (await source.cachedCandidates()).map((t) => t.boardId),
        contains('photo'),
      );
      final steps = <String>[];
      final pool = await syncCandidates(
        source,
        LlmCancelToken(),
        seconds: 86400,
        historical: false,
        includeNew: false,
        report: (board, i, n) => steps.add('$board:$i/$n'),
      );
      expect(pool.map((t) => t.id), contains('thread-photo'));
      expect(steps, ['2:1/3', '6:2/3', 'photo:3/3']);
      expect(pool.map((t) => t.boardId), isNot(contains('child')));
      expect(
        (await source.cachedCandidates()).map((t) => t.boardId),
        isNot(contains('child')),
      );
    },
  );

  setUpAll(() async {
    final mono = FontLoader('DejavuMono');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      mono.addFont(rootBundle.load('assets/fonts/JetBrainsMono-$weight.ttf'));
    }
    await mono.load();
  });

  testWidgets(
    'all three activity icons fit in the fixed activity slot at 320px and 1.5x',
    (tester) async {
      for (final tokens in [
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.xuanQi,
      ]) {
        final baseline = _feedRow();
        final all = _feedRow(image: true, attachment: true, ai: true);
        await _pumpFeedRows(
          tester,
          [baseline, all],
          scale: 1.5,
          tokens: tokens,
        );
        final heights = tester.widgetList<EditorialFeedRow>(
          find.byType(EditorialFeedRow),
        );
        expect(heights, hasLength(2));
        expect(
          tester.getSize(find.byType(EditorialFeedRow).first),
          tester.getSize(find.byType(EditorialFeedRow).last),
        );
        expect(find.byTooltip('包含附件'), findsOneWidget);
        expect(find.byTooltip('包含附图'), findsOneWidget);
        expect(find.byTooltip('AI 已解析'), findsOneWidget);
        final row = find.byType(EditorialFeedRow).last;
        final avatar = find.descendant(
          of: row,
          matching: find.byType(MonogramAvatar),
        );
        final avatarBottom = tester.getBottomLeft(avatar).dy;
        for (final tooltip in ['包含附件', '包含附图', 'AI 已解析']) {
          expect(
            tester.getBottomLeft(find.byTooltip(tooltip)).dy,
            avatarBottom,
          );
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  test(
    'feed dates use local calendar days and a strictly descending cursor',
    () {
      final now = DateTime(2026, 11, 29, 12);
      final threads = [
        for (final (index, date) in [
          DateTime(2026, 11, 29, 0, 1),
          DateTime(2026, 11, 28, 23, 59),
          DateTime(2026, 11, 28),
          DateTime(2026, 11, 27, 15),
          DateTime(2026, 11, 28, 8),
          DateTime(2026, 11, 27, 9),
          DateTime(2026, 11, 23),
          DateTime(2025, 12, 31),
          DateTime(2025, 12, 30),
        ].indexed)
          _datedThread('$index', date),
      ];
      expect(bucketFeedDates(threads, now: now.toUtc()), {
        1: (
          day: DateTime(2026, 11, 28),
          label: '昨天',
          dateLabel: '11-28',
          eyebrow: 'YESTERDAY',
        ),
        3: (
          day: DateTime(2026, 11, 27),
          label: '11月27日 · 周五',
          dateLabel: null,
          eyebrow: 'FRI',
        ),
        6: (
          day: DateTime(2026, 11, 23),
          label: '11月23日 · 周一',
          dateLabel: null,
          eyebrow: 'MON',
        ),
        7: (
          day: DateTime(2025, 12, 31),
          label: '2025年12月31日 · 周三',
          dateLabel: null,
          eyebrow: '2025',
        ),
        8: (
          day: DateTime(2025, 12, 30),
          label: '2025年12月30日 · 周二',
          dateLabel: null,
          eyebrow: '2025',
        ),
      });
      for (final (now, previousDay) in [
        (DateTime(2026, 1, 1), DateTime(2025, 12, 31, 23, 59)),
        (DateTime(2026, 11, 2), DateTime(2026, 11, 1)),
      ]) {
        expect(
          bucketFeedDates([
            _datedThread('yesterday', previousDay),
          ], now: now)[0]?.label,
          '昨天',
        );
      }
    },
  );

  for (final tokens in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.xuanQi,
  ]) {
    testWidgets(
      'latest feed dates preserve seams and keyboard targets in ${tokens.brightness}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 740);
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = DejavuDatabase(NativeDatabase.memory());
        final scheduler = RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        final today = DateTime.now();
        final yesterday = DateTime(today.year, today.month, today.day - 1, 12);
        final archive = DateTime(today.year - 1, 12, 31, 12);
        final threads = [
          _datedThread('today', today),
          _datedThread('yesterday', yesterday),
          _datedThread('archive', archive),
        ];
        final adapter = _FeedStubAdapter(
          (board, page, mode) async => ThreadListPage(
            boardId: board,
            page: page,
            totalPages: 1,
            mode: mode,
            threads: threads,
          ),
          memberItems: [
            UserThreadItem(
              threadId: 'member-archive',
              title: '作者旧主题',
              boardId: '2',
              boardName: 'Discovery',
              authorId: '42',
              authorName: '作者',
              createdDate: archive.toUtc(),
              replyCount: 2,
              viewCount: 10,
              lastPostAt: archive.toUtc(),
              lastPosterName: '末回人',
            ),
          ],
        );
        final repo = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: scheduler,
        );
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
          avatarCache: AvatarDiskCache(Directory.systemTemp),
          prefs: prefs,
          secretStore: MemorySecretStore(),
        );
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
        );
        addTearDown(() {
          container.dispose();
          scheduler.close();
        });
        await repo.markThreadRead(threads.first);
        final opened = <String>[];
        Future<void> pumpPane({bool wide = false, MemberTopics? member}) async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(tokens),
                home: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.5),
                    disableAnimations: true,
                  ),
                  child: Scaffold(
                    body: DejavuKeyboardShortcutsLayer(
                      onOpenCommandPalette: () {},
                      child: EditorialFeedPane(
                        key: ValueKey(member?.userId),
                        isWide: wide,
                        memberTopics: member,
                        onOpenThread: (selection) =>
                            opened.add(selection.threadId),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Finder divider(DateTime date) => find.byKey(
          ValueKey('feed_date_divider_${date.year}-${date.month}-${date.day}'),
        );
        Finder row(String id) => find.byKey(ValueKey('feed_$id'));
        EditorialFeedRow postRow(String id) =>
            tester.widget<EditorialFeedRow>(row(id));
        BoxDecoration decoration(Finder widget) =>
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: widget,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        final dateHeaders = find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'feed_date_divider_',
              ),
        );
        final yesterdayHeader = divider(yesterday);

        await pumpPane();
        expect(dateHeaders, findsNWidgets(2));
        expect(divider(today), findsNothing);
        expect(divider(archive), findsOneWidget);
        expect(
          tester.getRect(yesterdayHeader).bottom,
          tester.getRect(row('yesterday')).top,
        );
        expect(
          tester.getRect(row('today')).bottom,
          tester.getRect(yesterdayHeader).top,
        );
        expect(postRow('today').showBottomBorder, isFalse);
        expect(decoration(row('today')).border, isNull);
        final yesterdayBox = decoration(yesterdayHeader);
        expect(
          (yesterdayBox.border! as Border).top.color,
          tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
        );
        final semantics = tester.widget<Semantics>(
          find.descendant(
            of: yesterdayHeader,
            matching: find.byType(Semantics),
          ),
        );
        expect(semantics.properties.header, isTrue);
        expect(semantics.properties.label, startsWith('昨天，'));
        final surface = Color.alphaBlend(yesterdayBox.color!, tokens.bgSurface);
        if (tokens.isDark) {
          expect(
            surface.computeLuminance(),
            greaterThan(tokens.bgSubtle.computeLuminance()),
          );
          final primaryLabel = tester.widget<Text>(
            find.descendant(of: yesterdayHeader, matching: find.text('昨天')),
          );
          expect(primaryLabel.style!.color, tokens.inkPrimary);
        }
        for (final label in tester.widgetList<Text>(
          find.descendant(of: yesterdayHeader, matching: find.byType(Text)),
        )) {
          expect(
            contrastRatio(label.style!.color!, surface),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            tester
                .getRect(
                  find.descendant(
                    of: yesterdayHeader,
                    matching: find.text(label.data!),
                  ),
                )
                .right,
            lessThanOrEqualTo(320),
          );
        }
        expect(tester.takeException(), isNull);

        container.read(unreadOnlyProvider.notifier).set(true);
        await tester.pumpAndSettle();
        expect(row('today'), findsNothing);
        expect(
          (decoration(yesterdayHeader).border! as Border).top,
          BorderSide.none,
        );
        container.read(unreadOnlyProvider.notifier).set(false);
        tester.view.physicalSize = const Size(800, 740);
        await pumpPane(wide: true);

        for (final key in [LogicalKeyboardKey.keyJ, LogicalKeyboardKey.keyJ]) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }
        expect(postRow('yesterday').highlighted, isTrue);
        expect(opened, ['today', 'yesterday']);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.pumpAndSettle();
        expect(postRow('today').highlighted, isTrue);
        expect(opened, ['today', 'yesterday', 'yesterday', 'today']);

        for (final label in ['热门', '精华']) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(row('yesterday'), findsOneWidget);
          expect(dateHeaders, findsNothing);
          expect(postRow('today').showBottomBorder, isTrue);
        }
        await tester.tap(find.text('最新'));
        await tester.pumpAndSettle();
        expect(yesterdayHeader, findsOneWidget);
        await pumpPane(
          wide: true,
          member: (userId: '42', username: '作者', searchPath: null),
        );
        expect(row('member-archive'), findsOneWidget);
        expect(dateHeaders, findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(db.close);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  }

  test(
    'formatCreatedDate never shows 00:00 and formatLastPostTime formats local dates',
    () {
      final now = DateTime(2026, 11, 26, 15, 30);
      expect(formatCreatedDate(DateTime.utc(2026, 11, 26), now: now), '11-26');
      expect(
        formatCreatedDate(DateTime.utc(2024, 3, 5), now: now),
        '2024-03-05',
      );
      expect(
        formatLastPostTime(DateTime(2026, 11, 26, 9, 5).toUtc(), now: now),
        '09:05',
      );
    },
  );

  test(
    'compact creation dates use five characters and preserve the forum day',
    () {
      final now = DateTime(2026, 11, 27);
      for (final (date, expected) in [
        (DateTime.utc(2026, 1, 2), '01-02'),
        (DateTime.utc(2024, 3, 5), '24/03'),
        (DateTime.utc(2003, 12, 31), '03/12'),
      ]) {
        final result = formatCompactCreatedDate(date, now: now);
        expect(result, expected);
        expect(result, isNot(contains('00:00')));
      }
      expect(
        formatLastPostTime(DateTime(2024, 3, 5, 12).toUtc(), now: now),
        '03-05',
      );
    },
  );

  testWidgets(
    'all read states keep the same headline origin and title hierarchy',
    (tester) async {
      const longTitle = '一段很长的标题用来比较两行文字的起笔位置';
      for (final scale in [1.0, 1.5]) {
        await _pumpFeedRows(tester, [
          _feedRow(title: longTitle),
          _feedRow(
            title: '带分类的标题',
            category: '随笔',
            state: ThreadReadVisualState.hasNewReplies,
          ),
          _feedRow(title: '已读标题', state: ThreadReadVisualState.caughtUp),
        ], scale: scale);
        final title = find.text(longTitle);
        final origin = tester.getTopLeft(title);
        final tagged = find.textContaining('带分类的标题');
        final caughtUp = find.text('已读标题');
        expect(tester.getTopLeft(tagged).dx, origin.dx);
        final prefix = tester
            .renderObject<RenderParagraph>(tagged)
            .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 1),
            )
            .single;
        expect(prefix.left, closeTo(0, 0.5));
        expect(tester.getTopLeft(caughtUp).dx, origin.dx);
        final paragraph = tester.renderObject<RenderParagraph>(title);
        final boxes = paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: longTitle.length),
        );
        final secondLine = boxes.firstWhere((box) => box.top > boxes.first.top);
        expect(secondLine.left, closeTo(boxes.first.left, 0.01));
        final tokens = DejavuThemeTokens.xuanPaper;
        for (final (headline, weight, color) in [
          (title, FontWeight.w600, tokens.inkPrimary),
          (tagged, FontWeight.w500, tokens.inkPrimary),
          (caughtUp, FontWeight.w400, tokens.inkSecondary),
        ]) {
          final style = tester.widget<Text>(headline).style!;
          expect(style.fontWeight, weight);
          expect(style.color, color);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'read-state labels are announced once with separate tap actions',
    (tester) async {
      var threadOpens = 0;
      var replyOpens = 0;
      await _pumpFeedRows(tester, [
        _feedRow(title: '初见主题', openThread: () => threadOpens++),
        _feedRow(
          title: '再次访问',
          state: ThreadReadVisualState.hasNewReplies,
          openThread: () => threadOpens++,
          count: 25,
          openReplies: () => replyOpens++,
        ),
        _feedRow(title: '追平主题', state: ThreadReadVisualState.caughtUp),
        _feedRow(
          title: '无回复主题',
          count: 0,
          state: ThreadReadVisualState.caughtUp,
        ),
      ]);

      final unread = find.semantics.byLabel(RegExp('未读帖子'));
      final newReplies = find.semantics.byLabel(RegExp('有新回复'));
      expect(unread, findsOne);
      expect(newReplies, findsOne);
      final unreadLabel = unread.evaluate().single.label;
      final newRepliesLabel = newReplies.evaluate().single.label;
      expect('初见主题'.allMatches(unreadLabel), hasLength(1));
      expect('发帖日期：2024-03-05'.allMatches(unreadLabel), hasLength(1));
      expect('再次访问'.allMatches(newRepliesLabel), hasLength(1));
      final latestReply = find.semantics.byLabel(
        RegExp(r'跳到第一条新回复[\s\S]*\b25\b[\s\S]*末回时间：04-11'),
      );
      expect(latestReply, findsOne);
      expect(find.semantics.byLabel(RegExp('跳到最后一条回复')), findsExactly(2));
      expect(find.semantics.byLabel(RegExp('查看首楼')), findsOne);
      expect(
        latestReply
            .evaluate()
            .single
            .getSemanticsData()
            .flagsCollection
            .isButton,
        isTrue,
      );
      tester.semantics.tap(unread);
      tester.semantics.tap(newReplies);
      expect(threadOpens, 2);
      expect(replyOpens, 0);
      tester.semantics.tap(latestReply);
      expect(threadOpens, 2);
      expect(replyOpens, 1);
    },
  );

  testWidgets(
    'avatar, headline, activity indicators and metadata share track edges',
    (tester) async {
      const longTitle = '这是一条需要换行的标题，用于验证两行标题的尺寸和对齐';
      const author = 'VeryLongOriginalAuthorWhoCannotFitInOneLine';
      const poster = 'AnotherVeryLongLastPosterWhoCannotFitInOneLine';
      for (final scale in [1.0, 1.5]) {
        await _pumpFeedRows(tester, [
          _feedRow(),
          _feedRow(image: true, ai: true),
          _feedRow(
            title: longTitle,
            author: author,
            lastPoster: poster,
            count: 1234,
            image: true,
            ai: true,
          ),
        ], scale: scale);
        expect(tester.takeException(), isNull);
        final rows = find.byType(EditorialFeedRow);
        final shortHeight = tester.getSize(rows.at(0)).height;
        expect(tester.getSize(rows.at(1)).height, shortHeight);
        final extraHeight = tester.getSize(rows.at(2)).height - shortHeight;
        expect(extraHeight, inInclusiveRange(9, 14));
        final longRow = rows.at(2);
        Finder inside(Finder finder) =>
            find.descendant(of: longRow, matching: finder);
        final titleText = inside(find.text(longTitle));
        final avatar = tester.getRect(inside(find.byType(MonogramAvatar)));
        final badge = find
            .ancestor(
              of: inside(find.text('1234')),
              matching: find.byType(DecoratedBox),
            )
            .first;
        final rail = tester.getRect(inside(_replyRail()));
        final glyphs = tester
            .renderObject<RenderParagraph>(titleText)
            .getBoxesForSelection(
              const TextSelection(
                baseOffset: 0,
                extentOffset: longTitle.length,
              ),
            );
        expect(glyphs.map((box) => box.top).toSet(), hasLength(2));
        expect(avatar.size, const Size.square(34));
        expect(avatar.top, tester.getTopLeft(badge).dy);
        expect(
          tester.getBottomLeft(inside(find.byIcon(FLucideIcons.image))).dy,
          avatar.bottom,
        );
        final last = tester.getRect(inside(find.text(poster)));
        final first = tester.getRect(inside(find.text(author)));
        expect(last.width, greaterThan(55));
        expect(first.right + 8, lessThan(last.left));
        expect(last.right + 10, closeTo(rail.left, 0.01));
        StrutStyle? strut;
        for (final text in ['24/03', author, poster, '04-11']) {
          final finder = inside(find.text(text));
          final rect = tester.getRect(finder);
          final label = tester.widget<Text>(finder);
          expect(label.style!.fontSize, scale == 1.0 ? 10.5 : 13.0);
          expect(rect.bottom, closeTo(rail.bottom, 0.01));
          expect(label.strutStyle?.forceStrutHeight, isTrue);
          strut ??= label.strutStyle;
          expect(label.strutStyle, strut);
        }
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'Android headlines keep the first text glyph visible with inline prefixes',
    (tester) async {
      const taggedTitle = '转让镜头和配件，支持自提';
      for (final scale in [1.0, 1.5]) {
        await _pumpFeedRows(tester, [
          _feedRow(title: '短帖', count: 100),
          _feedRow(
            title: taggedTitle,
            count: 25,
            digest: true,
            category: '摄影器材',
            trade: const TradeSignal(
              kind: TradeKind.sold,
              priceText: '¥4800',
              isFreeShipping: true,
            ),
          ),
        ], scale: scale);
        final rows = find.byType(EditorialFeedRow);
        for (final (index, title, count) in [
          (0, '短帖', '100'),
          (1, taggedTitle, '25'),
        ]) {
          Finder inside(Finder finder) =>
              find.descendant(of: rows.at(index), matching: finder);
          final avatarTop = tester
              .getTopLeft(inside(find.byType(MonogramAvatar)))
              .dy;
          final badge = find
              .ancestor(
                of: inside(find.text(count)),
                matching: find.byType(DecoratedBox),
              )
              .first;
          expect(tester.getTopLeft(badge).dy, avatarTop);
          final headline = inside(find.textContaining(title));
          final paragraph = tester.renderObject<RenderParagraph>(headline);
          final start = paragraph.text.toPlainText().indexOf(title);
          expect(
            paragraph.getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + 1),
            ),
            isNotEmpty,
          );
          if (index == 1) {
            expect(inside(find.text('精')), findsOneWidget);
          }
        }
        expect(tester.takeException(), isNull);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('forum highlights wash each title line behind the text', (
    tester,
  ) async {
    const green = ThreadTitleStyle(color: 0x3C9D40, bold: true);
    final wash = find.byType(ForumTitleWash);
    RenderForumTitleWash render() =>
        tester.renderObject<RenderForumTitleWash>(wash);

    for (final tokens in DejavuThemeTokens.builtInThemes) {
      for (final scale in [1.0, 1.5]) {
        final fontSize =
            DejavuTypography.fromTokens(tokens).feedTitle.fontSize! * scale;
        await _pumpFeedRows(
          tester,
          [
            _feedRow(
              title: '一个很长的标题需要折成两行，后面还有更多文字放不下，所以最后会省略',
              digest: true,
              rated: true,
              titleStyle: green,
            ),
          ],
          scale: scale,
          tokens: tokens,
        );
        expect(tester.takeException(), isNull);
        final [first, second] = render().strips;
        final width = render().size.width;
        // The first strip starts past the tags. The second one starts at the
        // text edge, and both reach a little beyond the glyphs.
        final icon = tester.getRect(find.byIcon(FLucideIcons.thumbsUp));
        final origin = tester.getTopLeft(wash).dx;
        expect(first.left, greaterThanOrEqualTo(icon.right - origin));
        expect(second.left, closeTo(-fontSize * 0.2, 0.1));
        expect(second.right, closeTo(width + fontSize * 0.2, 0.1));
        // The lines keep a gap of paper between them.
        expect(second.top - first.bottom, inInclusiveRange(1, 6));
        expect(first.height, closeTo(fontSize * 1.26, 0.01));
        expect(render().color, ForumTitleWash.resolve(0x3C9D40, tokens));
      }
    }

    await _pumpFeedRows(tester, [
      _feedRow(titleStyle: green, state: ThreadReadVisualState.caughtUp),
    ]);
    expect(render().strips, hasLength(1));
    expect(
      render().color,
      ForumTitleWash.resolve(
        0x3C9D40,
        DejavuThemeTokens.xuanPaper,
        muted: true,
      ),
    );
    expect(find.bySemanticsLabel(RegExp('论坛高亮')), findsOneWidget);
    expect(find.byIcon(FLucideIcons.thumbsUp), findsNothing);

    // Bold alone would read as an unread title, so it shows nothing.
    await _pumpFeedRows(tester, [
      _feedRow(titleStyle: const ThreadTitleStyle(bold: true)),
    ]);
    expect(wash, findsNothing);
  });

  testWidgets('a highlight only adds a small gap after the tags', (
    tester,
  ) async {
    Future<(Rect, Size)> measure(ThreadTitleStyle? style, bool rated) async {
      await _pumpFeedRows(tester, [
        _feedRow(title: '一行标题', rated: rated, titleStyle: style),
      ]);
      final headline = find.textContaining('一行标题');
      final paragraph = tester.renderObject<RenderParagraph>(headline);
      final start = paragraph.text.toPlainText().indexOf('一行标题');
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start + 4),
          )
          .single
          .toRect();
      return (
        box.shift(tester.getTopLeft(headline)),
        tester.getSize(find.byType(EditorialFeedRow)),
      );
    }

    const red = ThreadTitleStyle(color: 0xEE1B2E);
    for (final (rated, gap) in [(false, 0.0), (true, 3.0)]) {
      final (plain, size) = await measure(null, rated);
      final (washed, washedSize) = await measure(red, rated);
      expect(washed.left, closeTo(plain.left + gap, 0.2));
      expect(washed.top, closeTo(plain.top, 0.01));
      expect(washed.width, closeTo(plain.width, 0.2));
      expect(washedSize, size);
    }
    expect(find.bySemanticsLabel(RegExp('帖子被加分')), findsOneWidget);
    expect(_tooltipWithMessage('帖子被加分'), findsOneWidget);
  });

  testWidgets(
    'trade labels stay in the headline and the full activity rail opens the last page',
    (tester) async {
      var opens = 0;
      var replyJumps = 0;
      await _pumpFeedRows(tester, [
        _feedRow(
          title: '交易帖',
          state: ThreadReadVisualState.hasNewReplies,
          lastPoster: '发帖人',
          image: true,
          ai: true,
          digest: true,
          category: '数码',
          trade: const TradeSignal(
            kind: TradeKind.sold,
            priceText: '¥4800',
            isFreeShipping: true,
          ),
          openThread: () => opens++,
          openReplies: () => replyJumps++,
        ),
        _feedRow(count: 0),
      ], scale: 1.5);
      expect(tester.takeException(), isNull);
      final headline = find.textContaining('交易帖');
      final paragraph = tester.renderObject<RenderParagraph>(headline);
      final headlineText = tester.widget<Text>(headline);
      final tokens = DejavuThemeTokens.xuanPaper;
      expect(headlineText.style?.fontWeight, FontWeight.w400);
      expect(headlineText.style?.color, tokens.inkSecondary);
      final spans = (headlineText.textSpan! as TextSpan).children!;
      expect(headlineText.style?.decoration, isNot(TextDecoration.lineThrough));
      expect(
        (spans.last as TextSpan).style?.decoration,
        TextDecoration.lineThrough,
      );
      expect(
        tester.widget<Text>(find.text('¥4800')).style?.decoration,
        TextDecoration.lineThrough,
      );
      final offset = paragraph.text.toPlainText().indexOf('交易帖');
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + 1),
        ),
        isNotEmpty,
      );
      for (final label in ['精', '已出', '数码', '包邮']) {
        expect(
          find.descendant(of: headline, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(find.text('¥4800'), findsOneWidget);
      expect(find.text('楼主'), findsOneWidget);
      expect(find.text('暂无回复'), findsOneWidget);
      expect(find.byIcon(FLucideIcons.cornerDownLeft), findsOneWidget);
      final rail = _replyRail().first;
      expect(tester.getSize(rail).height, greaterThanOrEqualTo(52));
      expect(
        find.descendant(of: rail, matching: find.byType(Icon)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: rail, matching: find.byType(Text)),
        findsNWidgets(2),
      );
      for (final target in [
        find.text('5'),
        find.byTooltip('包含附图'),
        find.byTooltip('AI 已解析'),
        find.text('04-11').first,
      ]) {
        await tester.tap(target);
      }
      await tester.tapAt(tester.getTopLeft(rail) + const Offset(1, 1));
      expect(replyJumps, 5);
      expect(opens, 0);
      await tester.tap(headline);
      expect(opens, 1);
    },
  );

  testWidgets('Android long press on an activity icon opens the post actions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 460);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var openedBrowser = false;
    var replyJumps = 0;
    await _pumpFeedRows(tester, [
      _feedRow(
        ai: true,
        title: '这是一条含有多个交易标记、标题需要换行显示的长帖子',
        state: ThreadReadVisualState.hasNewReplies,
        enableSwipeActions: true,
        openReplies: () => replyJumps++,
        openInBrowser: () => openedBrowser = true,
      ),
    ], scale: 1.5);
    await tester.longPress(find.byTooltip('AI 已解析'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorialSheetContainer), findsOneWidget);
    expect(find.text('打开帖子'), findsOneWidget);
    await tester.tap(find.text('跳到第一条新回复'));
    await tester.pumpAndSettle();
    expect(replyJumps, 1);
    await tester.drag(find.byType(EditorialFeedRow), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(replyJumps, 2);

    await tester.longPress(find.byTooltip('AI 已解析'));
    await tester.pumpAndSettle();
    final lastAction = find.text('在浏览器中打开');
    await tester.ensureVisible(lastAction);
    await tester.tap(lastAction);
    await tester.pumpAndSettle();
    expect(openedBrowser, isTrue);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (themeName, tokens) in [
    ('Xuan Paper', DejavuThemeTokens.xuanPaper),
    ('Song Yan', DejavuThemeTokens.songYan),
    ('Xuan Qi', DejavuThemeTokens.xuanQi),
  ]) {
    testWidgets(
      'S3-C aligns the content divider, platform spines and right-edge focus in $themeName',
      (tester) async {
        final isDesktop = DejavuMotion.isDesktopPlatform();
        final dividerColor = tokens.borderSubtle;
        final newRepliesSpine = tokens.inkSecondary;

        for (final scale in [1.0, 1.5]) {
          await _pumpFeedRows(
            tester,
            [
              _feedRow(createdDate: DateTime.utc(2026, 11, 26)),
              _feedRow(selected: true),
              _feedRow(
                highlighted: true,
                state: ThreadReadVisualState.hasNewReplies,
              ),
              _feedRow(state: ThreadReadVisualState.caughtUp),
            ],
            scale: scale,
            tokens: tokens,
          );

          final rows = find.byType(EditorialFeedRow);
          for (final (index, spineColor, rowColor, edgeColor) in [
            (0, tokens.accentPrimary, Colors.transparent, Colors.transparent),
            (1, tokens.accentPrimary, tokens.bgActive, tokens.accentPrimary),
            (
              2,
              newRepliesSpine,
              tokens.bgSubtle.withValues(alpha: 0.72),
              tokens.borderStrong,
            ),
            (3, null, Colors.transparent, Colors.transparent),
          ]) {
            final row = rows.at(index);
            Finder inside(Finder finder) =>
                find.descendant(of: row, matching: finder);
            final frame = tester.getRect(row);
            final surface = inside(find.byType(AnimatedContainer));
            final divider = tester
                .element(surface)
                .findAncestorWidgetOfExactType<DecoratedBox>()!;
            expect(
              (divider.decoration as BoxDecoration).border,
              Border(bottom: BorderSide(color: dividerColor, width: 1)),
            );
            expect(tester.getRect(find.byWidget(divider)), frame);
            final decoration =
                tester.widget<AnimatedContainer>(surface).decoration
                    as BoxDecoration;
            expect(decoration.color, rowColor);
            expect(
              decoration.border,
              Border(right: BorderSide(color: edgeColor, width: 2.5)),
            );

            final grid = tester.widget<FeedRowGrid>(
              inside(find.byType(FeedRowGrid)),
            );
            final left = tester.getRect(inside(find.byWidget(grid.leading)));
            final body = tester.getRect(inside(find.byWidget(grid.body)));
            final right = tester.getRect(inside(find.byWidget(grid.trailing)));
            expect(left.left - frame.left, isDesktop ? 14 : 16);
            expect(left.top - frame.top, 11);
            expect(frame.bottom - left.bottom, 11 + 1);
            expect(left.width, 38);
            expect(body.left - left.right, 10);
            expect(right.left - body.right, 10);
            expect(right.width, scale == 1.0 ? 50 : 64);
            expect(frame.right - right.right, 13 + 2.5);

            final spine = inside(
              find.byWidgetPredicate(
                (widget) =>
                    widget is DecoratedBox &&
                    widget.decoration is BoxDecoration &&
                    (widget.decoration as BoxDecoration).borderRadius ==
                        BorderRadius.zero,
              ),
            );
            if (spineColor == null) {
              expect(spine, findsNothing);
            } else {
              expect(spine, findsOneWidget);
              final rect = tester.getRect(spine);
              final avatar = tester.getRect(
                inside(find.byType(MonogramAvatar)),
              );
              expect(tester.getSize(spine), const Size(3, 24));
              expect(rect.left - frame.left, isDesktop ? 4 : 8);
              expect(rect.top - frame.top, closeTo(16, 0.01));
              expect(rect.center.dy, closeTo(avatar.center.dy, 0.01));
              expect(avatar.left - rect.right, isDesktop ? 9 : 7);
              final fill =
                  tester.widget<DecoratedBox>(spine).decoration
                      as BoxDecoration;
              expect(fill.color, spineColor);
              expect(fill.border, isNull);
              expect(fill.boxShadow, isNull);
              if (index == 2) {
                expect(
                  contrastRatio(
                    Color(fill.color!.toARGB32()),
                    tokens.bgSurface,
                  ),
                  greaterThanOrEqualTo(4.5),
                );
              }
            }

            final date = inside(find.text(index == 0 ? '11-26' : '24/03'));
            final time = inside(find.text('04-11'));
            final dateRect = tester.getRect(date);
            final dateStyle = tester.widget<Text>(date).style!;
            final timeStyle = tester.widget<Text>(time).style!;
            expect(dateStyle.fontFamily, 'DejavuMono');
            expect(dateStyle.fontSize, scale == 1.0 ? 10.5 : 13.0);
            expect(dateStyle.letterSpacing, -0.2);
            expect(dateStyle.color, tokens.inkMuted);
            expect(dateStyle.fontWeight, FontWeight.w400);
            expect(dateRect.center.dx, left.center.dx);
            expect(dateRect.width, lessThanOrEqualTo(left.width));
            expect(dateRect.bottom, closeTo(left.bottom, 0.01));
            expect(
              tester
                  .renderObject<RenderParagraph>(
                    find.descendant(of: date, matching: find.byType(RichText)),
                  )
                  .didExceedMaxLines,
              isFalse,
            );
            expect(
              inside(
                _tooltipWithMessage(
                  index == 0 ? '发帖日期：11-26' : '发帖日期：2024-03-05',
                ),
              ),
              findsOneWidget,
            );
            expect(timeStyle.fontFamily, 'DejavuMono');
            expect(timeStyle.fontSize, dateStyle.fontSize);
            expect(
              timeStyle.color,
              index == 2 ? tokens.inkSecondary : tokens.inkMuted,
            );
            expect(
              timeStyle.fontWeight,
              index == 2 ? FontWeight.w500 : FontWeight.w400,
            );
            expect(tester.getRect(time).right, right.right);
            expect(tester.getRect(time).bottom, closeTo(right.bottom, 0.01));
          }
          expect(tester.takeException(), isNull);
        }
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.linux,
      }),
    );

    testWidgets(
      'caught-up metadata stays legible behind the headline in $themeName',
      (tester) async {
        await _pumpFeedRows(tester, [
          _feedRow(title: '未读标题'),
          _feedRow(title: '有新回标题', state: ThreadReadVisualState.hasNewReplies),
          _feedRow(title: '追平标题', state: ThreadReadVisualState.caughtUp),
          _feedRow(
            title: '选中追平标题',
            state: ThreadReadVisualState.caughtUp,
            selected: true,
            lastPoster: '发帖人',
          ),
        ], tokens: tokens);
        final rows = find.byType(EditorialFeedRow);
        for (final (index, title, poster, weight, surface) in [
          (0, '未读标题', '末回人', FontWeight.w600, tokens.bgSurface),
          (1, '有新回标题', '末回人', FontWeight.w500, tokens.bgSurface),
          (2, '追平标题', '末回人', FontWeight.w400, tokens.bgSurface),
          (3, '选中追平标题', '楼主', FontWeight.w400, tokens.bgActive),
        ]) {
          Finder inside(Finder finder) =>
              find.descendant(of: rows.at(index), matching: finder);
          final caughtUp = index >= 2;
          final style = tester.widget<Text>(inside(find.text(title))).style!;
          expect(style.fontWeight, weight);
          expect(
            style.color,
            caughtUp ? tokens.inkSecondary : tokens.inkPrimary,
          );
          final titleContrast = contrastRatio(
            Color(style.color!.toARGB32()),
            surface,
          );
          expect(titleContrast, greaterThanOrEqualTo(4.5));

          final avatar = inside(find.byType(MonogramAvatar));
          final opacity = inside(
            find.ancestor(of: avatar, matching: find.byType(Opacity)),
          );
          final filter = inside(
            find.ancestor(of: avatar, matching: find.byType(ColorFiltered)),
          );
          if (caughtUp) {
            expect(tester.widget<Opacity>(opacity).opacity, 0.62);
            expect(
              tester.widget<ColorFiltered>(filter).colorFilter,
              const ColorFilter.matrix([
                0.72441, 0.25032, 0.02527, 0, 0, //
                0.07441, 0.90032, 0.02527, 0, 0, //
                0.07441, 0.25032, 0.67527, 0, 0, //
                0, 0, 0, 1, 0,
              ]),
            );
          } else {
            expect(opacity, findsNothing);
            expect(filter, findsNothing);
          }

          for (final label in ['发帖人', poster, if (caughtUp) '5']) {
            final text = inside(find.text(label));
            final color = tester.widget<Text>(text).style!.color!;
            expect(color, caughtUp ? tokens.inkMuted : tokens.inkSecondary);
            if (caughtUp) {
              final renderedColor = Color(color.toARGB32());
              final isCount = label == '5';
              var background = surface;
              if (isCount) {
                final badge = tester
                    .element(text)
                    .findAncestorWidgetOfExactType<DecoratedBox>()!;
                final fill = (badge.decoration as BoxDecoration).color!;
                background = Color.alphaBlend(fill, surface);
              }
              final rowContrast = contrastRatio(renderedColor, background);
              expect(rowContrast, lessThan(titleContrast));
              if (index == 2 || isCount) {
                expect(rowContrast, greaterThanOrEqualTo(4.5));
              }
            }
          }
        }
      },
    );

    testWidgets(
      'reply badges keep rounded fills and mute caught-up counts in $themeName',
      (tester) async {
        final cases = [
          (
            0,
            ThreadReadVisualState.neverRead,
            Colors.transparent,
            tokens.inkMuted,
            tokens.borderSubtle,
            FontWeight.w400,
          ),
          (
            25,
            ThreadReadVisualState.hasNewReplies,
            tokens.bgSubtle,
            tokens.inkPrimary,
            tokens.borderSubtle,
            FontWeight.w600,
          ),
          (
            99,
            ThreadReadVisualState.neverRead,
            tokens.bgSubtle,
            tokens.inkPrimary,
            tokens.borderSubtle,
            FontWeight.w600,
          ),
          (
            100,
            ThreadReadVisualState.hasNewReplies,
            tokens.accentPrimarySoft,
            tokens.accentPrimary,
            tokens.accentPrimaryBorder,
            FontWeight.w700,
          ),
          (
            101,
            ThreadReadVisualState.neverRead,
            tokens.accentPrimarySoft,
            tokens.accentPrimary,
            tokens.accentPrimaryBorder,
            FontWeight.w700,
          ),
          for (final count in [0, 5, 37, 102])
            (
              count,
              ThreadReadVisualState.caughtUp,
              Color.alphaBlend(
                tokens.bgSubtle.withValues(alpha: 0.65),
                tokens.bgSurface,
              ),
              tokens.inkMuted,
              null,
              FontWeight.w400,
            ),
        ];
        for (final (count, state, bg, fg, border, weight) in cases) {
          await _pumpFeedRows(tester, [
            _feedRow(count: count, state: state),
          ], tokens: tokens);
          final number = find.text('$count');
          final style = tester.widget<Text>(number).style!;
          expect(style.color, fg);
          expect(style.fontWeight, weight);
          final badge = find
              .ancestor(of: number, matching: find.byType(DecoratedBox))
              .first;
          final decoration =
              tester.widget<DecoratedBox>(badge).decoration as BoxDecoration;
          expect(decoration.color, bg);
          expect(
            decoration.border,
            border == null ? null : Border.all(color: border),
          );
          expect(decoration.borderRadius, BorderRadius.circular(5));
          final rect = tester.getRect(badge);
          expect(rect.height, 20);
          expect(rect.width, greaterThanOrEqualTo(34));
          expect(rect.right, tester.getRect(_replyRail()).right);
          expect(tester.getCenter(number).dx, closeTo(rect.center.dx, 0.01));
        }
        expect(
          contrastRatio(tokens.inkPrimary, tokens.bgSubtle),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  }

  testWidgets(
    'Android feed rows prefetch a resting press and cancel intent on drag or release',
    (tester) async {
      var intents = 0;
      final time = DateTime.utc(2026, 11, 27);
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: EditorialFeedRow(
              thread: ThreadSummary(
                id: '201',
                boardId: '2',
                title: '移动手势',
                authorName: 'alice',
                authorId: '1',
                createdDate: time,
                replyCount: 1,
                viewCount: 1,
                lastPostAt: time,
                lastPosterName: 'alice',
              ),
              readState: ThreadReadVisualState.neverRead,
              selected: false,
              hasAiSummary: false,
              avatarCache: AvatarDiskCache(Directory.systemTemp),
              avatarUri: null,
              onOpenThread: () {},
              onOpenReplies: () {},
              onPrefetchIntent: () => intents++,
              enableSwipeActions: true,
            ),
          ),
        ),
      );
      final start = tester.getCenter(find.text('移动手势'));
      for (final delta in [const Offset(0, 32), const Offset(32, 0)]) {
        final drag = await tester.startGesture(start);
        await drag.moveBy(delta);
        await tester.pump(const Duration(milliseconds: 200));
        await drag.up();
        await tester.pumpAndSettle();
      }
      await tester.tapAt(start);
      await tester.pump(const Duration(milliseconds: 200));
      expect(intents, 0);

      final press = await tester.startGesture(start);
      await press.moveBy(const Offset(1, 1));
      await tester.pump(const Duration(milliseconds: 149));
      expect(intents, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(intents, 1);
      await press.up();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'EditorialFeedPane renders Discovery & Buy&Sell, filters stickies, handles 320px/1.5x text scale without overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_feed_test_');
      final now = DateTime.utc(2026, 11, 26, 12, 0);
      final finishInitialLoad = Completer<void>();

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        await finishInitialLoad.future;
        if (boardId == '6') {
          return ThreadListPage(
            boardId: '6',
            page: page,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              ThreadSummary(
                id: '601',
                boardId: '6',
                title: '[出] ThinkPad X1 Carbon ¥4800 包邮',
                authorName: 'SuperLongSellerUsernameExceedingBounds',
                authorId: '10',
                createdDate: DateTime.utc(2025, 1, 2),
                replyCount: 14,
                viewCount: 320,
                lastPostAt: now,
                lastPosterName: 'AnotherSuperLongBuyerName',
                tradeSignal: const TradeSignal(
                  kind: TradeKind.sell,
                  priceText: '¥4800',
                  isFreeShipping: true,
                ),
              ),
            ],
          );
        }
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 2,
          mode: mode,
          subforums: const <Board>[
            Board(id: '64', name: '只讨论2.0', isSubforum: true, parentId: '2'),
          ],
          threads: <ThreadSummary>[
            ThreadSummary(
              id: '1',
              boardId: '2',
              title: '版块置顶公告',
              titleStyle: const ThreadTitleStyle(color: 0xEE1B2E),
              authorName: 'admin',
              authorId: '1',
              createdDate: now,
              replyCount: 99,
              viewCount: 9999,
              lastPostAt: now,
              lastPosterName: 'admin',
              isSticky: true,
            ),
            ThreadSummary(
              id: '201',
              boardId: '2',
              title: '一条极佳的 Discovery 深度技术讨论帖',
              typeLabel: '数码',
              authorName: 'alice',
              authorId: '2',
              createdDate: now,
              replyCount: 42,
              viewCount: 800,
              lastPostAt: now,
              lastPosterName: 'bob',
              hasImage: true,
            ),
            for (var index = 0; index < 12; index++)
              ThreadSummary(
                id: 'scroll_$index',
                boardId: boardId,
                title: '列表第 $index 项',
                authorName: 'alice',
                authorId: '2',
                createdDate: now,
                replyCount: 1,
                viewCount: 1,
                lastPostAt: now,
                lastPosterName: 'alice',
              ),
          ],
        );
      });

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
        secretStore: MemorySecretStore(),
      );

      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      ThreadSelection? opened;
      await tester.binding.setSurfaceSize(const Size(320, 740));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: EditorialFeedPane(
                  isWide: false,
                  onOpenThread: (sel) => opened = sel,
                ),
              ),
            ),
          ),
        ),
      );
      List<double> trackEdges(Finder gridFinder) {
        final grid = tester.widget<FeedRowGrid>(gridFinder);
        Finder trackFinder(Widget track) =>
            find.descendant(of: gridFinder, matching: find.byWidget(track));
        return [
          for (final track in [grid.leading, grid.body, grid.trailing]) ...[
            tester.getTopLeft(trackFinder(track)).dx,
            tester.getTopRight(trackFinder(track)).dx,
          ],
        ];
      }

      final skeletonEdges = trackEdges(find.byType(FeedRowGrid).first);
      finishInitialLoad.complete();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Sticky excluded from main list, accessible via inline expandable 置顶 1 drawer.
      expect(find.text('版块置顶公告'), findsNothing);
      expect(find.byKey(const Key('feed_pinned_toggle')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('feed_pinned_toggle')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('一条极佳的 Discovery 深度技术讨论帖'), findsOneWidget);

      final firstRow = find.byKey(const ValueKey('feed_201'));
      expect(
        trackEdges(
          find.descendant(of: firstRow, matching: find.byType(FeedRowGrid)),
        ),
        skeletonEdges,
      );
      final original = tester.widget<EditorialFeedRow>(firstRow);
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      scroll.jumpTo(75);
      await tester.pumpAndSettle();
      expect(find.text('热门'), findsNothing);
      expect(tester.widget<EditorialFeedRow>(firstRow), same(original));
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('热门'), findsOneWidget);
      expect(tester.widget<EditorialFeedRow>(firstRow), same(original));

      // Expand inline pinned drawer smoothly without a modal sheet!
      await tester.tap(find.byKey(const Key('feed_pinned_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('版块置顶公告'), findsOneWidget);
      expect(
        tester
            .renderObject<RenderForumTitleWash>(find.byType(ForumTitleWash))
            .strips,
        hasLength(1),
      );

      await tester.tap(find.textContaining('一条极佳的 Discovery 深度技术讨论帖'));
      await tester.pump();
      expect(opened?.threadId, '201');
      expect(opened?.locator, const PageNumber(1));

      // Switch to Buy & Sell and verify price + free-shipping badges render cleanly at 320px/1.5x!
      await tester.tap(find.text('Buy & Sell'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('¥4800'), findsOneWidget);
      expect(find.text('包邮'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EditorialFeedPane)),
        listen: false,
      );
      final settings = container.read(appSettingsProvider.notifier);
      await settings.setTradeExtensionEnabled(false);
      await tester.pump();
      expect(find.text('¥4800'), findsNothing);
      expect(find.text('包邮'), findsNothing);
      expect(find.text('Buy & Sell'), findsOneWidget);
      await settings.setTradeExtensionEnabled(true);
      await tester.pump();
      expect(find.text('¥4800'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await db.close();
      });
      await tester.pump(const Duration(milliseconds: 50));
      await tester.binding.setSurfaceSize(null);
    },
  );

  test(
    'Feed updates count distinct topics and separate older bumped threads',
    () {
      final now = DateTime.utc(2026, 12, 17, 12);
      ThreadSummary row(String id, {int replies = 2, bool sticky = false}) =>
          ThreadSummary.fromJson({
            ..._datedThread(id, now).toJson(),
            'createdDateMs': DateTime.utc(2026, 12, 17).millisecondsSinceEpoch,
            'replyCount': replies,
            'isSticky': sticky,
          });
      final current = [row('100'), row('99'), row('500', sticky: true)];
      PendingFeedUpdate? compare(List<ThreadSummary> rows) =>
          PendingFeedUpdate.compare(
            current,
            ThreadListPage(boardId: '2', page: 1, totalPages: 1, threads: rows),
          );

      expect(
        compare([row('100'), row('99', replies: 1), row('501', sticky: true)]),
        isNull,
      );
      // A higher ID alone cannot make a topic from last year new.
      expect(compare([_datedThread('109', now)])!.label, '1 帖有新回复 · 点击更新');
      expect(compare([row('100', replies: 8)])!.label, '1 帖有新回复 · 点击更新');
      final update = compare([
        row('101', replies: 5),
        row('101', replies: 5),
        row('100', replies: 8),
        row('100', replies: 9),
        _datedThread('99', now.add(const Duration(minutes: 1))),
        row('42', replies: 12),
        row('501', sticky: true),
      ])!;
      expect(update.label, '1 个新主题 · 3 帖有新回复 · 点击更新');
    },
  );

  testWidgets(
    'Resume checks only a visible stale latest page and never commits it',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final start = DateTime.utc(2026, 12, 15);
      var now = start;
      final requests = <bool>[];
      final firstCheck = Completer<void>();
      final lateCheck = Completer<void>();
      final dismissedCheck = Completer<void>();
      final adapter = _FeedStubAdapter((board, page, mode) async {
        requests.add(ForumRequestContext.isRevalidation);
        final call = requests.length;
        if (call == 2) await firstCheck.future;
        if (call == 3) throw const NetworkException();
        if (call == 4) await lateCheck.future;
        if (call == 6) await dismissedCheck.future;
        return ThreadListPage(
          boardId: board,
          page: page,
          totalPages: 1,
          threads: [
            if (call > 1) _datedThread('new$call', now),
            _datedThread('old', start),
          ],
        );
      });
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        clock: () => now,
      );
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
        avatarCache: AvatarDiskCache(Directory.systemTemp),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      Future<void> resume() async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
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
      await tester.pumpAndSettle();
      expect(find.text('主题 old'), findsOneWidget);
      now = start.add(const Duration(seconds: 60));
      await resume();
      now = now.add(const Duration(milliseconds: 1));
      await tester.pump(const Duration(minutes: 2));
      expect(requests, [false]);
      await resume();
      await resume();
      expect(requests, [false, true]);
      firstCheck.complete();
      await tester.pumpAndSettle();
      final pill = find.byKey(const Key('feed_new_posts_pill'));
      expect(pill, findsOneWidget);
      expect(find.text('主题 new2'), findsNothing);
      expect(
        (await tester.runAsync(
          () => repo.watchThreadList('2').first,
        ))!.threads.single.id,
        'old',
      );
      await resume();
      expect(requests, hasLength(2));

      // While the reader covers the board, resume must wait for the return.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        nav.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('reader')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      now = now.add(const Duration(seconds: 61));
      await resume();
      expect(requests, hasLength(2));
      nav.pop();
      await tester.pumpAndSettle();
      expect(requests, hasLength(3));
      expect(pill, findsOneWidget, reason: 'Offline check must keep the pill');

      // Retry on return. Accepting the buffered result supersedes this request.
      await resume();
      expect(requests, hasLength(4));
      await tester.tap(pill);
      await tester.pumpAndSettle();
      lateCheck.complete();
      await tester.pumpAndSettle();
      expect(find.text('主题 new2'), findsOneWidget);
      expect(pill, findsNothing);
      expect(
        (await tester.runAsync(
          () => repo.watchThreadList('2').first,
        ))!.threads.first.id,
        'new2',
      );

      // Closing a previous pill while a new check is in flight wins as well.
      await resume();
      expect(requests, hasLength(5));
      expect(pill, findsOneWidget);
      now = now.add(const Duration(seconds: 61));
      await resume();
      expect(requests, hasLength(6));
      await tester.tap(
        find.descendant(of: pill, matching: find.byTooltip('关闭提示')),
      );
      await tester.pumpAndSettle();
      dismissedCheck.complete();
      await tester.pumpAndSettle();
      expect(pill, findsNothing);
      expect(find.text('主题 new2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'Non-disruptive SWR buffers fresh threads behind top pill instead of yanking cached list',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_feed_swr_');
      final base = DateTime.utc(2026, 11, 26, 10, 0);
      var callCount = 0;
      final finishRefresh = Completer<void>();

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        callCount++;
        if (callCount == 1) {
          return ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              ThreadSummary(
                id: 'old_1',
                boardId: boardId,
                title: '缓存中的旧帖子',
                authorName: 'alice',
                authorId: '2',
                createdDate: base,
                replyCount: 5,
                viewCount: 100,
                lastPostAt: base,
                lastPosterName: 'alice',
              ),
            ],
          );
        }
        await finishRefresh.future;
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 1,
          mode: mode,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 'fresh_2',
              boardId: boardId,
              title: '刚刚发布的新热帖',
              authorName: 'bob',
              authorId: '3',
              createdDate: base.add(const Duration(hours: 2)),
              replyCount: 1,
              viewCount: 12,
              lastPostAt: base.add(const Duration(hours: 2)),
              lastPosterName: 'bob',
            ),
            ThreadSummary(
              id: 'old_1',
              boardId: boardId,
              title: '缓存中的旧帖子',
              authorName: 'alice',
              authorId: '2',
              createdDate: base,
              replyCount: 5,
              viewCount: 100,
              lastPostAt: base,
              lastPosterName: 'alice',
            ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      var fakeClock = DateTime.utc(2026, 11, 26, 12, 0);
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        policy: const RevalidationPolicy(listFirstPageTtl: Duration.zero),
        clock: () => fakeClock,
      );
      // Seed cache with call #1, then advance clock past TTL so SWR revalidates
      await repo.refreshThreadList('2', page: 1);
      fakeClock = fakeClock.add(const Duration(seconds: 5));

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
        secretStore: MemorySecretStore(),
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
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
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pump();

      final cachedRow = find.byType(EditorialFeedRow);
      var rowChanges = 0;
      for (var chunk = 1; chunk <= 20; chunk++) {
        final previous = tester.widget<EditorialFeedRow>(cachedRow);
        adapter.progress!(chunk, 20);
        await tester.pump();
        if (!identical(tester.widget<EditorialFeedRow>(cachedRow), previous)) {
          rowChanges++;
        }
      }
      expect(
        tester
            .widget<EditorialAiHairline>(
              find.byKey(const Key('feed_download_hairline')),
            )
            .determinateProgress,
        1.0,
      );
      finishRefresh.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(rowChanges, 0, reason: 'Download progress rebuilt the cached row');

      // Cached content stays rock-solid; non-disruptive top pill announces 1 new thread!
      expect(find.text('缓存中的旧帖子'), findsOneWidget);
      expect(find.text('刚刚发布的新热帖'), findsNothing);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(find.text('1 个新主题 · 点击更新'), findsOneWidget);

      // Wait for the inline strip to expand into its hit target.
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('feed_new_posts_pill')));
      await tester.pumpAndSettle();
      expect(find.text('刚刚发布的新热帖'), findsOneWidget);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'Velocity tab switches modes, transitions cold-start to measured on sample, filters unread & trade, and opens inspect sheet',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_feed_velocity_');

      var fakeClock = DateTime.utc(2026, 12, 2, 16, 0);
      var sampleRound = 0;
      final fetchedModes = <ThreadListMode>[];

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        fetchedModes.add(mode);
        if (boardId == '6') {
          return ThreadListPage(
            boardId: '6',
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              ThreadSummary(
                id: 'trade_open',
                boardId: '6',
                title: '[出] 索尼 A7C2 银色 ¥11800 包邮',
                authorName: '相机玩家',
                authorId: 'u_trade_1',
                createdDate: fakeClock.subtract(const Duration(hours: 2)),
                replyCount: 28,
                viewCount: 300,
                lastPostAt: fakeClock.subtract(const Duration(minutes: 5)),
                lastPosterName: '买家A',
                tradeSignal: const TradeSignal(
                  kind: TradeKind.sell,
                  priceText: '¥11800',
                  isFreeShipping: true,
                ),
              ),
              ThreadSummary(
                id: 'trade_sold',
                boardId: '6',
                title: '[已出] 富士 X100VI ¥9800',
                authorName: '出镜人',
                authorId: 'u_trade_2',
                createdDate: fakeClock.subtract(const Duration(hours: 4)),
                replyCount: 12,
                viewCount: 150,
                lastPostAt: fakeClock.subtract(const Duration(minutes: 20)),
                lastPosterName: '买家B',
                tradeSignal: const TradeSignal(
                  kind: TradeKind.sold,
                  priceText: '¥9800',
                ),
              ),
            ],
          );
        }

        sampleRound++;
        final fastReplies = sampleRound == 1 ? 50 : 95;
        final steadyReplies = sampleRound == 1 ? 40 : 44;
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 1,
          mode: mode,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 'pin_1',
              boardId: boardId,
              title: '版规置顶贴',
              authorName: '版主',
              authorId: 'u_mod',
              createdDate: fakeClock.subtract(const Duration(days: 30)),
              replyCount: 999,
              viewCount: 9999,
              lastPostAt: fakeClock,
              lastPosterName: '版主',
              isSticky: true,
            ),
            ThreadSummary(
              id: 't_fast',
              boardId: boardId,
              title: '显卡跳水讨论帖',
              authorName: '极客老王',
              authorId: 'u_1',
              createdDate: fakeClock.subtract(const Duration(hours: 10)),
              replyCount: fastReplies,
              viewCount: 800,
              lastPostAt: fakeClock.subtract(const Duration(minutes: 10)),
              lastPosterName: '路人甲',
              hasImage: true,
            ),
            ThreadSummary(
              id: 't_steady',
              boardId: boardId,
              title: '早间咖啡豆分享',
              authorName: '手冲爱好者',
              authorId: 'u_2',
              createdDate: fakeClock.subtract(const Duration(hours: 5)),
              replyCount: steadyReplies,
              viewCount: 300,
              lastPostAt: fakeClock.subtract(const Duration(hours: 4)),
              lastPosterName: '路人乙',
            ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        policy: const RevalidationPolicy(listFirstPageTtl: Duration(hours: 1)),
        clock: () => fakeClock,
      );

      // Seed single snapshot on board 2 & board 6 (cold-start state)
      await repo.refreshThreadList('2', page: 1);
      await repo.refreshThreadList('6', page: 1);
      fetchedModes.clear();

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
        secretStore: MemorySecretStore(),
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      ThreadSelection? opened;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: EditorialFeedPane(
                isWide: false,
                onOpenThread: (selection) => opened = selection,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();

      // Tier 2 four-segment control renders 最新 / 热门 / 精华 / 增速
      expect(find.text('最新'), findsOneWidget);
      expect(find.text('热门'), findsOneWidget);
      expect(find.text('精华'), findsOneWidget);
      expect(find.text('增速'), findsOneWidget);

      // Fresh page one already has subforum navigation. No startup resample.
      expect(fetchedModes, isEmpty);
      expect(sampleRound, 1);
      await tester.tap(find.text('增速'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(fetchedModes, isEmpty);

      // Cold-start banner & control strip visible, sticky filtered out
      expect(
        find.byKey(const Key('feed_velocity_control_strip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('feed_velocity_cold_start_notice')),
        findsOneWidget,
      );
      expect(find.text('2篇 · 均值估算'), findsOneWidget);
      expect(find.text('采样校准'), findsOneWidget);
      expect(find.text('版规置顶贴'), findsNothing);
      expect(find.text('01'), findsOneWidget);
      expect(find.text('02'), findsOneWidget);
      expect(find.text('≈8.0/h'), findsOneWidget);

      // Inspect cold-start sheet
      await tester.tap(
        find.byKey(const ValueKey('feed_velocity_inspect_t_steady')),
      );
      await tester.pumpAndSettle();
      expect(find.text('◌ 单点采样 · 存活均值估算'), findsOneWidget);
      expect(find.text('待下次采样'), findsOneWidget);
      expect(find.text('零 LLM Token · 本地采样计算'), findsOneWidget);
      await tester.tap(find.byKey(const Key('velocity_sheet_open_thread')));
      await tester.pumpAndSettle();
      expect(opened?.threadId, 't_steady');
      expect(opened?.openReplies, isFalse);

      await tester.tap(find.byKey(const Key('feed_gist_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed_gist_strip')), findsNothing);

      // Advance clock by 1.5h and tap 采样校准 -> measured differential state!
      fakeClock = fakeClock.add(const Duration(minutes: 90));
      await tester.tap(find.byKey(const Key('feed_velocity_sample_button')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();

      expect(fetchedModes, <ThreadListMode>[ThreadListMode.latest]);
      expect(
        find.byKey(const Key('feed_velocity_cold_start_notice')),
        findsNothing,
      );
      expect(find.text('2篇 · 2实测'), findsOneWidget);
      // t_fast gained +45 / 1.5h = +30.0/h -> #01
      expect(find.text('+30.0/h'), findsOneWidget);

      // Tap measured sparkline -> shows measured sheet & opens replies
      await tester.tap(
        find.byKey(const ValueKey('feed_velocity_inspect_t_fast')),
      );
      await tester.pumpAndSettle();
      expect(find.text('● 双快照差分实测'), findsOneWidget);
      expect(find.text('+45 / 1.5h'), findsOneWidget);
      expect(find.text('95 楼'), findsOneWidget);
      await tester.tap(find.byKey(const Key('velocity_sheet_open_replies')));
      await tester.pumpAndSettle();
      expect(opened?.threadId, 't_fast');
      expect(opened?.openReplies, isTrue);

      // Switch window to 近2h -> excludes t_steady whose lastPostAt is 4h ago
      await tester.tap(
        find.byKey(const ValueKey('feed_velocity_window_burst2h')),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('显卡跳水讨论帖'), findsOneWidget);
      expect(find.text('早间咖啡豆分享'), findsNothing);

      // Switch back to 24h & mark t_fast read -> unread-only filter hides it and re-ranks t_steady to 01
      await tester.tap(
        find.byKey(const ValueKey('feed_velocity_window_active24h')),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final fastThread = await repo.cachedThread('t_fast');
        await repo.markThreadRead(fastThread!);
      });
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('feed_unread_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('显卡跳水讨论帖'), findsNothing);
      expect(find.text('早间咖啡豆分享'), findsOneWidget);
      expect(find.text('01'), findsOneWidget);

      // Turn off unread-only and switch to Buy & Sell -> trade tags & sold strikethrough preserved in velocity mode
      await tester.tap(find.byKey(const Key('feed_unread_toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy & Sell'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('¥11800'), findsOneWidget);
      expect(find.text('包邮'), findsOneWidget);
      expect(find.text('已出'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'C1 velocity feed row honors rank accent, caught-up ink recession, 320dp + 1.5x zero overflow across all 3 traditional themes',
    (tester) async {
      final now = DateTime.utc(2026, 12, 2, 16, 0);
      final surgingMetric = FeedVelocityMetric(
        rank: 1,
        repliesPerHour: 28.4,
        measured: true,
        deltaReplies: 42,
        deltaHours: 1.5,
        sparkPoints: const <double>[10, 18, 32, 40],
        snapshots: <ThreadStatPoint>[
          ThreadStatPoint(
            threadId: 's2',
            timestamp: now.subtract(const Duration(minutes: 90)),
            replyCount: 144,
            viewCount: 900,
          ),
          ThreadStatPoint(
            threadId: 's2',
            timestamp: now,
            replyCount: 186,
            viewCount: 1200,
          ),
        ],
        window: FeedVelocityWindow.active24h,
      );
      const regularMetric = FeedVelocityMetric(
        rank: 4,
        repliesPerHour: 6.2,
        measured: false,
        deltaReplies: 0,
        deltaHours: 0,
        sparkPoints: <double>[],
        snapshots: <ThreadStatPoint>[],
        window: FeedVelocityWindow.active24h,
      );
      final caughtUpMetric = surgingMetric.withRank(2);

      for (final tokens in DejavuThemeTokens.builtInThemes) {
        await _pumpFeedRows(
          tester,
          <EditorialFeedRow>[
            EditorialFeedRow(
              thread: ThreadSummary(
                id: 'v1',
                boardId: '2',
                title: '这是一条非常长用于测试窄屏与一点五倍缩放零溢出的极速讨论主题标题',
                authorName: '很长很长的发帖作者名称',
                authorId: '1',
                createdDate: DateTime.utc(2026, 12, 1),
                replyCount: 186,
                viewCount: 1200,
                lastPostAt: now,
                lastPosterName: '末回人',
                hasImage: true,
                hasAttachment: true,
              ),
              readState: ThreadReadVisualState.neverRead,
              now: now,
              selected: false,
              hasAiSummary: true,
              avatarCache: AvatarDiskCache(Directory.systemTemp),
              avatarUri: null,
              velocity: surgingMetric,
              onInspectVelocity: () {},
              onOpenThread: () {},
              onOpenReplies: () {},
              onPrefetchIntent: () {},
            ),
            EditorialFeedRow(
              thread: ThreadSummary(
                id: 'v2',
                boardId: '2',
                title: '已追平的高速帖应完整退墨为淡墨色',
                authorName: '已读作者',
                authorId: '2',
                createdDate: DateTime.utc(2026, 12, 1),
                replyCount: 120,
                viewCount: 800,
                lastPostAt: now,
                lastPosterName: '末回人',
              ),
              readState: ThreadReadVisualState.caughtUp,
              now: now,
              selected: false,
              hasAiSummary: false,
              avatarCache: AvatarDiskCache(Directory.systemTemp),
              avatarUri: null,
              velocity: caughtUpMetric,
              onInspectVelocity: () {},
              onOpenThread: () {},
              onOpenReplies: () {},
              onPrefetchIntent: () {},
            ),
            EditorialFeedRow(
              thread: ThreadSummary(
                id: 'v3',
                boardId: '2',
                title: '第四名常规估算增速主题',
                authorName: '普通作者',
                authorId: '3',
                createdDate: DateTime.utc(2026, 12, 1),
                replyCount: 12,
                viewCount: 100,
                lastPostAt: now,
                lastPosterName: '末回人',
              ),
              readState: ThreadReadVisualState.hasNewReplies,
              now: now,
              selected: false,
              hasAiSummary: false,
              avatarCache: AvatarDiskCache(Directory.systemTemp),
              avatarUri: null,
              velocity: regularMetric,
              onInspectVelocity: () {},
              onOpenThread: () {},
              onOpenReplies: () {},
              onPrefetchIntent: () {},
            ),
          ],
          scale: 1.5,
          tokens: tokens,
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(FeedVelocitySparkline), findsNWidgets(3));

        // Rank 01 unread uses accentPrimary w700
        final rank01 = tester.widget<Text>(find.text('01'));
        expect(rank01.style?.color, tokens.accentPrimary);
        expect(rank01.style?.fontWeight, FontWeight.w700);

        // Rank 02 caught-up recedes to inkMuted w400
        final rank02 = tester.widget<Text>(find.text('02'));
        expect(rank02.style?.color, tokens.inkMuted);
        expect(rank02.style?.fontWeight, FontWeight.w400);

        // Rank 04 uses inkMuted w500
        final rank04 = tester.widget<Text>(find.text('04'));
        expect(rank04.style?.color, tokens.inkMuted);
        expect(rank04.style?.fontWeight, FontWeight.w500);

        // Surging unread rate uses accentPrimary w700; caught-up uses inkMuted w400
        final rateTexts = tester
            .widgetList<Text>(find.text('+28.4/h'))
            .toList();
        expect(rateTexts.length, 2);
        expect(rateTexts[0].style?.color, tokens.accentPrimary);
        expect(rateTexts[0].style?.fontWeight, FontWeight.w700);
        expect(rateTexts[1].style?.color, tokens.inkMuted);
        expect(rateTexts[1].style?.fontWeight, FontWeight.w400);

        // Regular non-surging rate uses inkSecondary w600
        final regularRate = tester.widget<Text>(find.text('≈6.2/h'));
        expect(regularRate.style?.color, tokens.inkSecondary);
        expect(regularRate.style?.fontWeight, FontWeight.w600);
      }
    },
  );

  testWidgets(
    'Full velocity feed pane renders cleanly at 320dp and 1.5x text scale across all 3 traditional themes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_vel_320_');
      final now = DateTime.now().toUtc();
      final adapter = _FeedStubAdapter(
        (boardId, page, mode) async => ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 1,
          mode: mode,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 'narrow_1',
              boardId: boardId,
              title: '窄屏大字号增速榜零溢出回归测试帖子',
              authorName: '测试作者名称较长',
              authorId: 'u_n1',
              createdDate: now.subtract(const Duration(hours: 2)),
              replyCount: 36,
              viewCount: 400,
              lastPostAt: now.subtract(const Duration(minutes: 5)),
              lastPosterName: '路人',
            ),
          ],
        ),
      );
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        policy: const RevalidationPolicy(listFirstPageTtl: Duration(hours: 1)),
      );
      await repo.refreshThreadList('2', page: 1);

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
        secretStore: MemorySecretStore(),
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      for (final tokens in DejavuThemeTokens.builtInThemes) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDependenciesProvider.overrideWithValue(deps),
              appSettingsProvider.overrideWith(
                () => AppSettingsController(
                  prefs: prefs,
                  initialSecretStore: deps.secretStore,
                ),
              ),
            ],
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 720),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: Scaffold(
                  body: EditorialFeedPane(isWide: false, onOpenThread: (_) {}),
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.tap(find.text('增速'));
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('feed_velocity_control_strip')),
          findsOneWidget,
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'EditorialFeedRow renders top-right vermilion favorite ribbon when favorited, respects showFavoriteIndicator=false, and shows local note badge',
    (tester) async {
      final now = DateTime.utc(2026, 12, 8, 12, 0);
      final favThread = ThreadSummary(
        id: 't_ribbon_1',
        boardId: '2',
        title: '已收藏且有楼层笔记的主题测试行',
        authorName: 'alice',
        authorId: '10',
        createdDate: now,
        replyCount: 12,
        viewCount: 300,
        lastPostAt: now,
        lastPosterName: 'bob',
      );
      final plainThread = ThreadSummary(
        id: 't_ribbon_2',
        boardId: '2',
        title: '普通未收藏主题测试行',
        authorName: 'charlie',
        authorId: '11',
        createdDate: now,
        replyCount: 4,
        viewCount: 80,
        lastPostAt: now,
        lastPosterName: 'dave',
      );
      final tmp = Directory.systemTemp.createTempSync('dejavu_feed_ribbon_');
      final avatarCache = AvatarDiskCache(tmp);
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      var noteTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
          home: Scaffold(
            body: Column(
              children: <Widget>[
                EditorialFeedRow(
                  thread: favThread,
                  readState: ThreadReadVisualState.neverRead,
                  selected: false,
                  highlighted: false,
                  hasAiSummary: false,
                  avatarCache: avatarCache,
                  avatarUri: null,
                  isFavorited: true,
                  noteCount: 3,
                  onTapNoteCount: () => noteTapped = true,
                  onOpenThread: () {},
                  onOpenReplies: () {},
                  onPrefetchIntent: () {},
                ),
                EditorialFeedRow(
                  thread: favThread,
                  readState: ThreadReadVisualState.neverRead,
                  selected: false,
                  highlighted: false,
                  hasAiSummary: false,
                  avatarCache: avatarCache,
                  avatarUri: null,
                  isFavorited: true,
                  showFavoriteIndicator: false,
                  onOpenThread: () {},
                  onOpenReplies: () {},
                  onPrefetchIntent: () {},
                ),
                EditorialFeedRow(
                  thread: plainThread,
                  readState: ThreadReadVisualState.caughtUp,
                  selected: false,
                  highlighted: false,
                  hasAiSummary: false,
                  avatarCache: avatarCache,
                  avatarUri: null,
                  isFavorited: false,
                  onOpenThread: () {},
                  onOpenReplies: () {},
                  onPrefetchIntent: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      // Only the first row renders the top-right corner favorite ribbon (second sets showFavoriteIndicator=false, third is not favorited)
      expect(
        find.byKey(const ValueKey<String>('feed_row_fav_ribbon_t_ribbon_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('feed_row_fav_ribbon_t_ribbon_2')),
        findsNothing,
      );

      // Compact pen-line + count note badge appears and fires tap callback
      final noteBadge = find.byKey(
        const ValueKey<String>('favorite_note_badge_t_ribbon_1'),
      );
      expect(noteBadge, findsOneWidget);
      expect(
        find.descendant(of: noteBadge, matching: find.text('3')),
        findsOneWidget,
      );
      await tester.tap(noteBadge);
      await tester.pump();
      expect(noteTapped, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Returning to 最新 checks stale boards without resetting loaded pages or scroll position',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync(
        'dejavu_feed_latest_preserve_',
      );

      var fakeClock = DateTime.utc(2026, 12, 10, 12, 0);
      final initialTime = fakeClock;
      var latestRound = 0;
      final fetchLog = <String>[];

      ThreadSummary makeRow(
        String id,
        String title, {
        required int replies,
        required DateTime lastPostAt,
        String boardId = '2',
      }) => ThreadSummary(
        id: id,
        boardId: boardId,
        title: title,
        authorName: '作者$id',
        authorId: 'u_$id',
        createdDate: fakeClock.subtract(const Duration(hours: 6)),
        replyCount: replies,
        viewCount: replies * 10,
        lastPostAt: lastPostAt,
        lastPosterName: '回帖$id',
      );

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        fetchLog.add('$boardId:p$page:${mode.name}');
        if (boardId == '6') {
          return ThreadListPage(
            boardId: '6',
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              makeRow(
                'bs_1',
                '交易区原帖',
                replies: 8,
                lastPostAt: fakeClock.subtract(const Duration(minutes: 15)),
                boardId: '6',
              ),
            ],
          );
        }
        if (mode == ThreadListMode.hot) {
          return ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              makeRow(
                'hot_1',
                '热门榜单帖',
                replies: 200,
                lastPostAt: fakeClock.subtract(const Duration(minutes: 20)),
              ),
            ],
          );
        }
        if (page == 2) {
          return ThreadListPage(
            boardId: boardId,
            page: 2,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              for (var i = 1; i <= 6; i++)
                makeRow(
                  '${3000 + i}',
                  '第二页历史帖 $i',
                  replies: 10 + i,
                  lastPostAt: fakeClock.subtract(
                    Duration(hours: 2, minutes: i),
                  ),
                ),
            ],
          );
        }
        latestRound++;
        if (latestRound == 1) {
          return ThreadListPage(
            boardId: boardId,
            page: 1,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              for (var i = 1; i <= 12; i++)
                makeRow(
                  '${2000 + i}',
                  '初始最新帖 $i',
                  replies: 30 + i,
                  lastPostAt: fakeClock.subtract(Duration(minutes: i * 5)),
                ),
            ],
          );
        }
        // Subsequent latest fetches (e.g. velocity sampling) return newer threads!
        return ThreadListPage(
          boardId: boardId,
          page: 1,
          totalPages: 2,
          mode: mode,
          threads: <ThreadSummary>[
            makeRow(
              '3010',
              '增速采样拉到的新帖',
              replies: 99,
              lastPostAt: fakeClock.subtract(const Duration(minutes: 1)),
            ),
            makeRow(
              '2001',
              '初始最新帖 1',
              replies: 80,
              lastPostAt: fakeClock.subtract(const Duration(minutes: 2)),
            ),
            // Both were already loaded on page two, with IDs larger than
            // every ID on page one. Only the first one gained replies.
            makeRow(
              '3001',
              '第二页历史帖 1',
              replies: 14,
              lastPostAt: fakeClock.subtract(const Duration(minutes: 3)),
            ),
            makeRow(
              '3002',
              '第二页历史帖 2',
              replies: 12,
              lastPostAt: initialTime.subtract(
                const Duration(hours: 2, minutes: 2),
              ),
            ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        clock: () => fakeClock,
      );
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
        secretStore: MemorySecretStore(),
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      Future<void> drain() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();
      }

      Widget buildHost({required bool showFeed}) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: showFeed
                ? EditorialFeedPane(isWide: false, onOpenThread: (_) {})
                : const Center(child: Text('OTHER_TAB')),
          ),
        ),
      );

      // 1) Initial mount loads page 1 of 最新.
      await tester.pumpWidget(buildHost(showFeed: true));
      await drain();
      expect(find.text('初始最新帖 1'), findsOneWidget);

      // Scroll down past 80% to trigger page 2 load and keep a non-zero scroll offset.
      final listCtrl = tester
          .widget<ListView>(find.byType(ListView))
          .controller!;
      listCtrl.jumpTo(listCtrl.position.maxScrollExtent);
      await drain();
      expect(fetchLog, contains('2:p2:latest'));
      // Scroll back up slightly to reveal the Tier 2 sort bar while keeping a non-zero offset.
      listCtrl.jumpTo(260);
      await tester.pumpAndSettle();
      final savedOffset = listCtrl.offset;
      expect(savedOffset, closeTo(260, 1.0));
      // 2) Switch to 增速 and sample fresh data -> 增速 sees '增速采样拉到的新帖'.
      fetchLog.clear();
      fakeClock = fakeClock.add(const Duration(hours: 1));
      await tester.tap(find.text('增速'));
      await drain();
      expect(fetchLog, isEmpty);
      await tester.tap(find.byKey(const Key('feed_velocity_sample_button')));
      await drain();
      expect(fetchLog, <String>['2:p1:latest']);
      expect(find.text('增速采样拉到的新帖'), findsOneWidget);

      // 3) Sampling did not reset the latest check time. Only buffer the new page.
      fetchLog.clear();
      await tester.tap(find.text('最新'));
      await drain();
      expect(fetchLog, ['2:p1:latest']);
      fetchLog.clear();
      final label = find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == '1 个新主题 · 2 帖有新回复 · 点击更新',
      );
      expect(label, findsOneWidget);
      final floating = find.byType(EditorialFloatingPill);
      expect(tester.getRect(floating).left, greaterThanOrEqualTo(8));
      expect(tester.getRect(floating).right, lessThanOrEqualTo(312));
      expect(tester.getSize(find.byTooltip('关闭提示')), const Size.square(40));
      final wrapped = tester.widget<Text>(label).data!;
      expect(wrapped, contains('\n'));
      expect(wrapped.replaceAll('\n', ' · '), '1 个新主题 · 2 帖有新回复 · 点击更新');
      expect(find.text('增速采样拉到的新帖'), findsNothing);
      final restoredCtrl = tester
          .widget<ListView>(find.byType(ListView))
          .controller!;
      expect(restoredCtrl.offset, closeTo(savedOffset, 1.0));
      restoredCtrl.jumpTo(0);
      await tester.pumpAndSettle();
      expect(label, findsOneWidget);
      expect(find.byType(EditorialFloatingPill), findsNothing);
      expect(tester.getSize(find.byTooltip('关闭提示')), const Size.square(40));
      // Scroll down to verify page 2 is still loaded without re-fetching.
      restoredCtrl.jumpTo(restoredCtrl.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('第二页历史帖 6'), findsOneWidget);
      expect(fetchLog, isEmpty);
      restoredCtrl.jumpTo(savedOffset);
      await tester.pumpAndSettle();
      // 4) Switch to 热门 and back to 最新 -> still preserved with zero Latest refetch.
      fetchLog.clear();
      await tester.tap(find.text('热门'));
      await drain();
      expect(find.text('热门榜单帖'), findsOneWidget);
      fetchLog.clear();
      await tester.tap(find.text('最新'));
      await drain();
      expect(fetchLog, isEmpty);
      expect(label, findsOneWidget);
      expect(find.text('增速采样拉到的新帖'), findsNothing);
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        closeTo(savedOffset, 1.0),
      );

      // 5) Switch to Buy & Sell and back to Discovery -> Discovery 最新 preserved!
      fetchLog.clear();
      fakeClock = fakeClock.add(const Duration(seconds: 61));
      await tester.tap(find.text('Buy & Sell'));
      await drain();
      expect(find.text('交易区原帖'), findsOneWidget);
      fetchLog.clear();
      await tester.tap(find.text('Discovery'));
      await drain();
      expect(fetchLog, ['2:p1:latest']);
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        closeTo(savedOffset, 1.0),
      );

      // 6) Unmount feed (simulating switching to 情报 / 我的 tab) and remount ->
      // Check again only after the interval, keeping the same scroll offset.
      fetchLog.clear();
      await tester.pumpWidget(buildHost(showFeed: false));
      await tester.pumpAndSettle();
      expect(find.text('OTHER_TAB'), findsOneWidget);
      fakeClock = fakeClock.add(const Duration(seconds: 61));
      await tester.pumpWidget(buildHost(showFeed: true));
      await drain();
      expect(fetchLog, ['2:p1:latest']);
      expect(find.text('增速采样拉到的新帖'), findsNothing);
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        closeTo(savedOffset, 1.0),
      );

      // 7) Explicit user pull-to-refresh / keyboard R DOES refresh 最新!
      fetchLog.clear();
      container.read(feedKeyboardHandleProvider).refresh?.call();
      await drain();
      expect(fetchLog, <String>['2:p1:latest']);
      expect(find.text('增速采样拉到的新帖'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'Dual-platform latest preservation: desktop keyboard 1/2/j/k + author feed return + subforum no-op + SWR pending pill survive mode & board switches',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync(
        'dejavu_feed_dual_platform_',
      );

      var fakeClock = DateTime.utc(2026, 12, 10, 14, 0);
      var board2Calls = 0;
      final fetchLog = <String>[];
      final finishRevalidate = Completer<void>();

      ThreadSummary row(
        String id,
        String title, {
        required DateTime lastPostAt,
        String boardId = '2',
        int replies = 20,
      }) => ThreadSummary(
        id: id,
        boardId: boardId,
        title: title,
        authorName: '作者$id',
        authorId: 'u_$id',
        createdDate: fakeClock.subtract(const Duration(hours: 8)),
        replyCount: replies,
        viewCount: replies * 10,
        lastPostAt: lastPostAt,
        lastPosterName: '回帖$id',
      );

      const subBoard = Board(
        id: '22',
        name: '摄影子版',
        parentId: '2',
        isSubforum: true,
      );

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        fetchLog.add('$boardId:p$page:${mode.name}');
        if (boardId == '22') {
          return ThreadListPage(
            boardId: '22',
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              row(
                'sub_1',
                '子版摄影作品',
                boardId: '22',
                lastPostAt: fakeClock.subtract(const Duration(minutes: 10)),
              ),
            ],
          );
        }
        if (boardId == '6') {
          return ThreadListPage(
            boardId: '6',
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              row(
                'bs_desk_1',
                '桌面交易区原帖',
                boardId: '6',
                lastPostAt: fakeClock.subtract(const Duration(minutes: 12)),
              ),
            ],
          );
        }
        board2Calls++;
        if (board2Calls == 1) {
          return ThreadListPage(
            boardId: '2',
            page: 1,
            totalPages: 2,
            mode: mode,
            subforums: const <Board>[subBoard],
            threads: <ThreadSummary>[
              row(
                'd_1',
                '桌面初始帖 A',
                lastPostAt: fakeClock.subtract(const Duration(minutes: 30)),
              ),
              row(
                'd_2',
                '桌面初始帖 B',
                lastPostAt: fakeClock.subtract(const Duration(minutes: 45)),
              ),
            ],
          );
        }
        if (board2Calls == 2) {
          await finishRevalidate.future;
        }
        return ThreadListPage(
          boardId: '2',
          page: 1,
          totalPages: 2,
          mode: mode,
          subforums: const <Board>[subBoard],
          threads: <ThreadSummary>[
            row(
              'd_fresh',
              'SWR 缓冲的新动态帖',
              lastPostAt: fakeClock.subtract(const Duration(minutes: 1)),
              replies: 55,
            ),
            row(
              'd_1',
              '桌面初始帖 A',
              lastPostAt: fakeClock.subtract(const Duration(minutes: 30)),
              replies: 40,
            ),
            row(
              'd_2',
              '桌面初始帖 B',
              lastPostAt: fakeClock.subtract(const Duration(minutes: 45)),
            ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        policy: const RevalidationPolicy(listFirstPageTtl: Duration.zero),
        clock: () => fakeClock,
      );
      // Seed board 2 cache so startup triggers SWR revalidation producing a pending pill.
      await repo.refreshThreadList('2', page: 1);
      fakeClock = fakeClock.add(const Duration(minutes: 10));
      fetchLog.clear();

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
        secretStore: MemorySecretStore(),
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      Future<void> drain({bool settle = true}) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        if (settle) {
          await tester.pumpAndSettle();
        } else {
          await tester.pump();
        }
      }

      final opened = <String>[];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: DejavuKeyboardShortcutsLayer(
              onOpenCommandPalette: () {},
              isOnWorkspace: () => true,
              child: Scaffold(
                body: EditorialFeedPane(
                  isWide: true,
                  onOpenThread: (sel) => opened.add(sel.threadId),
                ),
              ),
            ),
          ),
        ),
      );
      await drain(settle: false);
      expect(find.text('桌面初始帖 A'), findsOneWidget);
      finishRevalidate.complete();
      await drain();
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(find.text('SWR 缓冲的新动态帖'), findsNothing);

      // Move desktop keyboard highlight to row #2 ('d_2') via j/j.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditorialFeedRow>(find.byKey(const ValueKey('feed_d_2')))
            .highlighted,
        isTrue,
      );

      // Pressing '1' (openWorkspaceBoard for current board 2) MUST be a no-op!
      fetchLog.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await drain();
      expect(fetchLog, isEmpty);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(
        tester
            .widget<EditorialFeedRow>(find.byKey(const ValueKey('feed_d_2')))
            .highlighted,
        isTrue,
      );

      // Switch to 增速, sample, then switch back to 最新 -> pending pill & highlight both preserved!
      fetchLog.clear();
      fakeClock = fakeClock.add(const Duration(minutes: 45));
      await tester.tap(find.text('增速'));
      await drain();
      expect(fetchLog, isEmpty);
      await tester.tap(find.byKey(const Key('feed_velocity_sample_button')));
      await drain();
      expect(fetchLog, <String>['2:p1:latest']);

      fetchLog.clear();
      await tester.tap(find.text('最新'));
      await drain();
      expect(fetchLog, ['2:p1:latest']);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(find.text('SWR 缓冲的新动态帖'), findsNothing);
      expect(
        tester
            .widget<EditorialFeedRow>(find.byKey(const ValueKey('feed_d_2')))
            .highlighted,
        isTrue,
      );

      // Open subforum sheet, re-select active parent ('全部（Discovery）') -> no-op!
      fetchLog.clear();
      await tester.tap(find.text('Discovery'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部（Discovery）'));
      await drain();
      expect(fetchLog, isEmpty);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);

      // Switch to subforum '摄影子版' and back to '全部（Discovery）' -> Discovery latest preserved!
      fetchLog.clear();
      await tester.tap(find.text('Discovery'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('摄影子版'));
      await drain();
      expect(find.text('子版摄影作品'), findsOneWidget);
      fetchLog.clear();
      await tester.tap(find.text('摄影子版'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部（Discovery）'));
      await drain();
      expect(fetchLog, isEmpty);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);

      // Switch to board 6 via shortcut '2', then back to board 2 via '1' -> zero refetch!
      fetchLog.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await drain();
      expect(find.text('桌面交易区原帖'), findsOneWidget);
      fetchLog.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await drain();
      expect(fetchLog, isEmpty);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(
        tester
            .widget<EditorialFeedRow>(find.byKey(const ValueKey('feed_d_2')))
            .highlighted,
        isTrue,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'Entering AI Intelligence, syncing board delta, and restarting process preserves 最新 tab snapshot until user accepts update pill',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync(
        'dejavu_feed_restart_preserve_',
      );
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      var fakeClock = DateTime.utc(2026, 12, 14, 10, 0);
      var serverPhase = 1;

      ThreadSummary makeRow(
        String id,
        String title, {
        required int replies,
        required DateTime lastPostAt,
      }) => ThreadSummary(
        id: id,
        boardId: '2',
        title: title,
        authorName: '作者$id',
        authorId: 'u_$id',
        createdDate: DateTime.utc(2026, 12, 14, 6, 0),
        replyCount: replies,
        viewCount: replies * 10,
        lastPostAt: lastPostAt,
        lastPosterName: '回帖$id',
      );

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        if (serverPhase == 1) {
          return ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              makeRow(
                'init_a',
                '初始最新帖 A',
                replies: 10,
                lastPostAt: DateTime.utc(2026, 12, 14, 10, 0),
              ),
              makeRow(
                'init_b',
                '初始最新帖 B',
                replies: 20,
                lastPostAt: DateTime.utc(2026, 12, 14, 9, 0),
              ),
            ],
          );
        }
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 2,
          mode: mode,
          threads: <ThreadSummary>[
            makeRow(
              'fresh_c',
              '重启前未点更新的新帖 C',
              replies: 5,
              lastPostAt: DateTime.utc(2026, 12, 14, 10, 30),
            ),
            makeRow(
              'init_b',
              '初始最新帖 B',
              replies: 45,
              lastPostAt: DateTime.utc(2026, 12, 14, 10, 28),
            ),
            makeRow(
              'init_a',
              '初始最新帖 A',
              replies: 10,
              lastPostAt: DateTime.utc(2026, 12, 14, 10, 0),
            ),
          ],
        );
      });

      Future<void> drain() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();
      }

      ({
        ProviderContainer container,
        ForumRepository repo,
        RequestScheduler scheduler,
      })
      bootProcess() {
        final scheduler = RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        final repo = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: scheduler,
          reparser: const DiscuzIsolateReparser(useIsolate: false),
          policy: const RevalidationPolicy(listFirstPageTtl: Duration.zero),
          clock: () => fakeClock,
        );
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
          secretStore: MemorySecretStore(),
        );
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
        );
        return (container: container, repo: repo, scheduler: scheduler);
      }

      Widget buildHost(ProviderContainer container, {required bool showFeed}) =>
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: showFeed
                    ? EditorialFeedPane(isWide: false, onOpenThread: (_) {})
                    : const Center(child: Text('AI_INTELLIGENCE_HUB')),
              ),
            ),
          );

      // Launch #1: initial cold load persists [init_a, init_b].
      final run1 = bootProcess();
      await tester.pumpWidget(buildHost(run1.container, showFeed: true));
      await drain();
      expect(find.text('初始最新帖 A'), findsOneWidget);
      expect(find.text('初始最新帖 B'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      run1.container.dispose();
      run1.scheduler.close();

      // Server advances: fresh_c arrives and init_b gets bumped above init_a.
      serverPhase = 2;
      fakeClock = DateTime.utc(2026, 12, 14, 10, 35);

      // Launch #2: feed shows cached [init_a, init_b] and buffers fresh_c behind
      // the SWR pill. User clicks into AI Intelligence (without tapping pill)
      // and AI Daily sync runs filtered fetches, then user kills the process.
      final run2 = bootProcess();
      await tester.pumpWidget(buildHost(run2.container, showFeed: true));
      await drain();
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(find.text('重启前未点更新的新帖 C'), findsNothing);
      expect(
        tester.getTopLeft(find.text('初始最新帖 A')).dy,
        lessThan(tester.getTopLeft(find.text('初始最新帖 B')).dy),
      );
      await tester.pumpWidget(buildHost(run2.container, showFeed: false));
      await tester.pumpAndSettle();
      expect(find.text('AI_INTELLIGENCE_HUB'), findsOneWidget);
      await tester.runAsync(() async {
        await run2.repo.fetchThreadsInTimeWindow('2', filterSeconds: 86400);
        await run2.repo.refreshThreadList('2', page: 1, updateListCache: false);
      });
      await tester.pumpWidget(const SizedBox.shrink());
      run2.container.dispose();
      run2.scheduler.close();

      // Launch #3 (after process restart): 最新 tab MUST STILL show frozen
      // [init_a, init_b] in original order and NOT silently show fresh_c!
      fakeClock = DateTime.utc(2026, 12, 14, 10, 40);
      final run3 = bootProcess();
      await tester.pumpWidget(buildHost(run3.container, showFeed: true));
      await drain();
      expect(find.text('重启前未点更新的新帖 C'), findsNothing);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('初始最新帖 A')).dy,
        lessThan(tester.getTopLeft(find.text('初始最新帖 B')).dy),
      );

      // Now user explicitly taps the SWR update pill -> commits fresh_c!
      await tester.tap(find.byKey(const Key('feed_new_posts_pill')));
      await drain();
      expect(find.text('重启前未点更新的新帖 C'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      run3.container.dispose();
      run3.scheduler.close();

      // Launch #4 (restart AFTER accepting pill): fresh_c is now persisted.
      fakeClock = DateTime.utc(2026, 12, 14, 10, 45);
      final run4 = bootProcess();
      await tester.pumpWidget(buildHost(run4.container, showFeed: true));
      await drain();
      expect(find.text('重启前未点更新的新帖 C'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      run4.container.dispose();
      run4.scheduler.close();
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'Desktop walkthrough: external board switch preserves latest scroll/pill and accepting SWR pill cancels stale in-flight page-2 load',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync(
        'dejavu_feed_desktop_walkthrough_',
      );
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      var fakeClock = DateTime.utc(2026, 12, 14, 10, 0);
      var serverPhase = 1;
      final page2Gate = Completer<void>();
      var page2Calls = 0;

      ThreadSummary makeRow(
        String id,
        String title, {
        required int replies,
        required DateTime lastPostAt,
        String boardId = '2',
      }) => ThreadSummary(
        id: id,
        boardId: boardId,
        title: title,
        authorName: '作者$id',
        authorId: 'u_$id',
        createdDate: DateTime.utc(2026, 12, 14, 6, 0),
        replyCount: replies,
        viewCount: replies * 10,
        lastPostAt: lastPostAt,
        lastPosterName: '回帖$id',
      );

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        if (boardId == '6') {
          return ThreadListPage(
            boardId: '6',
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              makeRow(
                'bs_w1',
                '交易区测试帖',
                replies: 5,
                lastPostAt: DateTime.utc(2026, 12, 14, 9, 30),
                boardId: '6',
              ),
            ],
          );
        }
        if (page == 2) {
          page2Calls++;
          await page2Gate.future;
          return ThreadListPage(
            boardId: '2',
            page: 2,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              makeRow(
                'stale_p2',
                '过期第二页不应混入',
                replies: 7,
                lastPostAt: DateTime.utc(2026, 12, 14, 7, 0),
              ),
            ],
          );
        }
        if (serverPhase == 1) {
          return ThreadListPage(
            boardId: '2',
            page: 1,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              for (var i = 1; i <= 14; i++)
                makeRow(
                  'desk_$i',
                  '桌面原帖 $i',
                  replies: 10 + i,
                  lastPostAt: DateTime.utc(
                    2026,
                    12,
                    14,
                    10,
                    0,
                  ).subtract(Duration(minutes: i * 3)),
                ),
            ],
          );
        }
        return ThreadListPage(
          boardId: '2',
          page: 1,
          totalPages: 2,
          mode: mode,
          threads: <ThreadSummary>[
            makeRow(
              'desk_fresh',
              '桌面确认合入新帖',
              replies: 99,
              lastPostAt: DateTime.utc(2026, 12, 14, 10, 45),
            ),
            makeRow(
              'desk_1',
              '桌面原帖 1',
              replies: 11,
              lastPostAt: DateTime.utc(2026, 12, 14, 9, 57),
            ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        policy: const RevalidationPolicy(listFirstPageTtl: Duration.zero),
        clock: () => fakeClock,
      );
      // Seed page 1 cache, then advance server so startup produces SWR pill.
      await repo.refreshThreadList('2', page: 1);
      serverPhase = 2;
      fakeClock = DateTime.utc(2026, 12, 14, 10, 50);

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
        secretStore: MemorySecretStore(),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );

      Future<void> drain() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: EditorialFeedPane(isWide: true, onOpenThread: (_) {}),
            ),
          ),
        ),
      );
      await drain();
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);

      // Scroll to 180px, then switch board externally via activeParentBoardProvider
      // (simulating Command Palette / forum link router), and switch back.
      final ctrl = tester.widget<ListView>(find.byType(ListView)).controller!;
      ctrl.jumpTo(180);
      await tester.pumpAndSettle();
      container.read(activeParentBoardProvider.notifier).set('6');
      await drain();
      expect(find.text('交易区测试帖'), findsOneWidget);
      container.read(activeParentBoardProvider.notifier).set('2');
      await drain();
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        closeTo(180, 1.0),
      );
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);

      // Scroll past 80% to start an in-flight page-2 request, then tap the SWR pill
      // before page-2 completes -> stale page-2 MUST be ignored!
      final ctrl2 = tester.widget<ListView>(find.byType(ListView)).controller!;
      ctrl2.jumpTo(ctrl2.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 30));
      expect(page2Calls, 1);
      // A page still in flight when leaving must remain requestable on return.
      container.read(activeParentBoardProvider.notifier).set('6');
      await drain();
      container.read(activeParentBoardProvider.notifier).set('2');
      await drain();
      ctrl2.jumpTo(180);
      ctrl2.jumpTo(ctrl2.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 30));
      expect(page2Calls, 2);
      await tester.tap(find.byKey(const Key('feed_new_posts_pill')));
      await tester.pump(const Duration(milliseconds: 30));
      page2Gate.complete();
      await drain();
      expect(find.text('桌面确认合入新帖'), findsOneWidget);
      expect(find.text('过期第二页不应混入'), findsNothing);
      final saved = await tester.runAsync(
        () => db.select(db.boardListPageTable).get(),
      );
      expect(saved!.where((row) => row.boardId == '2').map((row) => row.page), [
        1,
      ]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      container.dispose();
      scheduler.close();
      await tester.runAsync(() => db.close());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'BC-1 frameless adaptive masthead: 3+ board atlas & swipe, rightmost search anchor in expanded & collapsed states, zero-shift unread stamp, and inline subforum quick-clear',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_bc1_test_');
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final catalog = BoardCatalog('4d4y', const <Board>[
        Board(id: '2', name: 'Discovery', subtitle: '发现与讨论'),
        Board(id: '6', name: 'Buy & Sell', subtitle: '二手交易'),
        Board(id: '7', name: 'Geek Talks', subtitle: '技术与硬件'),
        Board(id: '64', name: '只讨论 2.0', parentId: '2', isSubforum: true),
      ]);
      final now = DateTime.now().toUtc();
      const sub20 = Board(
        id: '64',
        name: '只讨论 2.0',
        parentId: '2',
        isSubforum: true,
      );
      List<ThreadSummary> makeThreads(String bid, String prefix) =>
          <ThreadSummary>[
            for (var i = 0; i < 12; i++)
              ThreadSummary(
                id: '${bid}_$i',
                boardId: bid,
                title: '$prefix 讨论主题 #$i',
                authorName: '作者$i',
                authorId: 'u$i',
                createdDate: now,
                replyCount: 10 + i,
                viewCount: 100 + i * 10,
                lastPostAt: now.subtract(Duration(minutes: i * 5)),
                lastPosterName: '回帖$i',
              ),
          ];
      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 1,
          mode: mode,
          subforums: boardId == '2' ? const <Board>[sub20] : const <Board>[],
          threads: makeThreads(boardId, '版块$boardId'),
        );
      });
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        catalog: catalog,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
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
        secretStore: MemorySecretStore(),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      await tester.binding.setSurfaceSize(const Size(375, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Future<void> drain() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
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
      await drain();

      // 3+ visible root boards -> frameless Board Atlas trigger shown.
      expect(find.byKey(const Key('feed_board_atlas_trigger')), findsOneWidget);
      expect(find.byKey(const Key('feed_single_board_title')), findsNothing);

      // Search anchor is locked to the far right edge of Tier 1.
      final expandedSearchRect = tester.getRect(
        find.byKey(const Key('feed_search_anchor_btn')),
      );
      expect(expandedSearchRect.right, closeTo(375 - 12, 1.0));

      // Unread toggle causes ZERO layout shift on sort tabs or itself.
      final unreadBefore = tester.getRect(
        find.byKey(const Key('feed_unread_toggle')),
      );
      final sortBefore = tester.getRect(find.text('最新'));
      await tester.tap(find.byKey(const Key('feed_unread_toggle')));
      await tester.pumpAndSettle();
      final unreadAfter = tester.getRect(
        find.byKey(const Key('feed_unread_toggle')),
      );
      final sortAfter = tester.getRect(find.text('最新'));
      expect(unreadAfter.width, closeTo(unreadBefore.width, 0.1));
      expect(sortAfter.left, closeTo(sortBefore.left, 0.1));
      await tester.tap(find.byKey(const Key('feed_unread_toggle')));
      await tester.pumpAndSettle();

      // Open Board Atlas -> management entry present -> pick subforum '只讨论 2.0'
      await tester.tap(find.byKey(const Key('feed_board_atlas_trigger')));
      await tester.pumpAndSettle();
      expect(find.text('版块舆图'), findsOneWidget);
      expect(find.byKey(const Key('feed_board_manage_button')), findsOneWidget);
      await tester.tap(find.text('只讨论 2.0'));
      await drain();
      expect(container.read(activeSubforumIdProvider), '64');
      expect(
        find.byKey(const Key('feed_subforum_clear_button')),
        findsOneWidget,
      );

      // Inline × clears subforum back to parent board in 1 tap.
      await tester.tap(find.byKey(const Key('feed_subforum_clear_button')));
      await drain();
      expect(container.read(activeSubforumIdProvider), isNull);
      expect(find.text('版块2 讨论主题 #0'), findsOneWidget);

      // Horizontal swipe left on board trigger cycles to Buy & Sell (id='6').
      await tester.fling(
        find.byKey(const Key('feed_board_atlas_trigger')),
        const Offset(-80, 0),
        600,
      );
      await drain();
      expect(container.read(activeParentBoardProvider), '6');

      // Scroll down -> 40px collapsed mobile bar appears with search locked at the exact same far-right edge!
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      scroll.jumpTo(120);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed_collapsed_masthead')), findsOneWidget);
      final collapsedSearchRect = tester.getRect(
        find.byKey(const Key('feed_search_anchor_btn')),
      );
      expect(collapsedSearchRect.right, closeTo(expandedSearchRect.right, 1.0));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      container.dispose();
      scheduler.close();
      await tester.runAsync<void>(() => db.close());
    },
  );

  for (final tapWhileBusy in [false, true]) {
    testWidgets('pagination resumes after page one revalidates '
        '(${tapWhileBusy ? 'tap → user priority' : 'scroll → prefetch'})', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('feed_pagination_');
      var now = DateTime.utc(2026, 12, 16, 9);
      final log = <String>[];
      Completer<void>? pageOneGate;
      ThreadSummary row(int page, int i) => ThreadSummary(
        id: 'p${page}_$i',
        boardId: '2',
        title: '第 $page 页主题 $i',
        authorName: '作者',
        authorId: 'u$i',
        createdDate: now.subtract(const Duration(days: 1)),
        replyCount: i,
        viewCount: i * 10,
        lastPostAt: now.subtract(Duration(minutes: page * 100 + i)),
        lastPosterName: '回帖',
      );
      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        log.add('p$page:${ForumRequestContext.priority}');
        if (page == 1) await pageOneGate?.future;
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 3,
          mode: mode,
          threads: [for (var i = 1; i <= 20; i++) row(page, i)],
        );
      });
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        clock: () => now,
      );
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
        secretStore: MemorySecretStore(),
      );
      ProviderContainer session() {
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        // Let Drift's stream-query timers in the fake zone finish first.
        await tester.pump(const Duration(milliseconds: 50));
        scheduler.close();
        await tester.runAsync<void>(() => db.close());
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      Widget host(ProviderContainer container) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: EditorialFeedPane(isWide: false, onOpenThread: (_) {}),
          ),
        ),
      );
      Future<void> drain() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
      }

      // The footer skeleton animates while a page is loading, so wait on real
      // async time (Drift, scheduler) instead of pumpAndSettle.
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await drain();
        }
      }

      // A previous session left page one in the local cache.
      await tester.pumpWidget(host(session()));
      await drain();
      await settle();
      expect(log, ['p1:user']);

      // Next session: the stale cache shows at once, revalidation is held.
      await tester.pumpWidget(const SizedBox.shrink());
      now = now.add(const Duration(minutes: 5));
      log.clear();
      pageOneGate = Completer<void>();
      await tester.pumpWidget(host(session()));
      await drain();
      expect(find.text('第 1 页主题 1'), findsOneWidget);
      expect(log, ['p1:user']);

      final list = tester.widget<ListView>(find.byType(ListView)).controller!;
      list.jumpTo(list.position.maxScrollExtent);
      await drain();
      if (tapWhileBusy) {
        final button = find.text('加载下一页');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await drain();
      }
      // Nothing is sent while page one is still revalidating.
      expect(log, ['p1:user']);

      pageOneGate.complete();
      await drain();
      await settle();
      expect(log, ['p1:user', tapWhileBusy ? 'p2:user' : 'p2:prefetch']);
      expect(find.text('第 2 页主题 1', skipOffstage: false), findsOneWidget);
    });
  }
}
