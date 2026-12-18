import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/search/ai_search_track_view.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../tool/eval_driver.dart' show syntheticForum;
import '../tool/simulated_forum/simulated_forum.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('remote search windows and AI handoff', (tester) async {
    await SimulatedForum.run(
      (world) async {
        final db = world.db;
        final repo = world.repository;
        SharedPreferences.setMockInitialValues({
          'enabledRootBoardsBySite': '{"4d4y":["2"]}',
          'session_site_id': '4d4y',
        });
        final prefs = await SharedPreferences.getInstance();
        final deps = AppDependencies(
          adapter: world.remote,
          database: db,
          scheduler: repo.scheduler,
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
        );
        final capture = GlobalKey();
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
        Finder key(String name) => find.byKey(Key(name));
        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          await tester.pump();
        }

        Future<void> show(String query, ForumSearchType type) async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: RepaintBoundary(
                key: capture,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: DejavuThemeFactory.materialTheme(
                    DejavuThemeTokens.xuanPaper,
                  ),
                  home: Scaffold(
                    body: UnifiedSearchSurface(
                      key: ValueKey(query),
                      onOpenThread: (_) {},
                      isDialog: Platform.isLinux,
                      launchArgs: UnifiedSearchLaunchArgs(
                        initialQuery: query,
                        initialTrack: UnifiedSearchTrack.remote,
                        initialRemoteType: type,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await settle();
        }

        Future<void> tap(String name) async {
          final target = key(name);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await settle();
        }

        Future<void> snap(String step) async {
          const dir = String.fromEnvironment('SEARCH_CAPTURE_DIR');
          if (dir.isEmpty) return;
          final boundary =
              capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(
            pixelRatio: tester.view.devicePixelRatio,
          );
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await Directory(dir).create(recursive: true);
          await File(
            '$dir/$step.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        }

        Future<void> days(int n) async {
          await tap('remote_filters_toggle');
          final id = 'remote_filter_days_$n';
          await tap(id);
          await snap('filter-$n');
          Navigator.of(tester.element(key(id))).pop();
          await settle();
        }

        Future<void> handoff(String expected) async {
          await tap('unified_remote_tail_to_ai_btn');
          final track = tester.widget<AiSearchTrackView>(
            find.byType(AiSearchTrackView),
          );
          expect(track.includeRemote, isTrue);
          expect(track.draftController.text, expected);
        }

        try {
          await show('防虫网', ForumSearchType.fulltext);
          await days(30);
          await snap('fulltext');
          await handoff('请在 4D4Y 全文搜索「防虫网」，只查近 30 天，核实原楼后归纳讨论，逐项标注来源。');
          await snap('fulltext-ai');

          world.advance(const Duration(days: 120));
          await show('原片', ForumSearchType.title);
          expect(key('unified_remote_tail_to_ai_btn'), findsOneWidget);
          await snap('all');
          await days(90);
          expect(key('unified_remote_empty_to_ai_btn'), findsOneWidget);
          expect(find.textContaining('近 90 天内'), findsOneWidget);
          await snap('recent');
          await days(365);
          expect(key('unified_remote_tail_to_ai_btn'), findsOneWidget);
          if (key('remote_filter_reset_inline').evaluate().isEmpty) {
            await tap('remote_filters_toggle');
            await tap('remote_filter_reset_btn');
          } else {
            await tap('remote_filter_reset_inline');
          }
          expect(key('unified_remote_tail_to_ai_btn'), findsOneWidget);
          await handoff('请在 4D4Y 按标题搜索「原片」，核实原楼后归纳讨论，逐项标注来源。');
          await snap('title-ai');
          expect(
            world.remote.calls
                .where((c) => c.operation == RemoteOperation.search)
                .map((c) => c.detail),
            [
              'fulltext/2/1/days=0',
              'fulltext/2/1/days=30',
              'title/2/1/days=0',
              'title/2/1/days=90',
              'title/2/1/days=365',
            ],
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await settle();
          container.dispose();
          deps.disposeImages();
        }
      },
      snapshot: syntheticForum([]),
      seed: ForumSeed.empty,
    );
  });
}
