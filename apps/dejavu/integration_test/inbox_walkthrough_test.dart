import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/image_fixtures.dart';

const _photo = 'https://img02.4d4y.com/forum/attachments/print.png';
const _title = '夜拍时打开机身防抖，为什么行人还是模糊？';

class _WritingAssistant implements LlmProvider {
  @override
  String get id => 'inbox-proof';
  final inputs = <String>[];
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    final text = messages.last.content;
    inputs.add(text);
    if (text.startsWith('{')) {
      final data = jsonDecode(text) as Map<String, dynamic>;
      yield LlmChunk(
        text: (data['text'] as String).replaceAll('我带相机。', '我会带上相机。'),
      );
    } else {
      yield LlmChunk(text: text.replaceAll('相几', '相机'));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Forum implements InboxForumAdapter {
  final now = DateTime.now().toUtc();

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => {ForumCapability.posting};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async =>
      Session(siteId: siteId, userId: '1', username: '读者', restoredAt: now);
  @override
  Future<Session> login(LoginRequest request) => restoreSession();
  @override
  Future<void> logout() async {}
  @override
  Future<void> close() async {}
  @override
  Future<List<Board>> fetchBoards() async => [];
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.org/$threadId');
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      mode: mode,
      threads: [
        ThreadSummary(
          id: '100',
          boardId: boardId,
          title: _title,
          authorName: '山川',
          authorId: '4',
          createdDate: now.subtract(const Duration(days: 1)),
          replyCount: 51,
          viewCount: 200,
          lastPostAt: now.subtract(const Duration(minutes: 12)),
          lastPosterName: '云深',
        ),
      ],
    );
  }

