import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/board_visibility_sheet.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_link_router.dart';
import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu/features/settings/typography_studio_panel.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DecouplingStubAdapter implements ForumAdapter, ForumLinkResolver {
  _DecouplingStubAdapter({
    this.threadsByBoard = const <String, List<ThreadSummary>>{},
  });

  final Map<String, List<ThreadSummary>> threadsByBoard;
  final List<String> fetchedBoards = <String>[];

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
    fetchedBoards.add(boardId);
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: threadsByBoard[boardId] ?? const <ThreadSummary>[],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return ThreadPage(
      threadId: threadId,
      title: '隐藏版块测试帖 #$threadId',
      boardId: '6',
      page: 1,
      totalPages: 1,
      posts: <Post>[
        Post(
          id: 'p_$threadId',
          authorId: 'u6',
          authorName: 'seller',
          postedAt: DateTime.utc(2026, 12, 11, 10, 0),
          sortKey: 1,
          floor: 1,
          rawHtml: '九九新出相机镜头，箱说全。',
          content: Content(<Block>[
            TextBlock(<Inline>[const TextRun('九九新出相机镜头，箱说全。')]),
          ]),
          contentHash: 'h_$threadId',
        ),
      ],
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}

  @override
  ForumLinkTarget? resolveForumLink(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return null;
    if (uri.path.contains('viewthread.php')) {
      final tid = uri.queryParameters['tid'];
      if (tid != null && tid.isNotEmpty) {
        return ThreadLinkTarget(canonicalUri: uri, threadId: tid);
      }
    }
    if (uri.path.contains('forumdisplay.php')) {
      final fid = uri.queryParameters['fid'];
      if (fid != null && fid.isNotEmpty) {
        return BoardLinkTarget(canonicalUri: uri, boardId: fid);
      }
    }
    return null;
  }
}

class _TestEnv {
  _TestEnv._({
    required this.deps,
    required this.container,
    required this.adapter,
    required this.db,
    required this.tempDir,
  });

  final AppDependencies deps;
  final ProviderContainer container;
  final _DecouplingStubAdapter adapter;
  final DejavuDatabase db;
  final Directory tempDir;

  void disposeSync() {
    deps.scheduler.close();
    container.dispose();
    unawaited(db.close());
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }

  Future<void> dispose() async {
    deps.scheduler.close();
    container.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }
}

const _bothBoards = {'enabledRootBoardsBySite': '{"4d4y":["2","6"]}'};

