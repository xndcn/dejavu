import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/compose/editorial_composer.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = String.fromEnvironment('COMPOSE_SEND_OUT');
const _text = 'Mint and leek both survived the winter, photos attached.';

/// Loopback forum with a slow uplink. The production adapter, transport,
/// timers and storage run unchanged. No request leaves the device.
class _Forum {
  _Forum(this._server) {
    _server.listen(_accept);
  }

  static const bytesPerSecond = 330 << 10;
  final ServerSocket _server;
  final _sockets = <Socket>[];
  int uploads = 0;
  int replies = 0;
  int checks = 0;

  /// Store the next reply, and tell the client about it.
  bool stores = true;
  bool answers = true;
  bool _stored = false;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/forum/');

  void _accept(Socket socket) {
    _sockets.add(socket);
    // A small receive window keeps the kernel from hiding the pacing.
    socket.setRawOption(
      RawSocketOption.fromInt(RawSocketOption.levelSocket, 8, 32 << 10),
    );
    unawaited(socket.done.then((_) {}, onError: (Object _) {}));
    final head = BytesBuilder();
    var target = '';
    int? expected;
    var body = 0;
    late StreamSubscription<Uint8List> sub;
    sub = socket.listen((data) {
      if (expected == null) {
        head.add(data);
        final text = String.fromCharCodes(head.toBytes());
        final end = text.indexOf('\r\n\r\n');
        if (end < 0) return;
        target = text.split(' ')[1];
        final length = RegExp(
          r'content-length: (\d+)',
          caseSensitive: false,
        ).firstMatch(text);
        expected = int.parse(length?.group(1) ?? '0');
        body = head.length - end - 4;
      } else {
        body += data.length;
      }
      if (body >= expected!) {
        _reply(socket, target);
      } else {
        sub.pause(
          Future<void>.delayed(
            Duration(microseconds: data.length * 1000000 ~/ bytesPerSecond),
          ),
        );
      }
    }, onError: (Object _) {});
  }

  void _reply(Socket socket, String target) {
    if (target.contains('action=swfupload')) {
      uploads++;
      _send(socket, 'DISCUZUPLOAD|0|${88000 + uploads}|1');
    } else if (target.contains('replysubmit=yes')) {
      replies++;
      _stored = stores;
      if (!answers) return socket.destroy();
      _send(
        socket,
        '',
        location: 'viewthread.php?tid=100&pid=7501&page=1#pid7501',
      );
    } else if (target.contains('my.php')) {
      checks++;
      _send(socket, _page(_myPosts()));
    } else {
      _send(socket, _page(_form));
    }
  }

  void _send(Socket socket, String body, {String? location}) => socket.write(
    'HTTP/1.1 ${location == null ? '200 OK' : '302 Found'}\r\n'
    '${location == null ? '' : 'Location: $location\r\n'}'
    'Content-Type: text/html; charset=gbk\r\n'
    'Content-Length: ${body.length}\r\nConnection: close\r\n\r\n$body',
  );

  static String _page(String body) =>
      '<html><body><div id="umenu"><cite><a href="space.php?uid=1">reader</a>'
      '</cite><a href="logging.php?action=logout">out</a></div>$body'
      '</body></html>';

  static final String _form =
      '<form method="post" id="postform" '
      'action="post.php?action=reply&amp;fid=2&amp;tid=100&amp;extra=&amp;replysubmit=yes">'
      '<input type="hidden" name="formhash" id="formhash" value="00000000" />'
      '<input type="hidden" name="posttime" id="posttime" '
      'value="${DateTime.now().millisecondsSinceEpoch ~/ 1000}" />'
      '<textarea name="message" id="e_textarea"></textarea></form>'
      '<form name="imgattachform" id="imgattachform" method="post" '
      'action="misc.php?action=swfupload&amp;operation=upload&amp;simple=1&amp;type=image">'
      '<input type="hidden" name="uid" value="1" />'
      '<input type="hidden" name="hash" value="fixture" /></form>';

  String _myPosts() {
    String row(String tid, String pid, String excerpt, DateTime at) {
      final shown = at.toUtc().add(const Duration(hours: 8));
      final date =
          '${shown.year}-${shown.month}-${shown.day} '
          '${shown.hour}:${'${shown.minute}'.padLeft(2, '0')}';
      final link = 'redirect.php?goto=findpost&amp;pid=$pid&amp;ptid=$tid';
      return '<tr><td class="folder"><a href="$link"></a></td>'
          '<td class="icon"></td><th><a href="$link">Balcony</a></th>'
          '<td class="forum"><a href="forumdisplay.php?fid=2">Discovery</a></td>'
          '<td class="nums">&#27491;&#24120;</td>'
          '<td class="lastpost"><em>$date</em></td></tr>'
          '<tr><td class="folder"></td><td class="icon"></td>'
          '<th colspan="4" class="lighttxt">$excerpt</th></tr>';
    }

    final now = DateTime.now();
    return '<table class="datatable"><tbody>'
        '${_stored ? row('100', '7501', _text, now) : ''}'
        '${row('90', '7001', 'an older reply', now.subtract(const Duration(days: 3)))}'
        '</tbody></table>';
  }

  Future<void> close() async {
    for (final socket in _sockets) {
      socket.destroy();
    }
    await _server.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('slow image upload, lost answers and resending', (tester) async {
    final forum = _Forum(await ServerSocket.bind('127.0.0.1', 0));
    final adapter = Discuz7Adapter(baseUri: forum.base);
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler();
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
    );
    final dir = await Directory.systemTemp.createTemp('compose-send-walk');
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
      await forum.close();
      scheduler.close();
      deps.disposeImages();
      await adapter.close();
      await db.close();
      await dir.delete(recursive: true);
    });

