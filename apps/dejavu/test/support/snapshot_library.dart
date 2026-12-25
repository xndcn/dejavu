import 'package:dejavu/core/debug/forum_snapshot/snapshot.dart';
import 'package:drift/drift.dart' show Value;
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

/// Stores every floor of [forum] as if the reader had opened all of it.
Future<void> cacheSnapshot(DejavuDatabase db, ForumSnapshot forum) =>
    db.batch((batch) {
      final latest = <String, Post>{};
      for (final topic in forum.at(forum.lastInstant).values) {
        final summary = topic.summary;
        batch.insert(
          db.threadMetaTable,
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: summary.id,
            boardId: summary.boardId,
            title: summary.title,
            authorName: summary.authorName,
            authorId: summary.authorId,
            createdDateMs: summary.createdDate.millisecondsSinceEpoch,
            lastPostAtMs: summary.lastPostAt.millisecondsSinceEpoch,
            lastPosterName: summary.lastPosterName,
            replyCount: Value(summary.replyCount),
            fetchedAtMs: 1,
          ),
        );
        for (final post in topic.posts) {
          if (latest.containsKey(post.id)) continue;
          latest[post.id] = post;
          batch.insert(
            db.postCacheTable,
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              postId: post.id,
              threadId: summary.id,
              sortKey: post.sortKey,
              floor: Value(post.floor),
              authorName: post.authorName,
              authorId: post.authorId,
              postedAtMs: post.postedAt.millisecondsSinceEpoch,
              rawHtml: '',
              contentJson: ContentCodec.encode(post.content),
              plainText: Value(post.content.plainText()),
              parserVersion: 1,
              contentHash: post.id,
              fetchedAtMs: 1,
            ),
          );
        }
      }
    });
