import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/notice_fixture.dart';

class _Forum extends NoticeFixture {
  _Forum() : super(unread: 1, total: 101);
  final opened = <PageLocator>[];
  final now = DateTime.now().toUtc();
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async =>
      Session(siteId: siteId, userId: '1', username: '读者', restoredAt: now);
  @override
  Future<void> close() async {}
  @override
  Future<List<Board>> fetchBoards() async => [];
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.invalid/$threadId');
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
      ThreadSummary(
        id: '42',
        boardId: boardId,
        title: NoticeFixture.title,
        authorName: '山川',
        authorId: '4',
        createdDate: now.subtract(const Duration(days: 10)),
        replyCount: 127,
        viewCount: 321,
        lastPostAt: now,
        lastPosterName: 'river',
      ),
    ],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    opened.add(at);
    final pid = at is ContainingPost ? int.parse(at.postId) : 501;
    return ThreadPage(
      threadId: threadId,
      title: NoticeFixture.title,
      boardId: '2',
      page: 1,
      totalPages: 1,
      posts: [
        Post(
          id: '$pid',
          sortKey: pid,
          floor: pid - 373,
          authorName: '山川来信',
          authorId: '4',
          postedAt: now,
          content: Content([
            TextBlock([TextRun('从提醒回到原帖 · $pid')]),
          ]),
          rawHtml: '',
          contentHash: 'reply-$pid',
        ),
      ],
    );
  }

  @override
  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async => (items: <ConversationSummary>[], hasMore: false);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('App shell: reply search, page two, reader, NEW and back', (
    tester,
  ) async {
    final forum = _Forum();
    await forum.seed();
    final dir = await Directory.systemTemp.createTemp('dejavu-reply-shell');
    SharedPreferences.setMockInitialValues({
      'themePreference': Platform.isAndroid ? 'xuanQi' : 'xuanPaper',
      'session_user_id': '1',
      'session_username': '读者',
      'session_site_id': '4d4y',
      'dejavu.ai.notif_permission_requested': true,
      'ocr.guidePromptSeen': true,
      'semantic.guidePromptSeen': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final db = forum.db;
    final deps = AppDependencies(
      adapter: forum,
      database: db,
      scheduler: forum.repo.scheduler,
      repository: forum.repo,
      prefetcher: Prefetcher(forum.repo),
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
    addTearDown(() async {
      deps.disposeImages();
      await forum.dispose();
      if (dir.existsSync()) await dir.delete(recursive: true);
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
    final container = ProviderScope.containerOf(
      capture.currentContext!,
      listen: false,
    );
    final out = Directory(
      Platform.isAndroid
          ? '/sdcard/Download/dejavu_replies_${DateTime.now().microsecondsSinceEpoch}'
          : const String.fromEnvironment(
              'NOTICE_OUT',
              defaultValue: '/tmp/dejavu-reply-shell',
            ),
    );
    Finder key(String k) => find.byKey(ValueKey(k));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      await settle();
      debugPrint('REPLY $name');
      if (!const bool.fromEnvironment('NOTICE_CAPTURE')) return;
      await out.create(recursive: true);
      debugPrint('NOTICE_OUT=${out.path}');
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

    Future<void> waitFor(bool Function() ready, String name) async {
      for (var i = 0; i < 70; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
      await snap('error-$name');
      fail('Timeout $name');
    }

    Future<void> hit(Finder f, String name) async {
      await waitFor(() => f.evaluate().isNotEmpty, name);
      if (f.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(f.first);
        await settle();
      }
      await waitFor(
        () => f.hitTestable().evaluate().isNotEmpty,
        'visible-$name',
      );
      await tester.tap(f.hitTestable().first);
      await settle();
    }

    Future<void> back() async {
      if (Platform.isAndroid) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await settle();
    }

    final me = Platform.isAndroid
        ? find.text('我的')
        : find.byTooltip('我的档案与偏好设置');
    try {
      await waitFor(() => container.read(inboxProvider).replies == 1, 'hint');
      final box = container.read(inboxProvider);
      await hit(me, 'me');
      await hit(
        key(Platform.isAndroid ? 'me_inbox' : 'me_menu_inbox'),
        'inbox',
      );
      await waitFor(
        () => find.text('查看 100 条已读回复').evaluate().isNotEmpty,
        'history-link',
      );
      await snap('01-list');
      await hit(find.text('查看 100 条已读回复'), 'history');
      await waitFor(() => find.text('1 / 5').evaluate().isNotEmpty, 'pager');
      await snap('02-history');
      await tester.enterText(key('notice-search'), '老码头');
      await waitFor(
        () => find.text('1–11 / 11').evaluate().isNotEmpty,
        'search',
      );
      await snap('03-search');
      if (Platform.isLinux) {
        await back();
        expect(key('notice-search'), findsOneWidget);
        expect(box.history?.query, '老码头');
      }
      await hit(find.byTooltip('清空搜索'), 'clear');
      FocusManager.instance.primaryFocus?.unfocus();
      await waitFor(
        () => find.text('1 / 5').evaluate().isNotEmpty,
        'reset-search',
      );
      await hit(find.byTooltip('下一页'), 'next');
      await waitFor(
        () => find.text('2 / 5').evaluate().isNotEmpty,
        'second-page',
      );
      await snap('04-second');
      if (Platform.isAndroid) {
        addTearDown(() => SystemChrome.setPreferredOrientations([]));
        for (final orientation in [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.portraitUp,
        ]) {
          final wide = orientation == DeviceOrientation.landscapeLeft;
          await SystemChrome.setPreferredOrientations([orientation]);
          await waitFor(
            () => (tester.view.physicalSize.aspectRatio > 1) == wide,
            'rotation',
          );
          await settle();
          await snap(wide ? '04a-landscape' : '04b-portrait');
          await waitFor(
            () => find.text('2 / 5').evaluate().isNotEmpty,
            'preserve-history',
          );
          expect(key('history-p:42:480').hitTestable(), findsOneWidget);
        }
      }
      expect(forum.requests, 1);
      expect(box.replies, 1);
      expect(forum.opened, isEmpty);
      await hit(key('history-p:42:480'), 'open');
      await waitFor(
        () => find.byType(ThreadReaderPane).evaluate().isNotEmpty,
        'reader',
      );
      await waitFor(() => box.replies == 0, 'read');
      await snap('05-reader');
      expect(forum.opened.first, const ContainingPost('480'));
      expect(await forum.repo.unreadNoticeCount('1'), 0);
      if (Platform.isAndroid) {
        await back();
      } else {
        await hit(me, 'return');
      }
      await waitFor(
        () => find.text('2 / 6').evaluate().isNotEmpty,
        'return-history',
      );
      await snap('06-return');
      expect(
        forum.requests,
        1,
        reason: 'Reader return must not consume a new notification',
      );
      expect(key('history-p:42:480').hitTestable(), findsOneWidget);
      await back();
      await waitFor(
        () => find.text('查看全部 101 条回复').evaluate().isNotEmpty,
        'return-topics',
      );
      await snap('07-cleared');
      await back();
      await waitFor(
        () =>
            container.read(meWorkspaceSectionProvider) ==
            MeWorkspaceSection.overview,
        'return-me',
      );
      await snap('08-me');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    }
  });
}
