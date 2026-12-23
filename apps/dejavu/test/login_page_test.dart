import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/wordmark.dart';
import 'package:dejavu/features/auth/login_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _defaultQuestions = <SecurityQuestion>[
  SecurityQuestion(id: 0, label: '安全提问'),
  SecurityQuestion(id: 1, label: '母亲的名字'),
  SecurityQuestion(id: 2, label: '爷爷的名字'),
  SecurityQuestion(id: 3, label: '父亲出生的城市'),
  SecurityQuestion(id: 4, label: '您其中一位老师的名字'),
  SecurityQuestion(id: 5, label: '您个人计算机的型号'),
  SecurityQuestion(id: 6, label: '您最喜欢的餐馆名称'),
  SecurityQuestion(id: 7, label: '驾驶执照的最后四位数字'),
];

class _MockAuthAdapter implements ForumAdapter, LoginFormAdapter {
  _MockAuthAdapter({this.onLogin, this.onRestore});

  final Future<Session> Function(LoginRequest req)? onLogin;
  final Future<Session?> Function()? onRestore;

  @override
  Future<LoginForm> fetchLoginForm() async =>
      const LoginForm(formhash: '00000000', questions: _defaultQuestions);
  final StreamController<SessionState> _sessionCtrl =
      StreamController<SessionState>.broadcast();
  int restoreCalls = 0;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => _sessionCtrl.stream;
  @override
  Future<Session> login(LoginRequest request) => onLogin!(request);
  @override
  Future<Session?> restoreSession() async {
    restoreCalls++;
    return onRestore?.call();
  }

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
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() => _sessionCtrl.close();
}

class _LandingAdapter extends _MockAuthAdapter implements EntryForumAdapter {
  final response = Completer<RestoredEntry?>();
  final entries = <String>[];
  int listCalls = 0;

  @override
  Future<RestoredEntry> loginWithPage(
    LoginRequest request,
    String boardId,
  ) async => (await restoreSessionWithPage(boardId))!;

  @override
  Future<RestoredEntry?> restoreSessionWithPage(String boardId) {
    entries.add(boardId);
    return response.future;
  }

  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) {
    listCalls++;
    throw StateError('Duplicate feed request');
  }
}

Future<AppDependencies> _deps(_MockAuthAdapter adapter, Directory tmp) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    reparser: const DiscuzIsolateReparser(useIsolate: false),
  );
  return AppDependencies(
    adapter: adapter,
    database: db,
    scheduler: scheduler,
    repository: repo,
    prefetcher: Prefetcher(repo),
    summaryStore: DriftSummaryStore(db),
    hotRadarStore: DriftHotRadarStore(db),
    dailyDigestStore: DriftDailyDigestStore(db),
    usageLedger: DriftUsageLedger(db),
    cacheEvictor: CacheEvictor(db),
    historyPruner: HistoryPruner(db),
    avatarCache: AvatarDiskCache(tmp),
    prefs: prefs,
    secretStore: MemorySecretStore(),
    supportDirPath: tmp.path,
  );
}

