import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  bool image = false,
  bool attachment = false,
  bool ai = false,
  bool digest = false,
  String? category,
  TradeSignal? trade,
  VoidCallback? openThread,
  VoidCallback? openLastPage,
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
      typeLabel: category,
      tradeSignal: trade,
    ),
    readState: state,
    now: now ?? DateTime(2026, 11, 26, 12),
    selected: selected,
    hasAiSummary: ai,
    avatarCache: AvatarDiskCache(Directory.systemTemp),
    avatarUri: null,
    onOpenThread: openThread ?? () {},
    onOpenLastPage: openLastPage ?? () {},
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
  DejavuThemeTokens tokens = DejavuThemeTokens.paper,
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

void main() {
  setUpAll(() async {
    final mono = FontLoader('DejavuMono');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      mono.addFont(rootBundle.load('assets/fonts/JetBrainsMono-$weight.ttf'));
    }
    await mono.load();
  });

  testWidgets(
    'all three activity icons fit in the fixed S2 slot at 320px and 1.5x',
    (tester) async {
      for (final tokens in [
        DejavuThemeTokens.paper,
        DejavuThemeTokens.obsidian,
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

  for (final tokens in [DejavuThemeTokens.paper, DejavuThemeTokens.obsidian]) {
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
          tokens.isDark ? tokens.borderStrong : tokens.borderHairline,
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

  test('isCreatedToday compares the UTC forum day with the local day', () {
    for (final localNow in [
      DateTime(2026, 12, 31, 23, 59),
      DateTime(2027, 1, 1, 0, 1),
    ]) {
      final year = localNow.year;
      final month = localNow.month;
      final day = localNow.day;
      final now = localNow.toUtc();
      expect(isCreatedToday(DateTime.utc(year, month, day), now: now), isTrue);
      expect(
        isCreatedToday(
          DateTime.utc(year, month, day, 23, 59).toLocal(),
          now: now,
        ),
        isTrue,
      );
      for (final otherDay in [
        DateTime.utc(year, month, day - 1, 23, 59),
        DateTime.utc(year, month, day + 1),
        DateTime.utc(year - 1, month, day),
      ]) {
        expect(isCreatedToday(otherDay, now: now), isFalse);
      }
    }
  });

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
        final tokens = DejavuThemeTokens.paper;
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
      var lastPageOpens = 0;
      await _pumpFeedRows(tester, [
        _feedRow(title: '初见主题', openThread: () => threadOpens++),
        _feedRow(
          title: '再次访问',
          state: ThreadReadVisualState.hasNewReplies,
          openThread: () => threadOpens++,
          openLastPage: () => lastPageOpens++,
        ),
        _feedRow(title: '追平主题', state: ThreadReadVisualState.caughtUp),
      ]);

      final unread = find.semantics.byLabel(RegExp('未读帖子'));
      final newReplies = find.semantics.byLabel(RegExp('有新回复'));
      expect(unread, findsOne);
      expect(newReplies, findsOne);
      final unreadLabel = unread.evaluate().single.label;
      final newRepliesLabel = newReplies.evaluate().single.label;
      expect('初见主题'.allMatches(unreadLabel), hasLength(1));
      expect('发帖日期：2024-03-05'.allMatches(unreadLabel), hasLength(1));
      expect('直达最新回复页'.allMatches(newRepliesLabel), hasLength(1));
      expect('末回时间：04-11'.allMatches(newRepliesLabel), hasLength(1));
      expect(find.semantics.byLabel(RegExp('再次访问')), findsOne);
      tester.semantics.tap(unread);
      tester.semantics.tap(newReplies);
      expect(threadOpens, 1);
      expect(lastPageOpens, 1);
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
        final title = tester.getRect(titleText);
        final headline = find
            .ancestor(of: titleText, matching: find.byType(Transform))
            .first;
        final badge = find
            .ancestor(
              of: inside(find.text('1234')),
              matching: find.byType(DecoratedBox),
            )
            .first;
        final rail = tester.getRect(inside(_tooltipWithMessage('直达最新回复页')));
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
        expect(avatar.top, tester.getTopLeft(headline).dy);
        expect(avatar.top, tester.getTopLeft(badge).dy);
        final titleSize = tester.widget<Text>(titleText).style!.fontSize!;
        expect(avatar.top - title.top, closeTo(scale * titleSize / 4, 0.01));
        expect(glyphs.first.top, closeTo(0, 1));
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
          expect(label.style!.fontSize, scale == 1.0 ? 10.5 : 11);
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
    'Android headlines lift visible text with or without inline prefixes',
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
          final titleSize = tester.widget<Text>(headline).style!.fontSize!;
          expect(
            tester.getTopLeft(headline).dy,
            closeTo(avatarTop - titleSize * scale * 0.3125, 0.01),
          );
          if (index == 1) {
            expect(inside(find.text('精')), findsOneWidget);
            final paragraph = tester.renderObject<RenderParagraph>(headline);
            final start = paragraph.text.toPlainText().indexOf(title);
            expect(
              paragraph.getBoxesForSelection(
                TextSelection(baseOffset: start, extentOffset: start + 1),
              ),
              isNotEmpty,
            );
          }
        }
        expect(tester.takeException(), isNull);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'trade labels stay in the headline and the full activity rail opens the last page',
    (tester) async {
      var opens = 0;
      var lastPages = 0;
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
          openLastPage: () => lastPages++,
        ),
        _feedRow(count: 0),
      ], scale: 1.5);
      expect(tester.takeException(), isNull);
      final headline = find.textContaining('交易帖');
      final paragraph = tester.renderObject<RenderParagraph>(headline);
      final headlineText = tester.widget<Text>(headline);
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
      final rail = _tooltipWithMessage('直达最新回复页').first;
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
      expect(lastPages, 5);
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
    await _pumpFeedRows(tester, [
      _feedRow(
        ai: true,
        title: '这是一条含有多个交易标记、标题需要换行显示的长帖子',
        openInBrowser: () => openedBrowser = true,
      ),
    ], scale: 1.5);
    await tester.longPress(find.byTooltip('AI 已解析'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorialSheetContainer), findsOneWidget);
    expect(find.text('打开帖子'), findsOneWidget);
    final lastAction = find.text('在浏览器中打开');
    await tester.ensureVisible(lastAction);
    await tester.tap(lastAction);
    await tester.pumpAndSettle();
    expect(openedBrowser, isTrue);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final tokens in [DejavuThemeTokens.paper, DejavuThemeTokens.obsidian]) {
    final themeName = tokens.isDark ? 'Obsidian' : 'Paper';
    testWidgets('read-state ticks on the S2 rails in $themeName', (
      tester,
    ) async {
      final olderDateColor = Color.lerp(
        tokens.accentEditorial,
        tokens.inkSecondary,
        0.48,
      );
      for (final scale in [1.0, 1.5]) {
        await _pumpFeedRows(
          tester,
          [
            _feedRow(createdDate: DateTime.utc(2026, 11, 26)),
            _feedRow(selected: true),
            _feedRow(state: ThreadReadVisualState.hasNewReplies),
            _feedRow(state: ThreadReadVisualState.caughtUp),
          ],
          scale: scale,
          tokens: tokens,
        );
        final rows = find.byType(EditorialFeedRow);
        final rectOfTick = find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.zero,
        );
        Rect checkTick(Finder finder, Color color) {
          final rect = tester.getRect(finder);
          final decoration =
              tester.widget<DecoratedBox>(finder).decoration as BoxDecoration;
          expect(rect.size, const Size(2.5, 10.5));
          expect(decoration.color, color);
          expect(decoration.border, isNull);
          expect(decoration.boxShadow, isNull);
          return rect;
        }

        for (var i = 0; i < 4; i++) {
          final row = rows.at(i);
          Finder inside(Finder finder) =>
              find.descendant(of: row, matching: finder);
          final grid = tester.widget<FeedRowGrid>(
            inside(find.byType(FeedRowGrid)),
          );
          final left = tester.getRect(find.byWidget(grid.leading));
          final middle = tester.getRect(find.byWidget(grid.body));
          final right = tester.getRect(find.byWidget(grid.trailing));
          final date = inside(find.text(i == 0 ? '11-26' : '24/03'));
          final time = inside(find.text('04-11'));
          final dateStyle = tester.widget<Text>(date).style!;
          final timeStyle = tester.widget<Text>(time).style!;
          final dateRect = tester.getRect(date);
          final timeRect = tester.getRect(time);
          final tick = inside(rectOfTick);
          expect(tester.getSize(row).width, 320);
          expect(left.width, 38);
          expect(right.width, scale == 1.0 ? 50 : 64);
          expect(middle.left - left.right, 10);
          expect(right.left - middle.right, 10);
          expect(dateStyle.fontFamily, 'DejavuMono');
          expect(dateStyle.fontSize, scale == 1.0 ? 10.5 : 11);
          expect(dateStyle.letterSpacing, -0.2);
          expect(timeStyle.fontFamily, 'DejavuMono');
          expect(timeStyle.fontSize, dateStyle.fontSize);
          expect(dateRect.left, greaterThanOrEqualTo(left.left - 0.01));
          expect(dateRect.right, lessThanOrEqualTo(left.right + 0.01));
          expect(timeRect.left, greaterThanOrEqualTo(right.left - 0.01));
          final (dateColor, dateWeight) = switch (i) {
            0 => (tokens.accentEditorial, FontWeight.w700),
            1 => (olderDateColor!, FontWeight.w500),
            _ => (tokens.inkTertiary, FontWeight.w400),
          };
          expect(dateStyle.color, dateColor);
          expect(dateStyle.fontWeight, dateWeight);
          final newReplies = i == 2;
          expect(
            timeStyle.color,
            newReplies ? tokens.accentEditorial : tokens.inkTertiary,
          );
          expect(
            timeStyle.fontWeight,
            newReplies ? FontWeight.w700 : FontWeight.w400,
          );
          if (i < 2) {
            final rect = checkTick(
              tick,
              i == 0
                  ? tokens.accentEditorial
                  : tokens.accentEditorial.withValues(
                      alpha: tokens.isDark ? 0.52 : 0.50,
                    ),
            );
            expect(dateRect.left - rect.right, closeTo(3.5, 0.01));
            expect(rect.center.dy, closeTo(dateRect.center.dy, 0.01));
            final avatar = tester.getRect(inside(find.byType(MonogramAvatar)));
            expect(
              (rect.left + dateRect.right) / 2,
              closeTo(avatar.center.dx, 0.01),
            );
            expect(rect.left, greaterThanOrEqualTo(left.left));
            if (i == 1) {
              expect(dateStyle.color!.a, 1);
              expect(
                contrastRatio(dateStyle.color!, tokens.bgSurface),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                contrastRatio(dateStyle.color!, tokens.bgActive),
                greaterThan(5.1),
              );
            }
          } else if (newReplies) {
            final rect = checkTick(tick, tokens.accentEditorial);
            final badge = find
                .ancestor(
                  of: inside(find.text('5')),
                  matching: find.byType(DecoratedBox),
                )
                .first;
            expect(rect.right, right.right);
            expect(rect.right, tester.getRect(badge).right);
            expect(rect.left - timeRect.right, closeTo(3.5, 0.01));
            expect(rect.center.dy, closeTo(timeRect.center.dy, 0.01));
          } else {
            expect(tick, findsNothing);
          }
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'reply badges preserve heat and mark new replies in $themeName',
      (tester) async {
        final editorialBorder = tokens.accentEditorial.withValues(
          alpha: tokens.isDark ? 0.54 : 0.52,
        );
        final cases = [
          (
            0,
            ThreadReadVisualState.hasNewReplies,
            Colors.transparent,
            tokens.inkTertiary,
            tokens.borderHairline,
            FontWeight.w400,
          ),
          (
            99,
            ThreadReadVisualState.neverRead,
            tokens.bgSubtle,
            tokens.inkSecondary,
            null,
            FontWeight.w600,
          ),
          (
            25,
            ThreadReadVisualState.hasNewReplies,
            tokens.bgSubtle,
            tokens.inkPrimary,
            editorialBorder,
            FontWeight.w600,
          ),
          (
            100,
            ThreadReadVisualState.hasNewReplies,
            tokens.semanticWarn.withValues(alpha: 0.12),
            tokens.semanticWarn,
            editorialBorder,
            FontWeight.w700,
          ),
          (
            101,
            ThreadReadVisualState.neverRead,
            tokens.semanticWarn.withValues(alpha: 0.12),
            tokens.semanticWarn,
            tokens.semanticWarn.withValues(alpha: 0.28),
            FontWeight.w700,
          ),
          (
            102,
            ThreadReadVisualState.caughtUp,
            tokens.bgSubtle.withValues(alpha: 0.65),
            tokens.inkTertiary,
            null,
            FontWeight.w500,
          ),
        ];
        await _pumpFeedRows(tester, [
          for (final (count, state, _, _, _, _) in cases)
            _feedRow(count: count, state: state),
        ], tokens: tokens);
        for (final (count, _, bg, fg, border, weight) in cases) {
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
          expect(tester.getSize(badge).height, 20);
        }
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
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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
              onOpenLastPage: () {},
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
      SharedPreferences.setMockInitialValues(<String, Object>{});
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
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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
      expect(find.text('置顶 1'), findsOneWidget);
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

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await db.close();
      });
      await tester.pump(const Duration(milliseconds: 50));
      await tester.binding.setSurfaceSize(null);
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
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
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
      expect(find.textContaining('有 1 条新动态'), findsOneWidget);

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
}
