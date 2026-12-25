import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _Forum implements MyActivityForumAdapter {
  _Forum({this.posts = const [], this.threads = const []});

  /// One entry per request; an [Exception] is thrown.
  final List<Object> posts;
  final List<Object> threads;
  int calls = 0;

  T _next<T>(List<Object> pages) {
    final page = pages[calls < pages.length ? calls : pages.length - 1];
    calls++;
    if (page is Exception) throw page;
    return page as T;
  }

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => MyPostsPage(items: _next(posts), page: 1, totalPages: 1);

  @override
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => MyThreadsPage(items: _next(threads), page: 1, totalPages: 1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReadOnly implements ForumAdapter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _opened = DateTime.utc(2026, 12, 25, 6, 30, 40);

MyPostEntry _post(
  String excerpt, {
  String thread = '100',
  DateTime? at,
  bool dated = true,
  MyActivityStatus status = MyActivityStatus.common,
}) => MyPostEntry(
  postId: '75',
  threadId: thread,
  threadTitle: '标题',
  boardId: '2',
  boardName: 'Discovery',
  excerpt: excerpt,
  status: status,
  // The list shows minutes: 06:30:00 is still after the form was opened.
  postedAt: dated ? (at ?? DateTime.utc(2026, 12, 25, 6, 30)) : null,
);

MyThreadEntry _thread(
  String title, {
  String board = '2',
  String id = '900',
  String poster = '',
  DateTime? at,
  MyActivityStatus status = MyActivityStatus.common,
}) => MyThreadEntry(
  threadId: id,
  lastPosterName: poster,
  title: title,
  boardId: board,
  boardName: '',
  status: status,
  lastPostAt: at ?? DateTime.utc(2026, 12, 25, 6, 31),
);

SubmissionStatus _reply(String body, List<MyPostEntry> posts) =>
    SubmissionChecker.matchReply(
      PendingSubmission.reply(threadId: '100', body: body, since: _opened),
      posts,
    ).status;

SubmissionStatus _new(String title, List<MyThreadEntry> threads) =>
    SubmissionChecker.matchThread(
      PendingSubmission.thread(
        boardId: '2',
        title: title,
        author: '南窗',
        since: _opened,
      ),
      threads,
    ).status;

SubmissionChecker _checker(ForumAdapter forum, {Duration? limit}) =>
    SubmissionChecker(
      adapter: forum,
      scheduler: RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      ),
      recheckAfter: const [Duration.zero, Duration.zero],
      limit: limit ?? const Duration(seconds: 5),
    );

void main() {
  const found = SubmissionStatus.found;
  const notFound = SubmissionStatus.notFound;
  const unknown = SubmissionStatus.unknown;
  final long = '目前智能家居的产品绝大多数都是没有关机的，' * 6;

  group('reply', () {
    test('matches the excerpt the forum shows', () {
      expect(_reply('薄荷和韭菜都活了', [_post('薄荷和韭菜都活了')]), found);
      expect(
        _reply('薄荷也行。', [_post('回复  南窗 \n\n    薄荷也行。')]),
        found,
        reason: 'the reply prefix is added by the adapter',
      );
      expect(
        _reply('[b]薄荷[/b]也行 :) [attachimg]88[/attachimg]\u{1F602}', [
          _post('薄荷也行 \u{1F602}'),
        ]),
        found,
      );
      expect(
        _reply('看[url=https://a.test/x]这里[/url]\n[quote]旧文[/quote]好', [
          _post('看\n好'),
        ]),
        found,
        reason: 'the forum drops link text too',
      );
      expect(
        _reply('跑一下\n[code]make test[/code]\n就行', [_post('跑一下\n\n就行')]),
        found,
      );
      expect(_reply(long, [_post('${long.substring(0, 50)} ...')]), found);
    });

    test('ignores other threads and earlier posts', () {
      expect(_reply('顶', [_post('顶', thread: '101')]), notFound);
      expect(
        _reply('顶', [_post('顶', at: DateTime.utc(2026, 12, 25, 6, 29))]),
        notFound,
        reason: 'the same words sent before this form was opened',
      );
      expect(
        _reply('小番茄要搭架子', [_post('北阳台基本没戏')]),
        notFound,
        reason: 'another reply of mine within the same minute',
      );
    });

    test('never claims "not sent" when a similar new reply exists', () {
      expect(_reply('含有某个词的回复', [_post('含有**的回复')]), unknown);
      expect(_reply('顶', [_post('顶', dated: false)]), unknown);
      expect(_reply('顶', const []), unknown, reason: 'unrecognised page');
    });

    test('never takes another new reply for this one', () {
      // Claiming success deletes the draft and its images.
      expect(
        _reply('[attachimg]88[/attachimg]', [_post('')]),
        unknown,
        reason: 'two image-only replies look the same',
      );
      expect(
        _reply('[attachimg]88[/attachimg]', [_post('回复  南窗 \n\n    ')]),
        unknown,
      );
      expect(_reply('哈哈哈哈哈', [_post('笑死哈哈哈哈哈')]), unknown);
      expect(_reply('薄荷也行。', [_post('我说薄荷也行。')]), unknown);
    });
  });

  test('new thread matches board, title and time', () {
    expect(_new('阳台  种菜', [_thread('阳台 种菜')]), found);
    expect(_new('阳台种菜', [_thread('阳台种菜', board: '6')]), notFound);
    expect(
      _new('阳台种菜', [_thread('阳台种菜', at: DateTime.utc(2026, 12, 1))]),
      notFound,
    );
    expect(_new('阳台冬天种菜', [_thread('阳台**种菜')]), unknown);
    expect(_new('阳台种菜', [_thread('完全无关的标题')]), notFound);
    expect(_new('阳台种菜', const []), unknown);
  });

  test('an older thread with the same title is not taken for the new one', () {
    expect(_new('出相机', [_thread('出相机', poster: '南窗')]), found);
    expect(
      _new('出相机', [_thread('出相机', poster: '云深')]),
      unknown,
      reason: 'somebody replied to the older one',
    );
    expect(
      _new('出相机', [_thread('出相机'), _thread('别的', id: '905')]),
      unknown,
      reason: 'a newer thread exists',
    );
  });

  group('check', () {
    const pending = PendingSubmission.reply(threadId: '100', body: '顶');
    final dated = PendingSubmission.reply(
      threadId: '100',
      body: '顶',
      since: _opened,
    );

    test('one request is enough once found', () async {
      final forum = _Forum(
        posts: [
          [_post('顶', status: MyActivityStatus.pendingAudit)],
        ],
      );
      final outcome = await _checker(forum).check(dated);
      expect(outcome.status, found);
      expect(outcome.result?.postId, '75');
      expect(outcome.result?.moderated, isTrue);
      expect(forum.calls, 1);
    });

    test('looks again before saying it was not found', () async {
      final late = _Forum(
        posts: [
          [_post('旧', thread: '1')],
          [_post('顶')],
        ],
      );
      expect((await _checker(late).check(dated)).status, found);
      final never = _Forum(
        posts: [
          [_post('旧', thread: '1')],
        ],
      );
      expect((await _checker(never).check(dated)).status, notFound);
      expect(never.calls, 3);
      final outcome = await _checker(never).check(dated, once: true);
      expect(outcome.status, notFound);
      expect(never.calls, 4);
    });

    test('a failed second look is not proof', () async {
      final forum = _Forum(
        posts: [
          [_post('旧', thread: '1')],
          const NetworkException(),
        ],
      );
      expect((await _checker(forum).check(dated)).status, unknown);
      expect((await _checker(_ReadOnly()).check(pending)).status, unknown);
    });

    test('new threads use their own list, and time is bounded', () async {
      final forum = _Forum(
        threads: [
          [_thread('标题')],
        ],
      );
      final outcome = await _checker(forum).check(
        PendingSubmission.thread(boardId: '2', title: '标题', since: _opened),
      );
      expect(outcome.result?.threadId, '900');
      final slow = SubmissionChecker(
        adapter: _Forum(
          posts: [
            [_post('旧', thread: '1')],
          ],
        ),
        scheduler: RequestScheduler(),
        limit: const Duration(milliseconds: 50),
      );
      expect((await slow.check(dated)).status, unknown);
    });
  });

  test('form time comes from the forum clock', () {
    expect(
      PendingSubmission.formTime('1796779588'),
      DateTime.fromMillisecondsSinceEpoch(1796779588000, isUtc: true),
    );
    expect(PendingSubmission.formTime(''), isNull);
  });
}
