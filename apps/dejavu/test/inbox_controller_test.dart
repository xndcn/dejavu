import 'dart:async';

import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/features/profile/system_notices.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Target implements PrivateReplyTarget {
  _Target(this.owner, this.uid);
  @override
  final String owner;
  @override
  final String uid;
}

class _Forum implements InboxForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  InboxHint? latestInboxHint = (
    owner: '1',
    messages: 2,
    replies: 1,
    systems: 0,
  );
  final hints = StreamController<InboxHint>.broadcast(sync: true);
  @override
  Stream<InboxHint> get inboxHints => hints.stream;
  int lists = 0, reads = 0, sends = 0;
  bool fail = false;
  final noticePages = <int>[];
  List<ThreadNotice> rows = [];
  bool more = false;

  @override
  Future<InboxPage<ThreadNotice>> fetchThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    noticePages.add(page);
    if (fail) throw const NetworkException();
    return (items: rows, hasMore: more);
  }

  final systemPages = <int>[];
  List<SystemNotice> systemRows = [];
  int systemUnread = 0;
  bool chatsFail = false;
  @override
  Future<SystemNoticePage> fetchSystemNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    systemPages.add(page);
    if (fail) throw const NetworkException();
    return (items: systemRows, hasMore: more, unread: systemUnread);
  }

  @override
  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    lists++;
    if (chatsFail) throw const NetworkException();
    return (
      items: [
        for (final uid in ['2', '3'])
          (
            uid: uid,
            name: 'reader$uid',
            time: '今天',
            preview: '早',
            unread: true,
          ),
      ],
      hasMore: false,
    );
  }

  @override
  Future<PrivateConversation> fetchConversation(
    String owner,
    String uid, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    reads++;
    if (fail) throw const NetworkException();
    return (
      target: _Target(owner, uid),
      messages: <PrivateMessage>[],
      hasMore: false,
    );
  }

  @override
  Future<PrivateMessage> sendPrivateMessage(
    PrivateReplyTarget target,
    String markdown, {
    ForumCancellation? cancellation,
  }) async {
    sends++;
    if (fail) throw const RateLimitedException();
    return (
      id: '3',
      time: '今天',
      mine: true,
      unread: false,
      content: Content([
        TextBlock([TextRun(markdown)]),
      ]),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Forum forum;
  late DejavuDatabase db;
  late ForumRepository repo;
  late InboxState box;
  setUp(() {
    forum = _Forum();
    db = DejavuDatabase(NativeDatabase.memory());
    repo = ForumRepository(
      adapter: forum,
      db: db,
      scheduler: RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      ),
    );
    box = InboxState(repo, ComposeDraftStore(db), '1');
  });
  tearDown(() async {
    box.dispose();
    repo.scheduler.close();
    await forum.hints.close();
    await db.close();
  });
  ThreadNotice item(int id, {bool fresh = true, String tid = '42'}) => (
    title: '主题',
    author: 'river',
    threadId: tid,
    postId: '$id',
    time: '今天',
    postedAtMs: id,
    isNew: fresh,
  );

  test(
    'history survives NEW reset, pagination, empty refresh and offline restart',
    () async {
      expect(forum.noticePages, isEmpty);
      forum.rows = [item(3), item(2)];
      forum.more = true;
      await Future.wait([box.load(false), box.load(false)]);
      expect(box.replies, 2);
      expect(box.noticeGroups.single.total, 2);
      forum.rows = [item(2, fresh: false), item(1)];
      forum.more = false;
      await box.load(false, next: true);
      expect(
        (await repo.loadCachedThreadNotices('1')).items.map((n) => n.postId),
        ['3', '2', '1'],
      );
      expect(box.noticeGroups.single.preview[1].notice.isNew, isTrue);
      forum.rows = [];
      await box.load(false, refresh: true);
      expect(box.noticeGroups.single.total, 3);
      forum.latestInboxHint = (owner: '1', messages: 0, replies: 0, systems: 0);
      forum.fail = true;
      final after = InboxState(repo, box.store, '1');
      addTearDown(after.dispose);
      final visible = Completer<void>();
      after.addListener(() {
        if (!visible.isCompleted && after.noticeGroups.isNotEmpty) {
          expect(forum.noticePages, [1, 2, 1]);
          visible.complete();
        }
      });
      await after.load(false);
      expect(visible.isCompleted, isTrue);
      expect(after.failed, contains(false));
      expect(after.noticeGroups.single.preview.map((e) => e.notice.postId), [
        '3',
        '2',
      ]);
      expect(after.noticeGroups.single.unread, 3);
      expect(after.replies, 3);
      expect(forum.noticePages, [1, 2, 1, 1]);
      expect(forum.lists, 0);
      expect(forum.reads, 0);
    },
  );

  test(
    'NEW is retired per thread only on display, a new pid relights it',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final first = InboxState(repo, box.store, '1', prefs: prefs);
      forum.rows = [item(9), item(8), item(7, tid: '43')];
      await first.load(false);
      expect(first.replies, 3);
      first.dispose();
      forum.latestInboxHint = (owner: '1', messages: 0, replies: 0, systems: 0);
      final restarted = InboxState(repo, box.store, '1', prefs: prefs);
      addTearDown(restarted.dispose);
      expect(restarted.replies, 3);
      await restarted.threadDisplayed('42');
      expect(restarted.replies, 1);
      expect(forum.noticePages, [1]);
      await restarted.load(false);
      expect(
        restarted.noticeGroups
            .where((g) => g.unread > 0)
            .single
            .latest
            .threadId,
        '43',
      );
      forum.rows = [item(10), item(9, fresh: false)];
      await restarted.load(false, refresh: true);
      expect(restarted.replies, 2);
      await restarted.threadDisplayed('42');
      expect(
        restarted.noticeGroups
            .where((g) => g.unread > 0)
            .single
            .latest
            .threadId,
        '43',
      );
      await restarted.threadDisplayed('43');
      expect(restarted.replies, 0);
      expect(restarted.noticeGroups.fold<int>(0, (sum, g) => sum + g.total), 4);
      expect(forum.noticePages, [1, 1, 1]);
    },
  );

  test(
    'an unresolved hint does not trigger a GET on a direct thread visit',
    () async {
      await box.threadDisplayed('42');
      expect(forum.noticePages, isEmpty);
      forum.rows = [item(1), item(2, tid: '43')];
      await box.load(false);
      expect(
        box.noticeGroups.where((g) => g.unread > 0).single.latest.threadId,
        '43',
      );
      expect(forum.noticePages, [1]);
    },
  );

  test('local history paginates offline and is isolated per account', () async {
    await repo.saveThreadNotices('1', [
      for (int i = 1; i <= 51; i++) item(i, tid: '$i'),
    ]);
    forum.fail = true;
    await box.load(false);
    expect(box.replies, 51);
    expect(box.noticeGroups, hasLength(50));
    expect(box.more, contains(false));
    await box.load(false, next: true);
    expect(box.noticeGroups.last.latest.postId, '1');
    expect(box.noticeGroups, hasLength(51));
    expect(box.more, isNot(contains(false)));
    expect(forum.noticePages, [1]);
    expect((await repo.loadCachedThreadNotices('2')).items, isEmpty);
  });

  test('a failed write keeps the reply until it can be saved', () async {
    await db.customStatement("""
      CREATE TRIGGER reject_notice BEFORE INSERT ON thread_notice
      BEGIN SELECT RAISE(ABORT, 'no space'); END
    """);
    forum.rows = [item(8)];
    await box.load(false);
    expect(box.noticeSaveFailed, isTrue);
    expect(box.noticeGroups.single.latest.postId, '8');
    await db.customStatement('DROP TRIGGER reject_notice');
    forum.rows = [];
    await box.load(false, refresh: true);
    expect(box.noticeSaveFailed, isFalse);
    expect((await repo.loadCachedThreadNotices('1')).items.single.postId, '8');
    expect(forum.noticePages, [1, 1]);
  });

  SystemNotice system(int day) => (
    message: '您的主题 散步 被 harbor 设置高亮',
    title: '散步',
    threadId: '42',
    actor: 'harbor',
    action: '设置高亮',
    reason: '',
    time: '2026-12-$day 19:08',
    postedAtMs: DateTime.utc(2026, 12, day, 11, 8).millisecondsSinceEpoch,
  );

  test(
    'system notices sync once, then only when the menu counts some',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      forum.latestInboxHint = (owner: '1', messages: 0, replies: 0, systems: 0);
      InboxState start() {
        final box = InboxState(repo, ComposeDraftStore(db), '1', prefs: prefs);
        addTearDown(box.dispose);
        return box;
      }

      final first = start();
      expect(first.hasSystem, isFalse);
      forum.systemRows = [system(12)];
      await first.load(true);
      expect(forum.systemPages, [1]);
      expect(first.systems, 0);
      expect(first.hasSystem, isTrue);
      await first.load(true, refresh: true);
      expect(forum.systemPages, [1]);

      forum.hints.add((owner: '1', messages: 0, replies: 0, systems: 1));
      expect(first.systems, 1);
      expect(first.description, contains('1 条系统消息'));
      expect(forum.systemPages, [1]);
      forum.fail = true;
      await first.loadSystem();
      expect(first.failed, contains(InboxState.systemKey));
      expect(first.systems, 1);

      // The menu forgets the count, a restart does not.
      final restarted = start();
      expect(restarted.systems, 1);
      forum.fail = false;
      forum.systemRows = [system(14), system(12)];
      await restarted.load(true);
      expect(forum.systemPages, [1, 1, 1]);
      expect(restarted.systemNotices.map((e) => e.isNew), [true, false]);
      expect(restarted.systems, 1);
      final again = start();
      expect(again.systems, 1);
      await again.load(true);
      expect(forum.systemPages, [1, 1, 1]);
      expect(again.systemNotices, hasLength(2));
      await again.systemDisplayed();
      expect(again.systems, 0);
      expect(again.systemNotices.any((e) => e.isNew), isFalse);
    },
  );

  test('the page count marks rows the menu never announced', () async {
    forum.chatsFail = true;
    await box.load(true);
    expect(forum.systemPages, isEmpty);
    forum.chatsFail = false;
    forum
      ..systemRows = [system(14), system(12)]
      ..systemUnread = 1;
    await box.load(true, refresh: true);
    expect(box.systemNotices.map((e) => e.isNew), [true, false]);
    expect(box.systems, 1);
    expect(box.systemPending, 0);
  });

  test('a rejected write keeps the system count for the next try', () async {
    await db.customStatement("""
      CREATE TRIGGER reject_system BEFORE INSERT ON system_notice
      BEGIN SELECT RAISE(ABORT, 'no space'); END
    """);
    forum.hints.add((owner: '1', messages: 0, replies: 0, systems: 1));
    forum.systemRows = [system(14)];
    await box.loadSystem();
    expect(box.systems, 1);
    expect(box.systemNotices, isEmpty);
    await db.customStatement('DROP TRIGGER reject_system');
    await box.loadSystem();
    expect(box.systemNotices.single.isNew, isTrue);
  });

  test('conversation labels are read as forum time', () {
    final now = DateTime.utc(2026, 12, 24, 17); // 25th, 01:00 at the forum.
    expect(
      conversationTime('今天 00:30', now),
      DateTime.utc(2026, 12, 24, 16, 30),
    );
    expect(
      conversationTime('昨天 09:15', now),
      DateTime.utc(2026, 12, 24, 1, 15),
    );
    expect(
      conversationTime('2026-12-01 09:15', now),
      DateTime.utc(2026, 12, 1, 1, 15),
    );
    expect(conversationTime('3 天前', now), isNull);
  });

  test(
    'passive counters, coalesced reads and per-conversation acknowledgement',
    () async {
      expect(box.total, 3);
      expect(forum.lists, 0);
      await Future.wait([box.load(true), repo.loadConversations('1')]);
      expect(forum.lists, 1);
      expect(forum.reads, 0);
      forum.hints.add((owner: '1', messages: 0, replies: 0, systems: 0));
      forum.hints.add((owner: '9', messages: 90, replies: 90, systems: 0));
      expect(box.total, 3);
      forum.fail = true;
      final first = box.open('2', 'reader');
      final reopened = box.open('2', 'reader');
      expect(reopened, same(first));
      await reopened;
      box.displayed('2');
      expect(box.total, 3);
      forum.fail = false;
      await Future.wait([
        box.open('2', 'reader'),
        repo.loadConversation('1', '2'),
      ]);
      expect(forum.reads, 2);
      box.displayed('2');
      expect(box.total, 2);
      expect(box.unread, {'3'});
      expect(box.canMessage('1'), isFalse);
    },
  );
  test(
    'scoped draft is hidden from public drafts, search and inspection',
    () async {
      box.changeDraft('2', '私人草稿');
      box.flush('2');
      expect(
        (await box.store.getDraft(box.draftKey('2')))!.markdownBody,
        '私人草稿',
      );
      expect(await box.store.searchDrafts('4d4y', '私人'), isEmpty);
      final inspector = StorageInspector(db);
      expect(
        (await inspector.queryTableRows('compose_draft', search: '私人')).rows,
        isEmpty,
      );
      expect((await inspector.queryTableRows('compose_draft')).rows, isEmpty);
      final other = InboxState(repo, box.store, '3');
      await other.restore('2');
      expect(other.drafts, isEmpty);
      other.dispose();
      await box.open('2', 'reader');
      await Future.wait([box.send('2', '私人草稿'), box.send('2', '私人草稿')]);
      expect(forum.sends, 1);
      expect(await box.store.getDraft(box.draftKey('2')), isNull);
      await box.open('2', 'reader', refresh: true);
      expect(box.threads['2']!.single.id, '3');
    },
  );
  test(
    'an uncertain write is never replayed by the rate limit scheduler',
    () async {
      await box.open('2', 'reader');
      box.changeDraft('2', '待核对');
      forum.fail = true;
      expect(await box.send('2', '待核对'), isFalse);
      expect(await box.send('2', '待核对'), isFalse);
      expect(forum.sends, 1);
      expect(box.pending, contains('2'));
      expect(
        (await box.store.getDraft(box.draftKey('2')))!.markdownBody,
        '待核对',
      );
    },
  );
  test(
    'restart after the menu reset restores counts without fetching private pages',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final first = InboxState(repo, box.store, '1', prefs: prefs);
      await first.load(true);
      await first.open('2', 'reader');
      first.displayed('2');
      first.togglePrivacy();
      first.dispose();
      forum.latestInboxHint = (owner: '1', messages: 0, replies: 0, systems: 0);
      final after = InboxState(repo, box.store, '1', prefs: prefs);
      expect(after.messageCount, 1);
      expect(after.privacy, isTrue);
      expect(after.threads, isEmpty);
      expect(forum.lists, 1);
      expect(forum.reads, 1);
      after.dispose();
    },
  );
}
