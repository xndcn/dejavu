import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/features/reader/image_reading_widgets.dart';
import 'package:dejavu/features/ai_studio/markdown_editorial_view.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/forum_attachment_service.dart';
import 'package:dejavu/core/image_save_service.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/gallery/image_progress.dart';
import 'package:dejavu/features/gallery/photo_hero_flight.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/reader/reader_sheets.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu/features/reader/reply_ribbon.dart';
import 'package:extended_image/extended_image.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kSecondaryMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/image_fixtures.dart';

ReaderImageEnvironment testImageEnvironment(
  ImageStoreFixture fixture,
  NetworkPolicyMonitor network,
) => (
  store: fixture.store,
  saver: ImageSaveService(fixture.store),
  network: network,
  mode: AutoFullImageMode.off,
  referer: null,
);

Future<ImageStoreFixture> createImageFixture(WidgetTester tester) async {
  final fixture = (await tester.runAsync(() async {
    final fixture = await ImageStoreFixture.create();
    // As in the app, where the index lands long before a reader mounts.
    // Requests deferred on the fake clock would never reach the real I/O
    // that `runAsync` drives; `forum_image_store_test` covers that window.
    await fixture.store.ready;
    return fixture;
  }))!;
  addTearDown(fixture.close);
  return fixture;
}

class _ReaderOcr extends ChangeNotifier implements OcrService {
  @override
  bool readerEnabled = true;
  @override
  bool get shouldShowGuidePrompt => false;
  final inputs = <(OcrOrigin, CachedForumImage, bool)>[];
  final finish = Completer<void>();

  @override
  Future<void> indexReaderImage(
    OcrOrigin origin,
    CachedForumImage image, {
    required bool thumbnail,
    required void Function(double) onProgress,
    required bool Function() wanted,
  }) async {
    if (!wanted()) return;
    inputs.add((origin, image, thumbnail));
    onProgress(.65);
    await finish.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReaderStubAdapter implements ForumAdapter {
  _ReaderStubAdapter(this.pages, {this.pageTwoReady});

  final Map<int, ThreadPage> pages;
  final Future<void>? pageTwoReady;
  final List<PageLocator> requestedLocators = <PageLocator>[];
  bool offline = false;
  Future<void>? replyGate;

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
  }) async {
    requestedLocators.add(at);
    if (replyGate != null) await replyGate;
    if (offline) throw const NetworkException();
    if (at == const PageNumber(2) && pageTwoReady != null) {
      await pageTwoReady;
    }
    return switch (at) {
      PageNumber(:final page) => pages[page] ?? pages.values.first,
      LastPage() => pages[pages.keys.reduce((a, b) => a > b ? a : b)]!,
      ContainingPost(:final postId) => pages.values.firstWhere(
        (p) => p.posts.any((post) => post.id == postId),
        orElse: () => pages.values.first,
      ),
    };
  }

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

class _NoticeAdapter extends _ReaderStubAdapter implements InboxForumAdapter {
  _NoticeAdapter(super.pages);
  @override
  InboxHint? get latestInboxHint => null;
  @override
  Stream<InboxHint> get inboxHints => const Stream.empty();
  @override
  Future<InboxPage<ThreadNotice>> fetchThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async => (items: <ThreadNotice>[], hasMore: false);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<Post> _replyTestPost(
  String id,
  int floor,
  String raw, {
  String? author,
}) async {
  final parsed = await const DiscuzIsolateReparser(
    useIsolate: false,
  ).reparse(raw);
  return Post(
    id: id,
    sortKey: int.parse(id),
    floor: floor,
    authorName: author ?? '作者$id',
    authorId: id,
    postedAt: DateTime.utc(2026, 11, 26, 10),
    content: parsed.content,
    rawHtml: raw,
    contentHash: parsed.contentHash,
  );
}

Post _datedFloor(int floor, DateTime postedAt, {bool tall = false}) {
  final isOp = floor == 1 || floor == 4;
  return Post(
    id: 'dated_$floor',
    sortKey: floor,
    floor: floor,
    authorName: isOp ? '楼主' : '读者',
    authorId: isOp ? '100' : '101',
    postedAt: postedAt,
    rawHtml: '<p>第 $floor 楼正文</p>',
    contentHash: 'dated-$floor',
    content: Content([
      for (var i = 0; i < (tall ? 24 : 1); i++)
        TextBlock([TextRun('第 $floor 楼的第 ${i + 1} 段正文')]),
    ]),
  );
}

ThreadPage _datedPage(int page, List<Post> posts, {String id = 'dated'}) =>
    ThreadPage(
      threadId: id,
      title: '阅读正文',
      boardId: '2',
      page: page,
      totalPages: 2,
      posts: posts,
    );

Future<void> _pumpReaderMotion(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<
  ({
    ForumRepository repository,
    _ReaderStubAdapter adapter,
    ProviderContainer container,
    ReaderKeyboardHandle keyboard,
    Future<void> Function(ThreadSelection, {bool settle}) open,
    Future<void> Function() close,
  })
>
_newRepliesTestReader(
  WidgetTester tester,
  Map<int, ThreadPage> pages, {
  required DateTime Function() clock,
  DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  Future<void>? pageTwoReady,
  bool withInbox = false,
  OcrService? ocr,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final adapter = withInbox
      ? _NoticeAdapter(pages)
      : _ReaderStubAdapter(pages, pageTwoReady: pageTwoReady);
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    clock: clock,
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
    avatarCache: AvatarDiskCache(Directory.systemTemp),
    prefs: prefs,
    secretStore: MemorySecretStore(),
  );
  final container = ProviderContainer(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      if (ocr != null) ...[
        ocrServiceProvider.overrideWithValue(ocr),
        imageReadingProvider.overrideWith((ref, key) => Stream.value(null)),
      ],
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: deps.secretStore,
        ),
      ),
    ],
  );
  addTearDown(() {
    container.dispose();
    scheduler.close();
  });
  return (
    repository: repo,
    container: container,
    adapter: adapter,
    keyboard: container.read(readerKeyboardHandleProvider),
    open: (ThreadSelection selection, {bool settle = true}) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(tokens),
            home: MediaQuery(
              data: const MediaQueryData(
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(body: ThreadReaderPane(selection: selection)),
            ),
          ),
        ),
      );
      if (!settle) return;
      if (pageTwoReady == null) {
        await tester.pumpAndSettle();
      } else {
        // The next-page loading indicator can keep scheduling frames.
        await _pumpReaderMotion(tester);
      }
    },
    close: () async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );
}

Finder _newRepliesDivider(int floor) =>
    find.byKey(ValueKey('new_replies_dated_$floor'));

Text _newRepliesLabel(WidgetTester tester, int floor) => tester.widget<Text>(
  find.descendant(of: _newRepliesDivider(floor), matching: find.byType(Text)),
);

