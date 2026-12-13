import 'dart:convert';
import 'dart:io';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/debug/content_ir_skeleton.dart';
import 'package:dejavu/core/debug/debug_hub.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feedback/editorial_error_recovery.dart';
import 'package:dejavu/features/feedback/quick_feedback_popover.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _FeedbackStubAdapter implements ForumAdapter, ForumLinkResolver {
  _FeedbackStubAdapter(this.pages, {this.throwOnLinkResolve = false});

  final Map<int, ThreadPage> pages;
  final bool throwOnLinkResolve;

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
  Future<List<Board>> fetchBoards() async => const <Board>[
    Board(id: '2', name: 'Discovery'),
  ];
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
    threads: const <ThreadSummary>[],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => pages[1]!;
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
  @override
  ForumLinkTarget? resolveForumLink(String rawUrl) {
    if (throwOnLinkResolve) {
      throw RangeError.range(0, 1, 1, 'end');
    }
    return null;
  }
}

Future<AppDependencies> _makeDeps(ForumAdapter adapter, {DebugHub? hub}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
    maxRateLimitRetries: 0,
  );
  final repo = ForumRepository(adapter: adapter, db: db, scheduler: scheduler);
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
    avatarCache: AvatarDiskCache(null),
    prefs: prefs,
    secretStore: MemorySecretStore(),
    debugHub: hub,
  );
}

Post _samplePost({
  required String id,
  required int floor,
  required List<Block> blocks,
}) => Post(
  id: id,
  sortKey: int.parse(id),
  floor: floor,
  authorName: 'tester_$floor',
  authorId: '$floor',
  postedAt: DateTime.utc(2026, 12, 13, 8, floor),
  content: Content(blocks),
  rawHtml: '',
  contentHash: 'hash_$id',
);

