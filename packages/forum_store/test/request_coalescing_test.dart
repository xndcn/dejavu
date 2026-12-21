import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart' show LlmCancelToken;
import 'package:drift/drift.dart'
    show QueryInterceptor, QueryExecutor, ApplyInterceptor, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:forum_store/src/single_flight.dart';
import 'package:test/test.dart';

class _GatedAdapter
    implements SearchForumAdapter, UserProfileAdapter, ForumAdapter {
  final List<({PageLocator at, String priority})> calls = [];
  final List<Completer<ThreadPage>> pending = [];
  final List<ForumCancellation?> cancellations = [];

  /// When set, requests resolve immediately with this builder.
  ThreadPage Function(String threadId, PageLocator at)? immediate;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) {
    listCalls.add(
      timeQuery == null
          ? 'list:$boardId:$page'
          : 'window:$boardId:${timeQuery.filterSeconds}',
    );
    return listGate.future;
  }

  final List<String> listCalls = [];
  Completer<ThreadListPage> listGate = Completer<ThreadListPage>();
  int searchCalls = 0;
  int locateCalls = 0;
  int profileCalls = 0;
  Completer<UserProfile> profileGate = Completer<UserProfile>();

  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    searchCalls++;
    return ForumSearchPage(items: const [], totalCount: searchCalls);
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async {
    locateCalls++;
    return postId == 'gone' ? null : (threadId: 't$postId', page: 2);
  }

  @override
  Future<UserProfile> fetchUserProfile(String userId) {
    profileCalls++;
    return profileGate.future;
  }

  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
    ForumCancellation? cancellation,
  }) {
    memberCalls++;
    return memberGate.future;
  }

  int memberCalls = 0;
  Completer<UserThreadsPage> memberGate = Completer<UserThreadsPage>();

  @override
  Uri userProfileWebUri(String userId) => Uri.parse('https://x/$userId');

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) {
    calls.add((at: at, priority: ForumRequestContext.priority));
    cancellations.add(cancellation);
    final build = immediate;
    if (build != null) return Future.value(build(threadId, at));
    final completer = Completer<ThreadPage>();
    pending.add(completer);
    cancellation?.addListener(() {
      if (!completer.isCompleted) {
        completer.completeError(const RequestCancelledException('aborted'));
      }
    });
    return completer.future;
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _EntryAdapter extends _GatedAdapter implements EntryForumAdapter {
  final restores = <String>[];
  final gate = Completer<RestoredEntry?>();

  @override
  Future<RestoredEntry> loginWithPage(
    LoginRequest request,
    String boardId,
  ) async => (await restoreSessionWithPage(boardId))!;

  @override
  Future<RestoredEntry?> restoreSessionWithPage(String boardId) {
    restores.add(boardId);
    return gate.future;
  }
}

class _Reads extends QueryInterceptor {
  final statements = <String>[];
  bool failNextSnapshot = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    statements.add(statement);
    if (failNextSnapshot && statement.contains('board_list_page_cache')) {
      failNextSnapshot = false;
      throw const FormatException('Unreadable snapshot');
    }
    return executor.runSelect(statement, args);
  }
}

Post _post(int pid, String text) => Post(
  id: '$pid',
  sortKey: pid,
  floor: pid,
  authorName: 'a$pid',
  authorId: '$pid',
  postedAt: DateTime.utc(2026, 12, 1),
  content: Content(<Block>[
    TextBlock(<Inline>[TextRun(text)]),
  ]),
  rawHtml: '<p>$text</p>',
  contentHash: 'h_${pid}_$text',
);

