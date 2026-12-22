import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/debug/image_trace.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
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
  sustainedStalls,
  headerStall,
  firstChunk,
  trickle,
  overall,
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
  final slowSuccess = scenario == _Case.sustainedStalls;
  final handshake = scenario == _Case.tls || scenario == _Case.lateAlternate;
  final layered =
      scenario == _Case.headerStall ||
      scenario == _Case.firstChunk ||
      scenario == _Case.trickle ||
      scenario == _Case.overall;
  final blocked = switch (scenario) {
    _Case.tls ||
    _Case.lateAlternate ||
    _Case.sustainedStalls ||
    _Case.headerStall ||
    _Case.firstChunk ||
    _Case.trickle ||
    _Case.overall => 0,
    _Case.mixed => 3,
    _Case.shared => 4,
    _ => 1,
  };
  // The second image is an independent control to observe the next route.
  final count = slowSuccess
      ? 2
      : handshake || blocked > 1 || scenario == _Case.isolated
      ? 4
      : 1;
  final sizes = slowSuccess
      ? [29152, 1024]
      : layered
      ? [29152]
      : handshake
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
    dnsMs: slowSuccess ? 30 : 0,
    // The losing IPv6 handshake was interrupted. Its completion time and POP
    // cannot be inferred. ALT is synthetic and used only for the control GET.
    ipv6Paths: slowSuccess
        ? const [
            (tcpMs: 233, tlsMs: null, pop: 'UNK'),
            (tcpMs: 233, tlsMs: null, pop: 'UNK'),
          ]
        : const [],
    paths: slowSuccess
        ? const [
            (tcpMs: 310, tlsMs: 344, pop: 'LAX'),
            (tcpMs: 100, tlsMs: 100, pop: 'ALT'),
          ]
        : handshake
        ? [(tcpMs: 348, tlsMs: null, pop: 'LAX'), _fast]
        : [exact ? _slow : _fast],
    timing: (uri) => row(index(uri.path)).currentAttempt!.timing,
    serve: (get) async {
      final i = index(get.path);
      final file = files[i];
      int requestedOffset() => switch (get.headers['range']) {
        final raw? =>
          int.tryParse(
                RegExp(r'^bytes=([0-9]+)-$').firstMatch(raw)?.group(1) ?? '',
              ) ??
              0,
        null => 0,
      };
      if (layered) {
        final first = ++attempts[i] == 1;
        if (scenario == _Case.headerStall) {
          if (first) return;
          await _wait(20);
          get.headersFor(file.length);
          get.write(file, end: true);
        } else if (scenario == _Case.firstChunk) {
          if (first) {
            await _wait(20);
            get.headersFor(file.length);
            return;
          }
          await _wait(20);
          get.headersFor(file.length);
          get.write(file, end: true);
        } else if (scenario == _Case.trickle) {
          if (first) {
            await _wait(20);
            get.headersFor(file.length);
            for (var offset = 0; offset < 512 * 8; offset += 512) {
              get.write(file.sublist(offset, offset + 512));
              await _wait(100);
            }
            return;
          }
          await _wait(20);
          final from = requestedOffset();
          get.headersFor(file.length, offset: from);
          get.write(file.sublist(from), end: true);
        } else {
          if (first) {
            await _wait(20);
            get.headersFor(file.length);
            for (var offset = 0; offset < 64 * 8; offset += 64) {
              get.write(file.sublist(offset, offset + 64));
              await _wait(100);
            }
            return;
          }
          await _wait(20);
          final from = requestedOffset();
          get.headersFor(file.length, offset: from);
          get.write(file.sublist(from), end: true);
        }
        return;
      }
      if (slowSuccess) {
        if (i == 0 && get.pop == 'LAX') {
          await _wait(698);
          get.headersFor(file.length, ageSeconds: 20136);
          await _wait(2682);
          for (var start = 0; start < 24576; start += 8192) {
            if (start > 0) await _wait(1);
            get.write(file.sublist(start, start + 8192));
          }
          await _wait(1227);
          get.write(file.sublist(24576), end: true);
        } else {
          get.headersFor(file.length);
          get.write(file, end: true);
        }
        return;
      }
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
      final from = scenario == _Case.ignored ? 0 : requestedOffset();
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
  final store = ForumImageStore(
    dir,
    dio: dio,
    traces: log,
    thumbnailTimeout:
        scenario == _Case.headerStall || scenario == _Case.firstChunk
        ? const Duration(milliseconds: 400)
        : const Duration(seconds: 6),
    thumbnailTimeouts: switch (scenario) {
      _Case.trickle => const RequestTimeouts(
        overall: Duration(seconds: 5),
        lowSpeedWindow: Duration(milliseconds: 300),
        minBytesPerSecond: 20000,
      ),
      _Case.overall => const RequestTimeouts(
        overall: Duration(milliseconds: 600),
      ),
      _ => RequestTimeouts.thumbnail,
    },
  );
  try {
    await store.ready;
    final watch = cdn.clock..start();
    final result = slowSuccess
        ? [for (final source in sources) await store.ensureThumbnail(source)]
        : await Future.wait([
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
    final rangeRetries =
        blocked +
        (scenario == _Case.trickle || scenario == _Case.overall ? 1 : 0);
    final extraNonRange =
        slowSuccess ||
            scenario == _Case.headerStall ||
            scenario == _Case.firstChunk
        ? 1
        : 0;
    expect(requests, hasLength(count + rangeRetries + extraNonRange));
    expect(retry, hasLength(rangeRetries));
    expect(requests.every((r) => r.headers[':method'] == 'GET'), isTrue);
    final plainConnections = requests
        .where((r) => !retry.contains(r))
        .map((r) => r.connection)
        .toSet();
    if (slowSuccess ||
        scenario == _Case.headerStall ||
        scenario == _Case.firstChunk) {
      expect(plainConnections, hasLength(2));
    } else {
      expect(plainConnections, {1});
    }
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
      if ((slowSuccess || layered) && i == 0) continue;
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
      final stopped = first.writtenBytes;
      final request = retry.singleWhere((r) => index(r.path) == i);
      expect(t.attempts, hasLength(2));
      expect(request.headers['if-range'], ReplayGet.tag);
      expect(request.headers['range'], 'bytes=$stopped-');
      expect(first.timing.errorType, 'receiveTimeout');
      expect(first.phase, 'body');
      expect(first.writtenBytes, stopped);
      expect(first.remainingBytes, files[i].length - stopped);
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
        expect(h['failureScope'], 'suspectedConnection');
        if (h['standbyConnectionId'] case final standby?) {
          expect(standby, last.timing.connections.single.connectionId);
        } else {
          expect(
            first.timing.connections.single.connectionId,
            isNot(last.timing.connections.single.connectionId),
          );
        }
      }
      expect(last.resumedFromBytes, scenario == _Case.ignored ? 0 : stopped);
      expect(last.status, scenario == _Case.ignored ? 200 : 206);
      expect(
        last.bytes,
        failed ? 128 : files[i].length - last.resumedFromBytes,
      );
      expect(jsonEncode(t.toJson()), isNot(contains(ReplayGet.tag)));
    }
    final total = files.fold<int>(0, (n, b) => n + b.length);
    final duplicated = !failed && scenario == _Case.ignored
        ? row(0).attempts.first.writtenBytes
        : 0;
    expect(bytes, failed ? _prefix + 128 : total + duplicated);
    if (scenario == _Case.lateAlternate) {
      expect(cdn.dials, hasLength(3));
    }
    if (layered) {
      final t = row(0);
      expect(t.attempts, hasLength(2));
      final first = t.attempts.first;
      final last = t.attempts.last;
      final expectedKind = switch (scenario) {
        _Case.headerStall => 'responseHeaders',
        _Case.firstChunk => 'firstChunk',
        _Case.trickle => 'lowSpeed',
        _ => 'overall',
      };
      expect(first.timing.errorType, 'receiveTimeout');
      expect(first.toJson()['timeoutKind'], expectedKind);
      expect(
        last.status,
        scenario == _Case.trickle || scenario == _Case.overall ? 206 : 200,
      );
      if (scenario == _Case.headerStall) {
        expect(first.phase, 'headers');
        expect(first.bytes, 0);
        expect(last.resumedFromBytes, 0);
      } else if (scenario == _Case.firstChunk) {
        expect(first.phase, 'firstChunk');
        expect(first.bytes, 0);
        expect(last.resumedFromBytes, 0);
      } else {
        final stopped = first.writtenBytes;
        expect(stopped, greaterThan(0));
        expect(first.phase, 'body');
        final request = retry.single;
        expect(request.headers['if-range'], ReplayGet.tag);
        expect(request.headers['range'], 'bytes=$stopped-');
        expect(last.resumedFromBytes, stopped);
        expect(last.bytes, files[0].length - stopped);
        if (scenario == _Case.overall) {
          expect(
            last.timing.connections.single.connectionId,
            first.timing.connections.single.connectionId,
          );
          expect(
            first.timing.connections.single.http2,
            isNot(contains('retireReason')),
          );
        }
      }
      expect(jsonEncode(t.toJson()), isNot(contains(ReplayGet.tag)));
    }
    if (slowSuccess) {
      final attempts = row(0).attempts;
      expect(attempts, hasLength(2));
      final failedAttempt = attempts.first;
      final primary = attempts.last;
      final next = row(1).attempts.single;
      final timing = primary.timing;
      final hop = timing.connections.single;
      final info = primary.toJson();
      final failedInfo = failedAttempt.toJson();
      final failedHop = failedAttempt.timing.connections.single;
      expect(failedAttempt.timing.errorType, 'receiveTimeout');
      expect(failedAttempt.phase, 'firstChunk');
      expect(failedAttempt.bytes, 0);
      expect(failedAttempt.writtenBytes, 0);
      expect(failedAttempt.remainingBytes, 29152);
      expect(failedHop.http2, containsPair('stallTimedOut', true));
      expect(failedHop.http2!['stallTimeoutMs'], inInclusiveRange(2000, 5000));
      expect(failedHop.http2, containsPair('streamCompleted', false));
      expect(failedHop.http2, containsPair('health', 'degraded'));
      expect(failedHop.http2, containsPair('retireReason', 'sustainedStalls'));
      expect(
        failedHop.http2,
        containsPair('failureScope', 'suspectedConnection'),
      );
      expect(failedHop.routeSelection, containsPair('candidateCount', 4));
      expect(failedInfo['tcpAttempts'], {'ipv4': 1, 'ipv6': 1});
      final stalls = failedInfo['stalls']! as Map<String, Object?>;
      expect(stalls['count'], 1);
      final longest = stalls['longest']! as List<Map<String, Object?>>;
      expect(longest.single['afterBytes'], 0);
      expect(longest.single['endedBy'], 'receiveTimeout');
      expect(primary.status, 200);
      expect(primary.bytes, 29152);
      expect(primary.writtenBytes, 29152);
      expect(primary.remainingBytes, 0);
      expect(timing.cdnPop, 'ALT');
      expect(
        info['response'],
        containsPair('cdn', containsPair('cacheStatus', 'HIT')),
      );
      expect(hop.connectionId, isNot(failedHop.connectionId));
      expect(hop.peerId, isNot(failedHop.peerId));
      final reason = hop.routeSelection!['reason'];
      expect(
        reason,
        anyOf('standbyReuse', 'avoidDeferred', 'handshakeWinner', 'dnsOrder'),
      );
      if (reason == 'avoidDeferred') {
        final deferred =
            hop.routeSelection!['deferredCandidates']!
                as List<Map<String, Object?>>;
        expect(deferred.single, containsPair('peerId', failedHop.peerId));
        expect(deferred.single, containsPair('reason', 'stalled'));
      }
      expect(
        cdn.routes.estimate('https://cdn.invalid', failedHop.peerId!).failures,
        0,
      );
      expect(
        cdn.routes
            .estimate('https://cdn.invalid', failedHop.peerId!)
            .remainingMs,
        greaterThan(290000),
      );
      expect(next.timing.connections.single.connectionId, hop.connectionId);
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
    } else if (slowSuccess) {
      // Stalled LAX handshake + one migrated fast connection.
      expect(watch.elapsedMilliseconds, lessThan(6500));
    } else if (scenario == _Case.lateAlternate) {
      // Adaptive handshake cap replaces the fixed twelve-second stall.
      expect(requests.first.atMs, lessThan(8500));
      expect(watch.elapsedMilliseconds, lessThan(10000));
    } else if (scenario == _Case.resume ||
        scenario == _Case.ignored ||
        scenario == _Case.exhausted) {
      // Range resume starts after the adaptive idle budget, not 6 s idle.
      expect(requests.last.atMs - requests.first.atMs, lessThan(9000));
      expect(watch.elapsedMilliseconds, lessThan(10500));
    } else {
      // Isolated/shared stalls fail over well before the old 6 s timer.
      expect(requests.last.atMs - requests.first.atMs, lessThan(5500));
      expect(watch.elapsedMilliseconds, lessThan(6500));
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
      // Keep the full 6 s / 10 s timers without adding up all nine waits.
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
