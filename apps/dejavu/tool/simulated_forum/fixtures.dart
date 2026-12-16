import 'dart:convert';
import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import 'remote.dart';

typedef FixtureData = Map<String, dynamic>;

/// Declarative, transaction-scoped reader state. Resolve IDs only against
/// the clock projection, never use the final snapshot as a shortcut.
final class PersonaSeed {
  const PersonaSeed([this.data = const {}]);
  final FixtureData data;
  FixtureData toJson() => data;

  Future<void> apply(DejavuDatabase db, SimulatedRemote remote) async {
    final site = remote.siteId;
    final now = remote.clock().millisecondsSinceEpoch;
    List<FixtureData> rows(String name) =>
        (data[name] as List? ?? []).cast<FixtureData>();
    int time(FixtureData r) {
      final t = r['atMs'] as int? ?? now;
      if (t > now) throw const FormatException('Future persona event');
      return t;
    }

    final stats = ProfileStatsStore(
      db,
      catalog: remote.catalog,
      clock: remote.clock,
    );
    for (final profile in remote.profiles.values) {
      await stats.saveCachedProfile(site, profile);
    }
    for (final r in rows('reads')) {
      final t = remote.topics[r['tid']]!;
      final tid = t.summary.id;
      final day = r['date'] as String?;
      final when = day == null || r['atMs'] != null
          ? time(r)
          : DateTime.parse(
              '${day}T23:59:59+08:00',
            ).millisecondsSinceEpoch.clamp(0, now);
      final floor = r['floor'] as int? ?? t.posts.last.floor!;
      final p = t.posts.where((p) => p.floor == floor).firstOrNull;
      final origin = ReadOrigin.fromWire(r['origin'] as String?);
      final evidence = r['fullSeconds'] == null
          ? ''
          : jsonEncode(r['fullSeconds']);
      final seconds = r['activeSeconds'] as int? ?? 0;
      final date =
          r['date'] as String? ??
          DateTime.fromMillisecondsSinceEpoch(
            when,
          ).toIso8601String().split('T').first;
      await db
          .into(db.readStateTable)
          .insertOnConflictUpdate(
            ReadStateTableCompanion.insert(
              siteId: site,
              threadId: tid,
              lastOpenedAtMs: when,
              lastReadReplyCount: Value(floor - 1),
              lastReadPostId: Value(p?.id),
              lastReadSortKey: Value(p?.sortKey),
              activeSeconds: Value(seconds),
              origin: Value(origin.wire),
              fullSeconds: Value(evidence),
            ),
          );
      await db
          .into(db.dailyReadLogTable)
          .insertOnConflictUpdate(
            DailyReadLogTableCompanion.insert(
              siteId: site,
              threadId: tid,
              dateKey: date,
              firstOpenedAtMs: when,
              lastOpenedAtMs: when,
              lastReplyCountSeen: Value(floor - 1),
              lastReadPostId: Value(p?.id),
              activeSeconds: Value(seconds),
              origin: Value(origin.wire),
              fullSeconds: Value(evidence),
            ),
          );
    }
    for (final id in data['favorites'] as List? ?? []) {
      final t = remote.topics[id]!.summary;
      await db
          .into(db.forumFavoriteThreadTable)
          .insert(
            ForumFavoriteThreadTableCompanion.insert(
              siteId: site,
              threadId: t.id,
              title: t.title,
              boardId: t.boardId,
              boardName: remote.catalog.label(t.boardId),
              replyCount: Value(t.replyCount),
              syncedAtMs: now,
            ),
          );
    }
    for (final r in rows('notes')) {
      final t = remote.topics[r['tid']]!;
      final m = t.summary;
      final p = t.posts.firstWhere((p) => p.floor == r['floor']);
      final stamp = time(r);
      await db
          .into(db.localPostNoteTable)
          .insert(
            LocalPostNoteTableCompanion.insert(
              siteId: site,
              threadId: m.id,
              postId: p.id,
              floor: Value(p.floor),
              boardId: m.boardId,
              boardName: remote.catalog.label(m.boardId),
              threadTitle: m.title,
              authorId: p.authorId,
              authorName: p.authorName,
              postedAtMs: p.postedAt.millisecondsSinceEpoch,
              savedAtMs: stamp,
              updatedAtMs: stamp,
              contentJson: ContentCodec.encode(p.content),
              contentHash: p.contentHash,
              plainText: p.content.plainText(),
              noteText: Value(r['text'] as String? ?? ''),
              explicitBookmark: Value(r['bookmark'] as bool? ?? true),
            ),
          );
      for (final (i, h)
          in (r['highlights'] as List? ?? []).cast<String>().indexed) {
        final start = p.content.plainText().indexOf(h);
        if (start < 0 || h.isEmpty) {
          throw const FormatException('Missing highlight');
        }
        await db
            .into(db.localPostHighlightTable)
            .insert(
              LocalPostHighlightTableCompanion.insert(
                id: '${p.id}-$i',
                siteId: site,
                threadId: m.id,
                postId: p.id,
                color: 'vermilion',
                blockIndex: 0,
                startOffset: start,
                endOffset: start + h.length,
                exactText: h,
                createdAtMs: stamp,
                updatedAtMs: stamp,
              ),
            );
      }
    }
    for (final r in rows('snapshots')) {
      final m = remote.topics[r['tid']]!.summary;
      await db
          .into(db.threadStatSnapshotTable)
          .insertOnConflictUpdate(
            ThreadStatSnapshotTableCompanion.insert(
              siteId: site,
              threadId: m.id,
              tsMs: time(r),
              replyCount: r['replies'] as int,
              viewCount: r['views'] as int? ?? 0,
            ),
          );
    }
    final store = DriftLivingArtifactStore(db);
    for (final r in rows('dailies')) {
      final date = r['date'] as String;
      final board = r['boardId'] as String?;
      await store.save(
        LivingArtifact(
          siteId: site,
          id: LivingArtifact.dailyId(date, boardId: board),
          dateKey: date,
          kind: LivingArtifactKind.daily,
          title: date,
          boardScope: board == null
              ? const BoardScope.all()
              : BoardScope.only([board]),
          payload: LivingArtifactPayload.fromJson(r['payload'] as FixtureData),
          createdAtMs: time(r),
          updatedAtMs: time(r),
        ),
      );
    }
    if (data['memory'] case final FixtureData memory) {
      await store.save(
        LivingArtifact(
          siteId: site,
          id: 'reader_memory:profile',
          kind: LivingArtifactKind.readerMemory,
          title: '阅读记忆',
          payload: LivingArtifactPayload(
            readerMemory: ReaderMemoryProfile.fromJson(memory),
          ),
          createdAtMs: now,
          updatedAtMs: now,
        ),
      );
    }
  }
}

final class SyntheticImageFixture {
  SyntheticImageFixture(this.name) {
    if (!const {'spec', 'quote', 'error', 'injection'}.contains(name)) {
      throw const FormatException('Unknown synthetic image');
    }
  }
  final String name;
  String get url => 'https://offline.invalid/$name.png';
  String toJson() => name;
}

final class FixtureImageLoader implements AiImageLoader {
  FixtureImageLoader(this.directory, Iterable<SyntheticImageFixture> fixtures)
    : _files = {for (final f in fixtures) f.url: f.name};
  final Directory directory;
  final Map<String, String> _files;
  @override
  bool isCached(ImageBlock image) => _files.containsKey(image.url);
  @override
  Future<LlmImageAttachment> load(
    AiImageTarget target, {
    required LlmImageDetail detail,
    required LlmCancelToken cancelToken,
  }) async {
    cancelToken.check();
    final name = _files[target.image.url];
    if (name == null) throw const FormatException('Unauthorized image');
    final bytes = await File('${directory.path}/$name.png').readAsBytes();
    cancelToken.check();
    return LlmImageAttachment(
      mimeType: 'image/png',
      base64Data: base64Encode(bytes),
      width: 960,
      height: 480,
      detail: detail,
    );
  }
}