void main() {
  testWidgets(
    'startup paints cached rows before the single restore completes',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_entry_');
      final adapter = _LandingAdapter();
      final deps = await _deps(adapter, tmp);
      addTearDown(() async {
        deps.scheduler.close();
        await deps.database.close();
        await adapter.close();
        tmp.deleteSync(recursive: true);
      });
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: deps.prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final now = DateTime.utc(2026, 12, 16);
      final page = ThreadListPage(
        boardId: '2',
        page: 1,
        totalPages: 1,
        threads: [
          ThreadSummary(
            id: '42',
            boardId: '2',
            title: '启动缓存正文标题',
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
      await tester.runAsync(() => deps.repository.commitThreadListPage(page));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(enableWindowControls: false),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('启动缓存正文标题'), findsOneWidget);
      expect(adapter.response.isCompleted, isFalse);
      expect(adapter.entries, ['2']);
      expect(adapter.restoreCalls, 0);
      expect(container.read(currentSessionProvider), isNull);
      final pending = container.read(currentSessionProvider.notifier).restore();
      adapter.response.complete((
        session: Session(
          siteId: '4d4y',
          userId: '42',
          username: 'u',
          restoredAt: now,
        ),
        page: page,
      ));
      await tester.pumpAndSettle();
      expect((await pending)?.userId, '42');
      expect(container.read(currentSessionProvider)?.userId, '42');
      expect(adapter.restoreCalls, 0);
      expect(adapter.listCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'offline startup opens the only cached subforum under its real parent',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_offline_board_');
      final adapter = _MockAuthAdapter(
        onRestore: () async => throw const NetworkException('offline'),
      );
      final deps = await _deps(adapter, tmp);
      await deps.prefs.setString(
        'enabledRootBoardsBySite',
        '{"4d4y":["2","6"]}',
      );
      addTearDown(() async {
        deps.scheduler.close();
        await deps.database.close();
        await adapter.close();
        tmp.deleteSync(recursive: true);
      });
      await tester.runAsync(
        () => deps.database.customStatement(
          "INSERT INTO thread_meta (site_id,thread_id,board_id,title,author_id,author_name,created_date_ms,last_post_at_ms,last_poster_name,fetched_at_ms,list_page) VALUES ('4d4y','topic','63','已完成','a','A',1,1,'A',1,1)",
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: deps.prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      var entrances = 0;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: LoginPage(onAuthenticated: () => entrances++),
          ),
        ),
      );
      await tester.runAsync(() => deps.database.customSelect('SELECT 1').get());
      await tester.pumpAndSettle();
      expect(entrances, 1);
      expect(container.read(activeParentBoardProvider), '6');
      expect(container.read(activeSubforumIdProvider), '63');
      expect(container.read(activeSubforumNameProvider), '已完成交易');
    },
  );

  testWidgets(
    'expired login skips auto-restore, shows banner, handles error & success',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_login_test_');
      var shouldFail = true;
      LoginRequest? captured;
      final adapter = _MockAuthAdapter(
        onLogin: (req) async {
          captured = req;
          if (shouldFail) throw const AuthRequiredException('密码错误');
          return Session(
            siteId: '4d4y',
            userId: '1',
            username: req.username,
            restoredAt: DateTime.utc(2026, 11, 26),
          );
        },
      );
      final deps = await _deps(adapter, tmp);
      addTearDown(() async {
        deps.scheduler.close();
        await deps.database.close();
        await adapter.close();
        tmp.deleteSync(recursive: true);
      });

      var authed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: LoginPage(
              sessionExpired: true,
              onAuthenticated: () => authed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.restoreCalls, 0);
      expect(find.byType(DejavuWordmark), findsWidgets);
      expect(find.textContaining('登录状态已过期'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('login_username')), 'dx3906');
      await tester.enterText(find.byKey(const Key('login_password')), 'wrong');
      await tester.tap(find.text('账号启用了安全提问？（可选）'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login_question_select')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login_question_option_7')));
      await tester.pumpAndSettle();
      expect(find.text('驾驶执照的最后四位数字'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('login_answer')), '0000');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('login_submit')));
      await tester.tap(find.byKey(const Key('login_submit')));
      await tester.pumpAndSettle();

      expect(find.text('密码错误'), findsOneWidget);
      expect(captured?.questionId, 7);
      expect(captured?.answer, '0000');

      shouldFail = false;
      await tester.enterText(find.byKey(const Key('login_password')), '123456');
      await tester.pump();
      expect(find.text('密码错误'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('login_submit')));
      await tester.tap(find.byKey(const Key('login_submit')));
      await tester.pumpAndSettle();

      expect(authed, isTrue);
    },
  );

  testWidgets('cloudflare challenge shows actions and retries login', (
    tester,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('dejavu_challenge_test_');
    var attempts = 0;
    final adapter = _MockAuthAdapter(
      onLogin: (req) async {
        attempts++;
        if (attempts == 1) {
          throw const ChallengeRequiredException('论坛触发安全校验，请稍后重试或在浏览器中打开');
        }
        return Session(
          siteId: '4d4y',
          userId: '1',
          username: req.username,
          restoredAt: DateTime.utc(2026, 11, 26),
        );
      },
    );
    final deps = await _deps(adapter, tmp);
    addTearDown(() async {
      deps.scheduler.close();
      await deps.database.close();
      await adapter.close();
      tmp.deleteSync(recursive: true);
    });

    var authed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: deps.prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: LoginPage(
            sessionExpired: true,
            onAuthenticated: () => authed = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('login_username')), 'dx3906');
    await tester.enterText(find.byKey(const Key('login_password')), '123456');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('login_submit')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('login_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_challenge_card')), findsOneWidget);
    expect(find.text('论坛当前触发人机校验'), findsOneWidget);
    expect(find.byKey(const Key('login_challenge_in_app')), findsOneWidget);
    expect(find.byKey(const Key('login_challenge_browser')), findsOneWidget);
    expect(find.byKey(const Key('login_challenge_retry')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('login_challenge_retry')));
    await tester.tap(find.byKey(const Key('login_challenge_retry')));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(authed, isTrue);
  });

  testWidgets('login captcha keeps only retry action', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('dejavu_captcha_test_');
    final adapter = _MockAuthAdapter(
      onLogin: (req) async => throw const ChallengeRequiredException(
        '登录需要图形验证码，请稍后重试',
        null,
        ChallengeKind.loginCaptcha,
      ),
    );
    final deps = await _deps(adapter, tmp);
    addTearDown(() async {
      deps.scheduler.close();
      await deps.database.close();
      await adapter.close();
      tmp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: deps.prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: LoginPage(sessionExpired: true, onAuthenticated: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('login_username')), 'dx3906');
    await tester.enterText(find.byKey(const Key('login_password')), '123456');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('login_submit')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('login_submit')));
    await tester.pumpAndSettle();

    expect(find.text('论坛要求登录验证码'), findsOneWidget);
    expect(find.byKey(const Key('login_challenge_in_app')), findsNothing);
    expect(find.byKey(const Key('login_challenge_browser')), findsNothing);
    expect(find.byKey(const Key('login_challenge_retry')), findsOneWidget);
  });

  testWidgets('normal startup restores valid session automatically', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final tmp = Directory.systemTemp.createTempSync('dejavu_restore_test_');
    final adapter = _MockAuthAdapter(
      onRestore: () async => Session(
        siteId: '4d4y',
        userId: '1',
        username: 'dx3906',
        restoredAt: DateTime.utc(2026, 11, 26),
      ),
    );
    final deps = await _deps(adapter, tmp);
    addTearDown(() async {
      deps.scheduler.close();
      await deps.database.close();
      await adapter.close();
      tmp.deleteSync(recursive: true);
    });

    var authed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: deps.prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
          home: LoginPage(onAuthenticated: () => authed = true),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(adapter.restoreCalls, 1);
    expect(authed, isTrue);
  });
}
