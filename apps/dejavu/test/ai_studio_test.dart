import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/external_ai_handoff.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/ai_studio/markdown_editorial_view.dart';
import 'package:dejavu/features/ai_studio/thread_summary_panel.dart';
import 'package:dejavu/features/profile/member_dossier_sheet.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FLucideIcons;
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
    'AiEditorialMarkdownView renders GFM tables (with inline citations & alignment), code blocks, ordered/task lists, and blockquotes cleanly across 3 themes at 320dp 1.5x',
    (tester) async {
      EditorialCitationData? selected;
      const sampleMd = '''
## 明确用 AI 做出来或改出来的

| 客户端 | 特点 | AI 参与方式 |
| :--- | :---: | ---: |
| **HiPDA 液态毛玻璃版** | 原生界面，适配折叠屏<br>支持平板三栏 | 作者称让 AI 写了全新客户端 [T14] |
| `DiscoveryOSX` | ~~旧版~~ 手机平板通用 | 全程靠 WorkBuddy [T13] |

1. 先装 `adb`
2. 对比三个客户端

- [x] 支持 GFM 表格
- [ ] 后续继续补充

> 多行引用第一行
> 多行引用第二行 [T14]

```dart
final app = 'Dejavu';
```
''';
      final citations = const <String, EditorialCitationData>{
        'T14': EditorialCitationData(
          key: 'T14',
          voice: EditorialCitationVoice.thread,
          code: '¶ T14',
          contextLabel: '2026全新发布HiPD…',
          title: '2026全新发布HiPDA客户端',
          excerpt: '作者称让 AI 写了全新客户端。',
        ),
        'T13': EditorialCitationData(
          key: 'T13',
          voice: EditorialCitationVoice.thread,
          code: '¶ T13',
          contextLabel: 'DiscoveryOSX…',
          title: 'DiscoveryOSX 客户端发布',
          excerpt: '全程靠 WorkBuddy 改造。',
        ),
      };

      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final theme in DejavuThemeTokens.builtInThemes) {
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(theme),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: AiEditorialMarkdownView(
                    markdown: sampleMd,
                    citationsByKey: citations,
                    enableHoverPopover: false,
                    onSelectCitation: (c) => selected = c,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // Narrow 320dp 1.5x prose table auto-renders as Stacked Editorial Cards
      // (zero raw pipe rows, zero horizontal scroll, inline citation tappable).
      expect(find.byKey(const Key('editorial_markdown_table')), findsOneWidget);
      expect(
        find.byKey(const Key('editorial_markdown_table_cards')),
        findsOneWidget,
      );
      expect(find.byType(Table), findsNothing);
      expect(find.textContaining('|---|'), findsNothing);
      expect(find.textContaining('HiPDA 液态毛玻璃版'), findsOneWidget);
      expect(find.textContaining('2026全新发布HiPD…'), findsNWidgets(2));
      expect(find.textContaining("final app = 'Dejavu';"), findsOneWidget);
      expect(find.textContaining('1.'), findsOneWidget);
      expect(find.textContaining('2.'), findsOneWidget);

      // Tap inline citation chip directly inside the stacked card.
      final cardChip = find.textContaining('2026全新发布HiPD…').first;
      await tester.ensureVisible(cardChip);
      await tester.pumpAndSettle();
      await tester.tap(cardChip);
      await tester.pump();
      expect(selected?.key, 'T14');

      // Toggle to Table view and back on narrow viewport without overflow.
      final toggleBtn = find.byKey(const Key('editorial_table_mode_toggle'));
      expect(toggleBtn, findsOneWidget);
      await tester.ensureVisible(toggleBtn);
      await tester.pumpAndSettle();
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Table), findsOneWidget);
      expect(
        find.byKey(const Key('editorial_markdown_table_cards')),
        findsNothing,
      );

      // Copy TSV button gives instant feedback without throwing.
      await tester.tap(find.byKey(const Key('editorial_table_copy_btn')));
      await tester.pump();
      expect(find.text('已复制'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets(
    'AiEditorialMarkdownView uses Fit-Before-Scroll on desktop and keeps compact short tables tabular on mobile',
    (tester) async {
      const proseTableMd = '''
| 客户端 | 特点 | AI 参与方式 |
| --- | --- | --- |
| **HiPDA Android 液态毛玻璃版** | 原生界面，适配折叠屏与平板三栏 | 作者称让 AI 写了全新客户端 |
| DiscoveryOSX | 手机平板通用 | 全程靠 WorkBuddy |
| DBer | 轻量快速 | 辅助重构列表 |
''';
      // Desktop 680dp: renders directly as a full-width Table with zero horizontal scroll.
      await tester.binding.setSurfaceSize(const Size(680, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: AiEditorialMarkdownView(markdown: proseTableMd),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Table), findsOneWidget);
      expect(
        find.byKey(const Key('editorial_markdown_table_cards')),
        findsNothing,
      );
      // No horizontal SingleChildScrollView needed when Fit-Before-Scroll succeeds.
      final hScrollFinder = find.descendant(
        of: find.byKey(const Key('editorial_markdown_table')),
        matching: find.byType(SingleChildScrollView),
      );
      expect(hScrollFinder, findsNothing);

      // Narrow 360dp compact 3-col numeric/short table stays tabular with zero horizontal scroll!
      const compactMd = '''
| 型号 | 价格 | 状态 |
| --- | ---: | :---: |
| M4 | 5999元 | 现货 |
| M3 | 4200元 | 二手 |
''';
      await tester.binding.setSurfaceSize(const Size(360, 500));
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: AiEditorialMarkdownView(markdown: compactMd),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Table), findsOneWidget);
      expect(
        find.byKey(const Key('editorial_markdown_table_cards')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('editorial_markdown_table')),
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AiEditorialMarkdownView renders CJK punctuation-adjacent bold (**怎么选：**折叠屏 / **避坑：** / **“有2只梨”**) without leaving literal asterisks',
    (tester) async {
      const sampleMd = '''
**怎么选：**折叠屏和平板可先看毛玻璃版；喜欢**“有2只梨”**不错。

**避坑：**这些功能主要来自作者帖，`keep **literal** in code`。

```markdown
**code_fence_literal：**保留原样
```
''';
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: AiEditorialMarkdownView(markdown: sampleMd),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('怎么选：'), findsOneWidget);
      expect(find.textContaining('避坑：'), findsOneWidget);
      expect(find.textContaining('**怎么选：**'), findsNothing);
      expect(find.textContaining('**避坑：**'), findsNothing);
      expect(find.textContaining('**“有2只梨”**'), findsNothing);
      // Code spans and fenced code blocks must stay untouched.
      expect(find.textContaining('keep **literal** in code'), findsOneWidget);
      expect(
        find.textContaining('**code_fence_literal：**保留原样'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ThreadSummaryPanel streams summary, resolves [n] citation clicks, and safely preserves cache on cancel',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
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

      // Reopen a pre-fix QA answer whose SQL label outlived the VFS title.
      await DriftThreadQaStore(db).save(
        StoredThreadQaSession(
          siteId: repo.siteId,
          threadId: 'legacy',
          turns: const [
            ThreadQaTurn(
              question: '出处？',
              answer: '来源 [T2] 详见 [T2#101] [I1]',
              citations: [
                AiCitationSource(
                  kind: AiCitationKind.thread,
                  key: 'T2',
                  threadId: '3481122',
                  label: '帖子 #348112…',
                  title: '服务器选型讨论',
                  excerpt: '首楼摘录',
                ),
                AiCitationSource(
                  kind: AiCitationKind.floor,
                  key: 'I1',
                  threadId: '3481122',
                  postId: 'other-pid',
                  imageIndex: 1,
                  floor: 101,
                  imageKey: 'test-image',
                  imageUrl: 'https://images.test/plate.jpg',
                  title: '图证',
                  label: '图1·#101',
                ),
              ],
            ),
          ],
          postIdsBySequence: const {},
          suggestedFollowups: const [],
          coveredUntilSortKey: 20,
          model: 'old',
          promptHash: 'legacy',
          updatedAt: DateTime.utc(2026),
        ),
        previousUpdate: null,
      );
      selected.value = 'legacy';
      await finishQa();
      await tester.tap(find.text('追问本帖'));
      await finishQa();
      expect(find.text('¶ T2'), findsOneWidget);
      expect(find.text('¶ T2#101'), findsOneWidget);
      expect(find.text('服务器选型讨论'), findsNWidgets(2));
      expect(find.textContaining('帖子 #348112'), findsNothing);
      await tester.tap(find.text('¶ T2'));
      await finishQa();
      expect(find.text('首楼摘录'), findsOneWidget);
      expect(find.text('查看原帖'), findsOneWidget);
      await tester.tap(find.text('¶ T2#101'));
      await finishQa();
      expect(find.text('首楼摘录'), findsNothing);
      expect(find.text('前往 #101 楼 →'), findsOneWidget);
      ThreadSelection? destination;
      scope
          .read(forumLinkNavigationHandleProvider)
          .openThread = (selection, {pushOrigin}) =>
          destination = selection;
      await tester.tap(find.text('[图1·#101]'));
      await finishQa();
      await tester.tap(find.text('追问此图细节'));
      expect(destination?.threadId, '3481122');
      expect(destination?.locator, const ContainingPost('other-pid'));
      expect(destination?.openAiOnEnter, true);
      expect(
        scope.read(aiStudioLaunchIntentProvider)?.focusedImage?.key,
        forumImageKey('https://images.test/plate.jpg'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );

  testWidgets('inline thread titles scale once with the paragraph at 320dp', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
        home: const Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 720),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: AiEditorialMarkdownView(
                markdown: '回帖 [T2#101]',
                citationsByKey: {
                  'T2': EditorialCitationData(
                    key: 'T2',
                    voice: EditorialCitationVoice.thread,
                    code: '¶ T2',
                    contextLabel: '另一台路由器的铭牌',
                    title: '另一台路由器的铭牌',
                  ),
                },
              ),
            ),
          ),
        ),
      ),
    );
    final label = find.text('另一台路由器的铭牌');
    expect(tester.getSize(label).width, greaterThan(27));
    final box = tester.renderObject<RenderBox>(label);
    expect(
      box.localToGlobal(const Offset(0, 10)).dy -
          box.localToGlobal(Offset.zero).dy,
      closeTo(15, 0.1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Thread floors share evidence ordering with all citation types', (
    tester,
  ) async {
    final opened = <String>[];
    EditorialCitationData citation(String key, EditorialCitationVoice voice) =>
        EditorialCitationData(
          key: key,
          voice: voice,
          code: key,
          title: '来源 $key',
          onPrimaryAction: () => opened.add(key),
        );
    final citations = {
      '14': citation('14', EditorialCitationVoice.floor),
      'T1': citation('T1', EditorialCitationVoice.thread),
      'T1#5': citation('T1#5', EditorialCitationVoice.thread),
      'W1': citation('W1', EditorialCitationVoice.web),
      'P1': citation('P1', EditorialCitationVoice.floor),
      'I1': citation('I1', EditorialCitationVoice.floor),
    };
    Future<void> render({required bool desktop}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper)
              .copyWith(
                platform: desktop
                    ? TargetPlatform.linux
                    : TargetPlatform.android,
              ),
          home: Scaffold(
            body: AiEditorialMarkdownView(
              markdown: '[W1] [T1#4] [T1#4楼] [P1] [I1] [14] [T1#5] [T1]',
              citationsByKey: citations,
              enableHoverPopover: desktop,
              onTapThreadFloorTag: (tag, floor) =>
                  opened.add('jump $tag#$floor'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await render(desktop: false);
    expect(find.text('¶ T1#4'), findsNWidgets(2));
    await tester.tap(find.text('¶ T1#4').last);
    await tester.pumpAndSettle();
    final pager = tester.widget<EditorialCitationEvidenceSheet>(
      find.byType(EditorialCitationEvidenceSheet),
    );
    expect(pager.initialIndex, 1);
    expect(pager.citations.map((c) => c.key), [
      'W1',
      'T1#4',
      'P1',
      'I1',
      '14',
      'T1#5',
      'T1',
    ]);
    expect(pager.citations[1].title, '来源 T1');
    expect(pager.citations[5], same(citations['T1#5']));
    await tester.tap(find.byKey(const Key('citation_sheet_primary')));
    await tester.pumpAndSettle();
    expect(opened, ['jump T1#4']);

    await tester.binding.setSurfaceSize(const Size(1100, 720));
    await render(desktop: true);
    expect(
      tester
          .widgetList<EditorialCitationPopover>(
            find.byType(EditorialCitationPopover),
          )
          .map((w) => w.citation.key),
      contains('T1#4'),
    );
    for (final label in ['¶ T1#4', 'T1#5', 'T1', 'W1', 'P1', '[I1]', '14']) {
      await tester.tap(find.text(label).first);
    }
    expect(opened, [
      'jump T1#4',
      'jump T1#4',
      'T1#5',
      'T1',
      'W1',
      'P1',
      'I1',
      '14',
    ]);
  });

  testWidgets('Thread floor chips require evidence or a navigation callback', (
    tester,
  ) async {
    final opened = <String>[];
    Future<void> render(AiEditorialMarkdownView child) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(body: child),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render(const AiEditorialMarkdownView(markdown: '[T1#4]'));
    expect(find.byType(AiCitationChip), findsNothing);
    expect(find.text('[T1#4]', findRichText: true), findsOneWidget);
    await render(
      AiEditorialMarkdownView(
        markdown: '[T1#4] [T1] [T1#0]',
        onTapThreadFloorTag: (tag, floor) => opened.add('$tag#$floor'),
      ),
    );
    expect(find.byType(AiCitationChip), findsOneWidget);
    await tester.tap(find.text('[T1#4]'));
    await render(
      AiEditorialMarkdownView(markdown: '[T1#4楼]', onTapThreadTag: opened.add),
    );
    await tester.tap(find.text('[T1#4楼]'));
    expect(opened, ['T1#4', 'T1']);
  });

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

      // Tap Stop -> cleanly cancels and morphs back to Send slot (140ms AnimatedSwitcher).
      await tester.tap(find.byKey(const Key('ai_qa_cancel')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 200));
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

  testWidgets(
    'Plan A unified reasoning effort across all 6 AI entries & removal of frontend web-search buttons',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
        'llmReasoningEffort': 'medium',
        'aiWebSearchMode': 'off',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_effort_plan_a_');
      final now = DateTime.now().toUtc();
      final adapter = _ListStubAdapter(<String, ThreadListPage>{
        '2': ThreadListPage(
          boardId: '2',
          page: 1,
          totalPages: 1,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 't_eff_1',
              boardId: '2',
              title: '思考深度与统一联网验证帖',
              authorName: 'alice',
              authorId: '1',
              createdDate: now,
              replyCount: 3,
              viewCount: 120,
              lastPostAt: now,
              lastPosterName: 'bob',
            ),
          ],
        ),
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
        supportDirPath: tmp.path,
      );
      addTearDown(() async {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      // Seed posts via ReaderKeyboardHandle for ThreadSummaryPanel.
      final seededPosts = <Post>[
        Post(
          id: 'p_eff_1',
          sortKey: 1,
          floor: 1,
          authorName: 'alice',
          authorId: '1',
          postedAt: now,
          rawHtml: '<p>第一楼正文</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('第一楼正文讨论细节。')]),
          ]),
        ),
      ];
      final readerHandle = ReaderKeyboardHandle()
        ..loadAllPosts = ({cancelToken, onPage}) async =>
            (title: '思考深度与统一联网验证帖', boardId: '2', posts: seededPosts);

      // Seed an existing daily artifact so Daily Chronicle follow-up dock is enabled.
      final artifactStore = DriftLivingArtifactStore(db);
      final todayKey = localDateKey(now);
      final seededDaily = LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId(todayKey),
        kind: LivingArtifactKind.daily,
        dateKey: todayKey,
        title: '今日活版时间轴',
        watermarkMs: now.millisecondsSinceEpoch,
        payload: const LivingArtifactPayload(
          timelineEntries: <TimelineDeltaEntry>[
            TimelineDeltaEntry(
              id: 'd_eff_1',
              windowLabel: '08:00 → 12:00',
              createdAtMs: 1000,
              watermarkFromMs: 500,
              watermarkToMs: 1000,
              markdown: '### [新爆热帖] 静音 NAS 长期调研 [T1]',
            ),
          ],
          model: 'gpt-6.1-terra',
        ),
        createdAtMs: now.millisecondsSinceEpoch,
        updatedAtMs: now.millisecondsSinceEpoch,
      );
      await artifactStore.save(seededDaily);
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          readerKeyboardHandleProvider.overrideWithValue(readerHandle),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final recordedEfforts = <LlmReasoningEffort>[];
      final recordedWebModes = <AiWebSearchMode>[];

      LlmProvider buildRecordingProvider(AppSettings s) {
        recordedEfforts.add(s.llmReasoningEffort);
        recordedWebModes.add(s.webSearchMode);
        return _StubLlmProvider(
          onChat: (messages, cancel) async => const LlmResponse(
            text:
                '{"featured_ids":["t_eff_1"],"deep_read_ids":[],"clusters":[]}',
            usage: LlmUsage(promptTokens: 10, completionTokens: 10),
          ),
          onStream: (cancel) => Stream<LlmChunk>.fromIterable(const <LlmChunk>[
            LlmChunk(
              text: '### [核心结论]\n- 已按所选思考深度完成分析 [1]。',
              usage: LlmUsage(promptTokens: 12, completionTokens: 18),
            ),
          ]),
        );
      }

      // ---- Part 1: ThreadSummaryPanel (Entries 1 & 2: Summary empty/header + QA composer) ----
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 't_eff_1',
                  locator: PageNumber(1),
                  initialTitle: '思考深度与统一联网验证帖',
                  boardId: '2',
                ),
                onLocatePost: (_) {},
                onOpenSettings: () {},
                providerBuilder: buildRecordingProvider,
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      // No frontend web-search toggle button anywhere.
      expect(find.byKey(const Key('ai_qa_web_search_toggle')), findsNothing);
      expect(find.text('联网'), findsNothing);
      expect(find.text('联网关'), findsNothing);

      // Empty summary split button inherits global 'medium' ('均衡'), left effort well is left of execute button.
      final emptyEffort = find.byKey(
        const Key('ai_summary_empty_effort_selector'),
      );
      expect(emptyEffort, findsOneWidget);
      expect(
        find.descendant(of: emptyEffort, matching: find.text('均衡')),
        findsOneWidget,
      );
      expect(
        tester.getCenter(emptyEffort).dx,
        lessThan(tester.getCenter(find.text('开始 AI 总结')).dx),
      );
      await tester.tap(emptyEffort);
      await tester.pumpAndSettle();
      await tester.tap(find.text('深度'));
      await tester.pumpAndSettle();
      // Picking effort only changes tier without auto-triggering execution or polluting global setting.
      expect(recordedEfforts, isEmpty);
      expect(
        container.read(appSettingsProvider).llmReasoningEffort,
        LlmReasoningEffort.medium,
      );

      await tester.tap(find.text('开始 AI 总结'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(recordedEfforts.last, LlmReasoningEffort.high);
      expect(recordedWebModes.last, AiWebSearchMode.off);

      // Summary Bridge α keeps its plain circular send button (not converted to split button).
      final bridgeSend = find.byKey(const Key('ai_summary_bridge_send'));
      expect(bridgeSend, findsOneWidget);
      expect(
        find.descendant(
          of: bridgeSend,
          matching: find.byIcon(FLucideIcons.arrowUp),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bridgeSend, matching: find.text('深度')),
        findsNothing,
      );

      // Cached summary header shows split effort button ('深度') and meta line includes '思考：深度'.
      expect(
        find.byKey(const Key('ai_summary_header_effort_selector')),
        findsOneWidget,
      );
      expect(find.textContaining('思考：深度'), findsOneWidget);

      // Change header effort to '极速' ('none') and regenerate.
      await tester.tap(
        find.byKey(const Key('ai_summary_header_effort_selector')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('极速'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_summary_refresh')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(recordedEfforts.last, LlmReasoningEffort.none);

      // Switch to Q&A tab -> no web toggle, split send button starts from global 'medium'.
      await tester.tap(find.text('追问本帖'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_qa_web_search_toggle')), findsNothing);
      final qaEffort = find.byKey(const Key('ai_qa_effort_selector'));
      expect(qaEffort, findsOneWidget);
      expect(
        find.descendant(of: qaEffort, matching: find.text('均衡')),
        findsOneWidget,
      );
      expect(
        tester.getCenter(qaEffort).dx,
        lessThan(tester.getCenter(find.byKey(const Key('ai_qa_send'))).dx),
      );
      // Composer send zone is icon-only (no '发送' label).
      expect(find.text('发送'), findsNothing);

      // Updating global default to 'low' ('轻思') syncs panels without local override.
      await container
          .read(appSettingsProvider.notifier)
          .saveLlmConfig(
            aiEnabled: true,
            threadSummaryEnabled: true,
            presetId: 'openai',
            baseUrl: 'https://api.openai.com/v1',
            model: 'gpt-6.1-terra',
            contextWindow: 128000,
            maxOutputTokens: 3200,
            dailyTokenLimit: 300000,
            monthlyTokenLimit: 5000000,
            llmReasoningEffort: LlmReasoningEffort.low,
            webSearchMode: AiWebSearchMode.auto,
            apiKey: 'sk-test',
          );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: qaEffort, matching: find.text('轻思')),
        findsOneWidget,
      );

      // Even with empty Q&A input, left effort well stays interactive and switches locally to 'high' ('深度').
      final countBeforeQaEffort = recordedEfforts.length;
      await tester.tap(qaEffort);
      await tester.pumpAndSettle();
      await tester.tap(find.text('深度'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: qaEffort, matching: find.text('深度')),
        findsOneWidget,
      );
      expect(recordedEfforts.length, countBeforeQaEffort);
      // Tapping disabled send while empty does not fire.
      await tester.tap(find.byKey(const Key('ai_qa_send')));
      await tester.pumpAndSettle();
      expect(recordedEfforts.length, countBeforeQaEffort);

      await tester.enterText(find.byKey(const Key('ai_qa_input')), '总结要点？');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_qa_send')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(recordedEfforts.last, LlmReasoningEffort.high);
      // Web search mode now follows updated global setting (auto).
      expect(recordedWebModes.last, AiWebSearchMode.auto);
      expect(
        container.read(appSettingsProvider).llmReasoningEffort,
        LlmReasoningEffort.low,
      );

      // ---- Part 2: IntelligenceHubPage (Entries 3, 4, 5, 6) ----
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (_) {},
                onOpenSettings: () {},
                providerBuilder: buildRecordingProvider,
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      // Zero web-search buttons anywhere in Intelligence Hub.
      expect(find.text('联网'), findsNothing);
      expect(find.text('联网关'), findsNothing);
      expect(
        find.byKey(const Key('daily_catchup_trigger_btn')),
        findsOneWidget,
      );
      // Global default remained untouched ('low') throughout all 6 local overrides.
      expect(
        container.read(appSettingsProvider).llmReasoningEffort,
        LlmReasoningEffort.low,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'Summary truncation recovery exposes effort selector to step down before retry, and followups refresh forces non-reasoning effort',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
        'llmReasoningEffort': 'high',
        'aiWebSearchMode': 'off',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_effort_fix_');
      final now = DateTime.now().toUtc();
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
        supportDirPath: tmp.path,
      );
      addTearDown(() async {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final seededPosts = <Post>[
        Post(
          id: 'p_fix_1',
          sortKey: 1,
          floor: 1,
          authorName: 'alice',
          authorId: '1',
          postedAt: now,
          rawHtml: '<p>正文</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('正文讨论内容。')]),
          ]),
        ),
      ];
      final readerHandle = ReaderKeyboardHandle()
        ..loadAllPosts = ({cancelToken, onPage}) async =>
            (title: '截断恢复测试帖', boardId: '2', posts: seededPosts);

      final container = ProviderContainer(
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
      );
      addTearDown(container.dispose);

      // 1. Followups refresh under global `high` effort must downgrade to `none`
      // so the dedicated 150-token cap is not exhausted by hidden reasoning tokens.
      await container
          .read(threadQaStoreProvider)
          .save(
            StoredThreadQaSession(
              siteId: repo.siteId,
              threadId: 't_fix_1',
              turns: const <ThreadQaTurn>[
                ThreadQaTurn(question: '原问', answer: '原答 [1]'),
              ],
              postIdsBySequence: const <int, String>{1: 'p_fix_1'},
              suggestedFollowups: const <String>['旧追问一'],
              coveredUntilSortKey: 1,
              model: 'gpt-6.1-terra',
              promptHash: 'h',
              updatedAt: now,
            ),
            previousUpdate: null,
          );
      LlmReasoningEffort? followupsEffortSeen;
      container
          .read(aiTaskOrchestratorProvider.notifier)
          .startThreadFollowupsRefresh(
            threadId: 't_fix_1',
            threadTitle: '截断恢复测试帖',
            boardId: '2',
            providerBuilder: (s) {
              followupsEffortSeen = s.llmReasoningEffort;
              return _StubLlmProvider(
                onStream: (_) => Stream<LlmChunk>.fromIterable(const <LlmChunk>[
                  LlmChunk(
                    text: '新问题一\n新问题二\n新问题三',
                    usage: LlmUsage(promptTokens: 10, completionTokens: 12),
                  ),
                ]),
              );
            },
          );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      expect(followupsEffortSeen, LlmReasoningEffort.none);

      // 2. Summary hits output limit at `high`, then user steps down to `none`
      // right inside the truncation recovery bar and succeeds on retry.
      final summaryEfforts = <LlmReasoningEffort>[];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 't_fix_1',
                  locator: PageNumber(1),
                  initialTitle: '截断恢复测试帖',
                  boardId: '2',
                ),
                onLocatePost: (_) {},
                onOpenSettings: () {},
                providerBuilder: (s) {
                  summaryEfforts.add(s.llmReasoningEffort);
                  if (s.llmReasoningEffort == LlmReasoningEffort.high) {
                    return _StubLlmProvider(
                      onStream: (_) =>
                          Stream<LlmChunk>.fromIterable(const <LlmChunk>[
                            LlmChunk(
                              text: '半截摘要…',
                              finishReason: 'length',
                              usage: LlmUsage(
                                promptTokens: 20,
                                completionTokens: 3200,
                              ),
                            ),
                          ]),
                    );
                  }
                  return _StubLlmProvider(
                    onStream: (_) =>
                        Stream<LlmChunk>.fromIterable(const <LlmChunk>[
                          LlmChunk(
                            text: '完整极速摘要 [1]。',
                            usage: LlmUsage(
                              promptTokens: 20,
                              completionTokens: 24,
                            ),
                          ),
                        ]),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始 AI 总结'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 140)),
      );
      await tester.pumpAndSettle();
      expect(summaryEfforts, <LlmReasoningEffort>[LlmReasoningEffort.high]);
      expect(
        find.byKey(const Key('ai_summary_limit_effort_selector')),
        findsOneWidget,
      );

      // Step down effort to 极速 directly from the recovery bar and retry.
      await tester.tap(
        find.byKey(const Key('ai_summary_limit_effort_selector')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('极速'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重新生成'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 140)),
      );
      await tester.pumpAndSettle();
      expect(summaryEfforts, <LlmReasoningEffort>[
        LlmReasoningEffort.high,
        LlmReasoningEffort.none,
      ]);
      expect(find.textContaining('完整极速摘要'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'MemberDossier AI Profile end-to-end: streaming generation, [P#] docked evidence jump, follow-up QA, background persistence across unmount, and exclusion from Intelligence Hub',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.now().toUtc();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmBaseUrl': 'https://api.example.com/v1',
        'llmModel': 'gpt-6.1-terra',
        'llmApiKey': 'sk-test-member-profile',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_member_ai_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Seed cached thread + post for UID 141634
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_espresso',
              boardId: '2',
              title: '家用半自动咖啡机避坑指南',
              authorName: 'op_guy',
              authorId: '100',
              createdDateMs: now.millisecondsSinceEpoch,
              lastPostAtMs: now.millisecondsSinceEpoch,
              lastPosterName: 'hummer',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              postId: 'p_coffee_12',
              threadId: 't_espresso',
              sortKey: 12,
              floor: const Value(12),
              authorName: 'hummer',
              authorId: '141634',
              postedAtMs: now.millisecondsSinceEpoch,
              rawHtml: '',
              contentJson: ContentCodec.encode(
                Content([
                  QuoteBlock([
                    TextBlock([const TextRun('两万预算买哪台？')]),
                  ], authorName: 'op_guy'),
                  TextBlock([const TextRun('用了两年辣妈 Micra，预热快且控温稳定。')]),
                ]),
              ),
              parserVersion: 3,
              contentHash: 'h_c12',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );

      final adapter = _StubAdapter();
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
      addTearDown(container.dispose);

      var callIdx = 0;
      final firstGate = Completer<void>();
      LlmProvider fakeProviderBuilder(AppSettings s) {
        final idx = callIdx++;
        return _StubLlmProvider(
          onStream: (cancel) async* {
            if (idx == 0) {
              yield const LlmChunk(text: '> **一句话侧写**：偏爱咖啡实测的温和老友。\n\n');
              await firstGate.future;
              if (cancel?.isCancelled == true) {
                throw const LlmCancelledException();
              }
              yield const LlmChunk(
                text:
                    '## 活跃领域与关注焦点\n'
                    '长期在 Discovery 讨论咖啡机实测 [P1]。\n\n'
                    '## 样本边界说明\n'
                    '基于本地 1 条缓存发言，样本偏少。\n'
                    '$followupMarker\n'
                    '- TA推荐哪款磨豆机\n'
                    '- TA还在哪些版块活跃\n'
                    '- TA买过二手器材吗',
                finishReason: 'stop',
                usage: LlmUsage(promptTokens: 120, completionTokens: 80),
              );
            } else {
              yield const LlmChunk(
                text:
                    '结合 [P1]，TA 实测辣妈 Micra 两年，认为预热快且控温稳定。\n'
                    '$followupMarker\n'
                    '- TA对保养怎么看\n'
                    '- TA用过其他品牌吗\n'
                    '- TA出过闲置吗',
                finishReason: 'stop',
                usage: LlmUsage(promptTokens: 90, completionTokens: 50),
              );
            }
          },
        );
      }

      ThreadSelection? openedSelection;
      Widget buildDossier({MemberDossierTab tab = MemberDossierTab.overview}) =>
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: MemberDossierView(
                  userId: '141634',
                  username: 'hummer',
                  initialTab: tab,
                  providerBuilderOverride: fakeProviderBuilder,
                  onOpenThread: (sel) => openedSelection = sel,
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildDossier());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // Click "生成画像" from Overview card -> switches to AI tab and starts streaming
      await tester.tap(
        find.byKey(const Key('member_overview_generate_profile')),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      expect(find.byKey(const Key('member_ai_stop_btn')), findsOneWidget);

      // Unmount MemberDossierView (simulating user closing drawer mid-run) -> task MUST keep running!
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      firstGate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );

      // Reopen MemberDossierView in AI tab -> hydrated completed portrait & [P1] chip!
      await tester.pumpWidget(buildDossier(tab: MemberDossierTab.aiProfile));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('偏爱咖啡实测的温和老友'), findsOneWidget);
      expect(find.byKey(const Key('member_ai_boundary_box')), findsOneWidget);
      expect(find.byKey(const Key('member_ai_followup_0')), findsOneWidget);

      // Tap [P1] citation chip -> docked evidence bar appears with quote & jump button
      final p1Chip = find.textContaining('P1').first;
      await tester.ensureVisible(p1Chip);
      await tester.tap(p1Chip);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('member_evidence_dock_P1')), findsOneWidget);
      expect(find.textContaining('↪ @op_guy'), findsOneWidget);

      // Tap "前往原楼 →" -> invokes onOpenThread with ContainingPost('p_coffee_12')
      await tester.tap(find.byKey(const Key('member_evidence_dock_jump')));
      await tester.pumpAndSettle();
      expect(openedSelection?.threadId, 't_espresso');
      expect(openedSelection?.locator, const ContainingPost('p_coffee_12'));

      // Send follow-up question via suggested chip -> appends QA turn while keeping main portrait
      await tester.tap(find.byKey(const Key('member_ai_followup_0')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('预热快且控温稳定'), findsOneWidget);
      expect(find.textContaining('画像追问 · 1 轮'), findsOneWidget);

      // Verify memberProfile artifact is persisted in LivingArtifactStore
      // AND NEVER leaks into Intelligence Hub dossier / daily lists!
      final livingStore = DriftLivingArtifactStore(db);
      final storedProfile = await livingStore.load(
        '4d4y',
        LivingArtifact.memberProfileId('141634'),
      );
      expect(storedProfile, isNotNull);
      expect(storedProfile!.kind, LivingArtifactKind.memberProfile);
      final qaReceipt = find.byKey(
        Key('member_qa_ledger_${storedProfile.qaTurns.single.id}'),
      );
      expect(qaReceipt, findsOneWidget);
      expect(find.byKey(const Key('member_ai_toggle_ledger')), findsOneWidget);
      await tester.ensureVisible(qaReceipt);
      await tester.tap(qaReceipt);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('editorial_step_ledger_timeline')),
        findsOneWidget,
      );

      final hubDailies = await livingStore.listByKind(
        '4d4y',
        LivingArtifactKind.daily,
      );
      final hubQa = await livingStore.listByKind(
        '4d4y',
        LivingArtifactKind.adHocQa,
      );
      expect(hubDailies.any((a) => a.id == 'member:141634'), isFalse);
      expect(hubQa.any((a) => a.id == 'member:141634'), isFalse);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (_) {},
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('hummer · 人物画像'), findsNothing);
      expect(find.textContaining('偏爱咖啡实测的温和老友'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'ThreadSummaryPanel keeps compact #n floor chips, pins close button on single-row mobile header, and preserves per-lens cached summaries',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'aiEnabled': true,
        'llmBaseUrl': 'https://api.openai.com/v1',
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final adapter = _StubAdapter();
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
      final tempDir = Directory.systemTemp.createTempSync('dejavu_lens_');
      addTearDown(() async {
        scheduler.close();
        await tester.runAsync(db.close);
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final secretStore = MemorySecretStore();
      await secretStore.writeApiKey('sk-test-123');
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
        avatarCache: AvatarDiskCache(tempDir),
        prefs: prefs,
        secretStore: secretStore,
      );
      await deps.summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 't_multi',
          coveredUntilSortKey: 2,
          coveredPostCount: 2,
          summaryMd: '## 概要\n标准视角结论 [2]',
          postIdsBySequence: const <int, String>{1: 'p1', 2: 'p2'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 11, 10, 0),
        ),
      );
      await deps.summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 't_multi',
          coveredUntilSortKey: 2,
          coveredPostCount: 2,
          summaryMd: '## 核心争议焦点\n争议视角结论 [2]',
          postIdsBySequence: const <int, String>{1: 'p1', 2: 'p2'},
          mode: SummaryMode.debate,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 11, 10, 5),
        ),
      );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_multi',
              postId: 'p2',
              floor: const Value<int>(2),
              sortKey: 2,
              authorId: 'u2',
              authorName: 'long_author_name_should_hide_inline',
              postedAtMs: DateTime.utc(
                2026,
                12,
                11,
                9,
                0,
              ).millisecondsSinceEpoch,
              rawHtml: '<p>二楼正文</p>',
              contentJson:
                  '{"blocks":[{"type":"text","inlines":[{"type":"text","text":"二楼正文"}]}]}',
              contentHash: 'h2',
              parserVersion: 1,
              fetchedAtMs: DateTime.utc(
                2026,
                12,
                11,
                9,
                5,
              ).millisecondsSinceEpoch,
            ),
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
      addTearDown(container.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: ThreadSummaryPanel(
                selection: const ThreadSelection(
                  threadId: 't_multi',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                onLocatePost: (_) {},
                onOpenSettings: () {},
                onClose: () {},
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

      // Compact header pins close button on the same top row as mode switcher.
      final modeSwitchRect = tester.getRect(find.text('脉络总结'));
      final closeRect = tester.getRect(find.byTooltip('收起 AI 侧栏 (S / Esc)'));
      expect(
        (closeRect.center.dy - modeSwitchRect.center.dy).abs(),
        lessThan(12),
      );
      expect(closeRect.right, greaterThan(340));

      // Compact floor chip omits inline author suffix, but tapping reveals it in docked bar.
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('long_author_name_should_hide_inline'), findsNothing);
      await tester.tap(find.text('#2'));
      await tester.pump();
      expect(
        find.text('#2 · long_author_name_should_hide_inline'),
        findsOneWidget,
      );

      // Switching lenses loads cached debate summary, then switching to uncached takeaways shows empty state.
      expect(find.textContaining('标准视角结论'), findsOneWidget);
      await tester.tap(find.text('争议与正反方'));
      await tester.pumpAndSettle();
      expect(find.textContaining('争议视角结论'), findsOneWidget);
      await tester.tap(find.text('干货清单'));
      await tester.pumpAndSettle();
      expect(find.text('开始 AI 总结'), findsOneWidget);
      // Switching back still has cached standard summary intact.
      await tester.tap(find.text('综合脉络'));
      await tester.pumpAndSettle();
      expect(find.textContaining('标准视角结论'), findsOneWidget);
    },
  );

  testWidgets(
    'ThreadSummaryPanel allows switching lenses while generating, runs lenses independently, and preserves active lens across collapse/reopen',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'aiEnabled': true,
        'llmBaseUrl': 'https://api.openai.com/v1',
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final adapter = _StubAdapter();
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
      final tempDir = Directory.systemTemp.createTempSync('dejavu_lens_run_');
      final secretStore = MemorySecretStore();
      await secretStore.writeApiKey('sk-test-123');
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
        avatarCache: AvatarDiskCache(tempDir),
        prefs: prefs,
        secretStore: secretStore,
      );
      await deps.summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 't_lens_run',
          coveredUntilSortKey: 2,
          coveredPostCount: 2,
          summaryMd: '## 概要\n标准视角已缓存结论 [1]',
          postIdsBySequence: const <int, String>{1: 'p1', 2: 'p2'},
          mode: SummaryMode.standard,
          model: 'gpt-6.1-terra',
          promptVersion: 2,
          createdAt: DateTime.utc(2026, 12, 11, 10, 0),
        ),
      );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_lens_run',
              postId: 'p1',
              floor: const Value<int>(1),
              sortKey: 1,
              authorId: 'u1',
              authorName: 'op_user',
              postedAtMs: DateTime.utc(
                2026,
                12,
                11,
                9,
                0,
              ).millisecondsSinceEpoch,
              rawHtml: '<p>主楼讨论内容</p>',
              contentJson:
                  '{"blocks":[{"type":"text","inlines":[{"type":"text","text":"主楼讨论内容"}]}]}',
              contentHash: 'h1',
              parserVersion: 1,
              fetchedAtMs: DateTime.utc(
                2026,
                12,
                11,
                9,
                5,
              ).millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_lens_run',
              postId: 'p2',
              floor: const Value<int>(2),
              sortKey: 2,
              authorId: 'u2',
              authorName: 'reply_user',
              postedAtMs: DateTime.utc(
                2026,
                12,
                11,
                9,
                10,
              ).millisecondsSinceEpoch,
              rawHtml: '<p>二楼反对意见与补充干货</p>',
              contentJson:
                  '{"blocks":[{"type":"text","inlines":[{"type":"text","text":"二楼反对意见与补充干货"}]}]}',
              contentHash: 'h2',
              parserVersion: 1,
              fetchedAtMs: DateTime.utc(
                2026,
                12,
                11,
                9,
                15,
              ).millisecondsSinceEpoch,
            ),
          );

      final debateGate = Completer<void>();
      final takeawaysGate = Completer<void>();
      final readerHandle = ReaderKeyboardHandle()
        ..loadAllPosts = ({cancelToken, onPage}) async => (
          title: '多视角测试帖',
          boardId: '2',
          posts: await repo.loadCachedThreadPosts('t_lens_run'),
        );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          readerKeyboardHandleProvider.overrideWithValue(readerHandle),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      var streamCallIndex = 0;
      addTearDown(() async {
        if (!debateGate.isCompleted) debateGate.complete();
        if (!takeawaysGate.isCompleted) takeawaysGate.complete();
        await tester.runAsync(() async {
          container.read(aiTaskOrchestratorProvider.notifier).cancelAll();
          container.dispose();
          scheduler.close();
          await db.close();
        });
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      Widget buildPanel({bool open = true}) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: open
                ? ThreadSummaryPanel(
                    selection: const ThreadSelection(
                      threadId: 't_lens_run',
                      locator: PageNumber(1),
                      initialTitle: '多视角测试帖',
                      boardId: '2',
                    ),
                    providerBuilder: (_) {
                      final callIdx = streamCallIndex++;
                      final isDebateCall = callIdx == 0;
                      return _StubLlmProvider(
                        onStream: (cancel) async* {
                          if (isDebateCall) {
                            yield const LlmChunk(
                              text: '## 争议焦点\n正在流式生成争议视角内容超过二十四个字符以确保立即可见',
                            );
                            await debateGate.future;
                            yield const LlmChunk(
                              text: '\n正反方总结完成 [2]',
                              finishReason: 'stop',
                              usage: LlmUsage(
                                promptTokens: 80,
                                completionTokens: 40,
                              ),
                            );
                          } else {
                            yield const LlmChunk(
                              text: '## 干货要点\n正在流式生成干货清单内容超过二十四个字符以确保立即可见',
                            );
                            await takeawaysGate.future;
                            yield const LlmChunk(
                              text: '\n干货清单整理完成 [2]',
                              finishReason: 'stop',
                              usage: LlmUsage(
                                promptTokens: 60,
                                completionTokens: 30,
                              ),
                            );
                          }
                        },
                      );
                    },
                    onLocatePost: (_) {},
                    onOpenSettings: () {},
                    onClose: () {},
                  )
                : const SizedBox.shrink(),
          ),
        ),
      );

      await tester.binding.setSurfaceSize(const Size(480, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(buildPanel(open: true));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();

      // 1) Starts on cached standard lens, then switch to debate and start generating.
      expect(find.textContaining('标准视角已缓存结论'), findsOneWidget);
      await tester.tap(find.text('争议与正反方'));
      await tester.pumpAndSettle();
      expect(find.text('开始 AI 总结'), findsOneWidget);

      await tester.tap(find.text('开始 AI 总结'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('ai_summary_cancel')), findsOneWidget);

      // 2) While debate is still generating, user CAN switch back to standard and read cached summary!
      await tester.tap(find.text('综合脉络'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('标准视角已缓存结论'), findsOneWidget);
      expect(find.byKey(const Key('ai_summary_cancel')), findsNothing);

      // 3) Switching back to debate shows it is still generating with its stream buffer intact.
      await tester.tap(find.text('争议与正反方'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('ai_summary_cancel')), findsOneWidget);
      expect(find.textContaining('正在流式生成争议视角内容'), findsOneWidget);

      // 3b) While debate is still generating, user can switch to takeaways and start generating it concurrently too!
      await tester.tap(find.text('干货清单'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('开始 AI 总结'), findsOneWidget);
      await tester.tap(find.text('开始 AI 总结'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('ai_summary_cancel')), findsOneWidget);
      expect(find.textContaining('正在流式生成干货清单内容'), findsOneWidget);

      // Switch back to debate -> still showing debate's own stream!
      await tester.tap(find.text('争议与正反方'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('正在流式生成争议视角内容'), findsOneWidget);
      takeawaysGate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 60));

      // 4) Collapse drawer while debate is generating, then reopen -> MUST stay on debate lens!
      await tester.pumpWidget(buildPanel(open: false));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(buildPanel(open: true));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('ai_summary_cancel')), findsOneWidget);
      expect(find.textContaining('正在流式生成争议视角内容'), findsOneWidget);

      // 5) Complete debate generation, then collapse and reopen -> MUST still open on debate lens!
      debateGate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('正反方总结完成'), findsOneWidget);

      await tester.pumpWidget(buildPanel(open: false));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(buildPanel(open: true));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('正反方总结完成'), findsOneWidget);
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
