import 'dart:convert';
import 'dart:io';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:html/parser.dart' as html;

import '../tool/simulated_forum/capture.dart';
import '../tool/simulated_forum/simulated_forum.dart';

/// Exercise the codec with existing scrubbed Discuz documents. CI does not
/// have a private snapshot or an authenticated forum session.
void main() {
  const tid = '3477742';
  final fixtures = Directory('../../packages/discuz7_adapter/test/fixtures');
  String fixture(String filename) =>
      decodeGbkResponse(File('${fixtures.path}/$filename').readAsBytesSync());
  final list = DiscuzThreadListParser.parse(
    html.parse(fixture('d-fid2.html')),
    boardId: '2',
    requestedPage: 1,
    mode: ThreadListMode.latest,
  );
  final meta = list.threads.singleWhere((t) => t.id == tid);
  final page = DiscuzThreadPageParser.parse(
    html.parse(fixture('d-thread-$tid-p1.html')),
    threadId: tid,
  );
  final start = page.posts.first.postedAt;
  final end = page.posts.last.postedAt.add(const Duration(days: 1));
  final capture = ForumCapture(from: start, until: end)..add(meta, [page]);
  final bytes = capture.encode();
  final snapshot = ForumSnapshot.decode(bytes);

  test(
    'recorded Discuz posts retain identity, references and floors without HTML',
    () {
      final posts = snapshot.at(snapshot.lastInstant)[tid]!.posts.toList();
      expect(posts.map((p) => p.id), page.posts.map((p) => p.id));
      expect(posts.map((p) => p.floor), page.posts.map((p) => p.floor));
      expect(posts.map((p) => p.authorId), page.posts.map((p) => p.authorId));
      expect(
        posts.expand((p) => p.content.referencedPostIds()),
        page.posts.expand((p) => p.content.referencedPostIds()),
      );
      expect(posts.every((p) => p.rawHtml.isEmpty && !p.canEdit), isTrue);
      final wire = utf8.decode(gzip.decode(bytes));
      expect(wire, isNot(contains('rawHtml')));
      expect(wire, isNot(matches(RegExp(r'(?:aid|formhash|sid|auth)='))));
      expect(capture.encode(), bytes);
    },
  );

  test('a partial historical page preserves its actual locator', () async {
    final from = page.posts[20].postedAt;
    final until = page.posts[40].postedAt;
    final slice = ForumCapture(from: from, until: until)..add(meta, [page]);
    final remote = SimulatedRemote(ForumSnapshot.decode(slice.encode()));
    addTearDown(remote.close);
    final visible = await remote.fetchThreadPage(tid, const LastPage());
    final expected = page.posts.where(
      (p) =>
          !p.postedAt.isBefore(from) &&
          p.postedAt.isBefore(until) &&
          (p.editedAt?.isBefore(until) ?? true),
    );
    expect(visible.posts.map((p) => p.id), expected.map((p) => p.id));
    expect(visible.posts.first.floor, greaterThan(1));
    expect(await remote.resolvePostLocation(page.posts.first.id), isNull);
    expect(await remote.resolvePostLocation(visible.posts.first.id), (
      threadId: tid,
      page: page.page,
    ));
    await expectLater(
      remote.fetchThreadPage(tid, const PageNumber(2)),
      throwsA(isA<ForbiddenException>()),
    );
  });

  test('replay rejects duplicate and out-of-window evidence', () {
    final doc =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    final threads = doc['threads'] as List<dynamic>;
    final first = threads.first as Map<String, dynamic>;
    final rows = first['posts'] as List<dynamic>;
    void rejects() => expect(
      () => ForumSnapshot.decode(gzip.encode(utf8.encode(jsonEncode(doc)))),
      throwsFormatException,
    );
    rows.add(rows.first);
    rejects();
    rows.removeLast();
    doc['untilUtc'] = page.posts.last.postedAt.toIso8601String();
    rejects();
    doc['untilUtc'] = end.toIso8601String();
    doc.remove('format');
    rejects();
  });

  test(
    'advancing the recorded server changes the cache only after sync',
    () async {
      await SimulatedForum.run(
        (w) async {
          final pre = await w.forum.loadCachedThreadPosts(tid);
          expect(pre, isNotEmpty);
          expect(pre.length, lessThan(capture.postCount));
          final shell = w.tools().shell;
          final result = await shell.execute('cat /threads/$tid/posts.md');
          expect(result.ok, isTrue);
          expect(result.stdout, contains(pre.first.authorName));
          w.advance(end.difference(w.clock()));
          expect((await w.forum.loadCachedThreadPosts(tid)).length, pre.length);
          final rows = await w.forum.executeReadOnlySql('SELECT unixepoch()');
          expect(rows.rows.single.single, end.millisecondsSinceEpoch ~/ 1000);
          await w.repository.refreshThreadPage(tid, const LastPage());
          expect(
            await w.forum.loadCachedThreadPosts(tid),
            hasLength(capture.postCount),
          );
          expect(
            (await w.forum.executeReadOnlySql(
              'SELECT COUNT(*) FROM v_reading_log',
            )).rows.single.single,
            0,
          );
        },
        snapshot: snapshot,
        at: page.posts[20].postedAt,
      );
    },
  );

  test(
    'cold starts never fall back to live data or add personal history',
    () async {
      for (final seed in [ForumSeed.titles, ForumSeed.empty]) {
        await SimulatedForum.run(
          (w) async {
            expect(await w.forum.loadCachedThreadPosts(tid), isEmpty);
            expect(
              await w.forum.loadCachedThreadMeta(tid),
              seed == ForumSeed.empty ? isNull : isNotNull,
            );
            expect(
              (await w.forum.executeReadOnlySql(
                'SELECT COUNT(*) FROM v_favorites',
              )).rows.single.single,
              0,
            );
            w.remote.offline = true;
            await expectLater(
              w.remote.fetchThreadPage(tid, const LastPage()),
              throwsA(isA<NetworkException>()),
            );
            w.remote.offline = false;
            final tools = w.tools();
            final fetched = await tools.forumSyncTool()({
              'action': 'fetch_thread',
              'thread_id': tid,
              'mode': 'page',
              'page': 1,
            });
            expect(fetched.output['ok'], isTrue);
            expect(
              await w.forum.loadCachedThreadPosts(tid),
              hasLength(capture.postCount),
            );
          },
          snapshot: snapshot,
          seed: seed,
        );
      }
    },
  );

  test(
    'the bundled snapshot has stable aliases, partial pages and no live links',
    () async {
      final bytes = await File(
        '../../tool/fixtures/4d4y-20261211-13.scrubbed.json.gz',
      ).readAsBytes();
      final wire = utf8.decode(gzip.decode(bytes));
      expect(wire, contains('"privacy":"terms-v1"'));
      expect(
        RegExp(
          r'https?://(?!offline\.invalid/)|@|"rawHtml"|"client"|formhash=|attachment\.php',
        ).hasMatch(wire),
        isFalse,
      );
      final recorded = ForumSnapshot.decode(bytes);
      final topics = recorded.at(recorded.lastInstant);
      final allPosts = topics.values.expand((t) => t.posts);
      final names = <String, String>{};
      final ids = <String>{};
      final days = <int, int>{};
      var maxPage = 0;
      var priceCount = 0;
      for (final topic in topics.values) {
        final t = topic.summary;
        expect(t.id, matches(r'^82\d{7}$'));
        expect(t.authorId, matches(r'^81\d{7}$'));
        expect(t.authorName, '成员${t.authorId.substring(4)}');
        expect(t.lastPosterName, topic.posts.last.authorName);
        if (t.tradeSignal?.priceText != null) priceCount++;
        if (topic.pages.keys.last > maxPage) maxPage = topic.pages.keys.last;
        for (final p in topic.posts) {
          expect(p.id, matches(r'^83\d{7}$'));
          expect(p.authorId, matches(r'^81\d{7}$'));
          expect(p.authorName, '成员${p.authorId.substring(4)}');
          names[p.authorId] = p.authorName;
          expect(ids.add(p.id), isTrue);
          expect(p.postedAt.minute % 30, 0);
          expect(p.postedAt.second, 0);
          final day = p.postedAt.add(const Duration(hours: 8)).day;
          days[day] = (days[day] ?? 0) + 1;
          expect(p.content.validate(), isEmpty, reason: p.id);
        }
      }
      expect(topics, hasLength(740));
      expect(days, {11: 3340, 12: 3007, 13: 2876});
      expect(names, hasLength(2330));
      expect(ids, hasLength(9223));
      expect(priceCount, 14);
      expect(maxPage, 208);
      final references = allPosts
          .expand((p) => p.content.referencedPostIds())
          .toList();
      expect(
        references.every((id) => RegExp(r'^83\d{7}$').hasMatch(id)),
        isTrue,
      );
      expect(references.any(ids.contains), isTrue);
      expect(references.any((id) => !ids.contains(id)), isTrue);
      final remote = SimulatedRemote(recorded);
      addTearDown(remote.close);
      final deep = topics.values.firstWhere(
        (t) => t.pages.keys.last == maxPage,
      );
      expect(
        (await remote.fetchThreadPage(deep.summary.id, const LastPage())).page,
        maxPage,
      );
      expect(remote.threadWebUri(deep.summary.id).host, 'offline.invalid');
      expect(
        remote.userProfileWebUri(deep.summary.authorId).host,
        'offline.invalid',
      );
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
