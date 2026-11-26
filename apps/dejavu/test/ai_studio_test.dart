import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/thread_summary_panel.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubLlmProvider implements LlmProvider {
  _StubLlmProvider({required this.onStream});

  final Stream<LlmChunk> Function(LlmCancelToken? cancel) onStream;

  @override
  String get id => 'stub';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => onStream(cancelToken);

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 12);

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-6.1-terra'];

  @override
  void close() {}
}

class _StubAdapter implements ForumAdapter {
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
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at) =>
      throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  testWidgets(
    'ThreadSummaryPanel streams summary, resolves [n] citation clicks, and safely preserves cache on cancel',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_ai_studio_test_');
      final adapter = _StubAdapter();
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

      final posts = <Post>[
        Post(
          id: 'pid_10',
          sortKey: 10,
          floor: 1,
          authorName: 'alice',
          authorId: '1',
          postedAt: DateTime.utc(2026, 11, 26, 8, 0),
          rawHtml: '<p>op</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('实测键盘手感非常好')]),
          ]),
        ),
        Post(
          id: 'pid_20',
          sortKey: 20,
          floor: 2,
          authorName: 'bob',
          authorId: '2',
          postedAt: DateTime.utc(2026, 11, 26, 8, 5),
          rawHtml: '<p>reply</p>',
          contentHash: 'h2',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('续航实测两周无压力')]),
          ]),
        ),
      ];

      final readerHandle = ReaderKeyboardHandle()
        ..loadAllPosts = () async =>
            (title: '双模键盘实测', boardId: '2', posts: posts);

      var holdSecondRun = false;
      final secondRunCompleter = Completer<void>();

      LlmProvider buildProvider(AppSettings _) => _StubLlmProvider(
        onStream: (cancel) async* {
          if (holdSecondRun) {
            yield const LlmChunk(text: '## 正在重新生成\n- 部分输出');
            final cancelled = Completer<void>();
            if (cancel?.isCancelled == true) {
              cancelled.complete();
            } else {
              cancel?.addListener(() {
                if (!cancelled.isCompleted) cancelled.complete();
              });
            }
            await Future.any<void>(<Future<void>>[
              cancelled.future,
              secondRunCompleter.future,
            ]);
            if (cancel?.isCancelled == true) {
              throw const LlmCancelledException();
            }
            return;
          }
          yield const LlmChunk(text: '## 核心结论\n- **手感**：优秀 [1]\n');
          yield const LlmChunk(
            text: '- **续航**：实测可达两周 [2]\n',
            usage: LlmUsage(promptTokens: 120, completionTokens: 45),
            finishReason: 'stop',
          );
        },
      );

      String? locatedPostId;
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
            readerKeyboardHandleProvider.overrideWithValue(readerHandle),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 't_500',
                  locator: PageNumber(1),
                  initialTitle: '双模键盘实测',
                  boardId: '2',
                ),
                onLocatePost: (pid) => locatedPostId = pid,
                onOpenSettings: () {},
                providerBuilder: buildProvider,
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

      // Trigger first summary
      await tester.tap(find.text('开始 AI 总结'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pump();

      expect(find.text('核心结论'), findsOneWidget);
      expect(find.text('[2]'), findsOneWidget);

      // Tap [2] citation chip -> maps to pid_20!
      await tester.tap(find.text('[2]'));
      await tester.pump();
      expect(locatedPostId, 'pid_20');

      // Start regeneration, cancel mid-stream -> original cached summary preserved!
      holdSecondRun = true;
      await tester.tap(find.byKey(const Key('ai_summary_refresh')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.byKey(const Key('ai_summary_cancel')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai_summary_cancel')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      // Prior cached summary still intact!
      expect(find.text('核心结论'), findsOneWidget);
      expect(find.text('[2]'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );
}