Future<_TestEnv> _createEnv({
  Map<String, Object> initialPrefs = const <String, Object>{},
  Map<String, List<ThreadSummary>> threadsByBoard =
      const <String, List<ThreadSummary>>{},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await SharedPreferences.getInstance();
  final tempDir = Directory.systemTemp.createTempSync('dejavu_board_decouple_');
  final db = DejavuDatabase(NativeDatabase.memory());
  final adapter = _DecouplingStubAdapter(threadsByBoard: threadsByBoard);
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final catalog = siteBoardCatalog('4d4y');
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    reparser: const DiscuzIsolateReparser(useIsolate: false),
    catalog: catalog,
  );
  final secretStore = MemorySecretStore();
  final deps = AppDependencies(
    prefs: prefs,
    secretStore: secretStore,
    database: db,
    adapter: adapter,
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
  );
  final container = ProviderContainer(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: secretStore,
        ),
      ),
    ],
  );
  return _TestEnv._(
    deps: deps,
    container: container,
    adapter: adapter,
    db: db,
    tempDir: tempDir,
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 30));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('Module 1: Global board visibility settings, ordering & Trade dormancy', () {
    test(
      'keeps Discovery-only, Buy&Sell-only, reorders default board, blocks last disable, and sleeps Trade cleanly',
      () async {
        final env = await _createEnv();
        addTearDown(env.dispose);
        final catalog = env.container.read(boardCatalogProvider);
        final ctrl = env.container.read(appSettingsProvider.notifier);

        expect(env.container.read(visibleRootBoardIdsProvider), ['2']);
        expect(env.container.read(tradeExtensionEffectiveProvider), isFalse);
        expect(await ctrl.setBoardEnabled('4d4y', '6', true, catalog), isTrue);
        expect(env.container.read(visibleRootBoardIdsProvider), const <String>[
          '2',
          '6',
        ]);
        expect(env.container.read(tradeExtensionEffectiveProvider), isTrue);
        expect(env.container.read(activeParentBoardProvider), '2');

        // Hide Buy & Sell -> Discovery-only + Trade dormant without mutating preference.
        final hidBs = await ctrl.setBoardEnabled('4d4y', '6', false, catalog);
        expect(hidBs, isTrue);
        expect(env.container.read(visibleRootBoardIdsProvider), const <String>[
          '2',
        ]);
        expect(
          env.container.read(appSettingsProvider).tradeExtensionEnabled,
          isTrue,
        );
        expect(env.container.read(tradeExtensionEffectiveProvider), isFalse);

        // Attempting to disable last remaining board (Discovery) is rejected.
        final hidLast = await ctrl.setBoardEnabled('4d4y', '2', false, catalog);
        expect(hidLast, isFalse);
        expect(env.container.read(visibleRootBoardIdsProvider), const <String>[
          '2',
        ]);

        // Re-enable Buy & Sell -> Trade automatically restores!
        expect(await ctrl.setBoardEnabled('4d4y', '6', true, catalog), isTrue);
        expect(env.container.read(tradeExtensionEffectiveProvider), isTrue);

        // Reorder so Buy & Sell is primary default board; hide Discovery -> active board auto-switches to 6.
        await ctrl.reorderEnabledBoards('4d4y', const <String>[
          '6',
          '2',
        ], catalog);
        expect(env.container.read(visibleRootBoardIdsProvider), const <String>[
          '6',
          '2',
        ]);
        expect(await ctrl.setBoardEnabled('4d4y', '2', false, catalog), isTrue);
        expect(env.container.read(visibleRootBoardIdsProvider), const <String>[
          '6',
        ]);
        expect(env.container.read(activeParentBoardProvider), '6');
      },
    );
  });

  group(
    'Module 2 & 6: Feed masthead adaptive form, Popover Esc/shortcuts, 320dp x 1.5x & Settings',
    () {
      testWidgets(
        'Feed switches cleanly between dual-board tabs and single-board masthead, Popover traps single keys & Esc closes Popover first',
        (tester) async {
          final env = await _createEnv(
            initialPrefs: _bothBoards,
            threadsByBoard: <String, List<ThreadSummary>>{
              '2': <ThreadSummary>[
                ThreadSummary(
                  id: 't200',
                  boardId: '2',
                  title: 'Discovery 测试讨论帖',
                  authorName: 'alice',
                  authorId: 'u1',
                  createdDate: DateTime.utc(2026, 12, 11, 8, 0),
                  replyCount: 12,
                  viewCount: 100,
                  lastPostAt: DateTime.utc(2026, 12, 11, 10, 0),
                  lastPosterName: 'bob',
                ),
              ],
              '6': <ThreadSummary>[
                ThreadSummary(
                  id: 't600',
                  boardId: '6',
                  title: '出富士 X100VI 99新 11000 包邮',
                  authorName: 'seller',
                  authorId: 'u2',
                  createdDate: DateTime.utc(2026, 12, 11, 9, 0),
                  replyCount: 5,
                  viewCount: 80,
                  lastPostAt: DateTime.utc(2026, 12, 11, 11, 0),
                  lastPosterName: 'buyer',
                ),
              ],
            },
          );
          addTearDown(() async {
            BoardVisibilityManager.dismissActivePopover();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 50));
            env.disposeSync();
          });
          await tester.binding.setSurfaceSize(const Size(1280, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: env.container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.xuanPaper,
                ),
                home: DejavuKeyboardShortcutsLayer(
                  onOpenCommandPalette: () {},
                  child: Scaffold(
                    body: EditorialFeedPane(isWide: true, onOpenThread: (_) {}),
                  ),
                ),
              ),
            ),
          );
          await _settle(tester);

          // Dual-board mode: both Discovery & Buy & Sell shown directly (1-tap);
          // Tier 1 stays clutter-free without a dedicated sliders icon button.
          expect(find.text('Discovery'), findsOneWidget);
          expect(find.text('Buy & Sell'), findsOneWidget);
          expect(
            find.byKey(const Key('feed_single_board_title')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('feed_board_manage_button')),
            findsNothing,
          );

          // Tapping active board title (when no subforums) opens desktop anchored popover.
          await tester.tap(find.text('Discovery'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            find.byKey(const Key('board_visibility_popover')),
            findsOneWidget,
          );
          expect(BoardVisibilityManager.hasActivePopover, isTrue);

          // Single-key shortcut '2' MUST be blocked while popover is open!
          await tester.sendKeyDownEvent(LogicalKeyboardKey.digit2);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.digit2);
          await tester.pump();
          expect(env.container.read(activeParentBoardProvider), '2');

          // Hide Buy & Sell from inside popover -> single-board masthead activates.
          await tester.tap(
            find.byKey(const ValueKey<String>('board_visibility_switch_6')),
          );
          await _settle(tester);
          expect(
            find.byKey(const Key('feed_single_board_title')),
            findsOneWidget,
          );

          // Attempt to disable last board -> min-one notice shown.
          await tester.tap(
            find.byKey(const ValueKey<String>('board_visibility_switch_2')),
          );
          await tester.pump();
          expect(
            find.byKey(const Key('board_visibility_min_one_notice')),
            findsOneWidget,
          );

          // Esc closes popover first!
          await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            find.byKey(const Key('board_visibility_popover')),
            findsNothing,
          );
          expect(BoardVisibilityManager.hasActivePopover, isFalse);
        },
      );

      testWidgets(
        '320dp x 1.5x text scale zero-overflow across all three traditional themes (xuanPaper / songYan / xuanQi)',
        (tester) async {
          final env = await _createEnv(initialPrefs: _bothBoards);
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 50));
            env.disposeSync();
          });

          await tester.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final tokens in const <DejavuThemeTokens>[
            DejavuThemeTokens.xuanPaper,
            DejavuThemeTokens.songYan,
            DejavuThemeTokens.xuanQi,
          ]) {
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: env.container,
                child: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 640),
                    textScaler: TextScaler.linear(1.5),
                  ),
                  child: MaterialApp(
                    theme: DejavuThemeFactory.materialTheme(tokens),
                    home: Scaffold(
                      body: EditorialFeedPane(
                        isWide: false,
                        onOpenThread: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await _settle(tester);
            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const Key('feed_search_anchor_btn')),
              findsOneWidget,
            );
            // Search anchor stays locked to the far right edge even at 320dp x 1.5x.
            final searchRect = tester.getRect(
              find.byKey(const Key('feed_search_anchor_btn')),
            );
            expect(searchRect.right, closeTo(320 - 12, 1.5));
          }
        },
      );

      testWidgets(
        'Settings Behavior & Extensions shows board visibility card and dormant Trade hint when Buy & Sell hidden',
        (tester) async {
          final env = await _createEnv();
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 50));
            env.disposeSync();
          });
          final catalog = env.container.read(boardCatalogProvider);
          await env.container
              .read(appSettingsProvider.notifier)
              .setBoardEnabled('4d4y', '6', false, catalog);

          await tester.binding.setSurfaceSize(const Size(500, 900));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: env.container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.xuanPaper,
                ),
                home: const Scaffold(
                  body: TypographyAndBehaviorPanel(
                    fillViewport: true,
                    initialTab: AppearanceSettingsTab.behaviorAndExtensions,
                  ),
                ),
              ),
            ),
          );
          await _settle(tester);

          expect(
            find.byKey(const Key('settings_board_visibility_card')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('trade_extension_dormant_hint')),
            findsOneWidget,
          );
        },
      );
    },
  );

  group(
    'Module 3: AI Daily per-board tabs, single-board simplification & legacy compat',
    () {
      testWidgets(
        'shows per-board tabs when >=2 boards enabled, switches independent cards, hides tabs when single board, and reads legacy daily compat',
        (tester) async {
          final env = await _createEnv(initialPrefs: _bothBoards);
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 50));
            env.disposeSync();
          });
          final livingStore = DriftLivingArtifactStore(env.db);
          final now = DateTime(2026, 12, 11, 14, 0);
          final todayKey = localDateKey(now);
          final tMs = now.toUtc().millisecondsSinceEpoch;

          // Seed separate per-board catchup for Discovery (2) and Buy & Sell (6).
          await tester.runAsync(() async {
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
                        id: 'ed_d',
                        fromMs: tMs - 3600000,
                        toMs: tMs - 1000,
                        createdAtMs: tMs - 1000,
                        kind: 'normal',
                        cards: const <CatchupCard>[
                          CatchupCard(
                            id: 'c_d1',
                            threadId: 'td1',
                            boardId: '2',
                            title: 'Discovery 专属讨论卡',
                            fromFloor: 1,
                            toFloor: 10,
                            windowReplies: 9,
                            status: 'ok',
                            gist: 'D版独立追平要点',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                createdAtMs: tMs - 3600000,
                updatedAtMs: tMs - 1000,
              ),
            );
            await livingStore.save(
              LivingArtifact(
                siteId: '4d4y',
                id: LivingArtifact.dailyId(todayKey, boardId: '6'),
                kind: LivingArtifactKind.daily,
                dateKey: todayKey,
                title: '$todayKey · Buy & Sell 日报',
                boardScope: BoardScope.only(const <String>['6']),
                payload: LivingArtifactPayload(
                  catchup: DailyCatchupPayload(
                    editions: <CatchupEdition>[
                      CatchupEdition(
                        id: 'ed_bs',
                        fromMs: tMs - 3600000,
                        toMs: tMs - 1000,
                        createdAtMs: tMs - 1000,
                        kind: 'normal',
                        cards: const <CatchupCard>[
                          CatchupCard(
                            id: 'c_bs1',
                            threadId: 'tbs1',
                            boardId: '6',
                            title: 'Buy & Sell 专属行情卡',
                            fromFloor: 1,
                            toFloor: 8,
                            windowReplies: 7,
                            status: 'ok',
                            gist: 'BS版独立追平要点',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                createdAtMs: tMs - 3600000,
                updatedAtMs: tMs - 1000,
              ),
            );
            // Also seed legacy unified daily for yesterday to verify read-only compat.
            final yesterdayKey = localDateKey(DateTime(2026, 12, 10));
            await livingStore.save(
              LivingArtifact(
                siteId: '4d4y',
                id: LivingArtifact.dailyId(yesterdayKey),
                kind: LivingArtifactKind.daily,
                dateKey: yesterdayKey,
                title: '$yesterdayKey 日报',
                payload: LivingArtifactPayload(
                  catchup: DailyCatchupPayload(
                    editions: <CatchupEdition>[
                      CatchupEdition(
                        id: 'ed_leg',
                        fromMs: tMs - 86400000,
                        toMs: tMs - 82800000,
                        createdAtMs: tMs - 82800000,
                        kind: 'normal',
                        cards: const <CatchupCard>[
                          CatchupCard(
                            id: 'c_leg_d',
                            threadId: 't_leg_d',
                            boardId: '2',
                            title: '旧版统一日报 D 版历史卡',
                            fromFloor: 1,
                            toFloor: 12,
                            windowReplies: 11,
                            status: 'ok',
                            gist: '旧归档兼容可读',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                createdAtMs: tMs - 86400000,
                updatedAtMs: tMs - 82800000,
              ),
            );
          });

          await tester.binding.setSurfaceSize(const Size(1200, 820));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: env.container,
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

          // Dual-board eyebrow tab bar visible; starts on Discovery (2).
          expect(
            find.byKey(const Key('hub_board_eyebrow_tabs')),
            findsOneWidget,
          );
          expect(find.text('Discovery 专属讨论卡'), findsOneWidget);
          expect(find.text('Buy & Sell 专属行情卡'), findsNothing);

          // Switch to Buy & Sell tab -> independent Buy & Sell catchup card shown.
          await tester.tap(
            find.byKey(const ValueKey<String>('hub_board_tab_6')),
          );
          await _settle(tester);
          expect(find.text('Buy & Sell 专属行情卡'), findsOneWidget);
          expect(find.text('Discovery 专属讨论卡'), findsNothing);

          // Switch back to Discovery and inspect yesterday -> legacy daily compat shown!
          await tester.tap(
            find.byKey(const ValueKey<String>('hub_board_tab_2')),
          );
          await _settle(tester);
          final yesterdayKey = localDateKey(DateTime(2026, 12, 10));
          await tester.tap(find.byKey(Key('date_ruler_$yesterdayKey')));
          await _settle(tester);
          expect(find.text('旧版统一日报 D 版历史卡'), findsOneWidget);

          // Disable Buy & Sell -> board tab strip disappears cleanly.
          final catalog = env.container.read(boardCatalogProvider);
          await env.container
              .read(appSettingsProvider.notifier)
              .setBoardEnabled('4d4y', '6', false, catalog);
          await _settle(tester);
          expect(find.byKey(const Key('hub_board_eyebrow_tabs')), findsNothing);
        },
      );
    },
  );

  group('Module 4: Unified Search default board scope & hidden board isolation', () {
    testWidgets(
      'inherits active Feed board, expands to all subscribed boards on tap, and never leaks hidden board hits',
      (tester) async {
        final env = await _createEnv(initialPrefs: _bothBoards);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          env.disposeSync();
        });

        await tester.runAsync(() async {
          final nowMs = DateTime.utc(2026, 12, 11, 10).millisecondsSinceEpoch;
          await env.db
              .into(env.db.threadMetaTable)
              .insert(
                ThreadMetaTableCompanion.insert(
                  siteId: '4d4y',
                  threadId: 's_d',
                  boardId: '2',
                  title: 'NAS 静音机箱讨论',
                  authorName: 'alice',
                  authorId: 'u1',
                  createdDateMs: nowMs,
                  replyCount: const Value<int>(10),
                  viewCount: const Value<int>(100),
                  lastPostAtMs: nowMs,
                  lastPosterName: 'alice',
                  fetchedAtMs: nowMs,
                ),
              );
          await env.db
              .into(env.db.threadMetaTable)
              .insert(
                ThreadMetaTableCompanion.insert(
                  siteId: '4d4y',
                  threadId: 's_bs',
                  boardId: '6',
                  title: '出二手 NAS 机箱箱说全',
                  authorName: 'seller',
                  authorId: 'u2',
                  createdDateMs: nowMs,
                  replyCount: const Value<int>(3),
                  viewCount: const Value<int>(50),
                  lastPostAtMs: nowMs,
                  lastPosterName: 'seller',
                  fetchedAtMs: nowMs,
                ),
              );
        });

        await tester.binding.setSurfaceSize(const Size(900, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Dual-board with activeParent = '2' (Discovery).
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: UnifiedSearchSurface(
                  launchArgs: const UnifiedSearchLaunchArgs(
                    initialQuery: 'NAS',
                  ),
                  onOpenThread: (_) {},
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Default inherits Discovery ('2'): shows Discovery hit, excludes Buy & Sell hit.
        expect(find.byKey(const Key('search_board_scope_bar')), findsOneWidget);
        expect(
          find.textContaining('静音机箱讨论', findRichText: true),
          findsOneWidget,
        );
        expect(find.textContaining('机箱箱说全', findRichText: true), findsNothing);

        // One-tap expand to "全部已订阅" -> both visible boards appear.
        await tester.tap(find.byKey(const Key('search_scope_board_all')));
        await _settle(tester);
        expect(
          find.textContaining('静音机箱讨论', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('机箱箱说全', findRichText: true),
          findsOneWidget,
        );

        // Hide Buy & Sell -> rebuild search -> single-board badge & hidden board never leaks.
        final catalog = env.container.read(boardCatalogProvider);
        await env.container
            .read(appSettingsProvider.notifier)
            .setBoardEnabled('4d4y', '6', false, catalog);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: UnifiedSearchSurface(
                  key: const ValueKey<String>('single_board_search'),
                  launchArgs: const UnifiedSearchLaunchArgs(
                    initialQuery: 'NAS',
                  ),
                  onOpenThread: (_) {},
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        expect(
          find.byKey(const Key('search_single_board_scope_badge')),
          findsOneWidget,
        );
        expect(
          find.textContaining('静音机箱讨论', findRichText: true),
          findsOneWidget,
        );
        expect(find.textContaining('机箱箱说全', findRichText: true), findsNothing);
      },
    );
  });

  group('Module 5: Hidden board link C1 peek safety net & one-tap re-enable', () {
    testWidgets(
      'opening a hidden-board thread link enters C1 peek with warning strip and one-tap re-enable',
      (tester) async {
        final env = await _createEnv();
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          env.disposeSync();
        });
        final catalog = env.container.read(boardCatalogProvider);
        await env.container
            .read(appSettingsProvider.notifier)
            .setBoardEnabled('4d4y', '6', false, catalog);

        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late BuildContext hostCtx;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) {
                    hostCtx = ctx;
                    return const Center(child: Text('Host'));
                  },
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Open a link to a hidden-board thread (fid=6) even in direct mode -> safely lands in C1 peek.
        unawaited(
          openResolvedForumLinkWithContainer(
            hostCtx,
            env.container,
            ThreadLinkTarget(
              canonicalUri: Uri.parse(
                'https://www.4d4y.com/forum/viewthread.php?tid=6001',
              ),
              threadId: '6001',
            ),
            mode: ForumLinkOpenMode.direct,
            cachedMeta: const CachedThreadLinkMeta(
              threadId: '6001',
              title: '隐藏交易帖',
              boardId: '6',
              authorName: 'seller',
              replyCount: 3,
            ),
          ),
        );
        await _settle(tester);
        await tester.pump(const Duration(milliseconds: 350));

        expect(
          find.byKey(const Key('thread_peek_hidden_board_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('来自已隐藏版块「Buy & Sell」· 临时查看'),
          findsOneWidget,
        );
        expect(env.container.read(visibleRootBoardIdsProvider), const <String>[
          '2',
        ]);

        // Tap "重新启用" -> Buy & Sell re-enabled immediately and banner dismisses.
        await tester.tap(
          find.byKey(const Key('thread_peek_reenable_board_btn')),
        );
        await _settle(tester);
        expect(env.container.read(visibleRootBoardIdsProvider), contains('6'));
        expect(
          find.byKey(const Key('thread_peek_hidden_board_banner')),
          findsNothing,
        );
      },
    );
  });
}
