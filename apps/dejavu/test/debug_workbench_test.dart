import 'dart:convert';
import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/debug/riverpod_debug_observer.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/debug/debug_hub.dart';
import 'package:dejavu/core/debug/image_trace.dart';
import 'package:dejavu/core/debug/debug_hud_overlay.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/debug/debug_workbench_page.dart';
import 'package:dejavu/features/debug/debug_widgets.dart' show DebugCodeWell;
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu/features/settings/settings_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'avatar inspection and cleanup count only completed JPEG files',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'dejavu-avatar-inspection',
      );
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/123.jpg').writeAsBytes([1, 2, 3]);
      final pending = File('${dir.path}/456.jpg.download');
      await pending.writeAsBytes([0]);
      final cache = AvatarDiskCache(dir);
      expect(await cache.inspectStats(), (fileCount: 1, totalBytes: 3));
      expect(await cache.clearAll(), 1);
      expect(await pending.exists(), isTrue);
      expect(await cache.inspectStats(), (fileCount: 0, totalBytes: 0));
    },
  );
  test('bundle remains JSON, scrubbed at export, and history is bounded', () {
    final hub = DebugHub()..configuredSecret = 'local-custom-key';
    for (var i = 0; i < 210; i++) {
      hub.log('INFO', 'event $i');
    }
    expect(hub.events.length, 200);
    hub.recordError('Bearer private', StackTrace.fromString('sk-stack-secret'));
    hub.recording = false;
    hub.log('INFO', 'discarded');
    final json = hub.buildDiagnosticBundle(
      environment: {
        'secretError': 'failed local-custom-key',
        'Authorization': 'plainHeader',
        'nested': ['cdb_auth=private', 'sk-test', 'Bearer x'],
      },
    );
    expect(jsonDecode(json), isA<Map<String, Object?>>());
    for (final s in [
      'private',
      'plainHeader',
      'local-custom-key',
      'discarded',
      'Bearer ',
      'cdb_auth=',
      'sk-',
    ]) {
      expect(json, isNot(contains(s)));
    }
    hub.clearAll();
    expect(hub.events, isEmpty);
  });

  test('domain rings enforce capacity and pause before retaining input', () {
    final hub = DebugHub(), time = DateTime.utc(2026);
    for (var i = 0; i < 105; i++) {
      hub.onTrace(
        DiscuzHttpTrace(
          id: '$i',
          timestamp: time,
          method: 'GET',
          uri: Uri.parse(
            'https://example.test/viewthread.php?tid=2&answer=private',
          ),
          statusCode: 200,
          priority: 'user',
          networkDurationMs: 5,
          parseDurationMs: 2,
          compressedBytes: 3,
          decodedBytes: 4,
          contentEncoding: 'gzip',
          redirectCount: 0,
          pageGuardSummary: 'skipped',
          redactedRequestHeaders: {'Cookie': 'a=private'},
          redactedResponseHeaders: {},
          htmlSnippet: 'Bearer private',
          isDebugProbe: false,
        ),
      );
      hub.onTrace(
        LlmTraceEvent(
          id: '$i',
          timestamp: time,
          providerId: 'test',
          model: 'm',
          operation: 'stream',
          status: 'completed',
          ttftMs: 1,
          totalDurationMs: 2,
          chunkCount: 1,
          tokensPerSecond: 2,
          estimatedPromptTokens: 1,
          parameterNegotiation: 'default',
          redactedMessages: 'sk-private',
          outputPreview: 'password=private',
        ),
      );
    }
    expect(hub.http.length, 100);
    expect(hub.http.last.id, '5');
    expect(hub.ai.length, 100);
    expect(hub.ai.last.id, '5');
    expect(jsonEncode(hub.http.first.toJson()), isNot(contains('private')));
    expect(jsonEncode(hub.ai.first.toJson()), isNot(contains('private')));
    hub.recording = false;
    hub.onTrace(hub.http.last);
    expect(hub.http.first.id, '104');
    hub.clearAll(tag: 'HTTP');
    expect(hub.http, isEmpty);
    expect(hub.ai.length, 100);
    expect(hub.events.every((e) => e.title == 'LLM'), isTrue);
  });
  testWidgets('scroll observer coalesces updates without serializing state', (
    tester,
  ) async {
    final hub = DebugHub();
    final c = ProviderContainer(observers: [DejavuRiverpodDebugObserver(hub)]);
    addTearDown(c.dispose);
    for (var i = 0; i < 40; i++) {
      c.read(mobileChromeHiddenProvider.notifier).toggle();
    }
    expect(hub.events, isEmpty);
    await tester.pump(const Duration(milliseconds: 501));
    expect(hub.events.single.message, contains('× 40'));
  });

  for (final theme in [DejavuThemeTokens.xuanPaper, DejavuThemeTokens.xuanQi]) {
    testWidgets(
      'Release unlock, tabs, offline inspection and HUD at 320px in ${theme.isDark ? 'Ink' : 'Paper'}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final adapter = Discuz7Adapter(),
            db = DejavuDatabase(NativeDatabase.memory()),
            scheduler = RequestScheduler();
        final repo = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: scheduler,
        );
        final d = AppDependencies(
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
          avatarCache: AvatarDiskCache(null),
          prefs: prefs,
          secretStore: MemorySecretStore(),
        );
        final c = ProviderContainer(
          overrides: [
            debugBuildProvider.overrideWithValue(false),
            appDependenciesProvider.overrideWithValue(d),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: d.secretStore,
              ),
            ),
          ],
        );
        addTearDown(() async {
          c.dispose();
          scheduler.close();
          await adapter.close();
          await db.close();
        });
        await db.customStatement(
          "INSERT INTO post_cache(site_id,post_id,thread_id,sort_key,floor,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms) VALUES('4d4y','11','123',1,1,'作者','1',0,'<p>离线正文</p>',?,0,'old',0)",
          [
            ContentCodec.encode(
              Content([
                TextBlock([const TextRun('旧正文')]),
              ]),
            ),
          ],
        );
        await db.customStatement("""
          WITH RECURSIVE ids(i) AS (SELECT 2 UNION ALL SELECT i+1 FROM ids WHERE i<30)
          INSERT INTO post_cache(site_id,post_id,thread_id,sort_key,floor,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms)
          SELECT site_id, 'more-' || i, thread_id,i,i,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms FROM post_cache,ids WHERE post_id='11'
        """);
        await tester.binding.setSurfaceSize(const Size(320, 920));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(theme),
              home: Builder(
                builder: (ctx) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: Scaffold(
                    body: DebugHudOverlay(
                      child: SingleChildScrollView(
                        child: Consumer(
                          builder: (ctx, ref, _) =>
                              ref.watch(debugVisibleProvider)
                              ? const DebugWorkbenchPage()
                              : StorageAccountSettingsPanel(onLoggedOut: () {}),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f.first);
          await tester.pumpAndSettle();
          await tester.tap(f.first);
          await tester.pumpAndSettle();
        }

        final clearButton = find.byKey(const Key('settings_clear_cache'));
        expect(
          tester.getTopLeft(clearButton).dy,
          greaterThanOrEqualTo(
            tester.getBottomLeft(find.textContaining('永不淘汰')).dy,
          ),
        );
        expect(c.read(debugVisibleProvider), isFalse);
        final version = find.byKey(const Key('developer_version'));
        for (var i = 0; i < 4; i++) {
          await tap(version);
        }
        expect(c.read(debugVisibleProvider), isFalse);
        await tap(version);
        expect(prefs.getBool('developerDebugEnabled'), isTrue);
        expect(find.byKey(const Key('debug_hud_capsule')), findsNothing);
        expect(find.text('本地存储分布'), findsOneWidget);
        await tap(find.text('缓存与 IR 透视'));
        expect(
          find.text('DRIFT SQLITE SCHEMA V${db.schemaVersion}'),
          findsOneWidget,
        );
        final row = find.textContaining('楼层 1 · 11');
        await tap(row);
        final backToRow = find.text('返回所选楼层');
        expect(backToRow.hitTestable(), findsOneWidget);
        await tap(backToRow);
        expect(row.hitTestable(), findsOneWidget);
        await tap(row);
        expect(find.text('Raw HTML'), findsOneWidget);
        expect(find.text('Content IR JSON'), findsOneWidget);
        expect(find.text('PostCompressor'), findsOneWidget);
        await tap(find.text('免网重解析'));
        for (var i = 0; i < 30 && find.text('写回缓存').evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        expect(find.text('写回缓存'), findsOneWidget);
        expect(
          (await d.storageInspector.loadPostForInspection(
            '4d4y',
            '11',
          ))!.contentHash,
          'old',
        );
        await tap(find.text('写回缓存'));
        await tap(find.text('确认执行'));
        expect(
          (await d.storageInspector.loadPostForInspection(
            '4d4y',
            '11',
          ))!.contentHash,
          isNot('old'),
        );
        final imageAttempt =
            ImageAttempt(
                startOffsetMs: 0,
                network: ImageNetwork.mobile,
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 6),
                activeThumbnails: 1,
                activeOriginals: 0,
              )
              ..timing.beginOpen().http2 = {
                'connectionId': 'C17',
                'streamId': 5,
                'health': 'isolated',
                'activeStreamsAtStart': 4,
                'peakActiveStreams': 4,
                'endStreamReceived': true,
              }
              ..timing.recordHeaders(
                {
                  'cf-ray': ['0123456789abcdef-HKG'],
                  'cf-cache-status': ['MISS'],
                },
                RequestOptions(path: '/'),
                '2',
              )
              ..response(503)
              ..finish(ImageNetwork.mobile, const HttpException('private.jpg'));
        d.debugHub.images.begin(
            fullUrl: 'https://img02.4d4y.com/private.jpg',
            host: 'img02.4d4y.com',
            thumbnail: true,
          )!
          ..enter(ImageStage.headers)
          ..attempts.add(imageAttempt)
          ..status = 503
          ..finish(ImageResult.failed, reason: '缩略图请求失败');
        await tap(find.text('4D4Y 网络与探针'));
        expect(find.text('HTTP 抓包'), findsOneWidget);
        expect(find.text('配图加载'), findsNothing);
        await tap(find.text('异常'));
        expect(find.text('GET 503'), findsOneWidget);
        await tap(find.text('图片'));
        await tap(find.text('失败或重试'));
        await tap(find.text('HTTP/1.1'));
        expect(find.text('GET 503'), findsNothing);
        await tap(find.text('HTTP/2'));
        expect(find.text('H2'), findsOneWidget);
        expect(find.textContaining('C17/S5'), findsOneWidget);
        await tap(find.text('GET 503'));
        expect(find.text('图片摘要'), findsOneWidget);
        expect(find.text('第 1 次'), findsOneWidget);
        expect(find.textContaining('Cloudflare · HKG · MISS'), findsOneWidget);
        expect(find.text('解码 HTML'), findsNothing);
        expect(find.textContaining('等待响应'), findsWidgets);
        String? copied;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String;
          }
          return null;
        });
        try {
          await tap(find.text('复制配图诊断'));
        } finally {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        }
        final records = jsonDecode(copied!) as List<dynamic>;
        expect(records.single, containsPair('status', 503));
        expect(records.single, containsPair('attempts', hasLength(1)));
        expect(copied, contains('HKG'));
        expect(copied, contains('C17'));
        expect(find.textContaining('单流异常'), findsOneWidget);
        await tap(find.text('查看同连接请求 C17'));
        expect(find.text('GET 503'), findsOneWidget);
        expect(find.text('清除连接筛选').hitTestable(), findsOneWidget);
        expect(find.text('图片摘要'), findsNothing);
        await tap(find.text('清除连接筛选'));
        await tap(find.text('图片'));
        expect(copied, isNot(contains('0123456789abcdef')));
        expect(copied, isNot(contains('private.jpg')));
        expect(find.textContaining('private.jpg'), findsNothing);
        await tap(find.text('原图'));
        expect(find.text('暂无匹配的 HTTP 请求'), findsOneWidget);
        expect(find.text('发送探针'), findsOneWidget);
        await tap(find.text('AI 追踪与沙盒'));
        await tap(find.text('123 · 123'));
        await tap(find.text('预览提示词'));
        expect(find.textContaining('帖子标题：123'), findsOneWidget);
        expect(await d.usageLedger.exportRecords(), isEmpty);
        await tap(find.text('Talker / 状态流'));
        expect(find.text('事件时间线'), findsOneWidget);
        await tap(find.text('端侧 OCR 诊断'));
        expect(find.text('端侧 OCR 引擎'), findsOneWidget);
        expect(find.text('运行内置样图'), findsOneWidget);
        await tap(find.text('Embedding 诊断'));
        expect(find.text('Embedding 引擎与索引'), findsOneWidget);
        expect(find.textContaining('语义搜索未启用'), findsOneWidget);
        expect(find.text('检索解剖'), findsOneWidget);
        expect(find.text('本机基准'), findsOneWidget);
        await tap(find.text('导出诊断包'));
        expect(find.text('脱敏诊断包 · JSON'), findsOneWidget);
        expect(find.textContaining('"semantic"'), findsOneWidget);
        await tap(find.text('关闭'));
        await tap(find.byType(EditorialSwitch));
        await tap(find.byKey(const Key('debug_hud_capsule')));
        expect(find.text('打开完整调试工作台'), findsOneWidget);
        await tap(find.text('隐藏 HUD'));
        expect(c.read(appSettingsProvider).debugHudEnabled, isFalse);
        await tap(find.byType(EditorialSwitch));
        await tap(find.text('退出开发者模式'));
        expect(find.byKey(const Key('debug_hud_capsule')), findsNothing);
        expect(c.read(debugVisibleProvider), isFalse);
        expect(prefs.getBool('debugHudEnabled'), isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Desktop debug workbench renders structured HTTP/AI traces, pane focus switcher, and semantic reparse diff without errors',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'developerDebugEnabled': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final adapter = Discuz7Adapter();
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler();
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
      );
      final d = AppDependencies(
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
        avatarCache: AvatarDiskCache(null),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      final now = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      final timing = HttpTiming(network: HttpNetwork.mobile);
      timing.beginOpen()
        ..fresh(proxy: false, lookup: true)
        ..startTcp(InternetAddressType.IPv4)
        ..connected(InternetAddressType.IPv4, secure: true)
        ..opened(null, canDetectReuse: true);
      timing
        ..recordHeaders(
          {
            'cf-ray': ['abcdef1234567890-HKG'],
            'cf-cache-status': ['DYNAMIC'],
            'server-timing': ['cfEdge;dur=5,cfOrigin;dur=224'],
          },
          RequestOptions(path: '/'),
          null,
        )
        ..response()
        ..finish();
      DiscuzHttpTrace request(String path, DateTime at, {int status = 200}) =>
          DiscuzHttpTrace(
            timing: timing,
            id: path,
            timestamp: at,
            method: 'GET',
            uri: Uri.parse('https://www.4d4y.com/forum/$path?tid=123'),
            statusCode: status,
            priority: 'user',
            networkDurationMs: 182,
            parseDurationMs: 24,
            compressedBytes: 12000,
            decodedBytes: 54000,
            contentEncoding: 'gzip',
            redirectCount: 0,
            pageGuardSummary: 'authenticated(uid=204819)',
            redactedRequestHeaders: const {'User-Agent': 'Dejavu'},
            redactedResponseHeaders: const {'content-encoding': 'gzip'},
            htmlSnippet: '<div class="t_msgfont">测试解码片段</div>',
            isSwr: true,
            isDebugProbe: false,
          );
      d.debugHub.onTrace(request('viewthread.php', now));
      d.debugHub.onTrace(
        LlmTraceEvent(
          id: 'ai-1',
          timestamp: now,
          providerId: 'deepseek',
          model: 'deepseek-chat',
          operation: 'stream',
          feature: 'threadSummary',
          status: 'completed',
          ttftMs: 520,
          totalDurationMs: 2400,
          chunkCount: 42,
          tokensPerSecond: 48.5,
          estimatedPromptTokens: 1000,
          actualUsage: const LlmUsage(
            promptTokens: 1020,
            completionTokens: 210,
            cachedTokens: 512,
          ),
          parameterNegotiation: 'max_tokens',
          redactedMessages: jsonEncode([
            {'role': 'system', 'content': '你是编辑助手'},
            {'role': 'user', 'content': '请总结本帖要点'},
          ]),
          outputPreview: '## 概要\n测试模型输出 [1]',
        ),
      );
      final c = ProviderContainer(
        overrides: [
          debugBuildProvider.overrideWithValue(true),
          appDependenciesProvider.overrideWithValue(d),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: d.secretStore,
            ),
          ),
        ],
      );
      addTearDown(() async {
        c.dispose();
        scheduler.close();
        await adapter.close();
        await db.close();
        await tester.binding.setSurfaceSize(null);
      });

      await db.customStatement(
        "INSERT INTO post_cache(site_id,post_id,thread_id,sort_key,floor,author_name,author_id,posted_at_ms,raw_html,content_json,parser_version,content_hash,fetched_at_ms) VALUES('4d4y','11','123',1,1,'作者','1',0,'<p>离线正文</p>',?,0,'old',0)",
        [
          ContentCodec.encode(
            Content([
              TextBlock([const TextRun('旧正文')]),
            ]),
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(1440, 960));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: Scaffold(body: SettingsPage(onLoggedOut: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.pumpAndSettle();
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const Key('me_menu_debug')));
      // Cache IR 3-pane focus switcher & structured diff card
      await tap(find.text('缓存与 IR 透视'));
      await tap(find.textContaining('楼层 1 · 11'));
      final panes = ['Raw HTML', 'Content IR JSON', 'PostCompressor']
          .map(
            (name) => tester.getTopLeft(
              find.ancestor(
                of: find.text(name),
                matching: find.byType(DebugCodeWell),
              ),
            ),
          )
          .toList();
      expect(panes[1].dy, closeTo(panes[0].dy, 1));
      expect(panes[2].dy, closeTo(panes[0].dy, 1));
      expect(panes[0].dx, lessThan(panes[1].dx));
      expect(panes[1].dx, lessThan(panes[2].dx));
      await tap(find.text('聚焦 IR'));
      expect(find.text('Content IR JSON'), findsOneWidget);
      expect(find.text('Raw HTML'), findsNothing);
      await tap(find.text('三栏并排'));
      expect(find.text('Raw HTML'), findsOneWidget);
      await tap(find.text('免网重解析'));
      for (var i = 0; i < 30 && find.text('写回缓存').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(find.text('post_id · 11'), findsOneWidget);

      // A new image joins the same list without resetting an open HTTP row.
      await tap(find.text('4D4Y 网络与探针'));
      await tap(find.text('viewthread.php'));
      d.debugHub.images.begin(
          fullUrl: 'https://img02.4d4y.com/private-photo.jpg',
          host: 'img02.4d4y.com',
          thumbnail: true,
        )!
        ..status = 200
        ..finish(ImageResult.ready);
      await tester.pumpAndSettle();
      expect(find.text('GET 200'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('img02.4d4y.com')).dy,
        lessThan(tester.getTopLeft(find.text('viewthread.php')).dy),
      );
      expect(find.text('摘要与头'), findsOneWidget);
      expect(find.textContaining('TLS '), findsWidgets);
      expect(find.textContaining('cfOrigin 224 ms'), findsOneWidget);
      await tap(find.text('解码 HTML'));
      expect(find.textContaining('测试解码片段'), findsOneWidget);
      await tap(find.text('原始 JSON'));
      expect(find.text('TRACE PAYLOAD · REDACTED JSON'), findsOneWidget);

      await tap(find.text('图片'));
      expect(find.text('viewthread.php'), findsNothing);
      expect(find.text('GET 200'), findsOneWidget);
      await tap(find.text('img02.4d4y.com'));
      expect(find.text('图片摘要'), findsOneWidget);
      await tap(find.text('原始 JSON'));
      expect(find.text('TRACE PAYLOAD · REDACTED JSON'), findsOneWidget);
      expect(find.text('复制脱敏 cURL'), findsNothing);
      await tap(find.text('论坛'));
      expect(find.text('viewthread.php'), findsOneWidget);
      expect(find.text('img02.4d4y.com'), findsNothing);
      await tap(find.text('全部'));
      d.debugHub.images
          .begin(
            fullUrl: 'https://img03.4d4y.com/cached.jpg',
            host: 'img03.4d4y.com',
            thumbnail: false,
          )!
          .finish(ImageResult.cached);
      await tester.pumpAndSettle();
      expect(find.text('缓存命中'), findsOneWidget);
      expect(find.text('GET 200'), findsNWidgets(2));
      // Deliberately report the older request last, as with a slow page.
      final imageTime = d.debugHub.images.recent.first.timestamp;
      d.debugHub.onTrace(
        request(
          'member.php',
          imageTime.add(const Duration(seconds: 1)),
          status: 0,
        ),
      );
      d.debugHub.onTrace(
        request(
          'forumdisplay.php',
          imageTime.subtract(const Duration(seconds: 1)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('GET 0'), findsNothing);
      expect(find.text('无响应'), findsOneWidget);
      final positions = [
        'member.php',
        'img03.4d4y.com',
        'forumdisplay.php',
        'viewthread.php',
      ].map((name) => tester.getTopLeft(find.text(name)).dy);
      expect(positions, orderedEquals(positions.toList()..sort()));
      d.debugHub.clearAll(tag: 'HTTP');
      await tester.pumpAndSettle();
      expect(find.text('暂无匹配的 HTTP 请求'), findsOneWidget);

      // AI structured trace dialogue decoding
      await tap(find.text('AI 追踪与沙盒'));
      await tap(find.text('deepseek-chat'));
      expect(find.text('INPUT · SYSTEM'), findsOneWidget);
      expect(find.text('INPUT · USER'), findsOneWidget);
      expect(find.text('OUTPUT PREVIEW'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'AI Run Timeline view expands stages, tool inputs/results, reasoning, Markdown preview, filter/search, and renders cleanly across 3 themes at 320px 1.5x',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = Discuz7Adapter(),
          db = DejavuDatabase(NativeDatabase.memory()),
          scheduler = RequestScheduler();
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
      );
      final d = AppDependencies(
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
        avatarCache: AvatarDiskCache(null),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );

      // Seed a full AiRunTrace with stage, toolCall, and llmTurn (reasoning + toolCalls + Markdown output)
      final now = DateTime.utc(2026, 12, 4, 8, 0);
      final llmEvent = LlmTraceEvent(
        id: 'ev_run_1',
        timestamp: now,
        providerId: 'deepseek',
        model: 'deepseek-reasoner',
        operation: 'genkitStream',
        feature: 'dailyChronicle',
        status: 'completed',
        ttftMs: 180,
        totalDurationMs: 1200,
        chunkCount: 24,
        tokensPerSecond: 32.5,
        estimatedPromptTokens: 420,
        actualUsage: const LlmUsage(
          promptTokens: 400,
          completionTokens: 160,
          cachedTokens: 200,
        ),
        parameterNegotiation: 'responses',
        redactedMessages: '[]',
        outputPreview: '''### [行情异动] Mac Mini M4 低价成交
实测 **3200 元** 入手。''',
        runId: 'run_daily_1',
        stageLabel: 'Stage 2 · 深读成稿',
        protocol: 'responses',
        reasoningPreview: '先核验二手帖价格与楼内反馈，再撰写报刊条目。',
        toolCalls: <LlmTraceToolCall>[
          LlmTraceToolCall(
            id: 'tc_1',
            name: 'sql',
            arguments: '{"query":"SELECT tid, title FROM v_threads LIMIT 5"}',
          ),
        ],
        structuredMessages: <LlmTraceMessage>[
          LlmTraceMessage(role: 'system', content: '你是精装报刊主编'),
          LlmTraceMessage(role: 'user', content: '请整理本期增量'),
        ],
      );
      final runTrace = AiRunTrace(
        runId: 'run_daily_1',
        feature: 'dailyChronicle',
        title: '今日活版增量 · 16:00',
        startedAt: now,
        durationMs: 1520,
        status: 'completed',
        model: 'deepseek-reasoner',
        protocol: 'responses',
        totalPromptTokens: 400,
        totalCompletionTokens: 160,
        totalCachedTokens: 200,
        llmTurnCount: 1,
        toolCallCount: 1,
        spans: <AiTraceSpan>[
          AiTraceSpan(
            id: 'sp_stage0',
            kind: AiTraceSpanKind.stage,
            name: 'Stage 0 · 本地增量扫描',
            startedAt: now,
            durationMs: 80,
            status: 'ok',
            summary: '扫入 142 帖 · 真新 71 · 飙升 19 · 追更 8',
            metrics: const {'totalScanned': 142, 'totalNew': 71},
          ),
          AiTraceSpan(
            id: 'sp_tool1',
            kind: AiTraceSpanKind.toolCall,
            name: 'sql',
            startedAt: now,
            durationMs: 24,
            status: 'ok',
            summary: 'SQL 命中 12 行',
            inputJson: '{"query":"SELECT tid, title FROM v_threads LIMIT 5"}',
            outputJson: '{"ok":true,"row_count":12}',
          ),
          AiTraceSpan(
            id: 'sp_tool2',
            kind: AiTraceSpanKind.toolCall,
            name: 'forum_sync',
            startedAt: now,
            durationMs: 240,
            status: 'ok',
            summary: '已同步 2/2 帖',
            inputJson:
                '{"action":"fetch_thread","thread_ids":["3477894","3477895"]}',
            outputJson: '{"ok":true,"fetched":2,"total":2}',
          ),
          AiTraceSpan(
            id: 'sp_llm1',
            kind: AiTraceSpanKind.llmTurn,
            name: 'Stage 2 · Turn 1',
            startedAt: now,
            durationMs: 1200,
            status: 'completed',
            summary: 'TTFT 180ms · 1200ms',
            llmEvent: llmEvent,
          ),
        ],
        finalOutputPreview: llmEvent.outputPreview,
      );
      d.debugHub.onRunStart(runTrace);
      d.debugHub.onTrace(llmEvent);
      d.debugHub.onRunFinish(runTrace);

      // Verify diagnostic bundle includes aiRuns and stays valid JSON
      final bundleJson = d.debugHub.buildDiagnosticBundle();
      final decoded = jsonDecode(bundleJson) as Map<String, Object?>;
      expect((decoded['aiRuns'] as List), hasLength(1));

      final c = ProviderContainer(
        overrides: [
          debugBuildProvider.overrideWithValue(true),
          appDependenciesProvider.overrideWithValue(d),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: d.secretStore,
            ),
          ),
        ],
      );
      addTearDown(() async {
        c.dispose();
        scheduler.close();
        await adapter.close();
        await db.close();
        await tester.binding.setSurfaceSize(null);
      });

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.pumpAndSettle();
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      for (final theme in [
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        await tester.binding.setSurfaceSize(const Size(320, 920));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(theme),
              home: Builder(
                builder: (ctx) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: const Scaffold(
                    body: SingleChildScrollView(child: DebugWorkbenchPage()),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(find.text('AI 追踪与沙盒'));
        expect(find.text('今日活版增量 · 16:00'), findsOneWidget);
        expect(find.text('Agent VFS 与只读 SQL 沙盒'), findsOneWidget);
        if (theme == DejavuThemeTokens.xuanPaper) {
          // Exercise narrow 320px × 1.5x interactive VFS sandbox (VFS.md, SQL, guard, sh, reset)
          await tap(find.text('预览 /VFS.md'));
          expect(find.textContaining('dejavu-forum-vfs'), findsOneWidget);
          await tap(find.text('热门缓存帖 SQL'));
          expect(find.textContaining('SQL 命中'), findsOneWidget);
          await tap(find.text('安全护栏测试'));
          expect(find.textContaining('compose_draft'), findsWidgets);
          await tap(find.text('根目录'));
          expect(find.textContaining('favorites.tsv'), findsWidgets);
          await tap(find.text('重置 /tmp 与引用表'));
          expect(find.textContaining('已重置会话'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }

      // Expand Run card, Tool span, and LLM Turn span (Reasoning + Markdown toggle)
      await tap(find.text('今日活版增量 · 16:00'));
      expect(find.text('Stage 0 · 本地增量扫描'), findsOneWidget);
      expect(find.text('12 行'), findsOneWidget);
      expect(find.text('同步 2/2 帖'), findsOneWidget);
      await tap(find.text('sql'));
      expect(find.text('INPUT ARGUMENTS'), findsOneWidget);
      expect(find.text('TOOL RESULT'), findsOneWidget);
      await tap(find.text('Stage 2 · Turn 1'));
      await tap(find.text('思考链 Reasoning'));
      expect(find.text('MODEL REASONING CHAIN'), findsOneWidget);
      await tap(find.text('输出预览'));
      await tap(find.text('Markdown 渲染'));
      expect(find.textContaining('Mac Mini M4 低价成交'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Desktop Expanded (1440x960) dual-view, side-by-side Tool I/O & fullscreen inspector walkthrough
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: const Scaffold(
              body: SingleChildScrollView(child: DebugWorkbenchPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.text('AI 追踪与沙盒'));
      expect(find.text('今日活版增量 · 16:00'), findsOneWidget);
      // Feature filter + keyword search (dossiers removed; filter by 追问 then back to 日报)
      await tap(find.text('追问'));
      expect(find.text('没有匹配的运行链路'), findsOneWidget);
      await tap(find.text('日报'));
      expect(find.text('今日活版增量 · 16:00'), findsOneWidget);
      // Switch to Flat LLM view & back to Runs view
      await tap(find.byKey(const Key('debug_ai_view_flat')));
      expect(find.text('deepseek-reasoner'), findsOneWidget);
      await tap(find.byKey(const Key('debug_ai_view_runs')));
      await tap(find.text('今日活版增量 · 16:00'));
      await tap(find.text('全屏检视报告'));
      expect(find.text('Run 复盘 · 今日活版增量 · 16:00'), findsOneWidget);
      await tap(find.text('Markdown 渲染'));
      expect(find.textContaining('AI Run Trace'), findsWidgets);
      await tap(find.text('关闭'));
      expect(tester.takeException(), isNull);

      // Verify Phase 1 Agent VFS / Read-Only SQL / Virtual Shell interactive sandbox
      expect(find.text('Agent VFS 与只读 SQL 沙盒'), findsOneWidget);
      await tap(find.text('预览 /VFS.md'));
      expect(find.textContaining('dejavu-forum-vfs'), findsOneWidget);
      await tap(find.text('安全护栏测试'));
      expect(find.textContaining('compose_draft'), findsWidgets);
      await tap(find.text('根目录'));
      expect(find.textContaining('favorites.tsv'), findsWidgets);

      // Verify DebugHub aiRuns ring capacity (30), live span updates, and known-secret scrubbing
      d.debugHub.configuredSecret = 'custom-secret-xyz';
      d.debugHub.clearAll(tag: 'LLM');
      for (var i = 0; i < 35; i++) {
        d.debugHub.onRunStart(
          AiRunTrace(
            runId: 'cap_$i',
            feature: 'dailyChronicle',
            title: 'Run $i custom-secret-xyz',
            startedAt: DateTime.utc(2026, 12, 7, 10, i),
            status: 'running',
            model: 'test-model',
          ),
        );
      }
      expect(d.debugHub.aiRuns.length, 30);
      expect(d.debugHub.findRun('cap_0'), isNull);
      expect(d.debugHub.findRun('cap_34'), isNotNull);
      expect(
        d.debugHub.findRun('cap_34')!.title,
        isNot(contains('custom-secret-xyz')),
      );
      d.debugHub.onRunSpan(
        'cap_34',
        AiTraceSpan(
          id: 'sp_live',
          kind: AiTraceSpanKind.toolCall,
          name: 'forum_sync',
          startedAt: DateTime.utc(2026, 12, 7, 10, 35),
          durationMs: 50,
          status: 'ok',
          summary: 'custom-secret-xyz ok',
        ),
      );
      expect(d.debugHub.findRun('cap_34')!.toolCallCount, 1);
      expect(
        d.debugHub.findRun('cap_34')!.spans.single.summary,
        isNot(contains('custom-secret-xyz')),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