void main() {
  test(
    'DebugHub persists scrubbed crash ring across restart, caps at 20, and acknowledges cleanly',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu-crash-ring-');
      addTearDown(() => dir.delete(recursive: true));
      final ringFile = File('${dir.path}/crash_ring.jsonl');

      final hub1 = DebugHub(crashRingFile: ringFile)
        ..configuredSecret = 'my-secret-api-token'
        ..updateActiveContext(
          const DiagnosticViewContext(
            route: '/thread/3480353',
            threadId: '3480353',
            page: 1,
            totalPages: 1,
            postId: '75019320',
            floor: 19,
          ),
        );

      for (var i = 0; i < 25; i++) {
        hub1.recordError(
          'RangeError #$i Bearer topsecret my-secret-api-token',
          StackTrace.fromString(
            '#0 DiscuzForumLinkParser._sanitizeRawInput (forum_link_parser.dart:270)\n'
            'sk-leak-in-stack',
          ),
          source: 'flutter',
        );
      }

      final persistedLines = (await ringFile.readAsLines())
          .where((l) => l.trim().isNotEmpty)
          .toList();
      expect(persistedLines.length, DebugHub.maxPersistedCrashes);
      for (final line in persistedLines) {
        expect(line, isNot(contains('topsecret')));
        expect(line, isNot(contains('my-secret-api-token')));
        expect(line, isNot(contains('sk-leak')));
      }

      // Simulate cold start in a fresh DebugHub instance.
      final hub2 = DebugHub(crashRingFile: ringFile);
      await hub2.loadPersistedCrashes();
      final pending = hub2.pendingPreviousSessionCrash;
      expect(pending, isNotNull);
      expect(pending!.fromPreviousSession, isTrue);
      expect(pending.threadId, '3480353');
      expect(pending.floor, 19);
      expect(pending.stackTrace, contains('DiscuzForumLinkParser'));

      final compact = hub2.buildCompactFeedbackText(
        symptom: '页面白屏/崩溃',
        note: '含 ``` 嵌套代码块与 Bearer secret123',
      );
      expect(compact, contains('tid=3480353'));
      expect(compact, contains('DiscuzForumLinkParser'));
      expect(compact, isNot(contains('secret123')));
      expect(compact, isNot(contains('```')));

      await hub2.acknowledgePreviousSessionCrashes();
      expect(hub2.pendingPreviousSessionCrash, isNull);
      expect((await ringFile.readAsString()).trim(), isEmpty);
    },
  );

  test(
    'ContentIrSkeleton captures punctuation/link shape without leaking prose',
    () {
      final post = _samplePost(
        id: '75019320',
        floor: 19,
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun('" 秘密私密正文内容 '),
            TextRun(
              'https://meta.appinn.net/t/topic/97413?token=secret',
              href: 'https://meta.appinn.net/t/topic/97413?token=secret',
            ),
            TextRun(' "'),
          ]),
        ],
      );
      final summary = ContentIrSkeleton.compactSummary(post);
      expect(summary, contains('#19:'));
      expect(summary, contains('meta.appinn.net'));
      expect(summary, contains('single_punct(")'));
      expect(summary, isNot(contains('秘密私密正文内容')));
      expect(summary, isNot(contains('secret')));

      final jsonStr = jsonEncode(ContentIrSkeleton.forPost(post));
      expect(jsonStr, contains('single_punct(\\")'));
      expect(jsonStr, isNot(contains('秘密私密正文内容')));
      expect(jsonStr, isNot(contains('secret')));
    },
  );

  testWidgets(
    'EditorialErrorRecoveryCard replaces grey error box and copies scrubbed feedback',
    (WidgetTester tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final hub = DebugHub()
        ..updateActiveContext(
          const DiagnosticViewContext(
            route: '/thread/3480353',
            threadId: '3480353',
            page: 1,
            floor: 19,
          ),
        );
      hub.recordError(
        'RangeError (end): Invalid value: Only valid value is 1: 0',
        StackTrace.fromString(
          '#0 _sanitizeRawInput (forum_link_parser.dart:270)',
        ),
        source: 'flutter',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: EditorialErrorRecoveryCard(
            details: FlutterErrorDetails(
              exception: RangeError.range(0, 1, 1, 'end'),
              stack: StackTrace.fromString('#0 testFrame'),
            ),
            debugHub: hub,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('editorial_error_recovery_card')),
        findsOneWidget,
      );
      expect(find.text('这一页排版时遇到了意外'), findsOneWidget);
      expect(find.text('tid=3480353 · P1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('error_recovery_copy_btn')));
      await tester.pump();

      expect(copiedText, isNotNull);
      expect(copiedText, contains('[Dejavu 反馈 · 页面白屏/崩溃]'));
      expect(copiedText, contains('tid=3480353'));
      expect(copiedText, contains('_sanitizeRawInput'));
      expect(find.text('已复制反馈摘要'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'SafeFloorBodyBoundary isolates a throwing floor while sibling floors stay readable',
    (WidgetTester tester) async {
      final hub = DebugHub();
      final badPost = _samplePost(
        id: '75019320',
        floor: 19,
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun('异常楼层')]),
        ],
      );
      final goodPost = _samplePost(
        id: '75019398',
        floor: 20,
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun('正常可阅读的下一楼')]),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SafeFloorBodyBoundary(
                  post: badPost,
                  buildBody: (_) => throw StateError('simulated floor failure'),
                  onError: (err, st) =>
                      hub.recordError(err, st, source: 'floor_render'),
                  onCopyDiagnostic: () {},
                  onOpenFeedback: (_) {},
                  onOpenInBrowser: () {},
                ),
                SafeFloorBodyBoundary(
                  post: goodPost,
                  buildBody: (_) => const Text('正常可阅读的下一楼'),
                  onError: (_, _) {},
                  onCopyDiagnostic: () {},
                  onOpenFeedback: (_) {},
                  onOpenInBrowser: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('floor_render_fault_75019320')),
        findsOneWidget,
      );
      expect(find.text('第 #19 楼正文渲染异常'), findsOneWidget);
      expect(find.text('正常可阅读的下一楼'), findsOneWidget);
      expect(hub.errorRecords.length, 1);
      expect(hub.errorRecords.first.source, 'floor_render');
    },
  );

  testWidgets(
    'ThreadReaderPane tolerates a throwing resolveForumLink without crashing and keeps top bar clean',
    (WidgetTester tester) async {
      final hub = DebugHub();
      final page = ThreadPage(
        threadId: '3480353',
        title: '链接解析异常容错测试',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          _samplePost(
            id: '75019320',
            floor: 1,
            blocks: <Block>[
              TextBlock(const <Inline>[TextRun('正常正文即使解析器抛错也可读')]),
            ],
          ),
        ],
      );
      final adapter = _FeedbackStubAdapter(<int, ThreadPage>{
        1: page,
      }, throwOnLinkResolve: true);
      final deps = await _makeDeps(adapter, hub: hub);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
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
                  threadId: '3480353',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                isWide: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('正常正文即使解析器抛错也可读'), findsOneWidget);
      expect(hub.errorRecords, isNotEmpty);
      expect(hub.activeContext.threadId, '3480353');
      // Reader top bar remains clean: no standalone feedback trigger icon there.
      expect(find.byTooltip('反馈此页问题'), findsNothing);
    },
  );

  testWidgets(
    'Variant B quick feedback popover copies scrubbed report with IR skeleton and toggles preview (320dp x 1.5x zero overflow)',
    (WidgetTester tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final hub = DebugHub()
        ..updateActiveContext(
          const DiagnosticViewContext(
            route: '/thread/3480353',
            threadId: '3480353',
            page: 1,
            totalPages: 1,
            postId: '75019320',
            floor: 19,
          ),
        );
      final adapter = _FeedbackStubAdapter(const <int, ThreadPage>{});
      final deps = await _makeDeps(adapter, hub: hub);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      tester.view.physicalSize = const Size(320 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final post = _samplePost(
        id: '75019320',
        floor: 19,
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun(' "')]),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: EditorialButton(
                      key: const Key('open_feedback_test_trigger'),
                      label: 'Open',
                      onPressed: () => showEditorialQuickFeedback(
                        ctx,
                        launch: FeedbackLaunchContext(
                          focusPost: post,
                          loadedPosts: <Post>[post],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_feedback_test_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('feedback_mobile_sheet')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('quick_feedback_note_input')),
        '点开全灰',
      );
      await tester.tap(find.byKey(const Key('quick_feedback_preview_toggle')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('quick_feedback_preview_box')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('quick_feedback_copy_btn')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(copiedText, isNotNull);
      expect(copiedText, contains('tid=3480353'));
      expect(copiedText, contains('点开全灰'));
      expect(copiedText, contains('single_punct(")'));
    },
  );

  testWidgets(
    'Desktop anchored quick feedback registers QuickFeedbackManager and dismisses cleanly',
    (WidgetTester tester) async {
      final hub = DebugHub()
        ..updateActiveContext(
          const DiagnosticViewContext(
            route: '/thread/3480353',
            threadId: '3480353',
            page: 1,
          ),
        );
      final deps = await _makeDeps(_FeedbackStubAdapter(const {}), hub: hub);
      addTearDown(() async {
        QuickFeedbackManager.dismissActivePopover();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      tester.view.physicalSize = const Size(1280, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: EditorialButton(
                    key: const Key('open_desktop_feedback_trigger'),
                    label: 'Open',
                    onPressed: () => showEditorialQuickFeedback(
                      ctx,
                      anchorRect: const Rect.fromLTWH(900, 80, 96, 32),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(QuickFeedbackManager.hasActivePopover, isFalse);
      await tester.tap(find.byKey(const Key('open_desktop_feedback_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('feedback_desktop_popover')), findsOneWidget);
      expect(QuickFeedbackManager.hasActivePopover, isTrue);

      expect(QuickFeedbackManager.dismissActivePopover(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feedback_desktop_popover')), findsNothing);
      expect(QuickFeedbackManager.hasActivePopover, isFalse);
    },
  );

  testWidgets(
    'ColdStartCrashRecoveryBanner renders cleanly at 320dp x 1.5x without overflow',
    (WidgetTester tester) async {
      final record = DiagnosticErrorRecord(
        id: 'err_1',
        timestamp: DateTime.utc(2026, 12, 13),
        source: 'flutter',
        summary: 'RangeError',
        buildId: 'v1.0.0+1 (dev · android)',
        symbolTag: 'v1.0.0+1-dev',
        route: '/thread/3480353',
        threadId: '3480353',
        page: 1,
        floor: 19,
        fromPreviousSession: true,
      );
      var feedbackTapped = false;
      var dismissed = false;

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Scaffold(
              body: ColdStartCrashRecoveryBanner(
                record: record,
                onOpenFeedback: (_) => feedbackTapped = true,
                onDismiss: () => dismissed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('cold_start_crash_feedback_btn')));
      await tester.tap(find.byKey(const Key('cold_start_crash_dismiss_btn')));
      expect(feedbackTapped, isTrue);
      expect(dismissed, isTrue);
    },
  );
}
