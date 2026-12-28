import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/compose/editorial_composer.dart';
import 'package:dejavu/features/compose/smiley_image.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = String.fromEnvironment('SMILEY_OUT');

/// Loopback forum that stores a reply the way 4D4Y does: entities longer than
/// five digits are escaped again, each smiley is drawn five times at most.
class _Forum {
  _Forum(this._server) {
    _server.listen((request) => unawaited(_answer(request)));
  }

  final HttpServer _server;
  String form = '';
  String stored = '';

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/forum/');

  Future<void> _answer(HttpRequest request) async {
    final body = latin1.decode(await request.expand((part) => part).toList());
    final response = request.response;
    if (request.uri.queryParameters['replysubmit'] == 'yes') {
      form = body;
      final raw = RegExp(r'(?:^|&)message=([^&]*)').firstMatch(body)![1]!;
      stored = _store(raw);
      await response.redirect(
        base.resolve('viewthread.php?tid=100&pid=7501&page=1#pid7501'),
        status: HttpStatus.found,
      );
      return;
    }
    response.headers.set('content-type', 'text/html; charset=gbk');
    response.add(
      gbkCodec.encode(
        '<html><body><div id="umenu"><cite>'
        '<a href="space.php?uid=1">reader</a></cite>'
        '<a href="logging.php?action=logout">out</a></div>'
        '<form method="post" id="postform" action="post.php?action=reply'
        '&amp;fid=2&amp;tid=100&amp;extra=&amp;replysubmit=yes">'
        '<input type="hidden" name="formhash" id="formhash" value="00000000" />'
        '<input type="hidden" name="posttime" id="posttime" value="1" />'
        '<textarea name="message" id="e_textarea"></textarea></form>'
        '</body></html>',
      ),
    );
    await response.close();
  }

  static String _store(String field) {
    final bytes = <int>[];
    for (var i = 0; i < field.length; i++) {
      final unit = field[i];
      if (unit == '%') {
        bytes.add(int.parse(field.substring(i + 1, i + 3), radix: 16));
        i += 2;
      } else {
        bytes.add(unit == '+' ? 0x20 : unit.codeUnitAt(0));
      }
    }
    final seen = <String, int>{};
    return gbkCodec
        .decode(bytes)
        .replaceAll('&', '&amp;')
        .replaceAllMapped(RegExp(r'&amp;(#\d{3,5};)'), (m) => '&${m[1]}')
        .replaceAllMapped(DiscuzSmilies.pattern, (m) {
          final smiley = DiscuzSmilies.byCode(m[0]!)!;
          final count = seen.update(smiley.id, (n) => n + 1, ifAbsent: () => 1);
          return count > DiscuzSmilies.maxPerSmiley
              ? m[0]!
              : '<img src="${smiley.url}" smilieid="${smiley.id}" border="0" '
                    'alt="" />';
        });
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('smilies and emoji from the panel to the post', (tester) async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    final forum = _Forum(server);
    final adapter = Discuz7Adapter(baseUri: forum.base);
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler();
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
    );
    final dir = await Directory.systemTemp.createTemp('smiley-walk');
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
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
      avatarCache: AvatarDiskCache(dir),
      networkPolicy: NetworkPolicyMonitor(
        check: () async => const [ConnectivityResult.wifi],
        changes: const Stream.empty(),
      ),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: dir.path,
    );
    addTearDown(() async {
      await server.close(force: true);
      scheduler.close();
      deps.disposeImages();
      await adapter.close();
      await db.close();
      await dir.delete(recursive: true);
    });

