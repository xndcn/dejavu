import 'package:ai_core/ai_core.dart';
import 'package:dejavu/features/ai_studio/forum_agent_context.dart';
import 'package:dejavu/features/ai_studio/forum_intelligence_source.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixtures.dart';
import 'remote.dart';
import 'snapshot.dart';

export 'fixtures.dart';
export 'remote.dart';
export 'snapshot.dart';

/// Start with all available evidence, only titles, or no cached data.
enum ForumSeed { baseline, titles, empty }

/// A non-default SQLite filesystem makes CURRENT_TIMESTAMP, unixepoch() and
/// datetime('now',...) share the forum clock, without rewriting user SQL.
final class _TimedMemory extends sql.BaseVirtualFileSystem {
  _TimedMemory(this.remote)
    : super(name: 'dejavu_eval_${identityHashCode(remote)}');
  final SimulatedRemote remote;
  final _files = sql.InMemoryFileSystem();

  @override
  DateTime xCurrentTime() => remote.clock();
  @override
  int xAccess(String path, int flags) => _files.xAccess(path, flags);
  @override
  void xDelete(String path, int syncDir) => _files.xDelete(path, syncDir);
  @override
  String xFullPathName(String path) => _files.xFullPathName(path);
  @override
  sql.XOpenResult xOpen(sql.Sqlite3Filename path, int flags) =>
      _files.xOpen(path, flags);
  @override
  void xSleep(Duration duration) => _files.xSleep(duration);
}

/// Trial boundary. Reuse within a conversation only. All I/O goes through the
/// actual repository and the simulated transport, never a client profile.
final class SimulatedForum {
  SimulatedForum._(this.remote, this.db, List<String>? visibleBoardIds) {
    final catalog = remote.catalog;
    repository = ForumRepository(
      adapter: remote,
      db: db,
      scheduler: _scheduler,
      clock: clock,
    );
    final intelligence = BoardIntelligence(catalog, [
      TradeIntelligence(TradeExtension(catalog)),
    ]);
    forum = ForumAgentContext(
      repository: repository,
      visibleBoardIds: visibleBoardIds == null
          ? null
          : List.unmodifiable(visibleBoardIds),
      profileStatsStore: ProfileStatsStore(db, catalog: catalog, clock: clock),
      intelligenceSource: ForumIntelligenceSource(
        repository,
        DriftSummaryStore(db),
        DriftHotRadarStore(db),
        () => intelligence,
      ),
    );
  }

  final SimulatedRemote remote;
  final DejavuDatabase db;
  late final ForumRepository repository;
  late final ForumAgentContext forum;
  final _scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
    maxRateLimitRetries: 0,
  );

  DateTime clock() => remote.clock();
  void advance(Duration duration) => remote.advance(duration);

  /// A new toolset creates a fresh citation table, /tmp and tool counters.
  DejavuVfsToolset tools({
    ForumVfsFocus focus = const ForumVfsFocus(),
    LlmCancelToken? cancelToken,
  }) => DejavuVfsToolset(
    forum: forum,
    citations: AiCitationCollector(),
    focus: focus,
    cancelToken: cancelToken ?? LlmCancelToken(),
    clock: clock,
  );

  /// Release native resources even if seed setup or the trial throws.
  static Future<T> run<T>(
    Future<T> Function(SimulatedForum world) body, {
    ForumSeed seed = ForumSeed.baseline,
    Set<String>? cachedThreadIds,
    required ForumSnapshot snapshot,
    DateTime? at,
    PersonaSeed persona = const PersonaSeed(),
    Map<String, UserProfile> profiles = const {},
    Duration latency = Duration.zero,
    List<String>? visibleBoardIds,
  }) async {
    final remote = SimulatedRemote(
      snapshot,
      at: at,
      profiles: profiles,
      latency: latency,
    );
    final fs = _TimedMemory(remote);
    sql.sqlite3.registerVirtualFileSystem(fs);
    try {
      final native = sql.sqlite3.openInMemory(vfs: fs.name);
      final db = DejavuDatabase(NativeDatabase.opened(native));
      final world = SimulatedForum._(remote, db, visibleBoardIds);
      try {
        if (seed != ForumSeed.empty) {
          await db.transaction(() => world._seed(seed, cachedThreadIds));
        }
        await db.transaction(() => persona.apply(db, remote));
        return await body(world);
      } finally {
        world._scheduler.close();
        await remote.close();
        await db.close();
      }
    } finally {
      sql.sqlite3.unregisterVirtualFileSystem(fs);
    }
  }

  Future<void> _seed(ForumSeed seed, Set<String>? cachedThreadIds) async {
    final start = clock().millisecondsSinceEpoch;
    for (final board in remote.catalog.boards) {
      if (!remote.topics.values.any((t) => t.summary.boardId == board.id)) {
        continue;
      }
      final first = await remote.fetchThreadList(board.id);
      await repository.commitThreadListPage(first);
      for (var page = 2; page <= first.totalPages; page++) {
        await repository.commitThreadListPage(
          await remote.fetchThreadList(board.id, page: page),
        );
      }
    }
    if (seed == ForumSeed.titles) return;
    // These are sparse excerpts, not proof that the user has read a page.
    // Keep the page cache cold so the repository can still request it.
    await db.batch((batch) {
      for (final topic in remote.topics.values) {
        if (cachedThreadIds != null &&
            !cachedThreadIds.contains(topic.summary.id)) {
          continue;
        }
        for (final p in topic.posts) {
          batch.insert(
            db.postCacheTable,
            PostCacheTableCompanion.insert(
              siteId: remote.siteId,
              threadId: topic.summary.id,
              postId: p.id,
              sortKey: p.sortKey,
              floor: Value(p.floor),
              authorId: p.authorId,
              authorName: p.authorName,
              postedAtMs: p.postedAt.millisecondsSinceEpoch,
              editedAtMs: Value(p.editedAt?.millisecondsSinceEpoch),
              clientTag: Value(p.clientTag),
              rawHtml: '',
              contentJson: ContentCodec.encode(p.content),
              plainText: Value(p.content.plainText()),
              parserVersion: 1,
              contentHash: p.contentHash,
              fetchedAtMs: start,
            ),
          );
        }
      }
    });
  }
}
