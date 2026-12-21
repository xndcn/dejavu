import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/debug/image_trace.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

import '../../../packages/discuz7_adapter/test/support/replay_cdn.dart';

// Only byte counts and phase durations come from the captures. No stored
// pictures, URLs, endpoint identifiers, cookies or external connections.
const _full = 86897;
const _prefix = 80622;
const _fast = (tcpMs: 198, tlsMs: 207, pop: 'HKG');
const _slow = (tcpMs: 603, tlsMs: 358, pop: 'LAX');
const _trace = bool.fromEnvironment('DEJAVU_REPLAY_REPORT');

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Uint8List _png(int size) {
  final sample = im.Image(width: 32, height: 32, textData: {'Padding': 'a'});
  final base = im.encodePng(sample);
  sample.textData!['Padding'] = 'a' * (size - base.length + 1);
  final bytes = im.encodePng(sample);
  expect(bytes.length, size);
  return bytes;
}

enum _Case {
  tls,
  lateAlternate,
  resume,
  ignored,
  isolated,
  mixed,
  shared,
  exhausted,
}

Future<void> _run(_Case scenario) async {
  final dir = await Directory.systemTemp.createTemp('dejavu-replay-');
  final log = ImageTraceLog()..network = () => ImageNetwork.mobile;
  final handshake = scenario == _Case.tls || scenario == _Case.lateAlternate;
  final blocked = switch (scenario) {
    _Case.tls || _Case.lateAlternate => 0,
    _Case.mixed => 3,
    _Case.shared => 4,
    _ => 1,
  };
  final count = handshake || blocked > 1 || scenario == _Case.isolated ? 4 : 1;
  final sizes = handshake
      ? [92996, 96889, 24793, 42779]
      : [_full, 92996, 24793, 42779];
  final files = [for (final size in sizes.take(count)) _png(size)];
  final sources = [
    for (var i = 0; i < count; i++)
      ForumImageSource(
        'https://cdn.invalid/original-$i.png',
        thumbUrl: 'https://cdn.invalid/$i.png',
      ),
  ];
  ImageTrace row(int i) => log.recent.singleWhere(
    (t) => t.key == ForumImageStore.fileKey(sources[i].fullUrl).substring(0, 8),
  );
  int index(String path) => int.parse(path.substring(1, path.indexOf('.')));
  final attempts = List.filled(count, 0);
  final ready = Completer<void>();
  final exact = scenario == _Case.resume || scenario == _Case.ignored;
  final cdn = ReplayCdn(
    singleAnswerFirst: scenario == _Case.lateAlternate,
    paths: handshake
        ? [(tcpMs: 348, tlsMs: null, pop: 'LAX'), _fast]
        : [exact ? _slow : _fast],
    timing: (uri) => row(index(uri.path)).currentAttempt!.timing,
    serve: (get) async {
      final i = index(get.path);
      final file = files[i];
      final first = ++attempts[i] == 1;
      if (!ready.isCompleted && attempts.every((n) => n >= 1)) ready.complete();
      await ready.future;
      final prefix = i == 0 ? _prefix : 8192;
      final stalls = i < blocked;
      if (first) {
        await _wait(exact ? 355 : 213);
        get.headersFor(file.length);
        if (!stalls) {
          get.write(file.sublist(0, 4096));
          await _wait(430);
          get.write(file.sublist(4096), end: true);
          return;
        }
        if (exact) {
          // 1,468 + 4,159 + the real six-second app timeout.
          get.write(file.sublist(0, 16384));
          await _wait(1468);
          get.write(file.sublist(16384, 32768));
          await _wait(4159);
          get.write(file.sublist(32768, prefix));
        } else {
          get.write(file.sublist(0, prefix));
        }
        // Leave the stream open. Dio, not the fixture, must time out.
        return;
      }
      await _wait(213);
      final from = scenario == _Case.ignored ? 0 : prefix;
      get.headersFor(file.length, offset: from);
      if (scenario == _Case.exhausted) {
        get.write(file.sublist(from, from + 128));
        return;
      }
      get.write(file.sublist(from), end: true);
    },
  );
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10)))
    ..httpClientAdapter = cdn;
  final store = ForumImageStore(dir, dio: dio, traces: log);
  try {
    await store.ready;
    final watch = cdn.clock..start();
    final result = await Future.wait([
      for (final source in sources) store.ensureThumbnail(source),
    ]);
    watch.stop();
    final requests = cdn.requests;
    final retry = requests
        .where((r) => r.headers.containsKey('range'))
        .toList();
    final bytes = log.recent.fold<int>(0, (n, t) => n + t.totalReceivedBytes);
    if (_trace) {
      final report = {
        'case': scenario.name,
        'elapsedMs': watch.elapsedMilliseconds,
        'ready': result.nonNulls.length,
        'dialsMs': cdn.dials,
        'gets': requests.length,
        'getStartsMs': [for (final request in requests) request.atMs],
        'rangeGets': retry.length,
        'receivedBytes': bytes,
        'images': [for (var i = 0; i < count; i++) row(i).toJson()],
      };
      stdout.writeln('REPLAY ${jsonEncode(report)}');
    }

    final failed = scenario == _Case.exhausted;
    final retries = blocked;
    expect(requests, hasLength(count + retries));
    expect(retry, hasLength(retries));
    expect(requests.every((r) => r.headers[':method'] == 'GET'), isTrue);
    expect(
      requests
          .where((r) => !retry.contains(r))
          .map((r) => r.connection)
          .toSet(),
      {1},
    );
    expect(result.nonNulls, hasLength(failed ? 0 : count));
    expect(dir.listSync().where((f) => f.path.endsWith('.part')), isEmpty);
    for (var i = 0; i < count; i++) {
      final t = row(i);
      if (failed) {
        expect(t.result, ImageResult.failed);
        expect(store.cached(sources[i].thumbUrl!), isNull);
        expect(dir.listSync().where((f) => f.path.endsWith('.image')), isEmpty);
      } else {
        expect(t.result, ImageResult.ready);
        expect(await result[i]!.file.readAsBytes(), files[i]);
      }
      expect(t.attempts.last.timing.protocol, '2');
      if (scenario == _Case.lateAlternate) {
        expect(t.attempts, hasLength(2));
        final failed = t.attempts.first;
        expect(failed.timing.errorType, 'connectionTimeout');
        expect(failed.phase, 'tls');
        expect(failed.bytes, 0);
        expect(failed.timing.cdnPop, isNull);
        expect(failed.timing.protocol, isNull);
        final success = t.attempts.last;
        expect(success.timing.cdnPop, 'HKG');
        expect(
          success.timing.connections.single.routeSelection!['reason'],
          'avoidDeferred',
        );
        continue;
      }
      if (t.attempts.length == 1) continue;
      final first = t.attempts.first;
      final last = t.attempts.last;
      final prefix = i == 0 ? _prefix : 8192;
      final request = retry.singleWhere((r) => index(r.path) == i);
      expect(t.attempts, hasLength(2));
      expect(request.headers['if-range'], ReplayGet.tag);
      expect(request.headers['range'], 'bytes=$prefix-');
      expect(first.timing.errorType, 'receiveTimeout');
      expect(first.phase, 'body');
      expect(first.writtenBytes, prefix);
      expect(first.remainingBytes, files[i].length - prefix);
      final h = first.timing.connections.single.http2!;
      if (scenario == _Case.isolated) {
        expect(h['failureScope'], 'stream');
        expect(request.connection, 1);
        expect(
          cdn.dials,
          hasLength(1),
          reason: 'A healthy sibling rules out a session-wide stall',
        );
      } else {
        expect(request.connection, 2);
        expect(
          h['standbyConnectionId'],
          last.timing.connections.single.connectionId,
        );
        expect(h['failureScope'], 'suspectedConnection');
      }
      expect(last.resumedFromBytes, scenario == _Case.ignored ? 0 : prefix);
      expect(last.status, scenario == _Case.ignored ? 200 : 206);
      expect(
        last.bytes,
        failed ? 128 : files[i].length - last.resumedFromBytes,
      );
      expect(jsonEncode(t.toJson()), isNot(contains(ReplayGet.tag)));
    }
    final total = files.fold<int>(0, (n, b) => n + b.length);
    expect(
      bytes,
      failed
          ? _prefix + 128
          : total + (scenario == _Case.ignored ? _prefix : 0),
    );
    if (scenario == _Case.lateAlternate) {
      expect(cdn.dials, hasLength(3));
    }
    if (scenario == _Case.tls) {
      expect(cdn.dials, hasLength(2));
      expect(
        log.recent.every((t) => t.attempts.single.timing.cdnPop == 'HKG'),
        isTrue,
      );
      expect(
        log.recent.where(
          (t) => t.attempts.single.toJson()['joinedHandshake'] == true,
        ),
        hasLength(3),
      );
    }
  } finally {
    store.dispose();
    dio.close(force: true);
    await cdn.dispose();
    await dir.delete(recursive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'mobile CDN replay with real Dio timeouts, HTTP/2 frames and disk verification',
    () async {
      // Keep the full 6 s / 10 s timers without adding up all eight waits.
      await Future.wait(
        _Case.values.map((scenario) async {
          try {
            await _run(scenario);
          } catch (error, stack) {
            Error.throwWithStackTrace(
              StateError('${scenario.name}: $error'),
              stack,
            );
          }
        }),
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
