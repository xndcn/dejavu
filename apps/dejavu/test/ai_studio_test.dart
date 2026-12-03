import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/external_ai_handoff.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/ai_studio/markdown_editorial_view.dart';
import 'package:dejavu/features/ai_studio/thread_summary_panel.dart';
import 'package:dejavu/features/ai_studio/watchlist_editor.dart';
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
  _StubLlmProvider({required this.onStream, this.onChat, this.onOptions});

  final void Function(LlmOptions?)? onOptions;
  final Stream<LlmChunk> Function(LlmCancelToken? cancel) onStream;
  final Future<LlmResponse> Function(
    List<LlmMessage> messages,
    LlmCancelToken? cancel,
  )?
  onChat;

  @override
  String get id => 'stub';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    if (onChat != null) return onChat!(messages, cancelToken);
    throw UnimplementedError();
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    onOptions?.call(opts);
    return onStream(cancelToken);
  }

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
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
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
  Future<void> close() async {}
}

void main() {
  testWidgets('长关注主题在 320px 大字号编辑器内可取消编辑', (tester) async {
    const title = '家庭网络和存储设备的长期价格、保修及兼容性观察';
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = DejavuDatabase(NativeDatabase.memory());
    final store = DriftWatchlistStore(db);
    await store.save(
      WatchlistTopic(
        id: 'nas',
        title: title,
        keywords: ['NAS'],
        createdAt: DateTime(2026),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 720),
            textScaler: TextScaler.linear(1.5),
          ),
          child: Scaffold(
            body: WatchlistEditor(
              store,
              extension: TradeExtension(siteBoardCatalog('4d4y')),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.tap(find.text(title));
    await tester.pump();
    final name = find.widgetWithText(TextField, '主题名称');
    expect(tester.widget<TextField>(name).controller!.text, title);
    final cancel = find.text('取消编辑');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pump();
    expect(tester.widget<TextField>(name).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(db.close);
  });

  testWidgets(
    'Appending Markdown reuses completed lines and updates the active line',
    (tester) async {
      final paper = DejavuThemeFactory.materialTheme(
        DejavuThemeTokens.xuanPaper,
      );
      final ink = DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi);
      Future<void> show(String text, {bool dark = false}) => tester.pumpWidget(
        MaterialApp(
          themeAnimationDuration: Duration.zero,
          theme: dark ? ink : paper,
          home: Scaffold(
            body: AiEditorialMarkdownView(markdown: text, isStreaming: true),
          ),
        ),
      );
      const prefix = '## 已完成段落\n第一段\n';
      await show(prefix);
      final original = tester.widget<Text>(find.text('已完成段落'));
      var replacements = 0;
      var tail = '';
      for (var i = 0; i < 12; i++) {
        final previous = tester.widget<Text>(find.text('已完成段落'));
        tail += '字';
        await show(prefix + tail);
        if (!identical(previous, tester.widget<Text>(find.text('已完成段落')))) {
          replacements++;
        }
      }
      expect(find.text(tail), findsOneWidget);
      expect(replacements, 0);
      await show(prefix + tail, dark: true);
      expect(
        tester.widget<Text>(find.text('已完成段落')).style?.color,
        isNot(original.style?.color),
      );
      await show('## 新段落\n替换内容');
      expect(find.text('已完成段落'), findsNothing);
      expect(find.text('替换内容'), findsOneWidget);
    },
  );

  testWidgets(
    'AiEditorialMarkdownView renders inline Markdown web links as clickable web citation chips',
    (tester) async {
      String? tappedKey;
      EditorialCitationData? tappedData;
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: AiEditorialMarkdownView(
              markdown:
                  '官方活动价 10,699 元 ([sonystyle.com.cn](https://www.sonystyle.com.cn/a7c2))。',
              citationsByKey: const <String, EditorialCitationData>{
                'W1': EditorialCitationData(
                  key: 'W1',
                  voice: EditorialCitationVoice.web,
                  code: '↗',
                  contextLabel: 'sonystyle.com.cn',
                  title: '索尼中国在线商城',
                  meta: 'https://www.sonystyle.com.cn/a7c2',
                ),
              },
              onTapWebCitation: (key, data) {
                tappedKey = key;
                tappedData = data;
              },
            ),
          ),
        ),
      );
      expect(find.textContaining('https://www.sonystyle.com.cn'), findsNothing);
      expect(find.text('sonystyle.com.cn'), findsOneWidget);
      await tester.tap(find.text('sonystyle.com.cn'));
      await tester.pump();
      expect(tappedKey, 'W1');
      expect(tappedData?.title, '索尼中国在线商城');
    },
  );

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
        ..loadAllPosts = ({cancelToken, onPage}) async =>
            (title: '双模键盘实测', boardId: '2', posts: posts);

      var qaMode = false, qaRuns = 0;
      final selected = ValueNotifier('t_500');
      var holdSecondRun = false;
      var truncate = false;
      final requested = <int>[];
      final secondRunCompleter = Completer<void>();
      final extraChunks = StreamController<LlmChunk>();

      LlmProvider buildProvider(AppSettings settings) => _StubLlmProvider(
        onOptions: (opts) => requested.add(opts!.maxTokens!),
        onStream: (cancel) async* {
          if (truncate) {
            yield const LlmChunk(text: '未完成的内容', finishReason: 'length');
            return;
          }
          if (qaMode) {
            qaRuns++;
            yield const LlmChunk(text: '结论 [2]。\n<!--DEJA');
            yield LlmChunk(
              text: 'VU_FOLLOWUPS-->\n- 验证方法$qaRuns？\n- 有反例吗？\n- 后续如何？',
            );
            return;
          }
          if (holdSecondRun) {
            yield const LlmChunk(text: '## 正在重新生成\n- 部分输出');
            yield* extraChunks.stream;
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
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: selected,
                builder: (_, id, _) => ThreadSummaryPanel(
                  selection: ThreadSelection(
                    threadId: id,
                    locator: const PageNumber(1),
                    initialTitle: '双模键盘实测',
                    boardId: id == 'different' ? '63' : '2',
                  ),
                  onClose: () {},
                  onLocatePost: (pid) => locatedPostId = pid,
                  onOpenSettings: () {},
                  providerBuilder: buildProvider,
                ),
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
      expect(find.text('#2'), findsOneWidget);

      // Tap #2 semantic citation pill -> locks docked citation bar (no hover flicker),
      // then tapping primary action locates pid_20!
      await tester.tap(find.text('#2'));
      await tester.pump();
      expect(find.byKey(const Key('docked_citation_bar_2')), findsOneWidget);
      expect(find.textContaining('续航实测两周无压力'), findsOneWidget);
      await tester.tap(find.byKey(const Key('docked_citation_primary')));
      await tester.pump();
      expect(locatedPostId, 'pid_20');
      expect(find.byKey(const Key('docked_citation_bar_2')), findsNothing);

      // Start regeneration, cancel mid-stream -> original cached summary preserved!
      holdSecondRun = true;
      await tester.tap(find.byKey(const Key('ai_summary_refresh')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.byKey(const Key('ai_summary_cancel')), findsOneWidget);
      final cancelButton = find.byKey(const Key('ai_summary_cancel'));
      var footerUpdates = 0;
      for (var i = 0; i < 12; i++) {
        final previous = tester.widget(cancelButton);
        extraChunks.add(const LlmChunk(text: '字'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 41));
        if (!identical(previous, tester.widget(cancelButton))) footerUpdates++;
      }
      expect(find.textContaining('字字字字字字字字字字字字'), findsOneWidget);
      expect(footerUpdates, 0);
      unawaited(extraChunks.close());
      await tester.tap(find.byKey(const Key('ai_summary_cancel')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      // Prior cached summary still intact!
      expect(find.text('核心结论'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);

      // General boards offer the three general lenses.
      expect(find.text('综合脉络'), findsOneWidget);
      expect(find.text('争议与正反方'), findsOneWidget);
      expect(find.text('干货清单'), findsOneWidget);
      expect(find.text('买卖验机估价'), findsNothing);

      truncate = true;
      holdSecondRun = false;
      await tester.tap(find.byKey(const Key('ai_summary_refresh')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pump();
      expect(find.text('未完成的内容'), findsOneWidget);
      expect(requested.last, 3200);
      expect(find.textContaining('3200 Token'), findsOneWidget);
      final callsBeforeSettings = requested.length;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pump();
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('调整输出上限')).dy,
        greaterThan(tester.getBottomLeft(find.textContaining('3200 Token')).dy),
      );
      await tester.tap(find.text('调整输出上限'));
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('settings_max_output_tokens'));
      expect(find.text('AI 引擎、工坊与账本'), findsOneWidget);
      expect(field.hitTestable(), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.enterText(field, '1800');
      await tester.pump();
      final save = find.byKey(const Key('settings_save_llm'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(prefs.getInt('maxOutputTokens'), 1800);
      expect(requested.length, callsBeforeSettings);
      await tester.pageBack();
      await tester.pumpAndSettle();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pump();
      await tester.tap(find.text('查看已保存摘要'));
      await tester.pumpAndSettle();
      expect(find.text('核心结论'), findsOneWidget);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await tester.binding.setSurfaceSize(const Size(850, 1000));
      await tester.pump();
      truncate = false;
      // Switch to Grounded Q&A ("追问本帖") and tap a suggested starter question!
      holdSecondRun = false;
      qaMode = true;
      await tester.tap(find.text('追问本帖'));
      await tester.pumpAndSettle();
      expect(find.text('基于本帖内容推荐追问'), findsOneWidget);
      await tester.tap(find.textContaining('反对意见'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pump();
      expect(find.text('#2'), findsOneWidget);
      locatedPostId = null;
      await tester.tap(find.text('#2'));
      await tester.pump();
      expect(find.byKey(const Key('docked_citation_bar_2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('docked_citation_primary')));
      await tester.pump();
      expect(locatedPostId, 'pid_20');

      Future<void> finishQa() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pumpAndSettle();
      }

      await tester.binding.setSurfaceSize(const Size(850, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pump();
      expect(requested.last, 1800);
      truncate = true;
      await tester.tap(find.text('验证方法1？'));
      await finishQa();
      expect(find.textContaining('1800 Token'), findsOneWidget);
      final callsBeforeOpening = requested.length;
      await tester.tap(find.text('调整输出上限'));
      await tester.pumpAndSettle();
      expect(find.text('AI 引擎、工坊与账本'), findsOneWidget);
      final tokenField = find.byKey(const Key('settings_max_output_tokens'));
      expect(tokenField.hitTestable(), findsOneWidget);
      await tester.enterText(tokenField, '2200');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(prefs.getInt('maxOutputTokens'), 1800);
      expect(requested.length, callsBeforeOpening);

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '验证方法1？',
      );
      expect(
        (await DriftThreadQaStore(db).load(repo.siteId, 't_500'))!.turns.length,
        1,
      );
      truncate = false;
      await deps.summaryStore.save(
        StoredSummary(
          siteId: repo.siteId,
          threadId: 'different',
          coveredUntilSortKey: 1,
          coveredPostCount: 1,
          summaryMd: '已归档的估价说明',
          postIdsBySequence: {},
          mode: SummaryMode.trade,
          model: 'old',
          promptVersion: 1,
          createdAt: DateTime.utc(2026),
        ),
      );
      await DriftPromptOverrideStore(
        db,
      ).save(const PromptOverride(AiPromptKey.summaryTrade, '我的验机清单'));
      selected.value = 'different';
      await finishQa();
      expect(find.text('买卖验机估价'), findsOneWidget);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ThreadSummaryPanel)),
        listen: false,
      );
      await tester.binding.setSurfaceSize(const Size(320, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pumpAndSettle();
      final refresh = find.byKey(const Key('ai_summary_refresh'));
      final close = find.byTooltip('收起 AI 侧栏 (S / Esc)');
      expect(refresh.hitTestable(), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      await scope
          .read(appSettingsProvider.notifier)
          .setTradeExtensionEnabled(false);
      await finishQa();
      expect(find.text('买卖验机估价'), findsNothing);
      expect(find.text('已归档的估价说明'), findsOneWidget);
      expect(refresh.hitTestable(), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.getTopRight(close).dx, lessThanOrEqualTo(320));
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(const Size(850, 1400));
      await tester.pumpAndSettle();
      expect(
        (await DriftPromptOverrideStore(
          db,
        ).load(AiPromptKey.summaryTrade))?.customInstruction,
        '我的验机清单',
      );
      await scope
          .read(appSettingsProvider.notifier)
          .setTradeExtensionEnabled(true);
      await finishQa();
      expect(find.text('买卖验机估价'), findsOneWidget);
      await tester.tap(find.text('追问本帖'));
      await finishQa();
      expect(find.text('基于本帖内容推荐追问'), findsOneWidget);
      selected.value = 't_500';
      await finishQa();
      await tester.tap(find.text('追问本帖'));
      await finishQa();
      await tester.tap(find.text('验证方法1？'));
      await finishQa();
      expect(
        (await DriftThreadQaStore(db).load(repo.siteId, 't_500'))!.turns.length,
        2,
      );
      await tester.tap(find.byKey(const Key('qa_followups_refresh')));
      await finishQa();
      expect(find.text('验证方法3？'), findsOneWidget);
      await tester.tap(find.text('重新生成').last);
      await finishQa();
      expect(find.text('验证方法4？'), findsOneWidget);
      await tester.tap(find.text('编辑重问').first);
      await tester.binding.setSurfaceSize(const Size(320, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.text('重问第 1 轮 · 成功后替换后续对话'), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(const Size(850, 1400));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('ai_qa_input')), '重新核实');
      await tester.tap(find.byKey(const Key('ai_qa_send')));
      await finishQa();
      expect(
        (await DriftThreadQaStore(
          db,
        ).load(repo.siteId, 't_500'))!.turns.single.question,
        '重新核实',
      );
      await tester.tap(find.text('新对话'));
      await finishQa();
      await tester.tap(find.text('保留历史'));
      await finishQa();
      expect(find.text('重新核实'), findsOneWidget);
      await tester.tap(find.text('新对话'));
      await finishQa();
      await tester.tap(find.text('确认新对话'));
      await finishQa();
      expect(await DriftThreadQaStore(db).load(repo.siteId, 't_500'), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'Intelligence hub opens topic citations, imports watchlist topics and saves a directed briefing',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_hub_test_');
      final now = DateTime.now().subtract(const Duration(hours: 1));

      final today = DateTime.now();
      final previousDay = DateTime(today.year, today.month, today.day - 1, 12);
      final adapter = _ListStubAdapter(<String, ThreadListPage>{
        '2': ThreadListPage(
          boardId: '2',
          page: 1,
          totalPages: 1,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 't_hot_1',
              boardId: '2',
              title: '开源 Linux 桌面效率工具年度横评',
              authorName: 'alice',
              authorId: '1',
              createdDate: now.subtract(const Duration(hours: 2)),
              replyCount: 68,
              viewCount: 1800,
              lastPostAt: now,
              lastPosterName: 'bob',
            ),
          ],
        ),
        '6': ThreadListPage(
          boardId: '6',
          page: 1,
          totalPages: 1,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 't_trade_1',
              boardId: '6',
              title: '[出] HHKB Hybrid Type-S ¥1250 包邮',
              authorName: 'seller',
              authorId: '2',
              createdDate: previousDay,
              replyCount: 15,
              viewCount: 400,
              lastPostAt: now,
              lastPosterName: 'buyer',
              tradeSignal: const TradeSignal(
                kind: TradeKind.sell,
                priceText: '¥1250',
                isFreeShipping: true,
              ),
            ),
          ],
        ),
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      DateTime readClock = previousDay;
      final repo = ForumRepository(
        adapter: adapter,
        clock: () => readClock,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
      // Pre-populate cached lists
      await repo.refreshThreadList('2', page: 1);
      await repo.refreshThreadList('6', page: 1);
      await repo.saveReadProgress(
        threadId: 't_hot_1',
        lastReadReplyCount: 30,
        lastReadPostId: 'old-floor',
      );
      readClock = now;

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

      var truncateEdition = false;
      LlmProvider buildProvider(AppSettings _) => _StubLlmProvider(
        onStream: (_) async* {
          if (truncateEdition) {
            yield const LlmChunk(finishReason: 'length');
            return;
          }
          yield const LlmChunk(
            text:
                '## 今日头条\n'
                '- **[T1] Linux 桌面工具横评**：社区围绕 Wayland 与快捷键展开热议。\n\n'
                '## Buy & Sell 行情雷达\n'
                '- **[T2] HHKB 好价**：成色良好且包邮。\n',
            usage: LlmUsage(promptTokens: 200, completionTokens: 80),
            finishReason: 'stop',
          );
        },
        onChat: (_, _) async => const LlmResponse(
          text:
              '[{"id":"T1","cluster":"桌面效率","pitch":"极客热议年度效率工作流"},{"id":"T2","cluster":"外设好价","pitch":"HHKB 近期低价包邮"}]',
          usage: LlmUsage(promptTokens: 150, completionTokens: 60),
          finishReason: 'stop',
        ),
      );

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
              body: IntelligenceHubPage(
                onOpenThread: (sel) => opened = sel,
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

      Future<void> settleStore() async {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pump();
      }

      await settleStore();
      expect(find.text('生成昨日回顾'), findsOneWidget);
      await tester.tap(find.text('+38 新回复'));
      expect(opened?.locator, const ContainingPost('old-floor'));
      await tester.tap(find.text('生成昨日回顾'));
      await settleStore();
      expect(find.text('预窥遗珠第 1 页'), findsWidgets);
      await tester.tap(
        find.byKey(const Key('editorial_step_skip_peek_thread')),
      );
      await settleStore();
      final savedRecap = (await DriftDailyRecapStore(
        db,
      ).load(repo.siteId, localDateKey(previousDay)))!;
      expect(savedRecap.read.single.threadId, 't_hot_1');
      expect(savedRecap.steps, isNotEmpty);
      expect(adapter.peekCancelled, isTrue);
      // Completed Daily Recap exposes expandable step ledger ("轨迹") inside the prose card.
      await tester.scrollUntilVisible(
        find.byKey(const Key('editorial_step_ledger_header')),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('轨迹'), findsOneWidget);
      await tester.tap(find.byKey(const Key('editorial_step_ledger_header')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('editorial_step_ledger_timeline')),
        findsOneWidget,
      );
      await tester.tap(find.text('社区专题').first);
      await settleStore();
      expect(find.text('此刻实时增速榜'), findsNothing);
      await tester.tap(find.text('生成专题简报'));
      await settleStore();
      truncateEdition = true;
      await tester.tap(find.text('重新生成').first);
      await settleStore();
      await tester.tap(find.text('调整输出上限'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('AI 引擎、工坊与账本'), findsOneWidget);
      expect(
        find.byKey(const Key('settings_max_output_tokens')).hitTestable(),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      truncateEdition = false;
      final card = find.widgetWithText(ExpansionTile, '今日头条');
      expect(card, findsOneWidget);
      await tester.tap(card);
      await tester.pumpAndSettle();
      final source = find.text('开源 Linux 桌面效率工具年度横评').first;
      await tester.ensureVisible(source);
      await tester.tap(source);
      expect(opened?.threadId, 't_hot_1');
      await tester.tap(find.text('关注雷达').first);
      await settleStore();
      await tester.tap(find.text('管理关注主题'));
      await settleStore();
      await tester.enterText(find.widgetWithText(TextField, '主题名称'), '测试主题');
      await tester.enterText(find.widgetWithText(TextField, '关键词'), 'HHKB');
      await tester.tap(find.text('添加主题'));
      await settleStore();
      await tester.tap(find.byTooltip('删除 测试主题'));
      await settleStore();
      expect(find.text('测试主题'), findsNothing);
      await tester.tap(find.text('导入推荐预设'));
      await settleStore();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      // This post matches both the hardware and technology subscriptions.
      expect(find.text('开源 Linux 桌面效率工具年度横评'), findsNWidgets(2));
      await repo.saveReadProgress(threadId: 't_hot_1', lastReadReplyCount: 68);
      await settleStore();
      await tester.tap(find.byType(EditorialSwitch));
      await settleStore();
      expect(find.text('开源 Linux 桌面效率工具年度横评'), findsNothing);
      await tester.tap(find.byType(EditorialSwitch));
      await settleStore();
      final generate = find.text('生成定向简报');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await settleStore();
      expect(
        (await DriftWatchlistBriefingStore(
          db,
        ).load(repo.siteId, ''))?.sources.first.threadId,
        't_hot_1',
      );
      await tester.tap(find.text('昨日回顾').first);
      await settleStore();
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets(
    'AiEditorialMarkdownView renders [n], [T#], [W#] semantic pills with desktop hover & mobile evidence pager',
    (tester) async {
      String? clickedFloor;
      String? clickedThread;
      String? clickedWeb;
      final citations = <String, EditorialCitationData>{
        '2': EditorialCitationData(
          key: '2',
          voice: EditorialCitationVoice.floor,
          code: '#2',
          contextLabel: '老王',
          title: '#2 · 老王',
          excerpt: '实测续航 560 张，比一代更稳。',
          onPrimaryAction: () => clickedFloor = '2',
        ),
        'T1': EditorialCitationData(
          key: 'T1',
          voice: EditorialCitationVoice.thread,
          code: '¶ T1',
          contextLabel: 'A7C2已出',
          title: '出 Sony A7C2 机身 12800',
          excerpt: '成色 99 新，快门 1200 次。',
          onPrimaryAction: () => clickedThread = 'T1',
        ),
        'W1': EditorialCitationData(
          key: 'W1',
          voice: EditorialCitationVoice.web,
          code: '↗',
          contextLabel: 'dpreview.com',
          title: 'Sony a7C II Review',
          excerpt: 'Compact full-frame camera.',
          meta: 'https://www.dpreview.com/reviews/a7c2',
          onPrimaryAction: () => clickedWeb = 'W1',
        ),
      };

      const md = '综合结论见 [2]，行情参考 [T1]，评测见 [W1]。';

      // Mobile narrow viewport (< 760dp) -> tap opens EditorialCitationEvidenceSheet pager!
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(
            DejavuThemeTokens.xuanPaper,
          ).copyWith(platform: TargetPlatform.android),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: AiEditorialMarkdownView(
                markdown: md,
                citationsByKey: citations,
                onTapFloorCitation: (seq) => clickedFloor = '$seq',
                onTapThreadTag: (tag) => clickedThread = tag,
                onTapWebCitation: (key, _) => clickedWeb = key,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('¶ T1'), findsOneWidget);
      expect(find.text('dpreview.com'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Wide desktop viewport -> direct tap invokes primary action immediately.
      await tester.binding.setSurfaceSize(const Size(1024, 720));
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(
            DejavuThemeTokens.xuanQi,
          ).copyWith(platform: TargetPlatform.linux),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: AiEditorialMarkdownView(
                markdown: md,
                citationsByKey: citations,
                onTapFloorCitation: (seq) => clickedFloor = '$seq',
                onTapThreadTag: (tag) => clickedThread = tag,
                onTapWebCitation: (key, _) => clickedWeb = key,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('#2'));
      await tester.tap(find.text('¶ T1'));
      await tester.tap(find.text('dpreview.com'));
      await tester.pump();
      expect(clickedFloor, '2');
      expect(clickedThread, 'T1');
      expect(clickedWeb, 'W1');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ThreadSummaryPanel: Bridge α submits directly to Q&A, live ledger sits below active question bubble, morphing composer stop works, and click-to-lock docked citation never hovers',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_studio_v5_test_');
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
          id: 'p1',
          sortKey: 1,
          floor: 1,
          authorName: 'op_user',
          authorId: '1',
          postedAt: DateTime.utc(2026, 12, 1, 9, 0),
          rawHtml: '<p>op</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('首楼讨论设备续航与重量')]),
          ]),
        ),
        Post(
          id: 'p2',
          sortKey: 2,
          floor: 2,
          authorName: 'tester_b',
          authorId: '2',
          postedAt: DateTime.utc(2026, 12, 1, 9, 10),
          rawHtml: '<p>reply</p>',
          contentHash: 'h2',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('实测充电 45 分钟可满电')]),
          ]),
        ),
      ];

      await deps.summaryStore.save(
        StoredSummary(
          siteId: repo.siteId,
          threadId: 't_bridge',
          coveredUntilSortKey: 2,
          coveredPostCount: 2,
          summaryMd: '## 概要\n- 续航表现稳定 [2]',
          postIdsBySequence: const <int, String>{1: 'p1', 2: 'p2'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      );

      final readerHandle = ReaderKeyboardHandle()
        ..loadAllPosts = ({cancelToken, onPage}) async =>
            (title: '续航实测讨论', boardId: '2', posts: posts);

      var holdQa = true;
      final qaRelease = Completer<void>();

      LlmProvider buildProvider(AppSettings _) => _StubLlmProvider(
        onStream: (cancel) async* {
          if (holdQa) {
            yield const LlmChunk(text: '正在检索并分析充电速度');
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
              qaRelease.future,
            ]);
            if (cancel?.isCancelled == true) {
              throw const LlmCancelledException();
            }
            yield const LlmChunk(
              text:
                  ' [2]。\n<!--DEJAVU_FOLLOWUPS-->\n- 充电器功率？\n- 发热明显吗？\n- 价格如何？',
              finishReason: 'stop',
            );
            return;
          }
          yield const LlmChunk(
            text:
                '充电 45 分钟可满电 [2]。\n<!--DEJAVU_FOLLOWUPS-->\n- 充电器功率？\n- 发热明显吗？\n- 价格如何？',
            finishReason: 'stop',
          );
        },
      );

      String? locatedPostId;
      await tester.binding.setSurfaceSize(const Size(420, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 't_bridge',
                  locator: PageNumber(1),
                  initialTitle: '续航实测讨论',
                  boardId: '2',
                ),
                onClose: () {},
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

      // 1. Summary tab: clicking semantic chip opens docked citation bar (no EditorialCitationPopover)
      // and displays one-question-per-row followups under the summary.
      expect(find.byType(EditorialCitationPopover), findsNothing);
      expect(
        find.byKey(const Key('summary_followups_section')),
        findsOneWidget,
      );
      expect(find.text('继续追问本帖'), findsOneWidget);
      await tester.tap(find.text('#2'));
      await tester.pump();
      expect(find.byKey(const Key('docked_citation_bar_2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('docked_citation_close')));
      await tester.pump();
      expect(find.byKey(const Key('docked_citation_bar_2')), findsNothing);

      // 2. Bridge α: enter text at bottom of Summary tab and submit -> switches directly to Q&A and starts streaming!
      await tester.enterText(
        find.byKey(const Key('ai_summary_bridge_input')),
        '充电要多久？',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('ai_summary_bridge_send')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 80));

      // Verify live ledger is positioned BELOW the active question bubble (never stuck at top of ListView).
      final qBubble = find.byKey(const Key('qa_active_question_bubble'));
      final ledger = find.byKey(const Key('qa_active_step_ledger'));
      expect(qBubble, findsOneWidget);
      expect(ledger, findsOneWidget);
      expect(
        tester.getTopLeft(ledger).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(qBubble).dy),
      );

      // Verify same-slot morphing composer shows Stop button (ai_qa_cancel) while generating and hides Send.
      expect(find.byKey(const Key('ai_qa_cancel')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_send')), findsNothing);

      // Tap Stop -> cleanly cancels and morphs back to Send slot.
      await tester.tap(find.byKey(const Key('ai_qa_cancel')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const Key('ai_qa_send')), findsOneWidget);
      expect(find.byKey(const Key('ai_qa_cancel')), findsNothing);

      // 3. Complete a full Q&A turn, verify followup strip hides when keyboard viewInsets > 0, and verify docked citation jump.
      holdQa = false;
      await tester.enterText(find.byKey(const Key('ai_qa_input')), '多久满电？');
      await tester.pump();
      await tester.tap(find.byKey(const Key('ai_qa_send')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('qa_followups_strip')), findsOneWidget);
      expect(find.text('充电器功率？'), findsOneWidget);
      expect(find.text('发热明显吗？'), findsOneWidget);
      // Verify completed Q&A turn retains expandable step ledger ("轨迹").
      expect(
        find.byKey(const Key('editorial_step_ledger_header')),
        findsOneWidget,
      );
      expect(find.text('轨迹'), findsOneWidget);
      expect(
        find.byKey(const Key('editorial_step_ledger_timeline')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('editorial_step_ledger_header')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('editorial_step_ledger_timeline')),
        findsOneWidget,
      );
      expect(find.text('正在撰写追问回答'), findsOneWidget);
      // Collapse back so subsequent viewport assertions remain uncluttered.
      await tester.tap(find.byKey(const Key('editorial_step_ledger_header')));
      await tester.pumpAndSettle();
      // Verify followups are stacked vertically (one question per row).
      expect(
        tester.getTopLeft(find.text('发热明显吗？')).dy,
        greaterThan(tester.getTopLeft(find.text('充电器功率？')).dy),
      );

      // Click citation inside Q&A -> docked bar -> locate post.
      await tester.tap(find.text('#2'));
      await tester.pump();
      expect(find.byKey(const Key('docked_citation_bar_2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('docked_citation_primary')));
      await tester.pump();
      expect(locatedPostId, 'p2');

      // Soft keyboard appears -> followup strip automatically hides to preserve reading space.
      tester.view.viewInsets = FakeViewPadding(
        bottom: 240 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      expect(find.byKey(const Key('qa_followups_strip')), findsNothing);
      expect(tester.takeException(), isNull);

      tester.view.resetViewInsets();
      await tester.pump();

      // Verify all three traditional themes (素宣 / 松烟 / 玄漆) render cleanly on mobile sheet & desktop pane sizes.
      for (final themeTokens in DejavuThemeTokens.builtInThemes) {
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
              theme: DejavuThemeFactory.materialTheme(themeTokens),
              home: Scaffold(
                body: ThreadSummaryPanel(
                  selection: const ThreadSelection(
                    threadId: 't_bridge',
                    locator: PageNumber(1),
                    initialTitle: '续航实测讨论',
                    boardId: '2',
                  ),
                  initialTab: AiStudioTab.qa,
                  onClose: () {},
                  onLocatePost: (_) {},
                  onOpenSettings: () {},
                  providerBuilder: buildProvider,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
        expect(find.byKey(const Key('ai_qa_input')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'ThreadSummaryPanel displays summary-generated followups without refresh button and reuses them in Q&A zero-turn empty state (with board fallback when empty)',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_sum_followups_');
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
          id: 'p1',
          sortKey: 1,
          floor: 1,
          authorName: 'op_user',
          authorId: '1',
          postedAt: DateTime.utc(2026, 12, 1, 9, 0),
          rawHtml: '<p>op</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('开箱评测某型号咖啡机')]),
          ]),
        ),
      ];
      await deps.summaryStore.save(
        StoredSummary(
          siteId: repo.siteId,
          threadId: 't_custom_followups',
          coveredUntilSortKey: 1,
          coveredPostCount: 1,
          summaryMd: '## 概要\n本帖评测咖啡机控温与蒸汽表现 [1]',
          postIdsBySequence: const <int, String>{1: 'p1'},
          suggestedFollowups: const <String>[
            '连续出杯温度稳不稳？',
            '原厂蒸汽棒好打奶泡吗？',
            '售后配件贵不贵？',
          ],
          auditSummary: '已完成生成 · 0.9s',
          elapsedMs: 900,
          steps: const <AiStepEntry>[
            AiStepEntry(
              id: 'step_1',
              phase: AiRunPhase.streaming,
              title: '正在撰写单帖总结',
              status: AiStepStatus.done,
              detail: '单次高速流式总结 (1 楼)',
            ),
          ],
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 3),
        ),
      );

      final readerHandle = ReaderKeyboardHandle()
        ..loadAllPosts = ({cancelToken, onPage}) async =>
            (title: '某型号咖啡机实测', boardId: '2', posts: posts);

      Widget buildApp(
        String threadId, {
        AiStudioTab tab = AiStudioTab.summary,
      }) {
        return ProviderScope(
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
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: ThreadSelection(
                  threadId: threadId,
                  locator: const PageNumber(1),
                  initialTitle: '某型号咖啡机实测',
                  boardId: '2',
                ),
                initialTab: tab,
                onClose: () {},
                onLocatePost: (_) {},
                onOpenSettings: () {},
                providerBuilder: (_) => _StubLlmProvider(
                  onStream: (_) => Stream<LlmChunk>.value(
                    const LlmChunk(text: '回答 [1]', finishReason: 'stop'),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      // 1) Summary tab shows summary-specific followups and NO refresh button.
      await tester.pumpWidget(buildApp('t_custom_followups'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('summary_followups_section')),
        findsOneWidget,
      );
      expect(find.text('连续出杯温度稳不稳？'), findsOneWidget);
      expect(find.text('原厂蒸汽棒好打奶泡吗？'), findsOneWidget);
      expect(find.text('售后配件贵不贵？'), findsOneWidget);
      expect(find.byKey(const Key('qa_followups_refresh')), findsNothing);
      // Persisted summary loaded from cache also allows expanding step ledger ("轨迹").
      expect(find.text('轨迹'), findsOneWidget);
      await tester.tap(find.byKey(const Key('editorial_step_ledger_header')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('editorial_step_ledger_timeline')),
        findsOneWidget,
      );
      expect(find.text('正在撰写单帖总结'), findsOneWidget);

      // 2) Switching to Q&A zero-turn empty state reuses the same 3 summary followups.
      await tester.tap(find.text('追问本帖'));
      await tester.pumpAndSettle();
      expect(find.text('连续出杯温度稳不稳？'), findsOneWidget);
      expect(find.text('原厂蒸汽棒好打奶泡吗？'), findsOneWidget);
      expect(find.text('售后配件贵不贵？'), findsOneWidget);

      // 3) Legacy summary without suggestedFollowups degrades cleanly to board defaults.
      await deps.summaryStore.save(
        StoredSummary(
          siteId: repo.siteId,
          threadId: 't_legacy_empty_followups',
          coveredUntilSortKey: 1,
          coveredPostCount: 1,
          summaryMd: '## 概要\n旧缓存摘要 [1]',
          postIdsBySequence: const <int, String>{1: 'p1'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      );
      await tester.pumpWidget(buildApp('t_legacy_empty_followups'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('谁提出了最有价值的反对意见或反例？'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'External AI handoff C1-B & C1-C: no-key split button, target picker memory, >10k .md transport, auto-archive + undo, preserve-old replace banner, single-floor QA archive, and [14] citation jump',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync(
        'dejavu_ext_handoff_test_',
      );
      addTearDown(() async {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final repo = ForumRepository(
        adapter: _StubAdapter(),
        db: db,
        scheduler: RequestScheduler(),
        reparser: const DiscuzIsolateReparser(),
      );
      final deps = AppDependencies(
        adapter: _StubAdapter(),
        database: db,
        scheduler: RequestScheduler(),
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

      final fakeBridge = _FakeExternalAiBridge(
        supportsAndroidIntentShare: true,
        installedTargets: const <ExternalAiAppTarget>[
          ExternalAiAppTarget(
            packageName: 'com.deepseek.chat',
            displayName: 'DeepSeek',
          ),
          ExternalAiAppTarget(packageName: 'com.larus.nova', displayName: '豆包'),
        ],
      );

      final now = DateTime.utc(2026, 12, 3, 10, 0);
      Post makePost(String id, int floor, String author, String text) => Post(
        id: id,
        authorId: 'u_$floor',
        authorName: author,
        postedAt: now.add(Duration(minutes: floor)),
        sortKey: floor * 10,
        floor: floor,
        rawHtml: '<p>$text</p>',
        contentHash: 'h_$id',
        content: Content(<Block>[
          TextBlock(<Inline>[TextRun(text)]),
        ]),
      );

      final shortPosts = <Post>[
        for (var i = 1; i <= 14; i++)
          makePost('sp_$i', i, '坛友$i', '第 $i 楼分享真实使用体验与对比参数。'),
      ];
      final longPosts = <Post>[
        makePost('lp_1', 1, '楼主', '超长帖子正文评测细节与多轮测试结果记录。' * 360),
        makePost('lp_2', 2, '回复者', '补充测试数据和长文回复内容详情说明。' * 360),
      ];

      final seededAdapter = _SeededThreadAdapter(<String, ThreadPage>{
        't_short': ThreadPage(
          threadId: 't_short',
          title: '实测讨论 t_short',
          boardId: '2',
          page: 1,
          totalPages: 1,
          posts: shortPosts,
        ),
        't_long': ThreadPage(
          threadId: 't_long',
          title: '实测讨论 t_long',
          boardId: '2',
          page: 1,
          totalPages: 1,
          posts: longPosts,
        ),
      });
      final seededScheduler = RequestScheduler();
      addTearDown(seededScheduler.close);
      final seededRepo = ForumRepository(
        adapter: seededAdapter,
        db: db,
        scheduler: seededScheduler,
        reparser: const DiscuzIsolateReparser(),
      );
      await tester.runAsync(() async {
        await seededRepo.watchThreadPage('t_short', const PageNumber(1)).first;
        await seededRepo.watchThreadPage('t_long', const PageNumber(1)).first;
      });

      final locatedPosts = <String>[];
      late ProviderContainer container;
      Widget buildHarness({
        required String threadId,
        AiStudioTab initialTab = AiStudioTab.summary,
        String? focusedPostId,
        int? focusedFloor,
      }) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: ThreadSelection(
                  threadId: threadId,
                  locator: const PageNumber(1),
                  initialTitle: '实测讨论 $threadId',
                  boardId: '2',
                ),
                initialTab: initialTab,
                initialFocusedPostId: focusedPostId,
                initialFocusedFloor: focusedFloor,
                onLocatePost: locatedPosts.add,
                onOpenSettings: () {},
              ),
            ),
          ),
        );
      }

      container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
          externalAiHandoffBridgeProvider.overrideWithValue(fakeBridge),
        ],
      );
      addTearDown(container.dispose);

      // 1) No-key empty state renders C1-B split button defaulting to DeepSeek
      await tester.pumpWidget(buildHarness(threadId: 't_short'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('external_summary_split_button')),
        findsOneWidget,
      );
      // No-key mode hides the inert disabled bottom bridge input.
      expect(find.byKey(const Key('ai_summary_bridge_input')), findsNothing);
      expect(find.text('发送到 DeepSeek'), findsOneWidget);
      expect(
        find.byKey(const Key('external_handoff_spec_badge')),
        findsOneWidget,
      );
      expect(find.textContaining('文本直传'), findsOneWidget);

      // Open target picker sheet (EditorialSheetContainer), pick 豆包, verify
      // remembered target & text share + clipboard double-backup.
      await tester.tap(find.byKey(const Key('external_summary_target_picker')));
      await tester.pumpAndSettle();
      expect(find.text('选择外部 AI'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('external_ai_target_com.larus.nova')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      expect(fakeBridge.lastSharedTextPackage, 'com.larus.nova');
      expect(fakeBridge.lastSharedText, contains('[14] 坛友14'));
      expect(fakeBridge.clipboard, fakeBridge.lastSharedText);
      expect(
        container.read(appSettingsProvider).lastExternalAiPackage,
        'com.larus.nova',
      );
      expect(find.text('发送到 豆包'), findsOneWidget);

      // 2) Simulate copying external AI reply with [#14] / 第14楼 and returning
      // -> auto-archives directly since there is no prior summary.
      fakeBridge.clipboard = '''## 概要
本帖多位坛友分享了实测参数，[#1] 楼主提出选型问题，第14楼 补充了最关键的长期使用稳定性结论与避坑要点，整体建议非常清晰。''';
      await tester.runAsync(
        () => container.read(externalAiHandoffProvider.notifier).onAppResumed(),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('external_reply_auto_archived_banner')),
        findsOneWidget,
      );
      expect(find.textContaining('已自动归档 豆包 回答'), findsOneWidget);
      expect(find.textContaining('命中 2 处引用'), findsOneWidget);
      expect(find.textContaining('外部归档 · 豆包'), findsOneWidget);
      // Tapping normalized [14] citation chip triggers onLocatePost('sp_14')
      await tester.tap(find.textContaining('#14').first);
      await tester.pumpAndSettle();
      expect(locatedPosts, isEmpty); // narrow bar locks evidence bar first
      await tester.tap(find.text('定位原楼 →'));
      await tester.pumpAndSettle();
      expect(locatedPosts, contains('sp_14'));

      // Tap [撤销] rolls back the archived summary cleanly.
      await tester.tap(find.text('撤销'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(await deps.summaryStore.load(repo.siteId, 't_short'), isNull);
      expect(
        find.byKey(const Key('external_summary_split_button')),
        findsOneWidget,
      );

      // 3) Existing summary present -> strict preserve-old confirmation banner
      await deps.summaryStore.save(
        StoredSummary(
          siteId: repo.siteId,
          threadId: 't_short',
          coveredUntilSortKey: 140,
          coveredPostCount: 14,
          summaryMd: '''## 概要
这是原有 BYOK 摘要，未确认前绝不被覆盖。''',
          postIdsBySequence: const <int, String>{1: 'sp_1', 14: 'sp_14'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: now,
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildHarness(threadId: 't_short'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      // Cached summary footer exposes subtle secondary entry `发外部 AI`
      expect(
        find.byKey(const Key('summary_cached_external_handoff_link')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('summary_cached_external_handoff_link')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<String>('external_ai_target_com.deepseek.chat'),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      fakeBridge.clipboard = '''## 概要
这是来自 DeepSeek 的全新外部总结回答，重点引用了 14楼 的长期稳定性评测与 1楼 原始需求，供用户确认后决定是否替换旧摘要。''';
      await tester.runAsync(
        () => container.read(externalAiHandoffProvider.notifier).onAppResumed(),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      // Old summary must still be intact before user taps [替换归档]
      expect(
        find.byKey(const Key('external_reply_replace_banner')),
        findsOneWidget,
      );
      expect(find.textContaining('这是原有 BYOK 摘要'), findsOneWidget);
      await tester.tap(find.byKey(const Key('external_reply_replace_button')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('这是来自 DeepSeek 的全新外部总结回答'), findsOneWidget);

      // Undoing a confirmed replacement restores the original BYOK summary.
      await tester.tap(find.text('撤销'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('这是原有 BYOK 摘要'), findsOneWidget);

      // 4) Long thread (> 10,000 chars) shows warning badge and uses .md file share + short clipboard prompt
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildHarness(threadId: 't_long'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('自动转 .md 附件'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('external_summary_primary_action')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(fakeBridge.lastSharedFileName, endsWith('.md'));
      expect(fakeBridge.lastSharedFileContent, contains('## 帖子正文'));
      expect(fakeBridge.clipboard!.length, lessThan(2000));

      // 5) Single-floor focus under no-key dispatches and auto-archives into ThreadQaSession
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        buildHarness(
          threadId: 't_short',
          initialTab: AiStudioTab.qa,
          focusedPostId: 'sp_14',
          focusedFloor: 14,
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('external_floor_split_button')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('external_floor_primary_action')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      fakeBridge.clipboard = '第14楼的核心论点在于长期稳定性实测比首发参数更重要，并且直接回应了 1楼 的预算担忧。';
      await tester.runAsync(
        () => container.read(externalAiHandoffProvider.notifier).onAppResumed(),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('长期稳定性实测比首发参数更重要'), findsOneWidget);
      expect(
        find.byKey(const Key('external_reply_auto_archived_banner')),
        findsOneWidget,
      );

      // 6) BYOK configured empty state keeps primary button + secondary external entry
      await container
          .read(appSettingsProvider.notifier)
          .saveLlmConfig(
            aiEnabled: true,
            threadSummaryEnabled: true,
            aiUserInterests: '',
            presetId: 'openai',
            baseUrl: 'https://api.openai.com/v1',
            model: 'gpt-6.1-terra',
            contextWindow: 128000,
            maxOutputTokens: 3200,
            dailyTokenLimit: 300000,
            monthlyTokenLimit: 5000000,
          );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildHarness(threadId: 't_long'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.text('开始 AI 总结'), findsOneWidget);
      expect(
        find.byKey(const Key('byok_empty_external_handoff_link')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );
}

class _FakeExternalAiBridge implements ExternalAiHandoffBridge {
  _FakeExternalAiBridge({
    required this.supportsAndroidIntentShare,
    required this.installedTargets,
  });

  @override
  final bool supportsAndroidIntentShare;
  final List<ExternalAiAppTarget> installedTargets;

  String? clipboard;
  String? lastSharedText;
  String? lastSharedTextPackage;
  String? lastSharedFileContent;
  String? lastSharedFileName;
  String? lastSharedFilePackage;

  @override
  Future<List<ExternalAiAppTarget>> listInstalledAiTargets() async =>
      installedTargets;

  @override
  Future<void> shareTextToApp({
    required String text,
    String? packageName,
    String chooserTitle = '发送给外部 AI',
  }) async {
    lastSharedText = text;
    lastSharedTextPackage = packageName;
  }

  @override
  Future<void> shareMarkdownFileToApp({
    required String content,
    required String fileName,
    String? packageName,
    String chooserTitle = '发送帖子文档给外部 AI',
    String? promptText,
  }) async {
    lastSharedFileContent = content;
    lastSharedFileName = fileName;
    lastSharedFilePackage = packageName;
  }

  @override
  Future<String?> exportMarkdownFileDesktop({
    required String content,
    required String suggestedFileName,
  }) async => '/tmp/$suggestedFileName';

  @override
  Future<void> writeClipboardText(String text) async {
    clipboard = text;
  }

  @override
  Future<String?> readClipboardText() async => clipboard;
}

class _SeededThreadAdapter extends _StubAdapter {
  _SeededThreadAdapter(this.pages);
  final Map<String, ThreadPage> pages;

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => pages[threadId]!;
}

class _ListStubAdapter extends _StubAdapter {
  _ListStubAdapter(this.lists);
  final Map<String, ThreadListPage> lists;
  bool peekCancelled = false;
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final wait = Completer<void>();
    cancellation!.addListener(() {
      peekCancelled = true;
      wait.complete();
    });
    await wait.future;
    throw const NetworkException('cancelled');
  }

  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async =>
      lists[boardId] ??
      ThreadListPage(
        boardId: boardId,
        page: page,
        totalPages: 1,
        threads: const <ThreadSummary>[],
      );
}