void main() {
  for (final locator in <PageLocator>[
    const PageNumber(1),
    const ContainingPost('dated_2'),
  ]) {
    testWidgets('only a displayed thread clears local NEW via $locator', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 12, 16);
      final h = await _newRepliesTestReader(
        tester,
        {
          1: _datedPage(1, [_datedFloor(1, now), _datedFloor(2, now)]),
          2: _datedPage(2, [_datedFloor(3, now)]),
        },
        clock: () => now,
        withInbox: true,
      );
      await h.container
          .read(currentSessionProvider.notifier)
          .setSession(
            Session(
              siteId: '4d4y',
              userId: '1',
              username: 'reader',
              restoredAt: now,
            ),
          );
      await h.repository.saveThreadNotices('1', [
        (
          title: '主题',
          threadId: 'dated',
          postId: 'dated_2',
          author: 'river',
          time: '',
          postedAtMs: null,
          isNew: true,
        ),
      ]);
      final box = h.container.read(inboxProvider);
      await box.load(false);
      expect(box.replies, 1);
      h.adapter.offline = true;
      await h.open(ThreadSelection(threadId: 'dated', locator: locator));
      expect(box.replies, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      h.adapter.offline = false;
      await h.open(
        ThreadSelection(
          threadId: 'dated',
          locator: locator,
          spotlightOnEnter: locator is ContainingPost,
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(box.replies, 0);
      expect(box.noticeGroups.single.latest.isNew, isFalse);
      expect(await h.repository.unreadNoticeCount('1'), 0);
      await h.close();
    });
  }

  for (final theme in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.songYan,
    DejavuThemeTokens.xuanQi,
  ]) {
    testWidgets(
      'image reading contact sheet, gallery and archive at 320 / 1.5 ${theme.bgCanvas}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final harness = await _newRepliesTestReader(
          tester,
          {},
          clock: DateTime.now,
        );
        final store = DriftImageReadingStore(harness.repository.db);
        const image = ImageBlock(
          url: 'https://example.org/a',
          width: 200,
          height: 150,
        );
        const second = ImageBlock(
          url: 'https://example.org/b',
          width: 200,
          height: 150,
        );
        final key = forumImageKey(image.url);
        var opened = 0;
        Widget wrap(Widget child) => UncontrolledProviderScope(
          container: harness.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(theme),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 760),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: ReadingScope(threadId: '101', child: child),
                ),
              ),
            ),
          ),
        );
        Widget post(List<Block> blocks) => PostContentView(
          postId: 'p',
          content: Content(blocks),
          imageFloor: (
            floor: 1,
            askAi: () {},
            isBookmarked: false,
            hasNote: false,
            toggleBookmark: null,
            editBookmarkNote: null,
            removeBookmark: null,
            copyText: () {},
            copyLink: () {},
            openBrowser: () {},
          ),
          imageWidgetBuilder: (_, _, _, _) => ColoredBox(color: theme.bgSubtle),
          onLocatePost: (_) {},
          onOpenImage: (tag, block) => opened++,
        );
        await tester.pumpWidget(wrap(post([image, second])));
        await tester.pumpAndSettle();
        expect(find.textContaining('AI 读图'), findsNothing);
        expect(find.byType(PlateLabel), findsNothing);
        if (DejavuMotion.isDesktopPlatform()) {
          await tester.tapAt(
            tester.getCenter(find.byType(PostImage).first),
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
        } else {
          await tester.longPress(find.byType(PostImage).first);
        }
        await tester.pumpAndSettle();
        expect(find.text('✦ AI 读图'), findsOneWidget);
        Navigator.of(tester.element(find.text('✦ AI 读图'))).pop();
        await tester.pumpAndSettle();
        await store.upsert(
          StoredImageReading(
            siteId: '4d4y',
            imageKey: key,
            imageUrl: image.url,
            threadId: '101',
            postId: 'p',
            floor: 1,
            imageIndex: 1,
            shortLabel: '设备铭牌',
            summaryText: '背面型号',
            ocrText: 'X28',
            detailLevel: 'high',
            source: 'manual',
            model: 'main',
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('设备铭牌'), findsOneWidget);
        await tester.tap(find.byType(PostImage).first);
        expect(opened, 1);
        final rect = tester.getRect(find.byType(PostImage).first);
        await tester.tapAt(rect.bottomLeft + const Offset(20, -12));
        await tester.pumpAndSettle();
        expect(find.text('✦ AI 读图档案 · #1 楼图 1'), findsOneWidget);
        expect(opened, 1);
        expect(
          tester.getTopLeft(find.byType(ImageArchive)).dy,
          greaterThanOrEqualTo(rect.bottom),
        );
        await tester.tap(find.text('按原比例展开'));
        await tester.pumpAndSettle();
        expect(find.byType(PlateLabel), findsNothing);
        expect(find.text('展开 ▾'), findsOneWidget);
        await tester.pumpWidget(wrap(post([image])));
        await tester.pumpAndSettle();
        await tester.tap(find.text('展开 ▾'));
        await tester.pumpAndSettle();
        expect(find.text('X28'), findsNothing);
        await tester.tap(find.text('收起 ▴'));
        await tester.pumpAndSettle();
        expect(find.byType(ImageArchive), findsNothing);
        const target = AiImageTarget(
          threadId: '101',
          postId: 'p',
          floor: 1,
          imageIndex: 1,
          image: image,
          ref: '#1·1',
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: harness.container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(theme),
              home: ImageGalleryPage(
                items: const [
                  GalleryImageItem(
                    url: 'https://example.org/a',
                    heroTag: 'a',
                    target: target,
                  ),
                ],
                imageBuilder: (_, _) => ColoredBox(color: theme.bgCanvas),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('✦ 图注 ▾'));
        await tester.pumpAndSettle();
        expect(find.text('X28'), findsNothing);
        await tester.tap(find.text('文字'));
        await tester.pumpAndSettle();
        expect(find.text('X28'), findsOneWidget);
        expect(find.text('背面型号'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('X28'), findsNothing);
        expect(find.text('✦ 追问此图'), findsOneWidget);
        await tester.pumpWidget(wrap(post([image])));
        await tester.pumpAndSettle();
        await tester.tap(find.text('展开 ▾'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除标注'));
        await tester.pumpAndSettle();
        expect(await store.loadByKey('4d4y', key), isNull);
        expect(find.text('展开 ▾'), findsNothing);
        var selected = 0;
        const data = EditorialCitationData(
          key: 'I1',
          voice: EditorialCitationVoice.floor,
          code: '图1·#1',
          title: '读图',
          imageKey: 'abc',
        );
        await tester.pumpWidget(
          wrap(
            AiEditorialMarkdownView(
              markdown: '核验 [图1·#1] 和 [I1]',
              citationsByKey: const {'I1': data, '图1·#1': data},
              onSelectCitation: (_) => selected++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('[图1·#1]').last);
        expect(selected, 1);
        expect(tester.takeException(), isNull);
        await harness.close();
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.android,
      }),
    );
  }

  final attachment = FileBlock(
    attachmentId: '42',
    filename:
        'rtlplayground-v0.1.0-build-very-long-firmware-RUIYING_RY_8GT_1SX.bin',
    sizeBytes: 512 * 1024,
    downloadCount: 2,
    uploadedAt: DateTime(2026, 11, 29, 11, 54).toUtc(),
    description: '适用于这台设备的固件',
    downloadUrl: 'https://forum.test/forum/attachment.php?aid=signed',
  );
  const anotherAttachment = FileBlock(
    attachmentId: '43',
    filename: 'manual.pdf',
    sizeBytes: 2 * 1024,
  );
  const attachmentKey = (postId: 'attachment-post', attachmentId: '42');

  Widget attachmentsPage(
    ForumAttachmentService service,
    DejavuThemeTokens tokens,
    List<Block> blocks,
  ) => MaterialApp(
    theme: DejavuThemeFactory.materialTheme(tokens),
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(320, 720),
        textScaler: TextScaler.linear(1.5),
        disableAnimations: true,
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: PostContentView(
            postId: 'attachment-post',
            content: Content(blocks),
            attachmentEnvironment: (
              service: service,
              referer: service.forumBase.resolve('viewthread.php?tid=1'),
              openThread: () {},
            ),
            imageFloor: (
              floor: 7,
              askAi: () {},
              isBookmarked: false,
              hasNote: false,
              toggleBookmark: null,
              editBookmarkNote: null,
              removeBookmark: null,
              copyText: () {},
              copyLink: () {},
              openBrowser: () {},
            ),
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'attachment slip keeps its height and filename extension through five states in both themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final service = ForumAttachmentService(
        forumBase: Uri.parse('https://forum.test/forum/'),
      );
      addTearDown(service.dispose);
      final transfer =
          service.watch(attachmentKey)
              as ValueNotifier<AttachmentTransferState>;
      final slip = find.byKey(const ValueKey('attachment-slip'));
      for (final tokens in [
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.xuanQi,
      ]) {
        transfer.value = ForumAttachmentService.idle;
        await tester.pumpWidget(attachmentsPage(service, tokens, [attachment]));
        expect(slip, findsOneWidget);
        expect(find.textContaining(RegExp(r'….*\.bin$')), findsOneWidget);
        final height = tester.getSize(slip).height;
        for (final (state, status) in [
          (
            const AttachmentTransferState(
              AttachmentTransferPhase.downloading,
              receivedBytes: 256,
              totalBytes: 400,
            ),
            '64%',
          ),
          (
            const AttachmentTransferState(
              AttachmentTransferPhase.downloading,
              receivedBytes: 256,
            ),
            '256 B · 下载中',
          ),
          (
            const AttachmentTransferState(
              AttachmentTransferPhase.saved,
              receivedBytes: 512 * 1024,
            ),
            '已保存',
          ),
          (
            const AttachmentTransferState(
              AttachmentTransferPhase.failed,
              errorMessage: '传输中断',
            ),
            '传输中断',
          ),
          (
            const AttachmentTransferState(
              AttachmentTransferPhase.restricted,
              restrictedMessage: '积分不足',
            ),
            '积分不足',
          ),
        ]) {
          transfer.value = state;
          await tester.pumpAndSettle();
          expect(tester.getSize(slip).height, height);
          final statusText = tester.widget<Text>(
            find.textContaining(status).first,
          );
          expect(
            contrastRatio(statusText.style!.color!, tokens.bgSurface),
            greaterThanOrEqualTo(4.5),
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'only adjacent attachments stack and desktop right click uses the two-part menu',
    (tester) async {
      final service = ForumAttachmentService(
        forumBase: Uri.parse('https://forum.test/forum/'),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(
        attachmentsPage(service, DejavuThemeTokens.xuanPaper, [
          attachment,
          anotherAttachment,
          TextBlock(const [TextRun('正文')]),
          anotherAttachment,
        ]),
      );
      expect(find.byKey(const ValueKey('attachment-stack')), findsOneWidget);
      expect(find.byKey(const ValueKey('attachment-slip')), findsOneWidget);
      expect(find.text('ATTACHMENTS · 2 个附件'), findsOneWidget);
      final stack = find.byKey(const ValueKey('attachment-stack'));
      final gesture = await tester.startGesture(
        tester.getTopLeft(stack) + const Offset(30, 48),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((widget) => widget is PopupMenuItem<Object?>),
        findsWidgets,
      );
      expect(find.text('#7 楼附件'), findsOneWidget);
      expect(find.text('复制附件链接'), findsOneWidget);
      expect(find.text('复制本楼纯文本'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testWidgets(
    'narrow mobile exposes metadata and keeps opening the previous saved file after a failure',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);
      final service = ForumAttachmentService(
        forumBase: Uri.parse('https://forum.test/forum/'),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(
        attachmentsPage(service, DejavuThemeTokens.xuanPaper, [attachment]),
      );

      final more = find.byTooltip('更多附件操作');
      await tester.tap(more);
      await tester.pumpAndSettle();
      final sheet = find.byType(EditorialSheetContainer);
      expect(
        find.descendant(of: sheet, matching: find.textContaining('2 次下载')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.textContaining('11-29 11:54'),
        ),
        findsOneWidget,
      );
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();

      final transfer =
          service.watch(attachmentKey)
              as ValueNotifier<AttachmentTransferState>;
      transfer.value = const AttachmentTransferState(
        AttachmentTransferPhase.failed,
        errorMessage: '下载不完整，请重试',
        saved: SavedAttachment(
          path: '/Download/Dejavu/file.bin',
          fileName: 'file.bin',
          directory: '/Download/Dejavu',
          mimeType: 'application/octet-stream',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('打开'), findsOneWidget);
      expect(find.textContaining('下载不完整'), findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('用其他应用打开'), findsOneWidget);
      expect(find.text('重新下载'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'mobile long press and more expose share and the floor in the adaptive sheet',
    (tester) async {
      final service = ForumAttachmentService(
        forumBase: Uri.parse('https://forum.test/forum/'),
      );
      addTearDown(service.dispose);
      final transfer =
          service.watch(attachmentKey)
              as ValueNotifier<AttachmentTransferState>;
      transfer.value = const AttachmentTransferState(
        AttachmentTransferPhase.saved,
        saved: SavedAttachment(
          path: '/Download/Dejavu/file.bin',
          fileName: 'file.bin',
          directory: '/Download/Dejavu',
          mimeType: 'application/octet-stream',
        ),
      );
      await tester.pumpWidget(
        attachmentsPage(service, DejavuThemeTokens.xuanQi, [attachment]),
      );
      final slip = find.byKey(const ValueKey('attachment-slip'));
      await tester.longPressAt(tester.getTopLeft(slip) + const Offset(20, 24));
      await tester.pumpAndSettle();
      expect(find.byType(EditorialSheetContainer), findsOneWidget);
      expect(find.text('分享文件'), findsOneWidget);
      expect(find.text('复制原楼链接'), findsOneWidget);
      final sheetContext = tester.element(find.byType(EditorialSheetContainer));
      Navigator.of(sheetContext).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多附件操作'));
      await tester.pumpAndSettle();
      expect(find.text('用其他应用打开'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  for (final origin in [
    ReadOrigin.dailyCatalog,
    ReadOrigin.dailyBrief,
    ReadOrigin.dailySerendipity,
  ]) {
    testWidgets(
      'daily full reading flushes incremental seconds to ${origin.wire}',
      (tester) async {
        var now = DateTime(2026, 12, 16, 12);
        final reader = await _newRepliesTestReader(tester, {
          1: ThreadPage(
            threadId: 'dated',
            boardId: '2',
            title: '慢速摄影',
            page: 1,
            totalPages: 1,
            posts: [_datedFloor(1, now.subtract(const Duration(hours: 1)))],
          ),
        }, clock: () => now);
        await reader.open(
          ThreadSelection(
            threadId: 'dated',
            locator: const PageNumber(1),
            readOrigin: origin,
            returnToDaily: true,
            readTopic: '摄影',
          ),
        );
        final flusher = reader.container.read(activeReadFlusherProvider);
        for (final seconds in [9, 29]) {
          now = now.add(Duration(seconds: seconds));
          await tester.runAsync(() => flusher.flushNow());
        }
        final log = (await reader.repository.loadDailyReads(
          localDateKey(now),
        )).single;
        expect(log.activeSeconds, 38);
        expect(log.origin, origin.wire);
        expect(
          classifyRead(origin: origin, fullSeconds: log.fullSeconds).canFollow,
          origin == ReadOrigin.dailyCatalog,
        );
        if (origin == ReadOrigin.dailySerendipity) {
          final store = DriftLivingArtifactStore(reader.repository.db);
          expect(
            await store.load('4d4y', ReaderMemoryProfile.artifactId),
            isNull,
          );
          now = now.add(const Duration(seconds: 7));
          await tester.runAsync(() => flusher.flushNow());
          final profile = (await store.load(
            '4d4y',
            ReaderMemoryProfile.artifactId,
          ))!.payload.readerMemory!;
          expect(profile.discoveries.single.topic, '摄影');
          expect(profile.explorationEdges, isEmpty);
        }
        expect(reader.adapter.requestedLocators, hasLength(1));
        await reader.close();
      },
    );
  }
  testWidgets('a first visit stays free of markers after it writes progress', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 11, 29);
    final reader = await _newRepliesTestReader(tester, {
      1: _datedPage(1, [_datedFloor(1, now), _datedFloor(2, now)]),
      2: _datedPage(2, [_datedFloor(3, now.add(const Duration(hours: 1)))]),
    }, clock: () => now);
    await reader.open(
      const ThreadSelection(threadId: 'dated', locator: PageNumber(1)),
    );
    expect(
      await tester.runAsync(() => reader.repository.loadReadProgress('dated')),
      isNotNull,
    );
    await tester.runAsync(() => reader.keyboard.loadAllPosts!());
    await tester.pumpAndSettle();
    expect(_newRepliesDivider(3), findsNothing);
    expect(find.text('第 2 页'), findsOneWidget);
    await reader.close();
  });

  testWidgets(
    'reply entry uses the prior reply count and aligns the new reply divider',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.reset);
      final opened = DateTime.utc(2026, 11, 29);
      final later = opened.add(const Duration(minutes: 1));
      var now = opened;
      final reader = await _newRepliesTestReader(
        tester,
        {
          1: _datedPage(1, [
            _datedFloor(1, opened),
            _datedFloor(2, opened),
            _datedFloor(3, later),
          ]),
          2: _datedPage(2, [_datedFloor(4, later)]),
        },
        clock: () => now,
        tokens: DejavuThemeTokens.xuanQi,
      );
      await tester.runAsync(
        () => reader.repository.saveReadProgress(
          threadId: 'dated',
          lastReadPostId: 'dated_2',
          lastReadReplyCount: 1,
        ),
      );
      now = later.add(const Duration(hours: 1));
      await reader.open(
        const ThreadSelection(
          threadId: 'dated',
          locator: LastPage(),
          openReplies: true,
          replyCount: 3,
        ),
      );

      final canvas = find.byType(CustomScrollView);
      final divider = _newRepliesDivider(3);
      expect(divider, findsOneWidget);
      expect(_newRepliesDivider(4), findsNothing);
      expect(
        tester.getTopLeft(divider).dy,
        closeTo(tester.getTopLeft(canvas).dy, 0.5),
      );
      expect(_newRepliesLabel(tester, 3).textSpan!.toPlainText(), '新回复 · 2 条');
      expect(reader.adapter.requestedLocators, [const PageNumber(1)]);
      await tester.pump(const Duration(milliseconds: 1300));
      final recorded = await tester.runAsync(
        () => reader.repository.loadReadProgress('dated'),
      );
      expect(recorded?.lastReadPostId, 'dated_3');
      await reader.open(
        ThreadSelection(
          threadId: 'dated',
          locator: const LastPage(),
          openReplies: true,
          replyCount: recorded?.lastReadReplyCount,
        ),
      );
      expect(divider, findsNothing);
      expect(
        tester.getTopLeft(find.byKey(const Key('floor_header_dated_4'))).dy,
        closeTo(tester.getTopLeft(canvas).dy, 0.5),
      );
      expect(tester.takeException(), isNull);
      await reader.close();
    },
  );

  testWidgets(
    'reply entry shows cached #288 before a slow refresh and lands at #289',
    (tester) async {
      final opened = DateTime.utc(2026, 12, 15, 12);
      final later = opened.add(const Duration(minutes: 1));
      var now = opened;
      ThreadPage tail(int end) => ThreadPage(
        threadId: 'dated',
        title: '长帖',
        page: 6,
        totalPages: 6,
        posts: [
          for (var i = 251; i <= end; i++)
            _datedFloor(i, i <= 288 ? opened : later),
        ],
      );
      final pages = {6: tail(288)};
      final reader = await _newRepliesTestReader(
        tester,
        pages,
        clock: () => now,
      );
      await tester.runAsync(() async {
        await reader.repository.refreshThreadPage('dated', const PageNumber(6));
        await reader.repository.saveReadProgress(
          threadId: 'dated',
          lastReadPostId: 'dated_280',
        );
      });
      now = later;
      pages[6] = tail(294);
      final gate = Completer<void>();
      reader.adapter.requestedLocators.clear();
      reader.adapter.replyGate = gate.future;
      await reader.open(
        const ThreadSelection(
          threadId: 'dated',
          locator: LastPage(),
          openReplies: true,
          replyCount: 293,
        ),
        settle: false,
      );
      for (var frame = 0; frame < 16; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final canvas = find.byType(CustomScrollView);
      final preview = find.byKey(const Key('floor_header_dated_288'));
      expect(preview, findsOneWidget);
      expect(
        find.text('第 288 楼的第 1 段正文', findRichText: true).hitTestable(),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(preview).dy,
        closeTo(tester.getTopLeft(canvas).dy, .5),
      );
      expect(find.text('正在检查新回复…'), findsOneWidget);
      expect(reader.adapter.requestedLocators, [const PageNumber(6)]);
      await tester.pump(const Duration(milliseconds: 1500));
      final pending = await tester.runAsync(
        () => reader.repository.loadReadProgress('dated'),
      );
      expect(pending?.lastReadPostId, 'dated_280');
      expect(pending?.lastTailPage, 6);
      expect(pending?.lastTailPostId, 'dated_288');
      expect(pending?.lastOpenedAt, opened);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('正在检查新回复…'), findsNothing);
      expect(
        tester.getTopLeft(_newRepliesDivider(289)).dy,
        closeTo(tester.getTopLeft(canvas).dy, .5),
      );
      expect(
        _newRepliesLabel(tester, 289).textSpan!.toPlainText(),
        '新回复 · 6 条',
      );
      await tester.pump(const Duration(milliseconds: 1500));
      final confirmed = await tester.runAsync(
        () => reader.repository.loadReadProgress('dated'),
      );
      expect(confirmed?.lastReadPostId, 'dated_289');
      expect(confirmed?.lastTailPostId, 'dated_294');
      expect(tester.takeException(), isNull);
      await reader.close();
    },
  );

  testWidgets(
    'reply entry stops at the previous tail after hundreds of new pages',
    (tester) async {
      final opened = DateTime.utc(2026, 12, 15);
      final later = opened.add(const Duration(minutes: 1));
      var now = opened;
      ThreadPage page(int total) => ThreadPage(
        threadId: 'dated',
        title: '长帖',
        page: 600,
        totalPages: total,
        posts: [
          _datedFloor(29998, opened),
          if (total > 600) _datedFloor(29999, later),
        ],
      );
      final pages = {600: page(600)};
      final reader = await _newRepliesTestReader(
        tester,
        pages,
        clock: () => now,
      );
      await tester.runAsync(() async {
        await reader.repository.refreshThreadPage(
          'dated',
          const PageNumber(600),
        );
        await reader.repository.saveReadProgress(
          threadId: 'dated',
          lastReadPostId: 'dated_15000',
        );
      });
      pages[600] = page(1000);
      now = later;
      reader.adapter.requestedLocators.clear();
      await reader.open(
        const ThreadSelection(
          threadId: 'dated',
          locator: LastPage(),
          openReplies: true,
        ),
      );
      expect(_newRepliesDivider(29999), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(reader.adapter.requestedLocators, [const PageNumber(600)]);
      final saved = await tester.runAsync(
        () => reader.repository.loadReadProgress('dated'),
      );
      expect(saved?.lastReadPostId, 'dated_29999');
      expect(saved?.lastTailPage, 1000);
      expect(saved?.lastTailPostId, isNull);
      await reader.close();
    },
  );

  group('boundary paging is local-first', () {
    final now = DateTime.utc(2026, 12, 16);
    Map<int, ThreadPage> twoTallPages() => {
      1: _datedPage(1, [
        for (var i = 1; i <= 3; i++) _datedFloor(i, now, tall: true),
      ]),
      2: _datedPage(2, [
        for (var i = 4; i <= 6; i++) _datedFloor(i, now, tall: true),
      ]),
    };

    Future<void> scrollToEnd(WidgetTester tester) async {
      final controller = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      for (var i = 0; i < 6; i++) {
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        if (find
            .byKey(const Key('floor_header_dated_4'))
            .evaluate()
            .isNotEmpty) {
          return;
        }
      }
    }

    testWidgets('the next page reuses the read-ahead instead of refetching', (
      tester,
    ) async {
      final reader = await _newRepliesTestReader(
        tester,
        twoTallPages(),
        clock: () => now,
      );
      await reader.open(
        const ThreadSelection(threadId: 'dated', locator: PageNumber(1)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(reader.adapter.requestedLocators, [
        const PageNumber(1),
        const PageNumber(2),
      ]);
      await scrollToEnd(tester);
      expect(find.byKey(const Key('floor_header_dated_4')), findsOneWidget);
      // Exactly one download of page 2: the prefetch.
      expect(reader.adapter.requestedLocators, [
        const PageNumber(1),
        const PageNumber(2),
      ]);
      await reader.close();
    });

    testWidgets('an offline boundary still mounts the cached page', (
      tester,
    ) async {
      final reader = await _newRepliesTestReader(
        tester,
        twoTallPages(),
        clock: () => now,
      );
      await tester.runAsync(() async {
        await reader.repository.refreshThreadPage('dated', const PageNumber(1));
        await reader.repository.refreshThreadPage('dated', const PageNumber(2));
      });
      reader.adapter
        ..requestedLocators.clear()
        ..offline = true;
      await reader.open(
        const ThreadSelection(threadId: 'dated', locator: PageNumber(1)),
      );
      await scrollToEnd(tester);
      expect(find.byKey(const Key('floor_header_dated_4')), findsOneWidget);
      expect(reader.adapter.requestedLocators, isEmpty);
      await reader.close();
    });
  });

  testWidgets(
    'reply entry preserves a scrolled cache preview until the reader accepts',
    (tester) async {
      final now = DateTime.utc(2026, 12, 15);
      final pages = {
        2: _datedPage(2, [for (var i = 4; i <= 12; i++) _datedFloor(i, now)]),
      };
      final reader = await _newRepliesTestReader(
        tester,
        pages,
        clock: () => now,
      );
      await tester.runAsync(
        () => reader.repository.refreshThreadPage('dated', const PageNumber(2)),
      );
      pages[2] = _datedPage(2, [...pages[2]!.posts, _datedFloor(13, now)]);
      final gate = Completer<void>();
      reader.adapter.replyGate = gate.future;
      await reader.open(
        const ThreadSelection(
          threadId: 'dated',
          locator: LastPage(),
          openReplies: true,
        ),
      );
      final canvas = find.byType(CustomScrollView);
      final controller = tester.widget<CustomScrollView>(canvas).controller!;
      controller.jumpTo(controller.offset - 300);
      await tester.pumpAndSettle();
      final before = controller.offset;
      gate.complete();
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(before, .5));
      expect(find.text('查看最新回复'), findsOneWidget);
      await tester.tap(find.text('查看最新回复'));
      await tester.pumpAndSettle();
      expect(find.text('查看最新回复'), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(const Key('floor_header_dated_13'))).dy,
        closeTo(tester.getTopLeft(canvas).dy, .5),
      );
      await reader.close();
    },
  );

  testWidgets(
    'reply entry cancels pending refresh on exit without marking the preview read',
    (tester) async {
      final now = DateTime.utc(2026, 12, 15);
      final reader = await _newRepliesTestReader(tester, {
        1: _datedPage(1, [_datedFloor(1, now), _datedFloor(2, now)]),
      }, clock: () => now);
      await tester.runAsync(
        () => reader.repository.refreshThreadPage('dated', const PageNumber(1)),
      );
      final gate = Completer<void>();
      reader.adapter.replyGate = gate.future;
      await reader.open(
        const ThreadSelection(
          threadId: 'dated',
          locator: LastPage(),
          openReplies: true,
        ),
      );
      expect(find.byKey(const Key('floor_header_dated_2')), findsOneWidget);
      expect(reader.adapter.requestedLocators, [
        const PageNumber(1),
        const PageNumber(2),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        await tester.runAsync(
          () => reader.repository.loadReadProgress('dated'),
        ),
        isNull,
      );
      expect(tester.takeException(), isNull);
      await reader.close();
    },
  );

  testWidgets('reply entry keeps its read snapshot through offline retry', (
    tester,
  ) async {
    final opened = DateTime.utc(2026, 11, 29);
    final later = opened.add(const Duration(minutes: 1));
    var now = opened;
    final reader = await _newRepliesTestReader(tester, {
      1: _datedPage(1, [_datedFloor(1, opened), _datedFloor(2, opened)]),
      2: _datedPage(2, [_datedFloor(3, later), _datedFloor(4, later)]),
    }, clock: () => now);
    await tester.runAsync(() async {
      await reader.repository.refreshThreadPage('dated', const PageNumber(1));
      await reader.repository.saveReadProgress(
        threadId: 'dated',
        lastReadPostId: 'dated_2',
      );
    });
    reader.adapter.offline = true;
    now = later.add(const Duration(hours: 1));
    await reader.open(
      const ThreadSelection(
        threadId: 'dated',
        locator: LastPage(),
        openReplies: true,
      ),
    );
    expect(find.text('离线模式 · 正在阅读本地缓存'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1300));
    final offlineProgress = await tester.runAsync(
      () => reader.repository.loadReadProgress('dated'),
    );
    expect(offlineProgress?.lastOpenedAt, opened);

    reader.adapter.offline = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('离线模式 · 正在阅读本地缓存'), findsNothing);
    expect(_newRepliesDivider(3), findsOneWidget);
    expect(
      tester.getTopLeft(_newRepliesDivider(3)).dy,
      closeTo(tester.getTopLeft(find.byType(CustomScrollView)).dy, 0.5),
    );
    await reader.close();
  });

  testWidgets('manual page navigation recovers an offline reply landing', (
    tester,
  ) async {
    final opened = DateTime.utc(2026, 11, 29);
    final later = opened.add(const Duration(hours: 1));
    var now = opened;
    final reader = await _newRepliesTestReader(tester, {
      1: _datedPage(1, [_datedFloor(1, opened), _datedFloor(2, opened)]),
      2: _datedPage(2, [_datedFloor(3, later), _datedFloor(4, later)]),
    }, clock: () => now);
    await tester.runAsync(() async {
      await reader.repository.refreshThreadPage('dated', const PageNumber(1));
      await reader.repository.saveReadProgress(
        threadId: 'dated',
        lastReadPostId: 'dated_2',
      );
    });

    now = later;
    reader.adapter.offline = true;
    await reader.open(
      const ThreadSelection(
        threadId: 'dated',
        locator: LastPage(),
        openReplies: true,
      ),
    );
    final banner = find.text('离线模式 · 正在阅读本地缓存');
    expect(banner, findsOneWidget);

    // Page 1 is cached and still fresh, but connectivity has not recovered.
    reader.keyboard.jumpFirstFloor!();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1500));
    final offline = await tester.runAsync(
      () => reader.repository.loadReadProgress('dated'),
    );
    expect(banner, findsOneWidget);
    expect(offline?.lastReadPostId, 'dated_2');
    expect(offline?.lastOpenedAt, opened);

    reader.adapter.offline = false;
    reader.keyboard.jumpLastPage!();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('floor_header_dated_3')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    final recovered = await tester.runAsync(
      () => reader.repository.loadReadProgress('dated'),
    );
    expect(
      (banner.evaluate().length, recovered?.lastReadPostId),
      (0, 'dated_3'),
    );
    expect(recovered?.lastOpenedAt, later);
    await reader.close();
  });

  testWidgets(
    'first-time reply entry puts even a short last reply at the top',
    (tester) async {
      final now = DateTime.utc(2026, 11, 29);
      final reader = await _newRepliesTestReader(tester, {
        1: _datedPage(1, [_datedFloor(1, now)]),
        2: _datedPage(2, [_datedFloor(2, now), _datedFloor(3, now)]),
      }, clock: () => now);
      await reader.open(
        const ThreadSelection(
          threadId: 'dated',
          locator: LastPage(),
          openReplies: true,
        ),
        settle: false,
      );
      final canvas = find.byType(CustomScrollView);
      final last = find.byKey(const Key('floor_header_dated_3'));
      final earlier = find
          .byKey(const Key('floor_header_dated_2'))
          .hitTestable();
      for (var frame = 0; frame < 48; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          earlier,
          findsNothing,
          reason: 'The earlier floor flashed before alignment.',
        );
        if (last.hitTestable().evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(last).dy,
        closeTo(tester.getTopLeft(canvas).dy, 0.5),
      );
      expect(_newRepliesDivider(3), findsNothing);
      expect(find.textContaining('上次读到这里'), findsNothing);
      await reader.close();
    },
  );

  testWidgets('reply landing saves the aligned floor at a subpixel seam', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 11, 29);
    final reader = await _newRepliesTestReader(tester, {
      1: _datedPage(1, [_datedFloor(1, now)]),
      2: _datedPage(2, [_datedFloor(2, now, tall: true), _datedFloor(3, now)]),
    }, clock: () => now);
    await reader.open(
      const ThreadSelection(
        threadId: 'dated',
        locator: LastPage(),
        openReplies: true,
      ),
    );
    final canvas = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final controller = canvas.controller!;
    controller.jumpTo(controller.offset - 0.25);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    final saved = await tester.runAsync(
      () => reader.repository.loadReadProgress('dated'),
    );
    expect(saved?.lastReadPostId, 'dated_3');
    controller.jumpTo(controller.offset - 0.75);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    final scrolled = await tester.runAsync(
      () => reader.repository.loadReadProgress('dated'),
    );
    expect(scrolled?.lastReadPostId, 'dated_2');
    await reader.close();
  });

  for (final tokens in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.xuanQi,
  ]) {
    testWidgets(
      'floor dividers, new replies and bookmarks meet at 320px/1.5x in ${tokens.brightness}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 900);
        addTearDown(tester.view.reset);
        final entryTime = DateTime.utc(2026, 11, 28, 14);
        final newer = entryTime.add(const Duration(minutes: 1));
        var now = entryTime;
        final earlier = [_datedFloor(1, newer), _datedFloor(2, entryTime)];
        final later = [_datedFloor(3, newer), _datedFloor(4, newer)];
        final pages = {1: _datedPage(1, earlier), 2: _datedPage(2, later)};
        final reader = await _newRepliesTestReader(
          tester,
          pages,
          clock: () => now,
          tokens: tokens,
        );
        final bookmarkFloor = tokens.isDark ? 3 : 2;
        await tester.runAsync(
          () => reader.repository.saveReadProgress(
            threadId: 'dated',
            lastReadPostId: 'dated_$bookmarkFloor',
            lastReadReplyCount: 1,
          ),
        );
        now = newer.add(const Duration(hours: 1));
        await reader.open(
          const ThreadSelection(
            threadId: 'dated',
            locator: PageNumber(1),
            replyCount: 18,
          ),
        );
        expect(_newRepliesDivider(1), findsNothing);
        expect(_newRepliesDivider(2), findsNothing);
        expect(_newRepliesDivider(3), findsNothing);
        await tester.runAsync(() => reader.keyboard.loadAllPosts!());
        await tester.pumpAndSettle();

        final divider = _newRepliesDivider(3);
        final bookmark = find.byKey(ValueKey('last_read_dated_$bookmarkFloor'));
        final floorHeader = find.byKey(const Key('floor_header_dated_3'));
        expect(divider, findsOneWidget);
        expect(_newRepliesDivider(4), findsNothing);
        expect(
          _newRepliesLabel(tester, 3).textSpan!.toPlainText(),
          '新回复 · 2 条 · 第 2 页',
        );
        expect(find.text('第 2 页'), findsNothing);
        expect(find.text('上次读到这里'), findsOneWidget);
        expect(
          tester.getBottomLeft(bookmark).dy,
          lessThanOrEqualTo(tester.getTopLeft(divider).dy),
        );
        expect(
          tester.getBottomLeft(divider).dy,
          tester.getTopLeft(floorHeader).dy,
        );
        Finder floorBody(int floor) => find.byWidgetPredicate(
          (w) => w is PostContentView && w.postId == 'dated_$floor',
        );
        DecoratedBox floorDecoration(int floor) => tester
            .element(floorBody(floor))
            .findAncestorWidgetOfExactType<DecoratedBox>()!;
        for (final previous in {2, bookmarkFloor - 1}) {
          expect(
            (floorDecoration(previous).decoration as BoxDecoration).border,
            isNull,
          );
        }
        final floorThree = floorDecoration(3);
        expect(
          (floorThree.decoration as BoxDecoration).border,
          Border(bottom: BorderSide(color: tokens.borderSubtle, width: 1)),
        );
        final bodyRect = tester.getRect(floorBody(3));
        final dividerRect = tester.getRect(find.byWidget(floorThree));
        final nextHeader = find.byKey(const Key('floor_header_dated_4'));
        final nextHeaderRect = tester.getRect(nextHeader);
        expect(dividerRect.bottomLeft, nextHeaderRect.topLeft);
        expect(dividerRect.bottomRight, nextHeaderRect.topRight);
        expect(bodyRect.left - dividerRect.left, 20);
        expect(dividerRect.right - bodyRect.right, 20);
        expect(dividerRect.bottom - bodyRect.bottom, 24);
        final nextByline = tester.widget<AnimatedContainer>(
          find.descendant(
            of: nextHeader,
            matching: find.byType(AnimatedContainer),
          ),
        );
        expect(nextByline.padding, const EdgeInsets.fromLTRB(20, 12, 20, 10));
        final semantics = tester.widget<Semantics>(
          find.descendant(of: divider, matching: find.byType(Semantics)),
        );
        expect(semantics.properties.label, '以下为新回复，2 条 · 第 2 页');
        for (final span
            in (_newRepliesLabel(tester, 3).textSpan! as TextSpan).children!) {
          expect(
            contrastRatio(span.style!.color!, tokens.bgCanvas),
            greaterThanOrEqualTo(4.5),
          );
        }

        await reader.keyboard.locatePost!('dated_3', isAiCitation: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        Iterable<Color?> ancestorBackgrounds(Finder target) => tester
            .widgetList<DecoratedBox>(
              find.ancestor(of: target, matching: find.byType(DecoratedBox)),
            )
            .map((box) => (box.decoration as BoxDecoration).color);
        expect(
          ancestorBackgrounds(divider),
          isNot(contains(tokens.accentAiSoft)),
        );
        expect(
          ancestorBackgrounds(floorBody(3)),
          contains(tokens.accentAiSoft),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await reader.open(
          const ThreadSelection(
            threadId: 'dated',
            locator: PageNumber(2),
            replyCount: 18,
          ),
        );
        expect(
          _newRepliesLabel(tester, 3).textSpan!.toPlainText(),
          '新回复 · 2 条 · 第 2 页',
        );
        pages[1] = _datedPage(1, earlier, id: 'another');
        pages[2] = _datedPage(2, later, id: 'another');
        await reader.open(
          const ThreadSelection(threadId: 'another', locator: PageNumber(2)),
        );
        expect(floorHeader, findsOneWidget);
        expect(divider, findsNothing);
        expect(bookmark, findsNothing);
        await reader.close();
      },
    );
  }

  testWidgets(
    'new reply counts and cutoff survive progress, jumps and filters',
    (tester) async {
      final entryTime = DateTime.utc(2026, 11, 28, 14);
      final newer = entryTime.add(const Duration(minutes: 1));
      var now = entryTime;
      final pageTwo = Completer<void>();
      final reader = await _newRepliesTestReader(
        tester,
        {
          1: _datedPage(1, [
            _datedFloor(1, entryTime),
            _datedFloor(2, entryTime, tall: true),
            _datedFloor(3, newer),
            _datedFloor(4, newer, tall: true),
          ]),
          2: _datedPage(2, [_datedFloor(5, newer)]),
        },
        clock: () => now,
        pageTwoReady: pageTwo.future,
      );
      await tester.runAsync(
        () => reader.repository.saveReadProgress(
          threadId: 'dated',
          lastReadPostId: 'dated_2',
          lastReadReplyCount: 10,
        ),
      );
      now = newer.add(const Duration(hours: 1));
      Future<void> open(int? count) => reader.open(
        ThreadSelection(
          threadId: 'dated',
          locator: const PageNumber(1),
          replyCount: count,
        ),
      );
      await open(15);
      await reader.keyboard.locatePost!('dated_3');
      await _pumpReaderMotion(tester);
      expect(_newRepliesLabel(tester, 3).textSpan!.toPlainText(), '新回复 · 5 条');
      await tester.pump(const Duration(milliseconds: 1300));
      final saved = await tester.runAsync(
        () => reader.repository.loadReadProgress('dated'),
      );
      expect(saved?.lastOpenedAt, now);
      expect(saved?.lastReadPostId, anyOf('dated_2', 'dated_3'));
      expect(saved?.lastReadReplyCount, 15);

      final filterBtn = find.byKey(const Key('reader_view_filter_button'));
      await tester.tap(filterBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const Key('reader_view_filter_option_op')));
      await _pumpReaderMotion(tester);
      expect(_newRepliesDivider(3), findsNothing);
      expect(_newRepliesLabel(tester, 4).textSpan!.toPlainText(), '新回复 · 1+ 条');
      await tester.tap(find.byKey(const Key('reader_view_filter_clear_btn')));
      await _pumpReaderMotion(tester);
      expect(_newRepliesLabel(tester, 3).textSpan!.toPlainText(), '新回复 · 5 条');

      await open(11);
      expect(_newRepliesLabel(tester, 3).textSpan!.toPlainText(), '新回复 · 2+ 条');
      await open(null);
      expect(_newRepliesLabel(tester, 3).textSpan!.toPlainText(), '新回复 · 2+ 条');
      pageTwo.complete();
      await tester.pumpAndSettle();
      await tester.runAsync(() => reader.keyboard.loadAllPosts!());
      await tester.pumpAndSettle();
      expect(_newRepliesLabel(tester, 3).textSpan!.toPlainText(), '新回复 · 3 条');
      await tester.tap(filterBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const Key('reader_view_filter_option_op')));
      await tester.pumpAndSettle();
      expect(_newRepliesLabel(tester, 4).textSpan!.toPlainText(), '新回复 · 1 条');
      await reader.close();
    },
  );

  for (final tokens in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.xuanQi,
  ]) {
    testWidgets(
      'reply ribbons fit and remain selectable on ${tokens.brightness}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 720);
        addTearDown(tester.view.reset);
        final located = <String>[];
        final crossThread = <(String, String)>[];
        final opened = <String>[];
        String? selected;
        final longAuthor = List.filled(25, '又一年又三年').join();
        final target = await _replyTestPost('2', 2, '''
<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=5">5#</a><i>内层作者</i></strong><br>
<p>${List.filled(12, '原楼正文可以选择复制').join('<br>')}</p>
''', author: longAuthor);
        final remote = await _replyTestPost('8', 8, '<img src="pic.jpg">');
        final deleted = (await _replyTestPost(
          '3',
          3,
          '已删除原文',
        )).copyWith(isDeleted: true);
        final reply = await _replyTestPost('20', 20, '''
<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=2&amp;ptid=7">99#</a> <i>旧署名</i></strong><br>
<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=8">8#</a></strong><br>
<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=3">3#</a></strong><br>
同意 <a href="redirect.php?goto=findpost&amp;pid=2&amp;ptid=7">99#</a> 说的，
另见 <a href="redirect.php?goto=findpost&amp;pid=33&amp;ptid=9">另一主题</a>。
''');
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(tokens),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SelectionArea(
                  onSelectionChanged: (value) => selected = value?.plainText,
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: PostContentView(
                        content: reply.content,
                        postId: reply.id,
                        threadId: '7',
                        replyTargets: (
                          loaded: {'2': target, '8': remote, '3': deleted},
                          cached: null,
                          previousVisiblePostId: '2',
                        ),
                        onLocatePost: located.add,
                        onOpenThreadPost: (tid, pid) =>
                            crossThread.add((tid, pid)),
                        onOpenImage: (_, _) {},
                        onOpenUrl: opened.add,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final ribbon = find.byType(ReplyRibbon).first;
        final heading = find.text('回复 #2  $longAuthor');
        final preview = find.text('[图片]');
        final deletion = find.text('该楼层已删除');
        final locate = find.descendant(of: ribbon, matching: find.text('定位'));
        final backdrop = find.descendant(
          of: ribbon,
          matching: find.byType(AnimatedContainer),
        );
        BoxDecoration decoration() =>
            tester.widget<AnimatedContainer>(backdrop).decoration!
                as BoxDecoration;

        expect(find.byType(ReplyRibbon), findsNWidgets(3));
        expect(tester.widget<Text>(heading).overflow, TextOverflow.ellipsis);
        expect(decoration().color!.a, 0);
        expect(
          (decoration().border! as Border).left,
          BorderSide(color: tokens.borderStrong, width: 2),
        );
        expect(find.textContaining('原楼正文可以选择复制'), findsNothing);
        expect(preview, findsOneWidget);
        expect(tester.widget<Text>(preview).maxLines, 1);
        expect(
          tester.widget<Text>(deletion).style!.fontStyle,
          FontStyle.italic,
        );
        for (final background in [tokens.bgCanvas, tokens.bgSubtle]) {
          expect(
            contrastRatio(
              tester.widget<Text>(preview).style!.color!,
              background,
            ),
            greaterThanOrEqualTo(4.5),
          );
        }
        final locateButton = find.ancestor(
          of: locate,
          matching: find.byType(InkWell),
        );
        expect(tester.getSize(locateButton).height, greaterThanOrEqualTo(44));

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(heading));
        await tester.pump();
        expect(decoration().color, tokens.bgSubtle);
        await mouse.removePointer();
        await tester.pump();
        expect(decoration().color!.a, 0);

        await tester.tap(locate);
        expect(located, ['2']);
        expect(find.text('展开完整引用'), findsNothing);
        await tester.tap(heading);
        await tester.pump();
        expect(decoration().color, tokens.bgSubtle);
        expect(
          (decoration().border! as Border).left.color,
          tokens.accentPrimary,
        );
        expect(find.byType(ReplyRibbon), findsNWidgets(3));
        expect(find.text('展开完整引用'), findsOneWidget);
        final nested = find.text('#5 内层作者');
        await tester.tapAt(tester.getTopLeft(nested).translate(10, 10));
        expect(located, ['2', '5']);
        final selection = tester.state<SelectableRegionState>(
          find.byType(SelectableRegion),
        );
        selection.selectAll(SelectionChangedCause.keyboard);
        await tester.pump();
        expect(selected, contains('原楼正文可以选择复制'));
        selection.clearSelection();
        await tester.tap(heading);
        await tester.pump();
        expect(find.text('展开完整引用'), findsNothing);
        expect(decoration().color!.a, 0);

        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text('同意 #2 说的，\n另见 另一主题。'),
            matching: find.byType(RichText),
          ),
        );
        final text = paragraph.text.toPlainText();
        for (final link in ['#2', '另一主题']) {
          final start = text.indexOf(link);
          final box = paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: start,
                  extentOffset: start + link.length,
                ),
              )
              .first;
          await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
        }
        expect(located, ['2', '5', '2']);
        expect(crossThread, [('9', '33')]);
        expect(opened, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('reader reply ribbons use upgraded cache and jump back in-app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final temp = Directory.systemTemp.createTempSync('dejavu_reply_reader_');
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final cached = await _replyTestPost(
      '22',
      2,
      '<p>远距缓存原楼第一行<br>第二行</p><img src="pic.jpg" width="48" height="180">',
    );
    final uncached = await _replyTestPost('44', 50, '未缓存原楼正文');
    final previous = await _replyTestPost(
      '100',
      100,
      List.filled(20, '前一楼正文').join('<br>'),
    );
    final following = await _replyTestPost(
      '102',
      102,
      List.filled(32, '下一楼正文').join('<br>'),
    );
    final reply = await _replyTestPost('101', 101, '''
<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=22&amp;ptid=7">9#</a> <i>原作者</i></strong><br>
<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=44">50#</a></strong><br>
回复楼层正文
''');
    ThreadPage page(int number, List<Post> posts) => ThreadPage(
      threadId: '7',
      title: '报刊引线',
      boardId: '2',
      page: number,
      totalPages: 3,
      posts: posts,
    );
    final adapter = _ReaderStubAdapter({
      1: page(1, [cached]),
      2: page(2, [uncached]),
      3: page(3, [
        previous,
        reply.copyWith(
          content: Content([
            TextBlock(const [
              TextRun('回复 '),
              TextRun(
                '9#',
                href:
                    'https://www.4d4y.com/forum/redirect.php?goto=findpost&pid=22',
              ),
            ]),
          ]),
        ),
        following,
      ]),
    });
    final legacy = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
    );
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
      reparser: const DiscuzIsolateReparser(useIsolate: false),
    );
    await tester.runAsync(() async {
      await legacy.refreshThreadPage('7', const PageNumber(1));
      await legacy.refreshThreadPage('7', const PageNumber(3));
      adapter.pages[3] = page(3, [previous, reply, following]);
      adapter.requestedLocators.clear();
    });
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
      avatarCache: AvatarDiskCache(temp),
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
    addTearDown(() async {
      container.dispose();
      scheduler.close();
      await db.close();
      temp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: ThreadReaderPane(
              selection: const ThreadSelection(
                threadId: '7',
                locator: ContainingPost('101'),
              ),
              isWide: true,
              imageWidgetBuilder: (_, _, _, _) => const ColoredBox(
                key: Key('cached_reply_image'),
                color: Colors.black,
              ),
              galleryImageBuilder: (_, _) => const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    Future<void> settleReader() async {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
    }

    await settleReader();
    final cachedHeading = find.text('回复 #2  作者22');
    final uncachedHeading = find.text('回复 #50');
    final excerpt = find.text('远距缓存原楼第一行 第二行 [图片]');
    expect(cachedHeading, findsOneWidget);
    expect(excerpt, findsOneWidget);
    expect(tester.widget<Text>(excerpt).maxLines, 1);
    expect(uncachedHeading, findsOneWidget);
    expect(find.text('跳转'), findsOneWidget);
    expect(adapter.requestedLocators, isEmpty);
    final upgraded = await tester.runAsync(
      () => db.select(db.postCacheTable).get(),
    );
    expect(
      upgraded!
          .where((row) => ['101', '22'].contains(row.postId))
          .map((row) => row.parserVersion),
      unorderedEquals([5, 5]),
    );

    final cachedRibbon = find.ancestor(
      of: cachedHeading,
      matching: find.byType(ReplyRibbon),
    );
    final restingHeight = tester.getSize(cachedRibbon).height;
    await tester.tap(cachedHeading);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final transitionalHeight = tester.getSize(cachedRibbon).height;
    await tester.pumpAndSettle();
    expect(transitionalHeight, greaterThan(restingHeight));
    expect(
      tester.getSize(cachedRibbon).height,
      greaterThan(transitionalHeight),
    );
    expect(find.text('展开完整引用'), findsOneWidget);
    await tester.tap(find.text('展开完整引用'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cached_reply_image')));
    await tester.pumpAndSettle();
    expect(find.byType(ImageGalleryPage), findsOneWidget);
    expect(find.text('图 1 / 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(cachedHeading);
    await tester.pumpAndSettle();
    expect(excerpt, findsOneWidget);
    expect(adapter.requestedLocators, isEmpty);

    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(scroll.offset + 18);
    await tester.pumpAndSettle();
    final replyTop = tester.getTopLeft(cachedHeading).dy;
    await tester.tap(uncachedHeading);
    await settleReader();
    expect(adapter.requestedLocators, contains(const ContainingPost('44')));
    expect(find.text('未缓存原楼正文'), findsOneWidget);
    await tester.tap(find.text('返回 #101 楼'));
    await settleReader();
    expect(cachedHeading, findsOneWidget);
    expect(tester.getTopLeft(cachedHeading).dy, closeTo(replyTop, 0.5));
    await tester.tap(
      find.descendant(of: cachedRibbon, matching: find.text('定位')),
    );
    await settleReader();
    expect(find.text('远距缓存原楼第一行\n第二行'), findsOneWidget);
    expect(find.text('返回 #101 楼'), findsOneWidget);
    expect(
      adapter.requestedLocators,
      isNot(contains(const ContainingPost('22'))),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settleReader();
  });

  testWidgets(
    'reply jump-back pill names the tapped floor even when an earlier floor sits at viewport top',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final temp = Directory.systemTemp.createTempSync('dejavu_jump_origin_');
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );

      final posts = <Post>[
        await _replyTestPost('101', 1, '首楼正文'),
        await _replyTestPost('102', 2, '二楼正文'),
        await _replyTestPost('103', 3, '三楼正文'),
        await _replyTestPost('104', 4, '四楼正文'),
        await _replyTestPost('105', 5, '五楼正文'),
        await _replyTestPost('106', 6, '六楼正文，停在视口顶部'),
        await _replyTestPost('107', 7, '七楼简短回复'),
        await _replyTestPost(
          '108',
          8,
          '<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=102&amp;ptid=77">2#</a> <i>作者102</i></strong><br>八楼正文',
        ),
        await _replyTestPost(
          '109',
          9,
          '<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=101&amp;ptid=77">1#</a> <i>作者101</i></strong><br>九楼正文',
        ),
        await _replyTestPost(
          '110',
          10,
          List.filled(24, '十楼填充文本用于支撑滚动高度').join('<br>'),
        ),
      ];
      final page1 = ThreadPage(
        threadId: '77',
        title: '短楼层跳转回溯测试',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: posts,
      );
      final adapter = _ReaderStubAdapter({1: page1});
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
        avatarCache: AvatarDiskCache(temp),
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
      addTearDown(() async {
        container.dispose();
        scheduler.close();
        await db.close();
        temp.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: '77',
                  locator: ContainingPost('106'),
                ),
                isWide: true,
              ),
            ),
          ),
        ),
      );

      Future<void> settle() async {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();
      }

      await settle();

      // Floor 6 sits at viewport top while floors 8 and 9 are visible below.
      expect(find.text('六楼正文，停在视口顶部'), findsOneWidget);
      expect(find.text('八楼正文'), findsOneWidget);
      expect(find.text('九楼正文'), findsOneWidget);

      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final offsetAtFloor6 = scroll.offset;

      // Tap locate on floor 8's reply ribbon -> pill must say `返回 #8 楼`, not `返回 #6 楼`.
      final floor8Ribbon = find.ancestor(
        of: find.text('回复 #2  作者102'),
        matching: find.byType(ReplyRibbon),
      );
      await tester.tap(
        find.descendant(of: floor8Ribbon, matching: find.text('定位')),
      );
      await settle();
      expect(find.text('返回 #8 楼'), findsOneWidget);
      expect(find.text('返回 #6 楼'), findsNothing);

      // Tapping the jump-back pill restores the viewport back to the exact pre-jump offset.
      await tester.tap(find.text('返回 #8 楼'));
      await settle();
      expect(scroll.offset, closeTo(offsetAtFloor6, 1.0));
      expect(find.byKey(const Key('reader_jump_back_pill')), findsNothing);

      // Tap locate on floor 9's reply ribbon -> pill must say `返回 #9 楼`, not `返回 #6 楼`.
      final floor9Ribbon = find.ancestor(
        of: find.text('回复 #1  作者101'),
        matching: find.byType(ReplyRibbon),
      );
      await tester.tap(
        find.descendant(of: floor9Ribbon, matching: find.text('定位')),
      );
      await settle();
      expect(find.text('返回 #9 楼'), findsOneWidget);
      expect(find.text('返回 #6 楼'), findsNothing);

      // Also verify returning from floor 9 restores the exact viewport position.
      await tester.tap(find.text('返回 #9 楼'));
      await settle();
      expect(scroll.offset, closeTo(offsetAtFloor6, 1.0));

      // Verify jumping to floor 6 (the viewport-top floor) from floor 8 still shows `返回 #8 楼`.
      final postsWithReplyTo6 = List<Post>.of(posts)
        ..[7] = await _replyTestPost(
          '108',
          8,
          '<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=106&amp;ptid=77">6#</a> <i>作者106</i></strong><br>八楼正文',
        );
      adapter.pages[1] = ThreadPage(
        threadId: '77',
        title: '短楼层跳转回溯测试',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: postsWithReplyTo6,
      );
      await tester.runAsync(
        () => repo.refreshThreadPage('77', const PageNumber(1)),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                key: ValueKey('reloaded_floor6_target'),
                selection: ThreadSelection(
                  threadId: '77',
                  locator: ContainingPost('106'),
                ),
                isWide: true,
              ),
            ),
          ),
        ),
      );
      await settle();
      final floor8To6Ribbon = find.ancestor(
        of: find.text('回复 #6  作者106'),
        matching: find.byType(ReplyRibbon),
      );
      await tester.tap(
        find.descendant(of: floor8To6Ribbon, matching: find.text('定位')),
      );
      await settle();
      expect(find.text('返回 #8 楼'), findsOneWidget);
      expect(find.text('返回 #6 楼'), findsNothing);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    },
  );

  testWidgets('page scrubber actions fit at 320dp with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHapticPageScrubberSheet(
                context,
                currentPage: 2,
                totalPages: 2,
                floorRange: (_) => '#21 – #40 楼',
                onJumpToPage: (page) => selected = page,
                onJumpToLastPage: () => selected = 2,
              ),
              child: const Text('页码'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('页码'));
    await tester.pumpAndSettle();
    for (final label in ['首楼 1#', '末页', '跳至第 2 页']) {
      final button = find.widgetWithText(EditorialButton, label);
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getRect(button).right, lessThanOrEqualTo(320));
    }
    await tester.tap(find.text('跳至第 2 页'));
    await tester.pumpAndSettle();
    expect(selected, 2);
  });

  testWidgets(
    'Loaded gallery images keep horizontal paging and vertical dismissal',
    (tester) async {
      const photos = [
        GalleryImageItem(url: 'https://example.invalid/one', heroTag: 'one'),
        GalleryImageItem(url: 'https://example.invalid/two', heroTag: 'two'),
      ];
      final fixture = await createImageFixture(tester);
      await tester.runAsync(() async {
        final bytes = await photoBytes(600, 400);
        for (final item in photos) {
          fixture.http.reply(item.url, bytes);
          final image = (await fixture.store.ensureFullImage(item.source))!;
          await warmPhoto(fixture.store.provider(image));
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ImageGalleryPage.open(
                  context,
                  items: photos,
                  store: fixture.store,
                ),
                child: Hero(
                  tag: photos.first.heroTag,
                  child: const Text('打开画廊'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开画廊'));
      await settleImageFrames(tester);
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is ExtendedImageGesture),
        findsWidgets,
      );
      Set<Object> activeGalleryHeroes() => tester
          .widgetList<HeroMode>(
            find.descendant(
              of: find.byType(ImageGalleryPage),
              matching: find.byWidgetPredicate(
                (widget) => widget is HeroMode && widget.child is Hero,
                skipOffstage: false,
              ),
            ),
          )
          .where((mode) => mode.enabled)
          .map((mode) => (mode.child as Hero).tag)
          .toSet();

      expect(activeGalleryHeroes(), {photos.first.heroTag});
      final swipe = await tester.startGesture(
        const Offset(640, 300),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 1; i <= 20; i++) {
        await swipe.moveBy(
          const Offset(-28, 0),
          timeStamp: Duration(milliseconds: 30 * i),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await swipe.up();
      await swipe.removePointer();
      await tester.pumpAndSettle();
      expect(find.text('图 2 / 2'), findsOneWidget);
      expect(activeGalleryHeroes(), {photos.last.heroTag});
      expect(find.byKey(const Key('gallery_filmstrip')), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('图 1').last);
      await tester.pumpAndSettle();
      expect(find.text('图 1 / 2'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('图 2 / 2'), findsOneWidget);
      Future<void> doubleTapImage() async {
        await tester.tapAt(const Offset(400, 300));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
      }

      double currentScale() => tester
          .state<ExtendedImageGestureState>(
            find
                .byWidgetPredicate((w) => w is ExtendedImageGesture)
                .hitTestable()
                .first,
          )
          .gestureDetails!
          .totalScale!;

      await doubleTapImage();
      expect(currentScale(), greaterThan(1));
      await tester.dragFrom(const Offset(400, 220), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(find.text('图 2 / 2'), findsOneWidget);
      await doubleTapImage();
      expect(currentScale(), closeTo(1, 0.01));
      final a = await tester.startGesture(const Offset(350, 280), pointer: 41);
      final b = await tester.startGesture(const Offset(450, 320), pointer: 42);
      await a.moveBy(const Offset(-85, -25));
      await b.moveBy(const Offset(85, 25));
      await tester.pump();
      expect(currentScale(), greaterThan(1.25));
      await a.up();
      await b.up();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(currentScale(), closeTo(1, .01));
      Future<void> wheel() async {
        tester.binding.handlePointerEventForSource(
          const PointerScrollEvent(
            position: Offset(410, 310),
            kind: PointerDeviceKind.mouse,
            scrollDelta: Offset(0, -120),
          ),
          source: TestBindingEventSource.test,
        );
        await tester.pumpAndSettle();
      }

      await wheel();
      expect(currentScale(), closeTo(1.12, .01));
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      await wheel();
      expect(currentScale(), closeTo(1.12, .01));
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(const Offset(400, 220));
      for (var i = 1; i <= 12; i++) {
        await drag.moveBy(
          const Offset(0, 18),
          timeStamp: Duration(milliseconds: i * 40),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageGalleryPage), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  for (final full in [false, true]) {
    testWidgets('reader automatic OCR follows image policy (original=$full)', (
      tester,
    ) async {
      final ocr = _ReaderOcr();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(ocr.dispose);
      final harness = await _newRepliesTestReader(
        tester,
        {},
        clock: DateTime.now,
        ocr: ocr,
      );
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      final fixture = await createImageFixture(tester);
      const source = ForumImageSource(
        'https://forum.test/photo',
        thumbUrl: 'https://forum.test/thumb',
      );
      late ImageResponseFixture reply;
      await tester.runAsync(() async {
        final bytes = await photoBytes(640, 400);
        reply = fixture.http.reply(
          source.fullUrl,
          bytes,
          pauseAfter: bytes.length ~/ 2,
        );
        fixture.http.reply(source.thumbUrl!, await photoBytes(112, 70));
        await fixture.store.ensureThumbnail(source);
        final preview = fixture.store.watch(source.thumbUrl!).value.image!;
        await warmPhoto(fixture.store.provider(preview, width: 320));
        if (full) {
          unawaited(fixture.store.ensureFullImage(source));
          await waitImageState(
            fixture.store,
            source.fullUrl,
            (s) => s.receivedBytes > 0,
          );
        }
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: ReadingScope(
                    threadId: '101',
                    child: PostContentView(
                      postId: 'p1',
                      content: Content([
                        ImageBlock(
                          url: source.fullUrl,
                          thumbUrl: source.thumbUrl,
                        ),
                      ]),
                      imageEnvironment: (
                        store: fixture.store,
                        saver: ImageSaveService(fixture.store),
                        network: network,
                        mode: full
                            ? AutoFullImageMode.always
                            : AutoFullImageMode.off,
                        referer: null,
                      ),
                      imageFloor: (
                        floor: 3,
                        askAi: null,
                        isBookmarked: false,
                        hasNote: false,
                        toggleBookmark: null,
                        editBookmarkNote: null,
                        removeBookmark: null,
                        copyText: () {},
                        copyLink: () {},
                        openBrowser: () {},
                      ),
                      onOpenImage: (_, _) {},
                      onLocatePost: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await settleImageFrames(tester);
      await tester.pumpAndSettle();
      if (full) {
        expect(ocr.inputs, isEmpty);
        expect(find.byKey(const Key('reader_image_progress')), findsOneWidget);
        await tester.runAsync(() async {
          reply.release();
          final state = await waitImageState(
            fixture.store,
            source.fullUrl,
            (s) => s.image != null,
          );
          await warmPhoto(fixture.store.provider(state.image!, width: 320));
        });
        await settleImageFrames(tester);
        await tester.pumpAndSettle();
      } else {
        expect(find.text('加载原图').hitTestable(), findsOneWidget);
      }
      await tester.pump(const Duration(milliseconds: 16));
      final input = ocr.inputs.single;
      expect(input.$1, (
        url: source.fullUrl,
        postId: 'p1',
        threadId: '101',
        floor: 3,
        imageIndex: 1,
      ));
      expect(input.$2.info.dimensions.width, full ? 640 : 112);
      expect(input.$3, !full);
      expect(fixture.http.requests, hasLength(full ? 2 : 1));
      final progress = find.byKey(const Key('reader_ocr_progress'));
      expect(tester.widget<ImageProgress>(progress).fraction, .65);
      expect(find.text('OCR 65%'), findsOneWidget);
      ocr.finish.complete();
      await tester.pumpAndSettle();
      expect(progress, findsNothing);
      expect(ocr.inputs, hasLength(1));
      await harness.close();
    });
  }

  testWidgets('preview and original progress, photo flight and path feedback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    const source = ForumImageSource(
      'https://forum.test/full.jpg',
      thumbUrl: 'https://forum.test/thumb.jpg',
    );
    final fixture = await createImageFixture(tester);
    final network = NetworkPolicyMonitor(changes: const Stream.empty());
    addTearDown(network.dispose);
    late ImageResponseFixture reply, thumbReply;
    late Uint8List fullBytes;
    await tester.runAsync(() async {
      fullBytes = await photoBytes(640, 400);
      reply = fixture.http.reply(
        source.fullUrl,
        fullBytes,
        pauseAfter: fullBytes.length ~/ 2,
      );
      final preview = await photoBytes(112, 70);
      thumbReply = fixture.http.reply(
        source.thumbUrl!,
        preview,
        pauseAfter: preview.length ~/ 2,
      );
      unawaited(fixture.store.ensureThumbnail(source));
      await waitImageState(
        fixture.store,
        source.thumbUrl!,
        (state) => state.receivedBytes > 0,
      );
    });
    final saves = <List<int>>[];
    final saver = ImageSaveService(
      fixture.store,
      target: ImageSaveTarget.android,
      writeAlbum: (path, album) async {
        saves.add(await File(path).readAsBytes());
        final suffix = saves.length == 1 ? '' : ' (1)';
        return ImageSaved('Pictures/$album/dejavu_8_11$suffix.png');
      },
    );
    final environment = (
      store: fixture.store,
      saver: saver,
      network: network,
      mode: AutoFullImageMode.off,
      referer: null,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
        home: Scaffold(
          body: SelectionArea(
            child: Center(
              child: SizedBox(
                width: 280,
                child: Builder(
                  builder: (context) => PostContentView(
                    content: Content([
                      const ImageBlock(
                        url: 'https://forum.test/full.jpg',
                        thumbUrl: 'https://forum.test/thumb.jpg',
                        attachmentId: '11',
                      ),
                    ]),
                    postId: '8',
                    imageEnvironment: environment,
                    imageFloor: (
                      floor: 99,
                      askAi: null,
                      isBookmarked: false,
                      hasNote: false,
                      toggleBookmark: null,
                      editBookmarkNote: null,
                      removeBookmark: null,
                      copyText: () {},
                      copyLink: () {},
                      openBrowser: () {},
                    ),
                    onLocatePost: (_) {},
                    onOpenImage: (tag, block) => unawaited(
                      ImageGalleryPage.open(
                        context,
                        items: [
                          GalleryImageItem(
                            url: block.url,
                            thumbUrl: block.thumbUrl,
                            heroTag: tag,
                            postId: '8',
                            floor: 99,
                            authorName: '很长的用户署名不会把工具按钮挤出去',
                          ),
                        ],
                        store: fixture.store,
                        saver: saver,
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
    await tester.pumpAndSettle();
    final progress = find.byKey(const Key('reader_image_progress'));
    final thumbPercent = imagePercent(
      fixture.store.watch(source.thumbUrl!).value.fraction,
    );
    expect(find.text('缩略图 $thumbPercent'), findsOneWidget);
    expect(tester.widget<ImageProgress>(progress).fraction, closeTo(.5, .01));
    expect(find.text('加载原图'), findsNothing);
    await tester.runAsync(() async {
      thumbReply.release();
      final thumb = (await waitImageState(
        fixture.store,
        source.thumbUrl!,
        (state) => state.image != null,
      )).image!;
      await warmPhoto(fixture.store.provider(thumb, width: 320));
    });
    await settleImageFrames(tester);
    await tester.pumpAndSettle();
    expect(progress, findsNothing);
    final body = find
        .descendant(
          of: find.byType(PostImage),
          matching: find.byType(ClipRRect),
        )
        .first;
    await tester.longPressAt(tester.getCenter(body));
    await tester.pumpAndSettle();
    expect(find.text('#99 楼配图'), findsOneWidget);
    Navigator.of(tester.element(find.text('#99 楼配图'))).pop();
    await tester.pumpAndSettle();
    final loadOriginal = find.text('加载原图');
    expect(loadOriginal, findsOneWidget);
    final badgeRight = tester.getTopRight(loadOriginal).dx;
    final transfer = (await tester.runAsync(() async {
      await tester.tap(loadOriginal);
      return waitImageState(
        fixture.store,
        source.fullUrl,
        (state) => state.receivedBytes > 0,
      );
    }))!;
    await tester.pump();
    final percent = imagePercent(transfer.fraction)!;
    expect(loadOriginal, findsNothing);
    expect(progress, findsOneWidget);
    expect(tester.getTopRight(find.text(percent)).dx, badgeRight);
    expect(find.byType(ImageGalleryPage), findsNothing);

    await tester.tapAt(
      tester.getCenter(
        find
            .descendant(
              of: find.byType(PostImage),
              matching: find.byType(ClipRRect),
            )
            .first,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final flight = tester.widget<PhotoHeroFlight>(find.byType(PhotoHeroFlight));
    expect(flight.dimmed, isTrue);
    expect(flight.animation.value, allOf(greaterThan(0), lessThan(1)));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoHeroFlight), findsNothing);
    expect(find.byKey(const Key('gallery_filmstrip')), findsNothing);
    expect(find.byKey(const Key('gallery_progress_ring')), findsOneWidget);
    expect(find.textContaining('原图 $percent'), findsOneWidget);
    final gallery = find.byType(ImageGalleryPage);
    expect(
      find.descendant(of: gallery, matching: find.byType(ColorFiltered)),
      findsNothing,
    );
    final gesture = find
        .byWidgetPredicate((widget) => widget is ExtendedImageGesture)
        .hitTestable()
        .first;
    double scale() => tester
        .state<ExtendedImageGestureState>(gesture)
        .gestureDetails!
        .totalScale!;

    await tester.tapAt(const Offset(160, 350));
    await tester.pump(const Duration(milliseconds: 75));
    await tester.tapAt(const Offset(160, 350));
    await tester.pumpAndSettle();
    expect(scale(), closeTo(2.2, .01));
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('gallery_save_original'))),
    );
    await tester.pump();
    expect(find.text('等待 $percent'), findsOneWidget);
    expect(saves, isEmpty);
    await tester.tapAt(const Offset(150, 400));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 200));
    final immersive = find.byKey(const Key('gallery_immersive_progress'));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(of: immersive, matching: find.byType(AnimatedOpacity))
                .first,
          )
          .opacity,
      1,
    );

    await tester.runAsync(() async {
      reply.release();
      final full = (await waitImageState(
        fixture.store,
        source.fullUrl,
        (s) => s.image != null,
      )).image!;
      await warmPhoto(fixture.store.provider(full));
      await warmPhoto(fixture.store.provider(full, width: 320));
      await Future<void>.delayed(const Duration(milliseconds: 45));
    });
    await settleImageFrames(tester);
    expect(scale(), closeTo(2.2, .01));
    expect(saves.single, fullBytes);
    final pathToast = find.text('Pictures/Dejavu');
    expect(pathToast, findsWidgets);
    expect(find.text('dejavu_8_11.png'), findsOneWidget);
    expect(
      fixture.http.requests.where(
        (request) => request.uri.toString() == source.fullUrl,
      ),
      hasLength(1),
    );
    await tester.tapAt(const Offset(150, 400));
    await tester.pumpAndSettle();
    expect(find.textContaining('原图就绪 · 640×400 · PNG'), findsOneWidget);
    expect(find.textContaining('\u00a0KB'), findsOneWidget);
    expect(find.text('已保存 ✓'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(pathToast, findsNothing);
    expect(find.text('已保存 ✓'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    expect(saves, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(progress, findsNothing);
    expect(loadOriginal, findsNothing);

    await tester.longPressAt(tester.getCenter(body));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('下载原图')));
    for (var i = 0; i < 8 && pathToast.evaluate().isEmpty; i++) {
      await settleImageFrames(tester);
    }
    expect(pathToast, findsWidgets);
    expect(find.text('dejavu_8_11 (1).png'), findsOneWidget);
    expect(saves, hasLength(2));
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copiedPath;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final data = call.arguments as Map<Object?, Object?>;
        copiedPath = data['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.text('复制路径'));
    await tester.pump();
    expect(copiedPath, 'Pictures/Dejavu/dejavu_8_11 (1).png');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'retrying a failed thumbnail does not start an original on metered data',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final fixture = await createImageFixture(tester);
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      const preview = 'https://forum.test/photo.jpg.thumb.jpg';
      const full = 'https://forum.test/photo.jpg';
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PostImage(
                key: const Key('preview_retry'),
                block: const ImageBlock(url: full, thumbUrl: preview),
                heroTag: 'preview',
                postId: '1',
                onTap: () {},
                dimImagesInDarkMode: false,
                environment: testImageEnvironment(fixture, network),
              ),
            ),
          ),
        );
        await waitImageState(
          fixture.store,
          preview,
          (s) => s.phase == ImageTransferPhase.failed,
        );
      });
      await settleImageFrames(tester);
      expect(find.text('重试'), findsOneWidget);
      await tester.runAsync(() async {
        fixture.http.reply(preview, await photoBytes(80, 50));
        await tester.tap(find.text('重试'));
        final transfer = await waitImageState(
          fixture.store,
          preview,
          (s) => s.image != null,
        );
        // Match the reader's 64px decode bucket before returning to fake time.
        await warmPhoto(fixture.store.provider(transfer.image!, width: 320));
      });
      await settleImageFrames(tester);
      await tester.pumpAndSettle();
      expect(fixture.http.requests.map((r) => r.uri.toString()), [
        preview,
        preview,
      ]);
      expect(find.text('重试'), findsNothing);
      expect(find.text('加载原图'), findsOneWidget);
    },
  );

  testWidgets(
    'a ready original clears the reader retry from a missing preview',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = await createImageFixture(tester);
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      const source = ForumImageSource(
        'https://forum.test/ready.png',
        thumbUrl: 'https://forum.test/evicted.png',
      );
      await tester.runAsync(() async {
        fixture.http.reply(source.thumbUrl!, await photoBytes(80, 50));
        fixture.http.reply(source.fullUrl, await photoBytes(640, 400));
        final thumbnail = (await fixture.store.ensureThumbnail(source))!;
        await thumbnail.file.delete();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: PostContentView(
                  content: Content([
                    ImageBlock(url: source.fullUrl, thumbUrl: source.thumbUrl),
                  ]),
                  postId: 'missing-preview',
                  imageEnvironment: testImageEnvironment(fixture, network),
                  onLocatePost: (_) {},
                  onOpenImage: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await settleImageFrames(tester);
      expect(find.text('重试'), findsOneWidget);
      await tester.runAsync(() async {
        unawaited(fixture.store.ensureFullImage(source));
      });
      // Preview invalidation was scheduled by a widget frame. Pump the fake
      // clock while the real transfer waits for that disk operation.
      final pixels = find.byType(ColorFiltered);
      for (var attempt = 0; attempt < 12; attempt++) {
        await settleImageFrames(tester);
        if (pixels.evaluate().isNotEmpty &&
            find.text('重试').evaluate().isEmpty) {
          break;
        }
      }
      expect(
        fixture.store.watch(source.fullUrl).value.phase,
        ImageTransferPhase.ready,
      );
      expect(pixels, findsOneWidget);
      expect(find.text('重试'), findsNothing);
    },
  );

  testWidgets(
    'decoded height folds at 480 and collapse preserves the tail position',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final fixture = await createImageFixture(tester);
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final environment = testImageEnvironment(fixture, network);
      const source = ForumImageSource(
        'https://cdn.test/tall.jpg',
        thumbUrl: 'https://cdn.test/tall.preview',
      );
      late ImageResponseFixture preview;
      await tester.runAsync(() async {
        preview = fixture.http.reply(
          source.thumbUrl!,
          await photoBytes(140, 560),
          pauseAfter: 32,
        );
      });
      var opens = 0;
      await tester.runAsync(
        () => tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    const SizedBox(height: 90),
                    SizedBox(
                      width: 280,
                      child: PostContentView(
                        content: Content([
                          const ImageBlock(
                            url: 'https://cdn.test/tall.jpg',
                            thumbUrl: 'https://cdn.test/tall.preview',
                          ),
                        ]),
                        postId: 'tall',
                        imageEnvironment: environment,
                        onLocatePost: (_) {},
                        onOpenImage: (_, _) => opens++,
                      ),
                    ),
                    const SizedBox(key: Key('after_tall'), height: 850),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final slot = find
          .descendant(
            of: find.byType(PostImage),
            matching: find.byType(ClipRRect),
          )
          .first;
      expect(tester.getSize(slot), const Size(280, 175));
      await tester.runAsync(() async {
        preview.release();
        final cached = (await waitImageState(
          fixture.store,
          source.thumbUrl!,
          (s) => s.image != null,
        )).image!;
        await warmPhoto(fixture.store.provider(cached, width: 320));
      });
      await settleImageFrames(tester);
      expect(tester.getSize(slot).height, 480);
      final expand = find.text('展开长图');
      expect(find.textContaining('×'), findsNothing);
      expect(
        find.byKey(const Key('reader_tall_image_aperture_rail')),
        findsOneWidget,
      );
      final loadOriginal = find.text('加载原图');
      expect(
        tester.getRect(expand).overlaps(tester.getRect(loadOriginal)),
        isFalse,
      );
      await tester.tapAt(tester.getTopLeft(slot) + const Offset(60, 100));
      expect(opens, 1);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(opens, 1);
      expect(tester.getSize(slot).height, 1120);
      scroll.jumpTo(1000);
      await tester.pumpAndSettle();
      final after = find.byKey(const Key('after_tall'));
      final before = tester.getTopLeft(after).dy;
      await tester.tap(find.text('收起长图'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(after).dy, closeTo(before, .5));
      expect(tester.getSize(slot).height, 480);
      expect(tester.takeException(), isNull);
    },
  );

  test('computeTallImageParallax scales travel cap with viewport height', () {
    // Short mobile viewport (600px) -> cap = 600 * 0.24 = 144px
    final mobile = computeTallImageParallax(
      expandedHeight: 2400,
      slotHeight: 480,
      viewportHeight: 600,
      slotTopInViewport: -200,
    );
    expect(mobile.maxTravel, closeTo(144, 0.01));
    expect(mobile.offset, closeTo(-144 * mobile.progress, 0.01));
    expect(mobile.offset, lessThan(0));

    // Tall desktop viewport (1000px) -> cap = 1000 * 0.24 = 240px
    final desktop = computeTallImageParallax(
      expandedHeight: 2400,
      slotHeight: 480,
      viewportHeight: 1000,
      slotTopInViewport: -200,
    );
    expect(desktop.maxTravel, closeTo(240, 0.01));
    expect(desktop.maxTravel, greaterThan(mobile.maxTravel));

    // Very tall monitor (1600px) clamps at upper ceiling 260px
    final ultraTall = computeTallImageParallax(
      expandedHeight: 2400,
      slotHeight: 480,
      viewportHeight: 1600,
      slotTopInViewport: -200,
    );
    expect(ultraTall.maxTravel, closeTo(260, 0.01));

    // Modest tall image (680px -> excess 200px) caps at 60% of excess (120px)
    final modest = computeTallImageParallax(
      expandedHeight: 680,
      slotHeight: 480,
      viewportHeight: 1000,
      slotTopInViewport: 0,
    );
    expect(modest.maxTravel, closeTo(120, 0.01));

    // Forward reveal direction: as slot moves upward through viewport, offset
    // becomes monotonically more negative (peeking further down the image).
    final entering = computeTallImageParallax(
      expandedHeight: 1400,
      slotHeight: 480,
      viewportHeight: 800,
      slotTopInViewport: 720,
    );
    final centered = computeTallImageParallax(
      expandedHeight: 1400,
      slotHeight: 480,
      viewportHeight: 800,
      slotTopInViewport: 160,
    );
    final exiting = computeTallImageParallax(
      expandedHeight: 1400,
      slotHeight: 480,
      viewportHeight: 800,
      slotTopInViewport: -360,
    );
    expect(entering.offset, closeTo(0, 0.01));
    expect(centered.offset, lessThan(entering.offset));
    expect(exiting.offset, lessThan(centered.offset));
    expect(centered.alignmentY, greaterThan(-1.0));
    expect(exiting.alignmentY, greaterThan(centered.alignmentY));
    expect(centered.visibleStartFraction, greaterThan(0));
    expect(centered.visibleSpanFraction, closeTo(480 / 1400, 1e-4));

    // Image already visible at initial scrollOffset == 0 stays anchored at top
    // edge (offset == 0) until user actually scrolls down.
    final aboveFoldAtRest = computeTallImageParallax(
      expandedHeight: 1800,
      slotHeight: 480,
      viewportHeight: 800,
      slotTopInViewport: 240,
      scrollOffset: 0,
    );
    expect(aboveFoldAtRest.offset, closeTo(0, 0.01));
    final aboveFoldAfterScroll = computeTallImageParallax(
      expandedHeight: 1800,
      slotHeight: 480,
      viewportHeight: 800,
      slotTopInViewport: 40,
      scrollOffset: 200,
    );
    expect(aboveFoldAfterScroll.offset, lessThan(-20));

    // Disabled (reduced motion) locks at top edge with zero travel.
    final reducedMotion = computeTallImageParallax(
      expandedHeight: 1400,
      slotHeight: 480,
      viewportHeight: 800,
      slotTopInViewport: 100,
      enabled: false,
    );
    expect(reducedMotion.offset, 0);
    expect(reducedMotion.maxTravel, 0);
    expect(reducedMotion.alignmentY, -1.0);
  });

  test(
    'computeTallImageHandoffOffset continues smoothly from scrubbed position',
    () {
      // User scrubbed to -620px when parallax was -60px.
      // Continuing to scroll down moves parallax to -110px (delta = -50px) ->
      // image smoothly continues to -670px without snapping back.
      expect(
        computeTallImageHandoffOffset(
          handoffBaseOffset: -620,
          handoffParallaxAnchor: -60,
          currentParallaxOffset: -110,
          excess: 960,
        ),
        closeTo(-670, 0.01),
      );
      // Scrolling up reverses delta (+40px) -> -580px.
      expect(
        computeTallImageHandoffOffset(
          handoffBaseOffset: -620,
          handoffParallaxAnchor: -60,
          currentParallaxOffset: -20,
          excess: 960,
        ),
        closeTo(-580, 0.01),
      );
      // Clamped strictly within [-excess, 0].
      expect(
        computeTallImageHandoffOffset(
          handoffBaseOffset: -940,
          handoffParallaxAnchor: -60,
          currentParallaxOffset: -140,
          excess: 960,
        ),
        closeTo(-960, 0.01),
      );
      expect(
        computeTallImageHandoffOffset(
          handoffBaseOffset: -10,
          handoffParallaxAnchor: -80,
          currentParallaxOffset: 0,
          excess: 960,
        ),
        closeTo(0, 0.01),
      );
    },
  );

  testWidgets(
    'collapsed tall image applies paint-phase forward parallax and respects reduced motion',
    (tester) async {
      const source = ForumImageSource('https://cdn.test/parallax_tall.jpg');
      final fixture = await createImageFixture(tester);
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      final environment = testImageEnvironment(fixture, network);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      await tester.runAsync(() async {
        fixture.http.reply(source.fullUrl, await photoBytes(360, 1440));
        final cached = await fixture.store.ensureFullImage(source);
        await warmPhoto(fixture.store.provider(cached!, width: 384));
      });

      Widget buildSubject({required bool disableAnimations}) => MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 700),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  const SizedBox(height: 600),
                  SizedBox(
                    width: 360,
                    child: PostImage(
                      key: const ValueKey('parallax_tall'),
                      block: ImageBlock(
                        url: source.fullUrl,
                        width: 360,
                        height: 1440,
                      ),
                      heroTag: 'hero_parallax_tall',
                      postId: 'p1',
                      onTap: () {},
                      dimImagesInDarkMode: false,
                      environment: environment,
                    ),
                  ),
                  const SizedBox(height: 900),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildSubject(disableAnimations: false));
      await settleImageFrames(tester);
      expect(find.text('展开长图'), findsOneWidget);
      expect(find.textContaining('×'), findsNothing);
      expect(
        find.byKey(const Key('reader_tall_image_aperture_rail')),
        findsOneWidget,
      );
      final slot = find
          .descendant(
            of: find.byType(PostImage),
            matching: find.byType(ClipRRect),
          )
          .first;
      final inner = find
          .descendant(
            of: find.byKey(const Key('reader_tall_image_parallax_flow')),
            matching: find.byType(Image),
          )
          .first;

      // When entering from bottom, inner image top matches slot top (offset 0).
      scroll.jumpTo(50);
      await tester.pump();
      final enteringDelta =
          tester.getTopLeft(inner).dy - tester.getTopLeft(slot).dy;
      expect(enteringDelta, closeTo(0, 0.5));

      // Scroll further down so the slot traverses the viewport -> forward peek
      // shifts inner image upward (negative delta relative to slot top).
      scroll.jumpTo(550);
      await tester.pump();
      final midDelta = tester.getTopLeft(inner).dy - tester.getTopLeft(slot).dy;
      expect(midDelta, lessThan(-20));

      // Dragging the right-edge scrubber scrolls the tall image across its
      // full 0..100% range without moving the outer scroll position, and Mode B
      // incremental handoff continues smoothly from the scrubbed position when
      // the user resumes page scrolling.
      final scrubber = find.byKey(const Key('reader_tall_image_rail_scrubber'));
      expect(scrubber, findsOneWidget);
      final scrollBeforeDrag = scroll.offset;
      final scrubRect = tester.getRect(scrubber);
      final gesture = await tester.startGesture(
        Offset(scrubRect.center.dx, scrubRect.top + 30),
      );
      await gesture.moveBy(const Offset(0, 220));
      await tester.pump();
      final scrubbedDelta =
          tester.getTopLeft(inner).dy - tester.getTopLeft(slot).dy;
      expect(scrubbedDelta, lessThan(-400));
      expect(scroll.offset, closeTo(scrollBeforeDrag, 0.5));
      await gesture.up();
      await tester.pump();

      // Resume scrolling down: Mode B handoff continues from scrubbedDelta
      // rather than snapping back to midDelta.
      scroll.jumpTo(650);
      await tester.pump();
      final handoffDelta =
          tester.getTopLeft(inner).dy - tester.getTopLeft(slot).dy;
      expect(handoffDelta, lessThan(scrubbedDelta - 5));

      // Tapping expand unfolds smoothly back to delta = 0 at full height.
      await tester.tap(find.text('展开长图'));
      await tester.pumpAndSettle();
      expect(tester.getSize(slot).height, 1440);
      expect(
        tester.getTopLeft(inner).dy - tester.getTopLeft(slot).dy,
        closeTo(0, 0.5),
      );
      expect(
        find.byKey(const Key('reader_tall_image_aperture_rail')),
        findsNothing,
      );

      // Scroll down to reveal the bottom collapse footer, tap it, and verify
      // disableAnimations locks parallax at 0.
      scroll.jumpTo(1550);
      await tester.pump();
      await tester.tap(find.text('收起长图'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildSubject(disableAnimations: true));
      scroll.jumpTo(550);
      await tester.pump();
      expect(
        tester.getTopLeft(inner).dy - tester.getTopLeft(slot).dy,
        closeTo(0, 0.5),
      );
      // Let the 620ms scroll-breath timer settle cleanly before test teardown.
      await tester.pump(const Duration(milliseconds: 700));
    },
  );

  testWidgets('a photo decoded above the viewport preserves the next block', (
    tester,
  ) async {
    const source = ForumImageSource('https://cdn.test/short.jpg');
    final fixture = await createImageFixture(tester);
    final network = NetworkPolicyMonitor(changes: const Stream.empty());
    addTearDown(network.dispose);
    final environment = testImageEnvironment(fixture, network);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    late ImageResponseFixture reply;
    await tester.runAsync(() async {
      reply = fixture.http.reply(
        source.fullUrl,
        await photoBytes(320, 120),
        pauseAfter: 30,
      );
    });
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: [
                  const SizedBox(height: 220),
                  SizedBox(
                    width: 320,
                    child: PostContentView(
                      content: Content([ImageBlock(url: source.fullUrl)]),
                      postId: 'anchor',
                      imageEnvironment: environment,
                      onLocatePost: (_) {},
                      onOpenImage: (_, _) {},
                    ),
                  ),
                  const SizedBox(key: Key('photo_anchor'), height: 1100),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    controller.jumpTo(485);
    await tester.pump();
    final anchor = find.byKey(const Key('photo_anchor'));
    final before = tester.getTopLeft(anchor).dy;
    await tester.runAsync(() async {
      reply.release();
      await waitImageState(
        fixture.store,
        source.fullUrl,
        (s) => s.image != null,
      );
    });
    await settleImageFrames(tester);
    expect(controller.offset, closeTo(405, .5));
    expect(tester.getTopLeft(anchor).dy, closeTo(before, .5));
  });

  testWidgets(
    'image context actions show both sections at 320dp',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 490);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var copied = false;
      var floorMenu = 0;
      final desktop = DejavuMotion.isDesktopPlatform();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: GestureDetector(
                onSecondaryTapUp: (_) => floorMenu++,
                onLongPress: () => floorMenu++,
                child: SizedBox(
                  width: 260,
                  child: PostContentView(
                    content: Content([
                      const ImageBlock(
                        url: 'https://cdn.test/full.jpg',
                        thumbUrl: 'https://cdn.test/thumb.jpg',
                      ),
                    ]),
                    postId: '9',
                    imageFloor: (
                      floor: 22,
                      askAi: () {},
                      isBookmarked: false,
                      hasNote: false,
                      toggleBookmark: null,
                      editBookmarkNote: null,
                      removeBookmark: null,
                      copyText: () => copied = true,
                      copyLink: () {},
                      openBrowser: () {},
                    ),
                    imageWidgetBuilder: (_, _, _, _) =>
                        const SizedBox.expand(key: Key('menu_photo')),
                    onLocatePost: (_) {},
                    onOpenImage: (_, _) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final photo = find.byKey(const Key('menu_photo'));
      if (desktop) {
        await tester.tapAt(
          tester.getCenter(photo),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
      } else {
        await tester.longPressAt(tester.getCenter(photo));
      }
      await tester.pumpAndSettle();
      expect(floorMenu, 0);
      expect(find.text('#22 楼配图'), findsOneWidget);
      expect(find.text('仅缩略图'), findsOneWidget);
      expect(find.text('下载原图'), findsOneWidget);
      expect(find.text('立即加载原图'), findsOneWidget);
      final copy = find.text('复制本楼纯文本');
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(copied, isTrue);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets('Aa controls scroll on a short 320dp screen at 1.5x', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 400);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEditorialTypographySheet(context),
                child: const Text('Aa'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Aa'));
    await tester.pumpAndSettle();
    final tightenBtn = find.byKey(const Key('aa_rhythm_tighten_button'));
    await tester.ensureVisible(tightenBtn);
    for (final height in ['1.66× 行距', '1.61× 行距', '1.55× 行距']) {
      await tester.tap(tightenBtn);
      await tester.pumpAndSettle();
      expect(find.text(height), findsOneWidget);
    }
    final serifCard = find.byKey(const Key('aa_serif_headings_card'));
    await tester.ensureVisible(serifCard);
    expect(find.text('衬线标题').hitTestable(), findsOneWidget);
    await tester.tap(serifCard);
    await tester.pumpAndSettle();
    expect(find.text('现代无衬线'), findsOneWidget);
    // Switch to 配图与微图 tab and ensure zero overflow at 320dp × 1.5x.
    final mediaTab = find.descendant(
      of: find.byKey(const Key('aa_drawer_tab_control')),
      matching: find.text('配图与微图'),
    );
    await tester.ensureVisible(mediaTab);
    await tester.tap(mediaTab);
    await tester.pumpAndSettle();
    expect(find.text('微图导航'), findsOneWidget);
    expect(find.text('图/视频合并'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'only overflowing outer quote bodies fold at their scaled height',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 840);
      addTearDown(tester.view.reset);
      String? located, opened, copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final content = Content([
        QuoteBlock([
          TextBlock(const [TextRun('短引文')]),
        ]),
        QuoteBlock(
          [
            QuoteBlock([
              TextBlock([TextRun(List.filled(8, '一行').join('\n'))]),
            ]),
            TextBlock(const [
              TextRun('引用内链接', href: 'https://example.org/article'),
            ]),
            const ImageBlock(url: 'quote-photo', width: 200, height: 120),
          ],
          authorName: '作者',
          postId: 'original',
        ),
      ]);
      for (final scale in [1.0, 1.5]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: SelectionArea(
                    child: PostContentView(
                      content: content,
                      postId: 'reply',
                      onLocatePost: (id) => located = id,
                      onOpenUrl: (url) => opened = url,
                      onOpenImage: (tag, _) => opened = tag,
                      imageWidgetBuilder: (_, _, _, _) => const ColoredBox(
                        key: Key('quote_photo'),
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final toggle = find.text('展开完整引用');
        expect(toggle, findsOneWidget);
        final header = find.text('定位原楼');
        final top = tester.getTopLeft(header).dy;
        await tester.tap(header);
        expect(located, 'original');
        final body = find
            .byWidgetPredicate((w) => w is PostContentView && w.isInsideQuote)
            .at(1);
        final toggleRow = find
            .ancestor(of: toggle, matching: find.byType(InkWell))
            .first;
        expect(
          tester.getTopLeft(toggleRow).dy - tester.getTopLeft(body).dy,
          closeTo(4.5 * 14 * 1.58 * scale, .1),
        );
        expect(
          find.byKey(const Key('quote_photo')).hitTestable(),
          findsNothing,
        );
        await tester.tap(toggle);
        await tester.pump();
        expect(find.text('收起引用'), findsOneWidget);
        expect(tester.getTopLeft(header).dy, top);
        final selection = tester.state<SelectableRegionState>(
          find.byType(SelectableRegion),
        );
        selection.selectAll(SelectionChangedCause.keyboard);
        selection.contextMenuButtonItems
            .firstWhere((item) => item.type == ContextMenuButtonType.copy)
            .onPressed!();
        await tester.pump();
        expect(copied, contains('引用内链接'));
        selection.clearSelection();
        final link = find.text('引用内链接', findRichText: true);
        await tester.tapAt(tester.getTopLeft(link).translate(10, 12));
        expect(opened, 'https://example.org/article');
        await tester.tap(find.byKey(const Key('quote_photo')));
        expect(opened, 'img_reply_0');
        await tester.ensureVisible(find.text('收起引用'));
        await tester.tap(find.text('收起引用'));
        await tester.pump();
        expect(toggle, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'collapsing from the tail of a long quote keeps the action in view',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 440));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final content = Content([
        QuoteBlock([
          TextBlock([TextRun(List.filled(48, '引文').join('\n'))]),
        ], authorName: '原作者'),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 400),
                  PostContentView(
                    content: content,
                    postId: 'reply',
                    onLocatePost: (_) {},
                    onOpenImage: (_, _) {},
                  ),
                  const SizedBox(height: 1800),
                ],
              ),
            ),
          ),
        ),
      );
      final expand = find.text('展开完整引用');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      final collapse = find.text('收起引用');
      await Scrollable.ensureVisible(tester.element(collapse), alignment: .5);
      await tester.pumpAndSettle();
      final footerY = tester.getCenter(collapse).dy;
      await tester.tap(collapse);
      await tester.pumpAndSettle();
      expect(expand.hitTestable(), findsOneWidget);
      expect(tester.getCenter(expand).dy, closeTo(footerY, 1));
    },
  );

  testWidgets(
    'near-threshold quote follows rhythm and animates only on toggle',
    (tester) async {
      Future<void> show(DejavuReadingRhythm rhythm) => tester.pumpWidget(
        MaterialApp(
          themeAnimationDuration: Duration.zero,
          theme: DejavuThemeFactory.materialTheme(
            DejavuThemeTokens.xuanQi,
            readingRhythm: rhythm,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: PostContentView(
                content: Content([
                  QuoteBlock(const [
                    ImageBlock(url: 'photo', width: 200, height: 120),
                  ]),
                ]),
                postId: 'reply',
                onLocatePost: (_) {},
                onOpenImage: (_, _) {},
                imageWidgetBuilder: (_, _, _, _) =>
                    const ColoredBox(color: Colors.white),
              ),
            ),
          ),
        ),
      );
      final expand = find.text('展开完整引用');
      await show(DejavuReadingRhythm.standard);
      expect(expand, findsNothing); // 120px is within the 22px tolerance.
      await show(DejavuReadingRhythm.compact);
      expect(expand, findsOneWidget);
      final footer = find.ancestor(of: expand, matching: find.byType(InkWell));
      final collapsed = tester.getTopLeft(footer).dy;
      await tester.tap(expand);
      await tester.pump();
      final close = find.ancestor(
        of: find.text('收起引用'),
        matching: find.byType(InkWell),
      );
      await tester.pump(const Duration(milliseconds: 80));
      final mid = tester.getTopLeft(close).dy;
      await tester.pumpAndSettle();
      expect(mid, greaterThan(collapsed));
      expect(mid, lessThan(tester.getTopLeft(close).dy));
    },
  );

  testWidgets(
    'dark inline photos dim only decoded pixels in single and paired slots',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final content = Content([
        const ImageBlock(
          url: 'https://example.invalid/single',
          width: 128,
          height: 800,
        ),
        TextBlock(const [TextRun('双图')]),
        const ImageBlock(url: 'https://example.invalid/left'),
        const ImageBlock(url: 'https://example.invalid/right'),
        const ImageBlock(url: 'https://example.invalid/pending'),
      ]);
      final fixture = await createImageFixture(tester);
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      final environment = testImageEnvironment(fixture, network);
      await tester.runAsync(() async {
        for (final (i, block) in content.collectImages().indexed) {
          if (i == 3) continue;
          fixture.http.reply(
            block.url,
            await photoBytes(i == 0 ? 128 : 400, i == 0 ? 800 : 300),
          );
          final image = (await fixture.store.ensureFullImage(
            ForumImageSource(block.url),
          ))!;
          await warmPhoto(
            fixture.store.provider(
              image,
              width: i == 0 ? 160 : (i == 1 ? 576 : 320),
            ),
          );
        }
        expect(
          await fixture.store.ensureFullImage(
            ForumImageSource(content.collectImages().last.url),
          ),
          isNull,
        );
      });
      Future<void> show(DejavuThemeTokens tokens, bool dim) =>
          tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: SizedBox(
                    width: 520,
                    child: PostContentView(
                      content: content,
                      postId: 'photos',
                      imageEnvironment: environment,
                      onLocatePost: (_) {},
                      dimImagesInDarkMode: dim,
                      onOpenImage: (_, _) {},
                    ),
                  ),
                ),
              ),
            ),
          );
      for (final (tokens, dim, count) in [
        (DejavuThemeTokens.xuanQi, true, 3),
        (DejavuThemeTokens.xuanQi, false, 0),
        (DejavuThemeTokens.xuanPaper, true, 0),
      ]) {
        await show(tokens, dim);
        await settleImageFrames(tester);
        final failure = find.text('重试');
        expect(failure, findsOneWidget);
        expect(
          find.ancestor(of: failure, matching: find.byType(ColorFiltered)),
          findsNothing,
        );
        final filters = find.descendant(
          of: find.byType(PostContentView),
          matching: find.byType(ColorFiltered),
        );
        expect(filters, findsNWidgets(count));
        expect(
          find.ancestor(of: find.text('展开长图'), matching: filters),
          findsNothing,
        );
      }
    },
  );

  testWidgets('Inline image resize reuses decode sizes at the current DPR', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = await createImageFixture(tester);
    final network = NetworkPolicyMonitor(changes: const Stream.empty());
    addTearDown(network.dispose);
    final environment = testImageEnvironment(fixture, network);
    const url = 'https://example.invalid/preview.jpg';
    await tester.runAsync(() async {
      fixture.http.reply(url, await photoBytes(1200, 800));
      expect(
        await fixture.store.ensureFullImage(const ForumImageSource(url)),
        isNotNull,
      );
    });
    final widths = <int>{};
    for (var width = 481; width <= 500; width++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width.toDouble(),
              child: PostContentView(
                content: Content(const [
                  ImageBlock(
                    url: 'https://example.invalid/preview.jpg',
                    width: 1200,
                    height: 800,
                  ),
                ]),
                postId: 'probe',
                imageEnvironment: environment,
                onLocatePost: (_) {},
                onOpenImage: (_, _) {},
              ),
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      final decodeWidth = (image.image as ResizeImage).width!;
      expect(
        tester.getSize(find.byType(ClipRRect).first).width,
        width.toDouble(),
      );
      expect(decodeWidth, greaterThanOrEqualTo(width));
      widths.add(decodeWidth);
    }
    expect(widths.length, 1);
  });

  testWidgets(
    'ThreadReaderPane renders all 8 IR blocks, clamps tall images, opens gallery, locates quotes, and adjusts Aa typography',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_reader_test_');
      final now = DateTime.utc(2026, 11, 26, 10, 0);

      final page1 = ThreadPage(
        threadId: '9001',
        boardId: '2',
        typeLabel: '数码',
        title: '实测 ThinkPad 与双模键盘深度评测',
        page: 1,
        totalPages: 2,
        posts: <Post>[
          Post(
            id: 'p1',
            sortKey: 1,
            floor: 1,
            authorName: 'alice',
            authorId: '101',
            postedAt: now,
            rawHtml: '<p>op</p>',
            contentHash: 'h1',
            clientTag: '来自 Linux 客户端',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('深度开箱评测', marks: Marks.bold),
              ], heading: 2),
              TextBlock(const <Inline>[
                TextRun('高亮文字测试', color: 0xFFFFFF00),
                TextRun(' 与内联 '),
                EmojiInline(code: 'smile'),
                TextRun(' 及 '),
                MentionInline(userId: '102', name: 'bob'),
              ]),
              const ImageBlock(
                url: 'https://example.com/tall-screenshot.jpg',
                width: 600,
                height: 2000,
              ),
              const EmbedBlock(
                kind: EmbedKind.video,
                platform: VideoPlatform.bilibili,
                url: 'https://www.bilibili.com/video/BV1xx411c7mD',
                mediaId: 'BV1xx411c7mD',
                title: '评测演示视频',
              ),
              const CodeBlock(
                language: 'dart',
                code: 'void main() => print("dejavu");',
              ),
              const FileBlock(
                attachmentId: 'a1',
                filename: 'benchmark.csv',
                sizeBytes: 2048,
              ),
              const NoticeBlock(kind: NoticeKind.system, text: '作者已开启仅回复可见提示'),
              const FallbackBlock(source: 'table', text: '旧版复杂表格降级内容'),
            ]),
          ),
          Post(
            id: 'p2',
            sortKey: 2,
            floor: 2,
            authorName: 'bob',
            authorId: '102',
            postedAt: now.add(const Duration(minutes: 5)),
            editNote: '本帖最后由 bob 于 2026-11-26 编辑',
            rawHtml: '<p>reply</p>',
            contentHash: 'h2',
            content: Content(<Block>[
              QuoteBlock(
                <Block>[
                  TextBlock(const <Inline>[TextRun('原楼引用正文')]),
                ],
                authorName: 'alice',
                postId: 'p1',
              ),
              TextBlock(const <Inline>[
                PostRefInline(postId: 'p1', label: '#1', authorName: 'alice'),
                TextRun(' 写得太详细了！'),
              ]),
            ]),
          ),
          Post(
            id: 'p3',
            sortKey: 3,
            floor: 3,
            authorName: 'charlie',
            authorId: '103',
            postedAt: now.add(const Duration(minutes: 10)),
            rawHtml: '',
            contentHash: 'h3',
            isDeleted: true,
            content: Content(const <Block>[]),
          ),
        ],
      );

      final page2 = ThreadPage(
        threadId: '9001',
        boardId: '2',
        title: '实测 ThinkPad 与双模键盘深度评测',
        page: 2,
        totalPages: 2,
        posts: <Post>[
          Post(
            id: 'p4',
            sortKey: 4,
            floor: 51,
            authorName: 'dave',
            authorId: '104',
            postedAt: now.add(const Duration(minutes: 30)),
            rawHtml: '<p>p2</p>',
            contentHash: 'h4',
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('第二页沙发楼层内容')]),
            ]),
          ),
        ],
      );

      final adapter = _ReaderStubAdapter(<int, ThreadPage>{1: page1, 2: page2});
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

      var galleryBuilds = 0;
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, home) {
              final settings = ref.watch(appSettingsProvider);
              return MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  settings.themePreference == DejavuThemePreference.xuanQi
                      ? DejavuThemeTokens.xuanQi
                      : DejavuThemeTokens.xuanPaper,
                  readingRhythm: settings.readingRhythm,
                  bodyFontSize: settings.bodyFontSize,
                ),
                home: home,
              );
            },
            child: Scaffold(
              body: ThreadReaderPane(
                selection: const ThreadSelection(
                  threadId: '9001',
                  locator: PageNumber(1),
                  initialTitle: '实测 ThinkPad 与双模键盘深度评测',
                  boardId: '2',
                ),
                isWide: true,
                onOpenAiSummary: () {},
                imageWidgetBuilder: (ctx, block, w, h) => ColoredBox(
                  key: const Key('mock_inline_image'),
                  color: const Color(0xFF445566),
                  child: SizedBox(width: w, height: h),
                ),
                galleryImageBuilder: (ctx, item) {
                  galleryBuilds++;
                  return const ColoredBox(
                    key: Key('mock_gallery_image'),
                    color: Color(0xFF223344),
                    child: SizedBox(width: 300, height: 300),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Verify OP hero + tall image clamp + video card + code + file + notice + fallback
      expect(find.text('实测 ThinkPad 与双模键盘深度评测'), findsOneWidget);
      expect(find.text('展开长图'), findsOneWidget);
      expect(find.text('BILIBILI'), findsOneWidget);
      expect(find.text('BV1xx411c7mD'), findsOneWidget);
      expect(find.text('benchmark.csv'), findsOneWidget);
      expect(find.text('旧版复杂表格降级内容'), findsOneWidget);

      // Tap tall image -> opens ImageGalleryPage with counter, Esc closes it.
      await tester.tap(find.byKey(const Key('mock_inline_image')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ImageGalleryPage), findsOneWidget);
      expect(find.text('图 1 / 1'), findsOneWidget);
      final photo = find.byKey(const Key('mock_gallery_image'));
      final origin = tester.getCenter(photo);
      final drag = await tester.startGesture(origin);
      await drag.moveBy(const Offset(0, 24));
      await tester.pump();
      final before = galleryBuilds;
      for (var step = 0; step < 12; step++) {
        await drag.moveBy(
          const Offset(0, 3),
          timeStamp: Duration(milliseconds: step * 40 + 40),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(tester.getCenter(photo).dy, greaterThan(origin.dy));
      expect(galleryBuilds - before, 0);
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(photo), origin);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ImageGalleryPage), findsNothing);

      // Open Aa anchored desktop popover and switch to Xuan Qi + font/rhythm steppers
      await tester.tap(find.byKey(const Key('reader_typography_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('aa_desktop_popover_card')), findsOneWidget);
      expect(find.text('衬线标题'), findsOneWidget);
      await tester.tap(find.byKey(const Key('aa_theme_xuanQi')));
      await tester.pump();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanQi,
      );
      await tester.tap(find.byKey(const Key('aa_font_inc_button')));
      await tester.pump();
      expect(container.read(appSettingsProvider).bodyFontSize, 16.0);
      await tester.tap(find.byKey(const Key('aa_rhythm_loosen_button')));
      await tester.pumpAndSettle();
      expect(find.text('1.78× 行距'), findsOneWidget);
      expect(find.text('暗色模式柔和降低图片亮度'), findsNothing);
      final content = find.byWidgetPredicate(
        (w) => w is PostContentView && w.postId == 'p1',
      );
      final rich = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.textSpan?.toPlainText().startsWith('高亮文字测试') ?? false),
        ),
      );
      expect(rich.textSpan!.style!.height, 1.78);
      final blocks = tester.widget<Column>(
        find.descendant(of: content, matching: find.byType(Column)).first,
      );
      expect((blocks.children[1] as SizedBox).height, 16);
      final padding = tester.widgetList<Padding>(
        find.ancestor(of: content, matching: find.byType(Padding)),
      );
      expect(
        padding.map((w) => w.padding),
        contains(const EdgeInsets.fromLTRB(20, 8, 20, 26)),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('aa_desktop_popover_card')), findsNothing);

      final inline = find.byKey(const Key('mock_inline_image'));
      Finder filtersAbove(Finder image) =>
          find.ancestor(of: image, matching: find.byType(ColorFiltered));
      expect(filtersAbove(inline), findsOneWidget);
      await tester.tap(inline);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final galleryBlend = find.ancestor(
        of: photo,
        matching: find.byType(FadeTransition),
      );
      expect(
        tester
            .widgetList<FadeTransition>(galleryBlend)
            .any((w) => w.opacity.value > 0 && w.opacity.value < 1),
        isTrue,
      );
      expect(filtersAbove(photo), findsNothing);
      await tester.pumpAndSettle();
      expect(photo, findsOneWidget);
      expect(filtersAbove(photo), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(filtersAbove(inline), findsOneWidget);
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(dimImagesInDarkMode: false);
      await tester.pumpAndSettle();
      expect(filtersAbove(inline), findsNothing);

      // Toggle unified view filter -> Only OP hides bob's reply, clear `×` restores
      await tester.tap(find.byKey(const Key('reader_view_filter_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reader_view_filter_option_op')));
      await tester.pumpAndSettle();
      expect(find.text('bob'), findsNothing);
      await tester.tap(find.byKey(const Key('reader_view_filter_clear_btn')));
      await tester.pumpAndSettle();

      // Verify loadAllPosts loads page 2 via ReaderKeyboardHandle and renders book folio divider
      final all = await tester.runAsync(
        () => container.read(readerKeyboardHandleProvider).loadAllPosts!(),
      );
      expect(all?.posts.length, 4);
      expect(all?.posts.last.id, 'p4');

      // Locate floor p4 via AI citation -> triggers Jump-Back context pill (`返回 #1 楼`)
      await container.read(readerKeyboardHandleProvider).locatePost!(
        'p4',
        isAiCitation: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('reader_jump_back_pill')), findsOneWidget);
      expect(find.text('返回 #1 楼'), findsOneWidget);

      // Tap Jump-Back pill -> returns to #1 and clears pill
      await tester.tap(find.byKey(const Key('reader_jump_back_pill')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('reader_jump_back_pill')), findsNothing);

      // Open Haptic Page Scrubber sheet
      await tester.tap(find.byKey(const Key('reader_page_scrubber_trigger')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('快速跳页'), findsOneWidget);
      Navigator.of(tester.element(find.text('快速跳页'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Clean shutdown
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      // Drain auto-disposed Drift subscriptions on the widget clock
      // before closing SQLite in the real async zone.
      container.dispose();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(() => db.close());
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets('DejavuApp wires GoRouter and theme bridge cleanly', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final tmp = Directory.systemTemp.createTempSync('dejavu_app_test_');
    final adapter = _ReaderStubAdapter(<int, ThreadPage>{});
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
        child: const DejavuApp(
          initialLocation: '/login?expired=1',
          enableWindowControls: false,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('DÉJÀ VU'), findsOneWidget);
    expect(find.textContaining('登录状态已过期'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => db.close());
  });

  group('multi-image contact sheet and expansion', () {
    Widget wrapContent({
      required double width,
      required Content content,
      DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
      bool mergeConsecutiveImages = true,
      bool dimImagesInDarkMode = true,
      ReaderImageEnvironment? imageEnvironment,
      ContentImageWidgetBuilder? imageWidgetBuilder,
      void Function(String tag, ImageBlock block)? onOpenImage,
    }) {
      return MaterialApp(
        theme: DejavuThemeFactory.materialTheme(tokens),
        themeAnimationDuration: Duration.zero,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: PostContentView(
                  content: content,
                  postId: 'mg_post',
                  mergeConsecutiveImages: mergeConsecutiveImages,
                  dimImagesInDarkMode: dimImagesInDarkMode,
                  imageEnvironment: imageEnvironment,
                  imageWidgetBuilder:
                      imageWidgetBuilder ??
                      (_, block, w, h) => ColoredBox(
                        key: ValueKey('tile_${block.url}'),
                        color: const Color(0xFFCCCCCC),
                      ),
                  onLocatePost: (_) {},
                  onOpenImage: onOpenImage ?? (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (final width in <double>[350.0, 640.0]) {
      for (final count in <int>[2, 3, 4, 5, 6, 9]) {
        testWidgets('renders $count-image plate cleanly at width=$width', (
          tester,
        ) async {
          final blocks = List<Block>.generate(
            count,
            (i) => ImageBlock(
              url: 'https://cdn.test/img_$i.jpg',
              width: i.isEven ? 800 : 600,
              height: i.isEven ? 600 : 800,
            ),
          );
          await tester.pumpWidget(
            wrapContent(width: width, content: Content(blocks)),
          );
          await tester.pumpAndSettle();

          expect(find.text('图组 · $count 张'), findsOneWidget);
          expect(find.text('按原比例展开'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('image_plate_mg_post_img_mg_post_0')),
            findsOneWidget,
          );
          expect(find.byType(PostImage), findsNWidgets(count));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets(
      '12-image group folds at 9th tile with +3 overlay, unfolds in-place into justified rows, and supports top-pinned expand/collapse',
      (tester) async {
        final opened = <String>[];
        final blocks = List<Block>.generate(
          12,
          (i) => ImageBlock(
            url: 'https://cdn.test/p_$i.jpg',
            width: i % 3 == 0 ? 900 : 600,
            height: i % 3 == 0 ? 600 : 800,
          ),
        );
        await tester.pumpWidget(
          wrapContent(
            width: 600,
            content: Content(blocks),
            onOpenImage: (tag, _) => opened.add(tag),
          ),
        );
        await tester.pumpAndSettle();

        const groupKey = 'mg_post_img_mg_post_0';
        final header = find.byKey(
          const ValueKey('image_group_header_$groupKey'),
        );
        final plate = find.byKey(const ValueKey('image_plate_$groupKey'));
        expect(header, findsOneWidget);
        expect(plate, findsOneWidget);
        expect(
          tester.getBottomLeft(header).dy,
          lessThanOrEqualTo(tester.getTopLeft(plate).dy),
        );
        expect(find.text('图组 · 12 张 · 已折起 3 张'), findsOneWidget);
        expect(find.text('按原比例展开 (12)'), findsOneWidget);
        expect(find.text('+3'), findsOneWidget);
        expect(find.text('展开余下拼版'), findsOneWidget);
        expect(find.byType(PostImage), findsNWidgets(9));

        // Tapping non-masked tile opens gallery immediately.
        await tester.tap(
          find.byKey(const ValueKey('tile_https://cdn.test/p_0.jpg')),
        );
        await tester.pump();
        expect(opened, <String>['img_mg_post_0']);

        // Tapping +3 overlay unfolds remaining 3 tiles in-place (still plate mode, does not open gallery).
        await tester.tap(
          find.byKey(const ValueKey('image_group_fold_mask_$groupKey')),
        );
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
        expect(find.text('+3'), findsNothing);
        expect(find.text('图组 · 12 张'), findsOneWidget);
        expect(find.text('折回 9 张'), findsOneWidget);
        expect(plate, findsOneWidget);
        expect(find.byType(PostImage), findsNWidgets(12));

        // Refolding returns to 9 tiles with +3 mask.
        await tester.tap(find.text('折回 9 张'));
        await tester.pumpAndSettle();
        expect(find.text('+3'), findsOneWidget);
        expect(find.byType(PostImage), findsNWidgets(9));

        // Expanding to full-width natural ratio column keeps header pinned at top with identical geometry.
        final headerRectBefore = tester.getRect(header);
        final actionRectBefore = tester.getRect(
          find.byKey(const ValueKey('image_group_expand_$groupKey')),
        );
        await tester.tap(find.text('按原比例展开 (12)'));
        await tester.pumpAndSettle();
        final headerRectExpanded = tester.getRect(header);
        final actionRectExpanded = tester.getRect(
          find.byKey(const ValueKey('image_group_collapse_$groupKey')),
        );
        expect(headerRectExpanded.top, closeTo(headerRectBefore.top, 0.5));
        expect(
          headerRectExpanded.height,
          closeTo(headerRectBefore.height, 0.5),
        );
        expect(actionRectExpanded.right, closeTo(actionRectBefore.right, 0.5));
        expect(actionRectExpanded.top, closeTo(actionRectBefore.top, 0.5));
        expect(find.text('已按原比例展开 · 12 张'), findsOneWidget);
        expect(find.text('收起为图组'), findsOneWidget);
        expect(find.text('1 / 12'), findsOneWidget);
        expect(find.text('12 / 12'), findsOneWidget);
        expect(find.byType(PostImage), findsNWidgets(12));

        // Collapsing restores folded 9-tile plate with zero header/button shift.
        await tester.tap(find.text('收起为图组'));
        await tester.pumpAndSettle();
        expect(tester.getRect(header), equals(headerRectBefore));
        expect(find.text('+3'), findsOneWidget);
        expect(find.byType(PostImage), findsNWidgets(9));
      },
    );

    testWidgets(
      'separates ultra-tall and ultra-wide images standalone in order with full-width panorama and 480px tall fold',
      (tester) async {
        final blocks = <Block>[
          const ImageBlock(
            url: 'https://cdn.test/a1.jpg',
            width: 800,
            height: 600,
          ),
          const ImageBlock(
            url: 'https://cdn.test/a2.jpg',
            width: 800,
            height: 600,
          ),
          // Ultra-tall: 2400 / 800 = 3.0 > 2.1
          const ImageBlock(
            url: 'https://cdn.test/tall.jpg',
            width: 800,
            height: 2400,
          ),
          // Ultra-wide: 2600 / 800 = 3.25 > 2.4
          const ImageBlock(
            url: 'https://cdn.test/wide.jpg',
            width: 2600,
            height: 800,
          ),
          const ImageBlock(
            url: 'https://cdn.test/b1.jpg',
            width: 600,
            height: 800,
          ),
          const ImageBlock(
            url: 'https://cdn.test/b2.jpg',
            width: 800,
            height: 600,
          ),
        ];
        await tester.pumpWidget(
          wrapContent(width: 600, content: Content(blocks)),
        );
        await tester.pumpAndSettle();

        expect(find.text('图组 · 2 张'), findsNWidgets(2));
        expect(find.text('展开长图'), findsOneWidget);
        expect(find.textContaining('全景'), findsNothing);

        // Verify strict vertical ordering: group A -> ultra-tall -> ultra-wide -> group B.
        final groupA = tester
            .getTopLeft(
              find.byKey(const ValueKey('image_plate_mg_post_img_mg_post_0')),
            )
            .dy;
        final tallY = tester
            .getTopLeft(
              find.byKey(const ValueKey('tile_https://cdn.test/tall.jpg')),
            )
            .dy;
        final wideRect = tester.getRect(
          find.byKey(const ValueKey('tile_https://cdn.test/wide.jpg')),
        );
        final wideY = wideRect.top;
        final groupB = tester
            .getTopLeft(
              find.byKey(const ValueKey('image_plate_mg_post_img_mg_post_4')),
            )
            .dy;
        expect(wideRect.width, closeTo(600, 0.5));
        expect(groupA, lessThan(tallY));
        expect(tallY, lessThan(wideY));
        expect(wideY, lessThan(groupB));
      },
    );

    testWidgets(
      'mergeConsecutiveImages=false starts in expanded single column with top merge action',
      (tester) async {
        final blocks = <Block>[
          const ImageBlock(
            url: 'https://cdn.test/c1.jpg',
            width: 800,
            height: 600,
          ),
          const ImageBlock(
            url: 'https://cdn.test/c2.jpg',
            width: 800,
            height: 600,
          ),
        ];
        await tester.pumpWidget(
          wrapContent(
            width: 600,
            content: Content(blocks),
            mergeConsecutiveImages: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('连续 2 张图'), findsOneWidget);
        expect(find.text('合并为图组'), findsOneWidget);
        expect(find.text('1 / 2'), findsOneWidget);
        expect(find.text('2 / 2'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('image_plate_mg_post_img_mg_post_0')),
          findsNothing,
        );

        await tester.tap(find.text('合并为图组'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('image_plate_mg_post_img_mg_post_0')),
          findsOneWidget,
        );
        expect(find.text('图组 · 2 张'), findsOneWidget);
      },
    );

    testWidgets(
      'narrow 320px viewport with 1.5x text scale has zero overflow and preserves quote single-column',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 800);
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final blocks = <Block>[
          ...List<Block>.generate(
            11,
            (i) => ImageBlock(
              url: 'https://cdn.test/n_$i.jpg',
              width: 800,
              height: 600,
            ),
          ),
          QuoteBlock(const <Block>[
            ImageBlock(url: 'https://cdn.test/q1.jpg', width: 800, height: 600),
            ImageBlock(url: 'https://cdn.test/q2.jpg', width: 800, height: 600),
          ], authorName: '引用作者'),
        ];

        await tester.pumpWidget(
          wrapContent(
            width: 280,
            tokens: DejavuThemeTokens.xuanQi,
            content: Content(blocks),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('图组 · 11 张 · 已折起 2 张'), findsOneWidget);
        // Quote internal images must stay unmerged (only one group header total).
        expect(find.textContaining('图组 ·'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'plate tile preserves Obsidian 82% dim filter and opens darkroom gallery via Hero',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final fixture = await createImageFixture(tester);
        final network = NetworkPolicyMonitor(changes: const Stream.empty());
        addTearDown(network.dispose);
        final environment = testImageEnvironment(fixture, network);
        const blocks = <ImageBlock>[
          ImageBlock(url: 'https://cdn.test/h1.png', width: 640, height: 480),
          ImageBlock(url: 'https://cdn.test/h2.png', width: 640, height: 480),
        ];
        await tester.runAsync(() async {
          for (final block in blocks) {
            fixture.http.reply(block.url, await photoBytes(640, 480));
            final img = (await fixture.store.ensureFullImage(
              ForumImageSource(block.url),
            ))!;
            await warmPhoto(fixture.store.provider(img, width: 320));
          }
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: Builder(
              builder: (context) => Scaffold(
                body: SizedBox(
                  width: 560,
                  child: PostContentView(
                    content: Content(blocks),
                    postId: 'hero_plate',
                    imageEnvironment: environment,
                    onLocatePost: (_) {},
                    onOpenImage: (tag, block) => ImageGalleryPage.open(
                      context,
                      items: [
                        for (final (i, b) in blocks.indexed)
                          GalleryImageItem(
                            url: b.url,
                            heroTag: 'img_hero_plate_$i',
                            postId: 'hero_plate',
                          ),
                      ],
                      initialIndex: tag.endsWith('_1') ? 1 : 0,
                      store: fixture.store,
                      saver: environment.saver,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await settleImageFrames(tester);

        expect(
          find.descendant(
            of: find.byType(PostContentView),
            matching: find.byType(ColorFiltered),
          ),
          findsNWidgets(2),
        );

        await tester.tap(find.byType(PostImage).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        expect(find.byType(PhotoHeroFlight), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.byType(ImageGalleryPage), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ImageGalleryPage),
            matching: find.byType(ColorFiltered),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'merged multi-image contact-sheet plates hide load-original badge while expanded column restores it',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(640, 1200);
        addTearDown(tester.view.reset);
        final fixture = await createImageFixture(tester);
        final network = NetworkPolicyMonitor(changes: const Stream.empty());
        addTearDown(network.dispose);
        final environment = testImageEnvironment(fixture, network);
        final blocks = List<ImageBlock>.generate(
          10,
          (i) => ImageBlock(
            url: 'https://cdn.test/plate_full_$i.png',
            thumbUrl: 'https://cdn.test/plate_thumb_$i.png',
            width: 640,
            height: 480,
          ),
        );
        await tester.runAsync(() async {
          final bytes = await photoBytes(160, 120);
          for (final block in blocks) {
            fixture.http.reply(block.thumbUrl!, bytes);
            final thumb = (await fixture.store.ensureThumbnail(
              ForumImageSource(block.url, thumbUrl: block.thumbUrl),
            ))!;
            await warmPhoto(fixture.store.provider(thumb, width: 320));
          }
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 560,
                  child: PostContentView(
                    content: Content(blocks),
                    postId: 'plate_no_load_original',
                    imageEnvironment: environment,
                    onLocatePost: (_) {},
                    onOpenImage: (_, _) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await settleImageFrames(tester);

        // Folded 9-tile plate (+1 mask) must not render the load-original badge.
        expect(find.text('图组 · 10 张 · 已折起 1 张'), findsOneWidget);
        expect(find.text('加载原图'), findsNothing);

        // Unfolding remaining tiles inside the plate still hides the badge.
        await tester.tap(find.text('展开余下拼版'));
        await tester.pumpAndSettle();
        await settleImageFrames(tester);
        expect(find.text('图组 · 10 张'), findsOneWidget);
        expect(find.text('加载原图'), findsNothing);

        // Expanding to full-width single column restores the load-original badge.
        await tester.tap(find.text('按原比例展开'));
        await tester.pumpAndSettle();
        await settleImageFrames(tester);
        expect(find.text('已按原比例展开 · 10 张'), findsOneWidget);
        expect(find.text('加载原图'), findsNWidgets(10));

        // Collapsing back to contact-sheet plate hides the badge again.
        await tester.tap(find.text('收起为图组'));
        await tester.pumpAndSettle();
        await settleImageFrames(tester);
        expect(find.text('加载原图'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Aa desktop popover anchors below trigger with transparent barrier, toggles all Tab 1 & Tab 2 controls, resets 6 defaults, and dismisses via outside tap or Esc',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 820);
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = DejavuDatabase(NativeDatabase.memory());
        final tmp = Directory.systemTemp.createTempSync('dejavu_aa_popover_');
        final now = DateTime.utc(2026, 12, 8, 9, 0);
        final page1 = ThreadPage(
          threadId: '777',
          boardId: '2',
          title: '极净双轨格测试帖',
          page: 1,
          totalPages: 1,
          posts: <Post>[
            Post(
              id: 'p1',
              sortKey: 1,
              floor: 1,
              authorName: 'alice',
              authorId: '101',
              postedAt: now,
              rawHtml: '<p>正文</p>',
              contentHash: 'h1',
              content: Content(<Block>[
                TextBlock(const <Inline>[TextRun('正文内容用于预览')]),
              ]),
            ),
          ],
        );
        final adapter = _ReaderStubAdapter(<int, ThreadPage>{1: page1});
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

        final openedTabs = <AppearanceSettingsTab>[];
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (context, ref, home) {
                final settings = ref.watch(appSettingsProvider);
                final tokens = switch (settings.themePreference) {
                  DejavuThemePreference.songYan => DejavuThemeTokens.songYan,
                  DejavuThemePreference.xuanQi => DejavuThemeTokens.xuanQi,
                  DejavuThemePreference.xuanPaper ||
                  DejavuThemePreference.system => DejavuThemeTokens.xuanPaper,
                };
                return MaterialApp(
                  theme: DejavuThemeFactory.materialTheme(
                    tokens,
                    bodyFontSize: settings.bodyFontSize,
                    readingRhythm: settings.readingRhythm,
                    useSerifHeadings: settings.useSerifHeadings,
                  ),
                  home: home,
                );
              },
              child: Scaffold(
                body: ThreadReaderPane(
                  selection: const ThreadSelection(
                    threadId: '777',
                    locator: PageNumber(1),
                    initialTitle: '极净双轨格测试帖',
                    boardId: '2',
                  ),
                  isWide: true,
                  onOpenAppearanceSettings: openedTabs.add,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final aaTrigger = find.byKey(const Key('reader_typography_button'));
        final triggerRect = tester.getRect(aaTrigger);
        await tester.tap(aaTrigger);
        await tester.pumpAndSettle();

        final popover = find.byKey(const Key('aa_desktop_popover_card'));
        expect(popover, findsOneWidget);
        final popoverRect = tester.getRect(popover);
        // Anchored directly below the top-bar Aa button (not centered in 820px viewport)
        expect(popoverRect.top, greaterThanOrEqualTo(triggerRect.bottom));
        expect(popoverRect.top, lessThan(triggerRect.bottom + 24));
        expect(popoverRect.width, closeTo(344, 1));
        expect(popoverRect.right, closeTo(triggerRect.right, 16));
        expect(popoverRect.center.dy, lessThan(410));

        // Transparent barrier (no dark modal backdrop; ModalRoute passes null or alpha == 0)
        final modalBarriers = tester
            .widgetList<ModalBarrier>(find.byType(ModalBarrier))
            .toList();
        expect(
          modalBarriers.every((b) => b.color == null || b.color!.a == 0.0),
          isTrue,
        );

        // Active state on Aa button while popover is open
        final activeTriggerBox = tester.widget<AnimatedContainer>(
          find.descendant(
            of: aaTrigger,
            matching: find.byType(AnimatedContainer),
          ),
        );
        expect(
          (activeTriggerBox.decoration! as BoxDecoration).color,
          DejavuThemeTokens.xuanPaper.accentPrimarySoft,
        );

        // Tab 1: theme switching + serif switch + font boundaries (14–19) + rhythm boundaries (7 stops)
        await tester.tap(find.byKey(const Key('aa_theme_songYan')));
        await tester.pumpAndSettle();
        expect(
          container.read(appSettingsProvider).themePreference,
          DejavuThemePreference.songYan,
        );

        await tester.tap(find.byKey(const Key('aa_serif_headings_card')));
        await tester.pumpAndSettle();
        expect(container.read(appSettingsProvider).useSerifHeadings, isFalse);
        expect(find.text('现代无衬线'), findsOneWidget);

        // Font lower boundary (14.0px) and upper boundary (19.0px)
        for (var i = 0; i < 6; i++) {
          await tester.tap(find.byKey(const Key('aa_font_dec_button')));
          await tester.pump();
        }
        expect(container.read(appSettingsProvider).bodyFontSize, 14.0);
        for (var i = 0; i < 12; i++) {
          await tester.tap(find.byKey(const Key('aa_font_inc_button')));
          await tester.pump();
        }
        expect(container.read(appSettingsProvider).bodyFontSize, 19.0);

        // Rhythm lower & upper boundaries across 7 stops
        for (var i = 0; i < 5; i++) {
          await tester.tap(find.byKey(const Key('aa_rhythm_tighten_button')));
          await tester.pump();
        }
        expect(
          container.read(appSettingsProvider).readingRhythm,
          DejavuReadingRhythm.compact,
        );
        for (var i = 0; i < 8; i++) {
          await tester.tap(find.byKey(const Key('aa_rhythm_loosen_button')));
          await tester.pump();
        }
        expect(
          container.read(appSettingsProvider).readingRhythm,
          DejavuReadingRhythm.airy,
        );

        // Switch to Tab 2: 配图与微图 and verify height stability + all 4 controls
        final tab1Height = tester.getSize(popover).height;
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('aa_drawer_tab_control')),
            matching: find.text('配图与微图'),
          ),
        );
        await tester.pumpAndSettle();
        final tab2Height = tester.getSize(popover).height;
        expect((tab2Height - tab1Height).abs(), lessThanOrEqualTo(4.0));

        // Desktop minimap mode toggles always <-> hover
        expect(find.text('常驻'), findsOneWidget);
        await tester.tap(find.byKey(const Key('aa_minimap_desktop_mode_tile')));
        await tester.pumpAndSettle();
        expect(
          container.read(appSettingsProvider).readerMinimapDesktopMode,
          ReaderMinimapDesktopMode.hover,
        );
        expect(find.text('悬停'), findsOneWidget);

        // Toggle dark dim (currently on Song Yan dark theme -> enabled) & merge images
        await tester.tap(find.byKey(const Key('aa_dim_images_tile')));
        await tester.pumpAndSettle();
        expect(
          container.read(appSettingsProvider).dimImagesInDarkMode,
          isFalse,
        );
        await tester.tap(find.byKey(const Key('aa_merge_images_tile')));
        await tester.pumpAndSettle();
        expect(
          container.read(appSettingsProvider).mergeConsecutiveImages,
          isFalse,
        );

        // Toggle minimap master off -> desktop mode tile disabled
        await tester.tap(find.byKey(const Key('aa_minimap_enabled_tile')));
        await tester.pumpAndSettle();
        expect(
          container.read(appSettingsProvider).readerMinimapEnabled,
          isFalse,
        );

        // Reset defaults button restores all 6 visual typography parameters at once
        await tester.tap(find.byKey(const Key('aa_reset_defaults_button')));
        await tester.pumpAndSettle();
        final resetState = container.read(appSettingsProvider);
        expect(resetState.themePreference, DejavuThemePreference.system);
        expect(resetState.bodyFontSize, 15.5);
        expect(resetState.readingRhythm, DejavuReadingRhythm.standard);
        expect(resetState.useSerifHeadings, isTrue);
        expect(resetState.dimImagesInDarkMode, isTrue);
        expect(resetState.mergeConsecutiveImages, isTrue);

        // On light theme (system -> xuanPaper), dim images tile is disabled
        await tester.tap(
          find.byKey(const Key('aa_dim_images_tile')),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        expect(container.read(appSettingsProvider).dimImagesInDarkMode, isTrue);

        // Dismiss by tapping outside popover
        await tester.tapAt(const Offset(40, 400));
        await tester.pumpAndSettle();
        expect(popover, findsNothing);

        // Reopen and verify Esc closes + 完整设置 callback maps Tab 1 & Tab 2
        await tester.tap(aaTrigger);
        await tester.pumpAndSettle();
        expect(popover, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(popover, findsNothing);

        await tester.tap(aaTrigger);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('aa_full_settings_button')));
        await tester.pumpAndSettle();
        expect(popover, findsNothing);
        expect(openedTabs, <AppearanceSettingsTab>[
          AppearanceSettingsTab.typographyPreview,
        ]);

        await tester.tap(aaTrigger);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('aa_drawer_tab_control')),
            matching: find.text('配图与微图'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('aa_full_settings_button')));
        await tester.pumpAndSettle();
        expect(openedTabs, <AppearanceSettingsTab>[
          AppearanceSettingsTab.typographyPreview,
          AppearanceSettingsTab.behaviorAndExtensions,
        ]);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() => db.close());
      },
    );

    testWidgets(
      'Aa 完整设置 ↗ jumps cleanly on mobile (preserving thread route on back) and desktop, and passes 3-theme 320dp × 1.5x zero-overflow check',
      (tester) async {
        // 1. Mobile full-app route check: /thread/:id -> Aa -> 完整设置 -> Back returns to thread.
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 840);
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = DejavuDatabase(NativeDatabase.memory());
        final tmp = Directory.systemTemp.createTempSync('dejavu_aa_nav_');
        final now = DateTime.utc(2026, 12, 8, 9, 0);
        final page1 = ThreadPage(
          threadId: '888',
          boardId: '2',
          title: '移动端直达完整设置测试帖',
          page: 1,
          totalPages: 1,
          posts: <Post>[
            Post(
              id: 'p1',
              sortKey: 1,
              floor: 1,
              authorName: 'alice',
              authorId: '101',
              postedAt: now,
              rawHtml: '<p>正文</p>',
              contentHash: 'h1',
              content: Content(<Block>[
                TextBlock(const <Inline>[TextRun('原帖保留校验正文')]),
              ]),
            ),
          ],
        );
        final adapter = _ReaderStubAdapter(<int, ThreadPage>{1: page1});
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

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const DejavuApp(
              initialLocation: '/thread/888',
              enableWindowControls: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('原帖保留校验正文'), findsOneWidget);

        // Open compact mobile sheet -> switch to 配图与微图 -> tap 完整设置
        await tester.tap(find.byKey(const Key('reader_typography_button')));
        await tester.pumpAndSettle();
        final sheet = find.byKey(const Key('aa_mobile_bottom_sheet'));
        expect(sheet, findsOneWidget);
        expect(tester.getSize(sheet).height, lessThan(220));
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('aa_drawer_tab_control')),
            matching: find.text('配图与微图'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('aa_full_settings_button')));
        await tester.pumpAndSettle();

        expect(find.text('排印预览与阅读行为'), findsOneWidget);
        expect(
          container.read(appearanceSettingsTabProvider),
          AppearanceSettingsTab.behaviorAndExtensions,
        );

        // Tap Back -> returns directly to original thread without dropping route
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('原帖保留校验正文'), findsOneWidget);

        // 2. Desktop workspace check: opening 完整设置 switches to 我的 -> 外观与阅读排印 while keeping selectedThreadProvider.
        tester.view.physicalSize = const Size(1280, 840);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const DejavuApp(
              key: ValueKey('desktop_aa_nav_app'),
              initialLocation: '/',
              enableWindowControls: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        container
            .read(selectedThreadProvider.notifier)
            .select(
              const ThreadSelection(
                threadId: '888',
                locator: PageNumber(1),
                initialTitle: '移动端直达完整设置测试帖',
                boardId: '2',
              ),
            );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reader_typography_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('aa_full_settings_button')));
        await tester.pumpAndSettle();
        expect(container.read(activeNavTabProvider), 2);
        expect(
          container.read(meWorkspaceSectionProvider),
          MeWorkspaceSection.appearance,
        );
        expect(
          container.read(appearanceSettingsTabProvider),
          AppearanceSettingsTab.typographyPreview,
        );
        expect(container.read(selectedThreadProvider)?.threadId, '888');

        // 3. Three traditional themes at 320dp × 1.5x scale across both tabs -> zero overflow.
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        for (final tokens in DejavuThemeTokens.builtInThemes) {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(tokens),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => TextButton(
                      onPressed: () => showEditorialTypographySheet(
                        ctx,
                        onOpenAppearanceSettings: (_) {},
                      ),
                      child: const Text('OPEN_AA'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('OPEN_AA'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(
            find.descendant(
              of: find.byKey(const Key('aa_drawer_tab_control')),
              matching: find.text('配图与微图'),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.text('微图导航'))).pop();
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() => db.close());
      },
    );
  });
}