    // Noise does not compress, so the file is a real 3 MB.
    final noise = img.Image(width: 1180, height: 1180);
    final random = math.Random(1);
    for (final pixel in noise) {
      pixel.setRgb(random.nextInt(256), random.nextInt(256), pixel.x ~/ 4);
    }
    final photo = File('${dir.path}/balcony.png')
      ..writeAsBytesSync(img.encodePng(noise, level: 1));
    final photoBytes = photo.lengthSync();

    final capture = GlobalKey();
    final submitted = <PostSubmitResult>[];
    final status = find.byKey(const Key('composer_send_status_text'));
    final send = find.byKey(const Key('composer_submit_button'));
    final watch = Stopwatch()..start();

    String statusText() => status.evaluate().isEmpty
        ? '-'
        : tester.widget<Text>(status).data ?? '';

    Future<void> snap(String name) async {
      debugPrint(
        'COMPOSE SEND $name @${watch.elapsedMilliseconds}ms · ${statusText()} '
        '· uploads ${forum.uploads} replies ${forum.replies} '
        'checks ${forum.checks}',
      );
      expect(tester.takeException(), isNull, reason: name);
      if (_out.isEmpty) return;
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await Directory(_out).create(recursive: true);
      await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    }

    Future<void> waitFor(String name, bool Function() ready) async {
      for (var i = 0; i < 400; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 50));
      }
      await snap('timeout-$name');
      fail('Timed out: $name (${statusText()})');
    }

    Future<void> open(
      int run, {
      bool image = false,
      DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
    }) async {
      final now = DateTime.now().toUtc();
      final draft = ComposeDraft(
        id: ComposeDraft.replyDraftId(adapter.siteId, '100'),
        siteId: adapter.siteId,
        kind: ComposeDraftKind.reply,
        boardId: '2',
        boardName: 'Discovery',
        threadId: '100',
        threadTitle: 'Balcony',
        subject: '',
        markdownBody: _text,
        attachments: [
          if (image)
            ComposeAttachment(
              localId: 'p1',
              filePath: photo.path,
              filename: 'balcony.png',
              sizeBytes: photoBytes,
            ),
        ],
        updatedAt: now,
        createdAt: now,
      );
      await ComposeDraftStore(db).upsertDraft(draft);
      await tester.pumpWidget(
        ProviderScope(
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
              home: Scaffold(
                body: SafeArea(
                  child: EditorialComposerWorkspace(
                    key: ValueKey(run),
                    kind: ComposeDraftKind.reply,
                    boardId: '2',
                    boardName: 'Discovery',
                    threadId: '100',
                    threadTitle: 'Balcony',
                    isMobile: Platform.isAndroid,
                    initialDraft: draft,
                    onSubmitted: submitted.add,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await waitFor(
        'form ready',
        () => find.textContaining('校验表单').evaluate().isEmpty,
      );
    }

    Future<ComposeDraft?> saved() => ComposeDraftStore(
      db,
    ).getDraft(ComposeDraft.replyDraftId(adapter.siteId, '100'));

    // 1. About nine seconds of upload, longer than the former budget.
    await open(1, image: true);
    await snap('01-ready');
    final started = watch.elapsedMilliseconds;
    await tester.tap(send);
    final percents = <int>{};
    await waitFor('upload', () {
      final shown = RegExp(r'(\d+)%').firstMatch(statusText());
      if (shown != null) percents.add(int.parse(shown.group(1)!));
      return percents.any((p) => p >= 45);
    });
    await snap('02-uploading');
    await waitFor('submitted', () {
      final shown = RegExp(r'(\d+)%').firstMatch(statusText());
      if (shown != null) percents.add(int.parse(shown.group(1)!));
      return submitted.isNotEmpty;
    });
    final took = watch.elapsedMilliseconds - started;
    debugPrint('COMPOSE SEND $photoBytes bytes in $took ms, $percents');
    expect(took, greaterThan(8000));
    final steps = [0, ...percents, 100]..sort();
    for (var i = 1; i < steps.length; i++) {
      expect(steps[i] - steps[i - 1], lessThan(30), reason: '$steps');
    }
    expect(forum.checks, 0);
    expect(await saved(), isNull);

    // 2. The forum stored the reply but the connection dropped.
    forum.answers = false;
    await open(2, tokens: DejavuThemeTokens.songYan);
    await tester.tap(send);
    await waitFor('found', () => submitted.length == 2);
    await snap('03-found');
    expect(submitted.last.postId, '7501');
    expect((forum.replies, forum.checks), (2, 1));
    expect(await saved(), isNull);

    // 3. Neither stored nor answered: say so, then resend.
    forum.stores = false;
    await open(3, tokens: DejavuThemeTokens.xuanQi);
    await tester.tap(send);
    await waitFor('checking', () => statusText().contains('核对'));
    await snap('04-checking');
    await waitFor('not found', () => find.text('重新发送').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await snap('05-not-found');
    expect((await saved())?.markdownBody, _text);
    forum
      ..stores = true
      ..answers = true;
    await tester.tap(find.text('重新发送'));
    await waitFor('resent', () => submitted.length == 3);
    expect(forum.replies, 4);
    await snap('06-resent');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
