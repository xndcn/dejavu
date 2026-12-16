import 'dart:io';
import 'package:forum_core/forum_core.dart';
import 'package:ai_core/ai_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_store/forum_store.dart';
import '../tool/simulated_forum/simulated_forum.dart';

void main() {
  final snapshot = ForumSnapshot.decode(
    File(
      '../../tool/fixtures/4d4y-20261211-13.scrubbed.json.gz',
    ).readAsBytesSync(),
  );
  final hidden = snapshot
      .at(snapshot.lastInstant)
      .values
      .firstWhere(
        (t) =>
            t.summary.boardId == '2' &&
            t.posts.first.content.plainText().isNotEmpty,
      );
  final tid = hidden.summary.id;
  final p = hidden.posts.first;
  for (final scope in [
    'visible',
    'scoped',
    'empty',
    'unknown',
    'unrestricted',
  ]) {
    test('board isolation $scope', () async {
      await SimulatedForum.run(
        (w) async {
          await w.db
              .into(w.db.aiSummaryTable)
              .insert(
                AiSummaryTableCompanion.insert(
                  siteId: '4d4y',
                  threadId: tid,
                  coveredUntilSortKey: 1,
                  coveredPostCount: 1,
                  summaryMd: 'memo',
                  postIdsBySequenceJson: '{}',
                  model: 'test',
                  promptVersion: 1,
                  createdAtMs: 1,
                ),
              );
          await w.db
              .into(w.db.aiImageReadingTable)
              .insert(
                AiImageReadingTableCompanion.insert(
                  siteId: '4d4y',
                  imageKey: 'test',
                  imageUrl: 'offline',
                  threadId: tid,
                  postId: p.id,
                  imageIndex: 1,
                  shortLabel: 'sample',
                  summaryText: 'image',
                  ocrText: 'private',
                  detailLevel: 'high',
                  source: 'test',
                  model: 'test',
                  createdAtMs: 1,
                  updatedAtMs: 1,
                ),
              );
          final tools = w.tools(
            focus: ForumVfsFocus(
              scopedBoardIds: scope == 'scoped' ? ['6'] : null,
            ),
          );
          final sql = tools.sqlTool();
          final mismatches = <String>[];
          final unrestricted = scope == 'unrestricted';
          for (final view in [
            'v_threads',
            'v_posts',
            'v_posts_fts',
            'v_thread_snapshots',
            'v_favorites',
            'v_notes',
            'v_highlights',
            'v_reading_log',
            'v_summaries',
            'v_image_readings',
            'post_cache_fts',
            'ai_image_reading_fts',
          ]) {
            final condition = switch (view) {
              'post_cache_fts' =>
                "rowid IN (SELECT rowid FROM v_posts WHERE tid='$tid')",
              'ai_image_reading_fts' => "ai_image_reading_fts MATCH 'private'",
              _ => "tid='$tid'",
            };
            final res = (await sql({
              'query': 'SELECT * FROM $view WHERE $condition LIMIT 1',
            })).output;
            if (res['ok'] != true ||
                res['row_count'] != (unrestricted ? 1 : 0)) {
              mismatches.add('$view ${res['row_count']} ${res['error'] ?? ''}');
            }
          }
          expect(mismatches, isEmpty);
          final direct = (await sql({
            'query':
                "SELECT rowid FROM post_cache_fts WHERE author_name='${p.authorName}' AND rowid=(SELECT rowid FROM v_posts WHERE post_id='${p.id}')",
          })).output;
          expect(direct['row_count'], unrestricted ? 1 : 0);
          if (scope == 'empty' || scope == 'unknown') {
            expect(
              (await sql({
                'query': 'SELECT * FROM post_cache_fts LIMIT 1',
              })).output['row_count'],
              0,
            );
          }
        },
        snapshot: snapshot,
        visibleBoardIds: switch (scope) {
          'visible' => ['6'],
          'empty' => [],
          'unknown' => ['?'],
          _ => null,
        },
        persona: PersonaSeed({
          'reads': [
            {'tid': tid, 'activeSeconds': 150},
          ],
          'favorites': [tid],
          'notes': [
            {
              'tid': tid,
              'floor': p.floor,
              'highlights': [p.content.plainText()],
            },
          ],
          'snapshots': [
            {
              'tid': tid,
              'replies': 1,
              'atMs': p.postedAt.millisecondsSinceEpoch,
            },
          ],
        }),
      );
    });
  }
  test(
    'daily_read_01_sources checks the same 38 seconds with different entry points',
    () async {
      final sample = snapshot
          .at(snapshot.lastInstant)
          .values
          .where((e) => e.summary.boardId == '2' && e.posts.isNotEmpty)
          .take(3)
          .toList();
      final ids = sample.map((e) => e.summary.id).toList();
      const day = '2026-12-12';
      await SimulatedForum.run(
        (world) async {
          world.remote.offline = true;
          final cursors = await world.forum.loadThreadReadCursors(ids);
          final logs = {
            for (final fp in await world.forum.loadDailyFootprintDetails(day))
              fp.threadId: fp,
          };
          for (final (i, id) in ids.indexed) {
            expect(cursors[id]!.intent, logs[id]!.intent);
            expect(cursors[id]!.intent.canFollow, i == 0);
            expect(cursors[id]!.intent.bounce, isFalse);
          }
          final output = validateDailyBriefOutput(
            rawText:
                '{"pulse":"本窗动态","follow_updates":[{"ref":"T1","update":"有新进展 [T1#2]"},{"ref":"T2","update":"不合格 [T2#2]"}],"quiet_follows":["T3"]}',
            threadsByRef: {
              for (final (i, id) in ids.indexed)
                'T${i + 1}': BriefThreadInputMeta(
                  ref: 'T${i + 1}',
                  threadId: id,
                  boardId: '2',
                  title: '选稿测试',
                  following: cursors[id]!.intent.canFollow,
                  readCursorFloor: 1,
                  validFloors: const {2},
                  fallbackJumpFloor: 2,
                ),
            },
          );
          expect(output.ok, isTrue, reason: output.error);
          expect(output.brief!.followUpdates.single.threadId, ids.first);
          expect(output.brief!.followUpdates.single.jumpFloor, 2);
          expect(output.brief!.quietFollowRefs, isEmpty);
        },
        snapshot: snapshot,
        persona: PersonaSeed({
          'reads': [
            {
              'tid': ids[0],
              'date': day,
              'origin': 'daily_catalog',
              'activeSeconds': 38,
            },
            {
              'tid': ids[1],
              'date': day,
              'origin': 'daily_brief',
              'activeSeconds': 38,
            },
            {
              'tid': ids[2],
              'date': day,
              'origin': 'daily_catalog',
              'activeSeconds': 38,
              'fullSeconds': {'daily_catalog': 9, 'daily_brief': 29},
            },
          ],
        }),
      );
    },
  );
  test('offline member nickname from local evidence', () async {
    await SimulatedForum.run((w) async {
      w.remote.offline = true;
      final result = await w.tools().shell.execute(
        'cat /members/810001366/profile.md',
      );
      expect(result.stdout, contains('username: "成员01366"'));
      expect(result.stdout, contains('# 成员档案 · 成员01366'));
    }, snapshot: snapshot);
  });
}
