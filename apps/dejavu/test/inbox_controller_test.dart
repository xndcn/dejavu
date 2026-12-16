import 'dart:async';

import 'package:dejavu/features/profile/inbox_controller.dart';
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
  InboxHint? latestInboxHint = (owner: '1', messages: 2, replies: 1);
  final hints = StreamController<InboxHint>.broadcast(sync: true);
  @override
  Stream<InboxHint> get inboxHints => hints.stream;
  int lists = 0, reads = 0, sends = 0;
  bool fail = false;
  @override
  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    lists++;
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
  test(
    'passive counters, coalesced reads and per-conversation acknowledgement',
    () async {
      expect(box.total, 3);
      expect(forum.lists, 0);
      await Future.wait([box.load(true), repo.loadConversations('1')]);
      expect(forum.lists, 1);
      expect(forum.reads, 0);
      forum.hints.add((owner: '1', messages: 0, replies: 0));
      forum.hints.add((owner: '9', messages: 90, replies: 90));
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
      forum.latestInboxHint = (owner: '1', messages: 0, replies: 0);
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
