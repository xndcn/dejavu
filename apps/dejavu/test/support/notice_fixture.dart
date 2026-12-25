import 'package:dejavu/core/providers.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/features/profile/inbox_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

class NoticeFixture implements InboxForumAdapter {
  NoticeFixture({this.unread = 1, this.total = 101, this.offline = false});
  final int unread, total;
  final bool offline;
  final db = DejavuDatabase(NativeDatabase.memory());
  late final repo = ForumRepository(
    adapter: this,
    db: db,
    scheduler: RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    ),
  );
  late final box = InboxState(repo, ComposeDraftStore(db), '1');
  int requests = 0;
  ThreadSelection? selection;
  @override
  String get siteId => '4d4y';
  @override
  InboxHint get latestInboxHint =>
      (owner: '1', messages: 0, replies: unread, systems: 0);
  @override
  Stream<InboxHint> get inboxHints => const Stream.empty();
  @override
  Future<InboxPage<ThreadNotice>> fetchThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    requests++;
    if (offline) throw const NetworkException();
    return (items: <ThreadNotice>[], hasMore: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  static const title = '周末带一台小相机去散步';
  Future<void> seed() async {
    const names = [
      'river',
      '山川来信',
      '远山',
      '木格',
      '松间客',
      '小满',
      '林檎',
      '一路向北',
      '闻溪',
      '云深',
      '白露',
      '南风',
      '老陆',
      '棋子',
      '冷杉',
      '青石',
    ];
    const snippets = [
      '我也喜欢带定焦出门。上周沿河走了两小时，最后最满意的是桥洞里那张逆光。',
      '清晨去老码头吧，雾刚散的时候，有一束光正好打在渡船上。',
      '那座老桥我也拍过，傍晚桥下常有人拉小提琴。',
      '周日碰上下雨，收起相机才发现，路边水洼把整排树都倒映进去了。',
      '你们一般会多带一块电池吗？',
      '我后来只带一颗 35mm，轻装才愿意常出门。',
      '沿河的梧桐已经变黄了，下周末再去一次。',
      '太阳下山之前在码头等一会儿，还能拍到渡船靠岸。',
    ];
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, 9, 42);
    final posts = <PostCacheTableCompanion>[];
    final notices = <ThreadNotice>[];
    void add(
      int tid,
      int pid,
      String subject,
      String name,
      DateTime at,
      bool isNew,
    ) {
      notices.add((
        threadId: '$tid',
        postId: '$pid',
        title: subject,
        author: name,
        time: at.toString().substring(0, 16),
        postedAtMs: at.millisecondsSinceEpoch,
        isNew: isNew,
      ));
    }

    for (var i = 0; i < total; i++) {
      final at = start.subtract(
        Duration(
          minutes: i == 0
              ? 0
              : i == 1
              ? 49
              : i * 108,
        ),
      );
      final pid = 501 - i;
      final name = names[i % names.length];
      add(42, pid, title, name, at, i < unread);
      if (i % 5 == 3) continue;
      posts.add(
        PostCacheTableCompanion.insert(
          siteId: siteId,
          threadId: '42',
          postId: '$pid',
          sortKey: pid,
          authorName: name,
          authorId: '7',
          postedAtMs: at.millisecondsSinceEpoch,
          floor: Value(128 - i),
          plainText: Value(snippets[i % snippets.length]),
          rawHtml: '',
          contentJson: ContentCodec.encode(
            Content([
              TextBlock([TextRun(snippets[i % snippets.length])]),
            ]),
          ),
          contentHash: 'h',
          parserVersion: 3,
          fetchedAtMs: 1,
        ),
      );
    }
    add(
      43,
      800,
      '书桌只有一米二，怎么摆下显示器和一对小音箱？',
      '松间客',
      start.subtract(const Duration(minutes: 24)),
      false,
    );
    add(
      43,
      799,
      '书桌只有一米二，怎么摆下显示器和一对小音箱？',
      '木格',
      start.subtract(const Duration(hours: 15)),
      false,
    );
    add(
      44,
      801,
      '你还在用十年前买的东西吗',
      '南风',
      start.subtract(const Duration(minutes: 126)),
      false,
    );
    add(
      45,
      802,
      '入冬之后的第一炉面包',
      '麦子',
      start.subtract(const Duration(hours: 12)),
      false,
    );
    add(
      46,
      803,
      '从老城骑到江边，有没有车少一点的路线？',
      '林檎',
      start.subtract(const Duration(days: 4)),
      false,
    );
    add(
      47,
      804,
      '一个雨天，把书房收拾好了',
      '南风',
      start.subtract(const Duration(days: 4, hours: 1)),
      false,
    );
    await repo.saveThreadNotices('1', notices);
    await db.batch((b) => b.insertAll(db.postCacheTable, posts));
  }

  Widget build({
    double scale = 1,
    DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
    GlobalKey? capture,
  }) {
    return ProviderScope(
      overrides: [inboxProvider.overrideWith((_) => box)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: DejavuThemeFactory.materialTheme(tokens),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, b) => RepaintBoundary(
                key: capture,
                child: InboxPageView(
                  onBack: b.maxWidth < 724 ? () {} : null,
                  openThread: (target) => selection = target,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> dispose() async {
    repo.scheduler.close();
    await db.close();
  }
}
