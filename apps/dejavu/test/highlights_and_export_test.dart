import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/collections/collections_page.dart';
import 'package:dejavu/features/collections/notes_markdown_export_sheet.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu/features/reader/highlight_widgets.dart';
import 'package:dejavu/features/reader/thread_minimap_model.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/settings/typography_studio_panel.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, PlatformException, SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAdapter implements FavoriteForumAdapter {
  _StubAdapter(this.pages, {this.threads = const <ThreadSummary>[]});

  final Map<int, ThreadPage> pages;
  final List<ThreadSummary> threads;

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
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: threads,
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => pages[1]!;
  @override
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => FavoriteThreadsPage(
    items: const <FavoriteThreadEntry>[],
    page: page,
    totalPages: 1,
  );
  @override
  Future<void> addThreadFavorite(
    String threadId, {
    ForumCancellation? cancellation,
  }) async {}
  @override
  Future<void> removeThreadFavorite(
    String threadId, {
    String? favId,
    ForumCancellation? cancellation,
  }) async {}
  @override
  Uri threadWebUri(String threadId, {String? postId}) => Uri.parse(
    postId == null
        ? 'https://www.4d4y.com/forum/viewthread.php?tid=$threadId'
        : 'https://www.4d4y.com/forum/redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
  );
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _FakeExportBridge implements NotesMarkdownExportBridge {
  String? copiedMarkdown;
  String? savedMarkdown;
  String? savedSuggestedFileName;
  bool cancelSave = false;

  @override
  Future<void> copyMarkdown(String markdown) async {
    copiedMarkdown = markdown;
  }

  @override
  Future<MarkdownExportSaveResult?> saveMarkdownFile({
    required String markdown,
    required String suggestedFileName,
  }) async {
    savedMarkdown = markdown;
    savedSuggestedFileName = suggestedFileName;
    if (cancelSave) return null;
    return MarkdownExportSaveResult(
      fileName: suggestedFileName,
      locationLabel: '/tmp/dejavu_exports',
      path: '/tmp/dejavu_exports/$suggestedFileName',
    );
  }
}

Future<
  ({
    AppDependencies deps,
    SharedPreferences prefs,
    Directory tempDir,
    Future<void> Function() close,
  })
>
_buildHarness(
  WidgetTester tester,
  Map<int, ThreadPage> pages, {
  List<ThreadSummary> threads = const <ThreadSummary>[],
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final tempDir = Directory.systemTemp.createTempSync('dejavu_hl_test_');
  final db = DejavuDatabase(NativeDatabase.memory());
  final adapter = _StubAdapter(pages, threads: threads);
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(db: db, adapter: adapter, scheduler: scheduler);
  final networkPolicy = NetworkPolicyMonitor(
    check: () async => const <ConnectivityResult>[ConnectivityResult.wifi],
    changes: const Stream<List<ConnectivityResult>>.empty(),
  )..start();
  await tester.runAsync(networkPolicy.refresh);

  final deps = AppDependencies(
    database: db,
    adapter: adapter,
    repository: repo,
    scheduler: scheduler,
    prefetcher: Prefetcher(repo),
    summaryStore: DriftSummaryStore(db),
    hotRadarStore: DriftHotRadarStore(db),
    dailyDigestStore: DriftDailyDigestStore(db),
    usageLedger: DriftUsageLedger(db),
    cacheEvictor: CacheEvictor(db),
    historyPruner: HistoryPruner(db),
    avatarCache: AvatarDiskCache(tempDir),
    networkPolicy: networkPolicy,
    prefs: prefs,
    secretStore: MemorySecretStore(),
    supportDirPath: tempDir.path,
  );
  return (
    deps: deps,
    prefs: prefs,
    tempDir: tempDir,
    close: () async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      networkPolicy.dispose();
      scheduler.close();
      await tester.runAsync(db.close);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    },
  );
}

