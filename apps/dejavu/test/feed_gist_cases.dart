part of 'feed_test.dart';

class _GistModel implements LlmProvider {
  @override
  String get id => 'widget';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

StoredThreadGist _gist([String id = 's2']) => StoredThreadGist(
  siteId: '4d4y',
  threadId: id,
  gist: '换用原装适配器后，连续三天未再出现断电，楼主仍在观察温度变化。',
  source: ThreadGistSource.summary,
  coveredReplyCount: 10,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void _gistCases() {
  testWidgets(
    'Gists stop menu cannot restart a request that finished while open',
    (tester) async {
      var starts = 0, stops = 0;
      final running = ValueNotifier(true);
      addTearDown(running.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: running,
              builder: (context, busy, child) => _feedRow(
                onGist: () => starts++,
                stopGist: busy ? () => stops++ : null,
              ),
            ),
          ),
        ),
      );
      final row = find.byType(EditorialFeedRow);
      if (DejavuMotion.isDesktopPlatform()) {
        await tester.tap(row, buttons: kSecondaryMouseButton);
      } else {
        await tester.longPress(row);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final stop = find.textContaining('停止此帖极速省流');
      expect(stop, findsOneWidget);
      running.value = false;
      await tester.pumpAndSettle();
      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(starts, 0);
      expect(stops, 1);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );
  testWidgets(
    'Gists use explicit secondary click and long press actions',
    (tester) async {
      var starts = 0;
      for (final existing in [false, true]) {
        await _pumpFeedRows(tester, [
          _feedRow(gist: existing ? _gist() : null, onGist: () => starts++),
        ]);
        final row = find.byType(EditorialFeedRow);
        if (DejavuMotion.isDesktopPlatform()) {
          await tester.tap(row, buttons: kSecondaryMouseButton);
        } else {
          await tester.longPress(row);
        }
        await tester.pumpAndSettle();
        final action = find.textContaining(existing ? '刷新一句话速览' : '一句话省流');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(starts, existing ? 2 : 1);
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'Gists have zero placeholder height, stale annotation and isolated refresh at 320 × 1.5',
    (tester) async {
      for (final t in [
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        Future<void> show(EditorialFeedRow row) =>
            _pumpFeedRows(tester, [row], scale: 1.5, tokens: t);
        await show(_feedRow());
        final height = tester.getSize(find.byType(EditorialFeedRow)).height;
        await show(_feedRow(showGist: true));
        expect(tester.getSize(find.byType(EditorialFeedRow)).height, height);
        await show(_feedRow(gist: _gist()));
        expect(tester.getSize(find.byType(EditorialFeedRow)).height, height);
        expect(find.text(_gist().gist), findsNothing);
        expect(
          tester.getSize(find.byKey(const Key('feed_gist_badge_s2'))),
          const Size(16, 12),
        );
        var taps = 0;
        for (final read in [false, true]) {
          for (final stale in [false, true]) {
            await show(
              _feedRow(
                gist: _gist(),
                showGist: true,
                count: stale ? 25 : 24,
                state: read
                    ? ThreadReadVisualState.caughtUp
                    : ThreadReadVisualState.neverRead,
                onGist: () => taps++,
                openThread: () => fail('refresh must not open thread'),
              ),
            );
            final style = tester.widget<Text>(find.text(_gist().gist)).style!;
            expect(style.color, stale || read ? t.inkMuted : t.inkSecondary);
            expect(
              style.fontStyle,
              stale ? FontStyle.italic : FontStyle.normal,
            );
            final rule =
                tester
                        .widget<CustomPaint>(
                          find.byKey(const Key('feed_gist_inline_s2')),
                        )
                        .painter
                    as dynamic;
            expect(rule.dashed, stale);
            expect(rule.width, read ? 1.5 : 2);
            expect(
              rule.color,
              stale
                  ? (read
                        ? t.borderStrong.withValues(alpha: .65)
                        : t.accentAi.withValues(alpha: .38))
                  : (read ? t.borderStrong : t.accentAi),
            );
            final refresh = find.byKey(const Key('feed_gist_refresh_s2'));
            expect(refresh, stale ? findsOneWidget : findsNothing);
            expect(find.textContaining('旧'), findsNothing);
            expect(find.textContaining('+15'), findsNothing);
            if (stale) {
              expect(_tooltipWithMessage('已有 +15 条新回复，点击刷新速览'), findsOneWidget);
              await tester.tap(refresh);
              await tester.pumpAndSettle();
            }
            expect(tester.takeException(), isNull);
          }
        }
        expect(taps, 2);
      }
    },
  );

  testWidgets(
    'Gists peek before side pane, explicit batch and cancel, no duplicate strip on velocity',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _FeedStubAdapter(
        (board, page, mode) async => ThreadListPage(
          boardId: board,
          page: page,
          totalPages: 1,
          mode: mode,
          threads: [
            for (var i = 0; i < 12; i++)
              ThreadSummary(
                id: '$i',
                boardId: board,
                title: '主题 $i',
                authorName: 'a',
                authorId: 'a',
                createdDate: DateTime.now(),
                replyCount: i == 2 ? 9 : 30,
                viewCount: 100,
                lastPostAt: DateTime.now(),
                lastPosterName: 'b',
                isSticky: i == 0,
              ),
          ],
        ),
      );
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
      );
      final deps = AppDependencies(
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
        avatarCache: AvatarDiskCache(Directory.systemTemp),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      final store = DriftThreadGistStore(db);
      await tester.runAsync(() => store.save(_gist('1')));
      final calls = <String>[], stops = <String>[];
      final service = ThreadGistService(
        request: EditorialRequest(
          provider: _GistModel(),
          usageLedger: deps.usageLedger,
          model: 'model',
          budget: const AiBudgetConfig(
            dailyTokenLimit: 0,
            monthlyTokenLimit: 0,
          ),
        ),
        store: store,
        loadPosts:
            (
              id, {
              required cancellation,
              required forceRefreshTail,
              required onStage,
            }) async {
              calls.add(id);
              onStage('拉取末页');
              final gate = Completer<void>();
              cancellation.addListener(() {
                stops.add(id);
                gate.complete();
              });
              await gate.future;
              throw const NetworkException();
            },
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          threadGistServiceProvider.overrideWithValue(service),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        scheduler.close();
      });
      await tester.binding.setSurfaceSize(const Size(320, 740));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(1.5),
              ),
              child: DejavuKeyboardShortcutsLayer(
                onOpenCommandPalette: () {},
                child: Scaffold(
                  body: EditorialFeedPane(
                    isWide: true,
                    onOpenThread: (_) => fail('badge must not jump to replies'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }

      await settle();
      final strip = find.byKey(const Key('feed_gist_strip'));
      expect(strip, findsNothing);
      await tester.tap(find.byKey(const Key('feed_gist_badge_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed_gist_peek_1')), findsOneWidget);
      expect(find.text('↻ 增量更新'), findsOneWidget);
      container.read(aiSidePaneOpenProvider.notifier).set(true);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed_gist_peek_1')), findsNothing);
      expect(container.read(aiSidePaneOpenProvider), isTrue);
      await tester.tap(find.byKey(const Key('feed_gist_toggle')));
      await tester.pumpAndSettle();
      expect(prefs.getBool('dejavu_feed_gist_enabled'), isTrue);
      expect(tester.getSize(strip).height, 28);
      expect(find.text('✦ 补全/更新热帖 (8)'), findsOneWidget);
      expect(calls, isEmpty);
      await tester.tap(find.byKey(const Key('feed_gist_batch')));
      await tester.pump();
      expect(calls, ['1', '3']);
      expect(find.textContaining('0/8 · 拉取末页'), findsOneWidget);
      expect(find.byKey(const Key('feed_row_ai_hairline_1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('feed_gist_stop')));
      await tester.pumpAndSettle();
      expect(stops, calls);
      expect(find.text(_gist().gist), findsOneWidget);
      await tester.tap(find.byKey(const Key('feed_gist_refresh_1')));
      await tester.pump();
      expect(calls, ['1', '3', '1']);
      container.read(feedGistControllerProvider.notifier).stopThread('1');
      await tester.pumpAndSettle();
      expect(stops, calls);
      // Turning off the only batch control must also stop both workers.
      await tester.tap(find.byKey(const Key('feed_gist_batch')));
      await tester.pump();
      expect(calls, hasLength(5));
      await tester.tap(find.byKey(const Key('feed_gist_toggle')));
      await tester.pumpAndSettle();
      expect(stops, calls);
      expect(strip, findsNothing);
      expect(container.read(feedGistControllerProvider).batchRunning, isFalse);
      await tester.tap(find.byKey(const Key('feed_gist_toggle')));
      await tester.pumpAndSettle();
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      scroll.jumpTo(230);
      await tester.pumpAndSettle();
      final anchor = find.byKey(const ValueKey('feed_4'));
      final y = tester.getTopLeft(anchor).dy;
      await tester.runAsync(() => store.save(_gist('2')));
      await settle();
      expect(
        find.byKey(const Key('feed_gist_inline_2'), skipOffstage: false),
        findsOneWidget,
      );
      expect(tester.getTopLeft(anchor).dy, closeTo(y, .5));
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      for (final mode in ['热门', '精华', '增速']) {
        await tester.tap(find.text(mode));
        await settle();
        expect(strip, mode == '增速' ? findsNothing : findsOneWidget);
      }
      expect(
        find.byKey(const Key('feed_velocity_control_strip')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(db.close);
      await tester.binding.setSurfaceSize(null);
      await tester.pump();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
