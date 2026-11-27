import 'dart:io';

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FlowStubAdapter implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '1',
    username: request.username,
    restoredAt: DateTime.utc(2026, 11, 27),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 11, 27),
  );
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
    threads: <ThreadSummary>[
      ThreadSummary(
        id: 'flow_101',
        boardId: boardId,
        title: '端到端流程验证帖子',
        authorName: 'alice',
        authorId: '10',
        createdDate: DateTime.utc(2026, 11, 27),
        replyCount: 5,
        viewCount: 100,
        lastPostAt: DateTime.utc(2026, 11, 27, 9, 0),
        lastPosterName: 'bob',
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
    title: '端到端流程验证帖子',
    page: 1,
    totalPages: 1,
    posts: <Post>[
      Post(
        id: 'flow_p1',
        sortKey: 1,
        floor: 1,
        authorName: 'alice',
        authorId: '10',
        postedAt: DateTime.utc(2026, 11, 27, 8, 0),
        rawHtml: '<p>hello</p>',
        contentHash: 'h1',
        content: Content(<Block>[
          TextBlock(const <Inline>[TextRun('这是端到端验证的正文内容。')]),
        ]),
      ),
    ],
  );
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Full browse flow from login restore to reader & theme toggle', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final tmp = Directory.systemTemp.createTempSync('dejavu_e2e_');
    final adapter = _FlowStubAdapter();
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
        child: const DejavuApp(enableWindowControls: false),
      ),
    );

    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump();

    expect(find.text('端到端流程验证帖子'), findsOneWidget);
    await tester.tap(find.text('端到端流程验证帖子'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump();

    expect(find.text('这是端到端验证的正文内容。'), findsOneWidget);

    // Toggle theme via global 'T' shortcut
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => db.close());
  });
}