class _SelectionModel implements LlmProvider, UsageLedger {
  late StreamController<LlmChunk> output;
  late LlmCancelToken token;
  @override
  String get id => 'test';
  @override
  Future<double> calibrationFactor(String provider, String model) async => 1;
  @override
  Future<void> record(UsageRecord entry) async {}
  @override
  Future<UsageTotals> sumRange(DateTime start, DateTime end) async =>
      const UsageTotals(promptTokens: 0, completionTokens: 0);
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    token = cancelToken!;
    final controller = output = StreamController<LlmChunk>();
    token.addListener(() => unawaited(controller.close()));
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'PostContentView renders single underline for pure highlights, native double underline for annotated highlights (zero baseline shift at 320dp + 1.5x), and switches hidden <-> N5 peek',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 12, 0);
      const rawLine = '这是一段用于窄屏测试的前置正文纯划线片段以及有批注的核心结论双划线验证文本。';
      final pureStart = rawLine.indexOf('纯划线片段');
      final noteStart = rawLine.indexOf('核心结论双划线');
      final content = Content(<Block>[
        TextBlock(<Inline>[const TextRun(rawLine)]),
      ]);
      final pureHl = LocalPostHighlight(
        id: 'hl-pure',
        siteId: '4d4y',
        threadId: 't1',
        postId: 'p1',
        color: HighlightColor.c1,
        blockIndex: 0,
        startOffset: pureStart,
        endOffset: pureStart + '纯划线片段'.length,
        exactText: '纯划线片段',
        createdAt: now,
        updatedAt: now,
      );
      final annotatedHl = LocalPostHighlight(
        id: 'hl-note',
        siteId: '4d4y',
        threadId: 't1',
        postId: 'p1',
        color: HighlightColor.c4,
        blockIndex: 0,
        startOffset: noteStart,
        endOffset: noteStart + '核心结论双划线'.length,
        exactText: '核心结论双划线',
        noteText: '这里记录一句段下批注用于检验 N5 微露与 A2 展开',
        createdAt: now,
        updatedAt: now,
      );

      final aiStart = rawLine.indexOf('前置正文');
      final aiHl = LocalPostHighlight(
        id: 'ai',
        siteId: '4d4y',
        threadId: 't1',
        postId: 'p1',
        blockIndex: 0,
        startOffset: aiStart,
        endOffset: aiStart + 4,
        exactText: '前置正文',
        origin: HighlightOrigin.ai,
        color: HighlightColor.c4,
        aiMode: 'explain',
        noteText: '**解释**',
        createdAt: now,
        updatedAt: now,
      );
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Widget buildView({
        required ReaderInlineNoteDisplayMode mode,
        required String? expandedId,
        bool disableAnimations = false,
        VoidCallback? onTapHl,
      }) {
        return MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.5),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PostContentView(
                content: content,
                postId: 'p1',
                highlights: <LocalPostHighlight>[pureHl, annotatedHl, aiHl],
                onEscalateToStudio: (_) {},
                onExplainAi: (_, _) {},
                inlineNoteDisplayMode: mode,
                expandedHighlightId: expandedId,
                onTapHighlight: (_) => onTapHl?.call(),
                onLocatePost: (_) {},
                onOpenImage: (_, _) {},
              ),
            ),
          ),
        );
      }

      for (final palette in [
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(palette),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: Column(
                  children: [
                    HighlightSelectionFloatingBar(
                      activeColor: HighlightColor.c1,
                      onPickColor: (_) {},
                      onAnnotate: () {},
                      onCopy: () {},
                      onQuote: () {},
                      onExplainAi: () => calls++,
                    ),
                    HighlightQuickActionStrip(
                      highlight: pureHl,
                      onChangeColor: (_) {},
                      onAnnotate: () {},
                      onCopy: () {},
                      onDelete: () {},
                      onClose: () {},
                      onExplainAi: () => calls++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('highlight_toolbar_ai_explain_btn')),
        );
        await tester.tap(
          find.byKey(const Key('highlight_quick_ai_explain_hl-pure')),
        );
        expect(calls, 2);
        expect(tester.takeException(), isNull);
      }
      // 1. Default hidden mode: zero N5 peek strip, zero WidgetSpan in paragraph,
      // pure highlight uses solid underline, annotated highlight uses double underline.
      await tester.pumpWidget(
        buildView(mode: ReaderInlineNoteDisplayMode.hidden, expandedId: null),
      );
      await tester.pump();
      expect(find.byKey(const Key('highlight_n5_peek_hl-note')), findsNothing);

      final richText = tester.widget<RichText>(
        find.descendant(
          of: find.byType(PostContentView),
          matching: find.byType(RichText),
        ),
      );
      final leafSpans = <InlineSpan>[];
      richText.text.visitChildren((span) {
        leafSpans.add(span);
        return true;
      });
      expect(leafSpans.whereType<WidgetSpan>(), isEmpty);
      final pureSpan = leafSpans.whereType<TextSpan>().firstWhere(
        (s) => s.text == '纯划线片段',
      );
      final noteSpan = leafSpans.whereType<TextSpan>().firstWhere(
        (s) => s.text == '核心结论双划线',
      );
      expect(pureSpan.style?.decoration, TextDecoration.underline);
      expect(pureSpan.style?.decorationStyle, TextDecorationStyle.solid);
      expect(noteSpan.style?.decoration, TextDecoration.underline);
      expect(noteSpan.style?.decorationStyle, TextDecorationStyle.double);
      final aiSpan = leafSpans.whereType<TextSpan>().firstWhere(
        (s) => s.text == '前置正文',
      );
      expect(aiSpan.style?.decorationStyle, TextDecorationStyle.dashed);
      expect(aiSpan.style?.decorationColor, noteSpan.style?.decorationColor);

      // 2. N5 peek mode: single-line hairline preview strip appears beneath paragraph.
      await tester.pumpWidget(
        buildView(mode: ReaderInlineNoteDisplayMode.peek, expandedId: null),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('highlight_n5_peek_hl-note')),
        findsOneWidget,
      );

      expect(
        find.descendant(
          of: find.byKey(const Key('highlight_n5_peek_ai')),
          matching: find.byType(Icon),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('highlight_n5_peek_hl-note')),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );
      await tester.pumpWidget(
        buildView(mode: ReaderInlineNoteDisplayMode.peek, expandedId: 'ai'),
      );
      await tester.pumpAndSettle();
      expect(find.text('深挖 → AI 工作室'), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final id in [null, 'ai']) {
        await tester.pumpWidget(
          buildView(
            mode: ReaderInlineNoteDisplayMode.peek,
            expandedId: id,
            disableAnimations: true,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      // 3. Expanded A2 drawer: N5 peek hides, drawer renders, double underline preserved.
      await tester.pumpWidget(
        buildView(
          mode: ReaderInlineNoteDisplayMode.peek,
          expandedId: 'hl-note',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('highlight_n5_peek_hl-note')), findsNothing);
      expect(
        find.byKey(const Key('highlight_a2_drawer_hl-note')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TypographyAndBehaviorPanel switches ReaderInlineNoteDisplayMode hidden <-> peek and persists preference',
    (tester) async {
      final harness = await _buildHarness(tester, const <int, ThreadPage>{});

      final controller = AppSettingsController(
        prefs: harness.prefs,
        initialSecretStore: MemorySecretStore(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            appSettingsProvider.overrideWith(() => controller),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: TypographyAndBehaviorPanel(
                  initialTab: AppearanceSettingsTab.behaviorAndExtensions,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(const Key('reader_inline_note_display_mode')),
        findsOneWidget,
      );
      expect(
        controller.state.readerInlineNoteDisplayMode,
        ReaderInlineNoteDisplayMode.hidden,
      );

      await tester.tap(find.text('段下缩略微露'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        controller.state.readerInlineNoteDisplayMode,
        ReaderInlineNoteDisplayMode.peek,
      );
      expect(harness.prefs.getString('readerInlineNoteDisplayMode'), 'peek');
      await harness.close();
    },
  );

  testWidgets(
    'Minimap color TOC filter dims non-matching reader floors synchronously and restores on clear',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final p1 = Post(
        id: 'p1',
        sortKey: 1,
        floor: 1,
        authorId: 'u1',
        authorName: '楼主',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('第一楼核心观点包含红色划线与青绿划线内容。')]),
        ]),
        rawHtml: '<p>第一楼核心观点包含红色划线与青绿划线内容。</p>',
        contentHash: 'h1',
      );
      final p2 = Post(
        id: 'p2',
        sortKey: 2,
        floor: 2,
        authorId: 'u2',
        authorName: '二楼',
        postedAt: now.add(const Duration(minutes: 5)),
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('第二楼普通讨论正文没有任何划线。')]),
        ]),
        rawHtml: '<p>第二楼普通讨论正文没有任何划线。</p>',
        contentHash: 'h2',
      );
      final page = ThreadPage(
        threadId: 't_hl',
        title: '微图按色联动测试帖',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[p1, p2],
      );
      final harness = await _buildHarness(tester, <int, ThreadPage>{1: page});

      await tester.runAsync(() async {
        await harness.deps.collectionsStore.upsertHighlight(
          id: 'hl-c2',
          threadId: 't_hl',
          threadTitle: '微图按色联动测试帖',
          boardId: '2',
          boardName: 'Discovery',
          post: p1,
          color: HighlightColor.c2,
          blockIndex: 0,
          startOffset: 3,
          endOffset: 7,
          exactText: '核心观点',
          noteText: '红线批注',
          page: 1,
        );
        await harness.deps.collectionsStore.upsertHighlight(
          id: 'hl-c3',
          threadId: 't_hl',
          threadTitle: '微图按色联动测试帖',
          boardId: '2',
          boardName: 'Discovery',
          post: p1,
          color: HighlightColor.c3,
          blockIndex: 0,
          startOffset: 14,
          endOffset: 18,
          exactText: '青绿划线',
          page: 1,
        );
      });

      // Verify minimap model records both colors & paragraph tint cleanly.
      final savedNotes = await tester.runAsync(
        () => harness.deps.collectionsStore.watchThreadPostNotes('t_hl').first,
      );
      final savedHls = await tester.runAsync(
        () => harness.deps.collectionsStore
            .watchHighlightsForThread('t_hl')
            .first,
      );
      final snap = ThreadMinimapSnapshot.build(
        totalPages: 1,
        cachedPages: <int, List<Post>>{
          1: <Post>[p1, p2],
        },
        opAuthorId: 'u1',
        savedNotes: savedNotes!,
        highlights: savedHls!,
        highlightColorFilter: HighlightColor.c2,
      );
      expect(snap.allCachedEntries[0].highlightColors, <HighlightColor>[
        HighlightColor.c2,
        HighlightColor.c3,
      ]);
      expect(snap.allCachedEntries[0].matchesFilter, isTrue);
      expect(snap.allCachedEntries[1].matchesFilter, isFalse);
      await tester.binding.setSurfaceSize(const Size(1100, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: 't_hl',
                  locator: PageNumber(1),
                  initialTitle: '微图按色联动测试帖',
                  boardId: '2',
                ),
                isWide: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Open Minimap directory (`≡`) and filter by `c2`.
      await tester.tap(find.byKey(const Key('minimap_bookmark_dir_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.byKey(const Key('minimap_directory_color_filter_bar')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('minimap_dir_color_c2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // Focus banner appears and non-matching floor p2 is dimmed to 0.26 opacity.
      expect(
        find.byKey(const Key('reader_color_focus_banner')),
        findsOneWidget,
      );
      final dimmedFinder = find.byKey(
        const ValueKey<String>('floor_dimmed_p2'),
      );
      expect(dimmedFinder, findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(dimmedFinder).opacity, 0.26);
      expect(
        find.byKey(const ValueKey<String>('floor_dimmed_p1')),
        findsNothing,
      );
      // Tap highlight item inside directory -> closes directory, jumps to floor,
      // and expands that highlight's A2 paragraph-below annotation drawer.
      await tester.tap(find.byKey(const Key('minimap_dir_hl_hl-c2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const Key('highlight_a2_drawer_hl-c2')),
        findsOneWidget,
      );

      // Tap `恢复全显` clears dimming cleanly.
      await tester.tap(find.byKey(const Key('reader_color_focus_clear')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('reader_color_focus_banner')), findsNothing);
      expect(dimmedFinder, findsNothing);
      await harness.close();
    },
  );

  testWidgets(
    'Collections Tab 1 D1 mother cards support all 4 floor states, quick-filter rail, and M3-A Markdown export sheet (copy & save)',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final harness = await _buildHarness(tester, const <int, ThreadPage>{});
      final fakeBridge = _FakeExportBridge();
      final store = harness.deps.collectionsStore;

      Post mkPost(String id, int floor, String text) => Post(
        id: id,
        sortKey: floor,
        floor: floor,
        authorId: 'u$floor',
        authorName: '作者$floor',
        postedAt: now.add(Duration(minutes: floor)),
        content: Content(<Block>[
          TextBlock(<Inline>[TextRun(text)]),
        ]),
        rawHtml: '<p>$text</p>',
        contentHash: 'hash-$id',
      );

      await tester.runAsync(() async {
        // State 1: explicit bookmark + floor note + 1 highlight (coexisting)
        final p1 = mkPost('p1', 1, '一楼正文包含重点句甲和重点句乙。');
        await store.savePostNote(
          threadId: 't_d1',
          threadTitle: 'D1 母卡测试主题',
          boardId: '2',
          boardName: 'Discovery',
          post: p1,
          noteText: '一楼整楼总评',
          page: 1,
        );
        await store.upsertHighlight(
          id: 'hl-d1-1',
          threadId: 't_d1',
          threadTitle: 'D1 母卡测试主题',
          boardId: '2',
          boardName: 'Discovery',
          post: p1,
          color: HighlightColor.c2,
          blockIndex: 0,
          startOffset: 6,
          endOffset: 10,
          exactText: '重点句甲',
          noteText: '句批注甲',
          page: 1,
        );

        // State 2: implicit highlight-only floor (`explicitBookmark == false`)
        final p2 = mkPost('p2', 2, '二楼正文只有青蓝句级划线没有整楼收藏。');
        await store.upsertHighlight(
          id: 'hl-d1-2',
          origin: HighlightOrigin.ai,
          aiMode: 'explain',
          noteText: '语境分析',
          threadId: 't_d1',
          threadTitle: 'D1 母卡测试主题',
          boardId: '2',
          boardName: 'Discovery',
          post: p2,
          color: HighlightColor.c4,
          blockIndex: 0,
          startOffset: 6,
          endOffset: 12,
          exactText: '青蓝句级划线',
          page: 1,
        );

        // State 3: explicit bookmark + floor note (no highlights)
        final p3 = mkPost('p3', 3, '三楼整楼收藏并带整楼批注。');
        await store.savePostNote(
          threadId: 't_d1',
          threadTitle: 'D1 母卡测试主题',
          boardId: '2',
          boardName: 'Discovery',
          post: p3,
          noteText: '三楼整楼批注内容',
          page: 1,
        );

        // State 4: pure whole-floor bookmark (no note, no highlights)
        final p4 = mkPost('p4', 4, '四楼纯整楼收藏快照正文。');
        await store.savePostNote(
          threadId: 't_d1',
          threadTitle: 'D1 母卡测试主题',
          boardId: '2',
          boardName: 'Discovery',
          post: p4,
          page: 1,
        );
      });

      await tester.binding.setSurfaceSize(const Size(1180, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            notesMarkdownExportBridgeProvider.overrideWithValue(fakeBridge),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: CollectionsPage(embeddedInDesktopWorkbench: true),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      // Switch to Tab 1 (`楼层笔记`).
      await tester.tap(find.byKey(const Key('collections_tab_notes')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      // Verify spectrum bar, quick filter rail, and all 4 floor states coexist.
      expect(
        find.byKey(const ValueKey<String>('note_book_spectrum_t_d1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('collections_notes_quick_filter_rail')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('d1_floor_note_bar_p1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('d1_highlight_subrow_hl-d1-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('d1_highlight_subrow_hl-d1-2')),
        findsOneWidget,
      );
      expect(find.text('三楼整楼批注内容'), findsOneWidget);
      expect(find.text('四楼纯整楼收藏快照正文。'), findsOneWidget);

      for (final source in ['ai', 'user']) {
        await tester.tap(find.byKey(Key('notes_rail_origin_$source')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('d1_highlight_subrow_hl-d1-1')),
          source == 'user' ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const Key('d1_highlight_subrow_hl-d1-2')),
          source == 'ai' ? findsOneWidget : findsNothing,
        );
      }

      // Filter by `整楼` hides implicit-only floor p2 while keeping p1/p3/p4.
      await tester.tap(find.byKey(const Key('notes_rail_explicit')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_p2')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_p1')),
        findsOneWidget,
      );

      // Filter by color `c4` shows only p2.
      await tester.tap(find.byKey(const Key('notes_rail_color_c4')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_p2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_p1')),
        findsNothing,
      );

      // Reset to `全部` and open Markdown export sheet from folio header.
      await tester.tap(find.byKey(const Key('notes_rail_all')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey<String>('note_book_export_md_t_d1')),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(
        find.byKey(const Key('notes_markdown_export_sheet')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('notes_markdown_copy_btn')));
      await tester.pump();
      expect(fakeBridge.copiedMarkdown, isNotNull);
      expect(fakeBridge.copiedMarkdown, isNot(contains('==')));
      expect(fakeBridge.copiedMarkdown, contains('- 🔴 重点句甲'));
      expect(fakeBridge.copiedMarkdown, contains('  - 句批注甲'));
      expect(fakeBridge.copiedMarkdown, contains('- ✦ 青蓝句级划线'));
      expect(fakeBridge.copiedMarkdown, contains('> **整楼批注**：一楼整楼总评'));

      await tester.tap(find.byKey(const Key('notes_markdown_save_btn')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      expect(fakeBridge.savedMarkdown, equals(fakeBridge.copiedMarkdown));
      expect(fakeBridge.savedSuggestedFileName, endsWith('.md'));
      expect(
        find.byKey(const Key('notes_markdown_export_status')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.close();
    },
  );

  testWidgets(
    'Mobile compact reader opens highlight directory from view-filter menu, dims non-matching floors, and keeps highlights when unbookmarking',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final p1 = Post(
        id: 'p1',
        sortKey: 1,
        floor: 1,
        authorId: 'u1',
        authorName: '楼主',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('手机端第一楼核心论点与完整划线验证。')]),
        ]),
        rawHtml: '<p>手机端第一楼核心论点与完整划线验证。</p>',
        contentHash: 'mh1',
      );
      final p2 = Post(
        id: 'p2',
        sortKey: 2,
        floor: 2,
        authorId: 'u2',
        authorName: '读者二',
        postedAt: now.add(const Duration(minutes: 5)),
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('手机端第二楼普通回复无划线。')]),
        ]),
        rawHtml: '<p>手机端第二楼普通回复无划线。</p>',
        contentHash: 'mh2',
      );
      final page = ThreadPage(
        threadId: 't_mob',
        boardId: '2',
        title: '手机端双端走查验收帖',
        page: 1,
        totalPages: 1,
        posts: <Post>[p1, p2],
      );
      final harness = await _buildHarness(tester, <int, ThreadPage>{1: page});

      // Floor 1 has BOTH explicit bookmark AND a c2 highlight.
      await harness.deps.collectionsStore.savePostNote(
        threadId: 't_mob',
        threadTitle: '手机端双端走查验收帖',
        boardId: '2',
        boardName: 'Discovery',
        post: p1,
        page: 1,
        explicitBookmark: true,
      );
      await harness.deps.collectionsStore.upsertHighlight(
        id: 'hl-mob-c2',
        threadId: 't_mob',
        threadTitle: '手机端双端走查验收帖',
        boardId: '2',
        boardName: 'Discovery',
        post: p1,
        color: HighlightColor.c2,
        blockIndex: 0,
        startOffset: 6,
        endOffset: 10,
        exactText: '核心论点',
        noteText: '手机端句批注',
        page: 1,
      );

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: 't_mob',
                  locator: PageNumber(1),
                  initialTitle: '手机端双端走查验收帖',
                  boardId: '2',
                ),
                isWide: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Mobile view-filter menu exposes highlight directory directly.
      await tester.tap(find.byKey(const Key('reader_view_filter_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(
        find.byKey(const Key('reader_view_filter_option_directory')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('reader_view_filter_option_directory')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const Key('minimap_bookmark_directory')),
        findsOneWidget,
      );

      // Select c2 color -> p2 dims on mobile canvas too.
      await tester.tap(find.byKey(const Key('minimap_dir_color_c2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.byKey(const Key('reader_color_focus_banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('floor_dimmed_p2')),
        findsOneWidget,
      );

      // Close directory via tapping the highlight row -> expands A2 drawer.
      await tester.tap(find.byKey(const Key('minimap_dir_hl_hl-mob-c2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const Key('highlight_a2_drawer_hl-mob-c2')),
        findsOneWidget,
      );

      // Clear color focus.
      await tester.tap(find.byKey(const Key('reader_color_focus_clear')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.byKey(const ValueKey<String>('floor_dimmed_p2')),
        findsNothing,
      );

      // 2. Tapping bookmark icon on floor 1 (which has highlights) shows
      //    `取消整楼书签` guardrail and preserves highlights when tapped.
      await tester.tap(find.byKey(const ValueKey<String>('floor_bookmark_p1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('取消整楼书签'), findsOneWidget);
      await tester.tap(find.byKey(const Key('post_note_guardrail_remove')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      final remainingHls = await tester.runAsync(
        () => harness.deps.collectionsStore.loadHighlightsForPost('p1'),
      );
      expect(remainingHls, hasLength(1));
      expect(remainingHls!.first.id, 'hl-mob-c2');
      final notesAfter = await tester.runAsync(
        () => harness.deps.collectionsStore.watchThreadPostNotes('t_mob').first,
      );
      expect(notesAfter, hasLength(1));
      expect(notesAfter!.first.explicitBookmark, isFalse);
      expect(tester.takeException(), isNull);
      await harness.close();
    },
  );

  testWidgets(
    'Mobile Collections Tab 1 renders D1 cards at 320dp + 1.5x with zero overflow and opens B1 snapshot sheet on highlight tap',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final p1 = Post(
        id: 'mp1',
        sortKey: 1,
        floor: 1,
        authorId: 'u1',
        authorName: '极窄屏测试作者名字很长',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('移动极窄屏高亮验证句子：这里有完整句级划线和批注。')]),
        ]),
        rawHtml: '<p>移动极窄屏高亮验证句子：这里有完整句级划线和批注。</p>',
        contentHash: 'mch1',
      );
      final harness = await _buildHarness(tester, const <int, ThreadPage>{});
      await harness.deps.collectionsStore.savePostNote(
        threadId: 't_mob_d1',
        threadTitle: '移动 320dp + 1.5x 极窄屏楼层母卡与 B1 抽屉走查',
        boardId: '2',
        boardName: 'Discovery',
        post: p1,
        page: 1,
        noteText: '整楼总评也要在极窄屏不溢出',
        explicitBookmark: true,
      );
      await harness.deps.collectionsStore.upsertHighlight(
        id: 'hl-m-1',
        threadId: 't_mob_d1',
        threadTitle: '移动 320dp + 1.5x 极窄屏楼层母卡与 B1 抽屉走查',
        boardId: '2',
        boardName: 'Discovery',
        post: p1,
        color: HighlightColor.c3,
        blockIndex: 0,
        startOffset: 0,
        endOffset: 10,
        exactText: '移动极窄屏高亮验证句',
        noteText: '点击本条直接展开 B1 抽屉内的段下批注',
        page: 1,
      );

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(body: CollectionsPage()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('collections_tab_notes')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const Key('collections_notes_quick_filter_rail')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('d1_highlight_subrow_hl-m-1')),
        findsOneWidget,
      );

      // Tap highlight sub-row -> opens B1 mobile sheet with A2 drawer auto-expanded.
      await tester.tap(
        find.byKey(const ValueKey<String>('d1_highlight_subrow_hl-m-1')),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(
        find.byKey(const Key('b1_snapshot_draggable_sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('highlight_a2_drawer_hl-m-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.close();
    },
  );

  test(
    'mapRenderSelectionToCanonicalBlock maps repeated characters accurately across WidgetSpans (emoji & T2-B spine)',
    () {
      // Canonical text: "前的是中是后的" (length 7)
      // Rendered: [Text "前的"(0..2)] [Emoji U+FFFC(2..3)] [Text "是中"(3..5)]
      //           [T2-B WidgetSpan for '是'(5..6)] [Text "后的"(6..8)]
      const canonical = '前的是中是后的';
      const segments = <HighlightRenderSpanSegment>[
        (renderStart: 0, renderEnd: 2, canonicalStart: 0, canonicalEnd: 2),
        (renderStart: 3, renderEnd: 5, canonicalStart: 2, canonicalEnd: 4),
        (renderStart: 5, renderEnd: 6, canonicalStart: 4, canonicalEnd: 5),
        (renderStart: 6, renderEnd: 8, canonicalStart: 5, canonicalEnd: 7),
      ];
      // Selecting the LAST '的' (render offset 7..8 -> canonical offset 6..7)
      final lastDe = mapRenderSelectionToCanonicalBlock(
        postId: 'p2',
        blockIndex: 1,
        canonicalBlockText: canonical,
        segments: segments,
        rawStart: 7,
        rawEnd: 8,
      );
      expect(lastDe, isNotNull);
      expect(lastDe!.postId, 'p2');
      expect(lastDe.blockIndex, 1);
      expect(lastDe.startOffset, 6);
      expect(lastDe.endOffset, 7);
      expect(lastDe.exactText, '的');
      expect(lastDe.prefix, '前的是中是后');

      // Selecting the SECOND '是' (WidgetSpan at render 5..6 -> canonical 4..5)
      final secondShi = mapRenderSelectionToCanonicalBlock(
        postId: 'p2',
        blockIndex: 1,
        canonicalBlockText: canonical,
        segments: segments,
        rawStart: 5,
        rawEnd: 6,
      );
      expect(secondShi, isNotNull);
      expect(secondShi!.startOffset, 4);
      expect(secondShi.endOffset, 5);
      expect(secondShi.exactText, '是');
    },
  );

  testWidgets(
    'Feed note count badge navigates to Me -> Collections Tab 1 (navTab=2), NEVER Intelligence Hub (navTab=1)',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final thread = ThreadSummary(
        id: 't_badge_3',
        boardId: '2',
        title: '说实话，现在日常你还用钢笔写字吗？',
        authorName: '电饭煲',
        authorId: 'u1',
        createdDate: now,
        replyCount: 26,
        viewCount: 300,
        lastPostAt: now,
        lastPosterName: 'Nihil',
      );
      final harness = await _buildHarness(
        tester,
        const <int, ThreadPage>{},
        threads: <ThreadSummary>[thread],
      );
      for (var i = 1; i <= 3; i++) {
        await harness.deps.collectionsStore.savePostNote(
          threadId: thread.id,
          threadTitle: thread.title,
          boardId: thread.boardId,
          boardName: 'Discovery',
          post: Post(
            id: 'bp_$i',
            sortKey: i,
            floor: i,
            authorId: 'u$i',
            authorName: '读者$i',
            postedAt: now,
            content: Content(<Block>[
              TextBlock(<Inline>[TextRun('第$i楼钢笔心得')]),
            ]),
            rawHtml: '<p>第$i楼钢笔心得</p>',
            contentHash: 'bh_$i',
          ),
          page: 1,
        );
      }

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(harness.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: harness.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: EditorialFeedPane(isWide: false, onOpenThread: (_) {}),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final badgeFinder = find.byKey(
        ValueKey<String>('favorite_note_badge_${thread.id}'),
      );
      expect(badgeFinder, findsOneWidget);
      await tester.tap(badgeFinder);
      await tester.pump();

      // Must switch to Me tab (2) -> Collections section -> Tab 1 focused on thread
      // with returnTarget = feed!
      expect(container.read(activeNavTabProvider), 2);
      expect(
        container.read(meWorkspaceSectionProvider),
        MeWorkspaceSection.collections,
      );
      final intent = container.read(collectionsLaunchIntentProvider);
      expect(intent, isNotNull);
      expect(intent!.initialTabIndex, 1);
      expect(intent.focusThreadId, thread.id);
      expect(intent.returnTarget, CollectionsReturnTarget.feed);
      await harness.close();
    },
  );

  testWidgets(
    'AI selection streams inline, cancels, saves on stop, reuses id and hands off to Studio',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final p1 = Post(
        id: 'mp_body_1',
        sortKey: 1,
        floor: 1,
        authorId: 'u1',
        authorName: '楼主甲',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('手机长按正文应该触发选区划线工具栏，绝不弹出楼层操作菜单。')]),
        ]),
        rawHtml: '<p>body</p>',
        contentHash: 'mb1',
      );
      final page = ThreadPage(
        threadId: 't_mob_lp',
        boardId: '2',
        title: '长按手势分工测试帖',
        page: 1,
        totalPages: 1,
        posts: <Post>[p1],
      );
      final harness = await _buildHarness(tester, <int, ThreadPage>{1: page});

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final model = _SelectionModel();
      var opened = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            selectionExplainServiceProvider.overrideWithValue(
              SelectionExplainService(
                request: EditorialRequest(
                  provider: model,
                  usageLedger: model,
                  model: 'test',
                ),
              ),
            ),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ThreadReaderPane(
                onOpenAiQa: () {
                  opened = true;
                },
                selection: const ThreadSelection(
                  threadId: 't_mob_lp',
                  locator: PageNumber(1),
                  initialTitle: '长按手势分工测试帖',
                  boardId: '2',
                ),
                isWide: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));

      // 1. Long-pressing inside post prose -> opens highlight selection bar, NOT floor action sheet!
      final bodyTextFinder = find.textContaining('手机长按正文应该触发选区划线工具栏');
      expect(bodyTextFinder, findsOneWidget);
      await tester.longPressAt(tester.getCenter(bodyTextFinder));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('复制本楼纯文本'), findsNothing);
      expect(
        find.byKey(const Key('highlight_selection_toolbar')),
        findsOneWidget,
      );

      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ThreadReaderPane)),
      );
      final brush = scope.read(appSettingsProvider).lastHighlightColorKey;
      Future<void> tick() async {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }

      Future<List<LocalPostHighlight>> rows() async => (await tester.runAsync(
        () => harness.deps.collectionsStore.loadHighlightsForPost(p1.id),
      ))!;
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)));
        await tick();
      }

      Future<void> selectAgain() async {
        await tester.longPressAt(tester.getCenter(bodyTextFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tap('highlight_toolbar_ai_explain_btn');
      }

      final drawer = find.byType(HighlightInlineAnnotationDrawer);
      String id() =>
          tester.widget<HighlightInlineAnnotationDrawer>(drawer).highlight.id;
      await tap('highlight_toolbar_ai_explain_btn');
      expect(drawer, findsOneWidget);
      expect(
        find.descendant(of: drawer, matching: find.byType(EditorialAiHairline)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: drawer, matching: find.byType(TextField)),
        findsNothing,
      );
      expect(await rows(), isEmpty);
      await tap('highlight_stop_${id()}');
      expect(model.token.isCancelled, isTrue);
      expect(await rows(), isEmpty);
      expect(drawer, findsNothing);

      await selectAgain();
      model.output.addError(const LlmNetworkException('offline'));
      await tick();
      expect(await rows(), isEmpty);
      expect(drawer, findsNothing);
      await selectAgain();
      final key = id();
      final firstToken = model.token;
      await tap('highlight_mode_check_$key');
      expect(firstToken.isCancelled, isTrue);
      expect(id(), key);
      await tap('highlight_mode_explain_$key');
      expect(await rows(), isEmpty);
      model.output.add(const LlmChunk(text: '**术语**解释'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 41));
      expect(find.text('术语解释', findRichText: true), findsOneWidget);
      expect(find.text('**术语**解释'), findsNothing);
      expect(await rows(), isEmpty);
      await model.output.close();
      await tick();
      final saved = (await rows()).single;
      expect(saved.id, key);
      expect(saved.origin, HighlightOrigin.ai);
      expect(saved.color, HighlightColor.c4);
      expect(saved.aiMode, 'explain');
      expect(scope.read(appSettingsProvider).lastHighlightColorKey, brush);
      await tap('highlight_mode_simplify_$key');
      model.output.add(const LlmChunk(text: '简单说'));
      await tester.pump();
      await tap('highlight_stop_$key');
      expect(model.token.isCancelled, isTrue);
      final updated = (await rows()).single;
      expect(updated.id, key);
      expect(updated.noteText, '简单说');
      expect(updated.aiMode, 'simplify');
      await tap('highlight_mode_check_$key');
      expect(
        scope.read(readerKeyboardHandleProvider).handleHighlightEscape!(),
        isTrue,
      );
      expect(model.token.isCancelled, isTrue);
      await tick();
      expect((await rows()).single, updated);
      final body = tester
          .widgetList<PostContentView>(find.byType(PostContentView))
          .firstWhere((w) => w.postId == p1.id);
      body.onTapHighlight!(updated);
      await tick();
      await tap('highlight_drawer_edit_$key');
      final input = find.byKey(Key('highlight_drawer_input_$key'));
      await tester.enterText(input, '   ');
      await tester.pump();
      expect(
        tester
            .widget<EditorialButton>(
              find.byKey(Key('highlight_drawer_save_$key')),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(input, '暂不保存');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tick();
      expect(drawer, findsOneWidget);
      expect(input, findsNothing);
      await tap('highlight_drawer_edit_$key');
      await tester.enterText(input, '简单说，加一点想法');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tick();
      expect((await rows()).single.noteText, '简单说，加一点想法');
      final messenger = tester.binding.defaultBinaryMessenger;
      final clipboard = Completer<void>();
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          await clipboard.future;
          throw PlatformException(code: 'unavailable');
        }
        return null;
      });
      try {
        await tap('highlight_drawer_copy_$key');
        expect(find.text('已复制划线原句与批注'), findsNothing);
        clipboard.complete();
        await tick();
        expect(find.text('复制失败，请重试'), findsOneWidget);
        expect(find.text('已复制划线原句与批注'), findsNothing);
      } finally {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      }
      await tap('highlight_studio_$key');
      expect(opened, isTrue);
      final intent = scope.read(aiStudioLaunchIntentProvider)!;
      expect(intent.startInQa, isTrue);
      expect(intent.focusedPostId, p1.id);
      expect(intent.focusedFloor, 1);
      expect(intent.prefilledQuestion, contains(saved.exactText));
      expect(intent.prefilledQuestion, contains('简单说，加一点想法'));
      await tap('highlight_drawer_delete_$key');
      expect(await rows(), isEmpty);
      await tap('reader_bookmark_toast_secondary');
      expect((await rows()).single.aiMode, 'simplify');
      // Selecting the same quote again must resolve the original ID.
      await selectAgain();
      expect(id(), key);
      await tap('highlight_drawer_collapse_$key');
      expect(model.token.isCancelled, isTrue);
      expect((await rows()).single.noteText, '简单说，加一点想法');

      // Upgrade an ordinary underline directly from its quick strip.
      final store = harness.deps.collectionsStore;
      final line = await tester.runAsync(
        () => store.upsertHighlight(
          id: 'ordinary',
          threadId: page.threadId,
          threadTitle: '测试',
          boardId: '2',
          post: p1,
          color: HighlightColor.c1,
          blockIndex: 0,
          startOffset: 0,
          endOffset: 2,
          exactText: '手机',
        ),
      );
      await tick();
      body.onTapHighlight!(line!);
      await tick();
      await tap('highlight_quick_ai_explain_ordinary');
      expect(id(), 'ordinary');
      model.output.add(const LlmChunk(text: '手机是移动电话。'));
      await model.output.close();
      await tick();
      final upgraded = await rows();
      expect(upgraded, hasLength(2));
      expect(upgraded.singleWhere((row) => row.id == 'ordinary').isAi, isTrue);
      expect(scope.read(appSettingsProvider).lastHighlightColorKey, brush);
      await tap('highlight_mode_simplify_ordinary');
      // An edit in the snapshot desk while the model is working wins.
      await tester.runAsync(
        () => store.updateHighlightNote('ordinary', '另一处刚保存的文字'),
      );
      await tick();
      model.output.add(const LlmChunk(text: '旧任务的结果'));
      await model.output.close();
      await tick();
      expect(
        (await rows()).singleWhere((h) => h.id == 'ordinary').noteText,
        '另一处刚保存的文字',
      );
      expect(find.text('划线已变更，本次解读未保存'), findsOneWidget);
      expect(find.text('旧任务的结果'), findsNothing);
      await tap('highlight_mode_check_ordinary');
      final inFlight = model.token;
      await harness.close();
      expect(inFlight.isCancelled, isTrue);
    },
  );

  testWidgets(
    'Mobile reader: long-pressing post prose triggers highlight selection toolbar (not floor menu), while long-pressing floor header opens floor menu',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final p1 = Post(
        id: 'mp_body_1',
        sortKey: 1,
        floor: 1,
        authorId: 'u1',
        authorName: '楼主甲',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('手机长按正文应该触发选区划线工具栏，绝不弹出楼层操作菜单。')]),
        ]),
        rawHtml: '<p>body</p>',
        contentHash: 'mb1',
      );
      final page = ThreadPage(
        threadId: 't_mob_lp',
        boardId: '2',
        title: '长按手势分工测试帖',
        page: 1,
        totalPages: 1,
        posts: <Post>[p1],
      );
      final harness = await _buildHarness(tester, <int, ThreadPage>{1: page});

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: 't_mob_lp',
                  locator: PageNumber(1),
                  initialTitle: '长按手势分工测试帖',
                  boardId: '2',
                ),
                isWide: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));

      // 1. Long-pressing inside post prose -> opens highlight selection bar, NOT floor action sheet!
      final bodyTextFinder = find.textContaining('手机长按正文应该触发选区划线工具栏');
      expect(bodyTextFinder, findsOneWidget);
      await tester.longPressAt(tester.getCenter(bodyTextFinder));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('复制本楼纯文本'), findsNothing);
      expect(
        find.byKey(const Key('highlight_selection_toolbar')),
        findsOneWidget,
      );

      // Long-pressing floor header (non-body chrome) -> opens floor action sheet.
      final headerFinder = find.byKey(
        const ValueKey<String>('floor_header_mp_body_1'),
      );
      expect(headerFinder, findsOneWidget);
      await tester.longPressAt(tester.getCenter(headerFinder));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(find.text('复制本楼纯文本'), findsOneWidget);
      await harness.close();
    },
  );

  testWidgets(
    'Highlighting a common character ("的") in a later floor anchors to the EXACT selected post and offset, never the first occurrence',
    (tester) async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final p1 = Post(
        id: 'p_early',
        sortKey: 1,
        floor: 1,
        authorId: 'u1',
        authorName: '一楼',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('这是一楼的开头，这里有很多的“的”字。')]),
        ]),
        rawHtml: '<p>1</p>',
        contentHash: 'ce1',
      );
      final p2 = Post(
        id: 'p_later',
        sortKey: 2,
        floor: 2,
        authorId: 'u2',
        authorName: '二楼',
        postedAt: now.add(const Duration(minutes: 2)),
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('前面的字不是目标，最后的字才是：好的')]),
        ]),
        rawHtml: '<p>2</p>',
        contentHash: 'ce2',
      );
      final page = ThreadPage(
        threadId: 't_exact_pos',
        boardId: '2',
        title: '精确位置划线验证帖',
        page: 1,
        totalPages: 1,
        posts: <Post>[p1, p2],
      );
      final harness = await _buildHarness(tester, <int, ThreadPage>{1: page});

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(harness.deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: harness.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: 't_exact_pos',
                  locator: PageNumber(1),
                  initialTitle: '精确位置划线验证帖',
                  boardId: '2',
                ),
                isWide: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));

      // Drag-select ONLY the very last character '的' at the end of floor 2
      // (`p_later`, whose text is "前面的字不是目标，最后的字才是：好的").
      final p2Render = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .firstWhere(
            (rp) => rp.text.toPlainText().contains('前面的字不是目标，最后的字才是：好的'),
          );
      final textLen = p2Render.text.toPlainText().length;
      final boxes = p2Render.getBoxesForSelection(
        TextSelection(baseOffset: textLen - 1, extentOffset: textLen),
      );
      expect(boxes, isNotEmpty);
      final lastGlyphRect = boxes.last.toRect();
      final startGlobal = p2Render.localToGlobal(
        Offset(lastGlyphRect.left + 1, lastGlyphRect.center.dy),
      );
      final endGlobal = p2Render.localToGlobal(
        Offset(lastGlyphRect.right - 1, lastGlyphRect.center.dy),
      );
      final gesture = await tester.startGesture(
        startGlobal,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(endGlobal);
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // Right-click on the active selection to open HighlightSelectionFloatingBar.
      await tester.tapAt(
        Offset((startGlobal.dx + endGlobal.dx) / 2, startGlobal.dy),
        buttons: 2,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));

      expect(
        find.byKey(const Key('highlight_selection_toolbar')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('highlight_toolbar_dot_c2')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      final savedAll = await tester.runAsync(
        () => harness.deps.collectionsStore
            .watchHighlightsForThread('t_exact_pos')
            .first,
      );
      expect(savedAll, hasLength(1));
      final hl = savedAll!.first;
      // MUST belong to p_later (floor 2), NOT p_early (floor 1),
      // and MUST be at offset 17..18 ('的'), NOT the earlier '的' at offset 2..3!
      expect(hl.postId, 'p_later');
      expect(hl.blockIndex, 0);
      expect(hl.startOffset, 17);
      expect(hl.endOffset, 18);
      expect(hl.exactText, '的');
      expect(hl.prefix, '前面的字不是目标，最后的字才是：好');
      await harness.close();
    },
  );

  testWidgets(
    'Collections deep link scrolls to target thread book card and Back returns to originating surface (Feed / Reader)',
    (tester) async {
      final harness = await _buildHarness(tester, const <int, ThreadPage>{});
      final baseTime = DateTime.utc(2026, 12, 10, 10, 0);

      // Seed 14 distinct threads where the target thread sits in the middle
      // (index 7, well below the initial fold, with 6 books below it so it
      // has full scroll headroom to align flush with the top edge of the list).
      for (var i = 0; i < 14; i++) {
        final tid = i == 7 ? 't_target_deep' : 't_book_$i';
        final savedAt = baseTime.subtract(Duration(hours: i));
        await harness.deps.collectionsStore.savePostNote(
          threadId: tid,
          threadTitle: i == 7 ? '目标书册：钢笔与纸张考据' : '占位书册 #$i 帖子标题',
          boardId: '2',
          boardName: 'Discovery',
          post: Post(
            id: 'p_deep_$i',
            sortKey: 1,
            floor: 1,
            authorId: 'u$i',
            authorName: '作者$i',
            postedAt: savedAt,
            content: Content(<Block>[
              TextBlock(<Inline>[
                TextRun(
                  '这是第 $i 本书册的较长正文摘录内容，用于撑开列表高度确保目标书册初始位于首屏以下且下方仍有足够滚动空间。',
                ),
              ]),
            ]),
            rawHtml: '<p>书册 $i</p>',
            contentHash: 'h_deep_$i',
          ),
          page: 1,
        );
      }

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(harness.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: harness.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Launch with returnTarget = feed focusing the middle book (index 7).
      container
          .read(collectionsLaunchIntentProvider.notifier)
          .set(
            const CollectionsLaunchIntent(
              initialTabIndex: 1,
              focusThreadId: 't_target_deep',
              returnTarget: CollectionsReturnTarget.feed,
            ),
          );
      var returnedToFeed = 0;
      var normalBack = 0;

      await tester.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: CollectionsPage(
                onBack: () => normalBack++,
                onReturnToFeed: () => returnedToFeed++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 140)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 160));

      // Target book card must be scrolled right to the TOP edge of the grouped list!
      final listRect = tester.getRect(
        find.byKey(const Key('collections_grouped_notes_list')),
      );
      final targetBookFinder = find.byKey(
        const ValueKey<String>('note_book_card_t_target_deep'),
      );
      expect(targetBookFinder, findsOneWidget);
      final rect = tester.getRect(targetBookFinder);
      expect((rect.top - listRect.top).abs(), lessThanOrEqualTo(16.0));

      // Tapping Back must return directly to Feed (not Me overview).
      await tester.tap(find.byKey(const Key('collections_back_btn')));
      await tester.pump();
      expect(returnedToFeed, 1);
      expect(normalBack, 0);

      await harness.close();
    },
  );

  testWidgets(
    'Reader Copy button clears text selection state and mobile IME keeps inline highlight annotation drawer visible',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final now = DateTime.utc(2026, 12, 10, 9, 0);
      final posts = <Post>[
        for (var i = 1; i <= 8; i++)
          Post(
            id: 'ime_p_$i',
            sortKey: i,
            floor: i,
            authorId: 'u$i',
            authorName: '读者$i',
            postedAt: now.add(Duration(minutes: i)),
            content: Content(<Block>[
              TextBlock(<Inline>[
                TextRun(
                  i == 1
                      ? '这是用于验证长按复制后选区自动清除的关键示例句子，请检查复制后高亮消失。'
                      : '第$i楼较长的正文段落内容，用于在移动端视口底部展开批注抽屉并验证弹出软键盘时输入框不被遮挡。',
                ),
              ]),
            ]),
            rawHtml: '<p>第$i楼</p>',
            contentHash: 'ime_h_$i',
          ),
      ];
      final page = ThreadPage(
        threadId: 't_copy_ime',
        boardId: '2',
        title: '复制清除选区与移动端软键盘防遮挡测试帖',
        page: 1,
        totalPages: 1,
        posts: posts,
      );
      final harness = await _buildHarness(tester, <int, ThreadPage>{1: page});
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(harness.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: harness.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var imeBottom = 0.0;
      late StateSetter setImeState;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: StatefulBuilder(
            builder: (ctx, setLocal) {
              setImeState = setLocal;
              return MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 760),
                  viewInsets: EdgeInsets.only(bottom: imeBottom),
                ),
                child: MaterialApp(
                  theme: DejavuThemeFactory.materialTheme(
                    DejavuThemeTokens.xuanPaper,
                  ),
                  home: const Scaffold(
                    resizeToAvoidBottomInset: true,
                    body: ThreadReaderPane(
                      selection: ThreadSelection(
                        threadId: 't_copy_ime',
                        locator: PageNumber(1),
                        initialTitle: '复制清除选区与移动端软键盘防遮挡测试帖',
                      ),
                      isWide: false,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 140)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));

      // 1. Long-press prose -> toolbar appears -> tap Copy -> selection clears.
      final proseFinder = find.textContaining('这是用于验证长按复制后选区自动清除的关键示例句子');
      expect(proseFinder, findsOneWidget);
      await tester.longPressAt(tester.getCenter(proseFinder));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(
        find.byKey(const Key('highlight_selection_toolbar')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('highlight_toolbar_copy_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.byKey(const Key('highlight_selection_toolbar')),
        findsNothing,
      );
      // Confirm SelectableRegion selection itself was cleared (Copy is no longer
      // enabled, only SelectAll remains when selection is collapsed/empty).
      final selState = tester.state<SelectableRegionState>(
        find.byType(SelectableRegion).first,
      );
      expect(
        selState.contextMenuButtonItems.any(
          (item) => item.type == ContextMenuButtonType.copy,
        ),
        isFalse,
      );
      await tester.longPressAt(tester.getCenter(proseFinder));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const Key('highlight_toolbar_annotate_btn')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // Simulate soft keyboard rising 300px from the bottom.
      setImeState(() => imeBottom = 300.0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Inline annotation input & Save button must remain completely above the IME (y <= 760 - 300 = 460).
      final inputFinder = find.byType(TextField);
      expect(inputFinder, findsOneWidget);
      final inputRect = tester.getRect(inputFinder);
      expect(inputRect.bottom, lessThanOrEqualTo(460.0));
      expect(find.text('保存'), findsOneWidget);
      final saveRect = tester.getRect(find.text('保存'));
      expect(saveRect.bottom, lessThanOrEqualTo(460.0));

      await harness.close();
    },
  );
}
