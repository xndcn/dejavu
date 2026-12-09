import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:test/test.dart';

void main() {
  group('ComposeDraftStore & Drift v13 migration', () {
    late DejavuDatabase db;
    late ComposeDraftStore store;

    setUp(() {
      db = DejavuDatabase(NativeDatabase.memory());
      store = ComposeDraftStore(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('upsert, watch, search, board counts, and delete drafts', () async {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final replyDraft = ComposeDraft(
        id: ComposeDraft.replyDraftId('4d4y', '3479930'),
        siteId: '4d4y',
        kind: ComposeDraftKind.reply,
        boardId: '2',
        boardName: 'Discovery',
        threadId: '3479930',
        threadTitle: '硬件评测分享',
        markdownBody: '我觉得续航表现很扎实',
        target: const ComposeTarget(
          postId: '75008004',
          floor: 3,
          authorName: 'DTHY',
          timeText: '2026-12-8 22:02',
          excerpt: '原楼内容',
        ),
        targetMode: ReplyTargetMode.quote,
        attachments: const <ComposeAttachment>[
          ComposeAttachment(
            localId: 'att-1',
            filePath: '/tmp/a.jpg',
            filename: 'a.jpg',
            sizeBytes: 51200,
            remoteAid: '9001',
            uploadHash: 'hash1',
            status: ComposeAttachmentStatus.uploaded,
            progress: 1.0,
          ),
        ],
        options: const ComposeOptions(useSignature: true),
        updatedAt: now,
        createdAt: now,
      );

      final threadDraft = ComposeDraft(
        id: ComposeDraft.newThreadDraftId('4d4y', '6', now: now),
        siteId: '4d4y',
        kind: ComposeDraftKind.newThread,
        boardId: '6',
        boardName: 'Buy & Sell',
        typeId: '3',
        subject: '[出] ThinkPad X1 Carbon',
        markdownBody: '95新箱说全，北京面交优先',
        updatedAt: now.add(const Duration(minutes: 5)),
        createdAt: now,
      );

      await store.upsertDraft(replyDraft);
      await store.upsertDraft(threadDraft);

      final all = await store.watchAllDrafts('4d4y').first;
      expect(all.length, 2);
      expect(all.first.id, threadDraft.id);
      expect(all.last.id, replyDraft.id);
      expect(all.last.targetMode, ReplyTargetMode.quote);
      expect(all.last.target?.floor, 3);
      expect(all.last.attachments.single.remoteAid, '9001');
      expect(all.last.options.useSignature, isTrue);

      expect(await store.watchDraftCount('4d4y').first, 2);
      expect(
        await store.watchDraftThreadIds('4d4y').first,
        equals(<String>{'3479930'}),
      );
      expect(
        await store.watchDraftBoardCounts('4d4y').first,
        equals(<String, int>{'2': 1, '6': 1}),
      );

      final single = await store.watchThreadDraft('4d4y', '3479930').first;
      expect(single?.markdownBody, '我觉得续航表现很扎实');

      final searchHit = await store.searchDrafts('4d4y', 'thinkpad');
      expect(searchHit.length, 1);
      expect(searchHit.single.id, threadDraft.id);

      final searchByAuthor = await store.searchDrafts('4d4y', 'dthy');
      expect(searchByAuthor.length, 1);
      expect(searchByAuthor.single.id, replyDraft.id);

      // Logout clears remote attachment aids while preserving local draft files.
      final clearedCount = await store.clearRemoteAttachmentAids('4d4y');
      expect(clearedCount, 1);
      final afterLogout = await store.getDraft(replyDraft.id);
      expect(afterLogout?.attachments.single.remoteAid, isNull);
      expect(afterLogout?.attachments.single.filePath, '/tmp/a.jpg');

      final deleted = await store.deleteDraft(replyDraft.id);
      expect(deleted?.id, replyDraft.id);
      expect(await store.watchDraftCount('4d4y').first, 1);
    });

    test(
      'compose_draft is protected from CacheEvictor and StorageInspector.clearCacheTable',
      () async {
        expect(kProtectedTables, contains('compose_draft'));

        final now = DateTime.utc(2026, 12, 9, 10, 0);
        await store.upsertDraft(
          ComposeDraft(
            id: ComposeDraft.replyDraftId('4d4y', '999'),
            siteId: '4d4y',
            kind: ComposeDraftKind.reply,
            boardId: '2',
            threadId: '999',
            markdownBody: '永不淘汰的重要草稿',
            updatedAt: now,
            createdAt: now,
          ),
        );

        final inspector = StorageInspector(db);
        final stats = await inspector.listTableStats();
        final draftStat = stats.firstWhere(
          (s) => s.tableName == 'compose_draft',
        );
        expect(draftStat.category, 'protected');
        expect(draftStat.rowCount, 1);

        expect(
          () => inspector.clearCacheTable('compose_draft'),
          throwsArgumentError,
        );

        final evictor = CacheEvictor(db, maxBytes: 1);
        await evictor.evictIfNeeded();
        expect(await store.watchDraftCount('4d4y').first, 1);
      },
    );

    test('upgrades smoothly from v12 SQLite schema to v13', () async {
      final raw = sqlite3.sqlite3.openInMemory();
      raw.execute('PRAGMA user_version = 12');
      raw.execute('''
        CREATE TABLE read_state (
          site_id TEXT NOT NULL,
          thread_id TEXT NOT NULL,
          last_read_post_id TEXT,
          last_read_sort_key INTEGER,
          last_opened_at_ms INTEGER NOT NULL,
          last_read_reply_count INTEGER,
          PRIMARY KEY (site_id, thread_id)
        )
      ''');

      final migrated = DejavuDatabase(NativeDatabase.opened(raw));
      final migratedStore = ComposeDraftStore(migrated);
      final now = DateTime.utc(2026, 12, 9, 12, 0);
      await migratedStore.upsertDraft(
        ComposeDraft(
          id: ComposeDraft.replyDraftId('4d4y', '42'),
          siteId: '4d4y',
          kind: ComposeDraftKind.reply,
          boardId: '2',
          threadId: '42',
          markdownBody: 'v12 upgrade draft',
          updatedAt: now,
          createdAt: now,
        ),
      );
      final loaded = await migratedStore.getThreadDraft('4d4y', '42');
      expect(loaded?.markdownBody, 'v12 upgrade draft');
      await migrated.close();
    });

    test(
      'beforeOpen defensively repairs legacy dev v12/v13 DB missing protected tables',
      () async {
        final raw = sqlite3.sqlite3.openInMemory();
        raw.execute('PRAGMA user_version = 13');
        raw.execute('''
        CREATE TABLE read_state (
          site_id TEXT NOT NULL,
          thread_id TEXT NOT NULL,
          last_read_post_id TEXT,
          last_read_sort_key INTEGER,
          last_opened_at_ms INTEGER NOT NULL,
          last_read_reply_count INTEGER,
          PRIMARY KEY (site_id, thread_id)
        )
      ''');

        final repaired = DejavuDatabase(NativeDatabase.opened(raw));
        final repairedStore = ComposeDraftStore(repaired);
        expect(await repairedStore.watchDraftCount('4d4y').first, 0);
        final tables =
            (await repaired
                    .customSelect(
                      "SELECT name FROM sqlite_master WHERE type = 'table'",
                    )
                    .get())
                .map((r) => r.read<String>('name'))
                .toSet();
        expect(
          tables,
          containsAll(<String>[
            'forum_favorite_thread',
            'local_post_note',
            'compose_draft',
          ]),
        );
        await repaired.close();
      },
    );
  });
}