ThreadPage _page(int page, String text, {int totalPages = 3}) => ThreadPage(
  threadId: 't',
  title: 'T',
  page: page,
  totalPages: totalPages,
  posts: [for (var i = 1; i <= 3; i++) _post((page - 1) * 3 + i, text)],
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('reopening the database probes each repaired table once', () async {
    final dir = await Directory.systemTemp.createTemp('dejavu_schema_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    final first = DejavuDatabase(NativeDatabase(file));
    await first.customSelect('SELECT 1').get();
    await first.close();
    // Drift uses a separate executor for migrations. Capture native SQL there.
    final statements = <String>[];
    final previous = driftRuntimeOptions.debugPrint;
    addTearDown(() => driftRuntimeOptions.debugPrint = previous);
    driftRuntimeOptions.debugPrint = statements.add;
    final reopened = DejavuDatabase(NativeDatabase(file, logStatements: true));
    addTearDown(reopened.close);
    await reopened.customSelect('SELECT 1').get();
    for (final table in ['post_cache', 'read_state', 'daily_read_log']) {
      expect(
        statements.where((sql) => sql.contains('PRAGMA table_info($table)')),
        hasLength(1),
      );
    }
  });

  group('login to feed', () {
    late _EntryAdapter adapter;
    late ForumRepository repo;
    late _Reads reads;
    late DateTime clock;
    final now = DateTime.utc(2026, 12, 16);
    final session = Session(
      siteId: '4d4y',
      userId: '42',
      username: 'u',
      restoredAt: now,
    );
    ThreadListPage page(String id, {String board = '2'}) => ThreadListPage(
      boardId: board,
      page: 1,
      totalPages: 1,
      threads: [
        ThreadSummary(
          id: id,
          boardId: board,
          title: id,
          authorName: 'A',
          authorId: '1',
          createdDate: now,
          replyCount: 0,
          viewCount: 1,
          lastPostAt: now,
          lastPosterName: 'A',
        ),
      ],
    );

    setUp(() {
      reads = _Reads();
      adapter = _EntryAdapter();
      final db = DejavuDatabase(NativeDatabase.memory().interceptWith(reads));
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      clock = now;
      repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        clock: () => clock,
      );
      addTearDown(db.close);
      addTearDown(scheduler.close);
    });

    test(
      'warm start reads the frozen page once before network, buffers new rows',
      () async {
        await repo.commitThreadListPage(page('old'));
        reads.statements.clear();
        final entry = repo.openEntry('2');
        expect(await entry.cachedBoard, '2');
        final stream = StreamIterator(
          repo.watchThreadList(
            '2',
            entry: entry,
            deferRevalidationCommit: true,
          ),
        );
        expect(await stream.moveNext(), isTrue);
        expect(stream.current, same(entry.readyPage('2')));
        expect(stream.current.threads.single.id, 'old');
        expect(adapter.gate.isCompleted, isFalse);
        adapter.gate.complete((session: session, page: page('new')));
        expect(await stream.moveNext(), isTrue);
        expect(stream.current.threads.single.id, 'new');
        expect(await stream.moveNext(), isFalse);
        expect(adapter.restores, ['2']);
        expect(adapter.listCalls, isEmpty);
        expect(
          reads.statements.where(
            (sql) => sql.contains('board_list_page_cache'),
          ),
          hasLength(1),
        );
        expect(
          reads.statements.where((sql) => sql.contains('thread_meta')),
          isEmpty,
        );
        expect(
          (await repo.watchThreadList('2').first).threads.single.id,
          'old',
        );
        expect((await repo.cachedThread('new'))!.id, 'new');
      },
    );

    test(
      'cold start consumes a completed response once, force gets a new one',
      () async {
        final entry = repo.openEntry('2');
        adapter.gate.complete((session: session, page: page('new')));
        expect(await entry.session, session);
        final rows = await repo.watchThreadList('2', entry: entry).toList();
        expect(rows.single.threads.single.id, 'new');
        expect(adapter.listCalls, isEmpty);
        adapter.listGate.complete(page('forced'));
        final next = await repo
            .watchThreadList('2', entry: entry, force: true)
            .toList();
        expect(next.last.threads.single.id, 'forced');
        expect(adapter.listCalls, ['list:2:1']);
      },
    );

    test('a failed disk read does not discard a valid landing page', () async {
      await repo.commitThreadListPage(page('old'));
      reads.failNextSnapshot = true;
      final entry = repo.openEntry('2');
      adapter.gate.complete((session: session, page: page('new')));
      expect(await entry.cachedBoard, isNull);
      final rows = await repo.watchThreadList('2', entry: entry).toList();
      expect(rows.single.threads.single.id, 'new');
      expect(adapter.restores, ['2']);
      expect(adapter.listCalls, isEmpty);
    });

    test('a misplaced snapshot cannot select a hidden board', () async {
      await repo.commitThreadListPage(page('visible'));
      await repo.db.customStatement(
        '''UPDATE board_list_page_cache SET result_json =
           replace(result_json, '"boardId":"2"', '"boardId":"6"')''',
      );
      final entry = repo.openEntry('2', allowedRootIds: {'2'});
      adapter.gate.complete((session: session, page: page('new')));
      expect(await entry.cachedBoard, '2');
      expect(entry.readyPage('2')!.threads.single.boardId, '2');
    });

    test('manual login hands the landing page to the selected board', () async {
      adapter.gate.complete((
        session: session,
        page: page('manual', board: '6'),
      ));
      final result = await repo.login(
        const LoginRequest(username: 'u', password: 'p'),
        '6',
      );
      final rows = await repo
          .watchThreadList('6', entry: result.entry)
          .toList();
      expect(rows.single.threads.single.id, 'manual');
      expect(adapter.restores, ['6']);
      expect(adapter.listCalls, isEmpty);
    });

    test('a mismatched response cannot seed a different board', () async {
      final entry = repo.openEntry('2');
      adapter.gate.complete((
        session: session,
        page: page('wrong', board: '6'),
      ));
      adapter.listGate.complete(page('right'));
      final rows = await repo.watchThreadList('2', entry: entry).toList();
      expect(rows.single.threads.single.id, 'right');
      expect(adapter.listCalls, ['list:2:1']);
      expect(await repo.cachedThread('wrong'), isNull);
    });

    test(
      'offline startup keeps cache without a second failed request',
      () async {
        await repo.commitThreadListPage(page('cached'));
        final entry = repo.openEntry('2');
        final failure = expectLater(
          entry.session,
          throwsA(isA<NetworkException>()),
        );
        adapter.gate.completeError(const NetworkException('offline'));
        await failure;
        await expectLater(
          repo.watchThreadList('2', entry: entry),
          emitsInOrder([
            isA<ThreadListPage>(),
            emitsError(isA<NetworkException>()),
          ]),
        );
        expect(adapter.listCalls, isEmpty);
      },
    );

    test(
      'different visible fallback board keeps its own revalidation',
      () async {
        await repo.commitThreadListPage(page('fallback', board: '6'));
        // The catalog already provides navigation for this fresh page.
        expect(await repo.watchThreadList('6').toList(), hasLength(1));
        expect(adapter.listCalls, isEmpty);
        clock = now.add(const Duration(minutes: 2));
        final entry = repo.openEntry('2', allowedRootIds: {'2', '6'});
        expect(await entry.cachedBoard, '6');
        adapter.gate.complete((session: session, page: page('wrong')));
        adapter.listGate.complete(page('right', board: '6'));
        final rows = await repo.watchThreadList('6', entry: entry).toList();
        expect(rows.map((p) => p.threads.single.id), ['fallback', 'right']);
        expect(adapter.listCalls, ['list:6:1']);
      },
    );
  });

  group('SingleFlight', () {
    test('shares one execution and survives one caller leaving', () async {
      final flights = SingleFlight<String, int>();
      var runs = 0;
      final gate = Completer<int>();
      ForumCancellation? shared;
      Future<int> work(FlightContext context) {
        runs++;
        shared = context.cancellation;
        return gate.future;
      }

      final leaving = LlmCancelToken();
      final a = flights.run('k', work, cancellation: leaving);
      final b = flights.run('k', work);
      expect(runs, 1);
      leaving.cancel();
      await expectLater(a, throwsA(isA<RequestCancelledException>()));
      expect(shared!.isCancelled, isFalse);
      gate.complete(7);
      expect(await b, 7);
      expect(flights.isInFlight('k'), isFalse);
    });

    test('cancels shared work when the last caller leaves', () async {
      final flights = SingleFlight<String, int>();
      final gate = Completer<int>();
      late ForumCancellation shared;
      final one = LlmCancelToken();
      final two = LlmCancelToken();
      Future<int> work(FlightContext context) {
        shared = context.cancellation;
        return gate.future;
      }

      final a = flights.run('k', work, cancellation: one);
      final b = flights.run('k', work, cancellation: two);
      one.cancel();
      await expectLater(a, throwsA(isA<RequestCancelledException>()));
      expect(shared.isCancelled, isFalse);
      two.cancel();
      await expectLater(b, throwsA(isA<RequestCancelledException>()));
      expect(shared.isCancelled, isTrue);
      // A later caller starts a new flight instead of joining a dead one.
      expect(flights.isInFlight('k'), isFalse);
      gate.complete(1);
    });

    test('queued cancellation only releases callers before dispatch', () async {
      final flights = SingleFlight<String, int>();
      final gate = Completer<int>();
      late FlightContext ctx;
      final scope = LlmCancelToken();
      final a = flights.run(
        'k',
        (context) {
          ctx = context;
          return gate.future;
        },
        queuedCancellation: scope,
        priority: RequestPriority.prefetch,
      );
      ctx.markDispatched();
      scope.cancel();
      gate.complete(3);
      expect(await a, 3);
    });

    test('a fresh-required caller never joins a dispatched flight', () async {
      final flights = SingleFlight<String, int>();
      var runs = 0;
      final contexts = <FlightContext>[];
      final gates = <Completer<int>>[];
      Future<int> work(FlightContext context) {
        runs++;
        contexts.add(context);
        final gate = Completer<int>();
        gates.add(gate);
        return gate.future;
      }

      final queued = flights.run('k', work);
      // Not dispatched yet: the request will be sent after this caller asked.
      final joined = flights.run('k', work, joinDispatched: false);
      expect(runs, 1);
      contexts.single.markDispatched();
      final fresh = flights.run('k', work, joinDispatched: false);
      expect(runs, 2);
      gates[0].complete(1);
      gates[1].complete(2);
      expect(await queued, 1);
      expect(await joined, 1);
      expect(await fresh, 2);
    });

    test('a user caller promotes the shared request', () {
      final flights = SingleFlight<String, int>();
      late FlightContext ctx;
      final gate = Completer<int>();
      unawaited(
        flights.run('k', (context) {
          ctx = context;
          return gate.future;
        }, priority: RequestPriority.prefetch),
      );
      expect(ctx.promotion.isRequested, isFalse);
      unawaited(flights.run('k', (_) => gate.future));
      expect(ctx.promotion.isRequested, isTrue);
      gate.complete(0);
    });

    test('a synchronous failure reaches every caller', () async {
      final flights = SingleFlight<String, int>();
      await expectLater(
        flights.run('k', (_) => throw StateError('boom')),
        throwsStateError,
      );
      expect(flights.length, 0);
    });
  });

  group('RequestScheduler promotion and scope signal', () {
    test(
      'promotion moves a queued prefetch ahead of other prefetches',
      () async {
        final scheduler = RequestScheduler(
          maxConcurrent: 1,
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        addTearDown(scheduler.close);
        final order = <String>[];
        final gate = Completer<void>();
        final first = scheduler.schedule(() async {
          await gate.future;
          order.add('first');
        });
        final p1 = scheduler.schedule(() async {
          order.add('p1:${ForumRequestContext.priority}');
        }, priority: RequestPriority.prefetch);
        final promotion = RequestPromotion();
        final p2 = scheduler.schedule(
          () async => order.add('p2:${ForumRequestContext.priority}'),
          priority: RequestPriority.prefetch,
          promotion: promotion,
        );
        expect(scheduler.snapshot.prefetchQueueLength, 2);
        promotion.promote();
        expect(scheduler.snapshot.userQueueLength, 1);
        expect(scheduler.snapshot.prefetchQueueLength, 1);
        gate.complete();
        await Future.wait([first, p1, p2]);
        expect(order, ['first', 'p2:user', 'p1:prefetch']);
      },
    );

    test('a pre-requested promotion queues as user work', () async {
      final scheduler = RequestScheduler(
        maxConcurrent: 1,
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      final promotion = RequestPromotion()..promote();
      final priority = await scheduler.schedule(
        () async => ForumRequestContext.priority,
        priority: RequestPriority.prefetch,
        promotion: promotion,
      );
      expect(priority, 'user');
    });

    test('scope signal fires once on cancelScope and can detach', () async {
      final scheduler = RequestScheduler();
      addTearDown(scheduler.close);
      final signal = scheduler.scopeSignal('s');
      var fired = 0;
      final detach = signal.addListener(() => fired++);
      final other = scheduler.scopeSignal('s');
      var otherFired = 0;
      other.addListener(() => otherFired++)();
      scheduler.cancelScope('x');
      expect(fired, 0);
      scheduler.cancelScope('s');
      scheduler.cancelScope('s');
      expect(fired, 1);
      expect(otherFired, 0);
      expect(signal.isCancelled, isTrue);
      detach();
      var late = 0;
      signal.addListener(() => late++);
      await _settle();
      expect(late, 1);
    });
  });

  group('ForumRepository thread page single flight', () {
    late DejavuDatabase db;
    late _GatedAdapter adapter;
    late RequestScheduler scheduler;
    late ForumRepository repo;
    late DateTime now;

    setUp(() {
      db = DejavuDatabase(NativeDatabase.memory());
      adapter = _GatedAdapter();
      scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      now = DateTime.utc(2026, 12, 16, 12);
      repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        clock: () => now,
      );
    });

    tearDown(() async {
      scheduler.close();
      await db.close();
    });

    test('reader request joins and promotes an in-flight prefetch', () async {
      final blocker = RequestScheduler(
        maxConcurrent: 1,
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(blocker.close);
      final serial = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: blocker,
        clock: () => now,
      );
      // Occupy the only slot so the prefetch waits in the queue.
      final hold = serial.refreshThreadPage('other', const PageNumber(1));
      await _settle();
      final prefetch = Prefetcher(
        serial,
      ).prefetchThreadPage('t', const PageNumber(2), scope: 'feed');
      await _settle();
      await _settle();
      expect(blocker.snapshot.prefetchQueueLength, 1);
      expect(serial.isThreadPageInFlight('t', const PageNumber(2)), isTrue);
      final user = serial.refreshThreadPage(
        't',
        const PageNumber(2),
        scope: 'thread:t',
      );
      expect(blocker.snapshot.userQueueLength, 1);
      // The feed leaving does not strand the reader on a shared request.
      blocker.cancelScope('feed');
      await _settle();
      adapter.pending.single.complete(_page(1, 'x'));
      await hold;
      await _settle();
      await _settle();
      expect(adapter.calls.map((c) => c.priority), ['user', 'user']);
      adapter.pending.last.complete(_page(2, 'body'));
      expect((await user).page, 2);
      await prefetch;
      expect(adapter.calls, hasLength(2));
    });

    test('concurrent callers share one request and one write', () async {
      final a = repo.refreshThreadPage('t', const PageNumber(2));
      final b = repo.refreshThreadPage(
        't',
        const PageNumber(2),
        priority: RequestPriority.prefetch,
      );
      await _settle();
      await _settle();
      expect(adapter.calls, hasLength(1));
      adapter.pending.single.complete(_page(2, 'body'));
      final pages = await Future.wait([a, b]);
      expect(identical(pages[0], pages[1]), isTrue);
      expect(repo.isThreadPageInFlight('t', const PageNumber(2)), isFalse);
    });

    test('one caller cancelling keeps the request for the others', () async {
      final cancel = LlmCancelToken();
      final a = repo.refreshThreadPage(
        't',
        const PageNumber(1),
        cancellation: cancel,
      );
      final b = repo.refreshThreadPage('t', const PageNumber(1));
      await _settle();
      await _settle();
      cancel.cancel();
      await expectLater(a, throwsA(isA<RequestCancelledException>()));
      expect(adapter.cancellations.single!.isCancelled, isFalse);
      adapter.pending.single.complete(_page(1, 'one'));
      expect((await b).posts, hasLength(3));
    });

    test('the request aborts once every caller has cancelled', () async {
      final cancel = LlmCancelToken();
      final a = repo.refreshThreadPage(
        't',
        const PageNumber(1),
        cancellation: cancel,
      );
      await _settle();
      await _settle();
      cancel.cancel();
      await expectLater(a, throwsA(isA<RequestCancelledException>()));
      expect(adapter.cancellations.single!.isCancelled, isTrue);
      expect(repo.isThreadPageInFlight('t', const PageNumber(1)), isFalse);
    });

    test(
      'forced refresh never reuses a dispatched request and keeps the newer write',
      () async {
        final older = repo.refreshThreadPage('t', const PageNumber(3));
        await _settle();
        await _settle();
        final pages = repo
            .watchThreadPage('t', const PageNumber(3), force: true)
            .toList();
        await _settle();
        await _settle();
        await _settle();
        expect(adapter.calls, hasLength(2));
        adapter.pending[1].complete(_page(3, 'new'));
        final fresh = await pages;
        expect(
          fresh.last.posts.first.content,
          _page(3, 'new').posts.first.content,
        );
        // The superseded response arrives late and must not regress the cache.
        adapter.pending[0].complete(_page(3, 'old'));
        expect((await older).posts.first.contentHash, 'h_7_new');
        final cached = await repo
            .watchThreadPage('t', const PageNumber(3))
            .first;
        expect(cached.posts.first.contentHash, 'h_7_new');
      },
    );

    test('board list fetches coalesce but keep each write policy', () async {
      final feed = repo.refreshThreadList('2');
      final latestCheck = repo.refreshThreadList(
        '2',
        priority: RequestPriority.prefetch,
        updateListCache: false,
      );
      final window = repo.fetchThreadsInTimeWindow('2', filterSeconds: 3600);
      final windowAgain = repo.fetchThreadsInTimeWindow(
        '2',
        filterSeconds: 3600,
      );
      await _settle();
      await _settle();
      expect(adapter.listCalls, ['list:2:1', 'window:2:3600']);
      adapter.listGate.complete(
        ThreadListPage(boardId: '2', page: 1, totalPages: 1, threads: []),
      );
      await Future.wait([feed, latestCheck, window, windowAgain]);
      // A forced reload never reuses a request already on the wire.
      adapter.listGate = Completer<ThreadListPage>();
      final queued = repo.watchThreadList('2', force: true).drain<void>();
      await _settle();
      await _settle();
      final forced = repo.watchThreadList('2', force: true).drain<void>();
      await _settle();
      await _settle();
      expect(adapter.listCalls, hasLength(4));
      adapter.listGate.complete(
        ThreadListPage(boardId: '2', page: 1, totalPages: 1, threads: []),
      );
      await Future.wait([queued, forced]);
    });

    test(
      'a waiting reader promotes queued pagination without a new request',
      () async {
        final serial = RequestScheduler(
          maxConcurrent: 1,
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        addTearDown(serial.close);
        final paced = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: serial,
          clock: () => now,
        );
        final hold = paced.refreshThreadPage('busy', const PageNumber(1));
        final gistLike = paced.refreshThreadPage(
          'other',
          const PageNumber(1),
          priority: RequestPriority.prefetch,
        );
        final nextPage = paced.refreshThreadList(
          '2',
          page: 2,
          priority: RequestPriority.prefetch,
        );
        await _settle();
        expect(serial.snapshot.prefetchQueueLength, 2);
        expect(paced.promoteThreadListRequest('2', page: 3), isFalse);
        expect(paced.promoteThreadListRequest('2', page: 2), isTrue);
        expect(serial.snapshot.userQueueLength, 1);
        adapter.pending.first.complete(_page(1, 'busy'));
        await hold;
        await _settle();
        await _settle();
        // Page 2 of the list now runs before the earlier background page.
        expect(adapter.listCalls, ['list:2:2']);
        expect(adapter.calls, hasLength(1));
        adapter.listGate.complete(
          ThreadListPage(boardId: '2', page: 2, totalPages: 3, threads: []),
        );
        await nextPage;
        await _settle();
        await _settle();
        adapter.pending.last.complete(_page(1, 'later'));
        await gistLike;
        expect(adapter.listCalls, hasLength(1));
      },
    );

    test('member topic pages are shared; a restart asks again', () async {
      UserThreadsPage page() => UserThreadsPage(
        userId: '9',
        page: 1,
        totalPages: 1,
        totalCount: 0,
        items: const [],
      );
      final feed = repo.refreshMemberTopics('9', page: 1);
      final agent = repo.refreshMemberTopics('9', page: 1);
      await _settle();
      await _settle();
      expect(adapter.memberCalls, 1);
      adapter.memberGate.complete(page());
      await Future.wait([feed, agent]);
      adapter.memberGate = Completer<UserThreadsPage>();
      final queued = repo.refreshMemberTopics('9', page: 1);
      await _settle();
      await _settle();
      final restart = repo.refreshMemberTopics('9', page: 1, restart: true);
      await _settle();
      await _settle();
      expect(adapter.memberCalls, 3);
      adapter.memberGate.complete(page());
      await Future.wait([queued, restart]);
    });

    test('remote search reuses a recent identical query', () async {
      const query = ForumSearchQuery(keyword: ' 相机 ');
      final a = repo.searchForumRemoteOnly(query);
      final b = repo.searchForumRemoteOnly(query);
      expect((await a).totalCount, 1);
      expect((await b).totalCount, 1);
      expect((await repo.searchRemoteThreads(query)).page.totalCount, 1);
      expect(adapter.searchCalls, 1);
      await repo.searchForumRemoteOnly(
        const ForumSearchQuery(keyword: '相机', days: 7),
      );
      expect(adapter.searchCalls, 2);
      // The explicit search button always asks the forum.
      await repo.searchForumRemoteOnly(query, force: true);
      expect(adapter.searchCalls, 3);
      now = now.add(const Duration(minutes: 4));
      await repo.searchForumRemoteOnly(query);
      expect(adapter.searchCalls, 4);
    });

    test('a resolved post location is remembered, a miss is not', () async {
      expect((await repo.resolveRemotePostLocation('9'))?.threadId, 't9');
      expect((await repo.resolveRemotePostLocation('9'))?.page, 2);
      expect(adapter.locateCalls, 1);
      expect(await repo.resolveRemotePostLocation('gone'), isNull);
      expect(await repo.resolveRemotePostLocation('gone'), isNull);
      expect(adapter.locateCalls, 3);
    });

    test('member profile revalidation is shared and written once', () async {
      final store = ProfileStatsStore(db, clock: () => now);
      Stream<UserProfile> watch({bool force = false}) => store.watchUserProfile(
        '4d4y',
        '42',
        adapter: adapter,
        scheduler: scheduler,
        force: force,
      );
      final sheet = watch().toList();
      final settings = watch().toList();
      await _settle();
      await _settle();
      expect(adapter.profileCalls, 1);
      adapter.profileGate.complete(
        UserProfile(userId: '42', username: 'u', fetchedAt: now),
      );
      expect((await sheet).single.username, 'u');
      expect((await settings).single.username, 'u');
      expect(await watch().toList(), hasLength(1));
      expect(adapter.profileCalls, 1);
    });

    test(
      'the activity mirror is fresh only within TTL and before new posts',
      () async {
        final store = MyActivityStore(db, clock: () => now);
        final synced = now;
        expect(await store.isMirrorFresh('4d4y', syncedAt: synced), isTrue);
        now = now.add(MyActivityStore.mirrorTtl + const Duration(seconds: 1));
        expect(await store.isMirrorFresh('4d4y', syncedAt: synced), isFalse);
        now = synced.add(const Duration(minutes: 1));
        await store.saveAuthoredSource(
          siteId: '4d4y',
          postId: '1',
          threadId: 't',
          markdownBody: 'hi',
        );
        expect(await store.isMirrorFresh('4d4y', syncedAt: synced), isFalse);
        expect(await store.isMirrorFresh('other', syncedAt: synced), isTrue);
      },
    );

    group('末页 and 第 n 页 name the same page', () {
      Future<void> seedLastPage(int total) async {
        adapter.immediate = (id, at) =>
            _page((at as PageNumber).page, 'seed', totalPages: total);
        await repo.refreshThreadPage('t', PageNumber(total));
        adapter.immediate = null;
        adapter.calls.clear();
      }

      Future<void> dispatch() async {
        await _settle();
        await _settle();
      }

      test('share one request in both directions', () async {
        await seedLastPage(3);
        final last = repo.refreshThreadPage('t', const LastPage());
        final byNumber = repo.refreshThreadPage('t', const PageNumber(3));
        await dispatch();
        expect(adapter.calls.map((c) => c.at), [const LastPage()]);
        adapter.pending.single.complete(_page(3, 'x'));
        expect((await last).page, 3);
        expect((await byNumber).page, 3);

        final byNumber2 = repo.refreshThreadPage('t', const PageNumber(3));
        final last2 = repo.refreshThreadPage('t', const LastPage());
        await dispatch();
        expect(adapter.calls, hasLength(2));
        adapter.pending.last.complete(_page(3, 'y'));
        expect((await byNumber2).posts.first.contentHash, 'h_7_y');
        expect((await last2).posts.first.contentHash, 'h_7_y');
      });

      test('第 n 页 falls back when 末页 has moved on', () async {
        await seedLastPage(3);
        final last = repo.refreshThreadPage('t', const LastPage());
        final byNumber = repo.refreshThreadPage('t', const PageNumber(3));
        await dispatch();
        adapter.pending.single.complete(_page(4, 'grew', totalPages: 4));
        await dispatch();
        expect(adapter.calls.map((c) => c.at), [
          const LastPage(),
          const PageNumber(3),
        ]);
        adapter.pending.last.complete(_page(3, 'full', totalPages: 4));
        expect((await last).page, 4);
        expect((await byNumber).page, 3);
      });

      test('末页 falls back when 第 n 页 is no longer last', () async {
        await seedLastPage(3);
        final byNumber = repo.refreshThreadPage('t', const PageNumber(3));
        final last = repo.refreshThreadPage('t', const LastPage());
        await dispatch();
        adapter.pending.single.complete(_page(3, 'full', totalPages: 4));
        await dispatch();
        expect(adapter.calls.map((c) => c.at), [
          const PageNumber(3),
          const LastPage(),
        ]);
        adapter.pending.last.complete(_page(4, 'tail', totalPages: 4));
        expect((await byNumber).page, 3);
        expect((await last).page, 4);
      });

      test('a late 末页 response never overwrites a newer 第 n 页', () async {
        await seedLastPage(3);
        final older = repo.refreshThreadPage('t', const LastPage());
        await dispatch();
        final forced = repo
            .watchThreadPage('t', const PageNumber(3), force: true)
            .toList();
        await dispatch();
        await _settle();
        // Forced refresh never joins a request that was already sent.
        expect(adapter.calls, hasLength(2));
        adapter.pending[1].complete(_page(3, 'new'));
        expect((await forced).last.posts.first.contentHash, 'h_7_new');
        adapter.pending[0].complete(_page(3, 'old'));
        expect((await older).posts.first.contentHash, 'h_7_new');
        final cached = await repo
            .watchThreadPage('t', const PageNumber(3))
            .first;
        expect(cached.posts.first.contentHash, 'h_7_new');
      });
    });

    test('prefetch of a fresh cached page sends no request', () async {
      adapter.immediate = (id, at) => _page((at as PageNumber).page, 'body');
      await repo.refreshThreadPage('t', const PageNumber(2));
      final prefetcher = Prefetcher(repo);
      await prefetcher.prefetchThreadPage('t', const PageNumber(2));
      await prefetcher.prefetchThreadPage('t', const PageNumber(2));
      expect(adapter.calls, hasLength(1));
      now = now.add(repo.policy.threadOtherPageTtl * 2);
      await prefetcher.prefetchThreadPage('t', const PageNumber(2));
      expect(adapter.calls, hasLength(2));
      expect(adapter.calls.last.priority, 'prefetch');
    });
  });
}
