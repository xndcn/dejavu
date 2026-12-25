import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Row = ({
  String title,
  int? color,
  bool rated,
  bool digest,
  bool sticky,
});

_Row _row(
  String title, {
  int? color,
  bool rated = false,
  bool digest = false,
  bool sticky = false,
}) =>
    (title: title, color: color, rated: rated, digest: digest, sticky: sticky);

final _rows = [
  _row('置顶：发帖前请先读一遍版规', color: 0xEE1B2E, sticky: true),
  _row('置顶：没有高亮的公告', sticky: true),
  _row(
    '加分、精华、高亮都有的长标题，需要折成两行才能放得下',
    color: 0x3C9D40,
    rated: true,
    digest: true,
  ),
  _row('只加分', rated: true),
  _row('短标题高亮', color: 0x3C9D40),
  _row('读过的高亮主题会一起变淡，标题也折到第二行看看', color: 0x3C9D40, rated: true),
  _row(
    'Folder Player 1.0: an Android music player for local files',
    color: 0x2897C5,
    digest: true,
  ),
  for (final (name, color) in const [
    ('红', 0xEE1B2E),
    ('橙', 0xEE5023),
    ('褐', 0x996600),
    ('蓝', 0x2B65B7),
    ('紫', 0x8F2A90),
    ('粉', 0xEC1282),
  ])
    _row('论坛的「$name」色高亮主题', color: color, rated: true),
];

class _Forum implements ForumAdapter {
  final start = DateTime.now().toUtc();

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async => Session(
    siteId: siteId,
    userId: '1',
    username: 'reader',
    restoredAt: start,
  );
  @override
  Future<Session> login(LoginRequest request) => restoreSession();
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const [
    Board(id: '2', name: 'Discovery'),
    Board(id: '6', name: 'Buy & Sell'),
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
    mode: mode,
    threads: [
      for (final (index, row) in _rows.indexed)
        ThreadSummary(
          id: '${2000 - index}',
          boardId: boardId,
          title: row.title,
          authorName: ['东山', '林间', '老船长', '知秋'][index % 4],
          authorId: '${index % 4 + 1}',
          createdDate: start.subtract(const Duration(hours: 2)),
          replyCount: 7 + index * 31,
          viewCount: 180,
          lastPostAt: start.subtract(Duration(minutes: index)),
          lastPosterName: '山风',
          isSticky: row.sticky,
          isDigest: row.digest,
          isRated: row.rated,
          hasImage: index.isOdd,
          titleStyle: row.color == null
              ? null
              : ThreadTitleStyle(color: row.color, bold: true),
        ),
    ],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => ThreadPage(
    threadId: threadId,
    boardId: '2',
    title: '散步',
    page: 1,
    totalPages: 1,
    posts: const [],
  );
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.invalid/$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('ratings and forum highlights render in the feed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
    });
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final dir = Directory.systemTemp.createTempSync('feed_highlight_');
    final forum = _Forum();
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(
      adapter: forum,
      db: db,
      scheduler: scheduler,
      reparser: const DiscuzIsolateReparser(useIsolate: false),
    );
    final deps = AppDependencies(
      adapter: forum,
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
      avatarCache: AvatarDiskCache(dir),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: dir.path,
    );
    await repo.refreshThreadList('2');
    await repo.saveReadProgress(threadId: '1995', lastReadReplyCount: 162);
    addTearDown(() async {
      scheduler.close();
      deps.disposeImages();
      await db.close();
      await dir.delete(recursive: true);
    });
    final capture = GlobalKey();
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
        child: RepaintBoundary(
          key: capture,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    final out = Directory(
      Platform.isAndroid
          ? '/sdcard/Download/dejavu_highlight_${DateTime.now().microsecondsSinceEpoch}'
          : const String.fromEnvironment(
              'HIGHLIGHT_OUT',
              defaultValue: '/tmp/dejavu_highlight',
            ),
    );
    final pane = find.byType(EditorialFeedPane);
    ScrollController scroll() => tester
        .widget<ListView>(
          find.descendant(of: pane, matching: find.byType(ListView)).first,
        )
        .controller!;
    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    Future<void> snap(String name) async {
      await settle();
      debugPrint('HIGHLIGHT $name');
      if (!const bool.fromEnvironment('HIGHLIGHT_CAPTURE')) return;
      await out.create(recursive: true);
      debugPrint('HIGHLIGHT_DIR=${out.path}');
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: Platform.isAndroid ? 2 : 1,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File(
        '${out.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    }

    final washes = find.descendant(
      of: pane,
      matching: find.byType(ForumTitleWash),
    );
    await settle();
    final settings = ProviderScope.containerOf(
      tester.element(pane),
      listen: false,
    ).read(appSettingsProvider.notifier);
    for (final theme in [
      DejavuThemePreference.xuanPaper,
      DejavuThemePreference.songYan,
      DejavuThemePreference.xuanQi,
    ]) {
      await settings.updateAppearance(themePreference: theme);
      await snap('${theme.name}-1-top');
      final row = find.byKey(const ValueKey('feed_1998'));
      expect(
        find.descendant(of: row, matching: find.byIcon(FLucideIcons.thumbsUp)),
        findsOneWidget,
      );
      for (final element in washes.evaluate()) {
        final wash = element.renderObject! as RenderForumTitleWash;
        expect(wash.strips, isNotEmpty);
        // Real fonts: each strip covers its line and leaves paper between.
        for (var i = 1; i < wash.strips.length; i++) {
          expect(
            wash.strips[i].top - wash.strips[i - 1].bottom,
            inInclusiveRange(1, 5),
          );
        }
      }
      await tester.tap(find.byKey(const Key('feed_pinned_toggle')));
      await snap('${theme.name}-2-pinned');
      expect(find.text('置顶：发帖前请先读一遍版规'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('置顶：发帖前请先读一遍版规'),
          matching: find.byType(ForumTitleWash),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('feed_pinned_toggle')));
      await settle();
      scroll().jumpTo(scroll().position.maxScrollExtent);
      await snap('${theme.name}-3-colors');
      scroll().jumpTo(0);
      await settle();
    }
    // The velocity ranking reads cached topics instead of the list page.
    await tester.tap(find.text('增速').first);
    await snap('velocity');
    expect(washes, findsWidgets);
    expect(
      find.descendant(of: pane, matching: find.byIcon(FLucideIcons.thumbsUp)),
      findsWidgets,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
