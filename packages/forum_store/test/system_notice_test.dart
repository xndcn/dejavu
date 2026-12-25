import 'dart:io';

import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _Site implements ForumAdapter {
  @override
  String siteId = '4d4y';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SystemNotice _notice(int day, {String? threadId = '42'}) => (
  message: '您的主题 散步 被 harbor 设置高亮',
  title: threadId == null ? null : '散步',
  threadId: threadId,
  actor: 'harbor',
  action: '设置高亮',
  reason: '',
  time: '2026-12-$day 19:08',
  postedAtMs: day,
);

void main() {
  test('v33 upgrade, forum count marks unseen rows, reads survive', () async {
    final dir = await Directory.systemTemp.createTemp('dejavu-system-notice');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db');
    var db = DejavuDatabase(NativeDatabase(file));
    await db.customStatement('DROP TABLE system_notice');
    await db.customStatement('PRAGMA user_version=33');
    await db.close();
    final site = _Site();
    final scheduler = RequestScheduler();
    addTearDown(scheduler.close);
    ForumRepository open() {
      db = DejavuDatabase(NativeDatabase(file));
      return ForumRepository(adapter: site, db: db, scheduler: scheduler);
    }

    var repo = open();
    Future<List<(int?, bool)>> rows([String owner = '1']) async => [
      for (final e in await repo.cachedSystemNotices(owner))
        (e.notice.postedAtMs, e.isNew),
    ];
    // History that was already read in a browser stays read.
    await repo.saveSystemNotices('1', [_notice(12), _notice(11)]);
    expect(await rows(), [(12, false), (11, false)]);
    await repo.saveSystemNotices('1', [
      _notice(14, threadId: null),
      _notice(13),
      _notice(12),
    ], unread: 1);
    expect(await rows(), [(14, true), (13, false), (12, false), (11, false)]);
    // The same page again neither clears nor relights anything.
    await repo.saveSystemNotices('1', [_notice(14, threadId: null)]);
    expect((await rows()).first, (14, true));
    await db.close();
    repo = open();
    await CacheEvictor(db).clearPostCache();
    await HistoryPruner(db).prune(DateTime.now());
    expect((await repo.cachedSystemNotices('1')).first.notice, (
      message: '您的主题 散步 被 harbor 设置高亮',
      title: null,
      threadId: null,
      actor: 'harbor',
      action: '设置高亮',
      reason: '',
      time: '2026-12-14 19:08',
      postedAtMs: 14,
    ));
    await repo.acknowledgeSystemNotices('2');
    expect((await rows()).first, (14, true));
    await repo.acknowledgeSystemNotices('1');
    await repo.saveSystemNotices('1', [_notice(14)], unread: 1);
    expect((await rows()).where((r) => r.$2), isEmpty);
    expect(await rows('2'), isEmpty);
    site.siteId = 'other';
    expect(await rows(), isEmpty);
    expect(
      AgentSqlExecutor.validateSql('SELECT * FROM system_notice').isValid,
      isFalse,
    );
    expect(
      () => StorageInspector(db).queryTableRows('system_notice'),
      throwsArgumentError,
    );
    await db.close();
  });
}