  @override
  InboxHint get latestInboxHint =>
      (owner: '1', messages: 2, replies: 0, systems: 1);
  @override
  Stream<InboxHint> get inboxHints => const Stream.empty();
  String? sentTo;
  int lists = 0, opens = 0, sends = 0;
  final read = <String>{};
  @override
  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    lists++;
    return (
      items: [
        (
          uid: '2',
          name: '山川来信',
          time: '今天 10:10',
          preview: '收到，周六见。',
          unread: !read.contains('2'),
        ),
        (
          uid: '3',
          name: '松间客',
          time: '今天 09:56',
          preview: '请问还有纸质版吗？',
          unread: !read.contains('3'),
        ),
        (
          uid: '4',
          name: '远山',
          time: '昨天 18:29',
          preview: '好呀，想看看那天的晚霞。',
          unread: false,
        ),
      ],
      hasMore: false,
    );
  }

  int systemLists = 0;
  @override
  Future<SystemNoticePage> fetchSystemNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    systemLists++;
    return (
      items: <SystemNotice>[
        (
          message: '您的主题 周末带一台小相机去散步 被 harbor 设置高亮',
          title: '周末带一台小相机去散步',
          threadId: '42',
          actor: 'harbor',
          action: '设置高亮',
          reason: '',
          time: '2026-12-15 19:08',
          postedAtMs: DateTime.utc(2026, 12, 15, 11, 8).millisecondsSinceEpoch,
        ),
      ],
      hasMore: false,
      unread: 1,
    );
  }

  @override
  Future<InboxPage<ThreadNotice>> fetchThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async => (items: <ThreadNotice>[], hasMore: false);
  PrivateMessage letter(int id, String text, bool mine, String time) => (
    id: '$id',
    time: '今天 $time',
    content: MarkdownComposeCompiler.compileToContent(text).content,
    mine: mine,
    unread: id == 4 && !read.contains('2'),
  );
  @override
  Future<PrivateConversation> fetchConversation(
    String owner,
    String uid, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    opens++;
    final result = <PrivateMessage>[
      if (uid == '2') ...[
        letter(1, '你上次说的那条沿湖小路，后来去了吗？', false, '09:28'),
        letter(2, '去了，清早还有一层薄雾。你周六有空吗？', true, '09:42'),
        letter(3, '老地方见，我会带上那本摄影集。', true, '10:03'),
        letter(4, '收到，周六见。', false, '10:10'),
      ] else
        letter(5, '请问还有纸质版吗？', false, '09:56'),
    ];
    read.add(uid);
    return (messages: result, target: _Target(owner, uid), hasMore: false);
  }

  @override
  Future<PrivateMessage> sendPrivateMessage(
    PrivateReplyTarget target,
    String markdown, {
    ForumCancellation? cancellation,
  }) async {
    sentTo = target.uid;
    sends++;
    return letter(10 + sends, markdown, true, '10:18');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Target implements PrivateReplyTarget {
  _Target(this.owner, this.uid);
  @override
  final String owner;
  @override
  final String uid;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Inbox, private editor, read state and delivery', (tester) async {
    final forum = _Forum();
    final pictures = await ImageStoreFixture.create();
    final sample = await rootBundle.load('assets/images/print_sample.png');
    pictures.http.reply(
      _photo,
      sample.buffer.asUint8List(sample.offsetInBytes, sample.lengthInBytes),
    );

    final assistant = _WritingAssistant();
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    final dir = await Directory.systemTemp.createTemp('inbox-walk');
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
    final secrets = MemorySecretStore();
    final summaries = DriftSummaryStore(db);
    final deps = AppDependencies(
      adapter: forum,
      imageStore: pictures.store,
      database: db,
      scheduler: scheduler,
      repository: repo,
      prefetcher: Prefetcher(repo),
      summaryStore: summaries,
      hotRadarStore: DriftHotRadarStore(db),
      dailyDigestStore: DriftDailyDigestStore(db),
      usageLedger: DriftUsageLedger(db),
      cacheEvictor: CacheEvictor(db),
      historyPruner: HistoryPruner(db),
      avatarCache: AvatarDiskCache(dir),
      prefs: prefs,
      secretStore: secrets,
      supportDirPath: dir.path,
    );
    final capture = GlobalKey();
    addTearDown(() async {
      scheduler.close();
      deps.disposeImages();
      pictures.close();
      await db.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Finder key(String name) => find.byKey(Key(name));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
    }

    // Android scoped storage keeps captures from the previous installation.
    // Never attempt to overwrite files belonging to that earlier app UID.
    final captureId = DateTime.now().microsecondsSinceEpoch;
    Future<void> snap(String name) async {
      await settle();
      debugPrint('INBOX $name');
      if (!const bool.fromEnvironment('INBOX_CAPTURE')) return;
      final out = Directory(
        Platform.isAndroid
            ? '/sdcard/Download/dejavu_inbox_walk_$captureId'
            : const String.fromEnvironment(
                'INBOX_OUT',
                defaultValue: '/tmp/dejavu_inbox_walk',
              ),
      );
      await out.create(recursive: true);
      debugPrint('INBOX_CAPTURE_DIR=${out.path}');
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
      for (var i = 0; i < 100; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
      await snap('error-$name');
      fail('Timeout $name');
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          privateComposerRequestProvider.overrideWithValue(
            EditorialRequest(
              provider: assistant,
              model: 'fixture',
              usageLedger: deps.usageLedger,
            ),
          ),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: secrets,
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
    Future<void> hit(Finder target, String name) async {
      await waitFor(() => target.evaluate().isNotEmpty, name);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(target.first);
        await settle();
      }
      await waitFor(
        () => target.hitTestable().evaluate().isNotEmpty,
        'visible-$name',
      );
      await tester.tap(target.hitTestable().first);
      await settle();
    }

    Future<void> action(String label) => hit(find.text(label), label);

    try {
      await waitFor(() => container.read(inboxProvider).total == 3, 'hint');
      await settle();
      await hit(
        Platform.isAndroid ? find.text('我的') : find.byTooltip('我的档案与偏好设置'),
        'nav',
      );
      final dot = key(
        Platform.isAndroid ? 'mobile_nav_me_dot' : 'desktop_rail_me_dot',
      );
      expect(tester.getSize(dot), const Size.square(6));
      final entry = key(Platform.isAndroid ? 'me_inbox' : 'me_menu_inbox');
      await waitFor(() => entry.evaluate().isNotEmpty, 'entry');
      if (entry.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(entry.first);
      }
      await snap('01-me');
      expect(key('reminder_spine'), findsWidgets);
      expect(forum.lists, 0);
      await hit(entry, 'list');
      await waitFor(() => key('chat-2').evaluate().isNotEmpty, 'rows');
      await waitFor(
        () => find.textContaining('主题被设置高亮').evaluate().isNotEmpty,
        'system-row',
      );
      await snap('02-inbox');
      expect(forum.opens, 0);
      expect(forum.systemLists, 1);
      await hit(key('chat-system'), 'system');
      await waitFor(() => container.read(inboxProvider).total == 2, 'seen');
      expect(find.text('论坛通知，不能回复'), findsOneWidget);
      await snap('02-system');
      if (Platform.isAndroid) {
        await hit(find.byTooltip('返回消息'), 'system-back');
      }
      expect(forum.systemLists, 1);
      await action('回复');
      await waitFor(() => find.text('暂无回复提醒').evaluate().isNotEmpty, 'notices');
      await action('消息');
      await hit(key('chat-2'), 'open');
      await waitFor(() => container.read(inboxProvider).total == 1, 'read');
      expect(key('member_dossier_compact_identity'), findsOneWidget);
      expect(find.text('MEMBER DOSSIER · 4D4Y'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byTooltip('刷新会话')).dy,
        lessThan(tester.getTopLeft(key('member_dossier_tab_mail')).dy),
      );
      await snap('03-chat');
      await tester.enterText(key('privateDraft'), '**周六见**，我带相几。');
      await hit(find.byTooltip('展开编辑器'), 'editor');
      await snap('04-editor');
      expect(find.byTooltip('删除线'), findsNothing);
      expect(find.byTooltip('小节标题'), findsNothing);
      expect(find.byTooltip('关闭（草稿自动保存）'), findsOneWidget);
      if (Platform.isAndroid) expect(key('mobile_reply_dock'), findsOneWidget);
      await hit(key('composer_toolbar_ai_btn'), 'proof-open');
      expect(assistant.inputs, isEmpty);
      final instruction = key('composer_ai_instruction');
      expect(instruction, findsOneWidget);
      expect(key('composer_ai_effort'), findsOneWidget);
      expect(key('composer_ai_send'), findsOneWidget);
      expect(find.text('帮拟标题'), findsNothing);
      expect(
        tester.widget<TextField>(instruction).focusNode!.hasFocus,
        !Platform.isAndroid,
      );
      await snap('04-assistant');
      await action('纠错');
      await waitFor(() => find.text('采纳纠错').evaluate().isNotEmpty, 'proof');
      expect(assistant.inputs, ['**周六见**，我带相几。']);
      await snap('04-proof');
      await action('采纳纠错');
      expect(
        tester
            .widget<TextField>(key('composer_markdown_input'))
            .controller!
            .text,
        '**周六见**，我带相机。',
      );

      await hit(key('composer_toolbar_ai_btn'), 'assistant-reopen');
      await tester.enterText(instruction, '改得更自然');
      await settle();
      expect(assistant.inputs, hasLength(1));
      await hit(key('composer_ai_send'), 'custom');
      await waitFor(
        () => find.text('采纳替换').evaluate().isNotEmpty,
        'custom-review',
      );
      expect(assistant.inputs, hasLength(2));
      expect(jsonDecode(assistant.inputs.last), {
        'instruction': '改得更自然',
        'board': '私信',
        'thread_title': '',
        'text': '**周六见**，我带相机。',
      });
      expect(forum.sends, 0);
      await snap('04-custom');
      await action('采纳替换');
      expect(
        tester
            .widget<TextField>(key('composer_markdown_input'))
            .controller!
            .text,
        '**周六见**，我会带上相机。',
      );
      await hit(key('composer_toolbar_ai_btn'), 'assistant-before-picture');
      await hit(find.byTooltip('添加配图'), 'picture');
      await tester.enterText(key('pm_image_url'), _photo);
      await settle();
      await action('插入图片网址');
      expect(instruction, findsNothing);
      expect(assistant.inputs, hasLength(2));
      await action('预览');
      await waitFor(
        () => pictures.store.cached(_photo) != null,
        'preview-image',
      );
      await settle();
      await snap('05-preview');
      await hit(
        find.byTooltip(Platform.isAndroid ? '还原高度' : '关闭（草稿自动保存）'),
        'collapse',
      );
      await waitFor(
        () => key('privateDraft').evaluate().isNotEmpty,
        'chat-again',
      );
      await hit(find.byTooltip('展开编辑器'), 'expand-again');
      await waitFor(
        () => find.textContaining('已存草稿').evaluate().isNotEmpty,
        'draft-status',
      );
      await hit(key('composer_submit_button'), 'send');
      await waitFor(() => forum.sends == 1, 'receipt');
      expect(forum.sentTo, '2');
      await settle();
      await snap('06-sent');
      expect(pictures.http.requests, hasLength(1));
      expect(
        pictures.http.requests.single.headers.containsKey(
          HttpHeaders.cookieHeader,
        ),
        isFalse,
      );
      await hit(find.byType(PostImage), 'gallery');
      await waitFor(
        () => find.byType(ImageGalleryPage).evaluate().isNotEmpty,
        'darkroom',
      );
      await snap('06-gallery');
      await hit(find.byTooltip('关闭 (Esc)'), 'gallery-close');
      expect(
        tester.widget<TextField>(key('privateDraft')).controller!.text,
        isEmpty,
      );
      final beforeRefresh = forum.opens;
      await hit(find.byTooltip('刷新会话'), 'refresh');
      await waitFor(() => forum.opens == beforeRefresh + 1, 'refresh-once');
      expect(container.read(inboxProvider).threads['2']!.last.id, '11');
      await tester.enterText(key('privateDraft'), '只交给山川的草稿');
      await settle();
      await hit(key('member_dossier_tab_posts'), 'posts');
      await hit(key('member_dossier_tab_mail'), 'return');
      await settle();
      expect(
        tester.widget<TextField>(key('privateDraft')).controller!.text,
        '只交给山川的草稿',
      );
      expect(await deps.composeDraftStore.watchDraftCount('4d4y').first, 0);
      await hit(key('member_dossier_close'), 'back');
      await hit(key('chat-3'), 'next');
      await waitFor(() => container.read(inboxProvider).total == 0, 'all-read');
      expect(
        tester.widget<TextField>(key('privateDraft')).controller!.text,
        isEmpty,
      );
      await snap('07-read');
      expect(forum.sends, 1);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    }
  });
}
