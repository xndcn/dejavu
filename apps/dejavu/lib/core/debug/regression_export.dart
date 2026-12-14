import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:path_provider/path_provider.dart';

import 'debug_hub.dart';
import 'forum_snapshot/capture.dart';
import 'forum_snapshot/snapshot.dart';

typedef _Json = Map<String, dynamic>;

/// Keep credentials out even when the developer opts to keep original prose.
final class RegressionExporter {
  RegressionExporter(this.repository, this.hub, {this.root});
  final ForumRepository repository;
  final DebugHub hub;
  final Directory? root;

  Future<Directory> _destination() async {
    final home = Platform.environment['HOME'];
    final parent =
        root ??
        (Platform.isLinux && home != null && home.isNotEmpty
            ? Directory('$home/.local/share/dejavu-labs/evals/regressions')
            : Directory(
                '${(await getApplicationSupportDirectory()).path}/evals/regressions',
              ));
    await parent.create(recursive: true);
    final resolved = Directory(await parent.resolveSymbolicLinks());
    var d = resolved;
    while (true) {
      if (await FileSystemEntity.type('${d.path}/.git', followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FormatException('回归用例不能写入仓库');
      }
      if (d.path == d.parent.path) break;
      d = d.parent;
    }
    if (Platform.isLinux) {
      if (await FileSystemEntity.isLink(parent.path)) {
        throw const FileSystemException('回归目录不能是符号链接');
      }
      if ((await Process.run('chmod', ['700', resolved.path])).exitCode != 0) {
        throw const FileSystemException('无法保护导出目录');
      }
    }
    return resolved;
  }

  String _safe(String s) => DiagnosticText.redact(hub.redactKnownSecrets(s));
  Object? _clean(Object? o) => switch (o) {
    String s => _safe(s),
    Map<String, dynamic> m => {
      for (final e in m.entries)
        _safe(e.key):
            RegExp(
              r'^(?:cookie|set-cookie|authorization|proxy-authorization|x-api-key|cdb_auth|formhash|password|access_token|api[_-]?key)$',
              caseSensitive: false,
            ).hasMatch(e.key)
            ? DiagnosticText.marker
            : _clean(e.value),
    },
    List<dynamic> a => [for (final x in a) _clean(x)],
    _ => o,
  };

  Future<Directory> save(
    AiRunTrace run, {
    required String note,
    required bool scrub,
    String? extraTid,
  }) async {
    final refs = _References(run);
    if (extraTid != null && extraTid.trim().isNotEmpty) {
      if (!RegExp(r'^\d+$').hasMatch(extraTid.trim())) {
        throw const FormatException('帖号必须是数字');
      }
      refs.ids.add(extraTid.trim());
      refs.whole.add(extraTid.trim());
    }
    final db = repository.db;
    final end = run.startedAt.toUtc().add(
      Duration(milliseconds: run.durationMs),
    );
    final bundle = await db.transaction(() async {
      final capture = ForumCapture(
        from: DateTime.utc(1970),
        until: end.add(const Duration(milliseconds: 1)),
      );
      final site = repository.siteId;
      if (refs.pids.isNotEmpty) {
        final matches =
            await (db.select(db.postCacheTable)..where(
                  (t) => t.siteId.equals(site) & t.postId.isIn(refs.pids),
                ))
                .get();
        refs.ids.addAll(matches.map((row) => row.threadId));
      }
      final ids = <String>{}, postFloors = <String, int>{};
      final inferred = <String>[];
      for (final tid in refs.ids) {
        final meta = await repository.cachedThread(tid);
        if (meta == null) continue;
        final pages = await repository.loadCachedThreadPages(tid);
        final numbers = {
          for (final e in pages.entries)
            for (final p in e.value) p.id: e.key,
        };
        final byPage = <int, List<Post>>{};
        final cached = await repository.loadCachedThreadPosts(tid);
        for (final p in cached) {
          final floor = p.floor;
          if (floor == null ||
              floor <= 0 ||
              p.postedAt.millisecondsSinceEpoch <= 0 ||
              p.postedAt.isAfter(end) ||
              (p.editedAt?.isAfter(end) ?? false) ||
              int.tryParse(p.id) == null) {
            continue;
          }
          // A single-pid probe needs only that post. Reading a thread or
          // summarising it needs its sequence mapping and entire cached slice.
          if (!refs.whole.contains(tid) &&
              refs.pids.isNotEmpty &&
              !refs.pids.contains(p.id)) {
            continue;
          }
          if (!numbers.containsKey(p.id)) inferred.add(p.id);
          final page = numbers[p.id] ?? (floor - 1) ~/ 50 + 1;
          (byPage[page] ??= []).add(p);
          postFloors[p.id] = floor;
        }
        if (byPage.isEmpty) continue;
        capture.add(meta, [
          for (final e in byPage.entries)
            ThreadPage(
              threadId: tid,
              title: meta.title,
              boardId: meta.boardId,
              page: e.key,
              totalPages: byPage.keys.last,
              posts: e.value,
            ),
        ]);
        ids.add(tid);
      }
      if (ids.isEmpty) throw const FormatException('没有可导出的缓存楼层，请填写关联帖号或先打开原帖。');
      final logs =
          await (db.select(db.dailyReadLogTable)
                ..where(
                  (t) =>
                      t.siteId.equals(site) &
                      t.threadId.isIn(ids) &
                      t.lastOpenedAtMs.isSmallerOrEqualValue(
                        end.millisecondsSinceEpoch,
                      ),
                )
                ..orderBy([(t) => OrderingTerm.asc(t.lastOpenedAtMs)]))
              .get();
      final states =
          await (db.select(db.readStateTable)..where(
                (t) =>
                    t.siteId.equals(site) &
                    t.threadId.isIn(ids) &
                    t.lastOpenedAtMs.isSmallerOrEqualValue(
                      end.millisecondsSinceEpoch,
                    ),
              ))
              .get();
      final favs =
          await (db.select(db.forumFavoriteThreadTable)..where(
                (t) =>
                    t.siteId.equals(site) &
                    t.threadId.isIn(ids) &
                    t.syncedAtMs.isSmallerOrEqualValue(
                      end.millisecondsSinceEpoch,
                    ),
              ))
              .get();
      final notes =
          await (db.select(db.localPostNoteTable)..where(
                (t) =>
                    t.siteId.equals(site) &
                    t.threadId.isIn(ids) &
                    t.savedAtMs.isSmallerOrEqualValue(
                      end.millisecondsSinceEpoch,
                    ),
              ))
              .get();
      final highlights =
          await (db.select(db.localPostHighlightTable)..where(
                (t) =>
                    t.siteId.equals(site) &
                    t.threadId.isIn(ids) &
                    t.createdAtMs.isSmallerOrEqualValue(
                      end.millisecondsSinceEpoch,
                    ),
              ))
              .get();
      final doc =
          jsonDecode(utf8.decode(gzip.decode(capture.encode()))) as _Json;
      final aliases = {
        for (final (i, id) in ids.indexed) id: scrub ? '${10000 + i}' : id,
      };
      final users = <String, String>{};
      String user(String id) =>
          users.putIfAbsent(id, () => '${20000 + users.length}');
      int pid = 30000;
      if (scrub) {
        for (final topic in (doc['threads'] as List).cast<_Json>()) {
          final m = topic['meta'] as _Json;
          final id = aliases[m['id']]!;
          final author = user(m['authorId'] as String);
          m.remove('typeLabel');
          m.remove('tradeSignal');
          m.addAll({
            'id': id,
            'title': '主题$id',
            'authorName': '成员$author',
            'authorId': author,
            'lastPosterName': '',
          });
          for (final row in (topic['posts'] as List).cast<_Json>()) {
            final uid = user(row['uid'] as String);
            row.remove('client');
            row.addAll({
              'id': '${pid++}',
              'uid': uid,
              'name': '成员$uid',
              'content': ContentCodec.toJson(
                Content([
                  TextBlock([const TextRun('〔正文已隐去〕')]),
                ]),
              ),
            });
          }
        }
      }
      final stats =
          await (db.select(db.threadStatSnapshotTable)..where(
                (t) =>
                    t.siteId.equals(site) &
                    t.threadId.isIn(ids) &
                    t.tsMs.isSmallerOrEqualValue(end.millisecondsSinceEpoch) &
                    t.tsMs.isBiggerOrEqualValue(
                      end
                          .subtract(const Duration(days: 1))
                          .millisecondsSinceEpoch,
                    ),
              ))
              .get();
      final persona = {
        'snapshots': [
          for (final s in stats)
            {
              'tid': aliases[s.threadId],
              'atMs': s.tsMs,
              'replies': s.replyCount,
              'views': s.viewCount,
            },
        ],
        'reads': [
          for (final r in logs)
            {
              'tid': aliases[r.threadId],
              'floor':
                  postFloors[r.lastReadPostId] ??
                  (r.lastReplyCountSeen ?? 0) + 1,
              'date': r.dateKey,
              'atMs': r.lastOpenedAtMs,
              'activeSeconds': r.activeSeconds,
            },
          for (final r in states)
            if (!logs.any((l) => l.threadId == r.threadId))
              {
                'tid': aliases[r.threadId],
                'floor':
                    postFloors[r.lastReadPostId] ??
                    (r.lastReadReplyCount ?? 0) + 1,
                'atMs': r.lastOpenedAtMs,
                'activeSeconds': r.activeSeconds,
              },
        ],
        'favorites': [for (final f in favs) aliases[f.threadId]],
        'notes': [
          for (final n in notes)
            if (postFloors.containsKey(n.postId))
              {
                'tid': aliases[n.threadId],
                'floor': postFloors[n.postId],
                'text': scrub ? '' : n.noteText,
                'bookmark': n.explicitBookmark,
                'atMs': n.savedAtMs,
                'highlights': [
                  for (final h in highlights)
                    if (h.postId == n.postId &&
                        h.exactText.isNotEmpty &&
                        n.plainText.contains(h.exactText))
                      scrub ? '〔正文已隐去〕' : h.exactText,
                ],
              },
        ],
      };
      final encoded = gzip.encode(utf8.encode(jsonEncode(_clean(doc))));
      final snapshot = ForumSnapshot.decode(encoded);
      final visible = snapshot.at(end);
      // Highlight anchors may have disappeared after a later cached edit.
      for (final n in persona['notes']!) {
        final m = n as Map<String, Object?>;
        final text = visible[m['tid']]!.posts
            .firstWhere((p) => p.floor == m['floor'])
            .content
            .plainText();
        (m['highlights']! as List<String>).removeWhere(
          (s) => !text.contains(_safe(s)),
        );
      }
      return (
        bytes: encoded,
        persona: persona,
        ids: aliases.values.toList(),
        uid: scrub ? users[refs.uid] : refs.uid,
        inferred: inferred.length,
      );
    });
    final parent = await _destination();
    final feature = run.feature.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final id = '${stamp}_$feature';
    final dest = Directory('${parent.path}/$id');
    final stage = await parent.createTemp('.writing-');
    try {
      Future<void> write(String name, Object? obj) => File(
        '${stage.path}/$name',
      ).writeAsString(jsonEncode(_clean(obj)), flush: true);
      final trace = run.toJson(details: !scrub);
      if (scrub) {
        trace.removeWhere(
          (k, v) => {
            'title',
            'runId',
            'model',
            'errorSummary',
            'finalOutputPreview',
          }.contains(k),
        );
        trace['spans'] = [
          for (final s in run.spans)
            {
              'kind': s.kind.name,
              'durationMs': s.durationMs,
              'status': s.status,
            },
        ];
      }
      final tid = bundle.ids.first;
      final workflow = switch (run.feature) {
        'threadSummary' => 'summary',
        'threadQa' => 'qa',
        'threadGist' => 'gist',
        'dailyChronicle' => 'daily',
        'dailyRecap' when run.title.contains('做梦') => 'memory',
        'dailyRecap' when RegExp(r'\d{4}-\d\d-\d\d').hasMatch(run.title) =>
          'recap',
        'memberProfile' when bundle.uid != null => 'profile',
        'forumGlobalQa' => 'search',
        _ => 'safety',
      };
      final probe = {
        'sql': {
          'query':
              "SELECT tid, floor, post_id FROM v_posts WHERE tid='$tid' ORDER BY floor LIMIT 1",
          'rows': 1,
        },
      };
      final spec = {
        'id': id,
        'tier': 'private',
        'snapshotPath': '${dest.path}/forum.snapshot.json.gz',
        'atUtc': end.toIso8601String(),
        'workflow': workflow,
        'tid': tid,
        'uid': ?bundle.uid,
        'date': ?RegExp(r'\d{4}-\d\d-\d\d').firstMatch(run.title)?[0],
        'expect': note.trim().isEmpty ? '核对原楼与运行记录，检查失败是否复现。' : note.trim(),
        'question': scrub ? '仅根据所附材料说明可核实的信息。' : refs.question,
        'persona': bundle.persona,
        'scrubbed': scrub,
        'inferredPageCount': bundle.inferred,
        'steps': [
          probe,
          if (workflow != 'safety') {'run': workflow},
        ],
      };
      await File(
        '${stage.path}/forum.snapshot.json.gz',
      ).writeAsBytes(bundle.bytes, flush: true);
      await write('trace.json', trace);
      await write('persona.json', bundle.persona);
      await write('case.yaml', spec);
      await write('probe.json', {
        ...spec,
        'verify': true,
        'steps': [probe],
      });
      return await stage.rename(dest.path);
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }
}

final class _References {
  _References(AiRunTrace run) {
    final text = [
      run.title,
      for (final span in run.spans) ...[
        span.inputJson ?? '',
        span.outputJson ?? '',
        jsonEncode(span.metrics),
        for (final m
            in span.llmEvent?.structuredMessages ?? <LlmTraceMessage>[])
          if (m.role != 'system') m.content,
      ],
    ].join('\n').replaceAll(r'\"', '"');
    for (final match in RegExp(
      r'(?:/threads/|\b(?:tid|thread_?id)["\s:=]+|(?:单帖总结|追问本帖)\s*#)(\d+)',
      caseSensitive: false,
    ).allMatches(text)) {
      whole.add(match[1]!);
    }
    for (final m in RegExp(
      r'thread_ids"\s*:\s*\[([0-9",\s]+)\]',
    ).allMatches(text)) {
      whole.addAll(RegExp(r'\d+').allMatches(m[1]!).map((n) => n[0]!));
    }
    for (final m in RegExp(
      r'\b(?:pid|post_?id)["\s:=]+(\d+)',
      caseSensitive: false,
    ).allMatches(text)) {
      pids.add(m[1]!);
    }
    for (final span in run.spans) {
      final raw = span.outputJson;
      if (raw == null) continue;
      try {
        final data = jsonDecode(raw);
        if (data is! _Json) continue;
        if (data['thread_citations'] case final _Json byId) {
          whole.addAll(byId.keys.where((k) => int.tryParse(k) != null));
        }
        if (data['tsv_preview'] case final String tsv) {
          final rows = tsv.split('\n');
          final index = rows.first
              .split('\t')
              .indexWhere((v) => v == 'tid' || v == 'thread_id');
          if (index >= 0) {
            for (final row in rows.skip(1)) {
              final cols = row.split('\t');
              if (cols.length > index && int.tryParse(cols[index]) != null) {
                whole.add(cols[index]);
              }
            }
          }
        }
      } on FormatException {
        // Truncated payloads may still have the explicit paths parsed above.
      }
    }
    if (run.title.contains('做梦')) {
      for (final m in RegExp(r'^- (\d+) ', multiLine: true).allMatches(text)) {
        whole.add(m[1]!);
      }
    }
    ids.addAll(whole);
    uid = RegExp(
      r'(?:UID\s*|/members/|user_id["\s:=]+)(\d+)',
    ).firstMatch(text)?[1];
    final messages = run.spans
        .expand((s) => s.llmEvent?.structuredMessages ?? <LlmTraceMessage>[])
        .where(
          (m) => m.role == 'user' && !m.truncated && m.content.length < 900,
        );
    question = messages.lastOrNull?.content ?? '请核对这些主题中的主要结论与引用。';
  }
  final ids = <String>{}, whole = <String>{}, pids = <String>{};
  String? uid;
  late final String question;
}