    final capture = GlobalKey();
    Future<void> settle([int ms = 500]) async {
      for (var spent = 0; spent < ms; spent += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) async {
      await settle();
      expect(tester.takeException(), isNull, reason: name);
      debugPrint('SMILEY $name');
      if (_out.isEmpty) return;
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await Directory(_out).create(recursive: true);
      await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    }

    Future<void> show(DejavuThemeTokens tokens, Widget child) =>
        tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              appDependenciesProvider.overrideWithValue(deps),
              appSettingsProvider.overrideWith(
                () => AppSettingsController(
                  prefs: prefs,
                  initialSecretStore: deps.secretStore,
                ),
              ),
            ],
            child: RepaintBoundary(
              key: capture,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: DejavuThemeFactory.materialTheme(tokens),
                home: Scaffold(body: child),
              ),
            ),
          ),
        );

    final submitted = <PostSubmitResult>[];
    Widget composer({required bool phone}) => EditorialComposerWorkspace(
      kind: ComposeDraftKind.reply,
      boardId: '2',
      boardName: 'Discovery',
      threadId: '100',
      threadTitle: 'Balcony',
      isMobile: phone,
      compact: phone,
      onToggleExpand: () {},
      onClose: () {},
      onSubmitted: submitted.add,
    );
    final body = find.byKey(const Key('composer_markdown_input'));
    final button = find.byKey(const Key('composer_toolbar_smilies_btn'));
    Finder cell(String item) => find.byKey(ValueKey('smiley_$item'));

    // The phone dock in each palette.
    for (final (name, tokens) in [
      ('paper', DejavuThemeTokens.xuanPaper),
      ('pine', DejavuThemeTokens.songYan),
    ]) {
      await show(
        tokens,
        Center(
          child: SizedBox(
            width: 380,
            child: LayoutBuilder(
              builder: (_, bounds) => Align(
                alignment: Alignment.bottomCenter,
                child: MobileReplyDock(
                  isWide: false,
                  isExpanded: false,
                  availableBodyHeight: bounds.maxHeight,
                  onCollapse: () {},
                  child: composer(phone: true),
                ),
              ),
            ),
          ),
        ),
      );
      await settle();
      await tester.enterText(body, '桌面上那只猴子 {:2_43:} 和 :lol: 都在');
      await tester.tap(button);
      await snap('01-phone-$name');
    }

    await show(DejavuThemeTokens.xuanQi, composer(phone: false));
    await settle();
    await tester.enterText(body, '确实好用');
    await tester.tap(button);
    await settle();
    await tester.tap(cell(':lol:'));
    await tester.tap(find.text('呆呆男'));
    await settle(200);
    await tester.tap(cell('{:3_68:}'));
    await snap('02-desktop-set');
    await tester.tap(find.text('Emoji'));
    await settle(200);
    await tester.tap(cell('👍'));
    await tester.tap(cell('😂'));
    await tester.tap(cell('✌️'));
    await snap('03-desktop-emoji');
    final typed = tester.widget<TextField>(body).controller!.text;
    expect(typed, '确实好用:lol:{:3_68:}👍😂✌️');
    expect(
      find.descendant(of: body, matching: find.byType(SmileyImage)),
      findsNWidgets(2),
    );

    await tester.tap(find.byKey(const Key('composer_submit_button')));
    for (var i = 0; i < 100 && submitted.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(submitted.single.postId, '7501');
    expect(forum.form, contains('%26%23128077%3B%26%23128514%3B'));
    expect(forum.stored, contains('&amp;#128514;'));

    // What the forum returns reads the same as what was typed.
    final read = DiscuzContentParser.parseRawHtml(forum.stored).content;
    expect(
      [
        for (final inline in (read.blocks.single as TextBlock).inlines)
          switch (inline) {
            TextRun(:final text) => text,
            EmojiInline(:final code) => DiscuzSmilies.byId(code)!.code,
            _ => '?',
          },
      ].join(),
      typed,
    );
    await show(
      DejavuThemeTokens.xuanPaper,
      Padding(
        padding: const EdgeInsets.all(32),
        child: PostContentView(
          content: read,
          postId: '7501',
          onLocatePost: (_) {},
          onOpenImage: (_, _) {},
        ),
      ),
    );
    await snap('04-read-back');
    expect(find.byType(SmileyImage), findsNWidgets(2));
    debugPrint('SMILEY_OK');
  });
}
